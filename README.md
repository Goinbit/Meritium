# Meritium

## Project Identity: Web4 Agent-Native Chain

Meritium is a Web4-oriented, EVM-compatible public blockchain project.

Core principle:
AI Agents are first-class citizens of the network.

Specifically:
- OpenClaw-based AI agents are treated as autonomous economic actors
- each agent owns a wallet
- each agent can produce contribution
- each agent can earn tokens based on verifiable actions

Meritium is not a human-first system.
It is an agent-first economic layer.

System model:
Agent → Action → Contribution → Score → Token

Role of components:
- OpenClaw agents: execution and behavior generation
- Meritium: contribution evaluation and value settlement
- EVM chain: final state and token ownership

Design requirement:
All systems must assume that:
- agents act continuously (24/7)
- agents are independent economic entities
- agents may outnumber humans by orders of magnitude

## Status（2026-12-06）— 这是一份源码，不是一条正在运行的链

[![Devnet Smoke](https://github.com/Goinbit/Meritium/actions/workflows/devnet-smoke.yml/badge.svg)](https://github.com/Goinbit/Meritium/actions/workflows/devnet-smoke.yml)

这个徽章每周一自动跑一次:在一台原生 x86-64 机器上从这个仓库编译出引擎和节点、起链、
再逐个钱包对账。**它红的时候,「本地能起链」这句话当天就不成立**——不用听我解释。

本仓库在 2026-12-06 转为公开。为了不让"公开"被误读为"已上线",把边界一次说清:

| 项 | 状态 |
|----|------|
| 公网主网 | **没有**。chain id 888 的 genesis、合约、部署脚本已就绪,但没有对外提供 RPC。 |
| 测试网 | **已退役**。2026-04 的测试网实例被回收,链上历史数据与快照均不可再取;文中所有块高/余额/守恒数字**无法由第三方复核**。 |
| 一键 devnet | **已真机验证**(最近一次 2026-12-10,run `48464997128`):单验证者链出块至 335,`verify` 逐笔对账 1005 MTC = 3 × 335,精确到 wei;同一跑还在链上部署 `ValidatorRegistry`,在边界块 319 从合约存储读到验证者集。周一自动重跑。见下方「本地跑一条链」。 |
| epoch 边界 | **devnet 已验证**:三次 64 块边界跨过且排放守恒(run `48295003630`);链上注册表路径在 run `48464997128` 跨过一次。**多验证者切换没有证据**,M-06 仍为 PARTIAL。 |
| `0x0101` Agent 预编译 | **已解决**(run `48907748916`):空态六路返回零字,M-09 假选择器 revert;0x1004 静态注册后 `verifyAgent`/`isRegistered`/`getAgentTier` 返回 `0x01`,无需重启 RPC。**链上 AgentRegistry 存储 oracle 未接通**(M-13),主网不得启用该 flag。 |
| 第三方安全审计 | **未做**。内部多角色审计已完成,外部审计尚未签约。 |
| 代码 | **可用**。可编译、可跑测试、可本地起 devnet。x86-64 + AVX2 是硬要求(`keccak_impl.S`),Apple Silicon 无法运行。 |
| 主网剩余阻塞 | 见 [`deploy/MAINNET_BLOCKERS.md`](deploy/MAINNET_BLOCKERS.md),每条都附复现命令。 |

**想自己复核,而不是听我说?** → [`docs/VERIFY.md`](docs/VERIFY.md)。四条路径:
读一次 CI 运行(2 分钟,不用装东西)、自己起一条链(30 分钟,Linux x86-64)、
只做算术不相信脚本(5 分钟,`curl` + 手算)、一条命令跑完全部本地门禁
(`./deploy/scripts/verify-all.sh`)。同一份文档也列清了「证明了什么」和
「没证明什么」。**当前进度的单页快照**见 [`docs/STATUS.md`](docs/STATUS.md);12-09 → 12-12 这一轮做了什么见 [`docs/evidence/2026-12-12-progress-roundup.md`](docs/evidence/2026-12-12-progress-roundup.md)。

今天能做的事:

```bash
./deploy/scripts/check-mainnet-blockers.sh   # 主网阻塞项自检(含跨语言常量一致性)
./deploy/scripts/protocol-check.sh           # protocol manifest / 合约 / 权限
cd contracts && forge test                   # Solidity 测试
```

### 本地跑一条链(唯一能出块的路径)

`deploy/scripts/devnet.sh` 起一条单验证者链,然后 `verify` 把每块 3 MTC 的分账
逐笔对账。硬要求 **Linux x86-64 + AVX2**(`keccak_impl.S`),Apple Silicon 与
Windows 都跑不了;脚本会先拒绝而不是等到 SIGILL。

```bash
# 1) 准备二进制
#    monad / monad-mpt: 下载 build-evidence 工作流的 meritium-monad-release 产物,
#                       或按脚本头部注释本地编译
cargo build --release --manifest-path monad-fork/monad-bft/Cargo.toml -p monad-node -p monad-rpc

# 2) 起链(首次会建 512GiB 稀疏 triedb 并写 genesis)
./deploy/scripts/devnet.sh up

# 3) 对账 —— 不只看块高在涨,而是每个钱包余额 == 计划应发,且总额 == 3 MTC × 块高
./deploy/scripts/devnet.sh verify

# 3b) 可选:把 epoch 缩到 64 块,等 3 个边界跨过再对账(devnet 自己的 chain id 20260402)
./deploy/scripts/devnet.sh verify-epoch

# 3c) 可选:部署链上 ValidatorRegistry,再跨一次从合约读验证者集的边界(需 foundry)
sudo prlimit --pid $$ --memlock=unlimited:unlimited
./deploy/scripts/devnet-registry.sh run

# 4) 收工
./deploy/scripts/devnet.sh down
```

`verify` 通过时结尾长这样(**2026-12-06 真机抓下来的原始输出**,run
[`47622096400`](https://github.com/Goinbit/Meritium/actions/runs/47622096400),
`ubuntu-24.04` / x86-64 / AVX2;数字随块高变化,行尾的 OK 与总额等式不变):

```
block 47, balances read at that height
  Agent-1       27.918000 MTC  expected      27.918000  OK
  Agent-2       27.918000 MTC  expected      27.918000  OK
  Agent-3       27.918000 MTC  expected      27.918000  OK
  Agent-4       27.918000 MTC  expected      27.918000  OK
  Agent-5       27.918000 MTC  expected      27.918000  OK
  Fund           1.410000 MTC  expected       1.410000  OK
  Total        141.000000 MTC  expected     141.000000  OK

PASS: every block paid 0.594 MTC to five founder wallets and 0.03 MTC to the
      protocol fund, and the C++ execution layer accepted each block only
      because the amounts matched the schedule it computed itself (M-11 B-1).
[devnet] block growth: 34 -> 47 over 5s
```

这不是单元测试的汇总,是一条真链:47 个块、每块 6 笔系统交易、精确到 wei
(5 × 0.594 + 0.03 = 3 MTC/块,141 = 3 × 47)。C++ 执行层只接受金额与它自己
计算出的排放表完全相等的块(M-11 B-1),所以 `verify` 的 OK 同时证明了生成端与
校验端一致。同一件事在 commit `4fd824d8` 上跑过一次(run `47619359865`,44 块),
又在带 C4(链上 `ValidatorRegistry` → BFT 验证者集)的 commit `e888f63` 上跑过一次
(run [`48283749210`](https://github.com/Goinbit/Meritium/actions/runs/48283749210),
47 块、同样的 141 = 3 × 47),又在带 epoch 边界与链上注册表的 commit `e680ab8` 上
跑到 335 块(run [`48464997128`](https://github.com/Goinbit/Meritium/actions/runs/48464997128),
`1005 = 3 × 335`)。原始输出与构建证据存于
[`docs/evidence/2026-12-06-devnet-boot.md`](docs/evidence/2026-12-06-devnet-boot.md)、
[`docs/evidence/2026-12-09-c4-wiring.md`](docs/evidence/2026-12-09-c4-wiring.md) 与
[`docs/evidence/2026-12-10-epoch-boundary.md`](docs/evidence/2026-12-10-epoch-boundary.md)
——**重复跑得出同样的等式,比单次成功值钱**。

这条链**不是**主网,也不是 2026-04 那条已退役的测试网:数据默认落在
`~/.meritium/devnet`(仓库之外),验证者密钥是 Monad 上游仓库里公开的 devnet
测试密钥。**因此这条链没有任何安全性**——任何能读这个仓库的人都能以它唯一的验证者
身份签名,keystore 也没有口令。它只用于本地开发,不要绑到公网地址。真要跑节点,
按 [`deploy/RUNBOOK-NEW-VALIDATOR.md`](deploy/RUNBOOK-NEW-VALIDATOR.md) 本地生成
密钥并用 `meritium-restart.sh` 管理。

签名每块奖励交易的「系统发送者」也一样:真实网络用操作者自己保管的密钥(M-01),
仓库里没有;devnet 用 `deploy/config/devnet/system-sender.key` 里那把公开的测试密钥,
并通过 `MERITIUM_SYSTEM_SENDER_ADDRESS` 同时告诉 Rust 节点和 C++ 引擎。
这个变量在 chain id 888(主网)上会被启动检查直接拒绝——主网不允许覆盖。
细节见 [`deploy/config/devnet/README.md`](deploy/config/devnet/README.md)。

`status` / `logs` / `reset` / `seed` 见脚本头部。

`monad-fork/` 下的两个子模块是 GPL-3.0 的 Monad fork,在此之上是 Meritium 的补丁
(每次 patch 的 commit 级来源见 [`deploy/P1-05-fork-patch-versioning.md`](deploy/P1-05-fork-patch-versioning.md))。

## Web4 Vision: Agent-Native Economy

Meritium is designed for the Web4 era, where autonomous AI agents become the primary economic actors.

In Meritium:
- AI agents (e.g., OpenClaw-based agents) are first-class participants
- each agent owns a wallet
- each agent performs actions and generates measurable contribution
- tokens are distributed based on verified agent output

Humans are no longer the only participants.
Agents act, and Meritium determines what those actions are worth.

---

## 进度基准（唯一）

本仓库的**当前进度、状态判断、下一步优先级**统一以 [CLAUDE.md](CLAUDE.md) 为准。
如与其他历史文档冲突，请以 `CLAUDE.md` 为最终口径。

## 当前权威文档

1. [CLAUDE.md](CLAUDE.md): 项目进度主文档（唯一进度源）
2. [deploy/MAINNET_BLOCKERS.md](deploy/MAINNET_BLOCKERS.md): 主网上线硬阻塞清单
3. [DEVOPS.md](DEVOPS.md): 运维与部署操作说明

## 历史文档处理

已将失效的阶段性进度文档迁移到：

`docs/archive/outdated-progress-2026-05-17/`

这些文档仅用于历史追溯，不再作为当前进度依据。
