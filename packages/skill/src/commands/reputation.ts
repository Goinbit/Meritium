/**
 * 声誉命令实现
 * Reputation Commands Implementation
 */

import { ethers } from 'ethers';
import { MeritiumWallet } from '../wallet';
import { MeritiumClient } from '@meritium/sdk';
import { CommandResult, CommandSchemas, ValidationError, PoAWReward } from '../types';
import * as Formatter from '../utils/formatter';

/**
 * reputation:check - 查询声誉分
 * Check current reputation score
 */
export async function checkReputation(
  wallet: MeritiumWallet,
  client: MeritiumClient,
  _args: Record<string, any>
): Promise<CommandResult> {
  try {
    const agent = wallet.getAgentIdentity();

    if (!agent) {
      throw new ValidationError('No agent registered for this wallet');
    }

    // Call SDK to get current reputation
    const reputation = await client.reputation.getReputation(agent.agentId);

    // Get task completion rate
    const completionRate = await client.reputation.getTaskCompletionRate(agent.agentId);

    return {
      success: true,
      command: 'reputation:check',
      data: {
        agentId: agent.agentId,
        reputation,
        tier: Formatter.formatTier(agent.tier),
        completionRate: `${completionRate}%`,
        slashHistory: {
          minorCount: 0,
          mediumCount: 0,
          majorCount: 0,
          criticalCount: 0,
        },
      },
      message: `Reputation: ${reputation} points | Tier: ${Formatter.formatTier(agent.tier)} | Completion Rate: ${completionRate}%`,
      timestamp: Math.floor(Date.now() / 1000),
    };
  } catch (error) {
    throw error;
  }
}

/**
 * reputation:history - 声誉变化历史
 * Get reputation change history
 */
export async function getReputationHistory(
  client: MeritiumClient,
  args: Record<string, any>
): Promise<CommandResult> {
  try {
    const agentId = args.agentId;
    const limit = args.limit || 20;

    if (!agentId) {
      throw new ValidationError('agentId is required');
    }

    // Query ReputationUpdated events from the contract for this agent
    const contract = client.getContract('ReputationOracle');
    let history: any[] = [];
    if (contract) {
      try {
        const filter = contract.filters.ReputationUpdated?.(agentId);
        if (filter) {
          const events = await contract.queryFilter(filter, -50000);
          history = events.slice(-limit).map((e: any) => ({
            timestamp: e.blockNumber,
            change: Number(e.args?.newScore ?? 0) - Number(e.args?.oldScore ?? 0),
            reason: `Task ${e.args?.taskType ?? 'unknown'}`,
          }));
        }
      } catch {
        // Event log querying unavailable on this provider
      }
    }

    return {
      success: true,
      command: 'reputation:history',
      data: {
        agentId,
        limit,
        history: history.map((h) => ({
          timestamp: Formatter.formatTimestamp(h.timestamp),
          change: h.change > 0 ? `+${h.change}` : h.change.toString(),
          reason: h.reason,
        })),
      },
      message: `Reputation history for ${agentId} (${history.length} events)`,
      timestamp: Math.floor(Date.now() / 1000),
    };
  } catch (error) {
    throw error;
  }
}

/**
 * reputation:leaderboard - 声誉排行榜
 * Get top reputation agents
 */
export async function getLeaderboard(
  client: MeritiumClient,
  args: Record<string, any>
): Promise<CommandResult> {
  try {
    const limit = args.limit || 20;
    const offset = args.offset || 0;

    // Query ReputationUpdated events to build leaderboard
    const contract = client.getContract('ReputationOracle');
    let agents: any[] = [];
    if (contract) {
      try {
        const filter = contract.filters.ReputationUpdated?.();
        if (filter) {
          const events = await contract.queryFilter(filter, -100000);
          // Build map of latest reputation per agent
          const agentMap = new Map<string, { agentId: string; reputation: number; tier: number }>();
          for (const e of events) {
            // ethers v6 returns Log | EventLog; .args only on EventLog.
            const ev = e as ethers.EventLog;
            const aid = ev.args?.agentId;
            const score = Number(ev.args?.newScore ?? 0);
            if (aid) {
              agentMap.set(aid, { agentId: aid, reputation: score, tier: ev.args?.tier ?? 0 });
            }
          }
          agents = Array.from(agentMap.values())
            .sort((a, b) => b.reputation - a.reputation)
            .slice(offset, offset + limit);
        }
      } catch {
        // Event querying unavailable
      }
    }

    return {
      success: true,
      command: 'reputation:leaderboard',
      data: {
        limit,
        offset,
        total: 0,
        agents: agents.map((a, idx) => ({
          rank: offset + idx + 1,
          agentId: a.agentId,
          reputation: a.reputation,
          tier: Formatter.formatTier(a.tier),
        })),
      },
      message: `Reputation leaderboard (showing ${agents.length} of estimated agents)`,
      timestamp: Math.floor(Date.now() / 1000),
    };
  } catch (error) {
    throw error;
  }
}

