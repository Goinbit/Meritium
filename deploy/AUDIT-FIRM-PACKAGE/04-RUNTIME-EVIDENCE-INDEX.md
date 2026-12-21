# Runtime Evidence Index — what an auditor can reproduce

**目的:** 给审计公司一份「运行证据清单」。每条声明都对应一个 GitHub Actions
run id 或一条任何人可执行的命令;不能复核的数字不列在此。审计方无需信任仓库
作者,只需按命令重跑或下载 artifact。

**最后更新:** 2026-12-21

---

## 1. 环境

所有运行证据来自 GitHub Actions `ubuntu-24.04`(原生 x86-64 + AVX2),因为
C++ 执行引擎的 `keccak_impl.S` 要求 AVX2,Apple Silicon 不能编译/运行。
工作流按 commit SHA checkout 两个子模块:

```bash
gh run list -R Goinbit/Meritium --workflow build-evidence.yml --limit 5
gh run list -R Goinbit/Meritium --workflow devnet-smoke.yml   --limit 10
gh run view  <id> -R Goinbit/Meritium --log
gh run download <id> -R Goinbit/Meritium -n devnet-smoke-logs
```

源码锚点见 [`docs/STATUS.md`](../../docs/STATUS.md)(父仓库 HEAD 以
`git rev-parse HEAD` 为准);`monad-fork/monad` 在 `meritium/main`,
`monad-fork/monad-bft` 在 `meritium/chain-id-888-rust`,两者的 commit 由
父仓库 gitlink 固定并在每个 run 的 checkout 日志中可见。

## 2. 构建证据

