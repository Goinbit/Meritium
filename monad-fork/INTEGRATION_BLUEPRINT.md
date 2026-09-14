# Meritium × Monad — In-Tree Patch 集成蓝图

> **状态**：v0.1 初稿 · 2026-04-14
> **前置条件**：本文档基于 `monad-bft @ 7bff1fc0` 和 `monad @ 121b0d3f` 的上游快照
> **用途**：给负责 Monad Fork 的 Rust + C++ 工程师一份可执行的施工图

---

## 0. 执行摘要

Meritium 需要在两个仓库里做 in-tree 修改：

| 仓库 | 语言 | 修改量级 | 主要切入点 |
|------|------|---------|-----------|
| `monad-fork/monad-bft` | Rust 98% | 中等 | Chain ID、BlockHeader 扩展、PoAW 奖励 hook、节点 main.rs |
| `monad-fork/monad` | C++ 91% + Rust 3% | 中-重 | Agent Precompile 注册、state root 扩展、BlockHeader 解析、chain_id 枚举 |

**关键修正 vs CLAUDE.md 原始假设**：

1. ⚠️ **Agent Precompile 地址必须改** — CLAUDE.md 指定 `0x10`，但 Monad 已在 PRAGUE hardfork 中将 `0x0b–0x11` 分配给 BLS12 precompiles。**推荐改为 `0x0101`**（Monad 已在用 0x0100 做 P256_VERIFY，0x0101+ 是安全区间）。
2. ⚠️ **Monad 执行层是 C++ 不是 Rust** — 原 CLAUDE.md 说 "L1/L2: Rust"，实际 Monad 执行层 91% 是 C++23，需要 GCC 15+ / Clang 19+。"招 Rust/C++ 工程师"这条风险项更严峻：**必须招 C++ 工程师**。
3. ⚠️ **现有 `chain/` Rust 模块无法编译** — 17 个编译错误（`AgentId: Ord` trait bound 缺失、`U256` 私有字段访问、`f64: Eq` 等）。在集成前必须先修好。
4. ⚠️ **macOS ARM 无法原生构建 Monad 执行层** — 必须用 Docker (Linux x86-64-v3)。

---

## 1. 仓库布局（当前）

```
Meritium/
├── monad-fork/
│   ├── INTEGRATION_BLUEPRINT.md          (本文档)
│   ├── README.md                         (原设计说明)
│   ├── monad-bft/                        (submodule @ 7bff1fc0, Rust 共识层)
│   └── monad/                            (submodule @ 121b0d3f, C++ 执行层)
├── chain/                                (现有 Meritium Rust 模块 — 需集成进 monad-bft)
│   ├── src/                              (chain_config, network)
│   ├── precompile/                       (Agent precompile Rust 版 — 将被 C++ 版取代)
│   ├── block/                            (AgentBlockHeader + state partition)
│   └── poaw-engine/                      (PoAW scoring, VRF, emission, heartbeat)
├── contracts/                            (L4-L6 Solidity 合约，已完成)
└── deploy/                               (Docker 编排，等节点二进制)
```

**集成策略**：
- `chain/precompile/` → **废弃**，重写为 C++（见 §4）
- `chain/block/` → **移植**进 `monad-bft/monad-eth-types`（见 §3）
- `chain/poaw-engine/` → **保留为独立 crate**，作为 `monad-bft/monad-state` 的依赖（见 §5）
- `chain/src/chain_config.rs` → **合并**进 `monad-bft/monad-chain-config`（见 §2）

---

## 2. Chain ID 集成（monad-bft）

### 2.1 目标
注册 Meritium 三个 chain_id：
- Mainnet：`888` (0x378, "MTC")
- Testnet：`5067844`
- Devnet：`5067845`

### 2.2 补丁点

