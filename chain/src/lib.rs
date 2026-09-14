/// Meritium 链配置库
///
/// 这是 Meritium M1 模块的核心库，定义了 Monad Fork 基础配置。
/// 包含链配置、网络标识、共识参数和 Agent 配置。
///
/// Meritium Chain Configuration Library
///
/// This is the core library for the Meritium M1 module, defining the Monad Fork base configuration.
/// It contains chain configuration, network identification, consensus parameters, and Agent configuration.

pub mod chain_config;
pub mod network;
#[path = "../block/mod.rs"]
pub mod block; // M3 module: AgentBlockHeader + Agent State Partition

// 重新导出主要的公共类型和常量
// Re-export main public types and constants
pub use chain_config::{
    AgentConfig, ConsensusParams, MeritiumChainConfig, AGENT_PRECOMPILE_ADDRESS,
    MERITIUM_CHAIN_ID,
};
pub use network::{get_network_config, NetworkConfig, NetworkId, P2PConfig};
pub use block::prelude::*;

/// Meritium 链版本
/// Meritium chain version
pub const VERSION: &str = env!("CARGO_PKG_VERSION");

/// Meritium 项目名称
/// Meritium project name
pub const PROJECT_NAME: &str = "Meritium";

/// Meritium 标准 Chain ID (888 = 0x378)
/// Meritium standard Chain ID (888 = 0x378)
pub const MERITIUM_MAINNET_CHAIN_ID: u64 = 888;

/// 获取默认的 Meritium 链配置
/// Get the default Meritium chain configuration
pub fn get_default_config() -> MeritiumChainConfig {
    MeritiumChainConfig::mainnet()
}

/// 获取 Meritium 主网配置
/// Get Meritium mainnet configuration
pub fn get_mainnet_config() -> MeritiumChainConfig {
    MeritiumChainConfig::mainnet()
}

/// 获取 Meritium 测试网配置
/// Get Meritium testnet configuration
pub fn get_testnet_config() -> MeritiumChainConfig {
    MeritiumChainConfig::testnet()
}

/// 获取 Meritium 开发网配置
/// Get Meritium devnet configuration
pub fn get_devnet_config() -> MeritiumChainConfig {
    MeritiumChainConfig::devnet()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_default_config() {
        let config = get_default_config();
        assert_eq!(config.chain_id, MERITIUM_CHAIN_ID);
        assert!(config.validate().is_ok());
    }

    #[test]
    fn test_mainnet_config() {
        let config = get_mainnet_config();
        assert_eq!(config.chain_id, MERITIUM_MAINNET_CHAIN_ID);
        assert_eq!(config.chain_name, "Meritium");
        assert!(config.validate().is_ok());
    }

    #[test]
    fn test_testnet_config() {
        let config = get_testnet_config();
        assert_eq!(config.chain_id, MERITIUM_CHAIN_ID);
        assert_eq!(config.chain_name, "Meritium Testnet");
        assert!(config.validate().is_ok());
    }

    #[test]
    fn test_devnet_config() {
        let config = get_devnet_config();
        assert_eq!(config.chain_id, MERITIUM_CHAIN_ID);
        assert_eq!(config.chain_name, "Meritium Devnet");
        assert!(config.validate().is_ok());
    }

    #[test]
    fn test_constants() {
        assert_eq!(MERITIUM_CHAIN_ID, 888);
        assert_eq!(MERITIUM_MAINNET_CHAIN_ID, 888);
        assert_eq!(AGENT_PRECOMPILE_ADDRESS, 0x0101);
    }

    #[test]
    fn test_project_name() {
        assert_eq!(PROJECT_NAME, "Meritium");
    }
}
