/// Meritium 网络标识和参数模块
///
/// 定义不同网络环境（主网、测试网、开发网）的标识和 P2P 配置。
///
/// Meritium Network Identification and Configuration Module
///
/// Defines identifiers and P2P configuration for different network environments
/// (mainnet, testnet, devnet).

use serde::{Deserialize, Serialize};

/// Meritium 网络标识枚举
///
/// Meritium network identification enum
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum NetworkId {
    /// 主网 / Mainnet
    Mainnet,

    /// 测试网 / Testnet
    Testnet,

    /// 开发网 / Devnet
    Devnet,
}

impl NetworkId {
    /// 获取网络的 Chain ID
    /// Get the chain ID for this network
    pub fn chain_id(&self) -> u64 {
        match self {
            NetworkId::Mainnet => 888,  // 0x378 (MTC)
            NetworkId::Testnet => 5067844,  // Testnet 相邻 ID / Adjacent ID for testnet
            NetworkId::Devnet => 5067845,   // Devnet 相邻 ID / Adjacent ID for devnet
        }
    }

    /// 获取网络名称
    /// Get the network name
    pub fn name(&self) -> &'static str {
        match self {
            NetworkId::Mainnet => "Meritium Mainnet",
            NetworkId::Testnet => "Meritium Testnet",
            NetworkId::Devnet => "Meritium Devnet",
        }
    }

    /// 获取网络的人类可读标识
    /// Get human-readable network identifier
    pub fn display_name(&self) -> &'static str {
        match self {
            NetworkId::Mainnet => "meritium-mainnet",
            NetworkId::Testnet => "meritium-testnet",
            NetworkId::Devnet => "meritium-devnet",
        }
    }
}

impl std::fmt::Display for NetworkId {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}", self.display_name())
    }
}

/// 网络配置结构体
///
/// Network configuration structure
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct NetworkConfig {
    /// 网络 ID
    /// Network ID
    pub network_id: NetworkId,

    /// Chain ID（对应网络的区块链 ID）
    /// Chain ID (blockchain ID for the network)
    pub chain_id: u64,

    /// 网络名称
    /// Network name
    pub name: String,

    /// 创世块哈希（启动时由创世块生成器填充）
    /// Genesis block hash (populated at launch by genesis generator)
    pub genesis_hash: String,

    /// Bootstrap 节点列表
    /// List of bootstrap nodes
    pub bootnodes: Vec<String>,

    /// P2P 网络配置
    /// P2P network configuration
    pub p2p_config: P2PConfig,

    /// HTTP RPC 默认端口
    /// Default HTTP RPC port
    pub http_port: u16,

    /// WebSocket RPC 默认端口
    /// Default WebSocket RPC port
    pub ws_port: u16,

    /// P2P 默认端口
    /// Default P2P port
    pub p2p_port: u16,
}

/// P2P 网络配置结构体
///
/// P2P network configuration structure
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct P2PConfig {
    /// 最大对等节点数
    /// Maximum number of peers
    pub max_peers: u32,

    /// 最少对等节点数
    /// Minimum number of peers
    pub min_peers: u32,

    /// 节点发现协议版本
    /// Node discovery protocol version
    pub protocol_version: u32,

    /// 连接超时时间（秒）
    /// Connection timeout in seconds
    pub connection_timeout: u64,

    /// 握手超时时间（秒）
    /// Handshake timeout in seconds
    pub handshake_timeout: u64,

    /// 是否启用对等节点发现
    /// Whether to enable peer discovery
    pub enable_discovery: bool,

    /// 是否启用 DHT（分布式哈希表）
    /// Whether to enable DHT (Distributed Hash Table)
    pub enable_dht: bool,

    /// NAT 穿透启用
    /// NAT traversal enabled
    pub enable_nat_traversal: bool,
}

impl Default for P2PConfig {
    /// 默认 P2P 配置
    /// Default P2P configuration
    fn default() -> Self {
        Self {
            max_peers: 200,
            min_peers: 5,
            protocol_version: 1,
            connection_timeout: 30,
            handshake_timeout: 10,
            enable_discovery: true,
            enable_dht: true,
            enable_nat_traversal: true,
        }
    }
}

