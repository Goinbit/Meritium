/**
 * Meritium SDK 入口点 / Meritium SDK Entry Point
 * 导出所有公共 API 和类型
 * Exports all public APIs and types
 */

// 客户端
export { MeritiumClient, ChainStatus, default } from "./client";

// 事件系统
export {
  MeritiumEventEmitter,
  MeritiumEvent,
  AgentRegisteredEvent,
  TaskCreatedEvent,
  TaskCompletedEvent,
  RewardMintedEvent,
  AgentSlashedEvent,
  ProposalCreatedEvent,
  TransferToMasterEvent,
  EventFilter,
  EventCallback,
  Unsubscribe,
} from "./events";

// 模块
export { AgentModule } from "./modules/agent";
export { TaskModule } from "./modules/task";
export { ReputationModule } from "./modules/reputation";
export { DAOModule } from "./modules/dao";
export { WalletModule, SubWalletInfo } from "./modules/wallet";
export { SlashModule } from "./modules/slash";
export { TokenModule } from "./modules/token";

// 错误类
export {
  MeritiumSDKError,
  ContractError,
  InsufficientStakeError,
  AgentNotFoundError,
  TaskNotFoundError,
  ProposalNotFoundError,
  UnauthorizedError,
  NetworkError,
  InvalidParameterError,
  TransactionFailedError,
  TransactionTimeoutError,
  ConfigurationError,
  InsufficientBalanceError,
  isError,
  getErrorMessage,
} from "./errors";

// 工具函数
export {
  formatMTC,
  parseMTC,
  shortenAddress,
  shortenAgentId,
  formatTier,
  formatTimestamp,
  formatRelativeTime,
  formatPercentage,
  formatCompactNumber,
} from "./utils/format";

export {
  isValidAddress,
  isValidAgentId,
  isValidTier,
  isValidQualityScore,
  isValidReputationScore,
  validateStakeAmount,
  getTierForStakeAmount,
  isValidTaskType,
  isValidTaskStatus,
  isValidSlashLevel,
  isValidTimestamp,
  areValidAddresses,
  validateAgentInfo,
  ValidationResult,
} from "./utils/validation";

// 版本信息
export {
  SDK_VERSION,
  SDK_VERSION_PARTS,
  SUPPORTED_CHAIN_IDS,
  MIN_SOLIDITY_VERSION,
  MIN_ETHERS_VERSION,
  RELEASE_INFO,
  getVersionInfo,
  isVersionCompatible,
  isSupportedChain,
} from "./version";

// 类型定义
export {
  AgentInfo,
  AgentTier,
  TaskInfo,
  TaskResult,
  TaskRewardSignal,
  TaskType,
  TaskStatus,
  PoAWScoreResult,
  SlashLevel,
  SlashRecord,
  Proposal,
  ProposalStatus,
  MeritiumConfig,
  TransactionOptions,
  SDKInitOptions,
} from "./types";

// 常量
export {
  MERITIUM_CHAIN_ID,
  MERITIUM_CHAIN_IDS,
  AGENT_PRECOMPILE_ADDRESS,
  SYSTEM_CONTRACT_ADDRESSES,
  PROTOCOL_KNOWN_ADDRESSES,
  PROTOCOL_ECONOMICS,
  PROTOCOL_EVENTS,
  MAX_MTC_SUPPLY,
  TIER_STAKES,
  TIER_MULTIPLIERS,
  SLASH_PERCENTAGES,
  DAO_CONFIG,
  DEFAULT_CONTRACTS,
  RPC_ENDPOINTS,
  GAS_LIMITS,
  TIME_CONSTANTS,
} from "./constants";

// 协议清单（manifest 派生）
export {
  PROTOCOL_MANIFEST_VERSION,
  PROTOCOL_MANIFEST_STATUS,
  PROTOCOL_NETWORKS,
  SYSTEM_CONTRACTS,
  PRECOMPILES,
  KNOWN_ADDRESSES,
  ECONOMICS,
  EVENTS,
  DEFAULT_CHAIN_ID,
  getNetworkByChainId,
} from "./protocol";
export type { ProtocolNetworkName } from "./protocol";
