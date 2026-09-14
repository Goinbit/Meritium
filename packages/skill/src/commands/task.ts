/**
 * 任务命令实现
 * Task Commands Implementation
 */

import { MeritiumWallet } from '../wallet';
import { MeritiumClient, TaskType } from '@meritium/sdk';

// Map CLI task-type strings to the SDK's TaskType enum.
const TASK_TYPE_MAP: Record<string, TaskType> = {
  compute: TaskType.Compute,
  data: TaskType.Data,
  verify: TaskType.Verification,
  creative: TaskType.Creative,
  coordination: TaskType.Coordination,
};
import { CommandResult, CommandSchemas, ValidationError } from '../types';
import * as Formatter from '../utils/formatter';

/**
 * task:create - 创建新任务
 * Create a new task
 */
export async function createTask(
  _wallet: MeritiumWallet,
  client: MeritiumClient,
  args: Record<string, any>
): Promise<CommandResult> {
  try {
    const validationResult = CommandSchemas.taskCreate.safeParse(args);
    if (!validationResult.success) {
      throw new ValidationError('Invalid parameters', {
        errors: validationResult.error.errors,
      });
    }

    // `description` is captured by validation but isn't passed on-chain
    // (TaskMarket stores only the hash); skip it in the destructure.
    const { type, title, baseReward, deadline } = validationResult.data;

    // Generate unique task ID
    const taskId = '0x' + Array.from(crypto.getRandomValues(new Uint8Array(32)))
      .map(b => b.toString(16).padStart(2, '0'))
      .join('');

    const rewardAmount = BigInt(baseReward) * BigInt(10 ** 18);

    // Call SDK to create task on-chain
    const txResponse = await client.tasks.createTask(taskId, TASK_TYPE_MAP[type], rewardAmount);
    const receipt = await txResponse.wait();

    if (!receipt) {
      throw new Error('Transaction failed - no receipt received');
    }

    return {
      success: true,
      command: 'task:create',
      data: {
        taskId,
        type,
        title,
        baseReward,
        formattedReward: Formatter.formatMTC(rewardAmount),
        deadline: Formatter.formatTimestamp(deadline),
        status: 'open',
        txHash: receipt.hash,
      },
      message: `Task created: ${title} | Reward: ${Formatter.formatMTC(rewardAmount)}`,
      timestamp: Math.floor(Date.now() / 1000),
    };
  } catch (error) {
    throw error;
  }
}

/**
 * task:list - 查询可领取的任务
 * List available tasks for assignment
 */
export async function listTasks(
  client: MeritiumClient,
  args: Record<string, any>
): Promise<CommandResult> {
  try {
    // `type`/`status` filters not yet wired through to SDK.tasks.list();
    // leave them in `args` for future plumbing.
    const page = args.page || 1;
    const pageSize = args.pageSize || 20;

    // Get open tasks from SDK
    const openTaskIds = await client.tasks.getOpenTasks();

    // Fetch details for each task
    const tasks = [];
    for (const taskId of openTaskIds.slice(0, pageSize)) {
      try {
        const taskInfo = await client.tasks.getTask(taskId);
        tasks.push(taskInfo);
      } catch (e) {
        // Skip tasks that fail to fetch
        continue;
      }
    }

    return {
      success: true,
      command: 'task:list',
      data: {
        page,
        pageSize,
        total: openTaskIds.length,
        tasks: tasks.map((t) => ({
          id: t.taskId,
          type: t.taskType,
          baseReward: Formatter.formatMTC(t.baseReward),
          status: t.status,
          creator: Formatter.formatAddress(t.creator),
        })),
      },
      message: `Found ${tasks.length} available tasks (page ${page} of ${Math.ceil(openTaskIds.length / pageSize)})`,
      timestamp: Math.floor(Date.now() / 1000),
    };
  } catch (error) {
    throw error;
  }
}

/**
 * task:detail - 获取任务详情
 * Get task details including PoAW reward estimation
 */
