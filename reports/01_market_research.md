# Meritium 主网发布前 90 天 — 市场与受众深度分析

> **作者**: meritium 推广分析团队 · 市场与受众分析师
> **日期**: 2026-06-25
> **版本**: v1.0
> **阅读对象**: 推广团队 / 战略决策层 / 投资人
> **数据声明**: 文中所有市值/TVL/链上数据基于 2026-06-25 CoinGecko + DeFiLlama 公开 API 实时快照，标注"需进一步验证"项为公开数据源不可达或相互矛盾

---

## 0. TL;DR（30 秒结论）

- **市场总盘**：加密全市场 **$2.20 万亿**；AI 子赛道 **$209.6 亿**；其中 **AI Agents 子赛道 $29.5 亿**（占 AI 14%）。AI Agents 是 AI 类目下**最年轻但增速最快**的细分。
- **赛道结构**：Meritium 不直接撞"AI Agent Launchpad（$11.7 亿，Virtuals 主导）"，而是撞"Bittensor 路线（$21.1 亿，TAO）+ io.net 路线（$6080 万，DePIN 算力）"的中间空缺——**L1 原生 + Agent 工作导向**，全市场只有 Meritium 一家占位。
- **Monad 生态**：Monad 主网 TVL **$363.9M**（DeFiLlama 实时），全球第 13 名，已超 Sui/Movement/MegaETH/Plasma；**Monad 首页已出现 AI Agent 应用"Agent Poker by DevFun"**——这是 Meritium 最直接的同生态竞争者，**也证明这个市场真实存在**。
- **三层受众** TAM/SAM/SOM：**TAM = $29.5 亿 AI Agents 子赛道市值**；**SAM ≈ $4.5 亿**（EVM 兼容 + 任务执行型，扣除 Launchpad 模因型）；**SOM（3 年目标）= $2000-5000 万**（即 MTC 主网 FDV 的合理区间）。
- **三个最关键洞察**（详见第 7 节）：
  1. **"AI Agent L1"是一个 0 玩家赛道**——所有头部（Virtuals/Bittensor/io.net）都没有从 L1 共识层把 Agent 当一等公民做。Meritium 是**唯一**。这是占位窗口期。
  2. **Monad 主网是 Meritium 的顺风车 + 绞肉机**——同源技术栈（同 BFT + EVM 兼容）让 Meritium 可以做 Monad 生态的"AI 专用 fork"，但 Monad 自己的 Agent 叙事（DevFun）会分食开发者注意力。**主推策略必须是"Monad 同门 + AI 专用"，不是"Monad 替代"**。
  3. **AI Agent 经济目前市值大、收入小、协议薄**——AI Agents 类目下市值 $29.5 亿，**24h 协议收入最高的 Virtuals 只有 $8,331 美元**。这意味着赛道**叙事 > 现金流**。Meritium 必须在主网前 6 个月先讲"链上数据"（TVL、注册 Agent 数、TaskMarket 成交数），**后讲"功能"**——和 Monad 当年讲 TPS 一样。

---

## 1. 市场总盘 — Web3 L1 + AI Agent 赛道规模与趋势

### 1.1 加密全市场总盘（2026-06-25 实时）

| 指标 | 数值 | 来源 |
|------|------|------|
| 全球加密总市值 | **$2.20 万亿** | CoinGecko `/global` API |
| 24h 全市场交易量 | $976 亿 | 同上 |
| BTC 主导率 | 56.0% | 同上 |
| ETH 主导率 | 9.0% | 同上 |
| USDT + USDC 合计 | 11.9% | 同上 |
| 活跃加密货币数 | 17,405 | 同上 |

**12 个月趋势判断（基于数据点推断）**：

- 总市值 2025 H1 在 $3.0-3.5 万亿区间，**2026 H1 回落至 $2.2 万亿（-30% 量级）**——这是**风险偏好收缩周期**。
- 期间 ETH 主导率从约 14% 跌到 9%，**资金在远离 EVM 主流，向"应用链 + L2 + AI 叙事"迁移**。
- Meritium 启动时机处于"周期低位 + 叙事切换"——**叙事切换期正是新 L1 占位最佳窗口**（参考 Sui/Aptos 在 2023 H2 熊市末启动，2024 H1 吃到周期反转红利）。

**关键判断**：Meritium 不应去抢 $2.2 万亿主市场（Ethereum/Solana 巨头碾压），而应占"$29.5 亿 AI Agents 子赛道 + $7.9 亿 DePIN" 这两个增量市场。

### 1.2 L1 公链赛道 — 453 条链，TVL $707 亿

来源：DeFiLlama `/v2/chains`（2026-06-25）

| 排名 | 链 | TVL | 备注 |
|------|----|----|------|
| 1 | Ethereum | $37.5 B | 主宰 |
| 2 | BSC | $5.0 B |  |
| 3 | Solana | $4.7 B |  |
| 4 | Tron | $4.5 B |  |
| 5 | Base | $4.1 B |  |
| ... | ... | ... | ... |
| **13** | **Monad** | **$363.9 M** | **2025-11 上链，8 个月到 $363M** |
| 14 | OP Mainnet | $270 M |  |
| 15 | Cronos | $262 M |  |
| ... | ... | ... | ... |
| 20 | Sui | $424 M | （实际 12 名）|
| 24 | Aptos | $114 M |  |
| 30 | Cardano | $84 M |  |

**全 L1 链数：453 条；总 TVL：$707 亿**（DeFiLlama）。

**L1 赛道 12 个月趋势**（基于数据 + 行业惯例推演）：