impl NetworkConfig {
    /// 创建主网配置
    /// Create mainnet configuration
    pub fn mainnet() -> Self {
        Self {
            network_id: NetworkId::Mainnet,
            chain_id: NetworkId::Mainnet.chain_id(),
            name: "Meritium Mainnet".to_string(),
            genesis_hash: "0x0000000000000000000000000000000000000000000000000000000000000000"
                .to_string(),
            bootnodes: vec![
                "enode://node1@mainnet1.meritium.io:30303".to_string(),
                "enode://node2@mainnet2.meritium.io:30303".to_string(),
                "enode://node3@mainnet3.meritium.io:30303".to_string(),
            ],
            p2p_config: P2PConfig {
                max_peers: 200,
                min_peers: 10,
                ..Default::default()
            },
            http_port: 8545,
            ws_port: 8546,
            p2p_port: 30303,
        }
    }

    /// 创建测试网配置
    /// Create testnet configuration
    pub fn testnet() -> Self {
        Self {
            network_id: NetworkId::Testnet,
            chain_id: NetworkId::Testnet.chain_id(),
            name: "Meritium Testnet".to_string(),
            genesis_hash: "0x0000000000000000000000000000000000000000000000000000000000000001"
                .to_string(),
            bootnodes: vec![
                "enode://testnode1@testnet1.meritium.io:30303".to_string(),
                "enode://testnode2@testnet2.meritium.io:30303".to_string(),
            ],
            p2p_config: P2PConfig {
                max_peers: 100,
                min_peers: 5,
                ..Default::default()
            },
            http_port: 8545,
            ws_port: 8546,
            p2p_port: 30304,
        }
    }

    /// 创建开发网配置
    /// Create devnet configuration
    pub fn devnet() -> Self {
        Self {
            network_id: NetworkId::Devnet,
            chain_id: NetworkId::Devnet.chain_id(),
            name: "Meritium Devnet".to_string(),
            genesis_hash: "0x0000000000000000000000000000000000000000000000000000000000000002"
                .to_string(),
            bootnodes: vec![
                "enode://devnode@localhost:30305".to_string(),
            ],
            p2p_config: P2PConfig {
                max_peers: 50,
                min_peers: 1,
                ..Default::default()
            },
            http_port: 8545,
            ws_port: 8546,
            p2p_port: 30305,
        }
    }

    /// 获取网络的 Chain ID（十六进制）
    /// Get the network's chain ID in hexadecimal format
    pub fn chain_id_hex(&self) -> String {
        format!("0x{:X}", self.chain_id)
    }

    /// 验证网络配置的有效性
    /// Validate the network configuration validity
    pub fn validate(&self) -> Result<(), String> {
        if self.name.is_empty() {
            return Err("Network name cannot be empty".to_string());
        }

        if self.bootnodes.is_empty() {
            return Err("At least one bootnode must be configured".to_string());
        }

        if self.p2p_config.max_peers < self.p2p_config.min_peers {
            return Err(
                "max_peers must be greater than or equal to min_peers".to_string()
            );
        }

        if self.http_port == 0 || self.ws_port == 0 || self.p2p_port == 0 {
            return Err("Port numbers cannot be zero".to_string());
        }

        Ok(())
    }
}

