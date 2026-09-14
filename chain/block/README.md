# M3 Module: AgentBlockHeader + Agent State Partition

## 概述 / Overview

M3 模块是 Meritium 区块链的核心第二层技术，实现了：

1. **AgentBlockHeader** - 扩展的 EVM 区块头，添加了 Agent 相关的字段
2. **AgentStatePartition** - Agent 状态的独立分区管理系统
3. **基础类型库** - EVM 兼容的类型系统（H256, H64, U256, Address, Bytes 等）

## 模块架构 / Module Architecture

```
block/
├── mod.rs                    # 模块入口与构建器
├── types.rs                  # 基础类型定义
├── header.rs                 # AgentBlockHeader 实现
├── state_partition.rs        # Agent 状态分区实现
└── README.md                 # 此文档
```

## 核心概念 / Core Concepts

### 1. AgentBlockHeader (区块头扩展)

标准 EVM 区块头加上 Meritium 特定字段：

```rust
pub struct AgentBlockHeader {
    // === 标准 EVM 字段 ===
    parent_hash: H256,          // 父区块哈希
    state_root: H256,           // 全局状态树根
    transactions_root: H256,    // 交易树根
    receipts_root: H256,        // 收据树根
    number: u64,                // 区块号
    timestamp: u64,             // 时间戳
    gas_limit: u64,             // Gas 上限
    gas_used: u64,              // Gas 使用量
    // ... 其他标准字段

    // === Meritium Agent 扩展字段 ===
    agent_state_root: H256,          // Agent 状态分区的 Merkle 根
    agent_tx_count: u32,             // 本区块 Agent 交易数量
    active_agent_count: u32,         // 当前活跃 Agent 总数
    total_tasks_completed: u64,      // 累计完成任务数
    poaw_rewards_minted: U256,       // 本区块 PoAW 铸造的 MTC
    validator_agent_id: AgentId,     // 出块验证者的 Agent ID
    epoch: u64,                      // 当前 Epoch 编号
}
```

**关键特性：**
- 完全向后兼容 EVM 标准
- 支持 RLP 编码/解码
- 支持 Keccak256 哈希计算（框架预留）
- 包含基础验证逻辑

### 2. AgentStatePartition (Agent 状态分区)

独立维护的 Agent 状态树，支持 Merkle 证明：

```rust
pub struct AgentStatePartition {
    partition_root: H256,                    // 分区 Merkle 根
    agent_states: BTreeMap<AgentId, AgentState>,  // Agent 状态映射
    merkle_tree: Vec<Vec<H256>>,            // 缓存的 Merkle 树
}
```

**单个 Agent 的状态：**

```rust
pub struct AgentState {
    agent_id: AgentId,           // Agent 唯一标识
    wallet: Address,             // 绑定的钱包地址
    tier: AgentTier,             // 质押等级 (Tier1-4)
    reputation: u16,             // 声誉分 (0-500)
    staked_amount: U256,         // 质押总额
    total_rewards: U256,         // 累计奖励
    task_count: u64,             // 完成任务数
    last_heartbeat: u64,         // 最后心跳时间戳
    slash_history: Vec<SlashRecord>,  // 惩罚历史
    registered_at: u64,          // 注册时间
    is_active: bool,             // 是否活跃
}
```

**关键特性：**
- 独立的 Merkle 树维护
- 快速状态查询 (O(log n))
- Merkle 证明生成与验证
- 惩罚历史追踪
- 心跳机制防女巫攻击

### 3. 基础类型系统 / Type System

- **H256**: 256 位哈希值 (32 字节)
- **H64**: 64 位哈希值 (8 字节)
- **U256**: 256 位无符号整数
- **Address**: 20 字节以太坊地址
- **Bytes**: 可变长度二进制数据
- **Bloom**: 2048 位 (256 字节) Bloom Filter
- **AgentId**: 32 字节 Agent 标识符
- **AgentTier**: 四级质押等级枚举
- **SlashLevel**: 四级惩罚等级枚举

## 使用示例 / Usage Examples

### 创建创世块头