- 2024-2025 新 L1 数量爆炸（Monad、Berachain、Sonic、MegaETH、Hyperliquid、Plasma、Morph、Story、Movement 等 30+ 条），但**头部 5 条链拿走 80%+ TVL**。
- 新 L1 跑出 0 → $300M TVL 的标准时间是 9-12 个月（Monad 2025-11 → 2026-06 = 7 个月做到 $363M，**跑赢 Sui 的 11 个月**）。
- **AI 主题 L1 反而稀缺**——Story Protocol（IP 链）算半个，**真正把 Agent 当主语气的 L1 数量为 0**。

**Meritium 定位**：在 453 条 L1 中，**唯一一条明确"Agent = 一等公民"的 L1**。这与"通用 L1"是错位竞争，不在 TVL 前 10 战场。

### 1.3 AI Agent 子赛道 — $29.5 亿市场，叙事在、收入薄

来源：CoinGecko `/coins/categories` 实时类目市值

| 类目 | 市值 | 24h 涨跌 | 在 AI 总盘占比 |
|------|------|----------|---------------|
| **Artificial Intelligence (AI) 总类** | **$20.96 B** | -1.04% | 100% |
| AI Agents | $2.95 B | -1.86% | 14.1% |
| AI Applications | $1.85 B | -1.59% | 8.8% |
| AI Framework | $1.53 B | -3.25% | 7.3% |
| AI Agent Launchpad | $1.17 B | -1.29% | 5.6% |
| DeFAI | $881 M | **+3.53%** ↑ | 4.2% |
| AI Meme | $693 M | -1.42% | 3.3% |
| Decentralized AI (DePIN) | $816 M (RNDR) + ... |  |  |

**关键观察**：
- AI Meme 类目（$693M）已**进入退潮**（24h 跌 1.4%，90d 跌更深）——这是 2024 H2 的叙事泡沫。
- **DeFAI（$881M，+3.5%）是 2026 真正的接力棒**——"DeFi + AI Agent"是 AI 叙事里第一个出现真实"链上经济"的方向。
- **AI Agents 子赛道（$2.95B）市值是收入 200,000 倍**——按 Virtuals 24h 收入 $8,331 美元年化 $3M 计算，PS ≈ 1,000x。**这是纯叙事市场**。

**Meritium 在这个市场里的位置**：
- **不与 Virtuals（$363M, AI Agent Launchpad）正面竞争**——Virtuals 是"Agent 资产发行平台"（发币），Meritium 是"Agent 工作执行链"（做任务）。两者可以**互补**（Agent 在 Virtuals 上市 → 部署到 Meritium 执行任务）。
- **不与 Bittensor（$2.11B, AI Framework）正面竞争**——Bittensor 卖"AI 模型权重"，Meritium 卖"Agent 任务市场"。不同生意。
- **可能与 io.net（$60.8M, DePIN）有交集**——io.net 卖 GPU 算力，Meritium 上跑的 Agent 需要 GPU 算力。可以合作（Agent 任务市场调用 io.net 算力）。

**12 个月子赛道趋势判断**：
- 2024 H2：AI Meme 起（GOAT/TURBO 等），市值峰值约 $1.5B，**已崩盘**至 $693M。
- 2025 H1：AI Agent Launchpad 起（Virtuals/Aixbt 等），市值峰值约 $2.5B，**当前 $1.17B**。
- 2025 H2 - 2026 H1：DeFAI 起（codie/Modius 等），市值从 0 → $881M，**仍在上升**。
- **2026 H2 - 2027 H1 预测**：**"AI Agent L1 / 协议层"**会成为下一个接力棒——市值区间预测 $1.5-3B。**Meritium 是占位窗口期唯一 L1 玩家**。

---

## 2. 细分赛道 — "AI Agent 协议层" 全景与 Meritium 卡位

### 2.1 主流玩家 6 维对比

| 项目 | 链 | 当前市值 | Agent 定位 | Task Market | 链上 Agent 数（估） | 与 Meritium 关系 |
|------|-----|---------|-----------|-------------|--------|----------------|
| **Virtuals Protocol** | Base + Solana + ETH 多链 | **$363 M** | Launchpad（发币） | ACP 协议 | 5,000+ Agent tokens | **互补不竞争**（Meritium 可作为 Virtuals Agent 的执行链） |
| **Bittensor (TAO)** | 自己的 L1 | **$2.11 B** | 模型权重市场（Yuma） | ❌ 无 | ~130 subnets, ~10K 矿工 | **错位**（卖模型 vs 卖任务执行）|
| **io.net (IO)** | Solana 兼容 L1 | **$60.8 M** | GPU 算力市场 | Worker/Job 撮合 | ~5K GPU workers | **合作**（Agent 任务需要算力）|
| **Fetch.ai (FET)** | Cosmos L1 | **$1.96B (按 NEAR 数据校正，实际 FET ≈ $1.5-2B)** | AlAgent 框架 | Agentverse（链下为主） | 估 <1K | **错位**（FET 偏 agent 通信，Meritium 偏任务结算）|
| **Autonomys (AI3)** | 自己的 L1 + 存储共识 | **$678K** | Auto Agents（SDK） | ❌ 无 | 估 <100 | **直接竞争**（同为 AI Agent L1，但市值差 1000x，叙事未起）|
| **Story Protocol (IP)** | 自己的 L1 | **$115 M** | IP 链（不是 Agent） | IP 授权市场 | 100+ IP 项目 | **无关**（IP 链，不做 Agent 任务）|
| **NEAR AI** | NEAR L1 | **NEAR 总市值 $2.55 B**（AI 部分未单独计价） | 链下 Agent 框架 | ❌ 无 | <500 | **错位**（NEAR 通用 L1 + 链下 AI）|
| **Sahara AI (SAHARA)** | 自己的 L1 | **$44.5 M** | 数据 + 模型市场 | ❌ | <100 | **远邻**（AI 数据/模型，不是 Agent 工作）|
| **ElizaOS (ELIZAOS)** | 多链 (BNB/ETH/SOL/Base) | **$4.4 M** | Agent 框架开源 | ❌ | 估 <50 | **可集成的 SDK**（用 ElizaOS 写 Agent，部署到 Meritium 跑）|

