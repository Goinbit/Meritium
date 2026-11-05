/**
 * Slash Manager Module / 惩罚管理模块
 * Agent 惩罚机制 - 四级惩罚系统
 * Agent slash mechanism - four-level penalty system
 */

import { ethers } from "ethers";
import { MeritiumClient } from "../client";
import { SlashLevel, SlashRecord } from "../types";
import SlashManagerABI from "../abis/SlashManager.json";

/**
 * Slash 模块类 / Slash Module Class
 * 处理 Agent 的惩罚、质押没收和禁用
 * Handles Agent penalty, stake slashing, and banning
 */
export class SlashModule {
  private contract: ethers.Contract;

  // 惩罚比例（百分比） / Slash percentages
  private static readonly SLASH_PERCENTAGES = {
    [SlashLevel.MINOR]: 1,       // 1% - 轻微违规 / Minor
    [SlashLevel.MEDIUM]: 10,     // 10% - 任务造假 / Medium
    [SlashLevel.MAJOR]: 30,      // 30% - 重复造假 / Major
    [SlashLevel.CRITICAL]: 100,  // 100% - 攻击网络 / Critical
  };

  /**
   * 构造函数 / Constructor
   *
   * @param client Meritium SDK 客户端 / MeritiumClient instance
   */
  constructor(client: MeritiumClient) {
    const config = client.getConfig();
    const slashManagerAddress = config.contracts.slashManager;

    const signerOrProvider = client.getSigner() || client.getProvider();
    if (!signerOrProvider) {
      throw new Error("Provider or Signer must be initialized");
    }

    this.contract = new ethers.Contract(
      slashManagerAddress,
      SlashManagerABI,
      signerOrProvider
    );
  }

  /**
   * 执行惩罚 / Execute slash
   * 只有授权的管理员可以调用
   * Only authorized admin can call
   *
   * @param agentId Agent ID
   * @param level 惩罚等级 / Slash level (MINOR/MEDIUM/MAJOR/CRITICAL)
   * @param reason 惩罚原因 / Reason for slash
   * @returns 交易响应 / Transaction response
   *
   * @example
   * ```typescript
   * const tx = await slash.slash(
   *   agentId,
   *   SlashLevel.MEDIUM,
   *   "Task fraud detected"
   * );
   * await tx.wait();
   * ```
   */
  public async slash(
    agentId: string,
    level: SlashLevel,
    reason: string
  ): Promise<ethers.TransactionResponse | null> {
    try {
      if (!Object.values(SlashLevel).includes(level)) {
        throw new Error("Invalid slash level");
      }

      const tx = await this.contract.slash(agentId, level, reason);
      return tx;
    } catch (error) {
      throw new Error(`Failed to slash agent: ${(error as Error).message}`);
    }
  }

  /**
   * 获取惩罚历史 / Get slash history
   * 返回 Agent 的所有惩罚记录
   * Returns all slash records for Agent
   *
   * @param agentId Agent ID
   * @returns 惩罚记录数组 / Array of slash records
   *
   * @example
   * ```typescript
   * const history = await slash.getSlashHistory(agentId);
   * history.forEach(record => {
   *   console.log(`Level ${record.level}: ${record.reason}`);
   * });
   * ```
   */
  public async getSlashHistory(agentId: string): Promise<SlashRecord[]> {
    try {
      const records = await this.contract.getSlashHistory(agentId);
      return records.map((record: Record<string, unknown>) => ({
        agentId: String(record.agentId),
        level: record.level as SlashLevel,
        slashedAmount: BigInt(record.slashedAmount as string | number),
        timestamp: Number(record.timestamp),
        reason: String(record.reason),
        executed: Boolean(record.executed),
      }));
    } catch (error) {
      throw new Error(
        `Failed to fetch slash history: ${(error as Error).message}`
      );
    }
  }

  /**
   * 获取惩罚金额 / Get slash amount for level
   * 计算特定惩罚等级的没收金额
   * Calculates slashed amount for a level
   *
   * @param agentId Agent ID
   * @param level 惩罚等级 / Slash level
   * @returns 没收金额（wei） / Slashed amount in wei
   */
  public async getSlashAmount(
    agentId: string,
    level: SlashLevel
  ): Promise<bigint> {
    try {
      const amount = await this.contract.getSlashAmount(agentId, level);
      return BigInt(amount);
    } catch (error) {
      throw new Error(
        `Failed to calculate slash amount: ${(error as Error).message}`
      );
    }
  }