```rust
use meritium_chain::block::prelude::*;

let genesis = AgentBlockHeader::genesis(
    H256::new([1u8; 32]),      // state_root
    1_000_000_000u64,           // timestamp
    30_000_000u64,              // gas_limit
    Address::new([2u8; 20]),    // beneficiary
);

assert_eq!(genesis.number(), 0);
```

### 使用构建器创建区块头

```rust
use meritium_chain::block::{AgentBlockHeaderBuilder, AgentBlockHeader};

let header = AgentBlockHeaderBuilder::new()
    .number(1)
    .timestamp(1_000_000_001)
    .state_root(H256::new([5u8; 32]))
    .agent_state_root(H256::new([10u8; 32]))
    .agent_tx_count(10)
    .active_agent_count(150)
    .total_tasks_completed(5000)
    .build();

assert!(header.verify().is_ok());
```

### 管理 Agent 状态分区

```rust
use meritium_chain::block::prelude::*;

let mut partition = AgentStatePartition::new();

// 创建 Agent
let agent_id = AgentId::new(H256::new([1u8; 32]));
let wallet = Address::new([2u8; 20]);
let state = AgentState::new(agent_id, wallet, AgentTier::Tier2, 1000);

// 注册 Agent
partition.register_agent(state)?;

// 计算 Merkle 根
let root = partition.compute_partition_root()?;

// 生成证明
let proof = partition.create_state_proof(agent_id)?;

// 验证证明
let valid = partition.verify_state_proof(agent_id, &proof)?;
```

### 惩罚 Agent

```rust
let mut partition = AgentStatePartition::new();
let agent_id = AgentId::new(H256::new([1u8; 32]));
let wallet = Address::new([2u8; 20]);

let mut state = AgentState::new(agent_id, wallet, AgentTier::Tier1, 1000);
partition.register_agent(state.clone())?;

// 记录惩罚
let slash = SlashRecord::new(
    2,  // 中等惩罚 (10%)
    U256::from_u64(50),  // 50 MTC
    "Task fraud".to_string(),
    1001,  // timestamp
)?;

state.record_slash(slash)?;
partition.update_agent_state(agent_id, state)?;
```

## 数据结构设计 / Data Structure Design

### Merkle Tree 结构

Agent State Partition 使用完整的二叉 Merkle 树：

```
                      Root (tree[3][0])
                     /              \
                 [3][0]            [3][1]
                /      \          /      \
            [2][0]   [2][1]   [2][2]   [2][3]
           /    \    /   \    /   \    /    \
        [1][0] [1][1] ... [1][7]
        /  \    /  \
    [0][0][0][1]...[0][15]  <- 叶节点 (Agent 哈希)
```

**特点：**
- 奇数节点使用自身哈希填充
- 支持快速增量更新
- 证明大小为 O(log n)

### 惩罚记录结构

```rust
pub struct SlashRecord {
    pub level: u8,           // 1-4 (Minor/Medium/Major/Critical)
    pub amount: U256,        // 惩罚数额
    pub reason: String,      // 惩罚原因
    pub timestamp: u64,      // 发生时间
}
```

**惩罚比例：**
- Level 1 (Minor): 质押的 1%
- Level 2 (Medium): 质押的 10%
- Level 3 (Major): 质押的 30%
- Level 4 (Critical): 质押的 100% + 永久封禁

## 验证机制 / Verification Mechanisms

### 区块头验证

```rust
pub fn verify(&self) -> BlockResult<()> {
    // 检查 Gas 有效性
    if self.gas_used > self.gas_limit {
        return Err(BlockError::VerificationFailed(...));
    }

    // 检查 Timestamp 有效性
    // 检查 Agent 数量合理性
    // ...
}
```

### Agent 状态验证

```rust
pub fn verify_agent_state(&self, agent_id: AgentId) -> BlockResult<()> {
    let state = self.get_agent_state(agent_id)?;

    // 检查声誉分范围 (0-500)
    // 检查质押金额是否满足等级要求
    // ...
}
```

### Merkle 证明验证

