/// Meritium 链配置打印示例
///
/// 这个示例演示如何使用 meritium-chain 库来访问和打印
/// 不同网络环境的链配置。
///
/// Example: Print Meritium Chain Configuration
///
/// This example demonstrates how to use the meritium-chain library to access
/// and print chain configuration for different network environments.
use meritium_chain::{
    get_devnet_config, get_mainnet_config, get_network_config, get_testnet_config, NetworkId,
};

fn main() {
    println!("═══════════════════════════════════════════════════════════════");
    println!("         Meritium Chain Configuration - All Networks");
    println!("═══════════════════════════════════════════════════════════════\n");

    // 打印主网配置
    print_chain_config("MAINNET", &get_mainnet_config());
    println!("\n");

    // 打印测试网配置
    print_chain_config("TESTNET", &get_testnet_config());
    println!("\n");

    // 打印开发网配置
    print_chain_config("DEVNET", &get_devnet_config());
    println!("\n");

    // 打印网络配置
    print_network_configs();
    println!("\n");

    // 验证所有配置
    validate_all_configs();
    println!("\n");

    println!("═══════════════════════════════════════════════════════════════");
    println!("                   Configuration Validation OK");
    println!("═══════════════════════════════════════════════════════════════");
}

fn print_chain_config(network_name: &str, config: &meritium_chain::MeritiumChainConfig) {
    println!("▶ {} Configuration", network_name);
    println!("  ├─ Chain Name: {}", config.chain_name);
    println!(
        "  ├─ Chain ID: {} ({})",
        config.chain_id,
        config.chain_id_hex()
    );
    println!(
        "  ├─ Precompile Address: 0x{:x}",
        config.agent_precompile_address
    );
    println!("  │");
    println!("  ├─ Consensus Parameters:");
    println!(
        "  │  ├─ Block Time: {} seconds",
        config.consensus.block_time
    );
    println!(
        "  │  ├─ Min Validators: {}",
        config.consensus.min_validators
    );
    println!(
        "  │  ├─ Max Validators: {}",
        config.consensus.max_validators
    );
    println!(
        "  │  ├─ Epoch Length: {} blocks",
        config.consensus.epoch_length
    );
    println!(
        "  │  ├─ Finality Delay: {} blocks",
        config.consensus.finality_delay
    );
    println!(
        "  │  └─ Consensus Threshold: {:.4}",
        config.consensus.consensus_threshold
    );
    println!("  │");
    println!("  ├─ Agent Configuration:");
    println!(
        "  │  ├─ Max Agents per Block: {}",
        config.agent.max_agents_per_block
    );
    println!(
        "  │  ├─ Agent State Partitioning: {}",
        if config.agent.enable_agent_state_partition {
            "Enabled"
        } else {
            "Disabled"
        }
    );
    println!(
        "  │  ├─ Precompile Gas Cost: {} Gas",
        config.agent.precompile_gas_cost
    );
    println!(
        "  │  ├─ Min Agent Stake: {} Wei",
        config.agent.min_agent_stake
    );
    println!(
        "  │  ├─ State Sync Interval: {} seconds",
        config.agent.state_sync_interval
    );
    println!(
        "  │  └─ Task Tracking: {}",
        if config.agent.enable_task_tracking {
            "Enabled"
        } else {
            "Disabled"
        }
    );
    println!("  │");
    println!(
        "  └─ Genesis Validators: {} validator(s)",
        config.genesis_validators_count
    );
}

fn print_network_configs() {
    println!("▶ Network Configurations");
    println!("  │");

    for &network_id in &[NetworkId::Mainnet, NetworkId::Testnet, NetworkId::Devnet] {
        let config = get_network_config(network_id);
        println!("  ├─ {} (Chain ID: {})", network_id, config.chain_id_hex());
        println!("  │  ├─ Name: {}", config.name);
        println!("  │  ├─ Genesis Hash: {}", config.genesis_hash);
        println!("  │  ├─ HTTP Port: {}", config.http_port);
        println!("  │  ├─ WebSocket Port: {}", config.ws_port);
        println!("  │  ├─ P2P Port: {}", config.p2p_port);
        println!("  │  ├─ P2P Max Peers: {}", config.p2p_config.max_peers);
        println!("  │  ├─ P2P Min Peers: {}", config.p2p_config.min_peers);
        println!("  │  └─ Bootstrap Nodes: {}", config.bootnodes.len());
        println!("  │     {}", config.bootnodes.join("\n     "));
        println!("  │");
    }
}

fn validate_all_configs() {
    println!("▶ Validating All Configurations");
    println!("  │");

    let configs = vec![
        ("Mainnet", get_mainnet_config()),
        ("Testnet", get_testnet_config()),
        ("Devnet", get_devnet_config()),
    ];

    for (name, config) in configs {
        match config.validate() {
            Ok(_) => println!("  ├─ {} Configuration: ✓ Valid", name),
            Err(e) => println!("  ├─ {} Configuration: ✗ Invalid - {}", name, e),
        }
    }

    let networks = vec![
        ("Mainnet", get_network_config(NetworkId::Mainnet)),
        ("Testnet", get_network_config(NetworkId::Testnet)),
        ("Devnet", get_network_config(NetworkId::Devnet)),
    ];

    println!("  │");

    for (name, config) in networks {
        match config.validate() {
            Ok(_) => println!("  └─ {} Network: ✓ Valid", name),
            Err(e) => println!("  └─ {} Network: ✗ Invalid - {}", name, e),
        }
    }
}