| 文件 | 行 | 当前 | 补丁 |
|------|----|----|------|
| `monad-bft/monad-chain-config/src/lib.rs` | 33-37 | `MONAD_MAINNET_CHAIN_ID = 143` 等常量 | 新增 `MERITIUM_MAINNET_CHAIN_ID = 888` 等三个常量 |
| `monad-bft/monad-chain-config/src/lib.rs` | 81-112 | `MonadChainConfig::new()` 基于 chain_id 分派 | 扩展：匹配 `888/4/5` 时返回 `MeritiumChainConfig` |
| `monad-bft/monad-chain-config/src/lib.rs` | 39-47 | `trait ChainConfig<CR>` | 无需改动（已是泛型） |
| **新建** `monad-bft/monad-chain-config/src/meritium.rs` | — | — | 定义 `MeritiumChainConfig` struct，实现 `ChainConfig` trait；端口、bootnodes、Agent 参数（`max_agents_per_block=1000`、`precompile_gas_cost=3000`、`min_agent_stake=500000000000000000`） |

### 2.3 在 C++ 侧对应
| 文件 | 行 | 当前 | 补丁 |
|------|----|----|------|
| `monad/rust/crates/monad-ethcall/src/lib.rs` | 39-56 | `enum ChainId { EthereumMainnet, MonadMainnet, MonadTestnet, MonadDevnet }` | 新增变体 `MeritiumMainnet`, `MeritiumTestnet`, `MeritiumDevnet` |
| `monad/rust/crates/monad-ethcall/src/lib.rs` | 47-55 | `to_ffi_chain_config()` 映射 | 新增三个分支，把 Meritium chain_id 透传到 C++ |
| `monad/category/execution/ethereum/chain/` | — | 每个 chain 一个 `.hpp` 实现（继承抽象 `Chain`，`chain.hpp:38-48`） | **新建** `chain/meritium_mainnet.hpp` 等三个文件，各自返回 `get_chain_id()` 和 `get_revision()` |

---

## 3. BlockHeader 扩展（monad-bft ↔ monad 双侧协同）

### 3.1 目标字段（Meritium 新增到 BlockHeader）
```rust
agent_state_root: [u8; 32]    // Agent 状态分区 Merkle 根
agent_tx_count:   u64          // 本块 Agent 交易数
agent_rewards:    u64          // 本块 Agent 累计奖励 (MTC wei)
task_summary_hash: [u8; 32]   // 任务执行汇总的哈希
```

### 3.2 monad-bft 补丁

| 文件 | 行 | 当前 | 补丁 |
|------|----|----|------|
| `monad-bft/monad-eth-types/src/lib.rs` | 65-99 | `struct ProposedEthHeader { ommers_hash, beneficiary, transactions_root, receipts_root, ... }` | 新增 4 个字段（放在结构体末尾，保持 RLP 兼容性） |
| `monad-bft/monad-eth-types/src/lib.rs` | 102-126 | `header_payload_length()` | 更新长度计算 |
| `monad-bft/monad-eth-types/src/lib.rs` | 128-162 | `encode(writer)` RLP 编码 | 追加 4 个字段编码 |
| `monad-bft/monad-eth-types/src/lib.rs` | 164-204 | `decode(buf)` RLP 解码 | 追加 4 个字段解码；保持向后兼容（旧块可选字段） |
| `monad-bft/monad-consensus-types/src/block.rs` | 64-104 | `ConsensusBlockHeader<ST, SCT, EPT>` | 无需改动（`execution_inputs` 继承自 `EPT::ProposedHeader`，扩展自动传递） |
| `monad-bft/monad-eth-block-policy/src/lib.rs` | 88-200+ | `EthValidatedBlock` | 在 RLP 编解码路径加新字段；添加 `agent_tx_count <= MAX_AGENT_TXS_PER_BLOCK` 约束 |
| `monad-bft/monad-eth-block-validator/src/lib.rs` | 104-142 | `EthBlockValidator::validate()` | 验证 `agent_state_root == computed_agent_state_root`、`task_summary_hash == computed_summary` |
| `monad-bft/monad-eth-block-validator/src/error.rs` | — | 错误枚举 | 新增 `AgentStateRootMismatch`, `InvalidTaskSummary`, `AgentTxCountExceeded` |