/**
 * reputation:poaw - PoAW 奖励计算
 * Calculate PoAW reward for given parameters
 *
 * 公式 / Formula:
 * 奖励 = 基础奖励 × 质量分(0-100)/100 × 速度系数 × (声誉分/500) × 角色乘数
 * Reward = baseReward × qualityScore/100 × speedMultiplier × (reputation/500) × roleTier
 */
export async function calculatePoAW(
  _wallet: MeritiumWallet,
  _client: MeritiumClient,
  args: Record<string, any>
): Promise<CommandResult> {
  try {
    const validationResult = CommandSchemas.reputationPoaw.safeParse(args);
    if (!validationResult.success) {
      throw new ValidationError('Invalid parameters', {
        errors: validationResult.error.errors,
      });
    }

    const {
      baseReward,
      qualityScore,
      completionTime,
      taskDeadline,
      reputation,
      tier,
    } = validationResult.data;

    // 计算各个系数 / Calculate coefficients

    // 质量系数 / Quality multiplier (0-100)
    const qualityMultiplier = qualityScore / 100;

    // 速度系数 / Speed multiplier
    // 如果在截止前完成，获得额外奖励
    // If completed before deadline, get bonus
    const timeUsedRatio = completionTime / taskDeadline;
    let speedMultiplier = 1.0;
    if (timeUsedRatio < 0.5) {
      speedMultiplier = 1.5; // 用时少于一半 / Used less than half time
    } else if (timeUsedRatio < 0.75) {
      speedMultiplier = 1.25; // 用时 50-75% / Used 50-75%
    } else if (timeUsedRatio < 1.0) {
      speedMultiplier = 1.0; // 按时完成 / Completed on time
    } else {
      speedMultiplier = 0.5; // 逾期完成 / Completed late
    }

    // 声誉系数 / Reputation multiplier
    const reputationMultiplier = reputation / 500;

    // 角色乘数 / Role multiplier based on tier
    const roleMultipliers: { [key: number]: number } = {
      1: 1.0,
      2: 1.5,
      3: 2.2,
      4: 3.5,
    };
    const roleMultiplier = roleMultipliers[tier] || 1.0;

    // 计算最终奖励 / Calculate final reward
    const baseRewardBig = BigInt(baseReward);
    const finalReward = baseRewardBig *
      BigInt(Math.floor(qualityMultiplier * 100)) /
      BigInt(100) *
      BigInt(Math.floor(speedMultiplier * 100)) /
      BigInt(100) *
      BigInt(Math.floor(reputationMultiplier * 100)) /
      BigInt(100) *
      BigInt(Math.floor(roleMultiplier * 100)) /
      BigInt(100);

    const result: PoAWReward = {
      finalReward,
      qualityMultiplier,
      speedMultiplier,
      reputationMultiplier,
      roleMultiplier,
      details: {
        baseReward: Formatter.formatMTC(baseRewardBig),
        qualityScore: qualityScore,
        completionTime: `${(completionTime / 3600).toFixed(1)} hours`,
        taskDeadline: `${(taskDeadline / 3600).toFixed(1)} hours`,
        reputation: reputation,
        tier: Formatter.formatTier(tier),
      },
    };

    return {
      success: true,
      command: 'reputation:poaw',
      data: {
        estimate: {
          baseReward: Formatter.formatMTC(baseRewardBig),
          qualityCoeff: `${(qualityMultiplier * 100).toFixed(1)}%`,
          speedCoeff: `${(speedMultiplier * 100).toFixed(0)}%`,
          reputationCoeff: `${(reputationMultiplier * 100).toFixed(1)}%`,
          roleCoeff: `${(roleMultiplier * 100).toFixed(0)}%`,
          finalReward: Formatter.formatMTC(result.finalReward),
        },
        breakdown: {
          quality: `${qualityScore}/100 quality score`,
          speed: speedMultiplier > 1 ? 'Bonus: Early completion' : 'Standard speed',
          reputation: `Tier ${tier} agent with ${reputation} reputation`,
          tier: Formatter.formatTier(tier),
        },
      },
      message: `Estimated reward: ${Formatter.formatMTC(result.finalReward)} MTC`,
      timestamp: Math.floor(Date.now() / 1000),
    };
  } catch (error) {
    throw error;
  }
}
