/**
 * Task 模块 / Task Module
 * 处理任务创建、分配、完成和验证
 * Handles task creation, assignment, completion, and verification
 */

import { ethers } from "ethers";
import { callMethod, getErrorMessage } from '../errors';
import { TaskInfo, TaskResult, TaskRewardSignal, TaskType, TaskStatus } from "../types";
import type { MeritiumClient } from "../client";
import TaskMarketABI from "../abis/TaskMarket.json";

/**
 * Task 模块类 / Task Module Class
 */
export class TaskModule {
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
        config.contracts.taskMarket,
        TaskMarketABI,
        signerOrProvider
      );
    }
    return this.contract;
  }

  /**
   * 创建新任务
   * Create a new task
   *
   * @param taskId 任务 ID / Task ID (32-byte hex string)
   * @param taskType 任务类型 / Task type
   * @param baseReward 基础奖励 / Base reward in wei
   * @returns 交易响应 / Transaction response
   *
   * @example
   * ```typescript
   * const taskId = '0x' + '01'.repeat(32);
   * const baseReward = ethers.parseEther('100'); // 100 MTC
   * const txResponse = await client.tasks.createTask(
   *   taskId,
   *   TaskType.Compute,
   *   baseReward
   * );
   * const receipt = await txResponse.wait();
   * ```
   */
  public async createTask(
    taskId: string,
    taskType: TaskType,
    baseReward: bigint
  ): Promise<ethers.TransactionResponse> {
    const signer = this.client.getSigner();
    if (!signer) {
      throw new Error("Signer not initialized. Cannot create task.");
    }

    // 验证任务 ID 格式 / Validate task ID format
    this.validateTaskId(taskId);

    // 验证任务类型 / Validate task type
    if (taskType < 0 || taskType > 4) {
      throw new Error("Invalid task type. Must be between 0 and 4");
    }

    // 验证奖励金额 / Validate reward amount
    if (baseReward <= 0n) {
      throw new Error("Base reward must be greater than zero");
    }

    const contract = this.getContract().connect(signer);

    try {
      const tx = await callMethod(contract, 'createTask', taskId, taskType, baseReward);
      return tx as ethers.TransactionResponse;
    } catch (error: unknown) {
      throw new Error(
        `Failed to create task: ${getErrorMessage(error)}`
      );
    }
  }

  /**
   * 分配任务给 Agent
   * Assign task to an Agent
   *
   * @param taskId 任务 ID / Task ID (32-byte hex string)
   * @param agentId 被分配的 Agent ID / Agent to assign to (32-byte hex string)
   * @returns 交易响应 / Transaction response
   *
   * @example
   * ```typescript
   * const taskId = '0x' + '01'.repeat(32);
   * const agentId = '0x' + '02'.repeat(32);
   * const txResponse = await client.tasks.assignTask(taskId, agentId);
   * const receipt = await txResponse.wait();
   * ```
   */
  public async assignTask(
    taskId: string,
    agentId: string
  ): Promise<ethers.TransactionResponse> {
    const signer = this.client.getSigner();
    if (!signer) {
      throw new Error("Signer not initialized. Cannot assign task.");
    }

    // 验证 ID 格式 / Validate ID formats
    this.validateTaskId(taskId);
    this.validateAgentId(agentId);

    const contract = this.getContract().connect(signer);

    try {
      const tx = await callMethod(contract, 'assignTask', taskId, agentId);
      return tx as ethers.TransactionResponse;
    } catch (error: unknown) {
      throw new Error(
        `Failed to assign task: ${getErrorMessage(error)}`
      );
    }
  }

  /**
   * Agent 自助领取开放任务
   * Agent self-accepts an open task
   *
   * @param taskId 任务 ID / Task ID (32-byte hex string)
   * @param agentId 领取任务的 Agent ID / Claiming Agent ID (32-byte hex string)
   * @returns 交易响应 / Transaction response
   */
  public async acceptTask(
    taskId: string,
    agentId: string
  ): Promise<ethers.TransactionResponse> {
    const signer = this.client.getSigner();
    if (!signer) {
      throw new Error("Signer not initialized. Cannot accept task.");
    }

    this.validateTaskId(taskId);
    this.validateAgentId(agentId);

    const contract = this.getContract().connect(signer);

    try {
      const tx = await callMethod(contract, 'acceptTask', taskId, agentId);
      return tx as ethers.TransactionResponse;
    } catch (error: unknown) {
      throw new Error(
        `Failed to accept task: ${getErrorMessage(error)}`
      );
    }
  }

  /**
   * Agent 完成任务
   * Mark task as completed by Agent
   *
   * @param taskId 任务 ID / Task ID (32-byte hex string)
   * @returns 交易响应 / Transaction response
   */
  public async completeTask(taskId: string): Promise<ethers.TransactionResponse> {
    const signer = this.client.getSigner();
    if (!signer) {
      throw new Error("Signer not initialized. Cannot complete task.");
    }

    // 验证任务 ID 格式 / Validate task ID format
    this.validateTaskId(taskId);

    const contract = this.getContract().connect(signer);

    try {
      const tx = await callMethod(contract, 'completeTask', taskId);
      return tx as ethers.TransactionResponse;
    } catch (error: unknown) {
      throw new Error(
        `Failed to complete task: ${getErrorMessage(error)}`
      );
    }
  }

  /**
   * Agent 提交任务结果元数据
   * Submit task result metadata
   *
   * @param taskId 任务 ID / Task ID (32-byte hex string)
   * @param resultHash 结果哈希 / Result hash (bytes32, zero hash allowed when URI is set)
   * @param resultURI 结果 URI / Result URI
   * @returns 交易响应 / Transaction response
   */
  public async submitTaskResult(
    taskId: string,
    resultHash: string,
    resultURI: string
  ): Promise<ethers.TransactionResponse> {
    const signer = this.client.getSigner();
    if (!signer) {
      throw new Error("Signer not initialized. Cannot submit task result.");
    }

    this.validateTaskId(taskId);
    this.validateBytes32(resultHash, "result hash");

    if (resultHash === this.zeroBytes32() && resultURI.trim().length === 0) {
      throw new Error("Task result requires a non-zero hash or non-empty URI");
    }

    const contract = this.getContract().connect(signer);

    try {
      const tx = await callMethod(contract, 'submitTaskResult', taskId, resultHash, resultURI);
      return tx as ethers.TransactionResponse;
    } catch (error: unknown) {
      throw new Error(
        `Failed to submit task result: ${getErrorMessage(error)}`
      );
    }
  }

  /**
   * 验证任务完成情况
   * Verify task completion and assign quality score
   *
   * @param taskId 任务 ID / Task ID (32-byte hex string)
   * @param qualityScore 质量分 (0-100) / Quality score (0-100)
   * @returns 交易响应 / Transaction response
   *
   * @example
   * ```typescript
   * const taskId = '0x' + '01'.repeat(32);
   * const qualityScore = 95; // 95/100
   * const txResponse = await client.tasks.verifyTask(taskId, qualityScore);
   * const receipt = await txResponse.wait();
   * ```
   */
  public async verifyTask(
    taskId: string,
    qualityScore: number
  ): Promise<ethers.TransactionResponse> {
    const signer = this.client.getSigner();
    if (!signer) {
      throw new Error("Signer not initialized. Cannot verify task.");
    }

    // 验证任务 ID 格式 / Validate task ID format
    this.validateTaskId(taskId);

    // 验证质量分 / Validate quality score
    if (qualityScore < 0 || qualityScore > 100) {
      throw new Error("Quality score must be between 0 and 100");
    }

    const contract = this.getContract().connect(signer);

    try {
      const tx = await callMethod(contract, 'verifyTask', taskId, qualityScore);
      return tx as ethers.TransactionResponse;
    } catch (error: unknown) {
      throw new Error(
        `Failed to verify task: ${getErrorMessage(error)}`
      );
    }
  }

  /**
   * 对任务提起争议
   * Dispute a task result
   *
   * @param taskId 任务 ID / Task ID (32-byte hex string)
   * @param reason 争议原因 / Dispute reason
   * @returns 交易响应 / Transaction response
   */
  public async disputeTask(
    taskId: string,
    reason: string
  ): Promise<ethers.TransactionResponse> {
    const signer = this.client.getSigner();
    if (!signer) {
      throw new Error("Signer not initialized. Cannot dispute task.");
    }

    // 验证任务 ID 格式 / Validate task ID format
    this.validateTaskId(taskId);

    // 验证原因 / Validate reason
    if (!reason || reason.trim().length === 0) {
      throw new Error("Dispute reason cannot be empty");
    }

    if (reason.length > 1024) {
      throw new Error("Dispute reason must be less than 1024 characters");
    }

    const contract = this.getContract().connect(signer);

    try {
      const tx = await callMethod(contract, 'disputeTask', taskId, reason);
      return tx as ethers.TransactionResponse;
    } catch (error: unknown) {
      throw new Error(
        `Failed to dispute task: ${getErrorMessage(error)}`
      );
    }
  }

  /**
   * 获取任务信息
   * Get task information
   *
   * @param taskId 任务 ID / Task ID (32-byte hex string)
   * @returns 任务信息结构 / Task information
   *
   * @example
   * ```typescript
   * const taskId = '0x' + '01'.repeat(32);
   * const taskInfo = await client.tasks.getTask(taskId);
   * console.log(`Task Status: ${taskInfo.status}`);
   * console.log(`Quality Score: ${taskInfo.qualityScore}`);
   * ```
   */
  public async getTask(taskId: string): Promise<TaskInfo> {
    const provider = this.client.getProvider();
    if (!provider) {
      throw new Error("Provider not initialized");
    }

    // 验证任务 ID 格式 / Validate task ID format
    this.validateTaskId(taskId);

    const contract = this.getContract();

    try {
      const taskInfo = await contract.getTask(taskId);
      return {
        taskId: taskInfo.taskId,
        taskType: taskInfo.taskType as TaskType,
        creator: taskInfo.creator,
        assignee: taskInfo.assignee,
        baseReward: BigInt(taskInfo.baseReward),
        status: taskInfo.status as TaskStatus,
        qualityScore: Number(taskInfo.qualityScore),
        createdAt: Number(taskInfo.createdAt),
        completedAt: Number(taskInfo.completedAt),
      };
    } catch (error: unknown) {
      throw new Error(
        `Failed to get task: ${getErrorMessage(error)}`
      );
    }
  }

  /**
   * 获取任务结果元数据
   * Get task result metadata
   *
   * @param taskId 任务 ID / Task ID (32-byte hex string)
   * @returns 任务结果元数据 / Task result metadata
   */
  public async getTaskResult(taskId: string): Promise<TaskResult> {
    const provider = this.client.getProvider();
    if (!provider) {
      throw new Error("Provider not initialized");
    }

    this.validateTaskId(taskId);

    const contract = this.getContract();

    try {
      const [resultHash, resultURI, submittedAt] = await contract.getTaskResult(taskId);
      return {
        taskId,
        resultHash,
        resultURI,
        submittedAt: Number(submittedAt),
      };
    } catch (error: unknown) {
      throw new Error(
        `Failed to get task result: ${getErrorMessage(error)}`
      );
    }
  }

  /**
   * 获取所有待分配任务
   * Get all open (unassigned) tasks
   *
   * @returns 开放任务 ID 数组 / Array of open task IDs
   *
   * @example
   * ```typescript
   * const openTasks = await client.tasks.getOpenTasks();
   * console.log(`Found ${openTasks.length} open tasks`);
   * ```
   */
  public async getOpenTasks(): Promise<string[]> {
    const provider = this.client.getProvider();
    if (!provider) {
      throw new Error("Provider not initialized");
    }

    const contract = this.getContract();

    try {
      return await contract.getOpenTasks();
    } catch (error: unknown) {
      throw new Error(
        `Failed to get open tasks: ${getErrorMessage(error)}`
      );
    }
  }

  /**
   * 获取 Agent 被分配的任务
   * Get tasks assigned to a specific Agent
   *
   * @param agentId Agent ID (32-byte hex string)
   * @returns 任务 ID 数组 / Array of task IDs
   */
  public async getTasksByAgent(agentId: string): Promise<string[]> {
    const provider = this.client.getProvider();
    if (!provider) {
      throw new Error("Provider not initialized");
    }

    // 验证 Agent ID 格式 / Validate Agent ID format
    this.validateAgentId(agentId);

    // Query TaskAssigned events for this agent to find their tasks
    const contract = this.client.getContract('TaskMarket');
    if (!contract) {
      throw new Error("TaskMarket contract not initialized");
    }

    try {
      const filter = contract.filters.TaskAssigned?.(null, agentId);
      if (filter) {
        const events = await contract.queryFilter(filter, -10000);
        return events.map((e) => (e as { args?: { taskId?: { toString(): string } } }).args?.taskId?.toString() ?? '');
      }
    } catch {
      // Event querying not supported, fall through
    }

    // Fallback: return empty if event querying unavailable
    return [];
  }

  /**
   * 计算任务的预估奖励 / Estimate task reward
   *
   * @param taskType 任务类型 / Task type
   * @returns 预估奖励 / Estimated reward in wei
   */
  public estimateReward(taskType: TaskType): bigint {
    // 基于任务类型的预估奖励 / Estimated rewards based on task type
    const baseRewards: Record<TaskType, bigint> = {
      [TaskType.Compute]: ethers.parseEther("100"),      // 计算任务 / Compute
      [TaskType.Data]: ethers.parseEther("50"),          // 数据任务 / Data
      [TaskType.Verification]: ethers.parseEther("75"),  // 验证任务 / Verification
      [TaskType.Creative]: ethers.parseEther("150"),     // 创意任务 / Creative
      [TaskType.Coordination]: ethers.parseEther("80"),  // 协调任务 / Coordination
    };

    return baseRewards[taskType] || ethers.parseEther("50");
  }

  /**
   * 监听任务创建事件 / Listen for task created events
   *
   * @param callback 回调函数 / Callback function
   * @returns 事件监听器 / Event listener
   */
  public onTaskCreated(
    callback: (taskId: string, taskType: number, creator: string, baseReward: bigint) => void
  ): (...args: unknown[]) => void {
    const contract = this.getContract();
    const listener = (...args: unknown[]) => {
      const [taskId, taskType, creator, baseReward] = args as [string, number, string, bigint];
      callback(taskId, Number(taskType), creator, BigInt(baseReward));
    };

    contract.on("TaskCreated", listener);
    return listener;
  }

  /**
   * 监听任务完成事件 / Listen for task completed events
   *
   * @param callback 回调函数 / Callback function
   * @returns 事件监听器 / Event listener
   */
  public onTaskCompleted(
    callback: (taskId: string, agentId: string, completionTime: number) => void
  ): (...args: unknown[]) => void {
    const contract = this.getContract();
    const listener = (...args: unknown[]) => {
      const [taskId, agentId, completionTime] = args as [string, string, number];
      callback(taskId, agentId, Number(completionTime));
    };

    contract.on("TaskCompleted", listener);
    return listener;
  }

  /**
   * 监听任务结果提交事件 / Listen for task result submitted events
   *
   * @param callback 回调函数 / Callback function
   * @returns 事件监听器 / Event listener
   */
  public onTaskResultSubmitted(
    callback: (taskId: string, agentId: string, resultHash: string, resultURI: string) => void
  ): (...args: unknown[]) => void {
    const contract = this.getContract();
    const listener = (...args: unknown[]) => {
      const [taskId, agentId, resultHash, resultURI] = args as [string, string, string, string];
      callback(taskId, agentId, resultHash, resultURI);
    };

    contract.on("TaskResultSubmitted", listener);
    return listener;
  }

  /**
   * 监听任务验证事件 / Listen for task verified events
   *
   * @param callback 回调函数 / Callback function
   * @returns 事件监听器 / Event listener
   */
  public onTaskVerified(
    callback: (taskId: string, agentId: string, qualityScore: number) => void
  ): (...args: unknown[]) => void {
    const contract = this.getContract();
    const listener = (...args: unknown[]) => {
      const [taskId, agentId, qualityScore] = args as [string, string, number];
      callback(taskId, agentId, Number(qualityScore));
    };

    contract.on("TaskVerified", listener);
    return listener;
  }

  /**
   * 监听任务奖励信号事件 / Listen for task reward signal events
   *
   * @param callback 回调函数 / Callback function
   * @returns 事件监听器 / Event listener
   */
  public onTaskRewardSignal(
    callback: (signal: TaskRewardSignal) => void
  ): (...args: unknown[]) => void {
    const contract = this.getContract();
    const listener = (...args: unknown[]) => {
      const [
        taskId,
        agentId,
        baseReward,
        qualityScore,
        createdAt,
        completedAt,
        resultHash,
        resultURI,
      ] = args as [string, string, bigint, number, number, number, string, string];

      callback({
        taskId,
        agentId,
        baseReward: BigInt(baseReward),
        qualityScore: Number(qualityScore),
        createdAt: Number(createdAt),
        completedAt: Number(completedAt),
        resultHash,
        resultURI,
      });
    };

    contract.on("TaskRewardSignal", listener);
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
   * 验证任务 ID 格式 / Validate task ID format
   * 任务 ID 应该是 32 字节的十六进制字符串
   *
   * @param taskId 任务 ID
   */
  private validateTaskId(taskId: string): void {
    this.validateBytes32(taskId, "task ID");
  }

  /**
   * 验证 Agent ID 格式 / Validate Agent ID format
   *
   * @param agentId Agent ID
   */
  private validateAgentId(agentId: string): void {
    this.validateBytes32(agentId, "Agent ID");
  }

  private validateBytes32(value: string, label: string): void {
    if (!/^0x[a-fA-F0-9]{64}$/.test(value)) {
      throw new Error(
        `Invalid ${label} format. Must be a 32-byte hex string (0x...)`
      );
    }
  }

  private zeroBytes32(): string {
    return `0x${"0".repeat(64)}`;
  }
}