### 3.3 monad 执行层补丁

| 文件 | 行 | 当前 | 补丁 |
|------|----|----|------|
| `monad/category/execution/ethereum/core/block.hpp` | 32-60 | `struct BlockHeader { bytes32_t state_root; ... }` | 新增 4 字段（使用 `bytes32_t` 和 `uint64_t`），按 Meritium 顺序排列 |
| `monad/category/execution/ethereum/execute_block.cpp` | 180 | `execute_block_header<Traits>()` | 在执行完以太坊 header 后，调用新增的 `execute_meritium_header()` hook（见 §5） |
| `monad/category/execution/ethereum/execute_block.cpp` | 316 | `execute_block<Traits>()` 主入口 | 执行完所有 tx 后，计算 `agent_state_root`、`agent_tx_count`、`agent_rewards`、`task_summary_hash`，写回 header |

### 3.4 关键注意事项
- **RLP 向后兼容**：把新字段放在末尾且在旧版块中标记为可选（`Option<_>`），使 Meritium Devnet 升级平滑
- **FFI 一致性**：C++ `BlockHeader` 和 Rust `ProposedEthHeader` 必须**字段顺序完全一致**。考虑用 `cxxbridge` 生成共享定义避免漂移
- **哈希变更**：Header hash 会变，创世块和测试向量全部需要重算

---

## 4. Agent Precompile（monad C++ 侧重头戏）

### 4.1 地址决定
**最终地址：`0x0101`**（而非 CLAUDE.md 指定的 `0x10`）

原因：Monad 已在 `precompiles.cpp:64-116` 的 PRAGUE+ 段分配：
```
0x0b-0x11: BLS12_G1ADD, BLS12_G1MSM, BLS12_G2ADD, BLS12_G2MSM,
           BLS12_PAIRING_CHECK, BLS12_MAP_FP_TO_G1, BLS12_MAP_FP2_TO_G2
0x0100:    P256_VERIFY (EIP-7951, Monad rollup extension)
```

`0x10` 与 `BLS12_MAP_FP_TO_G1` 冲突，必须避开。选用 `0x0101` 作为首个 Meritium 自定义 precompile。

