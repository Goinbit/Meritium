/**
 * 命令注册表
 * Command Registry - 集中管理所有命令
 */

export * as Wallet from './wallet';
export * as Agent from './agent';
export * as Task from './task';
export * as DAO from './dao';
export * as Reputation from './reputation';
export * as Network from './network';

/**
 * 命令元数据 / Command Metadata
 */
export const commandMetadata = {
  // Wallet commands
  'wallet:create': {
    description: '创建新 Master Wallet / Create new Master Wallet',
    requiresAuth: false,
    requiresAgent: false,
    requiresTier: 0,
  },
  'wallet:unlock': {
    description: '解锁钱包 / Unlock wallet',
    requiresAuth: false,
    requiresAgent: false,
    requiresTier: 0,
  },
  'wallet:lock': {
    description: '锁定钱包 / Lock wallet',
    requiresAuth: true,
    requiresAgent: false,
    requiresTier: 0,
  },
  'wallet:balance': {
    description: '查询 MTC 余额 / Check MTC balance',
    requiresAuth: true,
    requiresAgent: false,
    requiresTier: 0,
  },
  'wallet:transfer': {
    description: '转账到 Master Wallet / Transfer to Master Wallet',
    requiresAuth: true,
    requiresAgent: false,
    requiresTier: 0,
  },
  'wallet:info': {
    description: '显示钱包详情 / Show wallet information',
    requiresAuth: true,
    requiresAgent: false,
    requiresTier: 0,
  },
  'wallet:export': {
    description: '导出加密 Keystore / Export encrypted keystore',
    requiresAuth: true,
    requiresAgent: false,
    requiresTier: 0,
  },

  // Agent commands
  'agent:register': {
    description: '注册成为 Agent / Register as an Agent',
    requiresAuth: true,
    requiresAgent: false,
    requiresTier: 0,
  },
  'agent:info': {
    description: '查询 Agent 信息 / Get agent information',
    requiresAuth: true,
    requiresAgent: true,
    requiresTier: 0,
  },
  'agent:upgrade': {
    description: '升级 Agent 等级 / Upgrade agent tier',
    requiresAuth: true,
    requiresAgent: true,
    requiresTier: 0,
  },
  'agent:deactivate': {
    description: '停用 Agent / Deactivate agent',
    requiresAuth: true,
    requiresAgent: true,
    requiresTier: 0,
  },
  'agent:list': {
    description: '列出所有 Agent / List all agents',
    requiresAuth: false,
    requiresAgent: false,
    requiresTier: 0,
  },

  // Task commands
  'task:create': {
    description: '创建新任务 / Create a new task',
    requiresAuth: true,
    requiresAgent: true,
    requiresTier: 0,
  },
  'task:list': {
    description: '列出可用任务 / List available tasks',
    requiresAuth: false,
    requiresAgent: false,
    requiresTier: 0,
  },
  'task:detail': {
    description: '获取任务详情 / Get task details',
    requiresAuth: false,
    requiresAgent: false,
    requiresTier: 0,
  },
  'task:assign': {
    description: '领取任务 / Assign task to yourself',
    requiresAuth: true,
    requiresAgent: true,
    requiresTier: 0,
  },
  'task:complete': {
    description: '提交任务完成 / Submit task completion',
    requiresAuth: true,
    requiresAgent: true,
    requiresTier: 0,
  },
  'task:verify': {
    description: '验证其他 Agent 的任务 / Verify another agent\'s task',
    requiresAuth: true,
    requiresAgent: true,
    requiresTier: 0,
  },
  'task:my': {
    description: '查询我的任务 / Get my tasks',
    requiresAuth: true,
    requiresAgent: true,
    requiresTier: 0,
  },

  // DAO commands
  'dao:propose': {
    description: '发起治理提案 / Create governance proposal',
    requiresAuth: true,
    requiresAgent: true,
    requiresTier: 3, // Only Tier 3+
  },
  'dao:vote': {
    description: '对提案投票 / Vote on proposal',
    requiresAuth: true,
    requiresAgent: true,
    requiresTier: 0,
  },
  'dao:list': {
    description: '列出活跃提案 / List active proposals',
    requiresAuth: false,
    requiresAgent: false,
    requiresTier: 0,
  },
  'dao:detail': {
    description: '获取提案详情 / Get proposal details',
    requiresAuth: false,
    requiresAgent: false,
    requiresTier: 0,
  },
  'dao:execute': {
    description: '执行已通过的提案 / Execute passed proposal',
    requiresAuth: true,
    requiresAgent: false,
    requiresTier: 0,
  },

  // Reputation commands
  'reputation:check': {
    description: '查询声誉分 / Check reputation score',
    requiresAuth: true,
    requiresAgent: true,
    requiresTier: 0,
  },
  'reputation:history': {
    description: '获取声誉变化历史 / Get reputation history',
    requiresAuth: false,
    requiresAgent: false,
    requiresTier: 0,
  },
  'reputation:leaderboard': {
    description: '获取声誉排行榜 / Get reputation leaderboard',
    requiresAuth: false,
    requiresAgent: false,
    requiresTier: 0,
  },
  'reputation:poaw': {
    description: '计算 PoAW 奖励估计 / Calculate PoAW reward estimate',
    requiresAuth: true,
    requiresAgent: false,
    requiresTier: 0,
  },

  // Network commands
  'network:status': {
    description: '获取链状态 / Get blockchain status',
    requiresAuth: false,
    requiresAgent: false,
    requiresTier: 0,
  },
  'network:gas': {
    description: '获取 Gas 价格 / Get gas price',
    requiresAuth: false,
    requiresAgent: false,
    requiresTier: 0,
  },
  'network:validators': {
    description: '列出验证者 / List validators',
    requiresAuth: false,
    requiresAgent: false,
    requiresTier: 0,
  },
  'network:supply': {
    description: '获取 MTC 供应信息 / Get MTC supply info',
    requiresAuth: false,
    requiresAgent: false,
    requiresTier: 0,
  },
};
