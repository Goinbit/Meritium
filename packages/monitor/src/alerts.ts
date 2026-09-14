import { EventEmitter } from 'events';
import { Logger } from 'winston';
import axios, { AxiosInstance } from 'axios';
import { Alert, AlertLevel, AlertTopic, AlertConfig } from './types';

/**
 * AlertManager - Handles alert generation, deduplication, and webhook notifications
 * Supports Discord, Slack, PagerDuty, and custom webhooks with throttling
 * ~250 lines covering comprehensive alert management
 */

export class AlertManager extends EventEmitter {
  private logger: Logger;
  private config: AlertConfig;
  private httpClient: AxiosInstance;

  private alerts: Map<string, Alert> = new Map();
  private alertHistory: Alert[] = [];
  private readonly MAX_HISTORY = 1000;

  private deduplicationCache: Map<string, number> = new Map();
  private throttleCache: Map<string, number> = new Map();
  private pendingAlerts: Alert[] = [];
  private batchTimer: NodeJS.Timer | null = null;

  constructor(config: AlertConfig, logger: Logger) {
    super();
    this.config = config;
    this.logger = logger;

    this.httpClient = axios.create({
      timeout: 10000,
      headers: {
        'Content-Type': 'application/json',
      },
    });
  }

  /**
   * Create and emit an alert
   */
  async createAlert(
    topic: AlertTopic,
    level: AlertLevel,
    title: string,
    message: string,
    metadata: Record<string, any> = {}
  ): Promise<Alert> {
    const alertId = this.generateAlertId(topic, title);

    // Check deduplication
    if (this.isDuplicate(alertId)) {
      this.logger.debug(`Alert deduplicated: ${alertId}`);
      return null as any;
    }

    // Check throttling
    if (this.isThrottled(alertId)) {
      this.logger.debug(`Alert throttled: ${alertId}`);
      return null as any;
    }

    const alert: Alert = {
      id: alertId,
      level,
      topic,
      title,
      message,
      timestamp: Date.now(),
      metadata,
      acknowledged: false,
    };

    // Store alert
    this.alerts.set(alert.id, alert);
    this.addToHistory(alert);

    // Update throttle cache
    this.throttleCache.set(
      alertId,
      Date.now() + (this.config.throttleWindow || 300000)
    );

    // Handle batching
    if (this.config.batchAlerts) {
      this.pendingAlerts.push(alert);
      this.setupBatchTimer();
    } else {
      await this.sendAlert(alert);
    }

    this.emit('alertCreated', alert);
    this.logger.warn(`Alert created: ${level} - ${title}`, {
      topic,
      metadata,
    });

    return alert;
  }

  /**
   * Acknowledge an alert
   */
  acknowledgeAlert(alertId: string, acknowledgedBy?: string): void {
    const alert = this.alerts.get(alertId);
    if (!alert) {
      this.logger.warn(`Alert not found: ${alertId}`);
      return;
    }

    alert.acknowledged = true;
    alert.acknowledgedAt = Date.now();
    alert.acknowledgedBy = acknowledgedBy;

    this.alerts.set(alertId, alert);
    this.emit('alertAcknowledged', alert);
    this.logger.info(`Alert acknowledged: ${alertId}`, { acknowledgedBy });
  }

  /**
   * Resolve an alert
   */
  resolveAlert(alertId: string): void {
    const alert = this.alerts.get(alertId);
    if (!alert) {
      this.logger.warn(`Alert not found: ${alertId}`);
      return;
    }

    alert.resolvedAt = Date.now();
    this.alerts.set(alertId, alert);
    this.emit('alertResolved', alert);
    this.logger.info(`Alert resolved: ${alertId}`);
  }

  /**
   * Get alert by ID
   */
  getAlert(alertId: string): Alert | undefined {
    return this.alerts.get(alertId);
  }

