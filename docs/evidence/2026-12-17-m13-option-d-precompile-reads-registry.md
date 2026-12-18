# M-13 决策记录 — 方案 D：`0x0101` 直接读 `AgentRegistry` 存储（2026-12-17；2026-12-18 真链 E2E + 0x1004 退役 + gas/manifest 同步完成）

Rust 侧的「先修验证者」两条路线（A：验证者同源读取；B：0x1004 交执行层校验）
都被执行延迟挡住或只是把风险搬了个位置。已选 **方案 D：删掉 0x1004 这条
系统交易路径，让 `0x0101` 预编译用自己拿到的 `State &` 直接读 `AgentRegistry`
合约存储。**

**状态：已闭环（2026-12-18）**
- C++ 直读实现 + 单元测试：Build Evidence
  [`50095575630`](https://github.com/Goinbit/Meritium/actions/runs/50095575630)
  （代码 commit `94139ea`）：四个 job 全绿，`test_agent_precompile` 38/38。
- devnet 真链 E2E：Devnet Smoke
  [`50247631641`](https://github.com/Goinbit/Meritium/actions/runs/50247631641)
  （commit `e864cfa`，21m27s 全绿）：把 `AgentRegistry` 部署到创世冻结地址、
  注册 Agent、写声誉 750，经 `eth_call` 调 `0x0101` 读到合约存储值，且
  `devnet.sh down/up` 重启后仍保留。
- `0x1004` 退役 + 过渡分支删除：`monad` commit `0df5e68`（C++）、
  `monad-bft` commit `139801fa`（Rust），父仓库脚本/门禁/文档同步。
- 删除后 `State::get_storage` 断言修复：`monad c71f5f3`（`read_storage` 先
  `account_exists`，未部署/未缓存返回零字）与 `cc5aa5b`（新测试 `Address`
  构造）。
- gas 重定价 + 协议 manifest 同步（父 `2c5e6d6` / monad `ba43936`）：最终复验
  Build Evidence
  [`50262296105`](https://github.com/Goinbit/Meritium/actions/runs/50262296105)
  （4/4 绿，`test_agent_precompile` 38/38 含 `GasConstantsMatchRust`）、Devnet Smoke
  [`50262301164`](https://github.com/Goinbit/Meritium/actions/runs/50262301164)
  （全绿：空态六选择器 + M-09 假选择器、三次 epoch 边界、`ValidatorRegistry`、
  AgentRegistry 部署/注册/读存储/写 750/重启保留）、CI
  [`50262283270`](https://github.com/Goinbit/Meritium/actions/runs/50262283270)
  （9/9 绿）。

本地 macOS ARM 仍无法构建 C++；后续任何 C++ 改动仍须走 Build Evidence CI。

## 1. 为什么 A / B 不选

| 候选 | 结论 | 依据 |
|---|---|---|
| A 验证者同源读取注册表 | 不成立 | `validate_system_transactions_input` 只在 `EthBlockPolicy` 里跑（`monad-eth-block-policy/src/lib.rs:988`），入参只有区块头与交易，没有 state 句柄；且 BFT 有 execution delay，验证区块 N 时 N-1 的执行后状态不一定已经产生。 |
| B 0x1004 交执行层校验 | 可行但不划算 | 执行层有状态，但延迟执行下坏区块先 commit 再执行失败 → halt；且仍保留每块 `O(agents)` 笔全量重发（M-13b 第 2 点未解决）。 |
| **D `0x0101` 读合约存储** | **已选并落地** | Monad 自己的 staking 预编译就是这个形状：`monad_precompiles.cpp:46` 构造 `Contract{state, call_tracer}` 后读槽；`State::get_storage`（`state3/state.hpp:141`）解析 `current_`（`state3/state.cpp:257`），所以**同一区块内先 `registerAgent`、后 `0x0101` 能立刻看到**。 |

收益：0x1004 从共识路径消失 → M-13 的验证者侧缺口与 M-13b 第 2 点（每块全量
重发）一起消失；M-13b 第 1 点（声誉写穿）落地的 `setReputation` 下一笔即可被
`0x0101` 读到，不需要同步逻辑。

## 2. C++ 改动（`monad-fork/monad`，已提交并推送 `goinbit meritium/main`）

初始实现（`94139ea`，经 Build Evidence `50095575630` 验证）：

| 文件 | 改动 |
|---|---|
| `category/execution/ethereum/precompiles_agent.hpp` | 新增 `AGENT_REGISTRY_ADDRESS`（创世冻结常量）、`AgentRegistry` 槽/偏移/字节位常量、`AgentStorageReader` 抽象类、`agent_execute(byte_string_view, AgentStorageReader&)`。 |
| `category/execution/ethereum/precompiles_agent.cpp` | 按真实 `AgentInfo` 布局解码存储字：`_agents`=slot 1、`_walletToAgent`=slot 2；`base+1` 打包 `masterWallet`(bytes 12..32)/`tier`(byte 11)；`base+2` 为 uint256 声誉（低 16 位）；`base+4` 打包 `registeredAt`(bytes 24..32)/`isActive`(byte 23)。映射槽 = `keccak256(abi.encode(key) ++ abi.encode(slot))`。`registeredAt==0 || !isActive` 一律视为未注册。 |
| `category/execution/ethereum/precompiles.cpp` | 从 Ethereum 无状态预编译表里**移除** 0x0101：该表只能给出 `(byte_string_view) -> result`，拿不到 `State &`。 |
| `category/execution/monad/monad_precompiles.cpp` | 新增 `StateAgentStorageReader`（`State::get_storage`）；`check_call_precompile<MonadTraits>` 在 eth 表之后先拦截 0x0101 并做 gas 计费；`is_precompile<MonadTraits>` 加入 0x0101。 |
| `category/execution/ethereum/test/test_agent_precompile.cpp` | 用 `MapStorageReader` 重写：测试自己用 keccak+add 重算槽位（不复用被测常量），覆盖 6 个选择器、停用 Agent、边界值 1000、以及「写在同一槽但不同账户不可见」。 |

退役提交 `0df5e68`（2026-12-18）：

| 文件 | 改动 |
|---|---|
| `monad_precompiles.cpp` | 删除 `get_code_hash != NULL_HASH` 过渡分支：0x0101 一律走 `State::get_storage` 直读路径。 |
| `precompiles_agent.{hpp,cpp}` | 删除 `agent_execute(byte_string_view)` 过渡实现及 `agent_state.hpp` 引用。 |
| `test_agent_precompile.cpp` | 删除 `LegacyTablePathWithoutScopedContextFails`。 |
| `execute_system_transaction.cpp` | 删除 `AgentRegistrationUpdate` / `parse_agent_registration_update` / 0x1004 分支及 `agent_state.hpp` 引用。 |
| `validate_system_transaction.cpp` | 0x1004 移出系统交易目标白名单（只允许 staking、0x1001、0x1002、0x1003）。 |

### 地址常量

`AGENT_REGISTRY_ADDRESS = 0x663F3ad617193148711d28f5334eE4Ed07016602` 是**创世冻结
的协议参数**，不是节点配置（节点配置不同会静默分叉，而不是启动失败）。取值：

```bash
cast compute-address --nonce 0 0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC
# -> 0x663F3ad617193148711d28f5334eE4Ed07016602
```

即 Anvil key #2（`0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC`，已纳入 devnet
genesis alloc）在 nonce 0 部署的第一个合约。`deploy/config/devnet/registry-deployer.key`
是 Anvil key #1（`0x70997970…9C8`，用于部署 `ValidatorRegistry` 到
`0x8464135c8F25Da09e49BC8782676a84730C318bC`），**不是**这个地址的部署者；
devnet E2E 用 `deploy/config/devnet/agent-registry-deployer.key`（同一条公开
Anvil key #2，见 `deploy/config/devnet/README.md`）。

### 布局常量的独立性

- Solidity：`contracts/src/AgentRegistry.sol`，由
  `deploy/scripts/check-agent-registry-layout.sh` 从
  `forge inspect src/AgentRegistry.sol:AgentRegistry storageLayout` 反推并比对
  （现 11 项，含 `_agents`=1 / `_walletToAgent`=2 / 字段偏移/打包字节位）。
- C++：`monad-fork/monad/category/execution/ethereum/precompiles_agent.hpp` 常量，
  已由上述脚本直接比对。
- Rust 解码器 `chain/meritium-node/src/agent_registration_oracle.rs` 与
  `monad-system-calls/src/agent_registration_contract.rs` 已在 `139801fa` 删除。

## 3. Rust 侧退役（`monad-bft` commit `139801fa`）

| 文件 | 改动 |
|---|---|
| `monad-system-calls/src/agent_registration_contract.rs` | 删除整个文件。 |
| `monad-system-calls/src/lib.rs` | 删除 0x1004 的 `AgentRegistrationCall` / `SystemCall` 变体 / `AgentRegistrationTransaction` / expected-list 校验 / 生成分支及相关测试（`--lib` 24 passed）。 |
| `monad-node-config/src/meritium.rs` | 删除 `registrations_enabled` 字段（`--lib` 19 passed）。 |
| `monad-node/src/state.rs` | 删除 registration fixture 注入。 |
| `monad-eth-txpool/src/pool/mod.rs` | 删除 `registrations_for_block` 调用与 `AgentRegistrationOracle` import。 |
| `chain/meritium-node/src/agent_registration_oracle.rs` + `node_bundle.rs` + `lib.rs` + 集成测试 | 删除 registration oracle（`--lib` 92 passed + 5 个集成测试文件 29 passed）。 |

## 4. 真链 E2E 证据（run `50247631641`）

脚本 `deploy/scripts/devnet-agent-registry.sh` + workflow
`.github/workflows/devnet-smoke.yml` 步骤：

1. `Deploy AgentRegistry and read it through 0x0101`（`run`）：
   - 用 Anvil key #2 nonce 0 把 `AgentRegistry` 部署到
     `0x663F3ad617193148711d28f5334eE4Ed07016602`；
   - `registerAgent(agentId)`（500 MTC Tier-1 质押，`agentId =
     0xaeb5351945f02c78ef8b377ffc003002e242c72de0bf033636930fdf1f06c0d5`）；
   - 通过 raw JSON-RPC `eth_call` 调 `0x0101`（`{"to": PRECOMPILE, "input": "0x…"}`，
     唯一被 `monad-rpc` 接受的形状；加 `from`/fee/`chainId` 会报
     `Invalid chain ID: expected 20260402, got 0`）断言：
     `tier=1`、`reputation=500`、`verifyAgent=true`、未注册零字；
   - `setReputationWriter(deployer)` + `setReputation(agentId,750)` 后再次断言
     `0x0101.getReputation` 返回 750（日志 `0x…02ee`），钱包字段匹配 deployer；
     未知选择器被拒。共 13 项断言全部通过。
2. `AgentRegistry state survives node restart`（`restart`）：
   - `devnet.sh down/up` 重启后重新查询，Agent 仍是 tier 1、reputation 750，
     证明来自链上合约存储/triedb 持久化，不是进程内存。

旧行为已被删除：`devnet-agent-precompile.sh` 现在只在 `AgentRegistry` 尚未部署
时运行，验证空状态六个真实选择器返回零字、M-09 假选择器非零字；
`devnet.sh` 不再写 `registrations_enabled`。

**事后复验（验证删除后的最终代码）**：
- `monad c71f5f3`：`StateAgentStorageReader::read_storage` 先
  `state_.account_exists(account)`，账户不存在/未部署即返回零字——删除过渡分支
  后首跑 devnet smoke（run `50251835240`）在第一条 `getAgentId` 上触发
  `State::get_storage` 的 `it2 != original_.end()` 断言；`cc5aa5b` 修新回归
  测试中的 `Address` 构造。
- Build Evidence
  [`50257964636`](https://github.com/Goinbit/Meritium/actions/runs/50257964636)
  （父 commit `000ccf9`，monad `cc5aa5b`）：4/4 绿，C++ execution tests
  `test_agent_precompile` 38/38（含新增
  `AgentPrecompile.StateBackedReadOfUndeployedRegistryDoesNotAbort`）。
- Devnet Smoke
  [`50255917568`](https://github.com/Goinbit/Meritium/actions/runs/50255917568)
  （父 commit `5af585e`，monad `c71f5f3` 生产代码与 `cc5aa5b` 相同）：全绿——
  空态六选择器零字 + M-09 假选择器 revert、三次 epoch 边界、真实部署
  `ValidatorRegistry`、部署 `AgentRegistry` 到冻结地址、注册/读存储/写 750/
  `devnet.sh down/up` 重启保留。
- CI
  [`50257964972`](https://github.com/Goinbit/Meritium/actions/runs/50257964972)
  （`000ccf9`）：9/9 绿。

## 5. 本地门禁与验证

```bash
./deploy/scripts/check-agent-registry-layout.sh   # PASS=11 FAIL=0（需 forge）
./deploy/scripts/check-mainnet-blockers.sh        # PASS=72 FAIL=0
./deploy/scripts/verify-all.sh                   # PASS=16 FAIL=0 SKIP=0
./deploy/scripts/verify-all.sh --quick            # PASS=6 FAIL=0 SKIP=1
./deploy/scripts/check-no-keystores.sh            # pass
./deploy/scripts/sync-b1-mirror.sh                # checked=12 drifted=0
cd contracts && forge test                        # 388 passed / 0 failed
cd chain/meritium-node && cargo test --lib --tests # 92 lib + 29 integration passed
cd monad-fork/monad-bft && \
  cargo test -p monad-system-calls --lib && \
  cargo test -p monad-node-config --lib && \
  cargo test -p monad-eth-txpool --tests && \
  cargo test -p monad-eth-txpool-executor --lib
```

`monad-node --bin` 的本地检查只命中 macOS 平台既有错误（`nix::sys::memfd/eventfd`、
monoio `io_uring`、`libc::SOL_TCP` 等），无 Meritium 侧新错误；节点二进制只由
Linux CI 构建。

## 6. 后续闭环与仍需注意（2026-12-18）

1. **gas 重定价 — 已完成**：`monad ba43936` + `chain/precompile/gas.rs` 将
   `AGENT_VERIFY_GAS` / `AGENT_LOOKUP_GAS` / `AGENT_TIER_GAS` /
   `AGENT_REPUTATION_GAS` 调到 4700（2 × 2100 冷 `SLOAD` + 500），
   `AGENT_IS_REGISTERED_GAS` 2600（1 × 2100 + 500）；C++ `GasConstantsMatchRust`
   与 Rust 单测同步。复验 Build Evidence
   [`50262296105`](https://github.com/Goinbit/Meritium/actions/runs/50262296105)
   （4/4 绿，`test_agent_precompile` 38/38）、Devnet Smoke
   [`50262301164`](https://github.com/Goinbit/Meritium/actions/runs/50262301164)
   （全绿）、CI [`50262283270`](https://github.com/Goinbit/Meritium/actions/runs/50262283270)
   （9/9 绿）。
2. **协议 manifest 同步 — 已完成**：`2c5e6d6` 将 devnet chain id 改为
   20260402（`0x1352632`），删除 `system_contracts.agent_registration`（0x1004），
   重新生成 `manifest.sha256`、`packages/sdk/src/protocol.ts` 与 config markers；
   SDK/skill/faucet/validator-cli/explorer 的 devnet 默认值同步为 20260402。
   `validate-protocol-manifest.sh` 37 PASS / 0 FAIL；`protocol-check.sh`
   8 PASS / 0 FAIL / 9 WARN（WARN 均为已知本地 artifact/证据分类）。
3. **历史文档**：`deploy/mainnet/M08-e2e-acceptance-runbook.md`、
   `deploy/M5-READ-PATH-*.md` 等描述旧 0x1004 静态注册路径的文档保持历史原文，
   新读者以本文件与 `deploy/MAINNET_BLOCKERS.md` M-13 为准。
4. **声誉口径**：白皮书「普通 Agent 初始声誉 100」与链上
   `INITIAL_REPUTATION = 500` 仍待所有者裁定（与 M-13 代码无关）。
