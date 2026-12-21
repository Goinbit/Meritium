# Meritium 当前进度快照（2026-12-21）

这份文档是**给下一个人接手用的状态**，不是设计稿。每一行结论都挂着一个 run id
或一条任何人都能执行的命令；无法复核的数字不写在这里。历史细节在
[`docs/evidence/`](evidence/)，12-09 → 12-12 这一轮的整轮汇总在
[`evidence/2026-12-12-progress-roundup.md`](evidence/2026-12-12-progress-roundup.md)，
逐项主网差距在 [`deploy/MAINNET_BLOCKERS.md`](../deploy/MAINNET_BLOCKERS.md)。

## 一句话

一个 3 验证者 devnet 能在原生 x86-64 Linux 上从源码编译、以 3-of-3 法定人数出块、跨过
3 次 64 块 epoch 边界并观察到全部 3 个 proposer/voter（单机 loopback，run `50310480047`）；
在后续 run `50326851428` 中，节点接入**真实部署的链上 `ValidatorRegistry`**，边界集合从
3 个成员增至 4 个（第 4 个已注册但离线），链继续出块，再经 `requestExit()` /
`exitsAtEpoch` 在后续边界缩回 3 个成员，排放守恒与进程存活保持。run `50439433958`
（`23fc22b`，34m26s 全绿）进一步执行了 `slash()` 过滤（边界块 447 安装 2 成员集合，
被 slash 的 node-3 与 spare 均不在集合中）、3 成员集合中停止/重启在线成员（停 node-3
时链在块 434 停住，重启同一链数据后恢复到 438），以及被过滤的 node-3 离线期间剩余
2 个活跃成员继续出块（558 → 574），并在块 431/496/617 保持精确排放。run `50738228491`
（`77d0f12`，30m03s 全绿）把同一场景扩到 **4 个在线验证者**（等额 5000 MTC，阈值 >2/3）：
注册表边界块 319 安装 5 成员集合（4 在线 + 1 离线 spare），`requestExit()` 后块 383 缩回
4 成员；等 `epoch_start_delay=32` 激活后停掉**正在投票的 node-4**（`own_log=55 vote(s)`），
剩余 3/4 权益仍 >2/3，链继续出块 486 → 501；重启同链数据后 `slash(node-4, 1 wei)`，
边界块 575 只由活跃成员 node-1..3 安装 3 成员集合（node-4 与 spare 被过滤），块 625
`1875 = 3×625`；被过滤 node-4 离线时 3 个活跃成员继续出块 688 → 703，重启 node-4 后块 740
`2220 = 3×740`。**公网主网不存在，第三方审计没做；网络分区（当前只是 crash-stop）、
同时失去 >1 个活跃成员、跨 epoch 边界落后节点的自动追块（重启后的 node-4 仍停在块 436）、
多机部署、物理密钥隔离和 50,000 块公开测试网边界仍未验证。**

## 版本锚点

| 仓库 | 分支 | commit |
|---|---|---|
| `Goinbit/Meritium`（父仓库） | `main` | 以 `git rev-parse HEAD` 为准（本文件自身提交会不断推进 HEAD） |
| `monad-fork/monad` | `meritium/main` | `ba43936`（M-13 方案 D：0x0101 直读 AgentRegistry 存储；State 未缓存账户零字回退 + 删过渡分支/0x1004 + gas 重定价 4700/2600） |
| `monad-fork/monad-bft` | `meritium/chain-id-888-rust` | `139801fa`（M-13 方案 D：删 0x1004 Rust 生产者/oracle/config） |

子模块**必须先 push 再 dispatch 工作流**：CI 按 SHA checkout，父仓库指针指向未推送的
commit 只会得到红跑。

## 已验证的结论

