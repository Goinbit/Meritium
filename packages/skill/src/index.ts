/**
 * Meritium Skill 入口点
 * Meritium Skill Entry Point - OpenClaw 插件注册
 */

import MeritiumSkill from './skill';
import { MeritiumWallet } from './wallet';

// 导出主类 / Export main class
export { MeritiumSkill };
export default MeritiumSkill;

// 导出钱包类 / Export wallet class
export { MeritiumWallet };

// 导出所有类型 / Export all types
export * from './types';

// 导出命令 / Export commands
export * as WalletCommands from './commands/wallet';
export * as AgentCommands from './commands/agent';
export * as TaskCommands from './commands/task';
export * as DAOCommands from './commands/dao';
export * as ReputationCommands from './commands/reputation';
export * as NetworkCommands from './commands/network';

// 导出工具函数 / Export utility functions
export * as Formatter from './utils/formatter';

/**
 * OpenClaw 插件清单 / OpenClaw Plugin Manifest
 * 用于 OpenClaw 框架注册和验证
 * Used for OpenClaw framework registration and validation
 */
export const manifest = {
  name: 'meritium',
  version: '1.0.0',
  description:
    'Meritium 链交互插件 / Meritium chain interaction skill for OpenClaw',
  author: 'Meritium Foundation',
  license: 'MIT',
  homepage: 'https://meritium.io',
  documentation: 'https://docs.meritium.io/skill',
  repository: 'https://github.com/meritium/skill',
  permissions: [
    'network', // 网络访问 / Network access
    'wallet', // 钱包访问 / Wallet access
    'storage', // 本地存储 / Local storage
  ],
  commands: [
    // 钱包命令 / Wallet commands
    'wallet:create',
    'wallet:balance',
    'wallet:transfer',
    'wallet:info',
    'wallet:export',
    'wallet:unlock',
    'wallet:lock',

    // Agent 命令 / Agent commands
    'agent:register',
    'agent:info',
    'agent:upgrade',
    'agent:deactivate',
    'agent:list',

    // 任务命令 / Task commands
    'task:create',
    'task:list',
    'task:detail',
    'task:assign',
    'task:complete',
    'task:verify',
    'task:my',

    // DAO 治理命令 / DAO governance commands
    'dao:propose',
    'dao:vote',
    'dao:list',
    'dao:detail',
    'dao:execute',

    // 声誉命令 / Reputation commands
    'reputation:check',
    'reputation:history',
    'reputation:leaderboard',
    'reputation:poaw',

    // 网络命令 / Network commands
    'network:status',
    'network:gas',
    'network:validators',
    'network:supply',
  ],
  /**
   * 所需的智能合约地址
   * Required contract addresses
   */
  requiredContracts: [
    'agentRegistry',
    'taskMarket',
    'reputationOracle',
    'slashManager',
    'agentDAO',
    'subWalletFactory',
    'mtcToken',
  ],
  /**
   * Skill 安全声明 / Skill Security Declaration
   * 三级强制安全审计
   * Three-level mandatory security audit
   */
  security: {
    level: 3, // Level 3: 人工审核 / Human review required
    auditStatus: 'pending', // pending | passed | failed
    lastAuditDate: null,
    permissions: {
      canCreateContracts: false,
      canDeleteData: false,
      canAccessPrivateKeys: true, // 需要访问私钥用于签名 / Need access to private keys for signing
      canExportWallets: true,
      canModifyBlockchain: true, // 可以发起交易 / Can initiate transactions
    },
  },
  /**
   * Skill 依赖 / Skill Dependencies
   */
  dependencies: {
    '@meritium/sdk': '^1.0.0',
    ethers: '^6.0.0',
    zod: '^3.22.0',
  },
};

/**
 * Skill 初始化函数（由 OpenClaw 调用）
 * Skill initialization function (called by OpenClaw)
 *
 * @param config OpenClaw 提供的配置 / Configuration provided by OpenClaw
 * @returns 初始化后的 Skill 实例 / Initialized Skill instance
 */
export async function initializeSkill(config: {
  rpcUrl: string;
  keystorePath?: string;
  contracts: Record<string, string>;
  network?: {
    chainId: number;
    name: string;
    confirmations: number;
  };
}): Promise<MeritiumSkill> {
  // OpenClaw passes contract addresses as a loose Record<string, string>;
  // narrow it into the strongly-typed ContractAddresses shape that
  // SkillConfig declares. Required keys are filled from the input map;
  // missing ones fall back to address-zero so the skill still boots in
  // partial-deploy environments (e.g. testnet bring-up).
  const c = config.contracts;
  const ZERO = '0x0000000000000000000000000000000000000000';
  const skill = new MeritiumSkill({
    rpcUrl: config.rpcUrl,
    keystorePath: config.keystorePath,
    network: config.network,
    contracts: {
      agentRegistry: c.agentRegistry ?? ZERO,
      taskMarket: c.taskMarket ?? ZERO,
      reputationOracle: c.reputationOracle ?? ZERO,
      slashManager: c.slashManager ?? ZERO,
      mtcToken: c.mtcToken ?? ZERO,
      agentDAO: c.agentDAO ?? ZERO,
      subWalletFactory: c.subWalletFactory ?? ZERO,
    },
  });
  await skill.initialize();
  return skill;
}

/**
 * 验证 OpenClaw 版本兼容性
 * Verify OpenClaw version compatibility
 */
export const requiredOpenClawVersion = '1.0.0';

/**
 * Skill 元数据 / Skill Metadata
 */
export const metadata = {
  type: 'blockchain-interaction',
  category: 'web4-infrastructure',
  tags: [
    'meritium',
    'blockchain',
    'evm',
    'agent',
    'openclaw',
    'web4',
    'smart-contracts',
  ],
  chainId: 20260401,
  supportedNetworks: ['meritium-mainnet', 'meritium-testnet'],
};
