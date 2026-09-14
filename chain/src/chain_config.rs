/// Meritium 链配置模块
///
/// 此模块定义 Meritium 区块链的核心配置参数，包括共识参数、
/// Agent 配置和链的默认设置。
///
/// Meritium Chain Configuration Module
///
/// This module defines the core configuration parameters for the Meritium blockchain,
/// including consensus parameters, agent configuration, and chain defaults.

use serde::{Deserialize, Serialize};

/// Meritium 区块链标准的 Chain ID
/// 888 = 0x378 (Meritium 主网)
///
/// Standard Chain ID for Meritium blockchain
/// 888 = 0x378 (Meritium mainnet)
pub const MERITIUM_CHAIN_ID: u64 = 888;

/// Agent 预编译合约地址 (0x0101)
///
/// Precompile contract address for Agent identity verification
pub const AGENT_PRECOMPILE_ADDRESS: u64 = 0x0101;

/// MonadBFT 共识参数结构体
///
/// Consensus parameters for MonadBFT (improved HotStuff BFT)
// Note: Eq is intentionally NOT derived because `consensus_threshold: f64` does not
// implement `Eq` (f64 is not totally ordered due to NaN). PartialEq is sufficient here.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct ConsensusParams {
    /// 平均区块时间（秒）
    /// Average block time in seconds
    pub block_time: u64,

    /// 验证者最小数量（主网启动需要至少 15 个活跃验证者）
    /// Minimum number of validators (mainnet launch requires ≥15 active validators)
    pub min_validators: u32,

    /// 验证者最大数量（维持去中心化）
    /// Maximum number of validators (maintain decentralization)
    pub max_validators: u32,

    /// 一个 Epoch 的区块数（每 1024 个区块为一个 Epoch）
    /// Number of blocks per epoch (1024 blocks per epoch)
    pub epoch_length: u64,

    /// 终最终性所需的区块确认数
    /// Number of block confirmations required for finality
    pub finality_delay: u64,

    /// BFT 三分之二的验证者需投票确认
    /// BFT requires 2/3 of validators to vote for confirmation
    pub consensus_threshold: f64,
}

impl Default for ConsensusParams {
    /// Meritium 默认共识参数
    /// Default consensus parameters for Meritium
    fn default() -> Self {
        Self {
            block_time: 2,                    // 2 秒区块时间 / 2 second block time
            min_validators: 15,               // 最小 15 个验证者 / Minimum 15 validators
            max_validators: 128,              // 最多 128 个验证者 / Maximum 128 validators
            epoch_length: 1024,               // 1024 个区块 1 个 Epoch / 1 epoch = 1024 blocks
            finality_delay: 2,                // 2 个区块确认 / 2 block confirmations for finality
            consensus_threshold: 0.6666667,   // 2/3 投票阈值 / 2/3 voting threshold
        }
    }
}

impl ConsensusParams {
    /// 验证共识参数的有效性
    /// Validate consensus parameters validity
    pub fn validate(&self) -> Result<(), String> {
        if self.min_validators < 3 {
            return Err("min_validators 必须 ≥ 3".to_string());
        }
        if self.max_validators < self.min_validators {
            return Err("max_validators 必须 ≥ min_validators".to_string());
        }
        if self.block_time == 0 {
            return Err("block_time 不能为 0".to_string());
        }
        if self.epoch_length == 0 {
            return Err("epoch_length 不能为 0".to_string());
        }
        if !(0.5..=1.0).contains(&self.consensus_threshold) {
            return Err("consensus_threshold 必须在 0.5 到 1.0 之间".to_string());
        }
        Ok(())
    }
}

/// Agent 配置参数结构体
///
/// Configuration parameters for AI Agents on Meritium
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct AgentConfig {
    /// 每个区块内能处理的最大 Agent 数量
    /// Maximum number of agents that can be processed per block
    pub max_agents_per_block: u32,

    /// 是否启用 Agent 状态分区（独立 State Trie 分区）
    /// Whether to enable Agent state partitioning (independent State Trie partitions)
    pub enable_agent_state_partition: bool,

    /// Agent 预编译合约的 Gas 成本
    /// Gas cost for Agent precompile operations
    pub precompile_gas_cost: u64,

    /// 最小 Agent 质押量（以 Wei 为单位）
    /// Minimum Agent stake amount (in Wei)
    pub min_agent_stake: u128,

    /// Agent 状态同步的目标块时间（秒）
    /// Target block time for Agent state synchronization in seconds
    pub state_sync_interval: u64,

    /// 是否启用 Agent 任务追踪
    /// Whether to enable Agent task lifecycle tracking
    pub enable_task_tracking: bool,
}

impl Default for AgentConfig {
    /// Meritium 默认 Agent 配置
    /// Default Agent configuration for Meritium
    fn default() -> Self {
        Self {
            max_agents_per_block: 1000,                    // 每个区块最多 1000 个 Agent / Max 1000 agents per block
            enable_agent_state_partition: true,             // 启用 Agent 状态分区 / Enable state partitioning
            precompile_gas_cost: 3000,                      // 3000 Gas / 3000 Gas
            min_agent_stake: 500_000_000_000_000_000u128,  // 0.5 MTC 最小质押 / 0.5 MTC minimum stake
            state_sync_interval: 10,                        // 每 10 秒同步一次 / Sync every 10 seconds
            enable_task_tracking: true,                     // 启用任务追踪 / Enable task tracking
        }
    }
}