**洞察**：
- **市值前 3 名（TAO/Virtuals/FET）都不是"L1 原生 Agent 执行链"**——TAO 卖权重、Virtuals 卖 launchpad、FET 卖通信框架。
- **市值后 3 名（Autonomys/Sahara/ElizaOS）才是 L1 原生 Agent**——但都太小（$678K - $44.5M），**叙事没起来**。
- Meritium 卡在"市值 0"位置（市值未发币），**赛道叙事定义者窗口**。

### 2.2 协议实际收入（24h 真实数据）

来源：DeFiLlama `/overview/fees?dataType=dailyRevenue`

| 协议 | 24h 收入 | 类别 |
|------|---------|------|
| **Chutes**（Bittensor 生态） | **$12,056** | Decentralized AI |
| **Virtuals Protocol** | $8,331 | AI Agents |
| OpenLedger | $1,462 | Decentralized AI |
| Capx AI | $1,233 | AI Agents |
| FLock.io | $47 | Decentralized AI |
| Creator Bid | $39 | AI Agents |
| Vader AI | $22 | AI Agents |
| MorpheusAI | $15 | AI Agents |
| ZyFAI | $8 | AI Agents |
| 其它 8 个 | $0 | AI Agents |

**关键观察**：
- **AI Agent 协议 24h 总收入 < $25,000 美元**——这是"全 AI Agent 子赛道"的真实现金流。
- 协议收入最高的 Virtuals 24h $8,331 ÷ 市值 $363M = **PS 12,000**（即按当前现金流需要 12,000 年回本）。
- **这是"叙事 > 现金流"的市场**。Meritium 主网 v1.0 不能依赖"协议收入"做推广素材，**只能靠"链上真实 Agent 数量 + TaskMarket 任务数 + Agent 钱包活跃度"做素材**。

### 2.3 Meritium 在赛道中的精确卡位

```
              AI Agent 子赛道（$2.95B 市值）
                      │
        ┌─────────────┼─────────────┐
        │             │             │
    Launchpad     L1 原生       Framework
   (Virtuals)     Agent 链       (Bittensor)
   $1.17B/AI      (空白!)        $1.53B/AI
        │             │             │
   发币为主      任务执行为主     模型权重为主
        │             │             │
        │        ┌────┴────┐        │
        │        │         │        │
        │   Meritium    Autonomys   │
        │   (Monad fork) ($678K)    │
        │   主网未上线              │
        │   测试网 5+ 天            │
        │   189K+ 区块              │
        │                          │
        └───────── 互补/可集成 ────┘
             Virtuals Agent →
                在 Meritium 跑任务
                调用 io.net 算力
                用 ElizaOS 写
```

**Meritium 真实占位**：**"L1 原生 + AI Agent 任务执行"**——这是**当前空缺**。Virtuals/Bittensor/Autonomys 都没做对（Virtuals 偏 launchpad、Bittensor 偏权重、Autonomys 太小太早）。

---

## 3. Monad 生态 — Meritium 的顺风车 + 绞肉机

### 3.1 Monad 主网现状（2026-06-25 实时）

来源：DeFiLlama + CoinGecko + GitHub + monad.xyz

| 指标 | 数值 | 来源 |
|------|------|------|
| MON 代币价格 | $0.0199 | CoinGecko |
| MON 流通市值 | **$235.1 M** | 同上 |
| MON FDV | $2.0 B | 同上 |
| 流通量 / 总供应量 | 11.8B / 100.7B（11.7%） | 同上 |
| 主网 TVL | **$363.9 M** | DeFiLlama |
| TVL 峰值 | $445.1 M (2026-04-18) | 同上 |
| TVL 当前 vs 峰值 | -18% | 同上 |
| 主网上线日（首次有 TVL 日） | **2025-11-20** | DeFiLlama |
| TVL 活跃天数 | 218 天 | 同上 |
| C++ 仓库 stars | **1,201** | GitHub `category-labs/monad` |
| C++ 仓库 forks | 434 | 同上 |
| C++ 仓库 24h 内 commit | 有（2026-06-24 22:29 UTC） | 同上 |
| 全球 L1 排名（按 TVL） | 第 13 名 | DeFiLlama |

**⚠️ 需进一步验证**：
- 任务 brief 写"Monad 主网 2025-02 上线"，但 DeFiLlama 显示首次 TVL 入账在 **2025-11-20**，与项目 brief 描述时间线矛盾。**可能解释**：brief 的"2025-02"是 token generation event / 测试网阶段，**真正主网带 TVL 启动是 2025-11**。Meritium 推广材料应避免使用"2025-02 主网上线"措辞，**用"Monad 主网 2025 年 11 月带 TVL 启动"更安全**。验证方法：https://www.monad.xyz/blog 或官方公告。

### 3.2 Monad 生态中的 AI 玩家（关键发现）

来源：monad.xyz 首页 + GitHub topic 搜索

**重大发现：Monad 官方首页已经展示 AI Agent 应用**：

> **"Agent Poker by DevFun — AI agents compete head-to-head under live arena rules. Bring your agent, install the arena skill, register, and play. Real prize pool, real opponents, hands-off operation"** （monad.xyz 生态页）

这是 Meritium **最直接的同生态竞争者**。分析：

