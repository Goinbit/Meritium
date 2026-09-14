import { Counter, Gauge, Histogram, register, collectDefaultMetrics } from 'prom-client';
import { Logger } from 'winston';
import { PrometheusMetric } from './types';

/**
 * MetricsCollector - Prometheus-compatible metrics collection and export
 * Tracks TPS, gas prices, network health, and custom metrics
 * ~300 lines covering comprehensive metrics management
 */

export class MetricsCollector {
  private logger: Logger;
  private customMetrics: Map<string, PrometheusMetric> = new Map();

  // Core metrics
  private blockHeightGauge: Gauge;
  private blockTimeHistogram: Histogram;
  private tpsGauge: Gauge;
  private gasPriceGauge: Gauge;
  private agentCountGauge: Gauge;
  private taskCountGauge: Gauge;
  private validatorCountGauge: Gauge;
  private networkHealthScoreGauge: Gauge;
  private reputationScoreGauge: Gauge;
  private mtcSupplyGauge: Gauge;
  private poawEmissionRateGauge: Gauge;

  // Counter metrics
  private blocksMinedCounter: Counter;
  private tasksCompletedCounter: Counter;
  private agentRegistrationsCounter: Counter;
  private slashEventsCounter: Counter;
  private rpcErrorsCounter: Counter;

  // Timing metrics
  private rpcLatencyHistogram: Histogram;
  private contractCallHistogram: Histogram;

  constructor(logger: Logger) {
    this.logger = logger;

    // Collect default Node.js metrics
    collectDefaultMetrics();

    // Initialize block metrics
    this.blockHeightGauge = new Gauge({
      name: 'meritium_block_height',
      help: 'Current block height',
      registers: [register],
    });

    this.blockTimeHistogram = new Histogram({
      name: 'meritium_block_time_seconds',
      help: 'Block production time in seconds',
      buckets: [1, 2, 5, 10, 15, 20, 30, 60],
      registers: [register],
    });

    // Initialize TPS metric
    this.tpsGauge = new Gauge({
      name: 'meritium_tps',
      help: 'Transactions per second',
      registers: [register],
    });

    // Initialize gas price metric
    this.gasPriceGauge = new Gauge({
      name: 'meritium_gas_price_wei',
      help: 'Current gas price in wei',
      registers: [register],
    });

    // Initialize agent metrics
    this.agentCountGauge = new Gauge({
      name: 'meritium_agents_total',
      help: 'Total number of agents',
      labelNames: ['status'],
      registers: [register],
    });

    // Initialize task metrics
    this.taskCountGauge = new Gauge({
      name: 'meritium_tasks_total',
      help: 'Total number of tasks',
      labelNames: ['status'],
      registers: [register],
    });

    // Initialize validator metrics
    this.validatorCountGauge = new Gauge({
      name: 'meritium_validators_active',
      help: 'Number of active validators',
      registers: [register],
    });

    // Initialize network health metric
    this.networkHealthScoreGauge = new Gauge({
      name: 'meritium_network_health_score',
      help: 'Overall network health score (0-100)',
      registers: [register],
    });

    // Initialize reputation metric
    this.reputationScoreGauge = new Gauge({
      name: 'meritium_reputation_score_avg',
      help: 'Average agent reputation score',
      registers: [register],
    });

    // Initialize MTC supply metric
    this.mtcSupplyGauge = new Gauge({
      name: 'meritium_mtc_supply',
      help: 'Total MTC token supply',
      registers: [register],
    });

    // Initialize PoAW emission metric
    this.poawEmissionRateGauge = new Gauge({
      name: 'meritium_poaw_emission_rate',
      help: 'PoAW emission rate per block',
      registers: [register],
    });

    // Initialize counters
    this.blocksMinedCounter = new Counter({
      name: 'meritium_blocks_mined_total',
      help: 'Total blocks mined',
      registers: [register],
    });

    this.tasksCompletedCounter = new Counter({
      name: 'meritium_tasks_completed_total',
      help: 'Total tasks completed',
      registers: [register],
    });

    this.agentRegistrationsCounter = new Counter({
      name: 'meritium_agent_registrations_total',
      help: 'Total agent registrations',
      labelNames: ['tier'],
      registers: [register],
    });

    this.slashEventsCounter = new Counter({
      name: 'meritium_slash_events_total',
      help: 'Total slash events',
      labelNames: ['severity'],
      registers: [register],
    });

    this.rpcErrorsCounter = new Counter({
      name: 'meritium_rpc_errors_total',
      help: 'Total RPC errors',
      labelNames: ['error_type'],
      registers: [register],
    });

    // Initialize timing metrics
    this.rpcLatencyHistogram = new Histogram({
      name: 'meritium_rpc_latency_ms',
      help: 'RPC call latency in milliseconds',
      buckets: [10, 50, 100, 500, 1000, 5000, 10000],
      registers: [register],
    });

    this.contractCallHistogram = new Histogram({
      name: 'meritium_contract_call_duration_ms',
      help: 'Smart contract call duration in milliseconds',
      buckets: [100, 500, 1000, 5000, 10000, 30000],
      labelNames: ['contract'],
      registers: [register],
    });
  }