export async function getTaskDetail(
  client: MeritiumClient,
  args: Record<string, any>
): Promise<CommandResult> {
  try {
    const taskId = args.taskId;

    if (!taskId) {
      throw new ValidationError('taskId is required');
    }

    // Fetch task details from SDK
    const taskInfo = await client.tasks.getTask(taskId);

    // Estimate reward if we have agent context
    const estimatedReward = client.reputation.calculatePoAWScoreOffline(
      taskInfo.baseReward,
      90, // Assume good quality
      3600, // 1 hour completion
      7200, // 2 hour deadline
      500,  // Average reputation
      1.5   // Tier 2 multiplier
    );

    return {
      success: true,
      command: 'task:detail',
      data: {
        taskId: taskInfo.taskId,
        type: taskInfo.taskType,
        baseReward: Formatter.formatMTC(taskInfo.baseReward),
        status: taskInfo.status,
        creator: Formatter.formatAddress(taskInfo.creator),
        assignee: taskInfo.assignee ? Formatter.formatAddress(taskInfo.assignee) : 'Unassigned',
        qualityScore: taskInfo.qualityScore,
        poawEstimate: {
          quality: 'Expected 85-95 points for accurate work',
          speed: 'Bonus multiplier for faster completion',
          reputation: 'Reputation score affects reward',
          roleTier: 'Tier 2+ gets 1.5x+ multiplier',
          estimatedReward: Formatter.formatMTC(estimatedReward),
        },
      },
      message: 'Task details retrieved',
      timestamp: Math.floor(Date.now() / 1000),
    };
  } catch (error) {
    throw error;
  }
}

/**
 * task:assign - 领取任务
 * Assign task to current agent
 */
export async function assignTask(
  wallet: MeritiumWallet,
  client: MeritiumClient,
  args: Record<string, any>
): Promise<CommandResult> {
  try {
    const taskId = args.taskId;

    if (!taskId) {
      throw new ValidationError('taskId is required');
    }

    const agent = wallet.getAgentIdentity();
    if (!agent) {
      throw new ValidationError('No agent registered for this wallet');
    }

    // Claim the task from the Agent wallet. Creator-side assignment remains
    // available in the contract, but Skill mining uses self-accept.
    const txResponse = await client.tasks.acceptTask(taskId, agent.agentId);
    const receipt = await txResponse.wait();

    if (!receipt) {
      throw new Error('Transaction failed - no receipt received');
    }

    // Fetch updated task info
    const taskInfo = await client.tasks.getTask(taskId);

    return {
      success: true,
      command: 'task:assign',
      data: {
        taskId,
        status: 'assigned',
        baseReward: Formatter.formatMTC(taskInfo.baseReward),
        txHash: receipt.hash,
      },
      message: `Task ${taskId} accepted. Complete before deadline!`,
      timestamp: Math.floor(Date.now() / 1000),
    };
  } catch (error) {
    throw error;
  }
}

/**
 * task:complete - 提交任务完成
 * Submit task completion
 */
export async function completeTask(
  _wallet: MeritiumWallet,
  client: MeritiumClient,
  args: Record<string, any>
): Promise<CommandResult> {
  try {
    const validationResult = CommandSchemas.taskComplete.safeParse(args);
    if (!validationResult.success) {
      throw new ValidationError('Invalid parameters', {
        errors: validationResult.error.errors,
      });
    }

    const { taskId, result, resultHash, resultURI } = validationResult.data;
    const bytes32Pattern = /^0x[a-fA-F0-9]{64}$/;
    const zeroHash = `0x${'0'.repeat(64)}`;
    const normalizedHash =
      resultHash ??
      (typeof result === 'string' && bytes32Pattern.test(result) ? result : zeroHash);
    const normalizedURI =
      resultURI ??
      (typeof result === 'string' && !bytes32Pattern.test(result) ? result : '');

    // Call SDK to submit auditable result metadata and mark task completed.
    const txResponse = await client.tasks.submitTaskResult(
      taskId,
      normalizedHash,
      normalizedURI
    );
    const receipt = await txResponse.wait();

    if (!receipt) {
      throw new Error('Transaction failed - no receipt received');
    }

    return {
      success: true,
      command: 'task:complete',
      data: {
        taskId,
        status: 'submitted_for_verification',
        resultHash: normalizedHash,
        resultURI: normalizedURI,
        txHash: receipt.hash,
      },
      message: `Task ${taskId} result submitted for verification`,
      timestamp: Math.floor(Date.now() / 1000),
    };
  } catch (error) {
    throw error;
  }
}