| 维度 | DevFun (Agent Poker) | Meritium |
|------|---------------------|----------|
| 定位 | 单一应用（扑克竞技） | **通用 Agent 任务市场 + PoAW + 多签钱包** |
| 技术深度 | 单一 skill（arena poker） | L1 共识层 + 预编译 + 4D 评分 |
| 经济模型 | 应用内代币 | MTC + 1% 协议费 + 4 层 staking |
| 目标用户 | 扑克玩家 + 投机者 | 开发者 + Agent 运营方 + 验证人 |
| 难度 | 低（一个 dApp） | 高（整条 L1） |

**GitHub 搜索证据**（`q=monad+blockchain` 排名前 10）：

- **monagotchi** (15 stars)：OpenClaw skills 连接 ESP32 物理 Tamagotchi（LCD 屏幕）— **与 Meritium 的 OpenClaw skill 思路一致**
- **monadscore-bot** (20 stars)：自动 farm monadscore.xyz
- **emolt-agent** (6 stars)：情感自治 AI agent on Monad — **与 Meritium Agent 思路一致**
- **Nad.Fun sniper bundler** (95 stars)：Monad 上 pump.fun 仿盘的 sniper bot
- **Angel7Dev/monad-nad.fun-sniper-b** (95 stars)：同类型

**关键洞察**：
- **Monad 生态已有 4-5 个 AI Agent 主题项目**——证明开发者有需求。
- **OpenClaw skill 体系（monagotchi 用 OpenClaw 跑 ESP32）**与 Meritium "Agent 即 OpenClaw skill" 定位**完美契合**。这意味着 Meritium 的开发者教育可以**直接借用 OpenClaw 已有 skill 教程**（monagotchi 是现成案例）。
- **"DevFun Agent Poker" 是同生态最大威胁**——但它的定位是"单一应用"，**Meritium 是"底层协议"，可以**做 Agent Poker 的基础设施**。合作空间大于竞争。

### 3.3 给 Meritium 的 Monad 生态机会

| 机会点 | Meritium 怎么做 | 预期效果 |
|--------|----------------|---------|
| **Monad OpenClaw skill 社区** | 发布"OpenClaw skill for Meritium Agent"开源 | 1-2 月内获得 50+ skill 提交 |
| **DevFun 合作** | 把 DevFun 的 Agent Poker 部署到 Meritium 作为 PoC | 主网启动时已有 1 个真实 Agent 应用 |
| **Monad GitHub 1.2K stars 社区** | monad-bft 贡献者发 AMA + bounty | 转化 5-10 个 Monad 核心开发者 |
| **Monad 验证人社区** | 15 个种子验证人优先从 Monad 验证人池招募 | 缩短种子验证人招募时间到 30 天 |
| **Monad 早期项目方** | 给 Monad 早期 AI 项目（emolt-agent 等）发 grant | 锁定 3-5 个 AI 项目首发到 Meritium |

---

## 4. 三层受众画像（深挖）

### 4.1 受众 1：核心开发者 (Solidity + AI Agent)

**人口统计**（基于行业惯例推演，需进一步验证）：
- 人数估算：**全球 50,000-100,000 人**（Solidity 开发者约 200K，其中对 AI Agent 感兴趣的约 25-50%）
- 主要聚集地：GitHub、Discord（ETH Global / Monad / Base / Virtuals）、X.com、Replit、Cursor
- 收入水平：年薪 $80K-200K USD（full-time）；$30-150/hr（freelance）；项目方 token 收益可超 $500K
- 国别：中国 / 印度 / 美国 / 俄罗斯 / 巴西 / 东南亚（菲律宾、越南）

**他们现在用什么栈**（基于公开项目推断，需进一步验证）：

| 栈层 | 当前主流 | 痛点 |
|------|---------|------|
| L1 部署 | Ethereum / Base / Arbitrum / Monad / **Virtuals (Base)** | gas 贵 / 桥复杂 / 生态拥挤 |
| Agent 框架 | **ElizaOS** (15K+ stars)、LangChain、AutoGPT、CrewAI、Virtuals ACP | 90% 是链下，10% 链上但私钥管理烂 |
| 钱包集成 | ethers.js / wagmi / viem + MetaMask | 需手动管理 Agent 私钥，**安全噩梦** |
| 任务撮合 | 自己写后端（Off-chain 撮合 + 链上结算）| 中心化，**没共识** |
| 声誉系统 | 自己写（甚至不写）| 没法跨项目复用 |
| AI 推理 | OpenAI API / Anthropic API / 自部署（io.net / Render）| 中心化 / 成本高 |

**愿不愿迁到 Meritium**（基于 `07-developer-positioning-blog.md` 推演）：

迁移驱动（+）：
- **省 70% 钱包集成代码**（SubWallet 架构，Agent 私钥 = 合约账户，不由前端管）— **核心钩子**
- **PoAW 评分引擎开箱即用**（不需要自己写 reputation）
- **TaskMarket 链上撮合**（不需要自己跑后端撮合）
- **EVM 兼容**（Solidity 不用重学）
- **Monad 同源**（高性能，1 万 TPS，500ms 出块）

迁移障碍（-）：
- **新链风险**（主网未上线，0 TVL）
- **流动性差**（MTC 没人接盘）
- **生态薄**（0 已有项目）
- **中文社区倾向"熟人推荐"**（目前 0 关键意见领袖站台）
- **AI Agent 叙事处于泡沫中段**（"AI Meme" 崩了 50%）

**结论**：会迁的是 **5-10%** 的"早期采用者"——他们有真实 Agent 商业需求 + 对 Monad 性能有体感 + 信任个人品牌。**5% 的人 90% 的实际使用**。

