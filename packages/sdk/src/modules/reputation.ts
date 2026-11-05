/**
 * Reputation 模块 / Reputation Module
 * 处理声誉分计算和 PoAW 评分
 * Handles reputation score calculation and PoAW scoring
 */

import { ethers } from "ethers";
import { getErrorMessage } from '../errors';
import type { MeritiumClient } from "../client";
import { PoAWScoreResult, AgentTier } from "../types";
import ReputationOracleABI from "../abis/ReputationOracle.json";

/**
 * Reputation 模块类 / Reputation Module Class
 */
export class ReputationModule {
  private client: MeritiumClient;
  private contract: ethers.Contract | null = null;

  /**
   * 构造函数 / Constructor
   *
   * @param client Meritium SDK 客户端实例 / Meritium SDK client instance
   */
  constructor(client: MeritiumClient) {
    this.client = client;
  }

  /**
   * 获取或初始化合约实例 / Get or initialize contract instance
   */
  private getContract(): ethers.Contract {
    if (!this.contract) {
      const config = this.client.getConfig();
      const provider = this.client.getProvider();
      const signer = this.client.getSigner();

      if (!provider) {
        throw new Error("Provider not initialized");
      }

      const signerOrProvider = signer || provider;
      this.contract = new ethers.Contract(
        config.contracts.reputationOracle,
        ReputationOracleABI,
        signerOrProvider
      );
    }
    return this.contract;
  }

  /**
   * 获取 Agent 当前声誉分
   * Get current reputation score for an Agent
   *
   * @param agentId Agent ID (32-byte hex string)
   * @returns 声誉分 / Reputation score
   *
   * @example
   * ```typescript
   * const agentId = '0x' + '01'.repeat(32);
   * const reputation = await client.reputation.getReputation(agentId);
   * console.log(`Reputation: ${reputation}`);
   * ```
   */
  public async getReputation(agentId: string): Promise<number> {
    const provider = this.client.getProvider();
    if (!provider) {
      throw new Error("Provider not initialized");
    }

    // 验证 Agent ID 格式 / Validate Agent ID format
    this.validateAgentId(agentId);

    const contract = this.getContract();

    try {
      const reputation = await contract.getReputation(agentId);
      return Number(reputation);
    } catch (error: unknown) {
      throw new Error(
        `Failed to get reputation: ${getErrorMessage(error)}`
      );
    }
  }

  /**
   * 计算 PoAW 奖励分数（链上版本）
   * Calculate final PoAW reward for a completed task (on-chain version)
   *
   * 公式: 奖励 = 基础奖励 × 质量分(0-100) × 速度系数 × (声誉分/500) × 角色乘数
   * Formula: Reward = baseReward × quality × speedCoeff × (reputation/500) × tierMultiplier
   *
   * @param agentId Agent ID (32-byte hex string)
   * @param taskId 任务 ID / Task ID (32-byte hex string)
   * @param baseReward 基础奖励 / Base reward in wei
   * @param qualityScore 质量分 (0-100) / Quality score (0-100)
   * @param completionTimeSeconds 任务完成耗时 / Completion time in seconds
   * @param expectedTimeSeconds 预期完成时间 / Expected completion time in seconds
   * @returns PoAW 评分结果 / PoAW score result
   *
   * @example
   * ```typescript
   * const agentId = '0x' + '01'.repeat(32);
   * const taskId = '0x' + '02'.repeat(32);
   * const baseReward = ethers.parseEther('100');
   * const result = await client.reputation.calculatePoAWScore(
   *   agentId,
   *   taskId,
   *   baseReward,
   *   95,  // 质量分
   *   3600,  // 完成耗时 (秒)
   *   7200   // 预期时间 (秒)
   * );
   * console.log(`Final Reward: ${result.finalReward}`);
   * ```
   */
  public async calculatePoAWScore(
    agentId: string,
    taskId: string,
    baseReward: bigint,
    qualityScore: number,
    completionTimeSeconds: number,
    expectedTimeSeconds: number
  ): Promise<PoAWScoreResult> {
    const provider = this.client.getProvider();
    if (!provider) {
      throw new Error("Provider not initialized");
    }

    // 验证输入参数 / Validate input parameters
    this.validateAgentId(agentId);
    this.validateTaskId(taskId);

    if (qualityScore < 0 || qualityScore > 100) {
      throw new Error("Quality score must be between 0 and 100");
    }

    if (completionTimeSeconds <= 0 || expectedTimeSeconds <= 0) {
      throw new Error(
        "Completion and expected times must be greater than zero"
      );
    }

    if (baseReward <= 0n) {
      throw new Error("Base reward must be greater than zero");
    }

    const contract = this.getContract();

    try {
      const finalReward = await contract.calculatePoAWScore(
        agentId,
        taskId,
        baseReward,
        qualityScore,
        completionTimeSeconds,
        expectedTimeSeconds
      );

      const speedCoefficient = this.calculateSpeedCoefficient(
        completionTimeSeconds,
        expectedTimeSeconds
      );

      const reputation = await this.getReputation(agentId);
      const reputationMultiplier = reputation / 500;

      // 获取 Agent 的等级倍数 / Get Agent's tier multiplier
      const tierMultiplier = await this.getTierMultiplier(agentId);

      return {
        finalReward: BigInt(finalReward),
        qualityScore,
        speedCoefficient,
        reputationMultiplier,
        tierMultiplier,
      };
    } catch (error: unknown) {
      throw new Error(
        `Failed to calculate PoAW score: ${getErrorMessage(error)}`
      );
    }
  }

