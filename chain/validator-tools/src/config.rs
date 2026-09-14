use serde::{Deserialize, Serialize};
use std::path::Path;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ValidatorConfig {
    pub validator: ValidatorInfo,
    pub node: NodeConfig,
    pub network: NetworkConfig,
    pub created_at: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ValidatorInfo {
    pub id: u64,
    pub public_key: String,
    pub ethereum_address: String,
    pub stake_amount: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct NodeConfig {
    pub node_id: u64,
    pub data_dir: String,
    pub log_level: String,
    pub max_peers: u16,
    pub sync_mode: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct NetworkConfig {
    pub listen_addr: String,
    pub p2p_port: u16,
    pub http_port: u16,
    pub ws_port: u16,
    pub metrics_port: u16,
}

pub async fn generate_config(
    pubkey_path: &Path,
    node_id: u64,
    p2p_port: u16,
    rpc_port: u16,
    stake: u128,
    output: &Path,
) -> anyhow::Result<()> {
    tracing::info!("Generating validator configuration");

    // Read public key file
    let pubkey_content = std::fs::read_to_string(pubkey_path)?;
    let pubkey: serde_json::Value = serde_json::from_str(&pubkey_content)?;

    let public_key = pubkey["ed25519"]["public_key"]
        .as_str()
        .unwrap_or("0x0")
        .to_string();
    let ethereum_address = pubkey["ethereum_address"]
        .as_str()
        .unwrap_or("0x0")
        .to_string();

    let config = ValidatorConfig {
        validator: ValidatorInfo {
            id: node_id,
            public_key,
            ethereum_address,
            stake_amount: stake.to_string(),
        },
        node: NodeConfig {
            node_id,
            data_dir: format!("./data/validator-{}", node_id),
            log_level: "info".to_string(),
            max_peers: 100,
            sync_mode: "full".to_string(),
        },
        network: NetworkConfig {
            listen_addr: "0.0.0.0".to_string(),
            p2p_port,
            http_port: rpc_port,
            ws_port: rpc_port + 1000,
            metrics_port: 9090,
        },
        created_at: chrono::Utc::now().to_rfc3339(),
    };

    let json = serde_json::to_string_pretty(&config)?;
    std::fs::write(output, json)?;

    tracing::info!("Configuration written to: {}", output.display());

    println!("Validator {} config generated:", node_id);
    println!("  P2P Port:  {}", config.network.p2p_port);
    println!("  RPC Port:  {}", config.network.http_port);
    println!("  WS Port:   {}", config.network.ws_port);
    println!("  Stake:     {} wei", stake);

    Ok(())
}

pub async fn list_validators(path: &Path) -> anyhow::Result<()> {
    tracing::info!("Listing validator configurations in {}", path.display());

    let mut configs = Vec::new();

    // Find all validator config files
    if path.is_dir() {
        for entry in std::fs::read_dir(path)? {
            let entry = entry?;
            let file_path = entry.path();

            if file_path.extension().map_or(false, |ext| ext == "json") {
                let filename = file_path.file_name().unwrap();
                if filename
                    .to_string_lossy()
                    .contains("validator")
                {
                    let content = std::fs::read_to_string(&file_path)?;
                    if let Ok(config) = serde_json::from_str::<ValidatorConfig>(&content) {
                        configs.push((filename.to_string_lossy().to_string(), config));
                    }
                }
            }
        }
    }

    if configs.is_empty() {
        println!("No validator configurations found in {}", path.display());
        return Ok(());
    }

    configs.sort_by_key(|(_, cfg)| cfg.validator.id);

    println!("\n=== Validator Configurations ===\n");
    println!(
        "{:<5} {:<40} {:<15} {}",
        "ID", "Address", "P2P Port", "Stake (wei)"
    );
    println!("{}", "=".repeat(80));

    for (_, config) in configs {
        println!(
            "{:<5} {:<40} {:<15} {}",
            config.validator.id,
            config.validator.ethereum_address,
            config.network.p2p_port,
            config.validator.stake_amount,
        );
    }

    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_config_structure() {
        let config = ValidatorConfig {
            validator: ValidatorInfo {
                id: 1,
                public_key: "0x123".to_string(),
                ethereum_address: "0xabc".to_string(),
                stake_amount: "1000".to_string(),
            },
            node: NodeConfig {
                node_id: 1,
                data_dir: "./data".to_string(),
                log_level: "info".to_string(),
                max_peers: 100,
                sync_mode: "full".to_string(),
            },
            network: NetworkConfig {
                listen_addr: "0.0.0.0".to_string(),
                p2p_port: 30303,
                http_port: 8545,
                ws_port: 9545,
                metrics_port: 9090,
            },
            created_at: chrono::Utc::now().to_rfc3339(),
        };

        let json = serde_json::to_string(&config).unwrap();
        assert!(json.contains("\"validator\""));
        assert!(json.contains("\"node\""));
        assert!(json.contains("\"network\""));
    }
}