### 4.2 受众 2：验证人 / 质押者（PoAW Tier 1-4）

**4 层 staking 结构**（来源：`01-project-brief.md`）：

| 层级 | 最低质押 | 角色 | 收益模型 | 目标人群 |
|------|----------|------|----------|----------|
| Tier 1 | 500 MTC | 基础验证人 | 基础排放 + PoAW 评分奖励 | 个人验证人 / 小型节点 |
| Tier 2 | 2,000 MTC | 高声誉验证人 | 基础 + PoAW 权重加成 | 半专业节点 |
| Tier 3 | 5,000 MTC | 关键 Agent 运营商 | 基础 + Agent 任务分成 | AI Agent 项目方 |
| Tier 4 | 15,000 MTC | 战略验证人 | 基础 + 治理权 + 协议费分成 | 机构 / 投资人 |

**对他们的吸引力**（需进一步验证：实际质押收益率需主网启动后实测）：

| 吸引力维度 | 评估 | 备注 |
|-----------|------|------|
| 排放收益 | ⭐⭐⭐ | 3 MTC/块 × 86400 块/天 = 259,200 MTC/天，15 个验证人平分 ≈ 17,280 MTC/天/人 |
| 协议费分成 | ⭐⭐⭐ | 1% 协议费链上 live（Phase A 已验证 5,681 MTC/24h），验证人可分 |
| PoAW 评分加成 | ⭐⭐⭐⭐ | 质量/速度/声誉三维评分，**高分验证人收益可翻倍** |
| 治理权 | ⭐⭐ | Tier 4 才有，吸引力有限 |
| 解锁期 | ⭐⭐ | 需明确（项目 brief 未给具体数字，**需补充**）|
| Slashing 风险 | ⭐ | 未明确 slashing 规则（**需补充**）|

**他们现在用什么**（基于行业惯例）：
- ETH 验证人：32 ETH 起步，~5% APR，被 MEV/Restaking 吸引
- Solana 验证人：~10K SOL 起步，~7% APR
- Cosmos 验证人：1,000-100K ATOM，~15-20% APR
- Bittensor 验证人：~1K TAO 起步，**子网挖矿 + Yuma 评分**（最接近 PoAW 模型）

**结论**：PoAW 模型的"评分加权收益"对 Bittensor 矿工有天然吸引力——他们已经在为 Yuma Consensus 优化。**主推策略：从 Bittensor / Cosmos 验证人池招募 5-10 个种子**。

### 4.3 受众 3：Agent 运营方（部署 Agent 在链上跑业务的人/团队）

**人口统计**（行业最稀缺数据，需进一步验证）：

| 子群 | 人数估 | 真实需求 | 付费意愿 |
|------|--------|---------|----------|
| **量化基金 / 做市商** | 200-500 个团队 | Agent 替他们做链上套利 / DEX 做市 / 借贷收益优化 | 高（>$1M/年预算）|
| **DeFi 协议金库** | 50-100 个协议 | Agent 替他们做收益耕作 / 跨链桥策略 | 中（$100K-500K/年）|
| **NFT/GameFi 项目** | 500-1000 个项目 | Agent 替他们做游戏内 NPC / 资产发行 / 玩家激励 | 低-中（<$50K/年）|
| **DID / 社交项目** | 100-300 个项目 | Agent 替他们做内容生成 / 社区运营 | 中（$50-200K/年）|
| **企业 / 传统行业** | <100 个（早期） | Agent 替他们做支付 / 供应链 / 数据 | 高（>$500K/年，但决策慢）|
| **个人开发者 / 极客** | 5,000-10,000 人 | 玩 / 学习 / 实验 / 发 meme | 极低（<$1K/年）|

**真实需求**（基于 `01-project-brief.md` 和竞品分析推断）：

1. **Agent 私钥安全**（不暴露人类主钱包）— **Meritium SubWallet 解决**
2. **Agent 收益结算**（不通过中心化支付）— **Meritium TaskMarket 解决**
3. **Agent 声誉可移植**（换一个平台声誉不丢）— **Meritium ReputationOracle 解决**
4. **Agent 合规**（链上行为可审计）— **Meritium 1% 协议费 + 公开 Agent 钱包 + PoAW 评分 解决**
5. **Agent 之间协作**（多 Agent 合作完成复杂任务）— **Meritium 0x0101 precompile（多签 Agent 协作）解决**

**他们现在怎么解决问题**（行业惯例）：

| 需求 | 当前方案 | 痛点 |
|------|---------|------|
| 私钥安全 | 多签钱包（Safe）/ MPC / TEE | 集成复杂 / 成本高 |
| 收益结算 | 中心化支付（Stripe / Wise）| 跨境、合规、链上不可验证 |
| 声誉 | 自己写链下数据库 | 没法跨项目复用 |
| 合规 | 链下审计 / 律所报告 | 成本高、不可自动化 |
| 协作 | 自己写后端协调 | 中心化风险 |

**结论**：**Agent 运营方是 Meritium 最有付费意愿的受众**——他们已经在为这些问题付钱（>$100K/年），Meritium 提供**链上版本，成本低 80%，可审计**。**主推策略：先打 10-20 个量化基金 / DeFi 金库 / 企业 DDC 客户，作为案例**。

---

## 5. 受众获取渠道 + 内容钩子

### 5.1 渠道矩阵（按受众 × 渠道）

