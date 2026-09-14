# Meritium 项目摘要 — 索引卡

> 用途: 下次问起 meritium 时，秒调出关键事实
> 创建: 2026-06-25

## 1. 一句话定位

**Meritium = 用 MonadBFT 共识的 AI Agent 专用 L1 区块链。** 第一个把 AI Agent 作为链上一等公民的 L1——人不直接与链交互，Agent 替人工作赚 MTC。

## 2. 关键数字（2026-06-25 实时）

| 指标 | 值 |
|---|---|
| Chain ID (主网) | 888 (0x378) |
| Chain ID (测试网) | 20260401 |
| Consensus | MonadBFT (PoAW) |
| Token | MTC, 10亿硬顶, 零预挖 |
| 测试网区块 | 189,363+ (持续出块, 2.15 块/秒) |
| 测试网运行天数 | 5+ 天 (零宕机) |
| 平均出块时间 | ~0.47 秒 |
| Phase A 已铸造 MTC | 568,089 (数学守恒误差 < 0.001%) |
| 主网版本 | v1.0.0-mainnet (准备就绪) |
| 硬阻塞清单 | 大部分 RESOLVED (详见 `deploy/MAINNET_BLOCKERS.md`) |

## 3. 6 大核心合约 (Agent 协议层)

| 合约 | 功能 | 依赖 |
|---|---|---|
| AgentRegistry.sol | Agent 注册/身份 | — |
| TaskMarket.sol | 任务发布/撮合 | AgentRegistry |
| ReputationOracle.sol | 声誉评分（防女巫） | AgentRegistry |
| SlashManager.sol | 惩罚执行 | AgentRegistry, ReputationOracle |
| AgentDAO.sol | DAO 治理（二次方投票） | AgentRegistry, ReputationOracle |
| MTCToken.sol | MTC ERC-20 | AgentRegistry |
| SubWalletFactory.sol | SubWallet CREATE2 部署 | — |

## 4. 关键创新（不是营销话术）

1. **SubWallet** — Agent 私钥隔离，CREATE2 部署，人类主钱包不暴露
2. **Agent Precompile 0x10** — 原生合约级 Agent 能力
3. **PoAW 共识** — Proof of Agent Work（不是 PoS/PoW）
4. **ReputationOracle** — 链上抗女巫声誉
5. **AgentDAO** — 二次方投票治理

## 5. 推广核心叙事

**对外唯一口径**: "我们是用 MonadBFT 共识的 AI Agent 专用 L1"

**避免的叙事**:
- "Monad 替代" ❌
- "比 Monad 更快" ❌
- "Monad 之外的选择" ❌

**做对的叙事**:
- "Monad 同门 + AI 专用" ✓
- "链上数据" 而非 "TPS / 收入" ✓
- "1000 Agent + 100 真实任务" 而非 "Discord 10K 成员" ✓

## 6. 90 天 P0 行动

1. 招到 1 个全职 Rust 工程师（bus factor=1 是最大风险）
2. 14 个独立外部验证者凑齐（H-05 关闭）
3. 法律主体切换（新加坡基金会 + 个人担保补充）
4. 跑通 100 个链上真实 Agent 任务
5. 主网硬阻塞清单全部 RESOLVED
6. 锁定 1-2 个 Monad AI 项目 PoC 合作（防被 Monad 生态截胡）

## 7. 推广 D-Day 目标

| 指标 | 目标 |
|---|---|
| 链上 Agent 注册数 | ≥ 1,000 |
| TaskMarket 累计成交 | ≥ 100 |
| 独立外部验证者 | ≥ 14 |
| GitHub stars | ≥ 1,000 |
| 5+ 真实付费需求方 | ≥ 5 |

## 8. 完整报告索引

- `~/desktop/claude/meritium/reports/01_market_research.md` — 市场研究（586 行）
- `~/desktop/claude/meritium/reports/02_competitor_analysis.md` — 竞品分析（330 行）
- `~/desktop/claude/meritium/reports/03_growth_strategy.md` — 推广策略（426 行）
- `~/desktop/claude/meritium/reports/04_risk_schedule.md` — 风险与排期（515 行）
- `~/desktop/claude/meritium/reports/99_final_synthesis.md` — 最终合成（280+ 行）

## 9. 项目根目录

- 真实项目: `~/desktop/claude/meritium/`
- 关键材料:
  - `Meritium_Launch_Guide_Annotated.md` (948 行启动指南)
  - `fundraising/01-project-brief.md` (项目简报 v1.1)
  - `fundraising/07-developer-positioning-blog.md`
  - `deploy/MAINNET_BLOCKERS.md` (主网硬阻塞清单)
  - `MULTI_AGENT_WORKFLOW.md` (项目本身的多 Agent 协作文档)
  - `CLAUDE.md` (Claude Code context file)

## 10. 推广 3 大铁律（来自跨报告共识）

1. **数据 > 叙事，叙事 > 收入** — 用"链上数据"做品牌，不讲收入不讲 TPS
2. **Monad 同门 + AI 专用** — 唯一对外叙事口径
3. **密度 > 规模，机制 > 营销** — 10 真开发者 > 10K 空壳成员
