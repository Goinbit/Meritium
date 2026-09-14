/**
 * Meritium SDK Event System / Meritium SDK 事件系统
 * 统一的事件监听和发出系统，用于链上事件的实时订阅
 * Unified event listening and emitting system for real-time chain event subscription
 */

import { ethers } from "ethers";
import { MeritiumClient } from "./client";
import { NetworkError } from "./errors";

/**
 * Meritium 链上事件的基础接口 / Base interface for Meritium chain events
 */
export interface MeritiumEvent {
  /**
   * 事件名称 / Event name
   */
  eventName: string;

  /**
   * 事件发生的区块号 / Block number where event occurred
   */
  blockNumber: number;

  /**
   * 交易哈希 / Transaction hash
   */
  txHash: string;

  /**
   * 事件日志索引 / Log index in the transaction
   */
  logIndex: number;

  /**
   * 事件发生时间戳 / Event timestamp
   */
  timestamp: number;

  /**
   * 事件数据 / Event data
   */
  data: Record<string, unknown>;
}

/**
 * Agent 注册事件 / Agent Registered Event
 */
export interface AgentRegisteredEvent extends MeritiumEvent {
  eventName: "AgentRegistered";
  data: {
    agentId: string;
    masterWallet: string;
    tier: number;
    stakedAmount: bigint;
  };
}

/**
 * 任务创建事件 / Task Created Event
 */
export interface TaskCreatedEvent extends MeritiumEvent {
  eventName: "TaskCreated";
  data: {
    taskId: string;
    taskType: number;
    creator: string;
    baseReward: bigint;
  };
}

/**
 * 任务完成事件 / Task Completed Event
 */
export interface TaskCompletedEvent extends MeritiumEvent {
  eventName: "TaskCompleted";
  data: {
    taskId: string;
    assignee: string;
    qualityScore: number;
    finalReward: bigint;
  };
}

/**
 * 奖励铸造事件 / Reward Minted Event
 */
export interface RewardMintedEvent extends MeritiumEvent {
  eventName: "RewardMinted";
  data: {
    agentId: string;
    amount: bigint;
    reason: string;
  };
}

/**
 * Agent 被惩罚事件 / Agent Slashed Event
 */
export interface AgentSlashedEvent extends MeritiumEvent {
  eventName: "AgentSlashed";
  data: {
    agentId: string;
    level: number;
    slashedAmount: bigint;
    reason: string;
  };
}

/**
 * DAO 提案创建事件 / Proposal Created Event
 */
export interface ProposalCreatedEvent extends MeritiumEvent {
  eventName: "ProposalCreated";
  data: {
    proposalId: number;
    proposerAgentId: string;
    title: string;
    startBlock: number;
    endBlock: number;
  };
}

/**
 * 转账到主钱包事件 / Transfer to Master Event
 */
export interface TransferToMasterEvent extends MeritiumEvent {
  eventName: "TransferToMaster";
  data: {
    subWallet: string;
    masterWallet: string;
    amount: bigint;
  };
}

/**
 * 事件过滤器 / Event Filter
 */
export interface EventFilter {
  /**
   * 事件名称，可选 / Event name, optional
   */
  eventName?: string;

  /**
   * 涉及的地址，可选 / Involved address, optional
   */
  address?: string;

  /**
   * 涉及的 Agent ID，可选 / Involved Agent ID, optional
   */
  agentId?: string;
}

/**
 * 事件回调函数类型 / Event callback function type
 */
export type EventCallback<T extends MeritiumEvent = MeritiumEvent> = (event: T) => void | Promise<void>;

/**
 * 取消订阅函数 / Unsubscribe function
 */
export type Unsubscribe = () => void;

/**
 * Meritium 事件发射器 / Meritium Event Emitter
 * 管理所有链上事件的订阅和监听
 * Manages all on-chain event subscriptions and listening
 */
export class MeritiumEventEmitter {
  private provider: ethers.Provider | null;

  /**
   * 事件监听器映射 / Event listener mapping
   */
  private listeners: Map<string, Set<EventCallback>> = new Map();

  /**
   * 轮询间隔（毫秒） / Polling interval (milliseconds)
   */
  private pollingInterval: number = 5000;

  /**
   * 轮询任务 ID / Polling task ID
   */
  private pollingTimer: NodeJS.Timeout | null = null;

  /**
   * 最后检查的区块号 / Last checked block number
   */
  private lastCheckedBlock: number = 0;