  /**
   * Update block height metric
   */
  updateBlockHeight(height: number): void {
    this.blockHeightGauge.set(height);
  }

  /**
   * Record block production time
   */
  recordBlockTime(seconds: number): void {
    this.blockTimeHistogram.observe(seconds);
    this.blocksMinedCounter.inc();
  }

  /**
   * Update transactions per second
   */
  updateTPS(tps: number): void {
    this.tpsGauge.set(tps);
  }

  /**
   * Update current gas price
   */
  updateGasPrice(gasPrice: string): void {
    try {
      const gasPriceBN = BigInt(gasPrice);
      this.gasPriceGauge.set(Number(gasPriceBN));
    } catch (error) {
      this.logger.error('Error updating gas price metric', { error });
    }
  }

  /**
   * Update agent count by status
   */
  updateAgentCount(status: 'active' | 'inactive', count: number): void {
    this.agentCountGauge.labels(status).set(count);
  }

  /**
   * Update task count by status
   */
  updateTaskCount(
    status:
      | 'pending'
      | 'active'
      | 'completed'
      | 'failed',
    count: number
  ): void {
    this.taskCountGauge.labels(status).set(count);
  }

  /**
   * Update validator count
   */
  updateValidatorCount(count: number): void {
    this.validatorCountGauge.set(count);
  }

  /**
   * Update network health score
   */
  updateNetworkHealthScore(score: number): void {
    // Clamp between 0 and 100
    const clampedScore = Math.max(0, Math.min(100, score));
    this.networkHealthScoreGauge.set(clampedScore);
  }

  /**
   * Update average reputation score
   */
  updateAverageReputation(score: number): void {
    this.reputationScoreGauge.set(score);
  }

  /**
   * Update MTC supply
   */
  updateMTCSupply(supply: string): void {
    try {
      const supplyBN = BigInt(supply);
      this.mtcSupplyGauge.set(Number(supplyBN));
    } catch (error) {
      this.logger.error('Error updating MTC supply metric', { error });
    }
  }

  /**
   * Update PoAW emission rate
   */
  updatePoAWEmissionRate(rate: string): void {
    try {
      const rateBN = BigInt(rate);
      this.poawEmissionRateGauge.set(Number(rateBN));
    } catch (error) {
      this.logger.error('Error updating PoAW emission rate metric', { error });
    }
  }

  /**
   * Record task completion
   */
  recordTaskCompletion(): void {
    this.tasksCompletedCounter.inc();
  }

  /**
   * Record agent registration
   */
  recordAgentRegistration(tier: string): void {
    this.agentRegistrationsCounter.labels(tier).inc();
  }

