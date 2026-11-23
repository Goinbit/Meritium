/**
 * Meritium Chain Constants / Meritium 链常量
 *
 * Protocol identity values are sourced from deploy/protocol/protocol-manifest.v1.json
 * via src/protocol.ts (generated). Keep economic/app constants here.
 */
import {
  DEFAULT_CHAIN_ID,
  PRECOMPILES,
  PROTOCOL_NETWORKS,
  SYSTEM_CONTRACTS,
  KNOWN_ADDRESSES,
  ECONOMICS,
  EVENTS,
} from "./protocol";

/**
 * Active/default chain ID (devnet in current development phase).
 * For explicit network selection, use PROTOCOL_NETWORKS / DEFAULT_CHAIN_ID.
 */
export const MERITIUM_CHAIN_ID = DEFAULT_CHAIN_ID;

/** Canonical chain IDs by network profile (manifest-aligned). */
export const MERITIUM_CHAIN_IDS = {
  DEVNET: PROTOCOL_NETWORKS.devnet.chainIdDec,
  TESTNET: PROTOCOL_NETWORKS.testnet.chainIdDec,
  MAINNET: PROTOCOL_NETWORKS.mainnet.chainIdDec,
} as const;

/**
 * Agent Precompile Address / Agent 预编译合约地址
 * Canonical address: 0x0101 (0x10 conflicts with Monad PRAGUE BLS12 precompiles).
 */
export const AGENT_PRECOMPILE_ADDRESS = PRECOMPILES.agentIdentity;

/** System contract addresses used by consensus/system transactions. */
export const SYSTEM_CONTRACT_ADDRESSES = SYSTEM_CONTRACTS;

/** Well-known protocol addresses (may vary by deployment; prefer deployment artifacts). */
export const PROTOCOL_KNOWN_ADDRESSES = KNOWN_ADDRESSES;

/** Economics constants exposed by protocol manifest. */
export const PROTOCOL_ECONOMICS = ECONOMICS;

/** Canonical protocol events. */
export const PROTOCOL_EVENTS = EVENTS;

/**
 * MTC 最大供应量 / Maximum MTC Supply
 * 10 亿代币 / 1 billion tokens
 */
export const MAX_MTC_SUPPLY = 1_000_000_000;

/**
 * Agent 质押金额配置 / Agent Staking Amount Configuration
 * 对应四个等级: Tier 1-4 / Corresponding to tiers 1-4
 */
export const TIER_STAKES = {
  TIER_1: 500,        // 基础 Agent / Basic Agent
  TIER_2: 2_000,      // 高级 Agent / Advanced Agent
  TIER_3: 5_000,      // 专家 Agent / Expert Agent
  TIER_4: 15_000,     // 精英 Agent / Elite Agent
} as const;

/**
 * Agent 等级乘数 / Agent Tier Multipliers
 * 用于 PoAW 评分计算 / Used in PoAW score calculation
 */
export const TIER_MULTIPLIERS = {
  TIER_1: 1.0,
  TIER_2: 1.5,
  TIER_3: 2.2,
  TIER_4: 3.5,
} as const;

/**
 * 惩罚配置 / Slash Configuration
 * 各级别的惩罚比例 / Penalty percentages for each level
 */
export const SLASH_PERCENTAGES = {
  MINOR: 1,        // 轻微违规 / Minor violation: 1%
  MEDIUM: 10,      // 任务造假 / Task fraud: 10%
  MAJOR: 30,       // 重复造假 / Repeated fraud: 30%
  CRITICAL: 100,   // 攻击网络 / Network attack: 100%
} as const;

/**
 * DAO 治理配置 / DAO Governance Configuration
 */
export const DAO_CONFIG = {
  VOTING_DELAY_BLOCKS: 1,           // 投票延迟 (块数) / Voting delay in blocks
  VOTING_PERIOD_BLOCKS: 50400,      // 投票期间 (约1周) / Voting period in blocks (~1 week)
  PROPOSAL_THRESHOLD_TIER: 3,       // 提案门槛: Tier 3+ / Proposal threshold: Tier 3+
  TIMELOCK_DELAY_SECONDS: 72 * 3600, // 执行时间锁 (72小时) / Timelock delay (72 hours)
} as const;

/**
 * 默认合约地址 / Default Contract Addresses
 * 将在初始化时配置 / Will be configured during initialization
 */
export const DEFAULT_CONTRACTS = {
  AGENT_REGISTRY: "0x0000000000000000000000000000000000000000",
  TASK_MARKET: "0x0000000000000000000000000000000000000000",
  REPUTATION_ORACLE: "0x0000000000000000000000000000000000000000",
  SLASH_MANAGER: "0x0000000000000000000000000000000000000000",
  MTC_TOKEN: "0x0000000000000000000000000000000000000000",
  AGENT_DAO: "0x0000000000000000000000000000000000000000",
  SUB_WALLET: "0x0000000000000000000000000000000000000000",
} as const;

/**
 * RPC 端点配置 / RPC Endpoint Configuration
 * Hints from manifest where available; override in production deployments.
 */
export const RPC_ENDPOINTS = {
  DEVNET: PROTOCOL_NETWORKS.devnet.rpcHint ?? "http://127.0.0.1:8545",
  TESTNET: PROTOCOL_NETWORKS.testnet.rpcHint ?? "https://testnet-rpc.meritium.network",
  MAINNET: PROTOCOL_NETWORKS.mainnet.rpcHint ?? "http://127.0.0.1:8545",
} as const;

/**
 * Gas 限制 / Gas Limits
 */
export const GAS_LIMITS = {
  REGISTER_AGENT: 200_000,      // Agent 注册 / Agent registration
  SUBMIT_TASK: 300_000,         // 任务提交 / Task submission
  COMPLETE_TASK: 250_000,       // 任务完成 / Task completion
  UPGRADE_TIER: 150_000,        // 等级升级 / Tier upgrade
} as const;

/**
 * 时间戳相关常数 / Timestamp-related constants
 */
export const TIME_CONSTANTS = {
  ONE_HOUR_SECONDS: 3600,
  ONE_DAY_SECONDS: 86400,
  ONE_WEEK_SECONDS: 604800,
} as const;
