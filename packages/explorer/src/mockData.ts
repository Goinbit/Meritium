/**
 * Meritium Explorer - Mock Data Generator
 * 模拟数据生成器
 */

import {
  AgentInfo,
  TaskInfo,
  BlockInfo,
  MintingData,
  TaskType,
  AgentTier,
  TaskStatus,
} from './types';

/**
 * 生成模拟 Agent
 * Generate mock agents with realistic tier distribution
 */
export function generateMockAgents(count: number): AgentInfo[] {
  const agents: AgentInfo[] = [];
  const tiers: AgentTier[] = ['Tier 1', 'Tier 2', 'Tier 3', 'Tier 4'];
  const tierDistribution = [0.60, 0.25, 0.10, 0.05]; // 金字塔分布

  for (let i = 0; i < count; i++) {
    const tierIndex = Math.random() < tierDistribution[3]
      ? 3
      : Math.random() < tierDistribution[2] + tierDistribution[3]
      ? 2
      : Math.random() < tierDistribution[1] + tierDistribution[2] + tierDistribution[3]
      ? 1
      : 0;

    const tier = tiers[tierIndex];
    const stakedAmounts: Record<AgentTier, number> = {
      'Tier 1': 500,
      'Tier 2': 2000,
      'Tier 3': 5000,
      'Tier 4': 15000,
    };

    const reputationScore = Math.max(
      50,
      Math.min(500, Math.random() * 500 + 100)
    );

    agents.push({
      agentId: `agent_${String(i).padStart(6, '0')}`,
      walletAddress: `0x${Math.random().toString(16).slice(2).padStart(40, '0')}`,
      tier,
      reputationScore: Math.round(reputationScore),
      stakedAmount: stakedAmounts[tier],
      taskCompletionCount: Math.floor(Math.random() * 500),
      successRate: Math.round((Math.random() * 0.3 + 0.7) * 100),
      totalEarnings: Math.round(Math.random() * 10000),
      status: Math.random() > 0.15 ? 'Active' : Math.random() > 0.5 ? 'Inactive' : 'Slashed',
      joinedAt: Date.now() - Math.random() * 90 * 24 * 60 * 60 * 1000,
    });
  }

  return agents;
}

/**
 * 生成模拟 Task
 * Generate mock tasks with diverse types and statuses
 */
export function generateMockTasks(count: number): TaskInfo[] {
  const tasks: TaskInfo[] = [];
  const types: TaskType[] = ['Compute', 'Data', 'Verification', 'Creative', 'Coordination'];
  const statuses: TaskStatus[] = ['Open', 'Assigned', 'Completed', 'Verified', 'Disputed'];

  for (let i = 0; i < count; i++) {
    const type = types[Math.floor(Math.random() * types.length)];
    const status = statuses[Math.floor(Math.random() * statuses.length)];

    const baseRewards: Record<TaskType, number> = {
      'Compute': Math.random() * 500 + 100,
      'Data': Math.random() * 200 + 50,
      'Verification': Math.random() * 150 + 30,
      'Creative': Math.random() * 800 + 200,
      'Coordination': Math.random() * 300 + 100,
    };

    const baseReward = Math.round(baseRewards[type]);
    const qualityScore = Math.floor(Math.random() * 100);
    const estimatedReward = Math.round(baseReward * (0.7 + qualityScore / 500));

    const createdAt = Date.now() - Math.random() * 30 * 24 * 60 * 60 * 1000;
    const completedAt = status === 'Open' || status === 'Assigned'
      ? undefined
      : createdAt + Math.random() * 7 * 24 * 60 * 60 * 1000;

    tasks.push({
      taskId: `task_${String(i).padStart(6, '0')}`,
      type,
      status,
      creator: `0x${Math.random().toString(16).slice(2).padStart(40, '0')}`,
      assignedAgent: status !== 'Open' ? `agent_${Math.floor(Math.random() * 20).toString().padStart(6, '0')}` : undefined,
      baseReward,
      estimatedReward,
      qualityScore,
      createdAt,
      completedAt,
      description: `${type} task: ${getTaskDescription(type)}`,
    });
  }

  return tasks;
}

/**
 * 生成模拟 Block
 * Generate mock blocks
 */