impl AgentConfig {
    /// 验证 Agent 配置的有效性
    /// Validate Agent configuration validity
    pub fn validate(&self) -> Result<(), String> {
        if self.max_agents_per_block == 0 {
            return Err("max_agents_per_block 不能为 0".to_string());
        }
        if self.precompile_gas_cost == 0 {
            return Err("precompile_gas_cost 不能为 0".to_string());
        }
        if self.min_agent_stake == 0 {
            return Err("min_agent_stake 不能为 0".to_string());
        }
        if self.state_sync_interval == 0 {
            return Err("state_sync_interval 不能为 0".to_string());
        }
        Ok(())
    }
}

/// Meritium 链配置主结构体
///
/// Main Meritium chain configuration structure
// Eq cannot be derived because this struct contains `ConsensusParams` which has `f64`.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct MeritiumChainConfig {
    /// 链 ID (888 = 0x378)
    /// Chain ID (888 = 0x378)
    pub chain_id: u64,

    /// 链名称
    /// Chain name
    pub chain_name: String,

    /// 共识参数
    /// Consensus parameters
    pub consensus: ConsensusParams,

    /// Agent 配置
    /// Agent configuration
    pub agent: AgentConfig,

    /// Agent 预编译合约地址
    /// Agent precompile contract address
    pub agent_precompile_address: u64,

    /// 创世块的网络参数
    /// Genesis block network parameters
    pub genesis_validators_count: u32,
}

impl Default for MeritiumChainConfig {
    /// Meritium 默认链配置
    /// Default Meritium chain configuration
    fn default() -> Self {
        Self {
            chain_id: MERITIUM_CHAIN_ID,
            chain_name: "Meritium".to_string(),
            consensus: ConsensusParams::default(),
            agent: AgentConfig::default(),
            agent_precompile_address: AGENT_PRECOMPILE_ADDRESS,
            genesis_validators_count: 1,  // 初始 1 个验证者 / Initial 1 validator
        }
    }
}

impl MeritiumChainConfig {
    /// 创建 Meritium 主网配置
    /// Create Meritium mainnet configuration
    pub fn mainnet() -> Self {
        Self::default()
    }

    /// 创建 Meritium 测试网配置
    /// Create Meritium testnet configuration
    pub fn testnet() -> Self {
        let mut config = Self::default();
        config.chain_name = "Meritium Testnet".to_string();
        config.genesis_validators_count = 3;  // 测试网 3 个验证者 / 3 validators for testnet
        config
    }

    /// 创建 Meritium 开发网配置
    /// Create Meritium devnet configuration
    pub fn devnet() -> Self {
        let mut config = Self::default();
        config.chain_name = "Meritium Devnet".to_string();
        config.consensus.block_time = 1;      // 开发网 1 秒出块 / 1 second block time for devnet
        config.consensus.epoch_length = 64;   // 开发网 64 块 1 Epoch / 64 blocks per epoch for devnet
        config.genesis_validators_count = 1;  // 开发网 1 个验证者 / 1 validator for devnet
        config
    }

    /// 验证整个链配置的有效性
    /// Validate the entire chain configuration validity
    pub fn validate(&self) -> Result<(), String> {
        if self.chain_id != MERITIUM_CHAIN_ID {
            return Err(format!(
                "chain_id 必须为 {}，得到 {}",
                MERITIUM_CHAIN_ID, self.chain_id
            ));
        }

        if self.chain_name.is_empty() {
            return Err("chain_name 不能为空".to_string());
        }

        if self.genesis_validators_count == 0 {
            return Err("genesis_validators_count 不能为 0".to_string());
        }

        self.consensus.validate()?;
        self.agent.validate()?;

        Ok(())
    }

    /// 获取链的 Chain ID（十六进制）
    /// Get chain ID in hexadecimal format
    pub fn chain_id_hex(&self) -> String {
        format!("0x{:X}", self.chain_id)
    }