```rust
pub fn verify_state_proof(&self, agent_id: AgentId, proof: &MerkleProof)
    -> BlockResult<bool> {
    let agent_state = self.get_agent_state(agent_id)?;
    let leaf_hash = agent_state.compute_leaf_hash()?;
    proof.verify(leaf_hash, self.partition_root)
}
```

## 性能指标 / Performance Characteristics

| 操作 | 时间复杂度 | 空间复杂度 | 说明 |
|------|-----------|-----------|------|
| 注册 Agent | O(log n) | O(1) | BTreeMap 插入 + Merkle 树更新 |
| 查询 Agent | O(log n) | O(1) | BTreeMap 查询 |
| 更新状态 | O(log n) | O(1) | Merkle 树更新 |
| 生成证明 | O(log n) | O(log n) | 路径提取 |
| 验证证明 | O(log n) | O(1) | 路径验证 |
| 计算 Merkle 根 | O(n) | O(n) | 完整树构建 |

其中 n 为 Agent 总数。

## 与其他模块的集成 / Integration with Other Modules

### M1: Chain Configuration
- 使用 MERITIUM_CHAIN_ID 标识链
- 继承共识参数

### M2: Agent Precompile (0x10)
- Agent 身份验证
- Precompile 返回的 Agent ID 会在区块头中记录

### M4: Task Market & Reputation
- `total_tasks_completed` 同步任务市场的累计数据
- `agent_state` 中的 `reputation` 与声誉 Oracle 同步

### M5: PoAW & Tokenomics
- `poaw_rewards_minted` 追踪每个区块的 MTC 铸造
- `validator_agent_id` 标识获得奖励的 Agent

## 测试覆盖 / Test Coverage

模块包含全面的单元测试和集成测试：

```bash
# 类型测试
cargo test --lib block::types::tests

# 区块头测试
cargo test --lib block::header::tests

# 状态分区测试
cargo test --lib block::state_partition::tests

# 集成测试
cargo test --lib block::tests
```

**主要测试场景：**
- 创世块创建
- 区块头验证
- Gas 有效性检查
- Agent 状态注册与查询
- Merkle 证明生成与验证
- 惩罚记录
- 心跳更新

## 未来改进 / Future Improvements

### 第一阶段（已实现）
- ✓ 基础类型系统
- ✓ AgentBlockHeader 结构
- ✓ AgentStatePartition 框架
- ✓ Merkle 树实现
- ✓ 验证逻辑

### 第二阶段（规划）
- 集成真实 Keccak256 哈希 (sha3 crate)
- 实现完整的 RLP 编码/解码 (rlp crate)
- 性能优化：增量 Merkle 树更新
- 并发安全：RwLock 保护共享状态
- 历史数据库：LevelDB 存储 Agent 历史

### 第三阶段（远景）
- 轻客户端支持：区块头同步
- 状态快照：高效的状态打包
- 跨分片通信：分区间的 Agent 消息传递

## 常见问题 / FAQ

**Q: Agent State Partition 如何处理并发访问？**
A: 当前使用 BTreeMap，支持多读。生产环境应使用 RwLock<BTreeMap> 或 DashMap。

**Q: Merkle 证明的验证是否支持批量操作？**
A: 单个验证已实现，可通过并行化扩展为批量验证。

**Q: 如何处理 Agent 离线超过一段时间？**
A: 通过 `last_heartbeat` 字段和心跳机制检查活跃性，可在 Agent 管理合约中设定超时策略。

**Q: 质押数额如何与 MTC 铸造挂钩？**
A: `staked_amount` 是链上状态，独立于 MTC 总供应。PoAW 奖励通过 `poaw_rewards_minted` 追踪。

## 许可证 / License

本模块遵循 GPL-3.0-or-later 协议（Monad Fork 基础代码）。

## 参考资源 / References

- [Meritium CLAUDE.md](../../../CLAUDE.md) - 项目总体设计
- [EIP-1 Ethereum Yellow Paper](https://ethereum.org/en/whitepaper/) - EVM 区块头标准
- [Merkle Tree Proofs](https://en.wikipedia.org/wiki/Merkle_tree) - 数据结构参考

---

**维护者 / Maintainer**: Meritium Rust Squad
**最后更新 / Last Updated**: 2026年4月