  /**
   * 构造函数 / Constructor
   *
   * @param client Meritium SDK 客户端 / Meritium SDK client
   */
  constructor(client: MeritiumClient) {
    void client;
    this.provider = client.getProvider();
  }

  /**
   * 订阅 Agent 注册事件 / Subscribe to Agent Registered events
   *
   * @param callback 回调函数 / Callback function
   * @returns 取消订阅函数 / Unsubscribe function
   */
  public onAgentRegistered(callback: EventCallback<AgentRegisteredEvent>): Unsubscribe {
    return this.on("AgentRegistered", callback as EventCallback<MeritiumEvent>);
  }

  /**
   * 订阅任务创建事件 / Subscribe to Task Created events
   *
   * @param callback 回调函数 / Callback function
   * @returns 取消订阅函数 / Unsubscribe function
   */
  public onTaskCreated(callback: EventCallback<TaskCreatedEvent>): Unsubscribe {
    return this.on("TaskCreated", callback as EventCallback<MeritiumEvent>);
  }

  /**
   * 订阅任务完成事件 / Subscribe to Task Completed events
   *
   * @param callback 回调函数 / Callback function
   * @returns 取消订阅函数 / Unsubscribe function
   */
  public onTaskCompleted(callback: EventCallback<TaskCompletedEvent>): Unsubscribe {
    return this.on("TaskCompleted", callback as EventCallback<MeritiumEvent>);
  }

  /**
   * 订阅奖励铸造事件 / Subscribe to Reward Minted events
   *
   * @param callback 回调函数 / Callback function
   * @returns 取消订阅函数 / Unsubscribe function
   */
  public onRewardMinted(callback: EventCallback<RewardMintedEvent>): Unsubscribe {
    return this.on("RewardMinted", callback as EventCallback<MeritiumEvent>);
  }

  /**
   * 订阅 Agent 被惩罚事件 / Subscribe to Agent Slashed events
   *
   * @param callback 回调函数 / Callback function
   * @returns 取消订阅函数 / Unsubscribe function
   */
  public onAgentSlashed(callback: EventCallback<AgentSlashedEvent>): Unsubscribe {
    return this.on("AgentSlashed", callback as EventCallback<MeritiumEvent>);
  }

  /**
   * 订阅 DAO 提案创建事件 / Subscribe to Proposal Created events
   *
   * @param callback 回调函数 / Callback function
   * @returns 取消订阅函数 / Unsubscribe function
   */
  public onProposalCreated(callback: EventCallback<ProposalCreatedEvent>): Unsubscribe {
    return this.on("ProposalCreated", callback as EventCallback<MeritiumEvent>);
  }

  /**
   * 订阅转账到主钱包事件 / Subscribe to Transfer to Master events
   *
   * @param callback 回调函数 / Callback function
   * @returns 取消订阅函数 / Unsubscribe function
   */
  public onTransferToMaster(callback: EventCallback<TransferToMasterEvent>): Unsubscribe {
    return this.on("TransferToMaster", callback as EventCallback<MeritiumEvent>);
  }

  /**
   * 订阅所有 Meritium 事件 / Subscribe to all Meritium events
   *
   * @param callback 回调函数 / Callback function
   * @returns 取消订阅函数 / Unsubscribe function
   */
  public onAll(callback: EventCallback<MeritiumEvent>): Unsubscribe {
    return this.on("*", callback);
  }

  /**
   * 内部方法：订阅特定事件 / Internal method: Subscribe to specific event
   *
   * @param eventName 事件名称 / Event name
   * @param callback 回调函数 / Callback function
   * @returns 取消订阅函数 / Unsubscribe function
   */
  private on(eventName: string, callback: EventCallback): Unsubscribe {
    // 确保监听器集合存在 / Ensure listener set exists
    if (!this.listeners.has(eventName)) {
      this.listeners.set(eventName, new Set());
    }

    // 添加监听器 / Add listener
    const listeners = this.listeners.get(eventName)!;
    listeners.add(callback);

    // 如果这是首个监听器，开始轮询 / Start polling if this is the first listener
    if (this.listeners.size === 1 && !this.pollingTimer) {
      this.startPolling();
    }

    // 返回取消订阅函数 / Return unsubscribe function
    return () => {
      listeners.delete(callback);

      // 如果没有监听器了，停止轮询 / Stop polling if no more listeners
      if (listeners.size === 0) {
        this.listeners.delete(eventName);
      }

      if (this.listeners.size === 0) {
        this.stopPolling();
      }
    };
  }