  /**
   * Get all active alerts
   */
  getActiveAlerts(): Alert[] {
    return Array.from(this.alerts.values()).filter((a) => !a.resolvedAt);
  }

  /**
   * Get alerts by topic
   */
  getAlertsByTopic(topic: AlertTopic): Alert[] {
    return Array.from(this.alerts.values()).filter((a) => a.topic === topic);
  }

  /**
   * Get alerts by level
   */
  getAlertsByLevel(level: AlertLevel): Alert[] {
    return Array.from(this.alerts.values()).filter((a) => a.level === level);
  }

  /**
   * Get alert history
   */
  getAlertHistory(limit: number = 100): Alert[] {
    return this.alertHistory.slice(-limit);
  }

  /**
   * Get alert statistics
   */
  getStatistics(): {
    total: number;
    active: number;
    byLevel: Record<AlertLevel, number>;
    byTopic: Record<string, number>;
  } {
    const active = this.getActiveAlerts().length;
    const total = this.alerts.size;

    const byLevel = {
      [AlertLevel.INFO]: 0,
      [AlertLevel.WARNING]: 0,
      [AlertLevel.CRITICAL]: 0,
    };

    const byTopic: Record<string, number> = {};

    Array.from(this.alerts.values()).forEach((alert) => {
      byLevel[alert.level]++;
      byTopic[alert.topic] = (byTopic[alert.topic] || 0) + 1;
    });

    return { total, active, byLevel, byTopic };
  }

  /**
   * Private: Check if alert is duplicate
   */
  private isDuplicate(alertId: string): boolean {
    const lastAlert = this.deduplicationCache.get(alertId);
    if (!lastAlert) {
      this.deduplicationCache.set(alertId, Date.now());
      return false;
    }

    const window = this.config.deduplicateWindow || 60000;
    if (Date.now() - lastAlert < window) {
      return true;
    }

    this.deduplicationCache.set(alertId, Date.now());
    return false;
  }

  /**
   * Private: Check if alert is throttled
   */
  private isThrottled(alertId: string): boolean {
    const throttleUntil = this.throttleCache.get(alertId);
    if (!throttleUntil) {
      return false;
    }

    if (Date.now() < throttleUntil) {
      return true;
    }

    this.throttleCache.delete(alertId);
    return false;
  }

  /**
   * Private: Send alert to webhook
   */
  private async sendAlert(alert: Alert): Promise<void> {
    if (!this.config.webhookUrl) {
      this.logger.debug('No webhook configured, skipping alert send');
      return;
    }

    const payload = this.formatAlertPayload(alert);

    for (let attempt = 0; attempt < (this.config.retryAttempts || 3); attempt++) {
      try {
        await this.httpClient.post(this.config.webhookUrl, payload);
        this.logger.info(`Alert sent successfully: ${alert.id}`);
        this.emit('alertSent', alert);
        return;
      } catch (error) {
        this.logger.error(`Failed to send alert (attempt ${attempt + 1})`, {
          alertId: alert.id,
          error,
        });

        if (attempt < (this.config.retryAttempts || 3) - 1) {
          const delay = (this.config.retryDelay || 1000) * Math.pow(2, attempt);
          await new Promise((resolve) => setTimeout(resolve, delay));
        }
      }
    }

    this.emit('alertSendFailed', alert);
  }

  /**
   * Private: Format alert for webhook
   */
  private formatAlertPayload(alert: Alert): any {
    switch (this.config.webhookType) {
      case 'discord':
        return this.formatDiscordPayload(alert);
      case 'slack':
        return this.formatSlackPayload(alert);
      case 'pagerduty':
        return this.formatPagerDutyPayload(alert);
      default:
        return this.formatCustomPayload(alert);
    }
  }

