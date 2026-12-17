# Meritium 当前进度快照（2026-12-10）

这份文档是**给下一个人接手用的状态**，不是设计稿。每一行结论都挂着一个 run id
或一条任何人都能执行的命令；无法复核的数字不写在这里。历史细节在
[`docs/evidence/`](evidence/)，12-09 → 12-12 这一轮的整轮汇总在
[`evidence/2026-12-12-progress-roundup.md`](evidence/2026-12-12-progress-roundup.md)，
逐项主网差距在 [`deploy/MAINNET_BLOCKERS.md`](../deploy/MAINNET_BLOCKERS.md)。

## 一句话

一个单验证者 devnet 能在原生 x86-64 Linux 上从源码编译、出块、逐笔对账；
epoch 边界在真链上跨过了，且验证者集既从 `validators.toml` 兜底、也从**真实部署的
链上 `ValidatorRegistry`** 读到过。**公网主网不存在，第三方审计没做，
多验证者切换没有证据。**

## 版本锚点

| 仓库 | 分支 | commit |
|---|---|---|
| `Goinbit/Meritium`（父仓库） | `main` | 以 `git rev-parse HEAD` 为准（本文件自身提交会不断推进 HEAD） |
| `monad-fork/monad` | `meritium/main` | `7f88215`（C++ devnet chain id = 20260402） |
| `monad-fork/monad-bft` | `meritium/chain-id-888-rust` | `652a02ba`（devnet override 解析测试） |

子模块**必须先 push 再 dispatch 工作流**：CI 按 SHA checkout，父仓库指针指向未推送的
commit 只会得到红跑。

## 已验证的结论