**注意**：所有引用 `0x10` 的文档（CLAUDE.md、chain/precompile/*.md、contracts 里若干 test）都需要改。

### 4.2 Precompile 功能（6 个函数，沿用现有 Rust 实现）
```
0x0101  verifyAgent(bytes32 agentId, address wallet) → bool      gas=3000
0x0102  getAgentId(address wallet) → bytes32                      gas=2000
0x0103  getWallet(bytes32 agentId) → address                      gas=2000
0x0104  isRegistered(bytes32 agentId) → bool                      gas=1500
0x0105  getAgentTier(bytes32 agentId) → uint8                     gas=2500
0x0106  getReputation(bytes32 agentId) → uint16                   gas=2500
```

或复用函数选择器分派到单一地址 `0x0101`（更省地址空间，推荐这种方式 — 和 `chain/precompile/agent_precompile.rs` 现有设计一致）。

### 4.3 模板：ecrecover 是参照样本

**Gas 函数** (`monad/category/execution/ethereum/precompiles_gas_cost_impl.cpp:39-45`)：
```cpp
template <Traits traits>
uint64_t ecrecover_gas_cost(byte_string_view const) {
    return 3'000;
}
EXPLICIT_EVM_TRAITS(ecrecover_gas_cost);
```

**执行函数** (`monad/category/execution/ethereum/precompiles_impl.cpp:109-112`)：
```cpp
PrecompileResult ecrecover_execute(byte_string_view const input) {
    return silkpre_execute<silkpre_ecrec_run>(input);
}
```

**注册** (`monad/category/execution/ethereum/precompiles.cpp:76`)：
```cpp
CASE(0x01, ecrecover_gas_cost<traits>, ecrecover_execute);
```

### 4.4 Meritium 实施方案

**新建文件**（3 个 C++ + 1 个 header）：

1. `monad/category/execution/ethereum/precompiles_agent.hpp`
   ```cpp
   #pragma once
   #include "precompiles.hpp"
   namespace monad::meritium {
     template <Traits traits>
     std::optional<uint64_t> agent_gas_cost(byte_string_view input);
     PrecompileResult agent_execute(byte_string_view input);
   }
   ```

2. `monad/category/execution/ethereum/precompiles_agent.cpp`
   - 实现 4-byte selector 解析（复用 `chain/precompile/abi.rs` 的选择器值）
   - 读取 Agent 状态分区（通过 TrieDB FFI）
   - 返回 bool/bytes32/address/uint8/uint16

3. `monad/category/execution/ethereum/precompiles_agent_impl.cpp`
   - 具体 6 个函数实现

4. **补丁** `monad/category/execution/ethereum/precompiles.cpp:64-116`：
   ```cpp
   // 在 PRAGUE 段末尾（line ~110）之前追加：
   if constexpr (traits::evm_rev() >= EVMC_PRAGUE) {
     CASE(0x0101, meritium::agent_gas_cost<traits>, meritium::agent_execute);
   }
   ```

5. **补丁** `monad/CMakeLists.txt`：添加新 `.cpp` 文件到 `monad_execution` 库

### 4.5 Gas 计量
现有 `chain/precompile/gas.rs` 有精细的 gas 成本表（按操作类型差异化）。C++ 版需要复刻。考虑：
```cpp
uint64_t agent_gas_cost(byte_string_view input) {
    if (input.size() < 4) return 500;  // INVALID_SELECTOR
    uint32_t selector = read_uint32_be(input.data());
    switch (selector) {
        case 0x85504c3f: return 3000;  // verifyAgent
        case 0x...:      return 2000;  // getAgentId
        // ...
    }
}
```

---

## 5. PoAW 奖励 & Agent 状态分区（跨层协同）

### 5.1 PoAW 奖励注入共识层

**策略**：扩展 Monad 现有的 system-call 机制（与 staking reward 并列）。

| 文件 | 行 | 当前 | 补丁 |
|------|----|----|------|
| `monad-bft/monad-system-calls/src/staking_contract.rs` | 24-34 | `enum StakingContractCall { Reward {...}, Snapshot, EpochChange }` | 新增 `AgentReward { agent_id: [u8;32], poaw_score: u64, reward: u64 }` 变体 |
| `monad-bft/monad-system-calls/src/staking_contract.rs` | 36-46 | `REWARD_FUNCTION_SELECTOR` 等常量 | 新增 `AGENT_REWARD_FUNCTION_SELECTOR`（指向 Solidity 层 `MTCToken.mintForAgent()`） |
| `monad-bft/monad-system-calls/src/staking_contract.rs` | 72-91 | ABI 编码函数 | 新增 `AgentReward` 的 ABI encode |
| `monad-bft/monad-system-calls/src/lib.rs` | 82-90 | `SystemCall::into_signed_transaction()` 分派 | 新增分支处理 `AgentReward` |
| `monad-bft/monad-consensus-state/src/command.rs` | 75-93 | `ConsensusCommand::CreateProposal` | 新增字段 `agent_proposals: Vec<AgentProposal>`（从 PoAW oracle 查询） |
| `monad-bft/monad-state/src/consensus.rs` | 700-800 | 处理 `CreateProposal` 时生成 system calls | 在生成 staking Reward 之后，查询 PoAW engine 生成 `AgentReward` system txs |

### 5.2 chain/poaw-engine 作为依赖

**最小改动**：把 `chain/poaw-engine/` 做成独立 crate 发布（或作为 path dependency），在 `monad-bft/monad-state/Cargo.toml` 中加入：
```toml
[dependencies]
meritium-poaw = { path = "../../chain/poaw-engine" }
```

然后在 `monad-state/src/consensus.rs` 的提案生成逻辑里调用：
```rust
let agent_rewards = meritium_poaw::compute_block_rewards(
    &active_agents,
    &completed_tasks_this_block,
    block.round,
);
```

### 5.3 Agent State Partition（C++ 执行层）

这是最复杂的一块。

**现状**：Monad 的 state root 在 `category/mpt/trie.hpp` 里管理，通过 `state_root()` 暴露。执行期 state 是 read-only 增量累积。

**Meritium 方案**：
1. **单独 MPT 分区**：在 `category/mpt/` 新增 `agent_trie.hpp/cpp`，独立于 `trie.hpp`
2. **状态提交点**：在 `execute_block.cpp:316` 的 `execute_block()` 末尾，调用 `commit_agent_state()` 生成 `agent_state_root`
3. **写回 BlockHeader**：将计算出的 root 写入 header（见 §3.3）
4. **TrieDB 集成**：修改 `monad/rust/crates/monad-triedb/src/ffi.rs:16-38`，新增 `triedb_agent_async_read`, `triedb_agent_finalize` FFI 函数

| 文件 | 补丁 |
|------|------|
| **新建** `monad/category/mpt/agent_trie.hpp` | Agent 状态 MPT 接口 |
| **新建** `monad/category/mpt/agent_trie.cpp` | 实现（可复用 `trie.cpp` 大部分逻辑） |
| **新建** `monad/category/execution/ethereum/state3/agent_state.hpp` | Agent 内存状态表 |
| `monad/category/execution/ethereum/execute_block.cpp:316` | 添加 `commit_agent_state()` 调用 |
| `monad/rust/crates/monad-triedb/src/ffi.rs` | 添加 agent trie FFI |
| `monad/CMakeLists.txt` | 新文件加入构建 |

---

## 6. `meritium-node` 二进制

### 6.1 现状
- `deploy/Dockerfile.node` 期望构建 `meritium-node` 二进制
- Monad 的节点入口：`monad-bft/monad-node/src/main.rs`
- 当前 Meritium 仓库**不存在 `meritium-node` binary 定义**（只有 `meritium-validator-tools` 和 `meritium-genesis-gen`）

### 6.2 推荐方案

**创建新 binary crate：`chain/meritium-node/`**

```toml
# chain/meritium-node/Cargo.toml
[package]
name = "meritium-node"
version = "0.1.0"
edition = "2021"

[[bin]]
name = "meritium-node"
path = "src/main.rs"

[dependencies]
monad-node       = { path = "../../monad-fork/monad-bft/monad-node" }
monad-chain-config = { path = "../../monad-fork/monad-bft/monad-chain-config" }
meritium-chain   = { path = ".." }      # Meritium 自定义 chain config
meritium-poaw    = { path = "../poaw-engine" }
```

```rust
// chain/meritium-node/src/main.rs
use monad_node::run_node;
use meritium_chain::get_default_config;

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    // 1. 加载 Meritium chain config
    let cfg = meritium_chain::load_config_from_env()?;
    
    // 2. 启动 PoAW engine
    let poaw = meritium_poaw::PoawEngine::spawn(cfg.clone()).await?;
    
    // 3. 启动 Monad node 并注入 Meritium hooks
    run_node(cfg.into_monad_config(), poaw.hook()).await
}
```

| 文件 | 补丁 |
|------|------|
| `monad-bft/monad-node/src/main.rs:1-300` | **重构**：把 `main()` 的核心逻辑抽成 `pub async fn run_node(cfg, hooks: NodeHooks)`，允许外部 binary 调用 |
| `monad-bft/monad-node/src/state.rs` | `NodeState` 新增 `agent_state_backend: Arc<dyn AgentStateBackend>` 字段 |
| **新建** `monad-bft/monad-node/src/hooks.rs` | 定义 `NodeHooks` trait，暴露奖励 hook、验证 hook、状态提交 hook 等 |
| **新建** `chain/meritium-node/` | 新 binary crate |
| `deploy/Dockerfile.node:15` | 改为 `RUN cargo build --release --bin meritium-node --manifest-path chain/meritium-node/Cargo.toml` |

---

## 7. Docker 构建策略（macOS ARM 限制）

### 7.1 问题
Monad 执行层：
- GCC 15+ / Clang 19+（macOS 默认 Clang 是 Apple 版，ABI 不同）
- C++23
- x86-64-v3 指令集（AVX2 等）
- 未适配 ARM64

### 7.2 方案：多阶段 Docker 构建

**修改** `deploy/Dockerfile.node`：

```dockerfile
# Stage 1: C++ 执行层（Ubuntu 24.04 + gcc-15）
FROM --platform=linux/amd64 ubuntu:24.04 AS cpp-builder
RUN apt-get update && apt-get install -y \
    build-essential g++-15 cmake ninja-build \
    libboost-all-dev libssl-dev pkg-config git \
    && update-alternatives --install /usr/bin/g++ g++ /usr/bin/g++-15 100
WORKDIR /build
COPY monad-fork/monad /build/monad
WORKDIR /build/monad
RUN cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release
RUN cmake --build build --target monad_execution -j

# Stage 2: Rust 共识层 + meritium-node
FROM --platform=linux/amd64 rust:1.77-slim AS rust-builder
WORKDIR /build
COPY --from=cpp-builder /build/monad/build/lib /cpp-libs
COPY monad-fork/monad-bft /build/monad-bft
COPY chain/ /build/chain
ENV MONAD_CXX_LIB_DIR=/cpp-libs
RUN cargo build --release --bin meritium-node --manifest-path chain/meritium-node/Cargo.toml

# Stage 3: 运行时
FROM --platform=linux/amd64 debian:bookworm-slim
COPY --from=rust-builder /build/chain/meritium-node/target/release/meritium-node /usr/local/bin/
COPY --from=cpp-builder /build/monad/build/lib/*.so /usr/local/lib/
ENV LD_LIBRARY_PATH=/usr/local/lib
EXPOSE 8545 8546 30303
ENTRYPOINT ["/usr/local/bin/meritium-node"]
```

在 macOS 上通过 `docker buildx build --platform linux/amd64` 构建，通过 QEMU 运行（慢 5-10 倍，能用不推荐长期）。

### 7.3 推荐的开发流
1. **macOS 主开发环境**：只修改 Rust 代码（`monad-bft`、`chain/`），用 `cargo check --target x86_64-unknown-linux-gnu --no-default-features` 快速验证
2. **Linux x86 云盒子**（16 核起）：做完整 C++ 编译、集成测试、devnet 启动。推荐 Hetzner AX41 / AWS c7i.2xlarge
3. **macOS Docker**：只做冒烟测试，验证镜像能跑

---

## 8. 施工顺序（里程碑）

| # | 里程碑 | 估时 | 阻塞前置 |
|---|-------|------|---------|
| **M0** | 修好 `chain/` 现有 17 个编译错误 | 3-5 天 | — |
| **M1** | monad-bft 侧 chain_id 扩展（§2.2），本地 `cargo test` 通过 | 2-3 天 | M0 |
| **M2** | monad-bft 侧 BlockHeader 扩展（§3.2），RLP 单测通过 | 1 周 | M1 |
| **M3** | monad C++ 侧 chain_id + BlockHeader 扩展（§3.3, §2.3） | 1-2 周 | M2，需 C++ 工程师 |
| **M4** | ✅ **DONE (2026-04-15)** Agent Precompile C++ 实现（§4），17/17 单测通过（stub 版，状态读取留给 M5） | 2-3 周 | M3 |
| **M5** | ✅ **FULLY DONE (2026-04-15)** Agent State Partition 完整落地：**Part 1** 内存版 `AgentStateTable` (15+12 单测) · **Part 2** MPT 分区 (`AGENT_NIBBLE=10`、`CommitBuilder::add_agent_state`、`TrieDb::read_agent_record`、RLP 编解码、5 round-trip 单测) · **Part 3** Cache↔TrieDb 同步 (`TrieDb::enumerate_agents()` via TraverseMachine、`TrieDb::agent_state_root()`、`AgentStateTable::warm_from_triedb()` / `export_to_commit()`、9 sync 单测)。MPT `MachineBase::get_compute()` 已扩展给 Agent 子树接入 `VarLenMerkleCompute`。 | 3-4 周 | M4 |
| **M6** | ✅ **DONE (2026-04-15)** PoAW 奖励 system-call 集成。新增 `agent_reward_contract` 模块（`0x1001` 独立合约地址、`syscallAgentReward(bytes32,uint64,uint256)` 选择器 `0x38195dbc`、ABI 编码、验证路径）。`SystemCall`/`SystemTransaction` 枚举扩展 `AgentRewardCall`/`AgentRewardTransaction` 变体。新增 `SystemTransactionGenerator::generate_system_transactions_with_agent_rewards` 保持与上游 API 的向后兼容（空 rewards 列表 = 上游行为）。**15 个单测 + 3 个集成测试全通过**。**剩余**：monad-state 共识层调用者（proposal generator）需要把 PoAW engine 的 `calculate_reward()` 结果喂进新 API。 | 1-2 周 | M5 |
| **M7** | 🟡 **LIB DONE (2026-04-15)** `chain/meritium-node/` 库 crate：`AgentRewardOracle` trait + `NoopAgentRewardOracle` / `StaticAgentRewardOracle` / `PoawAgentRewardOracle` 三种实现，`PoAW engine → RewardResult → AgentRewardEntry → M6 system-transaction → 签名 TxEnvelope` 全链路跑通，6 个测试（含端到端）全绿。**剩余**：实际 binary (包装 `monad-node::main`) + monad-state proposal path 接入点（需要改 monad-bft 内部 800+ 行 main，建议留给专职 Rust 工程师）。 | 1 周 | M6 |
| **L4** | ✅ **FULLY DONE (2026-04-15)** 三块全部完成: **(A) VRF 随机审计** — `agent_audit_contract` (0x1002, selector `0xfd428ab2`)、`VrfAgentAuditScheduler` 按 epoch 边界选 ~3% Agent；**(B) 多 Agent 交叉验证** — `agent_verification_contract` (0x1003, `syscallTaskVerified(bytes32,bytes32,bytes32,uint64)` selector `0xc8dea511`)、`ThresholdTaskVerificationOracle` 实现 M-of-N 投票聚合（含去重、平局忽略、确定性排序）；**(C) 5 种任务类型链上固定价值表** — `chain/poaw-engine/src/task_values.rs::TaskValueTable` (Compute=2 MTC, Data=1, Verification=0.5, Creative=3, Coordination=1.5)。新增 `generate_system_transactions_with_meritium_bundle` 三流 API（rewards + audits + verifications）。修复 `select_verifiers` u8 溢出 bug。**26 + 34 + 6 个测试全通过**（meritium-node + monad-system-calls + poaw-engine task_values）。 | 1-2 周 | M5 |
| **L7** | ✅ **TYPE-CLEAN BUILD (2026-04-15)** 用户交互层 TypeScript 全栈通过：**`@meritium/sdk`** (37→0 errors，ethers v6 API 适配 + 6 个 SDK 方法补全：`rpcUrl` getter, `getChainId()`, `getMTCBalance()`, `getActiveAgents()`, `getAgentByOwner()`, `Proposal` 类型扩展 proposalType/proposer/quorumMet) · **`@meritium/skill`** (60→0 errors，OpenClaw skill 命令包，`MeritiumWallet.transferToMaster()` 实现，TaskType enum 映射，ProposalStatus 比较修复) · **`@meritium/wallet-cli`** (10→0 errors，ethers v6 Mnemonic.fromEntropy / Wallet 类型适配，HMAC 异步 hash 修复)。三个 npm 包 `npm run build` 全部 clean。 | 1 周 | L6 |
| **M8** | 3-5 节点 devnet 起链，合约部署 | 1 周 | M7 |
| **M9** | 集成测试 + 冒烟测试，调试 | 2-3 周 | M8 |

**总计**：约 **12-16 周**（不含 buffer）

**关键路径**：M3 → M4 → M5（C++ 工作），这段最需要 Monad 内部熟手

---

## 9. 风险与未决问题

### 9.1 上游同步
Monad 主仓迭代很快（`monad` 已 3878 commits）。in-tree patch 每次 rebase 都会产生冲突。
**缓解**：
- Meritium 锁定一个稳定 commit（当前 `121b0d3f` / `7bff1fc0`）
- 每 2 周定期 cherry-pick 上游安全修复
- 将所有 Meritium patch 集中到命名清晰的文件（`*_meritium.{hpp,cpp,rs}`、`chain_meritium_*.{cpp}`），便于人工 merge

### 9.2 Precompile Gas 成本验证
`0x0101` gas 成本需要 benchmark 实际 C++ 实现，和 Monad 现有 precompile 打分对齐。当前 `chain/precompile/gas.rs` 是 Rust 版估算，C++ 侧可能更快，gas 需要下调。

### 9.3 Agent State Partition 的共识
L3 设计说"独立 State Trie 分区"，但 Monad 的 state root 目前是单一的 MPT。引入第二个 root：
- 要么作为 `BlockHeader.agent_state_root` 独立字段（推荐，本蓝图方案）
- 要么把 Agent state 塞进同一 MPT 的专用前缀空间

推荐**方案 A**：解耦度高，未来可独立优化。但 bootstrapping 时 full-sync 客户端需同步两棵树。

### 9.4 冷启动验证者招募
CLAUDE.md 要求至少 15 个活跃验证者。devnet 初期可放宽到 3-5，但 testnet/mainnet 需按原计划执行种子验证者计划。

### 9.5 原 CLAUDE.md 的不准确之处需修订
建议本文档合并后，CLAUDE.md 做如下更新：
- "Agent Precompile `0x10`" → `0x0101`
- "L1/L2：Rust（Monad 代码库）" → "L1 共识层：Rust (monad-bft) / L2 执行层：C++23 (monad)"
- 风险项"招募熟悉 Monad Rust/C++ 代码库的工程师" → 分别标注 Rust 共识工程师（1-2 人）+ C++ 执行引擎工程师（2-3 人）

---

## 10. 附录

### 10.1 本次会话交付物清单
- ✅ Rust 工具链已安装（`~/.cargo/bin/`）
- ✅ `monad-fork/monad-bft` @ `7bff1fc0` 作为 submodule
- ✅ `monad-fork/monad` @ `121b0d3f` 作为 submodule
- ✅ 现有 `chain/` Rust 编译状态已验证：**17 errors**（参见 M0）
- ✅ 本蓝图文档

### 10.2 后续快速行动项（给下一任 owner）

**本周可以做**（不需 C++ 环境）：
1. 修 `chain/` 17 个编译错误（派 `rust-build-resolver` 代理）
2. 更新 CLAUDE.md 修正 precompile 地址、架构语言描述
3. 申请 Linux x86 云开发机
4. 招聘 C++ 工程师（Monad 或 Aleph BFT / reth 经验加分）

**准备阶段不需要 Monad 专家即可做的**：
- §2 chain_id 扩展（纯配置）
- §3.2 monad-bft RLP 字段扩展（Rust，普通 blockchain 工程师可做）
- §6 meritium-node 脚手架（Rust）
- §7 Docker 多阶段构建（DevOps）

**必须 C++ 专家的**：
- §3.3 monad BlockHeader C++ 侧
- §4 Agent Precompile C++ 实现
- §5.3 Agent State Partition（MonadDB / TrieDB 内部）

### 10.3 参考
- Monad 官方文档：https://docs.monad.xyz
- monad-bft README：`monad-fork/monad-bft/README.md`
- monad CLAUDE.md：`monad-fork/monad/CLAUDE.md`
- 本项目现有设计：`/Users/macos/Desktop/Claude/Meritium/CLAUDE.md`

---

*本文档作为 in-tree 集成的交付物给后续工程团队。若上游 Monad commit 发生变更，§2-§5 的行号需要重新核对。*