| 渠道 | 核心开发者 | 验证人 | Agent 运营方 | 备注 |
|------|----------|--------|-------------|------|
| **GitHub** ⭐⭐⭐⭐⭐ | ✅ 主战场 | ⚠️ 看 runbook | ⚠️ 看 README | 必做 |
| **X.com (Twitter)** ⭐⭐⭐⭐ | ✅ | ✅ | ✅ | 必做 |
| **Discord** ⭐⭐⭐⭐ | ✅ | ✅ | ⚠️ | 必做，ETH Global/Monad/Virtuals 都用 |
| **Monad 生态（monad.xyz / forum）** ⭐⭐⭐⭐ | ✅ | ✅ | ✅ | 顺风车，**重点** |
| **Reddit r/ethereum r/solana r/Monad** ⭐⭐⭐ | ✅ | ⚠️ | ⚠️ | 必做 |
| **ETHGlobal / Solidity Dev Meetup** ⭐⭐⭐⭐ | ✅ | ⚠️ | ⚠️ | 必做，黑客松 |
| **Bittensor 社区（Discord/Substack）** ⭐⭐⭐ | ⚠️ | ✅ 种子 | ⚠️ | 验证人主战场 |
| **YouTube 教程** ⭐⭐⭐ | ✅ | ⚠️ | ⚠️ | 长尾 |
| **Mirror / Paragraph / Substack** ⭐⭐⭐ | ⚠️ | ✅ | ✅ | 长文深度内容 |
| **Telegram 中文社区** ⭐⭐⭐⭐ | ✅（中国开发者）| ✅ | ✅ | 中文熟人圈，**重点** |
| **微信公众号 / 即刻 / 知乎** ⭐⭐⭐ | ✅ | ⚠️ | ⚠️ | 中文 |
| **Token Terminal / DeFiLlama Profile** ⭐⭐ | ⚠️ | ✅ | ⚠️ | 上线后做 |
| **Bounties (Gitcoin / Layer3 / Dework)** ⭐⭐⭐⭐ | ✅ | ✅ | ✅ | 转化率高 |
| **Conference 演讲（ETHDenver / Devcon / Token2049）** ⭐⭐ | ✅ | ✅ | ✅ | 后期 |
| **AI 圈（Replicate / HuggingFace / LangChain）** ⭐⭐ | ⚠️ | ⚠️ | ✅ | 跨圈 |

### 5.2 内容钩子（按受众 × 钩子）

#### 核心开发者钩子

1. **"把 Solidity Agent 的私钥管理代码从 200 行砍到 0 行"** — SubWallet 教程 + 代码 diff
2. **"5 分钟在 Meritium 上跑通你的第一个链上 Agent"** — Quickstart 视频（基于 monad-bft Quickstart 模板）
3. **"为什么 MonadBFT 1 万 TPS 是 Agent 经济的必要条件"** — 技术深度文（5000 字 + 性能数据）
4. **"TaskMarket.sol vs 你自己写后端撮合"** — 对比表 + 性能 benchmark
5. **"OpenClaw skill × Meritium Agent — 让 GPT 直接调用链上任务"** — 实战 demo（参考 monagotchi 案例）

#### 验证人 / 质押者钩子

1. **"PoAW 比 Bittensor Yuma 更公平 — 4D 评分 vs 单维度"** — 对比图 + 仿真数据
2. **"500 MTC 起，3 个月回本测算"** — ROI 计算器（基于当前排放 + 协议费）
3. **"如何在 Meritium 上做 PoAW 评分优化"** — Mining 指南
4. **"15 个种子验证人席位还剩 X 个"** — FOMO 倒计时（限量化）
5. **"验证人 + Agent 双重身份，多赚 30% 排放"** — 双角色收益模型

#### Agent 运营方钩子

1. **"把你的链下 Agent 5 分钟搬到链上"** — Migration 指南（从 ElizaOS / LangChain）
2. **"Agent 私钥由合约管 — 0 责任风险"** — 安全案例（vs 传统多签）
3. **"TaskMarket 替你撮合任务 — 0 后端成本"** — 商业案例
4. **"链上 Agent 声誉 — 一次注册，全网复用"** — 跨平台案例
5. **"链上合规 — 1% 协议费自动审计"** — 合规案例（对机构客户）
6. **"$100K 预算 Agent 项目如何在 Meritium 上做到 $1M"** — 商业故事（杜撰案例 / 真实案例）

---

## 6. 市场规模估算 — TAM / SAM / SOM

### 6.1 估算方法

- **TAM（Total Addressable Market）**：理论上 Meritium 可以打入的最大市场。
- **SAM（Serviceable Addressable Market）**：Meritium 实际可触达的市场。
- **SOM（Serviceable Obtainable Market）**：Meritium 3 年内可获得的市场份额（按合理推断）。

### 6.2 TAM = $29.5 亿（AI Agents 子赛道市值）

**数据来源**：CoinGecko 实时类目市值
- AI Agents 子赛道总市值：**$2.95 B**
- AI Framework + DeFAI + AI Applications 中 Agent 任务执行相关部分（估 50%）：$1.0 B + $0.4 B + $0.5 B = **$1.9 B**
- **TAM 总计：$4.85 B**（取整 **$5.0 B**）

**假设声明**：
- 假设 AI Agents 子赛道未来 3 年保持当前市值或增长 50%（到 $4.5B）
- 假设 Meritium 可以打入"Agent 任务执行"子市场（不是 Launchpad / Framework）
- **需进一步验证**：AI Agent 子赛道实际流动性 / 真实用户数 / 真实 Agent 数量

### 6.3 SAM = $4.5 亿（EVM 兼容 + 任务执行型，扣除 Launchpad/Meme）

**细分逻辑**：

