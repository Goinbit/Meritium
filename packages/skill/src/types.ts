/**
 * Meritium Skill 类型定义
 * Type definitions for Meritium Skill
 */

import { z } from 'zod';

/**
 * 技能配置 / Skill Configuration
 */
export interface SkillConfig {
  /** RPC 节点 URL / RPC node URL */
  rpcUrl: string;

  /** Keystore 存储路径（可选） / Keystore path (optional) */
  keystorePath?: string;

  /** 智能合约地址映射 / Contract addresses mapping */
  contracts: ContractAddresses;

  /** 网络配置 / Network configuration */
  network?: NetworkConfig;
}

/**
 * 网络配置 / Network Configuration
 */
export interface NetworkConfig {
  /** Chain ID（manifest 对齐：devnet 20260401 / mainnet 888）/ Chain ID (manifest-aligned) */
  chainId: number;

  /** 网络名称 / Network name */
  name: string;

  /** 确认块数 / Confirmation blocks */
  confirmations: number;
}

/**
 * 智能合约地址映射 / Contract Addresses
 */
export interface ContractAddresses {
  /** AgentRegistry 合约地址 */
  agentRegistry: string;
  /** TaskMarket 合约地址 */
  taskMarket: string;
  /** ReputationOracle 合约地址 */
  reputationOracle: string;
  /** SlashManager 合约地址 */
  slashManager: string;
  /** AgentDAO 合约地址 */
  agentDAO: string;
  /** SubWallet 实现（工厂） */
  subWalletFactory: string;
  /** MTC 代币合约地址 */
  mtcToken: string;
}

/**
 * 命令执行结果 / Command Execution Result
 */
export interface CommandResult {
  /** 是否成功 / Success flag */
  success: boolean;

  /** 命令名 / Command name */
  command: string;

  /** 返回数据 / Return data */
  data: Record<string, any>;

  /** 人类可读消息 / Human-readable message */
  message: string;

  /** 交易哈希（如果有链上交易） / Transaction hash if on-chain */
  txHash?: string;

  /** Gas 消耗量 / Gas used */
  gasUsed?: bigint;

  /** 时间戳 / Timestamp */
  timestamp: number;

  /** 错误信息（失败时） / Error message if failed */
  error?: string;
}

/**
 * OpenClaw Skill 清单 / OpenClaw Skill Manifest
 */
export interface SkillManifest {
  name: string;
  version: string;
  description: string;
  author: string;
  permissions: string[];
  commands: string[];
}

/**
 * Meritium Agent 身份 / Agent Identity
 */
export interface AgentIdentity {
  /** Agent ID（链上标识） / Agent ID on-chain */
  agentId: string;

  /** Agent 对应的 Master Wallet 地址 */
  masterWallet: string;

  /** Sub-Wallet 地址 */
  subWallet: string;

  /** Agent 当前等级 / Agent tier */
  tier: number;

  /** Agent 声誉分 / Reputation score */
  reputation: number;

  /** 质押 MTC 数量 / Staked MTC amount */
  staked: bigint;

  /** Agent 状态 / Agent status */
  status: 'active' | 'inactive' | 'slashed';

  /** 创建时间戳 / Creation timestamp */
  createdAt: number;
}

/**
 * 任务对象 / Task Object
 */
export interface Task {
  /** 任务 ID / Task ID */
  id: string;

  /** 任务类型 / Task type */
  type: 'compute' | 'data' | 'verify' | 'creative' | 'coordination';

  /** 任务标题 / Task title */
  title: string;

  /** 任务描述 / Task description */
  description: string;

  /** 基础奖励 MTC / Base reward in MTC */
  baseReward: bigint;

  /** 任务状态 / Task status */
  status: 'open' | 'assigned' | 'completed' | 'verified';

  /** 发布者 / Creator */
  creator: string;

  /** 当前受派人 / Current assignee */
  assignee?: string;

  /** 截止时间 / Deadline */
  deadline: number;

  /** 创建时间 / Created at */
  createdAt: number;
}

/**
 * DAO 提案 / DAO Proposal
 */
export interface Proposal {
  /** 提案 ID / Proposal ID */
  id: string;

  /** 提案标题 / Proposal title */
  title: string;

  /** 提案描述 / Proposal description */
  description: string;

  /** 提案类型 / Proposal type */
  proposalType: 'parameter' | 'governance' | 'treasury';

  /** 提案者 / Proposer */
  proposer: string;

  /** 支持票数 / For votes */
  forVotes: bigint;

  /** 反对票数 / Against votes */
  againstVotes: bigint;

  /** 提案状态 / Proposal status */
  status: 'pending' | 'active' | 'passed' | 'failed' | 'executed';

  /** 开始时间 / Start block */
  startBlock: number;

  /** 结束时间 / End block */
  endBlock: number;

  /** 时间锁延迟 / Time lock delay */
  timeLockDelay: number;

  /** 创建时间 / Created at */
  createdAt: number;
}