  /**
   * 本地计算 PoAW 评分（离线版本）
   * Calculate PoAW score locally without on-chain call
   *
   * 用于前端预估和测试目的 / For frontend estimation and testing purposes
   *
   * @param baseReward 基础奖励 / Base reward in wei
   * @param qualityScore 质量分 (0-100) / Quality score (0-100)
   * @param completionTimeSeconds 任务完成耗时 / Completion time in seconds
   * @param expectedTimeSeconds 预期完成时间 / Expected completion time in seconds
   * @param reputationScore 声誉分 / Reputation score
   * @param tierMultiplier 等级倍数 / Tier multiplier
   * @returns 最终奖励 / Final reward
   */
  public calculatePoAWScoreOffline(
    baseReward: bigint,
    qualityScore: number,
    completionTimeSeconds: number,
    expectedTimeSeconds: number,
    reputationScore: number = 500,
    tierMultiplier: number = 1.0
  ): bigint {
    // 验证输入 / Validate inputs
    if (qualityScore < 0 || qualityScore > 100) {
      throw new Error("Quality score must be between 0 and 100");
    }

    if (completionTimeSeconds <= 0 || expectedTimeSeconds <= 0) {
      throw new Error(
        "Completion and expected times must be greater than zero"
      );
    }

    // 计算各个系数 / Calculate coefficients
    const qualityFactor = qualityScore / 100;
    const speedCoefficient = this.calculateSpeedCoefficient(
      completionTimeSeconds,
      expectedTimeSeconds
    );
    const reputationMultiplier = reputationScore / 500;

    // 计算最终奖励 / Calculate final reward
    const finalReward = BigInt(
      Math.floor(
        Number(baseReward) *
          qualityFactor *
          speedCoefficient *
          reputationMultiplier *
          tierMultiplier
      )
    );

    return finalReward;
  }

  /**
   * 获取 Agent 任务完成率
   * Get Agent's task completion rate
   *
   * @param agentId Agent ID (32-byte hex string)
   * @returns 完成率 (0-100) / Completion rate (0-100)
   */
  public async getTaskCompletionRate(agentId: string): Promise<number> {
    const provider = this.client.getProvider();
    if (!provider) {
      throw new Error("Provider not initialized");
    }

    // 验证 Agent ID 格式 / Validate Agent ID format
    this.validateAgentId(agentId);

    const contract = this.getContract();

    try {
      const rate = await contract.getTaskCompletionRate(agentId);
      return Number(rate);
    } catch (error: unknown) {
      throw new Error(
        `Failed to get task completion rate: ${getErrorMessage(error)}`
      );
    }
  }

  /**
   * 获取 Agent 的平均质量分
   * Get Agent's average quality score
   *
   * 这是一个辅助方法，需要在链上合约中实现查询功能
   * This is a helper method that requires query functionality in the on-chain contract
   *
   * @param agentId Agent ID (32-byte hex string)
   * @returns 平均质量分 / Average quality score (0-100)
   */
  public async getAverageQualityScore(agentId: string): Promise<number> {
    // 验证 Agent ID 格式 / Validate Agent ID format
    this.validateAgentId(agentId);

    const contract = this.client.getContract('ReputationOracle');
    if (!contract) {
      throw new Error("ReputationOracle contract not initialized");
    }

    try {
      const score = await contract.getAverageQualityScore(agentId);
      return Number(score);
    } catch {
      // Fallback: calculate from reputation data
      const reputation = await this.getReputation(agentId);
      return Math.min(100, Math.max(0, Math.round(reputation / 10)));
    }
  }