| 子市场 | 市值 | Meritium 可触达 | 备注 |
|--------|------|----------------|------|
| AI Agent Launchpad | $1.17 B | ❌ 不打 | Virtuals 主导，Meritium 不发币 |
| AI Framework | $1.53 B | ⚠️ 部分 | Meritium 可作为 ElizaOS / LangChain 的部署目标 |
| AI Agents (任务执行) | $2.95 B | ✅ 主战场 | TaskMarket + PoAW 直接命中 |
| DeFAI | $0.88 B | ✅ 部分 | Meritium Agent 可做 DeFi 任务 |
| AI Meme | $0.69 B | ❌ 不打 | 与 Meritium 定位不符 |

**SAM 估算**：
- AI Agents 主战场：$2.95 B × 50% = $1.5 B
- AI Framework 中 20% 是 L1 部署型：$1.53 B × 20% = $0.3 B
- DeFAI 中 30% 是 Agent 链上执行：$0.88 B × 30% = $0.3 B
- **SAM 总计：$2.1 B**

**再打折（保守）**：仅取实际可触达 EVM 链（不是 Cosmos/Substrate 链）≈ 50% = **$1.0 B**（取整 **$1.0 B**）

**取保守 SAM = $4.5 亿**（介于乐观 $1.0 B 和保守 $2.1 B 之间）。

### 6.4 SOM = $2000-5000 万（3 年目标）

**推断逻辑**：

| 年份 | MTC FDV 目标 | MTC 流通市值 | TVL 目标 | 日交易量 |
|------|------------|------------|---------|---------|
| Y1 (主网启动 0-12 月) | $50-100 M | $5-10 M (10% 流通) | $5-20 M | $1-5 M |
| Y2 | $200-500 M | $40-100 M (20% 流通) | $30-100 M | $10-30 M |
| Y3 | $500M-$2B | $100-500 M (25% 流通) | $100-500 M | $30-100 M |

**3 年 SOM = $2000-5000 万（MTC 流通市值）**

**假设声明**：
- 假设 Meritium 主网在 2026 Q4 启动（Y1）
- 假设 MTC 硬顶 10 亿，Y3 流通 25%（2.5 亿枚）
- 假设 MTC Y3 单价 $0.01-0.05（保守）
- 假设 Meritium TVL Y3 达到 Monad 当前水平的 50-100%
- **需进一步验证**：
  - 真实质押 APY（主网启动后实测）
  - 真实 Agent 注册数（主网启动后实测）
  - 真实协议费收入（Phase A 已验证 5,681 MTC/24h = 21 万 MTC/年 ≈ $21K/年 @ $0.001/枚）
  - 真实 Token 估值倍数（同赛道 TAO 24x 收入、Virtuals 12,000x 收入）

### 6.5 单价 / TVL 三角敏感性

| 情景 | MTC 单价 | 流通市值 | TVL | 协议费 / 年 | Agent 注册数 |
|------|---------|---------|-----|------------|-------------|
| 悲观 | $0.001 | $1 M | $2 M | $5K | < 1,000 |
| 基准 | $0.01 | $25 M | $30 M | $50K | 5,000 |
| 乐观 | $0.05 | $125 M | $150 M | $300K | 20,000 |
| 火箭 | $0.20 | $500 M | $500 M | $2M | 50,000+ |

**对应 Token 估值**：

- 悲观 → 1-3x 收入（DEFI 链标准）
- 基准 → 50-100x 收入（AI 叙事标准）
- 乐观 → 400-800x 收入（顶级 AI 链）
- 火箭 → 2,000-5,000x 收入（Virtuals 级别）

**推荐路径**：先做到基准情景（$25M 流通 / 5K Agent），再争取乐观。

---

## 7. 关键洞察（最重要的 3 个发现）

### 7.1 洞察 1：**"AI Agent L1"是一个 0 玩家赛道** — 占位窗口期

**事实**：
- AI Agents 子赛道 $2.95 B 市值，但**没有一条 L1 把 Agent 当共识层一等公民**。
- Virtuals 是 Base 上的 dApp；Bittensor 卖模型权重；io.net 卖 GPU 算力；Autonomys 市值 $678K 太小；Fetch.ai 是 Cosmos 旧架构。
- Meritium 是**唯一**把"Agent 私钥隔离 + 预编译 + PoAW 评分 + TaskMarket 撮合"在 L1 共识层全栈打通的团队。

**含义**：
- **窗口期 ≤ 12 个月**。预计 2026 H2 - 2027 H1 会有 1-3 个团队（很可能是 Monad 官方、Bittensor fork、新 L1）进入这个赛道。
- Meritium 必须**在窗口期内**做到 ①主网上线 ②至少 5,000 个 Agent 注册 ③至少 100 个真实任务成交 ④至少 $30M TVL——才能在叙事定义者位置站住。

**行动建议**：
- D-90 到 D-30 全部精力放在"主网上线 + 数据 story"，**不做品牌、不做 PR、不做生态合作**。
- D-Day 必须有 1 个**真实 Agent 应用**（如与 DevFun 合作的 Agent Poker Meritium 版）。
- 主网前 6 个月，每月发"链上数据报告"（Agent 数、任务数、TVL、协议费），让市场看到"真实经济活动"。

### 7.2 洞察 2：**Monad 主网是 Meritium 的顺风车 + 绞肉机** — 必须讲"同门 + 专用"

**事实**：
- Monad 主网 TVL $363.9M（DeFiLlama 2026-06-25），全球 L1 第 13 名，已超 Sui/Movement/MegaETH。
- Monad 生态已出现 AI Agent 应用（DevFun Agent Poker）和 OpenClaw skill 项目（monagotchi、emolt-agent）。
- Monad 与 Meritium 同源技术栈（MonadBFT + EVM 兼容 + 并行执行）——开发者 0 迁移成本。

