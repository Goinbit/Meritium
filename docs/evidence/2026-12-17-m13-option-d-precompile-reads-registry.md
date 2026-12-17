# M-13 决策记录 — 方案 D：`0x0101` 直接读 `AgentRegistry` 存储（2026-12-17）

Rust 侧的「先修验证者」两条路线（A：验证者同源读取；B：0x1004 交执行层校验）
都被执行延迟挡住或只是把风险搬了个位置。已选 **方案 D：删掉 0x1004 这条
系统交易路径，让 `0x0101` 预编译用自己拿到的 `State &` 直接读 `AgentRegistry`
合约存储。**

本文件同时是实施记录。**C++ 部分已由 Build Evidence 运行
[`50095575630`](https://github.com/Goinbit/Meritium/actions/runs/50095575630)
（commit `94139ea`）验证：四个 job 全绿，`test_agent_precompile` 38/38。
本地 macOS ARM 仍无法构建 C++；后续 C++ 改动仍须走该 CI。**

## 1. 为什么 A / B 不选

| 候选 | 结论 | 依据 |
|---|---|---|
| A 验证者同源读取注册表 | 不成立 | `validate_system_transactions_input` 只在 `EthBlockPolicy` 里跑（`monad-eth-block-policy/src/lib.rs:988`），入参只有区块头与交易，没有 state 句柄；且 BFT 有 execution delay，验证区块 N 时 N-1 的执行后状态不一定已经产生。 |
| B 0x1004 交执行层校验 | 可行但不划算 | 执行层有状态，但延迟执行下坏区块先 commit 再执行失败 → halt；且仍保留每块 `O(agents)` 笔全量重发（M-13b 第 2 点未解决）。 |
| **D `0x0101` 读合约存储** | **已选** | Monad 自己的 staking 预编译就是这个形状：`monad_precompiles.cpp:46` 构造 `Contract{state, call_tracer}` 后读槽；`State::get_storage`（`state3/state.hpp:141`）解析 `current_`（`state3/state.cpp:257`），所以**同一区块内先 `registerAgent`、后 `0x0101` 能立刻看到**。 |

收益：0x1004 从共识路径消失 → M-13 的验证者侧缺口与 M-13b 第 2 点（每块全量
重发）一起消失；M-13b 第 1 点（声誉写穿）落地的 `setReputation` 下一笔即可被
`0x0101` 读到，不需要同步逻辑。

## 2. C++ 改动（`monad-fork/monad`，未提交到上游）

| 文件 | 改动 |
|---|---|
| `category/execution/ethereum/precompiles_agent.hpp` | 新增 `AGENT_REGISTRY_ADDRESS`（创世冻结常量）、`AgentRegistry` 槽/偏移/字节位常量、`AgentStorageReader` 抽象类、`agent_execute(byte_string_view, AgentStorageReader&)`；保留 `agent_execute(byte_string_view)`（过渡，见 §4）。 |
| `category/execution/ethereum/precompiles_agent.cpp` | 按真实 `AgentInfo` 布局解码存储字：`_agents`=slot 1、`_walletToAgent`=slot 2；`base+1` 打包 `masterWallet`(bytes 12..32)/`tier`(byte 11)；`base+2` 为 uint256 声誉（低 16 位）；`base+4` 打包 `registeredAt`(bytes 24..32)/`isActive`(byte 23)。映射槽 = `keccak256(abi.encode(key) ++ abi.encode(slot))`。`registeredAt==0 || !isActive` 一律视为未注册（与 `chain/meritium-node/src/agent_registration_oracle.rs` 的 Rust 解码器同语义）。 |
| `category/execution/ethereum/precompiles.cpp` | 从 Ethereum 无状态预编译表里**移除** 0x0101：该表只能给出 `(byte_string_view) -> result`，拿不到 `State &`。 |
| `category/execution/monad/monad_precompiles.cpp` | 新增 `StateAgentStorageReader`（`State::get_storage`）；`check_call_precompile<MonadTraits>` 在 eth 表之后先拦截 0x0101 并做 gas 计费；`is_precompile<MonadTraits>` 加入 0x0101。 |
| `category/execution/ethereum/test/test_agent_precompile.cpp` | 用 `MapStorageReader` 重写：测试自己用 keccak+add 重算槽位（不复用被测常量），覆盖 6 个选择器、停用 Agent、边界值 1000、以及「写在同一槽但不同账户不可见」。 |

### 地址常量

`AGENT_REGISTRY_ADDRESS = 0x663F3ad617193148711d28f5334eE4Ed07016602` 是**创世冻结
的协议参数**，不是节点配置（节点配置不同会静默分叉，而不是启动失败）。取值：

```bash
cast compute-address --nonce 0 0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC
# -> 0x663F3ad617193148711d28f5334eE4Ed07016602
```

即 Anvil key #2（`0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC`，已纳入 devnet
genesis alloc）在 nonce 0 部署的第一个合约。注意 `deploy/config/devnet/registry-deployer.key`
是 Anvil key #1（`0x70997970…9C8`，用于部署 `ValidatorRegistry` 到
`0x8464135c8F25Da09e49BC8782676a84730C318bC`），**不是**这个地址的部署者；
devnet E2E 需要单独使用 key #2（或新增其公共 Anvil 测试密钥文件）。
主网创世必须部署到同一地址，或在创世前改这个常量（创世后不可改）。

### 布局常量的独立性

- Rust 解码器：`chain/meritium-node/src/agent_registration_oracle.rs`
- Solidity：`contracts/src/AgentRegistry.sol`，由 `deploy/scripts/check-agent-registry-layout.sh` 从 `forge inspect src/AgentRegistry.sol:AgentRegistry storageLayout` 反推并比对（10 项）
- C++：`precompiles_agent.hpp` 常量 —— 目前**没有**门禁把它与 `forge inspect` 输出比对；布局若变动需要人工同步。列为待补门禁。

## 3. 已知缺口（本提交未覆盖）

1. **C++ 仅在 CI 验证**：本地 macOS ARM 无法构建；当前 HEAD 的 C++ 侧已由
   Build Evidence [`50095575630`](https://github.com/Goinbit/Meritium/actions/runs/50095575630)
   （commit `94139ea`）四 job 全绿验证（`test_agent_precompile` 38/38），之后任何
   C++ 改动都必须重新跑该 CI。
2. **gas 重定价**：`AGENT_VERIFY_GAS=3000` / 其余 2600 是给表查询定的价；读合约存储每次查找要 1–2 个冷 `SLOAD`（2100/个）。当前是**有界折扣**（最多约 62% 成本被免），不是 DoS 向量，但主网前要改；且必须与 `chain/precompile/gas.rs` 同步（该文件把常量钉成字面量断言）。
3. **devnet 真链 E2E 尚未覆盖新路径**：`devnet-agent-precompile.sh` 仍走 §4 的过渡分支（静态 fixture）。需要新的部署脚本：部署 `AgentRegistry` 到 `AGENT_REGISTRY_ADDRESS` → `registerAgent` → 断言 `0x0101` 返回新值，并删除过渡分支。
4. **0x1004 仍在产出**：`monad-system-calls` 仍每块发出 0x1004，`AgentStateTable` 仍被写入，只是预编译不再读它。移除 0x1004 是纯 Rust 改动（可本地测试），另立提交。
5. **文档不一致**：白皮书「普通 Agent 初始声誉 100」与链上 `INITIAL_REPUTATION = 500` 仍是两套口径，待所有者裁定。

## 4. 过渡分支（必须删除）

`monad_precompiles.cpp:75`：当 `AGENT_REGISTRY_ADDRESS` 上**没有字节码**时走旧
的 `AgentStateTable` 路径（`state.get_code_hash(...) != NULL_HASH` 才走新路径）。
原因：现有 devnet smoke（`deploy/scripts/devnet-agent-precompile.sh`）依赖静态
0x1004 fixture，一次性切换会让 `devnet-smoke.yml` 变红；该分支是链上状态谓词，
确定，不会造成节点间分歧。

删除条件：§3 第 3 点的 devnet 脚本落地后，与 `agent_execute(byte_string_view)`、
`agent_state.hpp` 在预编译中的引用一起删。

## 5. 复现与验证

```bash
# C++ 只能由 Linux CI 构建；看本提交的 Build Evidence 运行
gh run list --workflow build-evidence.yml --limit 3 -R Goinbit/Meritium

# 本地可跑的 Rust 侧没有改动；布局/ABI 门禁仍应全绿
./deploy/scripts/check-agent-registry-layout.sh   # PASS=10 FAIL=0
./deploy/scripts/check-agent-registration-abi.sh  # PASS=13 FAIL=0
```

CI 运行号：**50095575630**（四 job 全绿：monad release artifact + M-09 selector gate、monad-bft Rust crates + integrated node build、chain/precompile mirror crate、C++ execution tests；`test_agent_precompile` 38/38）。该运行对应的代码 commit 是 `94139ea`；之后仅改了本 doc 与该头文件注释。

## 6. 下一步

1. 看 CI 结果并修复 C++ 编译/测试问题，直到 Build Evidence 全绿。
2. 写 `deploy/scripts/devnet-agent-registry.sh`（部署 AgentRegistry 到常量地址、
   注册一个 Agent、断言 0x0101），接进 `devnet-smoke.yml`。
3. 删除 §4 过渡分支 + `agent_execute(byte_string_view)`。
4. Rust：移除 0x1004（`agent_registration_contract.rs` / `lib.rs` / `validator.rs`
   / `node_bundle.rs` / `meritium.rs` / `agent_registration_oracle.rs`），并同步
   `check-mainnet-blockers.sh` 门禁。
5. gas 重定价（C++ + `chain/precompile/gas.rs` 同步）。
6. 补 C++ ↔ `forge inspect` 布局常量门禁。