  /**
   * 发出事件 / Emit event
   *
   * @param event 事件对象 / Event object
   */
  // Currently unused — wiring is added once contract-side subscriptions
  // are hooked. Marked `protected` so TypeScript's noUnusedLocals stops
  // flagging it (subclass overrides count as usage).
  protected async _emit(event: MeritiumEvent): Promise<void> {
    // 发送给特定事件的监听器 / Send to specific event listeners
    const listeners = this.listeners.get(event.eventName);
    if (listeners) {
      for (const callback of listeners) {
        try {
          await callback(event);
        } catch (error) {
          console.error(`Error in event listener for ${event.eventName}:`, error);
        }
      }
    }

    // 发送给所有事件的监听器 / Send to all event listeners
    const allListeners = this.listeners.get("*");
    if (allListeners) {
      for (const callback of allListeners) {
        try {
          await callback(event);
        } catch (error) {
          console.error("Error in all event listener:", error);
        }
      }
    }
  }

  /**
   * 开始轮询事件 / Start polling for events
   */
  private startPolling(): void {
    if (this.pollingTimer) {
      return;
    }

    this.pollingTimer = setInterval(() => {
      this.pollEvents().catch((error) => {
        console.error("Error polling events:", error);
      });
    }, this.pollingInterval);
  }

  /**
   * 停止轮询事件 / Stop polling for events
   */
  private stopPolling(): void {
    if (this.pollingTimer) {
      clearInterval(this.pollingTimer);
      this.pollingTimer = null;
    }
  }

  /**
   * 轮询一次事件 / Poll events once
   */
  private async pollEvents(): Promise<void> {
    if (!this.provider) {
      throw new NetworkError("Provider not initialized");
    }

    try {
      const currentBlock = await this.provider.getBlockNumber();

      // 从上次检查的区块之后开始查询 / Query from the block after last checked
      if (this.lastCheckedBlock < currentBlock) {
        // 这里应该实现实际的事件查询逻辑
        // 根据你的合约 ABI 获取具体事件
        // Implement actual event query logic here
        // Get specific events based on your contract ABI

        this.lastCheckedBlock = currentBlock;
      }
    } catch (error) {
      throw new NetworkError(
        `Failed to poll events: ${error instanceof Error ? error.message : String(error)}`
      );
    }
  }

  /**
   * 查询历史事件 / Query historical events
   *
   * @param filter 事件过滤器 / Event filter
   * @param fromBlock 起始区块 / From block
   * @param toBlock 结束区块 / To block
   * @returns 事件列表 / Event list
   */
  public async queryEvents(
    _filter: EventFilter,
    fromBlock: number,
    toBlock: number
  ): Promise<MeritiumEvent[]> {
    if (!this.provider) {
      throw new NetworkError("Provider not initialized");
    }

    if (fromBlock > toBlock) {
      throw new Error("fromBlock must be less than or equal to toBlock");
    }

    try {
      // 这里应该根据合约 ABI 查询具体的事件
      // Implement actual event query based on contract ABI
      // 返回空列表作为示例 / Return empty list as example
      return [];
    } catch (error) {
      throw new NetworkError(
        `Failed to query events: ${error instanceof Error ? error.message : String(error)}`
      );
    }
  }

  /**
   * 销毁事件发射器，清理所有监听器 / Destroy event emitter, clean up all listeners
   */
  public destroy(): void {
    this.stopPolling();
    this.listeners.clear();
  }

  /**
   * 设置轮询间隔 / Set polling interval
   *
   * @param intervalMs 间隔（毫秒） / Interval in milliseconds
   */
  public setPollingInterval(intervalMs: number): void {
    if (intervalMs < 1000) {
      throw new Error("Polling interval must be at least 1000ms");
    }

    this.pollingInterval = intervalMs;

    // 如果正在轮询，重新启动 / Restart polling if running
    if (this.pollingTimer) {
      this.stopPolling();
      this.startPolling();
    }
  }

  /**
   * 获取活跃的监听器数量 / Get number of active listeners
   *
   * @returns 监听器数量 / Number of listeners
   */
  public getListenerCount(): number {
    let count = 0;
    for (const listeners of this.listeners.values()) {
      count += listeners.size;
    }
    return count;
  }
}