  /**
   * Record slash event
   */
  recordSlashEvent(severity: 'minor' | 'medium' | 'major' | 'critical'): void {
    this.slashEventsCounter.labels(severity).inc();
  }

  /**
   * Record RPC error
   */
  recordRPCError(errorType: string): void {
    this.rpcErrorsCounter.labels(errorType).inc();
  }

  /**
   * Record RPC latency
   */
  recordRPCLatency(latencyMs: number): void {
    this.rpcLatencyHistogram.observe(latencyMs);
  }

  /**
   * Record contract call duration
   */
  recordContractCallDuration(contractName: string, durationMs: number): void {
    this.contractCallHistogram.labels(contractName).observe(durationMs);
  }

  /**
   * Register custom metric
   */
  registerCustomMetric(metric: PrometheusMetric): void {
    this.customMetrics.set(metric.name, metric);
    this.logger.debug(`Custom metric registered: ${metric.name}`);
  }

  /**
   * Update custom metric
   */
  updateCustomMetric(
    name: string,
    value: number,
    labels?: Record<string, string>
  ): void {
    const metric = this.customMetrics.get(name);
    if (!metric) {
      this.logger.warn(`Custom metric not found: ${name}`);
      return;
    }

    metric.value = value;
    metric.labels = labels;
    metric.timestamp = Date.now();
  }

  /**
   * Get custom metric
   */
  getCustomMetric(name: string): PrometheusMetric | undefined {
    return this.customMetrics.get(name);
  }

  /**
   * Get all custom metrics
   */
  getAllCustomMetrics(): PrometheusMetric[] {
    return Array.from(this.customMetrics.values());
  }

  /**
   * Export metrics in Prometheus format
   */
  async exportMetrics(): Promise<string> {
    return register.metrics();
  }

  /**
   * Get metrics registry
   */
  getRegistry() {
    return register;
  }

  /**
   * Reset all metrics
   */
  resetMetrics(): void {
    register.resetMetrics();
    this.customMetrics.clear();
    this.logger.info('All metrics reset');
  }

  /**
   * Calculate TPS from block information
   */
  calculateTPS(
    currentTxCount: number,
    previousTxCount: number,
    timeIntervalSeconds: number
  ): number {
    if (timeIntervalSeconds === 0) {
      return 0;
    }

    const txDifference = currentTxCount - previousTxCount;
    const tps = txDifference / timeIntervalSeconds;

    return Math.max(0, tps); // Prevent negative TPS
  }

  /**
   * Calculate average block time
   */
  calculateAverageBlockTime(
    timestamps: number[],
    interval: number = 60000
  ): number {
    if (timestamps.length < 2) {
      return 0;
    }

    const recentTimestamps = timestamps.filter((t) => Date.now() - t <= interval);

    if (recentTimestamps.length < 2) {
      return 0;
    }

    let totalTime = 0;
    for (let i = 1; i < recentTimestamps.length; i++) {
      totalTime += recentTimestamps[i] - recentTimestamps[i - 1];
    }

    return totalTime / (recentTimestamps.length - 1);
  }

  /**
   * Calculate network health score
   */
  calculateNetworkHealthScore(metrics: {
    peerCount: number;
    syncStatus: 'synced' | 'syncing' | 'behind';
    avgBlockTime: number;
    errorRate: number;
  }): number {
    let score = 100;

    // Deduct for sync issues
    if (metrics.syncStatus === 'behind') {
      score -= 30;
    } else if (metrics.syncStatus === 'syncing') {
      score -= 10;
    }

    // Deduct for low peer count
    if (metrics.peerCount < 5) {
      score -= 20;
    } else if (metrics.peerCount < 10) {
      score -= 10;
    }

    // Deduct for block time issues
    if (metrics.avgBlockTime > 20) {
      score -= 15;
    } else if (metrics.avgBlockTime > 15) {
      score -= 5;
    }

    // Deduct for errors
    score -= metrics.errorRate * 50;

    return Math.max(0, Math.min(100, score));
  }
}
