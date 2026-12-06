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

本仓库在 2026-12-06 转为公开。为了不让"公开"被误读为"已上线",把边界一次说清:

| 项 | 状态 |
|----|------|
| 公网主网 | **没有**。chain id 888 的 genesis、合约、部署脚本已就绪,但没有对外提供 RPC。 |
| 测试网 | **已退役**。2026-04 的测试网实例被回收,链上历史数据与快照均不可再取;文中所有块高/余额/守恒数字**无法由第三方复核**。 |
| 第三方安全审计 | **未做**。内部多角色审计已完成,外部审计尚未签约。 |
| 代码 | **可用**。可编译、可跑测试、可本地起 devnet。x86-64 + AVX2 是硬要求(`keccak_impl.S`),Apple Silicon 无法运行。 |
| 主网剩余阻塞 | 见 [`deploy/MAINNET_BLOCKERS.md`](deploy/MAINNET_BLOCKERS.md),每条都附复现命令。 |

今天能做的事:

```bash
./deploy/scripts/check-mainnet-blockers.sh   # 主网阻塞项自检(含跨语言常量一致性)
./deploy/scripts/protocol-check.sh           # protocol manifest / 合约 / 权限
cd contracts && forge test                   # Solidity 测试
```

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