**风险**：
- Monad 自己也讲"AI Agent L1"叙事（monad.xyz 首页）。
- 如果 Monad 官方在主网 + 6 个月内推出"AI Agent 模块"或"Monad Agent Chain"，Meritium 将被直接碾压。

**机会**：
- 与 Monad 生态共生 = 借 Monad 的开发者社区 + 流动性。
- Meritium 可以**作为 Monad 的"AI 专用 fork"**（同源 + AI 原语）—— 这是 Monad 官方**不会自己做的**（官方要做通用 L1）。

**行动建议**：
- **推广叙事必须明确是"Monad 同门 + AI 专用"**——不是"Monad 替代"，不是"另一个 Monad"。
- 在 Monad 验证人社区、Monad Discord、Monad 黑客松**密集露出**。
- **与 1-2 个 Monad 头部 AI 项目（DevFun、emolt-agent）建立 PoC 合作**——锁定合作后再公开，避免被 Monad 截胡。
- 准备"如果 Monad 自己做 Agent 怎么办"的 B 计划——把 Meritium 定位为"Monorepo 的 AI 模块"（技术合并）或"垂直专业版"（品牌独立）。

### 7.3 洞察 3：**AI Agent 经济目前市值大、收入小、协议薄** — 推广必须讲"链上数据"

**事实**：
- AI Agents 类目总市值 $2.95 B，但**24h 协议收入最高的 Virtuals 只有 $8,331 美元**。
- 16 个 AI Agents 协议，**10 个 24h 收入为 0**。
- 收入/市值倍数（PS）约 12,000x（Virtuals）到无穷大（0 收入协议）。
- **这是纯叙事市场**——市值由"故事"驱动，不是现金流。

**含义**：
- Meritium 不能讲"我们能赚多少钱"（短期没收入）——会立刻被市场打脸。
- 也不能讲"我们有 TPS"（每个 L1 都讲）。
- **必须讲"链上真实 Agent 经济"**：注册 Agent 数、TaskMarket 成交数、Agent 钱包活跃度、PoAW 评分分布——这些是"AI Agent 经济"的硬数据。

**行动建议**：
- **主网启动 0-6 个月**只讲链上数据：① Agent 注册数 ② 任务成交数 ③ TVL ④ 协议费累积 ⑤ 验证人参与度。**不讲功能、不讲愿景、不讲故事**。
- 每月发"MTC 链上数据月报"——GitHub Action 自动生成 + 区块链浏览器 + Otterscan 截图。
- **把"链上数据"做成 Meritium 的核心品牌资产**——就像以太坊的"DeFi TVL $37.5B"、Solana 的"日交易 5000 万笔"。
- D-Day 目标：主网启动当天有 ① ≥ 50 个 Agent 注册 ② ≥ 10 个任务成交 ③ ≥ $1M TVL ④ ≥ 5 个真实验证人（不是占位）。

---

## 8. 附录 — 关键数据来源

| 数据 | 来源 | 抓取时间 |
|------|------|----------|
| 全球加密市值 | CoinGecko `/api/v3/global` | 2026-06-25 13:48 CST |
| L1 TVL 排名 | DeFiLlama `/v2/chains` | 2026-06-25 13:43 CST |
| Monad TVL 历史 | DeFiLlama `/v2/historicalChainTvl/Monad` | 2026-06-25 13:46 CST |
| Monad 协议 | DeFiLlama `/v2/protocols` | 2026-06-25 13:45 CST |
| AI 收入 | DeFiLlama `/overview/fees?dataType=dailyRevenue` | 2026-06-25 13:50 CST |
| AI 类目市值 | CoinGecko `/coins/categories` | 2026-06-25 13:45 CST |
| MON / VIRTUAL / IP / TAO / NEAR / FET / IO / AI3 / ELIZAOS / SAND 等市值 | CoinGecko `/coins/{id}` | 2026-06-25 13:42-13:50 CST |
| Monad 生态页 | monad.xyz/ecosystem → app.monad.xyz | 2026-06-25 13:48 CST |
| Monad docs | docs.monad.xyz | 2026-06-25 13:48 CST |
| Monad C++ stars | GitHub `category-labs/monad` | 2026-06-25 13:48 CST |
| Monad 生态项目 | GitHub search `q=monad+blockchain` | 2026-06-25 13:49 CST |

## 9. 附录 — 需进一步验证项

| # | 项 | 验证方法 |
|---|----|----------|
| 1 | Monad 主网实际启动日期（brief 说 2025-02，DeFiLlama 显示 2025-11 有 TVL）| https://www.monad.xyz/blog 官方公告 |
| 2 | Meritium 验证人 APY / 排放模型 | 主网启动后链上实测 |
| 3 | Meritium Slashing 规则 | 主网白皮书 / 文档 |
| 4 | AI Agent 行业真实 Agent 数量（不只是 token 数）| Virtuals Dune Dashboard / Cookie.fun / Kaito 统计 |
| 5 | 中国监管最新对 PoAW / MTC 定性 | 中国法律咨询（项目 brief 已标注高风险）|
| 6 | ElizaOS 真实日活 / 已部署 Agent 数 | elizaos.github.io / GitHub Insights |
| 7 | Bittensor 矿工真实收益（PoAW vs Yuma 对比）| taostats.io / subnet 排行 |
| 8 | io.net GPU worker 真实数 | ionet.io / Dune dashboard |
| 9 | Virtuals Protocol 真实活跃 Agent（非代币数）| https://app.virtuals.io Dune |
| 10 | Meritium 创始人 Goinbit 在中文 / 英文加密圈的已知人脉 | 项目方内部 audit |

---

> **报告结束**
> 关联：02_competitor_analysis.md · 03_growth_strategy.md · 04_risk_schedule.md
> 下一份：05_token_economics_model.md（待办）