  /**
   * 获取 Agent 等级倍数 / Get Agent's tier multiplier
   *
   * @param agentId Agent ID (32-byte hex string)
   * @returns 等级倍数 / Tier multiplier
   */
  private async getTierMultiplier(agentId: string): Promise<number> {
    try {
      // 从 Agent Registry 获取等级信息
      // Get tier information from Agent Registry
      const agentModule = this.client.agents;
      const agentInfo = await agentModule.getAgent(agentId);

      const tierMultipliers: Record<AgentTier, number> = {
        [AgentTier.TIER_1]: 1.0,
        [AgentTier.TIER_2]: 1.5,
        [AgentTier.TIER_3]: 2.2,
        [AgentTier.TIER_4]: 3.5,
      };

      return tierMultipliers[agentInfo.tier] || 1.0;
    } catch {
      // 如果获取失败，返回默认倍数
      // Return default multiplier if retrieval fails
      return 1.0;
    }
  }

  /**
   * 计算速度系数 / Calculate speed coefficient
   * 用于 PoAW 评分中，奖励快速完成任务的 Agent
   * Rewards agents for fast task completion
   *
   * 系数范围：0.5 (最慢) 到 1.5 (最快)
   * Coefficient range: 0.5 (slowest) to 1.5 (fastest)
   *
   * @param completionTimeSeconds 实际完成时间 / Actual completion time in seconds
   * @param expectedTimeSeconds 预期完成时间 / Expected completion time in seconds
   * @returns 速度系数 / Speed coefficient (0.5 to 1.5)
   */
  private calculateSpeedCoefficient(
    completionTimeSeconds: number,
    expectedTimeSeconds: number
  ): number {
    const timeRatio = completionTimeSeconds / expectedTimeSeconds;

    if (timeRatio <= 0.5) {
      // 完成时间 <= 50% 预期时间：1.5 倍 / Completion <= 50% of expected: 1.5x
      return 1.5;
    } else if (timeRatio <= 1.0) {
      // 50% < 完成时间 <= 100% 预期时间：线性插值 1.0-1.5
      // 50% < Completion <= 100% of expected: Linear interpolation 1.0-1.5
      return 1.0 + 0.5 * (1.0 - timeRatio);
    } else if (timeRatio <= 2.0) {
      // 100% < 完成时间 <= 200% 预期时间：线性插值 0.5-1.0
      // 100% < Completion <= 200% of expected: Linear interpolation 0.5-1.0
      return Math.max(0.5, 1.0 - 0.25 * (timeRatio - 1));
    } else {
      // 完成时间 > 200% 预期时间：0.5 倍（最小）
      // Completion > 200% of expected: 0.5x (minimum)
      return 0.5;
    }
  }

  /**
   * 监听声誉分更新事件 / Listen for reputation updated events
   *
   * @param callback 回调函数 / Callback function
   * @returns 事件监听器 / Event listener
   */
  public onReputationUpdated(
    callback: (agentId: string, newReputation: number, timestamp: number) => void
  ): (...args: unknown[]) => void {
    const contract = this.getContract();
    const listener = (...args: unknown[]) => {
      const [agentId, newReputation, timestamp] = args as [string, number, number];
      callback(agentId, Number(newReputation), Number(timestamp));
    };

    contract.on("ReputationUpdated", listener);
    return listener;
  }

  /**
   * 监听 PoAW 评分计算事件 / Listen for score calculated events
   *
   * @param callback 回调函数 / Callback function
   * @returns 事件监听器 / Event listener
   */
  public onScoreCalculated(
    callback: (agentId: string, taskId: string, finalReward: bigint, timestamp: number) => void
  ): (...args: unknown[]) => void {
    const contract = this.getContract();
    const listener = (...args: unknown[]) => {
      const [agentId, taskId, finalReward, timestamp] = args as [string, string, number, number];
      callback(agentId, taskId, BigInt(finalReward), Number(timestamp));
    };

    contract.on("ScoreCalculated", listener);
    return listener;
  }

  /**
   * 移除事件监听 / Remove event listener
   *
   * @param eventName 事件名称 / Event name
   * @param listener 监听器 / Listener
   */
  public removeListener(eventName: string, listener: ethers.Listener): void {
    const contract = this.getContract();
    contract.removeListener(eventName, listener);
  }

  /**
   * 验证 Agent ID 格式 / Validate Agent ID format
   *
   * @param agentId Agent ID
   */
  private validateAgentId(agentId: string): void {
    if (!/^0x[a-fA-F0-9]{64}$/.test(agentId)) {
      throw new Error(
        "Invalid Agent ID format. Must be a 32-byte hex string (0x...)"
      );
    }
  }

  /**
   * 验证任务 ID 格式 / Validate task ID format
   *
   * @param taskId Task ID
   */
  private validateTaskId(taskId: string): void {
    if (!/^0x[a-fA-F0-9]{64}$/.test(taskId)) {
      throw new Error(
        "Invalid task ID format. Must be a 32-byte hex string (0x...)"
      );
    }
  }
}
