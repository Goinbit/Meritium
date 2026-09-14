/**
 * Type definitions for Meritium Monitoring System
 */

export enum AlertLevel {
  INFO = 'INFO',
  WARNING = 'WARNING',
  CRITICAL = 'CRITICAL',
}

export enum AlertTopic {
  BLOCK_PRODUCTION = 'BLOCK_PRODUCTION',
  AGENT_ACTIVITY = 'AGENT_ACTIVITY',
  TASK_MARKET = 'TASK_MARKET',
  POAW_EMISSION = 'POAW_EMISSION',
  VALIDATOR_HEALTH = 'VALIDATOR_HEALTH',
  NETWORK_HEALTH = 'NETWORK_HEALTH',
  CONTRACT_ERRORS = 'CONTRACT_ERRORS',
  REPUTATION_ANOMALY = 'REPUTATION_ANOMALY',
  STAKE_SLASH = 'STAKE_SLASH',
}

export interface Alert {
  id: string;
  level: AlertLevel;
  topic: AlertTopic;
  title: string;
  message: string;
  timestamp: number;
  metadata: Record<string, any>;
  acknowledged: boolean;
  acknowledgedAt?: number;
  acknowledgedBy?: string;
  resolvedAt?: number;
}

export interface AlertThreshold {
  topic: AlertTopic;
  infoThreshold: number;
  warningThreshold: number;
  criticalThreshold: number;
  enabled: boolean;
}

export interface BlockInfo {
  number: number;
  hash: string;
  parentHash: string;
  timestamp: number;
  miner: string;
  gasUsed: string;
  gasLimit: string;
  transactions: number;
  difficulty: string;
}

export interface AgentActivityMetrics {
  totalAgents: number;
  activeAgents: number;
  newRegistrations: number;
  deactivations: number;
  slashes: number;
  totalStaked: string;
  averageReputation: number;
  tierDistribution: {
    tier1: number;
    tier2: number;
    tier3: number;
    tier4: number;
  };
}

export interface TaskMarketMetrics {
  totalTasks: number;
  pendingTasks: number;
  activeTasks: number;
  completedTasks: number;
  failedTasks: number;
  averageCompletionTime: number;
  totalRewardsDistributed: string;
  averageRewardValue: string;
}

export interface PoAWMetrics {
  emissionRate: string;
  totalMinted: string;
  burnRate: string;
  netEmission: string;
  rewardDistribution: {
    computation: string;
    data: string;
    verification: string;
    creative: string;
    coordination: string;
  };
}

export interface ValidatorMetrics {
  totalValidators: number;
  activeValidators: number;
  inactiveValidators: number;
  averageUptime: number;
  proposedBlocks: number;
  missedProposals: number;
  slashCount: number;
  validatorSet: ValidatorInfo[];
}

export interface ValidatorInfo {
  address: string;
  stake: string;
  isActive: boolean;
  uptime: number;
  blockCount: number;
  reputationScore: string;
  lastProposalBlock: number;
}

export interface NetworkHealthMetrics {
  blockTime: number;
  transactionPoolSize: number;
  pendingTransactions: number;
  averageGasPrice: string;
  networkLatency: number;
  peerCount: number;
  syncStatus: 'synced' | 'syncing' | 'behind';
  healthScore: number; // 0-100
}

export interface MetricsSnapshot {
  timestamp: number;
  blockInfo: BlockInfo;
  agentActivity: AgentActivityMetrics;
  taskMarket: TaskMarketMetrics;
  poaw: PoAWMetrics;
  validators: ValidatorMetrics;
  networkHealth: NetworkHealthMetrics;
}

export interface AlertConfig {
  webhookUrl?: string;
  webhookType?: 'discord' | 'slack' | 'pagerduty' | 'custom';
  batchAlerts?: boolean;
  batchInterval?: number;
  throttleWindow?: number; // milliseconds
  deduplicateWindow?: number; // milliseconds
  retryAttempts?: number;
  retryDelay?: number;
}

export interface HealthCheckResult {
  rpcHealth: {
    isHealthy: boolean;
    latency: number;
    lastCheck: number;
  };
  contractHealth: {
    isHealthy: boolean;
    responsiveContracts: string[];
    failedContracts: string[];
    lastCheck: number;
  };
  validatorHealth: {
    isHealthy: boolean;
    activeValidators: number;
    minValidators: number;
    lastCheck: number;
  };
  networkHealth: {
    isHealthy: boolean;
    peerCount: number;
    minPeers: number;
    lastCheck: number;
  };
  overallHealth: boolean;
}

export interface PrometheusMetric {
  name: string;
  help: string;
  type: 'counter' | 'gauge' | 'histogram' | 'summary';
  value: number;
  labels?: Record<string, string>;
  timestamp?: number;
}

export interface MonitorConfig {
  rpcUrl: string;
  chainId: number;
  contracts: {
    agentRegistry: string;
    taskMarket: string;
    reputationOracle: string;
    agentDAO: string;
    mtcToken: string;
  };
  pollingInterval: number; // milliseconds
  alertConfig: AlertConfig;
  thresholds: AlertThreshold[];
  metricsPort: number;
  enablePrometheus: boolean;
  enableLogging: boolean;
  logLevel: 'debug' | 'info' | 'warn' | 'error';
}