  /**
   * Private: Format Discord payload
   */
  private formatDiscordPayload(alert: Alert): any {
    const colorMap = {
      [AlertLevel.INFO]: 3447003, // Blue
      [AlertLevel.WARNING]: 16776960, // Yellow
      [AlertLevel.CRITICAL]: 15158332, // Red
    };

    return {
      embeds: [
        {
          title: alert.title,
          description: alert.message,
          color: colorMap[alert.level],
          fields: [
            {
              name: 'Level',
              value: alert.level,
              inline: true,
            },
            {
              name: 'Topic',
              value: alert.topic,
              inline: true,
            },
            {
              name: 'Time',
              value: new Date(alert.timestamp).toISOString(),
              inline: false,
            },
          ],
          timestamp: new Date(alert.timestamp).toISOString(),
        },
      ],
    };
  }

  /**
   * Private: Format Slack payload
   */
  private formatSlackPayload(alert: Alert): any {
    const colorMap = {
      [AlertLevel.INFO]: '#0099FF',
      [AlertLevel.WARNING]: '#FFFF00',
      [AlertLevel.CRITICAL]: '#FF0000',
    };

    return {
      attachments: [
        {
          color: colorMap[alert.level],
          title: alert.title,
          text: alert.message,
          fields: [
            {
              title: 'Level',
              value: alert.level,
              short: true,
            },
            {
              title: 'Topic',
              value: alert.topic,
              short: true,
            },
            {
              title: 'Time',
              value: new Date(alert.timestamp).toISOString(),
              short: false,
            },
          ],
          ts: Math.floor(alert.timestamp / 1000),
        },
      ],
    };
  }

  /**
   * Private: Format PagerDuty payload
   */
  private formatPagerDutyPayload(alert: Alert): any {
    const severityMap = {
      [AlertLevel.INFO]: 'info',
      [AlertLevel.WARNING]: 'warning',
      [AlertLevel.CRITICAL]: 'critical',
    };

    return {
      routing_key: this.config.webhookUrl?.split('/').pop(),
      event_action: 'trigger',
      payload: {
        summary: alert.title,
        timestamp: new Date(alert.timestamp).toISOString(),
        severity: severityMap[alert.level],
        source: 'Meritium Monitor',
        custom_details: {
          message: alert.message,
          topic: alert.topic,
          metadata: alert.metadata,
        },
      },
    };
  }

  /**
   * Private: Format custom payload
   */
  private formatCustomPayload(alert: Alert): any {
    return {
      alert_id: alert.id,
      title: alert.title,
      message: alert.message,
      level: alert.level,
      topic: alert.topic,
      timestamp: alert.timestamp,
      metadata: alert.metadata,
    };
  }

  /**
   * Private: Setup batch timer
   */
  private setupBatchTimer(): void {
    if (this.batchTimer) {
      return;
    }

    this.batchTimer = setTimeout(() => {
      this.flushBatchAlerts().catch((err) => {
        this.logger.error('Error flushing batch alerts', { error: err });
      });
    }, this.config.batchInterval || 30000);
  }

  /**
   * Private: Flush batched alerts
   */
  private async flushBatchAlerts(): Promise<void> {
    if (this.pendingAlerts.length === 0) {
      this.batchTimer = null;
      return;
    }

    const alerts = this.pendingAlerts.splice(0);

    for (const alert of alerts) {
      await this.sendAlert(alert);
    }

    this.batchTimer = null;

    if (this.pendingAlerts.length > 0) {
      this.setupBatchTimer();
    }
  }

  /**
   * Private: Add alert to history
   */
  private addToHistory(alert: Alert): void {
    this.alertHistory.push(alert);
    if (this.alertHistory.length > this.MAX_HISTORY) {
      this.alertHistory.shift();
    }
  }

  /**
   * Private: Generate alert ID
   */
  private generateAlertId(topic: AlertTopic, title: string): string {
    const hash = title.split('').reduce((acc, char) => {
      return acc + char.charCodeAt(0);
    }, 0);

    return `${topic}_${hash}_${Date.now()}`;
  }
}
