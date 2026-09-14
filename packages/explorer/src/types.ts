/**
 * Meritium Explorer - Type Definitions
 * 区块浏览器类型定义
 */

export type TaskType = 'Compute' | 'Data' | 'Verification' | 'Creative' | 'Coordination';
export type TaskStatus = 'Open' | 'Assigned' | 'Completed' | 'Verified' | 'Disputed';
export type AgentTier = 'Tier 1' | 'Tier 2' | 'Tier 3' | 'Tier 4';
export type SlashLevel = 'MINOR' | 'MEDIUM' | 'MAJOR' | 'CRITICAL';

/**
 * Agent 信息
 * Agent Information
 */
export interface AgentInfo {
  agentId: string;
  walletAddress: string;
  tier: AgentTier;
  reputationScore: number;
  stakedAmount: number;
  taskCompletionCount: number;
  successRate: number;
  totalEarnings: number;
  status: 'Active' | 'Inactive' | 'Slashed';
  joinedAt: number;
}

/**
 * Task 信息
 * Task Information
 */
export interface TaskInfo {
  taskId: string;
  type: TaskType;
  status: TaskStatus;
  creator: string;
  assignedAgent?: string;
  baseReward: number;
  estimatedReward: number;
  qualityScore: number;
  createdAt: number;
  completedAt?: number;
  description: string;
}

/**
 * Block 信息
 * Block Information
 */
export interface BlockInfo {
  blockNumber: number;
  blockHash: string;
  timestamp: number;
  transactionCount: number;
  agentTasksCount: number;
  rewards: number;
  minter: string;
}

/**
 * MTC 铸造历史
 * MTC Minting History
 */
export interface MintingData {
  date: string;
  minted: number;
  cumulativeSupply: number;
}

/**
 * Slash 历史
 * Slash History
 */
export interface SlashRecord {
  agentId: string;
  level: SlashLevel;
  reason: string;
  slashedAmount: number;
  timestamp: number;
}

/**
 * 链状态
 * Chain Status
 */
export interface ChainStatus {
  blockHeight: number;
  activeAgentCount: number;
  totalMTCSupply: number;
  taskCompleted24h: number;
  avgBlockTime: number;
  networkHealth: number;
}

/**
 * 搜索结果
 * Search Result
 */
export interface SearchResult {
  type: 'agent' | 'task' | 'block' | 'transaction' | 'none';
  data?: AgentInfo | TaskInfo | BlockInfo | null;
}
