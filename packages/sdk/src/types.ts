/**
 * Meritium SDK Type Definitions / Meritium SDK 类型定义
 */

/**
 * Agent 等级枚举 / Agent Tier Enumeration
 */
export enum AgentTier {
  TIER_1 = 1,  // 基础 Agent / Basic Agent (500 MTC)
  TIER_2 = 2,  // 高级 Agent / Advanced Agent (2,000 MTC)
  TIER_3 = 3,  // 专家 Agent / Expert Agent (5,000 MTC)
  TIER_4 = 4,  // 精英 Agent / Elite Agent (15,000 MTC)
}

/**
 * 任务类型枚举 / Task Type Enumeration
 */
export enum TaskType {
  Compute = 0,      // 计算任务 / Compute Task
  Data = 1,         // 数据任务 / Data Task
  Verification = 2, // 验证任务 / Verification Task
  Creative = 3,     // 创意任务 / Creative Task
  Coordination = 4, // 协调任务 / Coordination Task
}

/**
 * 任务状态枚举 / Task Status Enumeration
 */
export enum TaskStatus {
  Open = 0,      // 待分配 / Open for assignment
  Assigned = 1,  // 已分配 / Assigned
  Completed = 2, // 已完成 / Completed
  Verified = 3,  // 已验证 / Verified
  Disputed = 4,  // 有争议 / Disputed
}

/**
 * 惩罚等级枚举 / Slash Level Enumeration
 */
export enum SlashLevel {
  MINOR = 0,      // 轻微违规 1% / Minor: 1%
  MEDIUM = 1,     // 任务造假 10% / Medium: 10%
  MAJOR = 2,      // 重复造假 30% / Major: 30%
  CRITICAL = 3,   // 攻击网络 100% / Critical: 100%
}

/**
 * DAO 提案状态枚举 / Proposal Status Enumeration
 */
export enum ProposalStatus {
  Pending = 0,    // 待投票 / Pending voting
  Active = 1,     // 投票中 / Active voting
  Defeated = 2,   // 被否决 / Defeated
  Succeeded = 3,  // 通过 / Succeeded
  Queued = 4,     // 排队中 / Queued
  Executed = 5,   // 已执行 / Executed
  Cancelled = 6,  // 已取消 / Cancelled
}

/**
 * Agent 信息接口 / Agent Information Interface
 */
export interface AgentInfo {
  agentId: string;           // Agent 唯一 ID (32字节十六进制)
  masterWallet: string;      // 主钱包地址 (0x开头)
  tier: AgentTier;           // 等级
  reputation: bigint;        // 声誉分
  stakedAmount: bigint;      // 质押金额 (wei)
  registeredAt: number;      // 注册时间戳 (秒)
  isActive: boolean;         // 是否活跃
}

/**
 * 任务信息接口 / Task Information Interface
 */
export interface TaskInfo {
  taskId: string;            // 任务 ID (32字节十六进制)
  taskType: TaskType;        // 任务类型
  creator: string;           // 任务创建者地址
  assignee: string;          // 被分配的 Agent ID (32字节十六进制)
  baseReward: bigint;        // 基础奖励 (wei)
  status: TaskStatus;        // 任务状态
  qualityScore: number;      // 质量分 (0-100)
  createdAt: number;         // 创建时间戳 (秒)
  completedAt: number;       // 完成时间戳 (秒)
}

/**
 * 任务结果元数据接口 / Task Result Metadata Interface
 */
export interface TaskResult {
  taskId: string;             // 任务 ID (32字节十六进制)
  resultHash: string;         // 结果哈希 (bytes32)
  resultURI: string;          // 结果 URI 或短摘要指针
  submittedAt: number;        // 提交时间戳 (秒)
}

/**
 * 任务奖励信号接口 / Task Reward Signal Interface
 */
export interface TaskRewardSignal {
  taskId: string;             // 任务 ID (32字节十六进制)
  agentId: string;            // Agent ID (32字节十六进制)
  baseReward: bigint;         // 基础奖励 (wei)
  qualityScore: number;       // 质量分 (0-100)
  createdAt: number;          // 创建时间戳 (秒)
  completedAt: number;        // 完成时间戳 (秒)
  resultHash: string;         // 结果哈希 (bytes32)
  resultURI: string;          // 结果 URI 或短摘要指针
}

/**
 * PoAW 评分结果接口 / PoAW Score Result Interface
 */
export interface PoAWScoreResult {
  finalReward: bigint;       // 最终奖励
  qualityScore: number;      // 质量分 (0-100)
  speedCoefficient: number;  // 速度系数
  reputationMultiplier: number; // 声誉倍数
  tierMultiplier: number;    // 等级倍数
}

/**
 * 惩罚记录接口 / Slash Record Interface
 */
export interface SlashRecord {
  agentId: string;           // Agent ID
  level: SlashLevel;         // 惩罚等级
  slashedAmount: bigint;     // 没收金额 (wei)
  timestamp: number;         // 惩罚时间戳 (秒)
  reason: string;            // 惩罚原因
  executed: boolean;         // 是否已执行
}

/**
 * DAO 提案接口 / Proposal Interface
 */
export interface Proposal {
  id: number;                // 提案 ID
  proposerAgentId: string;   // 提案人 Agent ID
  title: string;             // 提案标题
  description: string;       // 提案描述
  forVotes: bigint;          // 赞成票数
  againstVotes: bigint;      // 反对票数
  startBlock: number;        // 开始区块
  endBlock: number;          // 结束区块
  eta: number;               // 执行时间 (时间戳)
  status: ProposalStatus;    // 提案状态
  cancelled: boolean;        // 是否已取消
  executed: boolean;         // 是否已执行
  // L7 convenience accessors derived from on-chain proposal data;
  // populated by DAOModule.parseProposal — optional so callers that
  // build Proposal directly remain compatible.
  proposalType?: string;     // 提案类型 (e.g. "PARAMETER_CHANGE", "TREASURY")
  proposer?: string;         // 提案人钱包地址（proposerAgentId 的别名/扩展）
  quorumMet?: boolean;       // 是否达到法定人数
}

/**
 * Meritium SDK 配置接口 / Meritium SDK Configuration Interface
 */
export interface MeritiumConfig {
  chainId?: number;                              // 链 ID (默认: manifest devnet 20260401)
  rpcUrl?: string;                               // RPC 端点
  contracts: {                                   // 合约地址映射
    agentRegistry: string;
    taskMarket: string;
    reputationOracle: string;
    slashManager: string;
    mtcToken: string;
    agentDAO: string;
    subWallet: string;
  };
}

/**
 * 交易选项接口 / Transaction Options Interface
 */
export interface TransactionOptions {
  gasLimit?: bigint;                             // Gas 限额
  gasPrice?: bigint;                             // Gas 价格
  value?: bigint;                                // 转账金额
  data?: string;                                 // 交易数据
  nonce?: number;                                // 交易 nonce
}

/**
 * SDK 初始化选项接口 / SDK Initialization Options Interface
 */
export interface SDKInitOptions {
  config: MeritiumConfig;                        // SDK 配置
  privateKey?: string;                           // 私钥 (可选, 用于签名)
}