/**
 * task:verify - 验证其他 Agent 的任务
 * Verify another agent's task (cross-verification)
 */
export async function verifyTask(
  _wallet: MeritiumWallet,
  client: MeritiumClient,
  args: Record<string, any>
): Promise<CommandResult> {
  try {
    const validationResult = CommandSchemas.taskVerify.safeParse(args);
    if (!validationResult.success) {
      throw new ValidationError('Invalid parameters', {
        errors: validationResult.error.errors,
      });
    }

    // qualityScore is supplied by the validation layer through `args`;
    // schema currently surfaces only {taskId, approved}, fall back to args.
    const { taskId, approved } = validationResult.data;
    const qualityScore: number | undefined = (args.qualityScore ?? undefined);

    // Call SDK to verify task with quality score
    const score = approved ? (qualityScore || 85) : 0;
    const txResponse = await client.tasks.verifyTask(taskId, score);
    const receipt = await txResponse.wait();

    if (!receipt) {
      throw new Error('Transaction failed - no receipt received');
    }

    // Estimate verification reward (typically 10% of base reward)
    const taskInfo = await client.tasks.getTask(taskId);
    const verificationReward = approved
      ? taskInfo.baseReward / BigInt(10)
      : BigInt(0);

    return {
      success: true,
      command: 'task:verify',
      data: {
        taskId,
        verified: approved,
        status: approved ? 'verified_approved' : 'verified_rejected',
        qualityScore: score,
        rewardForVerification: Formatter.formatMTC(verificationReward),
        txHash: receipt.hash,
      },
      message: `Task verification submitted: ${approved ? 'Approved' : 'Rejected'}`,
      timestamp: Math.floor(Date.now() / 1000),
    };
  } catch (error) {
    throw error;
  }
}

/**
 * task:my - 查询我的任务列表
 * Get my tasks (assigned, completed, verified)
 */
export async function getMyTasks(
  wallet: MeritiumWallet,
  client: MeritiumClient,
  args: Record<string, any>
): Promise<CommandResult> {
  try {
    const status = args.status; // 可选过滤: assigned|completed|verified / Optional filter
    const page = args.page || 1;
    const pageSize = args.pageSize || 20;

    const agent = wallet.getAgentIdentity();
    if (!agent) {
      throw new ValidationError('No agent registered for this wallet');
    }

    // Call SDK to get agent's tasks
    const taskIds = await client.tasks.getTasksByAgent(agent.agentId);

    // Fetch details for each task
    const tasks = [];
    for (const taskId of taskIds.slice((page - 1) * pageSize, page * pageSize)) {
      try {
        const taskInfo = await client.tasks.getTask(taskId);

        // Filter by status if specified
        if (status && taskInfo.status !== status) {
          continue;
        }

        tasks.push(taskInfo);
      } catch (e) {
        // Skip tasks that fail to fetch
        continue;
      }
    }

    return {
      success: true,
      command: 'task:my',
      data: {
        page,
        pageSize,
        total: taskIds.length,
        tasks: tasks.map((t) => ({
          id: t.taskId,
          type: t.taskType,
          status: t.status,
          baseReward: Formatter.formatMTC(t.baseReward),
          qualityScore: t.qualityScore,
        })),
      },
      message: `${tasks.length} tasks in progress`,
      timestamp: Math.floor(Date.now() / 1000),
    };
  } catch (error) {
    throw error;
  }
}