| 结论 | 证据 |
|---|---|
| `monad-node` / `monad-rpc` 二进制能编译（不只是纯 Rust crate） | Build Evidence [`48295088926`](https://github.com/Goinbit/Meritium/actions/runs/48295088926)，4/4 绿，其中 `monad-bft Rust crates + integrated node build` 真构建二进制 |
| 链能出块，且每块 6 笔系统交易严格按 5 × 0.594 + 0.03 = 3 MTC 分账 | Devnet Smoke [`48295003630`](https://github.com/Goinbit/Meritium/actions/runs/48295003630)，`verify` 逐笔到 wei |
| 多笔 reward 被 C++ 接受，是因为它们的金额与其自己算出的排放表**相等**（M-11 B-1），不是因为没校验 | `validate_monad_block_test` 的 20 个用例 × 11 个 revision；详见 [`docs/VERIFY.md`](VERIFY.md) |
| epoch 边界能在真链上执行并跨过 3 次 | 同一 run 的 `verify-epoch`：边界块 63/127/191，3 次 validator-set 读取，块高 195 时 `585 MTC = 3 × 195`，3/3 进程存活。该次集合来自 `validators.toml` 兜底 |
| 3 个独立验证者的 BFT 出块 + leader 轮换 + 3 次 epoch 边界 | Devnet Smoke [`50310480047`](https://github.com/Goinbit/Meritium/actions/runs/50310480047)（`b7da177`，28m20s 全绿）：每节点独立 BLS+secp 密钥、name record、triedb/ledger/socket、C++ 引擎，loopback 端口 8000/8001、9000/9001、10000/10001；stake 各 1 → 阈值 3-of-3。`verify` 在块 49 逐笔 `147 MTC = 3 × 49`，5s 内 36→49；`verify-epoch` 到块 195：每节点日志 3 次边界读取（63/127/191）各含全部 3 个 secp + 3 个 BLS 公钥、3 次 `fallback_len=3`、3 次 `received validator set data`，每个节点都看到 3/3 验证者的 proposal 和 vote 作者，`585 MTC = 3 × 195`，3 节点进程对 + RPC 全存活。证据：[`docs/evidence/2026-12-18-m06-multi-validator-devnet.md`](evidence/2026-12-18-m06-multi-validator-devnet.md) |
| 注册表驱动的验证者集成员变更（3 → 4 → 3） | Devnet Smoke [`50326851428`](https://github.com/Goinbit/Meritium/actions/runs/50326851428)（`b599638`，26m22s 全绿）：在 3 验证者 devnet 上部署 `ValidatorRegistry(64, deployer)` 到 `0x8464135c8F25Da09e49BC8782676a84730C318bC`，用公开 Anvil key #1..#4 注册 3 个在线节点 + 1 个离线 spare（各 5000 MTC），4 笔 `register` 与 `requestExit` 均有成功 receipt；三节点 `node.toml` 均带 `validator_registry_address` 并在启动日志声明从注册表取集合。边界块 255（epoch 5）三节点都安装 `valset_len=4` 的集合，4 个 secp/BLS 公钥全部出现在 triedb 读取事件中；此时只有 3 个在线，stake 15000 > 4 成员阈值 13334，链继续出块。`requestExit()` 后 `exitsAtEpoch=6`，边界块 319（epoch 6）三节点都安装 `valset_len=3`，spare 公钥 `03c71816…0ea0cea3` 从集合中消失。块 332 仍 `996 MTC = 3 × 332`（每 Agent 197.208、Fund 9.96），5s 内 325→332，3 节点进程对 + RPC 全存活。证据：[`docs/evidence/2026-12-18-m06-registry-membership-change.md`](evidence/2026-12-18-m06-registry-membership-change.md) |
| `slash()` 过滤 + 存活成员停启恢复 + 被过滤节点离线出块 | Devnet Smoke [`50439433958`](https://github.com/Goinbit/Meritium/actions/runs/50439433958)（`23fc22b`，34m26s 全绿）：边界块 319 安装 4 成员、383 经 `requestExit()`/`exitsAtEpoch=7` 缩回 3 成员；等集合在共识激活后于块 431 核对排放 `1293 = 3 × 431`，停 node-3 后链停在 434，重启同一链数据后恢复 434 → 438。从 `slashManager` 对 node-3 的 operator 调 `slash(operator, 1 wei, reason)`（tx `0x376bd313…f51ee9`），`stake=4999999999999999999999 < MIN_STAKE`、`exitsAtEpoch=8`、`totalSlashed=1`；边界块 447 三节点安装 2 成员集合（仅 node-1/node-2），node-3 与 spare 均不在 triedb 读取中，块 511/575 仍为同一 2 成员集合。块 496 `1488 = 3 × 496`；被过滤的 node-3 离线期间链 558 → 574 继续出块；重启 node-3 后块 617 `1851 = 3 × 617`，全部进程对 + RPC 存活。证据：[`docs/evidence/2026-12-19-m06-registry-slash-restart-recovery.md`](evidence/2026-12-19-m06-registry-slash-restart-recovery.md) |
| C4 的 `ValidatorRegistry` → BFT 验证者集路径在真链上跑通 | Devnet Smoke [`48464997128`](https://github.com/Goinbit/Meritium/actions/runs/48464997128)：部署 `0x8464135c8F25Da09e49BC8782676a84730C318bC`、注册 33 字节 secp 公钥的验证者、带地址重启节点，边界块 319 日志 `valset sourced from C4 oracle (option B)`、`valset_len=1`，到块 335 仍 `1005 MTC = 3 × 335` |
| `0x0101` Agent 预编译 + 注册写入 | **RESOLVED** — run [`48907748916`](https://github.com/Goinbit/Meritium/actions/runs/48907748916):六个真实选择器在空态返回零字;devnet 的 0x1004 静态注册使 `verifyAgent`/`isRegistered`/`getAgentTier` 返回 `0x01`,未注册对照仍为零字,M-09 假选择器 revert。run [`48913647594`](https://github.com/Goinbit/Meritium/actions/runs/48913647594) 进一步证明节点重启后三项仍为 `0x01`(`warm_from_triedb` 持久化)。证据:[`docs/evidence/2026-12-12-agent-registration-e2e.md`](evidence/2026-12-12-agent-registration-e2e.md) |
| devnet 的 chain id / epoch override 不会漂移 | `check-devnet-chain-config.sh` 比对 C++、Rust、`devnet.sh`、TOML 四处，并校验 TOML 字段集等于 `MonadChainConfig`；Rust 测试 `cargo test -p monad-chain-config --test devnet_override` 用真实反序列化器解析该文件 |
| 4 验证者集合中停掉 1 个活跃投票成员仍继续出块（3/4 > 2/3） | Devnet Smoke [`50738228491`](https://github.com/Goinbit/Meritium/actions/runs/50738228491)（`77d0f12`，30m03s 全绿，`node_count=4`）：4 个在线验证者 + 1 个离线 spare 各 5000 MTC。边界块 319（epoch 6）四节点安装 5 成员；`requestExit()` 后块 383 安装 4 成员；等 `epoch_start_delay=32` 激活（块 421）后块 435 `1305 = 3×435`。node-4 确认活跃投票（`own_log=55 vote(s); peer logs observing author=147/3`）后停掉，链 486 → 501 继续出块（剩余 3×5000 = 15000 > 2/3×20000）；重启后块 527 `1581 = 3×527`。`slash(node-4, 1 wei)`（tx `0xe049ca9d…a31f6b`，`stake=4999999999999999999999`、`exitsAtEpoch=10`、`totalSlashed=1`），边界块 575 仅 node-1..3 安装 3 成员（node-4/spare 不在 triedb 读取中，块 639/703 重复）；块 625 `1875 = 3×625`。停掉被过滤 node-4，3 个活跃成员 688 → 703 继续出块；重启 node-4 后块 740 `2220 = 3×740`，全部 4 个节点进程对 + RPC 存活。**限制**：这是 crash-stop 不是网络分区；重启后的 node-4 仍停在块 436（跨 epoch 自动追块未实现/未证明）。证据：[`docs/evidence/2026-12-21-m06-four-validator-active-voter.md`](evidence/2026-12-21-m06-four-validator-active-voter.md) |
| 本地门禁全绿 | `./deploy/scripts/verify-all.sh` 一条命令跑完 16 步全绿（offline gates + Rust 121 tests + monad-system-calls 24 tests + Solidity 388 tests + 布局门禁）；单跑：`check-mainnet-blockers.sh` 72/0、`check-agent-registry-layout.sh` 11/0、`check-devnet-chain-config.sh` 27/0（含 `devnet-multi.sh` / `devnet-multi-registry.sh` 的 chain id / override / registry 地址注入 / 成员切换 / N>=4 活跃成员停服分支 / early-epoch 注册窗口门禁）、`check-reward-schedule-consistency.sh` 23/0、B1 镜像 12 文件 0 漂移 |

复现入口（全部命令都在仓库根目录）：

```bash
./deploy/scripts/check-mainnet-blockers.sh
./deploy/scripts/check-reward-schedule-consistency.sh
./deploy/scripts/check-devnet-chain-config.sh
./deploy/scripts/check-no-keystores.sh
./deploy/scripts/sync-b1-mirror.sh

gh run download 50310480047 -R Goinbit/Meritium -n devnet-multi-smoke-logs -D /tmp/m06-multi
gh run download 50326851428 -R Goinbit/Meritium -n devnet-multi-smoke-logs -D /tmp/m06-registry
gh run download 50439433958 -R Goinbit/Meritium -n devnet-multi-smoke-logs -D /tmp/m06-slash
gh run download 50738228491 -R Goinbit/Meritium -n devnet-multi-smoke-logs -D /tmp/m06-four-validator
gh run download 48464997128 -R Goinbit/Meritium -n devnet-smoke-logs
gh run download 48295088926 -R Goinbit/Meritium   # 各 job 的构建日志
```

完整的原始输出、六次失败的缘由，见
[`docs/evidence/2026-12-10-epoch-boundary.md`](evidence/2026-12-10-epoch-boundary.md)
和 [`docs/evidence/2026-12-09-c4-wiring.md`](evidence/2026-12-09-c4-wiring.md)。

## 主网差距（按"还差什么"排）

| 项 | 状态 | 缺口 |
|---|---|---|
| C4 链上验证者集 | ✅ 代码 + devnet 运行证据 | 主网 genesis 的注册表部署与 ≥15 个验证者注册未做 |
| M-06 epoch 边界 | 🟡 PARTIAL | 单验证者 devnet 已有 fallback + `ValidatorRegistry` 两条路径；2026-12-18 run `50310480047` 用 3 个独立验证者（3-of-3）跨 3 次 64 块边界并观察到 3 个 proposer/voter；run `50326851428` 通过链上 `ValidatorRegistry` 证明边界集合成员实际变化（3 → 4 → 3）；run `50439433958`（`23fc22b`）进一步证明 `slash()` 过滤（边界块 447 缩为 2 成员，node-3 与 spare 被排除）、3 成员集合中停/启在线成员（434 停住，重启同链数据恢复 434 → 438）、被过滤 node-3 离线时剩余 2 成员继续出块（558 → 574），块 431/496/617 排放精确（`1293 = 3×431`、`1488 = 3×496`、`1851 = 3×617`）；run `50738228491`（`77d0f12`，`node_count=4`）证明 4 等额验证者集合中停掉 1 个曾投票活跃成员（node-4）后剩余 3/4 权益仍 >2/3，链继续出块 486 → 501，随后 `slash()` 在边界块 575 把集合缩为 3 成员，被过滤节点离线时 3 个活跃成员继续出块 688 → 703，块 435/527/625/740 排放精确（`1305 = 3×435`、`1581 = 3×527`、`1875 = 3×625`、`2220 = 3×740`）。仍缺：网络分区容错（当前只是 crash-stop）、同时失去 >1 个活跃成员、跨 epoch 边界落后节点的自动追块（重启后的 node-3/node-4 停在旧块）、多机部署（H-05）、物理密钥隔离（H-02）、50,000 块公开测试网/主网边界、第三方审计。按 [`M06-epoch-boundary-validation-runbook.md`](../deploy/mainnet/M06-epoch-boundary-validation-runbook.md) 补 |
| M-08 `0x0101` E2E | ✅ RESOLVED（2026-12-12，run `48907748916`）— 历史静态 0x1004 注册 fixture 路径；2026-12-18 起由 M-13 方案 D 取代（0x1004 已删除） |
| M-13 AgentRegistry live 存储 oracle | ✅ RESOLVED（2026-12-18）— 方案 D：`0x0101` 预编译经 `State::get_storage` 直读 `AgentRegistry` 存储（槽 1 `_agents` / 槽 2 `_walletToAgent`，`base+1` 钱包\|tier、`base+2` 声誉、`base+4` registeredAt\|isActive），`AGENT_REGISTRY_ADDRESS=0x663F3ad617193148711d28f5334eE4Ed07016602`（创世冻结，Anvil key #2 nonce 0）。真链 E2E：[`50247631641`](https://github.com/Goinbit/Meritium/actions/runs/50247631641)（`e864cfa`，21m27s 全绿）：部署注册表 → `registerAgent`（500 MTC Tier1）→ `0x0101` 返回 tier=1 / reputation=500 / `verifyAgent=true` / 未注册零字 → `setReputationWriter` + `setReputation(750)` 后 `0x0101.getReputation` 立刻返回 750（13 断言）→ `devnet.sh down/up` 重启后仍为 tier 1 / 750。过渡分支与 0x1004 系统交易已在 `monad 0df5e68` 与 `monad-bft 139801fa` 删除；`State` 未缓存账户零字回退 `monad c71f5f3` + `cc5aa5b`。最终复验（gas 重定价 + 协议 manifest 同步，父 `2c5e6d6` / monad `ba43936`）：Build Evidence [`50262296105`](https://github.com/Goinbit/Meritium/actions/runs/50262296105)（4/4 绿，`test_agent_precompile` 38/38 含 `GasConstantsMatchRust`）、Devnet Smoke [`50262301164`](https://github.com/Goinbit/Meritium/actions/runs/50262301164)（全绿：六选择器/假选择器、三次 epoch 边界、`ValidatorRegistry`、AgentRegistry 部署/注册/读存储/写 750/重启保留）、CI [`50262283270`](https://github.com/Goinbit/Meritium/actions/runs/50262283270)（9/9 绿）。gas 已重定价为 4700（2 次冷 SLOAD + 500）/ 2600（`isRegistered` 1 次冷 SLOAD + 500），C++ 与 `chain/precompile/gas.rs` 同步；协议 manifest 已切 devnet 20260402、删除 0x1004 `agent_registration`，`manifest.sha256` / `protocol.ts` / config markers 同步。声誉写穿（M-13b part 1，`4e141fe`，CI [`49950272086`](https://github.com/Goinbit/Meritium/actions/runs/49950272086)）保留，part 2 随 0x1004 退役消解。本地门禁 `check-mainnet-blockers.sh` 72/0、`check-agent-registry-layout.sh` 11/0（C++ 常量 ↔ `forge inspect`）、`forge test` 388 passed；证据 [`2026-12-17-m13-option-d-precompile-reads-registry.md`](evidence/2026-12-17-m13-option-d-precompile-reads-registry.md) |
| M-01 密钥 | ✅ | 历史里的密钥已清除；devnet 只用公开 Anvil 测试密钥 |
| M-02 VRF | ✅ | schnorrkel 已替换 placeholder |
| M-10 `monad-node` 编译 | ✅ | run 48279604770 / 48295088926 |
| H-02 密钥离机 | ❌ | 生产密钥仍在同一台机器上；操作手册与轮换流程未闭环。2026-12-11 修正就绪检查：不再默认连已退役的 43/47 主机，远端失败改判 FAIL，未指定 `TARGET_HOSTS` 时明确 WARN「物理隔离未验证」。物理 HSM/Ledger 分离仍需硬件 |
| 第三方安全审计 | ❌ 未签约;内部多角色审计不等于外部审计。资料包已就绪,含 [`04-RUNTIME-EVIDENCE-INDEX.md`](../deploy/AUDIT-FIRM-PACKAGE/04-RUNTIME-EVIDENCE-INDEX.md);RFP 占位符/预算/NDA 仍待创始人决定 |
| 公网主网 | ❌ | 没有对外的 RPC；chain id 888 的 genesis/脚本只算"就绪" |

## 不要这样表述

- **不要说"主网已上线"**——没有公网 RPC，也没有审计。
- **不要引用 2026-04 测试网的块高/余额/守恒数字**——实例已回收，第三方无法复核。
- **不要说"多验证者 BFT 已完全证明"**——2026-12-18 devnet run [`50310480047`](https://github.com/Goinbit/Meritium/actions/runs/50310480047) 用 3 个独立验证者以 3-of-3 跨 3 次 epoch 边界并观察到全部 3 个 proposer/voter；run [`50326851428`](https://github.com/Goinbit/Meritium/actions/runs/50326851428) 用链上 `ValidatorRegistry` 让边界集合从 3 增到 4（第 4 个注册但离线）再经 `requestExit()`/`exitsAtEpoch` 缩回 3；run [`50439433958`](https://github.com/Goinbit/Meritium/actions/runs/50439433958)（`23fc22b`）执行 `slash()` 后边界块 447 缩为 2 成员（被 slash 的 node-3 与 spare 均被过滤），并证明停/启 3 成员集合中的在线成员时链先停（434）后恢复（438），以及被过滤 node-3 离线时 2 成员继续出块（558 → 574）。run [`50738228491`](https://github.com/Goinbit/Meritium/actions/runs/50738228491)（`77d0f12`，`node_count=4`）在 4 等额验证者集合中停掉 1 个活跃投票成员后，剩余 3/4 权益仍 >2/3，链继续出块 486 → 501，随后 `slash()` 过滤到 3 成员（边界块 575），被过滤节点离线时 3 个活跃成员继续出块 688 → 703，块 435/527/625/740 排放精确。但这仍是单机 loopback、64 块加速 epoch、crash-stop 故障（不是网络分区）、未同时失去 >1 个活跃成员、未证明跨 epoch 落后节点自动追块（重启后停在旧块），也不是主网/公开测试网，没有多机/物理密钥隔离或第三方审计。
- **不要把 devnet 的 335 块或 1005 MTC 当成主网数据**——它是 chain id 20260402 的本地测试链。
- **不要说"Agent 注册读取未验证"**——devnet 真链 E2E run [`50247631641`](https://github.com/Goinbit/Meritium/actions/runs/50247631641) 已证明部署真实 `AgentRegistry`、`registerAgent`、经 `0x0101` 读出合约存储值（tier=1 / reputation=500）、写声誉 750 后立刻读到 750、并跨 `devnet.sh down/up` 重启保留；0x1004 与过渡分支已删。但**不要把它说成主网已验证**：只有单验证者 devnet、临时 Agent id/测试密钥（公开 Anvil key #2）、未做多验证者切换、未上公网主网、未审计；gas 已重定价（4700/2600），协议 manifest 已同步 devnet 20260402 并移除 0x1004。
- **不要说"epoch 边界已完全验证"**——fallback 和注册表两条读取路径都跑过，3/4 验证者 devnet 跨过多次边界，并在 run [`50326851428`](https://github.com/Goinbit/Meritium/actions/runs/50326851428)、[`50439433958`](https://github.com/Goinbit/Meritium/actions/runs/50439433958) 与 [`50738228491`](https://github.com/Goinbit/Meritium/actions/runs/50738228491) 演示了注册表驱动的 3 → 4 → 5 → 4 → 3 → 2 成员切换（离线 spare + `requestExit()` + `slash()` 过滤）以及 4 验证者中停 1 个活跃成员的 crash-stop 容错与离线恢复；但没有网络分区容错、没有同时失去 >1 个活跃成员、没有跨 epoch 落后节点自动追块、没有 50,000 块公开测试网/主网边界、没有多机部署或第三方审计。

## 已知未清理的工作区脏状态

这些不是本轮改动，也没有进入任何证据：

- `monad-fork/monad`：`third_party/yellowpaper` 子模块指针脏，根目录与 `third_party/` 下各有一个 `.DS_Store`。
- `monad-fork/monad-bft`：`monad-execution` 子模块有未提交改动
  （`system_sender.hpp` / `execute_system_transaction_test.cpp`；同样的改动已作为
  `74e1b4f` 提交在 `monad-fork/monad`），以及一个 `.DS_Store`。
  两个 CI 工作流都用指向 `../monad` 的符号链接覆盖这个目录，所以红绿与它无关；
  checkout 的 post-step 会打印 `expected submodule path 'monad-execution' not to be a symbolic link`
  的 warning，但步骤仍成功。
- 清理前先确认这些改动是不是你自己的；不要直接 `git checkout .`。