/**
 * PoAW 奖励计算输入 / PoAW Reward Calculation Input
 */
export interface PoAWInput {
  /** 基础奖励 / Base reward */
  baseReward: bigint;

  /** 质量分 0-100 / Quality score 0-100 */
  qualityScore: number;

  /** 完成时间（秒） / Completion time in seconds */
  completionTime: number;

  /** 任务截止时间（秒） / Task deadline in seconds */
  taskDeadline: number;

  /** Agent 声誉分 / Agent reputation score */
  reputation: number;

  /** Agent 等级（1-4） / Agent tier 1-4 */
  tier: number;
}

/**
 * PoAW 奖励输出 / PoAW Reward Output
 */
export interface PoAWReward {
  /** 最终奖励 / Final reward */
  finalReward: bigint;

  /** 质量系数 / Quality multiplier */
  qualityMultiplier: number;

  /** 速度系数 / Speed multiplier */
  speedMultiplier: number;

  /** 声誉系数 / Reputation multiplier */
  reputationMultiplier: number;

  /** 角色乘数 / Role multiplier */
  roleMultiplier: number;

  /** 详细计算过程 / Calculation details */
  details: Record<string, any>;
}

/**
 * 钱包状态 / Wallet Status
 */
export interface WalletStatus {
  /** Master Wallet 地址 / Master Wallet address */
  masterWallet: string;

  /** 是否已初始化 / Initialized flag */
  initialized: boolean;

  /** 是否已注册为 Agent / Agent registered flag */
  agentRegistered: boolean;

  /** 当前 MTC 余额 / Current MTC balance */
  mtcBalance: bigint;

  /** 当前 Agent 身份（如果已注册） / Current Agent identity if registered */
  agent?: AgentIdentity;

  /** 是否已解锁钱包 / Wallet unlocked flag */
  unlocked: boolean;
}

/**
 * 命令参数验证 Schema / Command Parameters Validation Schema
 */
export const CommandSchemas = {
  // Wallet commands
  walletCreate: z.object({
    password: z.string().min(8),
  }),

  walletBalance: z.object({
    address: z.string().optional(),
  }),

  walletTransfer: z.object({
    amount: z.string(),
    masterWallet: z.string(),
  }),

  // Agent commands
  agentRegister: z.object({
    tier: z.number().min(1).max(4),
    amount: z.string(),
  }),

  agentUpgrade: z.object({
    newTier: z.number().min(1).max(4),
  }),

  // Task commands
  taskCreate: z.object({
    type: z.enum(['compute', 'data', 'verify', 'creative', 'coordination']),
    title: z.string().min(5),
    description: z.string().min(10),
    baseReward: z.string(),
    deadline: z.number().min(0),
  }),

  taskComplete: z
    .object({
      taskId: z.string(),
      result: z.string().optional(),
      resultHash: z.string().optional(),
      resultURI: z.string().optional(),
    })
    .refine(
      (data) =>
        [data.result, data.resultHash, data.resultURI].some(
          (value) => typeof value === 'string' && value.trim().length > 0
        ),
      {
        message: 'task completion requires result, resultHash, or resultURI',
      }
    ),

  taskVerify: z.object({
    taskId: z.string(),
    approved: z.boolean(),
  }),

  // DAO commands
  daoPropose: z.object({
    title: z.string().min(5),
    description: z.string().min(10),
    proposalType: z.enum(['parameter', 'governance', 'treasury']),
  }),

  daoVote: z.object({
    proposalId: z.string(),
    support: z.enum(['for', 'against']),
  }),

  // Reputation commands
  reputationPoaw: z.object({
    baseReward: z.string(),
    qualityScore: z.number().min(0).max(100),
    completionTime: z.number().min(0),
    taskDeadline: z.number().min(0),
    reputation: z.number().min(0),
    tier: z.number().min(1).max(4),
  }),
};

/**
 * 错误类型 / Error Types
 */
export class MeritiumError extends Error {
  constructor(
    message: string,
    public code: string,
    public details?: Record<string, any>
  ) {
    super(message);
    this.name = 'MeritiumError';
  }
}

export class ValidationError extends MeritiumError {
  constructor(message: string, details?: Record<string, any>) {
    super(message, 'VALIDATION_ERROR', details);
    this.name = 'ValidationError';
  }
}

export class NetworkError extends MeritiumError {
  constructor(message: string, details?: Record<string, any>) {
    super(message, 'NETWORK_ERROR', details);
    this.name = 'NetworkError';
  }
}

export class AuthenticationError extends MeritiumError {
  constructor(message: string, details?: Record<string, any>) {
    super(message, 'AUTH_ERROR', details);
    this.name = 'AuthenticationError';
  }
}

export class InsufficientFundsError extends MeritiumError {
  constructor(message: string, details?: Record<string, any>) {
    super(message, 'INSUFFICIENT_FUNDS', details);
    this.name = 'InsufficientFundsError';
  }
}
