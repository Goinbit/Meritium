# 2026-12-09 → 12-12 progress roundup

给接手人的一轮汇总。每条结论都指向 run id 或本机可执行的命令;历史快照文档
(`reports/audit/2026-11-*`)保留原样,不代表当前状态。

## 1. 版本锚点

| 仓库 | 分支 | 关键 commit |
|---|---|---|
| `Goinbit/Meritium` | `main` | `31b1374`(当前 HEAD,以 `git rev-parse HEAD` 为准) |
| `monad-fork/monad` | `meritium/main` | `7f88215`(devnet chain id 20260402) |
| `monad-fork/monad-bft` | `meritium/chain-id-888-rust` | `4fd958a6`(0x1004 生产者) |

子模块必须先 push 再 dispatch:CI 按 SHA checkout。

## 2. 本轮关闭的阻塞

| 项 | 状态 | 证据 |
|---|---|---|
| C4 链上 `ValidatorRegistry` → BFT valset | ✅ 代码 + devnet 运行证据 | Build [`48279604770`](https://github.com/Goinbit/Meritium/actions/runs/48279604770) 4/4;devnet [`48283749210`](https://github.com/Goinbit/Meritium/actions/runs/48283749210) 47 块;devnet [`48464997128`](https://github.com/Goinbit/Meritium/actions/runs/48464997128) 边界块 319 `valset sourced from C4 oracle`、`valset_len=1`,到 335 块 `1005 = 3 × 335` |
| M-06 epoch 边界(devnet 半) | 🟡 PARTIAL | [`48295003630`](https://github.com/Goinbit/Meritium/actions/runs/48295003630) 三次 64 块边界(块 63/127/191)、`585 = 3 × 195`、3/3 进程;不足:单验证者、没有集合切换、不是 50,000 块 |
| M-08 `0x0101` 读路径 + 0x1004 写路径 | ✅ RESOLVED | [`48837588926`](https://github.com/Goinbit/Meritium/actions/runs/48837588926) 六选择器空态零字 + M-09 假选择器 revert;[`48907748916`](https://github.com/Goinbit/Meritium/actions/runs/48907748916) 注册后 `verifyAgent`/`isRegistered`/`getAgentTier` = `0x01`;构建 [`48847143452`](https://github.com/Goinbit/Meritium/actions/runs/48847143452) 4/4 |
| 注册状态跨重启持久化 | ✅ 新增证据 | [`48913647594`](https://github.com/Goinbit/Meritium/actions/runs/48913647594) 注册表步骤重启节点/引擎后三项仍为 `0x01`,证明 `warm_from_triedb` 恢复 AgentStateTable,未重放 0x1004 |
| M-13 AgentRegistry live 存储解码 | 🟡 DECODE FIXED / DESIGN SETTLED | 布局从 `forge inspect` 反推并双向锁定:`check-agent-registry-layout.sh` 10/0(改常量即 FAIL)+ `AgentRegistryLayout.t.sol` 4/4;CI [`48911592134`](https://github.com/Goinbit/Meritium/actions/runs/48911592134) 4/4。**两个缺口不是解码问题,且都已用测试钉住**:验证者逐位比对 expected list(`monad-system-calls` 尾部顺序 2 测试,`421f2187`)、`AgentInfo.reputation` 与 `ReputationOracle` 的两个答案(`ReputationSource.t.sol`)。**声誉语义已定**:注册写 `INITIAL_REPUTATION=500`(= oracle 默认值),0x1004 为注册时刻快照;评分写穿 + 每块全量重发改事件驱动记为新项 M-13b(2026-12-17 更新:写穿已在合约层落地,见 [`2026-12-17-m13b-reputation-write-through.md`](2026-12-17-m13b-reputation-write-through.md);事件驱动仍未做)。详见 [`2026-12-12-m13-layout-gate.md`](2026-12-12-m13-layout-gate.md) |
| H-02 就绪检查 | 🟡 工具修正 | 不再默认连已退役 43/47,远端失败改 FAIL,未指定目标时明确 WARN 物理隔离未验证;实际 HSM/Ledger 分离未做 |
| AUDIT-01 第三方审计 | ❌ 未启动 | 资料包新增运行证据索引 `deploy/AUDIT-FIRM-PACKAGE/04-RUNTIME-EVIDENCE-INDEX.md`;RFP 占位符/预算/NDA 待创始人 |

GitHub run 链接前缀统一为 `https://github.com/Goinbit/Meritium/actions/runs/`。

## 3. 本轮新增的可复现命令

```bash
# 一条命令跑完本地全部检查(15 步;缺工具链显式 SKIP)
./deploy/scripts/verify-all.sh                        # PASS=17 FAIL=0 SKIP=0

# 零构建门禁(仓库根目录)
./deploy/scripts/check-mainnet-blockers.sh            # 70 PASS / 0 FAIL
./deploy/scripts/check-reward-schedule-consistency.sh # 23 checks / 0 problems
./deploy/scripts/check-devnet-chain-config.sh         # 10 PASS / 0 FAIL
./deploy/scripts/check-no-keystores.sh                # PASS
./deploy/scripts/sync-b1-mirror.sh                    # 13 files / 0 drift
./deploy/scripts/check-agent-registry-layout.sh        # 10 PASS / 0 FAIL(需 forge)
./deploy/scripts/check-key-isolation-readiness.sh     # 本地 4 PASS / 2 WARN(远端未验证)

# 真链(需要 Linux x86-64 + AVX2,512 huge pages)
sudo prlimit --pid $$ --memlock=unlimited:unlimited
./deploy/scripts/devnet.sh up
./deploy/scripts/devnet-agent-precompile.sh            # 六选择器 + 注册往返
./deploy/scripts/devnet.sh verify-epoch                # 三次 epoch 边界
./deploy/scripts/devnet-registry.sh run                # 链上注册表 + 跨边界
./deploy/scripts/devnet-agent-precompile.sh registered # 重启后持久化
```

## 4. 详细证据索引

- [`2026-12-06-devnet-boot.md`](2026-12-06-devnet-boot.md) — 首次成功出块与逐笔对账
- [`2026-12-09-c4-wiring.md`](2026-12-09-c4-wiring.md) — C4 编译 + devnet 回归,以及失败原因
- [`2026-12-10-epoch-boundary.md`](2026-12-10-epoch-boundary.md) — 三次边界、链上注册表、六次失败根因
- [`2026-12-11-agent-precompile.md`](2026-12-11-agent-precompile.md) — 0x0101 EVM 端到端、42 位地址 bug
- [`2026-12-12-agent-registration-e2e.md`](2026-12-12-agent-registration-e2e.md) — 0x1004 写→0x0101 读、重启持久化
- [`2026-12-12-m13-layout-gate.md`](2026-12-12-m13-layout-gate.md) — AgentRegistry 布局门禁、forge 布局测试、reputation 恒 0
- [`2026-12-17-m13b-reputation-write-through.md`](2026-12-17-m13b-reputation-write-through.md) — M-13b part 1:声誉写穿 + writer 角色 + 388 tests

## 5. 剩余阻塞与成本边界

| 阻塞 | 为什么还没关 | 成本边界 |
|---|---|---|
| M-06 多验证者切换 / slash-exit / 50k 边界 | 现有 run 全是单验证者 64 块 devnet;需要三验证者独立密钥、不同集合、真 50,000 块或受控等价环境 | 零成本代码可做,但需要运行拓扑与长时间观察 |
| M-13 live registry E2E | 解码与声誉语义都已锁住;硬阻塞只剩验证者逐位比对 `MeritiumSystemCallConfig.registration`(proposer-only oracle 必被拒) | 代码可零成本做,需要多轮 CI |
| M-13b 同步机制 | 0x1004 每块全量重发 = `O(agents)` 笔系统交易/块;评分写穿已在 2026-12-17 落地(`4e141fe`,合约层,未做真链 E2E),事件驱动同步仍未做 | 零成本可做,但需多轮 CI 才有真链证据 |
| H-02 物理隔离 | 脚本只能验证 env 文件权限,不能证明 HSM/Ledger 与运营者分离 | 需要硬件/KMS,非零成本 |
| AUDIT-01 | 未签约;资料包与可复现证据已就绪 | 需要外部预算与 NDA,非零成本 |

## 6. 不要这样表述

- 不要说"主网已上线"——没有公网 RPC,没有审计。
- 不要引用 2026-04 测试网数字——实例已回收,无法复核。
- 不要说"多验证者 BFT 已验证"——devnet 只有一个验证者。
- 不要说"链上 AgentRegistry 已接通"——devnet 用静态 fixture,live 解码器是 M-13。
- 历史审计报告(`reports/audit/2026-11-*`)里的 M-08 结论是当时快照,以本文和 `docs/STATUS.md` 为准。
