/**
 * 速率限制中间件
 * Rate Limiting Middleware
 * 防止短时间内大量交易
 * Prevents excessive transactions in short time
 */

import { ValidationError } from '../types';

/**
 * 速率限制配置 / Rate Limit Configuration
 */
interface RateLimitConfig {
  /** 每分钟最多请求数 / Max requests per minute */
  requestsPerMinute: number;

  /** 每小时最多交易数 / Max transactions per hour */
  transactionsPerHour: number;

  /** 高 Gas 交易需要二次确认 / High gas transactions need confirmation */
  highGasThreshold: bigint;
}

/**
 * 速率限制中间件类
 * Rate Limiting Middleware Class
 */
export class RateLimitMiddleware {
  private requestTimestamps: Map<string, number[]> = new Map();
  private transactionLog: Map<string, number[]> = new Map();

  private config: RateLimitConfig = {
    requestsPerMinute: 10,
    transactionsPerHour: 50,
    highGasThreshold: BigInt(1) * BigInt(10 ** 18), // 1 MTC
  };

  /**
   * 检查速率限制
   * Check rate limits
   *
   * @param identifier 用户标识（如 Agent ID 或钱包地址）/ User identifier
   * @param isTransaction 是否是交易 / Whether it's a transaction
   * @throws ValidationError 如果超过限制 / Throws if limit exceeded
   */
  async check(
    identifier: string = 'global',
    isTransaction: boolean = false
  ): Promise<void> {
    const now = Date.now();

    // 检查每分钟请求数 / Check requests per minute
    this.checkRequestRate(identifier, now);

    // 检查每小时交易数 / Check transactions per hour
    if (isTransaction) {
      this.checkTransactionRate(identifier, now);
    }
  }

  /**
   * 检查请求速率 / Check request rate
   */
  private checkRequestRate(identifier: string, now: number): void {
    const oneMinuteAgo = now - 60000;

    if (!this.requestTimestamps.has(identifier)) {
      this.requestTimestamps.set(identifier, []);
    }

    const timestamps = this.requestTimestamps.get(identifier)!;

    // 清除一分钟前的请求 / Remove requests older than 1 minute
    const recentTimestamps = timestamps.filter((ts) => ts > oneMinuteAgo);
    recentTimestamps.push(now);

    if (recentTimestamps.length > this.config.requestsPerMinute) {
      throw new ValidationError(
        'Rate limit exceeded: Too many requests. Please wait before trying again.',
        {
          limit: this.config.requestsPerMinute,
          period: '1 minute',
          current: recentTimestamps.length,
        }
      );
    }

    this.requestTimestamps.set(identifier, recentTimestamps);
  }

  /**
   * 检查交易速率 / Check transaction rate
   */
  private checkTransactionRate(identifier: string, now: number): void {
    const oneHourAgo = now - 3600000;

    if (!this.transactionLog.has(identifier)) {
      this.transactionLog.set(identifier, []);
    }

    const transactions = this.transactionLog.get(identifier)!;

    // 清除一小时前的交易 / Remove transactions older than 1 hour
    const recentTransactions = transactions.filter((ts) => ts > oneHourAgo);
    recentTransactions.push(now);

    if (recentTransactions.length > this.config.transactionsPerHour) {
      throw new ValidationError(
        'Rate limit exceeded: Too many transactions. Please wait before trying again.',
        {
          limit: this.config.transactionsPerHour,
          period: '1 hour',
          current: recentTransactions.length,
        }
      );
    }

    this.transactionLog.set(identifier, recentTransactions);
  }

  /**
   * 配置速率限制 / Configure rate limits
   */
  configure(config: Partial<RateLimitConfig>): void {
    this.config = { ...this.config, ...config };
  }

  /**
   * 重置用户限制 / Reset user limits (admin only)
   */
  reset(identifier: string): void {
    this.requestTimestamps.delete(identifier);
    this.transactionLog.delete(identifier);
  }

  /**
   * 重置所有限制 / Reset all limits (admin only)
   */
  resetAll(): void {
    this.requestTimestamps.clear();
    this.transactionLog.clear();
  }
}