/// 获取指定网络的配置
///
/// Get configuration for a specific network
pub fn get_network_config(network: NetworkId) -> NetworkConfig {
    match network {
        NetworkId::Mainnet => NetworkConfig::mainnet(),
        NetworkId::Testnet => NetworkConfig::testnet(),
        NetworkId::Devnet => NetworkConfig::devnet(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_network_id_chain_ids() {
        assert_eq!(NetworkId::Mainnet.chain_id(), 888);
        assert_eq!(NetworkId::Testnet.chain_id(), 5067844);
        assert_eq!(NetworkId::Devnet.chain_id(), 5067845);
    }

    #[test]
    fn test_network_id_names() {
        assert_eq!(NetworkId::Mainnet.name(), "Meritium Mainnet");
        assert_eq!(NetworkId::Testnet.name(), "Meritium Testnet");
        assert_eq!(NetworkId::Devnet.name(), "Meritium Devnet");
    }

    #[test]
    fn test_network_id_display_names() {
        assert_eq!(NetworkId::Mainnet.display_name(), "meritium-mainnet");
        assert_eq!(NetworkId::Testnet.display_name(), "meritium-testnet");
        assert_eq!(NetworkId::Devnet.display_name(), "meritium-devnet");
    }

    #[test]
    fn test_network_id_display() {
        assert_eq!(NetworkId::Mainnet.to_string(), "meritium-mainnet");
        assert_eq!(NetworkId::Testnet.to_string(), "meritium-testnet");
        assert_eq!(NetworkId::Devnet.to_string(), "meritium-devnet");
    }

    #[test]
    fn test_p2p_config_default() {
        let config = P2PConfig::default();
        assert_eq!(config.max_peers, 200);
        assert_eq!(config.min_peers, 5);
        assert_eq!(config.protocol_version, 1);
        assert_eq!(config.connection_timeout, 30);
        assert_eq!(config.handshake_timeout, 10);
        assert!(config.enable_discovery);
        assert!(config.enable_dht);
        assert!(config.enable_nat_traversal);
    }

    #[test]
    fn test_network_config_mainnet() {
        let config = NetworkConfig::mainnet();
        assert_eq!(config.network_id, NetworkId::Mainnet);
        assert_eq!(config.chain_id, 888);
        assert_eq!(config.name, "Meritium Mainnet");
        assert!(!config.bootnodes.is_empty());
        assert!(config.validate().is_ok());
    }

    #[test]
    fn test_network_config_testnet() {
        let config = NetworkConfig::testnet();
        assert_eq!(config.network_id, NetworkId::Testnet);
        assert_eq!(config.chain_id, 5067844);
        assert_eq!(config.name, "Meritium Testnet");
        assert!(!config.bootnodes.is_empty());
        assert!(config.validate().is_ok());
    }

    #[test]
    fn test_network_config_devnet() {
        let config = NetworkConfig::devnet();
        assert_eq!(config.network_id, NetworkId::Devnet);
        assert_eq!(config.chain_id, 5067845);
        assert_eq!(config.name, "Meritium Devnet");
        assert!(!config.bootnodes.is_empty());
        assert!(config.validate().is_ok());
    }

    #[test]
    fn test_network_config_chain_id_hex() {
        let config = NetworkConfig::mainnet();
        assert_eq!(config.chain_id_hex(), "0x378");

        let config = NetworkConfig::testnet();
        assert_eq!(config.chain_id_hex(), "0x4D5444");

        let config = NetworkConfig::devnet();
        assert_eq!(config.chain_id_hex(), "0x4D5445");
    }

    #[test]
    fn test_network_config_validate() {
        let mut config = NetworkConfig::mainnet();
        assert!(config.validate().is_ok());

        config.name = String::new();
        assert!(config.validate().is_err());

        config.name = "Meritium Mainnet".to_string();
        config.bootnodes.clear();
        assert!(config.validate().is_err());

        config.bootnodes.push("enode://test".to_string());
        config.p2p_config.max_peers = 10;
        config.p2p_config.min_peers = 20;
        assert!(config.validate().is_err());
    }

    #[test]
    fn test_get_network_config() {
        let mainnet = get_network_config(NetworkId::Mainnet);
        assert_eq!(mainnet.network_id, NetworkId::Mainnet);

        let testnet = get_network_config(NetworkId::Testnet);
        assert_eq!(testnet.network_id, NetworkId::Testnet);

        let devnet = get_network_config(NetworkId::Devnet);
        assert_eq!(devnet.network_id, NetworkId::Devnet);
    }

    #[test]
    fn test_network_config_serialize_deserialize() {
        let original = NetworkConfig::mainnet();
        let json = serde_json::to_string(&original).unwrap();
        let deserialized: NetworkConfig = serde_json::from_str(&json).unwrap();
        assert_eq!(original.network_id, deserialized.network_id);
        assert_eq!(original.chain_id, deserialized.chain_id);
    }

    #[test]
    fn test_network_id_serialize_deserialize() {
        let id = NetworkId::Mainnet;
        let json = serde_json::to_string(&id).unwrap();
        let deserialized: NetworkId = serde_json::from_str(&json).unwrap();
        assert_eq!(id, deserialized);
    }

    #[test]
    fn test_p2p_config_serialize_deserialize() {
        let original = P2PConfig::default();
        let json = serde_json::to_string(&original).unwrap();
        let deserialized: P2PConfig = serde_json::from_str(&json).unwrap();
        assert_eq!(original.max_peers, deserialized.max_peers);
        assert_eq!(original.min_peers, deserialized.min_peers);
    }

    #[test]
    fn test_network_config_port_allocation() {
        let mainnet = NetworkConfig::mainnet();
        assert_eq!(mainnet.http_port, 8545);
        assert_eq!(mainnet.ws_port, 8546);
        assert_eq!(mainnet.p2p_port, 30303);

        let testnet = NetworkConfig::testnet();
        assert_eq!(testnet.http_port, 8545);
        assert_eq!(testnet.ws_port, 8546);
        assert_eq!(testnet.p2p_port, 30304);

        let devnet = NetworkConfig::devnet();
        assert_eq!(devnet.http_port, 8545);
        assert_eq!(devnet.ws_port, 8546);
        assert_eq!(devnet.p2p_port, 30305);
    }
}