| 结论 | 证据 |
|---|---|
| `monad-node` / `monad-rpc` 二进制能编译（不只是纯 Rust crate） | Build Evidence [`48295088926`](https://github.com/Goinbit/Meritium/actions/runs/48295088926)，4/4 绿，其中 `monad-bft Rust crates + integrated node build` 真构建二进制 |
| 链能出块，且每块 6 笔系统交易严格按 5 × 0.594 + 0.03 = 3 MTC 分账 | Devnet Smoke [`48295003630`](https://github.com/Goinbit/Meritium/actions/runs/48295003630)，`verify` 逐笔到 wei |
| 多笔 reward 被 C++ 接受，是因为它们的金额与其自己算出的排放表**相等**（M-11 B-1），不是因为没校验 | `validate_monad_block_test` 的 20 个用例 × 11 个 revision；详见 [`docs/VERIFY.md`](VERIFY.md) |
| epoch 边界能在真链上执行并跨过 3 次 | 同一 run 的 `verify-epoch`：边界块 63/127/191，3 次 validator-set 读取，块高 195 时 `585 MTC = 3 × 195`，3/3 进程存活。该次集合来自 `validators.toml` 兜底 |
| C4 的 `ValidatorRegistry` → BFT 验证者集路径在真链上跑通 | Devnet Smoke [`48464997128`](https://github.com/Goinbit/Meritium/actions/runs/48464997128)：部署 `0x8464135c8F25Da09e49BC8782676a84730C318bC`、注册 33 字节 secp 公钥的验证者、带地址重启节点，边界块 319 日志 `valset sourced from C4 oracle (option B)`、`valset_len=1`，到块 335 仍 `1005 MTC = 3 × 335` |
| `0x0101` Agent 预编译 + 注册写入 | **RESOLVED** — run [`48907748916`](https://github.com/Goinbit/Meritium/actions/runs/48907748916):六个真实选择器在空态返回零字;devnet 的 0x1004 静态注册使 `verifyAgent`/`isRegistered`/`getAgentTier` 返回 `0x01`,未注册对照仍为零字,M-09 假选择器 revert。run [`48913647594`](https://github.com/Goinbit/Meritium/actions/runs/48913647594) 进一步证明节点重启后三项仍为 `0x01`(`warm_from_triedb` 持久化)。证据:[`docs/evidence/2026-12-12-agent-registration-e2e.md`](evidence/2026-12-12-agent-registration-e2e.md) |
| devnet 的 chain id / epoch override 不会漂移 | `check-devnet-chain-config.sh` 比对 C++、Rust、`devnet.sh`、TOML 四处，并校验 TOML 字段集等于 `MonadChainConfig`；Rust 测试 `cargo test -p monad-chain-config --test devnet_override` 用真实反序列化器解析该文件 |
| 本地门禁全绿 | `./deploy/scripts/verify-all.sh` 一条命令跑完 17 步全绿（offline gates + Rust 125 tests + monad-system-calls 29 tests + Solidity 388 tests + 布局门禁）；单跑：`check-mainnet-blockers.sh` 70/0、`check-devnet-chain-config.sh` 10/0、`check-reward-schedule-consistency.sh` 23/0、B1 镜像 13 文件 0 漂移 |

复现入口（全部命令都在仓库根目录）：

```bash
./deploy/scripts/check-mainnet-blockers.sh
./deploy/scripts/check-reward-schedule-consistency.sh
./deploy/scripts/check-devnet-chain-config.sh
./deploy/scripts/check-no-keystores.sh
./deploy/scripts/sync-b1-mirror.sh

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
| M-06 epoch 边界 | 🟡 PARTIAL | 只有单验证者 devnet；未覆盖集合切换、slash/exit 过滤、50,000 块公开测试网边界、多验证者轮换。按 [`M06-epoch-boundary-validation-runbook.md`](../deploy/mainnet/M06-epoch-boundary-validation-runbook.md) 补 |
| M-08 `0x0101` E2E | ✅ RESOLVED（2026-12-12，run `48907748916`）— 0x1004 生产者落地，注册 Agent 可读；静态 fixture |
| M-13 AgentRegistry live 存储 oracle | 🟡 方案 D 已实施、C++ CI 绿(2026-12-17, [`50095575630`](https://github.com/Goinbit/Meritium/actions/runs/50095575630) 四 job 全绿,`test_agent_precompile` 38/38)/ WRITE-THROUGH DONE / LIVE E2E PENDING — `0x0101` 改为从 `State::get_storage` 直读 `AgentRegistry`(槽 1/2、`base+1` 钱包|tier、`base+2` 声誉、`base+4` registeredAt|isActive),`precompiles.cpp` 移除 0x0101、`monad_precompiles.cpp` 带 `State &` 拦截;`AGENT_REGISTRY_ADDRESS=0x663F3ad617193148711d28f5334eE4Ed07016602`(创世冻结,Anvil key #2 nonce 0);未部署字节码时保留 `AgentStateTable` 过渡分支;见 [`2026-12-17-m13-option-d-precompile-reads-registry.md`](evidence/2026-12-17-m13-option-d-precompile-reads-registry.md)。布局门禁 `check-agent-registry-layout.sh` 10/0 + `AgentRegistryLayout.t.sol` 4/4;声誉语义已定:注册写 `INITIAL_REPUTATION=500`(= oracle 默认值),`0x1004` 为注册时刻快照,`ReputationSource.t.sol` 8/8 钉住 t0 一致 + 写穿 + 未授权 revert;M-13b part 1(2026-12-17,`4e141fe`):`ReputationOracle` 三条写路径回写 `AgentRegistry.setReputation`(owner 授权 writer 角色,不受 pause 影响),部署脚本全部授权,`check-mainnet-blockers.sh` 70/0,CI [`49950272086`](https://github.com/Goinbit/Meritium/actions/runs/49950272086)。剩余硬阻塞是验证者侧同源读取(`monad-system-calls` 尾部顺序测试 `421f2187` 钉住其后果)+ M-13b part 2 事件驱动 `0x1004` 同步;主网保持 `registrations_enabled=false`;证据 [`2026-12-17-m13b-reputation-write-through.md`](evidence/2026-12-17-m13b-reputation-write-through.md) |
| M-01 密钥 | ✅ | 历史里的密钥已清除；devnet 只用公开 Anvil 测试密钥 |
| M-02 VRF | ✅ | schnorrkel 已替换 placeholder |
| M-10 `monad-node` 编译 | ✅ | run 48279604770 / 48295088926 |
| H-02 密钥离机 | ❌ | 生产密钥仍在同一台机器上；操作手册与轮换流程未闭环。2026-12-11 修正就绪检查：不再默认连已退役的 43/47 主机，远端失败改判 FAIL，未指定 `TARGET_HOSTS` 时明确 WARN「物理隔离未验证」。物理 HSM/Ledger 分离仍需硬件 |
| 第三方安全审计 | ❌ 未签约;内部多角色审计不等于外部审计。资料包已就绪,含 [`04-RUNTIME-EVIDENCE-INDEX.md`](../deploy/AUDIT-FIRM-PACKAGE/04-RUNTIME-EVIDENCE-INDEX.md);RFP 占位符/预算/NDA 仍待创始人决定 |
| 公网主网 | ❌ | 没有对外的 RPC；chain id 888 的 genesis/脚本只算"就绪" |

## 不要这样表述

- **不要说"主网已上线"**——没有公网 RPC，也没有审计。
- **不要引用 2026-04 测试网的块高/余额/守恒数字**——实例已回收，第三方无法复核。
- **不要说"多验证者 BFT 已被证明"**——devnet 只有一个验证者，运行证据里的集合只有一条。
- **不要把 devnet 的 335 块或 1005 MTC 当成主网数据**——它是 chain id 20260402 的本地测试链。
- **不要说"Agent 注册读取未验证"**——devnet 的静态 0x1004 注册与 0x0101 读取已在真链往返证明;但**不要把它说成链上 `AgentRegistry.sol` 已接通**:方案 D 的 C++ 代码已把 `0x0101` 改为直读 `AgentRegistry` 存储并由 Build Evidence [`50095575630`](https://github.com/Goinbit/Meritium/actions/runs/50095575630) 验证编译+38 项单测;但真链尚未部署 `AgentRegistry`、尚未跑 `registerAgent → 0x0101` 的 E2E,验证者侧 0x1004 系统交易路径仍未删除,过渡回退分支仍在,所以还不能说 `0x0101` 在真链上读到了实时声誉分。
- **不要说"epoch 边界已完全验证"**——只有 fallback 和注册表两条读取路径各跑过，没有集合切换。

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