    /// 获取链的预期年度奖励率（用于经济模型计算）
    /// Get estimated annual reward rate (for economic model calculation)
    pub fn estimated_annual_reward_rate(&self) -> f64 {
        let blocks_per_year = (365 * 24 * 3600) / self.consensus.block_time;
        // 假设基础奖励每块 1 MTC / Assuming 1 MTC base reward per block
        blocks_per_year as f64
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_meritium_chain_id() {
        assert_eq!(MERITIUM_CHAIN_ID, 888);
        assert_eq!(MERITIUM_CHAIN_ID, 0x378);
    }

    #[test]
    fn test_agent_precompile_address() {
        assert_eq!(AGENT_PRECOMPILE_ADDRESS, 0x0101);
    }

    #[test]
    fn test_consensus_params_default() {
        let params = ConsensusParams::default();
        assert_eq!(params.block_time, 2);
        assert_eq!(params.min_validators, 15);
        assert_eq!(params.max_validators, 128);
        assert_eq!(params.epoch_length, 1024);
        assert_eq!(params.finality_delay, 2);
    }

    #[test]
    fn test_consensus_params_validate() {
        let valid = ConsensusParams::default();
        assert!(valid.validate().is_ok());

        let mut invalid = ConsensusParams::default();
        invalid.min_validators = 0;
        assert!(invalid.validate().is_err());

        let mut invalid = ConsensusParams::default();
        invalid.max_validators = 5;
        assert!(invalid.validate().is_err());

        let mut invalid = ConsensusParams::default();
        invalid.block_time = 0;
        assert!(invalid.validate().is_err());

        let mut invalid = ConsensusParams::default();
        invalid.consensus_threshold = 1.5;
        assert!(invalid.validate().is_err());
    }

    #[test]
    fn test_agent_config_default() {
        let config = AgentConfig::default();
        assert_eq!(config.max_agents_per_block, 1000);
        assert!(config.enable_agent_state_partition);
        assert_eq!(config.precompile_gas_cost, 3000);
        assert!(config.enable_task_tracking);
    }

    #[test]
    fn test_agent_config_validate() {
        let valid = AgentConfig::default();
        assert!(valid.validate().is_ok());

        let mut invalid = AgentConfig::default();
        invalid.max_agents_per_block = 0;
        assert!(invalid.validate().is_err());

        let mut invalid = AgentConfig::default();
        invalid.precompile_gas_cost = 0;
        assert!(invalid.validate().is_err());

        let mut invalid = AgentConfig::default();
        invalid.min_agent_stake = 0;
        assert!(invalid.validate().is_err());
    }

    #[test]
    fn test_meritium_chain_config_default() {
        let config = MeritiumChainConfig::default();
        assert_eq!(config.chain_id, MERITIUM_CHAIN_ID);
        assert_eq!(config.chain_name, "Meritium");
        assert_eq!(config.agent_precompile_address, AGENT_PRECOMPILE_ADDRESS);
        assert!(config.validate().is_ok());
    }

    #[test]
    fn test_meritium_chain_config_mainnet() {
        let config = MeritiumChainConfig::mainnet();
        assert_eq!(config.chain_id, MERITIUM_CHAIN_ID);
        assert_eq!(config.chain_name, "Meritium");
        assert!(config.validate().is_ok());
    }

    #[test]
    fn test_meritium_chain_config_testnet() {
        let config = MeritiumChainConfig::testnet();
        assert_eq!(config.chain_id, MERITIUM_CHAIN_ID);
        assert_eq!(config.chain_name, "Meritium Testnet");
        assert_eq!(config.genesis_validators_count, 3);
        assert!(config.validate().is_ok());
    }

    #[test]
    fn test_meritium_chain_config_devnet() {
        let config = MeritiumChainConfig::devnet();
        assert_eq!(config.chain_id, MERITIUM_CHAIN_ID);
        assert_eq!(config.chain_name, "Meritium Devnet");
        assert_eq!(config.consensus.block_time, 1);
        assert_eq!(config.consensus.epoch_length, 64);
        assert!(config.validate().is_ok());
    }

    #[test]
    fn test_chain_id_hex() {
        let config = MeritiumChainConfig::default();
        assert_eq!(config.chain_id_hex(), "0x378");
    }

    #[test]
    fn test_validate_chain_config() {
        let mut config = MeritiumChainConfig::default();
        assert!(config.validate().is_ok());

        config.chain_id = 12345;
        assert!(config.validate().is_err());

        config.chain_id = MERITIUM_CHAIN_ID;
        config.chain_name = String::new();
        assert!(config.validate().is_err());

        config.chain_name = "Meritium".to_string();
        config.genesis_validators_count = 0;
        assert!(config.validate().is_err());
    }

    #[test]
    fn test_estimated_annual_reward_rate() {
        let config = MeritiumChainConfig::default();
        let annual_blocks = (365 * 24 * 3600) / config.consensus.block_time;
        let estimated = config.estimated_annual_reward_rate();
        assert!((estimated - annual_blocks as f64).abs() < 1.0);
    }

    #[test]
    fn test_serialize_deserialize() {
        let original = MeritiumChainConfig::default();
        let json = serde_json::to_string(&original).unwrap();
        let deserialized: MeritiumChainConfig = serde_json::from_str(&json).unwrap();
        assert_eq!(original, deserialized);
    }

    #[test]
    fn test_consensus_params_serialize_deserialize() {
        let original = ConsensusParams::default();
        let json = serde_json::to_string(&original).unwrap();
        let deserialized: ConsensusParams = serde_json::from_str(&json).unwrap();
        assert_eq!(original, deserialized);
    }

    #[test]
    fn test_agent_config_serialize_deserialize() {
        let original = AgentConfig::default();
        let json = serde_json::to_string(&original).unwrap();
        let deserialized: AgentConfig = serde_json::from_str(&json).unwrap();
        assert_eq!(original, deserialized);
    }
}