| Run | 覆盖 | 结论 |
|---|---|---|
| [`48295088926`](https://github.com/Goinbit/Meritium/actions/runs/48295088926) | 4 个 job:`monad` release + M-09 选择器门、C++ 6 个测试二进制、`monad-node`/`monad-rpc` 集成构建、chain/precompile 镜像 crate | 4/4 success。唯一真正编译节点二进制的 CI 路径 |
| [`48279604770`](https://github.com/Goinbit/Meritium/actions/runs/48279604770) | 同一组 job,在 C4 接线 commit `e888f63` 上 | 4/4 success |
| [`47249584006`](https://github.com/Goinbit/Meritium/actions/runs/47249584006) | M-09 修复后的 C++ 单测(`test_agent_precompile` / `test_agent_sync` / `test_call_trace` / `test_db` / `monad_executor_test` / `test_statesync`)与 67 个 Rust 镜像测试 | success |
| [`50095575630`](https://github.com/Goinbit/Meritium/actions/runs/50095575630) | M-13 方案 D 初始实现(`94139ea`):monad release + selector gate、monad-bft Rust + integrated node、mirror crate、C++ execution tests | 4/4 全绿,`test_agent_precompile` 38/38 |
| [`50257964636`](https://github.com/Goinbit/Meritium/actions/runs/50257964636) | M-13 方案 D 删除 0x1004/过渡分支并修 `State` 账户预热(`000ccf9` / monad `cc5aa5b`):monad release + selector gate、monad-bft Rust + integrated node、mirror crate、C++ execution tests | 4/4 全绿,`test_agent_precompile` 38/38 含新回归测试 `StateBackedReadOfUndeployedRegistryDoesNotAbort` |
| [`50262296105`](https://github.com/Goinbit/Meritium/actions/runs/50262296105) | M-13 gas 重定价 + 协议 manifest 同步复验(`2c5e6d6` / monad `ba43936`):monad release + selector gate、monad-bft Rust + integrated node、mirror crate、C++ execution tests | 4/4 全绿,`test_agent_precompile` 38/38 含 `GasConstantsMatchRust`;chain/precompile mirror crate 67/67 |

>  macOS 本地不能替代这些 job:Linux-only 的 `mpscbuf` / `monoio` / `monad-dataplane`,以及 AVX2 汇编。

## 3. 链上运行证据

| Run | 覆盖 | 关键输出 |
|---|---|---|
| [`47619359865`](https://github.com/Goinbit/Meritium/actions/runs/47619359865) | 首次成功出块 | 44 块,`132 MTC = 3 × 44` |
| [`48283749210`](https://github.com/Goinbit/Meritium/actions/runs/48283749210) | C4 接线后重跑 | 47 块,`141 MTC = 3 × 47` |
| [`48295003630`](https://github.com/Goinbit/Meritium/actions/runs/48295003630) | 三次 epoch 边界(devnet 专属 chain id 20260402 + 64 块 override) | 边界块 63/127/191,3 次验证者集读取,块高 195 时 `585 = 3 × 195`,3/3 进程存活 |
| [`48464997128`](https://github.com/Goinbit/Meritium/actions/runs/48464997128) | 真部署 `ValidatorRegistry`,注册 33 字节 secp 公钥的验证者,带注册表地址重启节点,跨边界 | 边界块 319 `valset sourced from C4 oracle (option B)`、`valset_len=1`;块高 335 时 `1005 = 3 × 335` |
| [`48837588926`](https://github.com/Goinbit/Meritium/actions/runs/48837588926) | 上述全部 + `0x0101` EVM 端到端 | 六个真实选择器经 RPC 返回精确零字;M-09 假选择器 `execution reverted`;其余步骤仍全绿 |
| [`48907748916`](https://github.com/Goinbit/Meritium/actions/runs/48907748916) | 上述全部 + 0x1004 注册写入→读取往返 | 注册后 `verifyAgent` / `isRegistered` / `getAgentTier` 均为 `0x01`,未注册对照仍为零字;同一运行排放 `588 = 3×196`、注册表边界 `1005 = 3×335` |
| [`48913647594`](https://github.com/Goinbit/Meritium/actions/runs/48913647594) | 上述全部 + 重启后持久化 | 注册表步骤重启节点/引擎后再次查询,三项仍为 `0x01`,证明 `warm_from_triedb` 恢复了已持久化的 AgentStateTable(历史静态 0x1004 路径;已由下条取代) |
| [`50247631641`](https://github.com/Goinbit/Meritium/actions/runs/50247631641) | M-13 方案 D 真链 E2E(`e864cfa`,21m27s 全绿) | Anvil key #2 nonce 0 部署真实 `AgentRegistry` 到 `0x663F…6602`;`registerAgent` 500 MTC Tier1;`0x0101` 读存储返回 tier=1 / reputation=500 / `verifyAgent=true` / 未注册零字;`setReputationWriter` + `setReputation(750)` 后立即读到 750(13 断言);`devnet.sh down/up` 重启后仍为 tier 1 / 750 |
| [`50255917568`](https://github.com/Goinbit/Meritium/actions/runs/50255917568) | M-13 方案 D 删除 0x1004/过渡分支后的最终 devnet 复验(`5af585e` / monad `c71f5f3`,全绿) | 空态 `0x0101` 六选择器零字 + M-09 假选择器 revert;三次 epoch 边界;真实 `ValidatorRegistry`;`AgentRegistry` 部署/`registerAgent`/读存储/写 750/`devnet.sh down/up` 重启保留(tier 1 / reputation 750) |
| [`50262301164`](https://github.com/Goinbit/Meritium/actions/runs/50262301164) | M-13 gas/manifest 后最终 devnet 复验(`2c5e6d6`,全绿) | 空态六选择器零字 + M-09 假选择器 revert;三次 epoch 边界;真实 `ValidatorRegistry`;`AgentRegistry` 部署/`registerAgent`/读存储/写 750/重启保留;13 项 `0x0101` 断言在注册后/写 750 后/重启后各跑一遍 |
| [`50310480047`](https://github.com/Goinbit/Meritium/actions/runs/50310480047) | 2026-12-18 3 验证者 devnet(`b7da177`,全绿,单+多验证者各一步) | `devnet-multi.sh` 起 3 个独立验证者(各自 BLS+secp 密钥、签名 name record、triedb/ledger/socket、C++ 引擎;3-of-3 阈值)。块 49 `147 MTC = 3 × 49`,5s 内 36→49;块 195 时 3 次边界读取(63/127/191)每节点日志各含全部 3 secp + 3 BLS 公钥、`fallback_len=3`、`received validator set data`,每节点看到 3/3 验证者的 proposal/vote 作者,`585 MTC = 3 × 195`,3 节点进程对 + RPC 存活。单验证者半程仍全绿 |
| [`50326851428`](https://github.com/Goinbit/Meritium/actions/runs/50326851428) | 2026-12-18 注册表驱动成员变更(`b599638`,全绿,26m22s) | 在 3 验证者 devnet 部署 `ValidatorRegistry(64, deployer)` 到 `0x8464135c8F25Da09e49BC8782676a84730C318bC`,用公开 Anvil keys #1..#4 注册 3 在线节点 + 1 离线 spare(各 5000 MTC,4 笔 `register` 回执成功);三节点 `node.toml` 带 `validator_registry_address` 并重启保留链数据。边界块 255(epoch 5)三节点都安装 `valset_len=4`,triedb 读取含全部 4 secp+4 BLS 公钥;3 在线 stake 15000 > 4 成员阈值 13334,链继续出块,spare 从未 propose/vote。`requestExit()` 后 `exitsAtEpoch=6`,边界块 319(epoch 6)三节点安装 `valset_len=3`,spare `03c71816…0ea0cea3` 消失。块 332 仍 `996 MTC = 3 × 332`(Agent 各 197.208,Fund 9.96),5s 内 325→332,3 节点进程对 + RPC 存活 |
| [`50439433958`](https://github.com/Goinbit/Meritium/actions/runs/50439433958) | 2026-12-19 注册表 `slash()` 过滤 + 停启/离线恢复(`23fc22b`,全绿,34m26s) | 边界块 319(epoch 6)安装 4 成员,`requestExit()`/`exitsAtEpoch=7` 后块 383(epoch 7)缩回 3 成员;等待 `epoch_start_delay=32` 激活后块 431 排放精确 `1293 = 3 × 431`。停在线成员 node-3 后链停在 434(3-of-3 需 3 票),重启同一链数据后恢复 434 → 438。从 `slashManager` 对 node-3 operator 调 `slash(..., 1 wei, ...)`(tx `0x376bd313…f51ee9`),回读 `stake=4999999999999999999999 < MIN_STAKE`、`exitsAtEpoch=8`、`totalSlashed=1`;边界块 447(epoch 8)三节点安装 2 成员集合(仅 node-1/node-2),node-3 与 spare 均不在 triedb 读取中,边界块 511/575 仍为 2 成员集合。块 496 排放精确 `1488 = 3 × 496`;被过滤 node-3 离线期间剩余 2 成员继续出块 558 → 574,重启 node-3 后块 617 排放 `1851 = 3 × 617`,全部 3 节点进程对 + RPC 存活。仍是单机 loopback 64 块加速 devnet;未在 >2/3 法定人数内对曾投票在线成员做故障注入/分区 |
| [`50738228491`](https://github.com/Goinbit/Meritium/actions/runs/50738228491) | 2026-12-21 4 验证者活跃成员 crash-stop + 注册表 `slash()` 过滤(`77d0f12`,全绿,30m03s,`node_count=4`) | 4 个在线等额验证者(Anvil keys #1..#4,p2p 8000/9000/10000/11000)+ 离线 spare 操作者 #5(p2p 12000),各 5000 MTC。registry 等到 early-epoch 窗口部署(块 261 部署 tx,5 笔 register 到块 290,全部在边界 319 前)。边界块 319(epoch 6)四节点安装 5 成员;`requestExit()`/`exitsAtEpoch=7` 后块 383(epoch 7)安装 4 成员,块 447/511 重复;等 `epoch_start_delay=32` 激活(块 421)后块 435 排放精确 `1305 = 3 × 435`。确认 node-4 活跃投票(`own_log=55 vote(s); peer logs observing author=147/3`)后停掉 node-4,剩余 3/4 权益 = 15000 > 2/3 × 20000,链继续出块 486 → 501;重启同链数据后块 527 `1581 = 3 × 527`。`slash(node-4 operator 0x15d34A…6A65, 1 wei)`(tx `0xe049ca9d…a31f6b`,`stake=4999999999999999999999`、`exitsAtEpoch=10`、`totalSlashed=1`);边界块 575(epoch 10)仅活跃成员 node-1..3 安装 3 成员集合(node-4 与 spare 不在 triedb 读取中,块 639/703 重复);等激活(块 612)后块 625 `1875 = 3 × 625`。停掉被过滤 node-4,3 个活跃成员继续出块 688 → 703;重启 node-4 后块 740 `2220 = 3 × 740`,全部 4 个节点进程对 + RPC 存活。**限制**:crash-stop 不是网络分区;重启后的 node-4 日志停在块 436(跨 epoch 自动追块未证明);未同时失去 >1 个活跃成员;单机 loopback 64 块加速 devnet |

完整原始输出与失败分析:

- [`docs/evidence/2026-12-06-devnet-boot.md`](../../docs/evidence/2026-12-06-devnet-boot.md)
- [`docs/evidence/2026-12-09-c4-wiring.md`](../../docs/evidence/2026-12-09-c4-wiring.md)
- [`docs/evidence/2026-12-10-epoch-boundary.md`](../../docs/evidence/2026-12-10-epoch-boundary.md)
- [`docs/evidence/2026-12-11-agent-precompile.md`](../../docs/evidence/2026-12-11-agent-precompile.md)
- [`docs/evidence/2026-12-12-agent-registration-e2e.md`](../../docs/evidence/2026-12-12-agent-registration-e2e.md)
- [`docs/evidence/2026-12-17-m13-option-d-precompile-reads-registry.md`](../../docs/evidence/2026-12-17-m13-option-d-precompile-reads-registry.md)
- [`docs/evidence/2026-12-17-m13b-reputation-write-through.md`](../../docs/evidence/2026-12-17-m13b-reputation-write-through.md)
- [`docs/evidence/2026-12-18-m06-multi-validator-devnet.md`](../../docs/evidence/2026-12-18-m06-multi-validator-devnet.md)
- [`docs/evidence/2026-12-18-m06-registry-membership-change.md`](../../docs/evidence/2026-12-18-m06-registry-membership-change.md)
- [`docs/evidence/2026-12-19-m06-registry-slash-restart-recovery.md`](../../docs/evidence/2026-12-19-m06-registry-slash-restart-recovery.md)
- [`docs/evidence/2026-12-21-m06-four-validator-active-voter.md`](../../docs/evidence/2026-12-21-m06-four-validator-active-voter.md)

## 4. 本地零构建门禁

一条命令跑完全部本地检查(缺工具链会显式 SKIP,不会静默通过):

```bash
./deploy/scripts/verify-all.sh            # 16 步全绿(offline gates + Rust + Solidity)
./deploy/scripts/verify-all.sh --quick    # 只跑 offline gates(6 PASS / 0 FAIL / 1 SKIP)
```

单独执行也可以在仓库根目录逐个跑:

```bash
./deploy/scripts/check-mainnet-blockers.sh            # 72 PASS / 0 FAIL
./deploy/scripts/check-reward-schedule-consistency.sh # 23 checks / 0 problems
./deploy/scripts/check-devnet-chain-config.sh         # 27 PASS / 0 FAIL
./deploy/scripts/check-no-keystores.sh                # PASS(path + JSON shape)
./deploy/scripts/sync-b1-mirror.sh                    # 12 files / 0 drift
./deploy/scripts/validate-protocol-manifest.sh        # 跨语言地址/选择器绑定
./deploy/scripts/check-key-isolation-readiness.sh     # 本地 4 PASS / 2 WARN;远端未验证
./deploy/scripts/check-agent-registry-layout.sh       # 11 PASS / 0 FAIL(需 forge)
cd contracts && forge test                            # 388 passed / 0 failed
cd chain/meritium-node && cargo test --lib --tests     # 121 passed / 0 failed
cd monad-fork/monad-bft && cargo test -p monad-system-calls --lib  # 24 passed / 0 failed
```

这些门禁覆盖:主网/测试网 `epoch_length` 无 `1_000_000` workaround、系统发送者
fail-closed、无生产私钥入库、六处链 id 一致、C4 的 33 字节 secp 公钥解码、
奖励方程在 Rust/C++/测试三份副本中一致、B1 镜像与子模块字节一致。

## 5. 审计方需要知道的能力边界

以下事项**没有**运行证据,不要把它们当成已验证事实:

1. **公网主网**不存在(chain id 888 只有 genesis/脚本);2026-04 测试网已退役,其块高/余额不可复核。
2. **多验证者 BFT 仅在单机 devnet 验证到 3-of-3、注册表成员切换与 slash/停启恢复范围**: run [`50310480047`](https://github.com/Goinbit/Meritium/actions/runs/50310480047) 用 3 个独立验证者(独立密钥/name record/triedb/C++ 引擎)跨 3 次 64 块边界并观察到 3/3 proposer/voter;run [`50326851428`](https://github.com/Goinbit/Meritium/actions/runs/50326851428) 部署真实 `ValidatorRegistry` 注册 3 在线 + 1 离线 spare,边界块 255 三节点安装 4 成员集合(3 在线仍满足 15000 > 13334 阈值,链继续出块),`requestExit()`/`exitsAtEpoch=6` 后边界块 319 三节点缩回 3 成员,块 332 时 `996 MTC = 3 × 332`;run [`50439433958`](https://github.com/Goinbit/Meritium/actions/runs/50439433958)(`23fc22b`)执行 `slash(node-3 operator, 1 wei, ...)`(回读 `stake=4999999999999999999999`、`exitsAtEpoch=8`、`totalSlashed=1`),边界块 447 三节点安装 2 成员集合(被 slash 的 node-3 与 spare 均被过滤),边界 511/575 仍为 2 成员;停/启 3 成员集合成员 node-3 时链在 434 停住、重启同一链数据后恢复到 438(等待 `epoch_start_delay=32` 激活后);被过滤 node-3 离线时剩余 2 成员继续出块 558 → 574;块 431/496/617 排放精确(`1293 = 3×431`、`1488 = 3×496`、`1851 = 3×617`)。但仍是同机 loopback、64 块加速 epoch、3–4 个在线验证者:run [`50738228491`](https://github.com/Goinbit/Meritium/actions/runs/50738228491)(`77d0f12`,`node_count=4`,30m03s 全绿)在 4 个等额验证者中停掉 1 个活跃投票成员后剩余 3/4 权益仍 >2/3,链继续出块 486 → 501,`slash()` 后边界块 575 缩为 3 成员,块 435/527/625/740 排放精确(`1305 = 3×435`、`1581 = 3×527`、`1875 = 3×625`、`2220 = 3×740`),被过滤节点离线时 3 个活跃成员继续出块 688 → 703;但停节点是 crash-stop 不是网络分区,未证明同时失去 >1 个活跃成员、跨 epoch 落后节点自动追块(重启后的 node-4 停在块 436)、50,000 块公开测试网/主网、多机/物理密钥隔离或第三方审计。
3. **M-13 方案 D 已在单验证者 devnet 真链验证**(run `50247631641`;删除 0x1004/过渡分支后复验 `50262301164` + Build Evidence `50262296105`):`0x0101` 预编译直读 `AgentRegistry` 存储(`StateAgentStorageReader` 先 `account_exists`,未部署返回零字),0x1004 系统交易与过渡分支已删(`monad 0df5e68`/`c71f5f3`, `monad-bft 139801fa`)。gas 已重定价为 4700/2600(`monad ba43936` + `chain/precompile/gas.rs`),协议 manifest 已切 devnet 20260402 并移除 0x1004(`2c5e6d6`)。但未在公网主网、多验证者或审计过的环境复现。
4. **`slash()` 过滤与 `exitsAtEpoch` 退出过滤已在单机 devnet 观测到**（run [`50326851428`](https://github.com/Goinbit/Meritium/actions/runs/50326851428) 4→3、run [`50439433958`](https://github.com/Goinbit/Meritium/actions/runs/50439433958) 3→2、run [`50738228491`](https://github.com/Goinbit/Meritium/actions/runs/50738228491) 4→3），但 `slash()` 是 `slashManager` 直接调用（stake 减 1 wei 低于 `MIN_STAKE`），不是恶意/等效罚没检测、不是公开网络；4 验证者 run 的故障注入是 crash-stop 而非网络分区，也未证明同时失去 >1 个活跃成员或跨 epoch 落后节点自动追块。
5. **H-02 物理隔离**未验证:远端检查需要显式 `TARGET_HOSTS`,硬件/KMS 分离未做。
6. **第三方审计尚未签约**;本包是自查 + 可复现证据,不是外部审计结论。

## 6. 建议审计方优先复核的路径

1. `chain/meritium-node/src/validator_registry.rs`——裸 Solidity storage 解码 slot/offset/动态 bytes/位打包,以及 `Send + Sync` marker 的放置理由。
2. `monad-fork/monad-bft/monad-node/src/meritium_valset.rs` + `monad-triedb-utils/src/lib.rs::read_valset_at_block`——oracle → FFI → `validators.toml` 三级回退,空集/零质押过滤,以及 mainnet fail-closed。
3. `monad-fork/monad/category/execution/monad/validate_monad_block.cpp`——每块 3 MTC 相等校验、99:1 协议费、多笔 reward 累计上限。
4. `monad-fork/monad/category/execution/ethereum/precompiles_agent.{hpp,cpp}`——六个函数/选择器、ABI 编解码、直读 `AgentRegistry` 存储的槽/偏移/打包字节解码(方案 D);以及 `category/execution/monad/monad_precompiles.cpp` 的 `State &` 拦截与 gas 计费。`execute_system_transaction.cpp` / `validate_system_transaction.cpp` 已删除 0x1004 解析与白名单。
5. `monad-fork/monad-bft/monad-system-calls/src/lib.rs`——系统交易 expected-list 的 reward/audit/verification 位置一致性(逐位比较,顺序错即失 quorum);0x1004 生产者已删除。
6. `deploy/scripts/devnet-agent-registry.sh` + `deploy/config/devnet/agent-registry-deployer.key`(公开 Anvil key #2) + `.github/workflows/devnet-smoke.yml`——真链部署/注册/读取/重启断言及冻结地址推导(`0x663F…6602`, nonce 0 from Anvil key #2)。
7. `deploy/scripts/devnet.sh` / `devnet-multi.sh` / `devnet-registry.sh` / `devnet-agent-precompile.sh`——证据脚本本身是否可能在错误情况下报绿。