export function generateMockBlocks(count: number): BlockInfo[] {
  const blocks: BlockInfo[] = [];
  const startBlock = 1234567;

  for (let i = 0; i < count; i++) {
    const blockNumber = startBlock - i;
    blocks.push({
      blockNumber,
      blockHash: `0x${Math.random().toString(16).slice(2).padStart(64, '0')}`,
      timestamp: Date.now() - i * 12000, // 12 秒/区块
      transactionCount: Math.floor(Math.random() * 50) + 5,
      agentTasksCount: Math.floor(Math.random() * 20) + 2,
      rewards: Math.round(Math.random() * 5000) + 1000,
      minter: `agent_${Math.floor(Math.random() * 100).toString().padStart(6, '0')}`,
    });
  }

  return blocks;
}

/**
 * 生成 MTC 铸造历史
 * Generate MTC minting history for the last N days
 */
export function generateMintingHistory(days: number): MintingData[] {
  const history: MintingData[] = [];
  let cumulativeSupply = 50000000; // 初始供应量 5000万 MTC

  for (let i = days - 1; i >= 0; i--) {
    const date = new Date(Date.now() - i * 24 * 60 * 60 * 1000);
    const dailyMint = Math.round(Math.random() * 500000) + 200000; // 日均铸造量

    cumulativeSupply += dailyMint;

    history.push({
      date: date.toISOString().split('T')[0],
      minted: dailyMint,
      cumulativeSupply,
    });
  }

  return history;
}

/**
 * 生成 Agent 等级分布数据（用于饼图）
 * Generate tier distribution data for pie chart
 */
export function generateTierDistribution(agents: AgentInfo[]) {
  const distribution = {
    'Tier 1': 0,
    'Tier 2': 0,
    'Tier 3': 0,
    'Tier 4': 0,
  };

  agents.forEach((agent) => {
    distribution[agent.tier]++;
  });

  return [
    { name: 'Tier 1', value: distribution['Tier 1'], color: '#94a3b8' },
    { name: 'Tier 2', value: distribution['Tier 2'], color: '#6366f1' },
    { name: 'Tier 3', value: distribution['Tier 3'], color: '#8b5cf6' },
    { name: 'Tier 4', value: distribution['Tier 4'], color: '#ec4899' },
  ];
}

/**
 * 获取 Task 描述
 * Get task description based on type
 */
function getTaskDescription(type: TaskType): string {
  const descriptions: Record<TaskType, string> = {
    'Compute': 'Run distributed computation and return results',
    'Data': 'Annotate and clean dataset for ML training',
    'Verification': 'Cross-verify other agents\' work and validate results',
    'Creative': 'Generate creative content or solutions',
    'Coordination': 'Coordinate multi-agent task execution and orchestration',
  };
  return descriptions[type];
}

/**
 * 生成模拟声誉历史（用于折线图）
 * Generate mock reputation history for an agent
 */
export function generateReputationHistory(days: number = 30) {
  const history = [];
  let score = 250;

  for (let i = 0; i < days; i++) {
    const date = new Date(Date.now() - (days - i) * 24 * 60 * 60 * 1000);
    score += (Math.random() - 0.3) * 20; // 有轻微上升趋势
    score = Math.max(50, Math.min(500, score));

    history.push({
      date: date.toISOString().split('T')[0],
      score: Math.round(score),
    });
  }

  return history;
}

/**
 * 生成任务类型分布数据
 * Generate task type distribution
 */
export function generateTaskTypeDistribution(tasks: TaskInfo[]) {
  const distribution = {
    'Compute': 0,
    'Data': 0,
    'Verification': 0,
    'Creative': 0,
    'Coordination': 0,
  };

  tasks.forEach((task) => {
    distribution[task.type]++;
  });

  return distribution;
}

/**
 * 生成最近交易列表
 * Generate recent transactions
 */
export function generateRecentTransactions(count: number) {
  const transactions = [];
  for (let i = 0; i < count; i++) {
    const hash = `0x${Math.random().toString(16).slice(2).padStart(64, '0')}`;
    const types = ['Agent Reward', 'Task Submission', 'Stake Deposit', 'Stake Withdraw', 'Slash'];
    const type = types[Math.floor(Math.random() * types.length)];

    transactions.push({
      hash: hash.slice(0, 12) + '...' + hash.slice(-10),
      type,
      from: `0x${Math.random().toString(16).slice(2).padStart(40, '0')}`.slice(0, 12) + '...',
      to: `0x${Math.random().toString(16).slice(2).padStart(40, '0')}`.slice(0, 12) + '...',
      value: Math.round(Math.random() * 5000),
      timestamp: new Date(Date.now() - Math.random() * 24 * 60 * 60 * 1000).toLocaleTimeString(),
    });
  }
  return transactions;
}