  /**
   * 检查是否被禁用 / Check if Agent is banned
   * CRITICAL 级别惩罚导致禁用
   * CRITICAL level slash results in ban
   *
   * @param agentId Agent ID
   * @returns 是否被禁用 / Whether banned
   */
  public async isBanned(agentId: string): Promise<boolean> {
    try {
      return await this.contract.isBanned(agentId);
    } catch (error) {
      throw new Error(`Failed to check ban status: ${(error as Error).message}`);
    }
  }

  /**
   * 获取惩罚统计 / Get slash statistics
   * 包括总没收金额、惩罚次数、禁用状态
   * Includes total slashed, count, and ban status
   *
   * @param agentId Agent ID
   * @returns 包含统计数据的对象 / Statistics object
   *
   * @example
   * ```typescript
   * const stats = await slash.getSlashStats(agentId);
   * console.log(`Total slashed: ${stats.totalSlashed}`);
   * console.log(`Number of slashes: ${stats.slashCount}`);
   * console.log(`Banned: ${stats.isBanned}`);
   * ```
   */
  public async getSlashStats(
    agentId: string
  ): Promise<{
    totalSlashed: bigint;
    slashCount: number;
    isBanned: boolean;
  }> {
    try {
      const stats = await this.contract.getSlashStats(agentId);
      return {
        totalSlashed: BigInt(stats.totalSlashed),
        slashCount: Number(stats.slashCount),
        isBanned: stats.isBanned,
      };
    } catch (error) {
      throw new Error(
        `Failed to fetch slash stats: ${(error as Error).message}`
      );
    }
  }

  /**
   * 离线计算惩罚金额 / Calculate slash amount offline
   * 用于 UI 预估，无需链调用
   * For UI estimation without chain call
   *
   * @param stakedAmount 质押金额（wei） / Staked amount in wei
   * @param level 惩罚等级 / Slash level
   * @returns 没收金额（wei） / Slashed amount in wei
   *
   * @example
   * ```typescript
   * const slashed = SlashModule.calculateSlashAmount(
   *   ethers.parseEther("2000"),
   *   SlashLevel.MEDIUM  // 10%
   * );
   * // Returns 200 MTC (wei)
   * ```
   */
  public static calculateSlashAmount(
    stakedAmount: bigint,
    level: SlashLevel
  ): bigint {
    const percentage = SlashModule.SLASH_PERCENTAGES[level];
    return (stakedAmount * BigInt(percentage)) / BigInt(100);
  }

  /**
   * 获取惩罚等级的百分比 / Get percentage for slash level
   *
   * @param level 惩罚等级 / Slash level
   * @returns 百分比 / Percentage (1, 10, 30, or 100)
   */
  public static getSlashPercentage(level: SlashLevel): number {
    return SlashModule.SLASH_PERCENTAGES[level];
  }

  /**
   * 获取人类可读的惩罚等级名称 / Get human-readable slash level name
   *
   * @param level 惩罚等级 / Slash level
   * @returns 等级名称 / Level name (MINOR, MEDIUM, MAJOR, CRITICAL)
   */
  public static getSlashLevelName(level: SlashLevel): string {
    switch (level) {
      case SlashLevel.MINOR:
        return "MINOR";
      case SlashLevel.MEDIUM:
        return "MEDIUM";
      case SlashLevel.MAJOR:
        return "MAJOR";
      case SlashLevel.CRITICAL:
        return "CRITICAL";
      default:
        return "UNKNOWN";
    }
  }

  /**
   * 监听 Agent 被惩罚事件 / Listen to Agent slashed events
   *
   * @param callback 回调函数 / Callback function
   * @returns 事件监听器 / Event listener
   */
  public onAgentSlashed(
    callback: (
      agentId: string,
      level: SlashLevel,
      amount: bigint,
      reason: string,
      timestamp: number
    ) => void
  ): (...args: unknown[]) => void {
    const listener = (...args: unknown[]) => {
      const [agentId, level, amount, reason, timestamp] = args as [string, number, bigint, string, number];
      callback(agentId, level as SlashLevel, BigInt(amount), reason, Number(timestamp));
    };
    void this.contract.on("AgentSlashed", listener);
    return listener;
  }

  /**
   * 监听 Agent 被禁用事件 / Listen to Agent banned events
   *
   * @param callback 回调函数 / Callback function
   * @returns 事件监听器 / Event listener
   */
  public onAgentBanned(
    callback: (agentId: string, timestamp: number) => void
  ): (...args: unknown[]) => void {
    const listener = (...args: unknown[]) => {
      const [agentId, timestamp] = args as [string, number];
      callback(agentId, Number(timestamp));
    };
    void this.contract.on("AgentBanned", listener);
    return listener;
  }

  /**
   * 停止监听事件 / Remove all event listeners
   */
  public removeAllListeners(): void {
    this.contract.removeAllListeners();
  }
}

export default SlashModule;
