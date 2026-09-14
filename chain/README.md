# Meritium Chain Configuration Module (M1)

Meritium M1 模块：Monad Fork 基础配置

这个模块定义了 Meritium 区块链的核心配置参数，是整个项目的基础设施层。

## 目录结构

```
chain/
├── Cargo.toml                  # Rust crate 配置
├── README.md                   # 本文件
├── genesis.json               # Meritium 创世块配置
└── src/
    ├── lib.rs                 # 库入口和公共接口
    ├── chain_config.rs        # 链配置模块
    └── network.rs             # 网络标识和参数模块
```

## 核心概念

### Chain ID
- **主网 (Mainnet)**: 888 (0x378)
- **测试网 (Testnet)**: 5067844 (0x4D5444)
- **开发网 (Devnet)**: 5067845 (0x4D5445)

### 共识参数 (MonadBFT)
- **区块时间**: 2 秒（快速最终性）
- **最小验证者**: 15 个（主网启动门槛）
- **最大验证者**: 128 个（维持去中心化）
- **Epoch 长度**: 1024 个区块
- **共识阈值**: 2/3 验证者投票

### Agent 配置
- **每块最大 Agent 数**: 1000
- **状态分区**: 启用（独立 State Trie 分区）
- **预编译地址**: 0x10
- **预编译 Gas 成本**: 3000
- **最小 Agent 质押**: 0.5 MTC (500_000_000_000_000_000 Wei)
- **状态同步间隔**: 10 秒

## 关键数据结构

### MeritiumChainConfig
主链配置结构体，包含：
- `chain_id`: 链标识符
- `chain_name`: 链名称
- `consensus`: 共识参数
- `agent`: Agent 配置
- `agent_precompile_address`: Agent 预编译地址
- `genesis_validators_count`: 创世验证者数量

### ConsensusParams
共识参数结构体，包含 MonadBFT 相关参数：
- `block_time`: 区块时间
- `min_validators`: 最小验证者数
- `max_validators`: 最大验证者数
- `epoch_length`: Epoch 长度
- `finality_delay`: 最终性延迟
- `consensus_threshold`: 共识阈值

### AgentConfig
Agent 配置结构体，包含：
- `max_agents_per_block`: 每块最大 Agent 数
- `enable_agent_state_partition`: 是否启用状态分区
- `precompile_gas_cost`: 预编译 Gas 成本
- `min_agent_stake`: 最小质押
- `state_sync_interval`: 状态同步间隔
- `enable_task_tracking`: 是否启用任务追踪

### NetworkConfig
网络配置结构体，包含：
- `network_id`: 网络标识符
- `chain_id`: Chain ID
- `name`: 网络名称
- `genesis_hash`: 创世块哈希
- `bootnodes`: Bootstrap 节点列表
- `p2p_config`: P2P 网络配置
- 端口配置（HTTP、WebSocket、P2P）

## 使用示例

### 获取配置

```rust
use meritium_chain::{get_mainnet_config, get_testnet_config, get_devnet_config};

// 获取主网配置
let mainnet = get_mainnet_config();
assert_eq!(mainnet.chain_id, 888);

// 获取测试网配置
let testnet = get_testnet_config();
assert_eq!(testnet.chain_id, 888);

// 获取开发网配置
let devnet = get_devnet_config();
assert_eq!(devnet.chain_id, 888);
```

### 验证配置

```rust
use meritium_chain::get_mainnet_config;

let config = get_mainnet_config();
match config.validate() {
    Ok(_) => println!("配置有效"),
    Err(e) => println!("配置错误: {}", e),
}
```

### 网络配置

```rust
use meritium_chain::{get_network_config, NetworkId};

let mainnet = get_network_config(NetworkId::Mainnet);
println!("HTTP RPC: 127.0.0.1:{}", mainnet.http_port);
println!("WebSocket: 127.0.0.1:{}", mainnet.ws_port);
println!("P2P: 127.0.0.1:{}", mainnet.p2p_port);

for bootnode in &mainnet.bootnodes {
    println!("Bootnode: {}", bootnode);
}
```

### 访问 Chain ID

```rust
use meritium_chain::get_mainnet_config;

let config = get_mainnet_config();
println!("Chain ID: {}", config.chain_id);        // 888
println!("Chain ID (hex): {}", config.chain_id_hex()); // 0x378
```

## Genesis 配置

`genesis.json` 定义了 Meritium 创世块的所有参数：

- **Chain ID**: 888 (0x378)
- **Gas Limit**: 30_000_000 (0x1c9c380)
- **Block Time**: 2 秒
- **预分配 (Alloc)**: 零预挖 (无代币预分配)
- **创世验证者**: 占位符配置
- **预编译地址**: 0x10 (Agent Precompile)

### 加载 Genesis 配置

```rust
use std::fs;

let genesis_json = fs::read_to_string("genesis.json")?;
let genesis: serde_json::Value = serde_json::from_str(&genesis_json)?;

println!("Chain ID: {}", genesis["config"]["chainId"]);
```

## 编译和运行

### 构建库

```bash
cd chain/
cargo build --release
```

### 运行单元测试

```bash
cargo test
```

### 运行示例

```bash
cargo run --example print_config
```

## 测试覆盖率

所有主要模块都包含完整的单元测试：

- **chain_config.rs**: 15+ 单元测试
  - 默认配置验证
  - 参数有效性检查
  - 配置序列化/反序列化
  - 多网络配置创建

- **network.rs**: 18+ 单元测试
  - 网络 ID 和 Chain ID 映射
  - 网络配置创建和验证
  - P2P 参数配置
  - 端口分配验证

- **lib.rs**: 5+ 集成测试
  - 顶级 API 测试
  - 配置一致性验证

运行所有测试：
```bash
cargo test --lib
```

## 关键常量

| 常量 | 值 | 说明 |
|------|-----|------|
| `MERITIUM_CHAIN_ID` | 888 | 主网 Chain ID |
| `AGENT_PRECOMPILE_ADDRESS` | 0x10 | Agent 预编译地址 |
| `MIN_VALIDATORS` | 15 | 最小验证者数（主网启动） |
| `MAX_VALIDATORS` | 128 | 最大验证者数 |
| `BLOCK_TIME` | 2 | 区块时间（秒） |
| `EPOCH_LENGTH` | 1024 | Epoch 长度（块） |

## 协议

- **Meritium**: GPL-3.0 or later
- **OpenClaw**: MIT License
- **Monad Fork**: GPL-3.0 or later

## 相关文档

- [../CLAUDE.md](../CLAUDE.md) - Meritium 项目总体设计
- [../contracts/](../contracts/) - 智能合约模块
- [../monad-fork/](../monad-fork/) - Monad Fork 实现

## 作者和维护者

**Meritium Team**
- 创始人: 王雅鸿 (Yahong Wang)
- 首席架构师: 王雅鸿 (Yahong Wang)

---

*此模块是 Meritium 项目的基础设施层，所有链上参数和配置都从此处导出。*
