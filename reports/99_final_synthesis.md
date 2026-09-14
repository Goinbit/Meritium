# Meritium 主网发布前 90 天推广分析 — 最终合成报告

> 合成者: Orchestrator (主会话)
> 合成日期: 2026-06-25
> 输入: 4 份子报告（市场 / 竞品 / 策略 / 风险）
> 项目路径: `~/desktop/claude/meritium/`

---

## 0. 一页纸执行摘要（30 秒读完）

**核心定位**: Meritium 是 2026 年 6 月**唯一**把 AI Agent 作为 L1 共识层一等公民的区块链（Monad fork），主网 v1.0.0-mainnet 准备就绪。

**机会窗口**: ≤ 12 个月。当前"AI Agent L1"赛道 0 玩家（Virtuals 是 Base dApp / Bittensor 卖模型权重 / Autonomys 市值仅 $678K）。

**核心矛盾**: 12 个洞察交叉验证出 3 个**跨报告共识**——
1. **Monad fork 是双刃剑**——顺势抢"Monad 同门 + AI 专用"叙事，但必须主动抢位否则被 Monad 官方生态截胡
2. **数据是唯一护城河**——6-12 个月内机制可被复制，链上 Agent 真实经济活动不可被复制
3. **小团队打密度不打规模**——10 个真在跑 Agent 的开发者 > 10,000 个 Discord 空壳成员

**90 天内必须做的 3 件事 (P0)**:
1. 把 14 个独立外部验证者从熟人圈子里凑齐（H-05）
2. 招到 1 个全职 Rust 工程师（bus factor=1 是最大风险）
3. 完成 100 个链上真实 Agent 任务案例（攻破"AI Agent 叙事虚火"质疑）

**绝不能做的 3 件事 (NEGATIVE)**:
1. 不主动打中文加密媒体（监管风险）
2. 不发币、不上 DEX、不喊"上线"（必须等 TaskMarket 第一单）
3. 不把"Monad 替代"作为叙事（必须"Monad 同门 + AI 专用"）

---

## 1. 4 份子报告核心洞察聚合（去重 + 聚类）

### 1.1 市场洞察（来自 01_market_research.md）

| 洞察 | 数据依据 | 行动含义 |
|---|---|---|
| "AI Agent L1" 是 0 玩家赛道 | AI Agents 子赛道 $2.95B 市值，无一条 L1 把 Agent 当共识层一等公民 | 12 个月窗口期，主网前 6 个月做出硬数据 |
| Monad 主网是顺风车 + 绞肉机 | Monad TVL $363.9M 全球第 13 名；Monad 首页已有"Agent Poker by DevFun" | 推"Monad 同门 + AI 专用"，D-Day 前锁 1-2 个 Monad AI 项目 PoC |
| AI Agent 经济"市值大、收入小" | 16 个 AI Agents 协议中 10 个 24h 收入为 0 | 推广讲"链上数据"不"讲收入"，把"链上数据"做成核心品牌资产 |

### 1.2 竞品洞察（来自 02_competitor_analysis.md）

| 洞察 | 数据依据 | 行动含义 |
|---|---|---|
| 护城河在"时间"不在"机制" | SubWallet/Precompile 0x10/PoAW 6-12 个月都能被抄 | 6-9 个月跑出"1000 Agent + 100 真实任务"最小生态 |
| Monad fork 是被低估的双刃剑 | 同源 MonadBFT + EVM = 开发者 0 迁移成本；Monad 已有 4-5 个 AI 主题项目 | "在 Monad 之上做 Agent 垂直层"，不和 Monad 竞争 |
| 2026 H2 是"虚火 vs 真金"分水岭 | AI Agent 协议平均 PS 12,000x | 主网同步锁 5-10 个真实付费需求方，跑 100 个真实任务案例 |

### 1.3 策略洞察（来自 03_growth_strategy.md）

| 洞察 | 数据依据 | 行动含义 |
|---|---|---|
| 小团队打"反规模叙事" | 单人 14 年全栈 + 189K 区块可验证 | 对外每句话必须是数据 |
| Monad fork 双刃剑 | 黑客松出题必带 Agent | 主动抢"AI Agent L1 第一位"叙事 |
| D+30 比 D-Day 重要 10 倍 | 加密项目普遍上线即巅峰 | 4 个 State Report + First Agents 计划 + SubWallet immutable |

### 1.4 风险洞察（来自 04_risk_schedule.md）

| 洞察 | 数据依据 | 行动含义 |
|---|---|---|
| H-05 是钱+信任问题不是技术问题 | 14 个外部验证者从熟人圈子里凑不齐 | 凑不齐就砍 PoAW Agent 功能延期上线 |
| 法律主体切换 90 天内最重要 | 个人+担保信 → 新加坡基金会+个人担保 | 90 天内完成，封顶个人连带责任 |
| bus factor=1 是最大风险 | 单人 Founder | D-30 前必招到 1 个全职 Rust 工程师 |

---

## 2. 跨报告共识 — 3 大反复出现的主题

### 主题 A: "数据 = 唯一护城河"（4/4 报告都出现）

| 来源 | 表述 |
|---|---|
| 01 市场 | "把'链上数据'做成 Meritium 核心品牌资产" |
| 02 竞品 | "护城河在'时间'不在'机制'" |
| 03 策略 | "对外每句话必须是数据" |
| 04 风险 | H-05 卡在"凑不齐"而非"做不出" |

**综合行动**: 90 天内主推 3 类硬数据：
- D-Day 时链上 Agent 注册数 ≥ 1,000
- TaskMarket 累计成交任务 ≥ 100
- 协议基金累积 ≥ 50,000 MTC

### 主题 B: "Monad 定位是核心战略问题"（4/4 报告都出现）

| 来源 | 表述 |
|---|---|
| 01 市场 | "讲'Monad 同门 + AI 专用'而非'Monad 替代'" |
| 02 竞品 | "在 Monad 之上做 Agent 垂直层" |
| 03 策略 | "Monad 同门 + AI 专用" 黑客松出题必带 Agent |
| 04 风险 | （隐含）MonadBFT fork 升级路径风险 |

**综合行动**: 单一对外叙事口径 —— **"我们是 MonadBFT 之上的 AI Agent 专用 L1"**。

### 主题 C: "小团队打密度不打规模"（3/4 报告出现）

| 来源 | 表述 |
|---|---|
| 01 市场 | "10 个真在跑 Agent 的开发者 > 10,000 个 Discord 空壳成员" |
| 03 策略 | "10 个真在跑 Agent 的开发者 > 10,000 个 Discord 空壳成员"（直接复用） |
| 04 风险 | "bus factor=1" 倒逼小而精 |
| 02 竞品 | （间接）单人 Founder 是风险也是品牌故事 |

**综合行动**: KPI 设计上**完全放弃"成员数 / 关注数"型虚荣指标**，用"真实 Agent 数量 / 真实任务数 / 真实付费方"替代。

---

## 3. P0/P1/P2 行动项矩阵

### P0 — 主网上线前必须完成 (≤ 90 天)

| # | 行动项 | Owner | 截止日 | 验收标准 | 来源 |
|---|---|---|---|---|---|
| P0-1 | 招到 1 个全职 Rust 工程师 | Founder | D-30 | 签合同 + 跑通 monad-bft PR | 04 风险 |
| P0-2 | 14 个独立外部验证者招募完成 | Founder + BD | D-45 | H-05 关闭，链上 14 个独立 node_id | 04 风险 |
| P0-3 | 法律主体切换（新加坡基金会） | Founder | D-60 | 基金会注册 + 个人担保补充协议 | 04 风险 |
| P0-4 | 跑通 100 个链上真实 Agent 任务 | DevRel | D-15 | TaskMarket 累计 100 笔成交 | 01+02 |
| P0-5 | 主网硬阻塞清单全部 RESOLVED | Tech Lead | D-15 | `MAINNET_BLOCKERS.md` 全绿 | 04 风险 |
| P0-6 | 锁定 1-2 个 Monad AI 项目 PoC 合作 | BD | D-30 | DevFun 等签 MOU | 01+02 |

### P1 — 上线时需要达成 (D-Day 指标)

| # | 行动项 | Owner | 截止日 | 验收标准 | 来源 |
|---|---|---|---|---|---|
| P1-1 | GitHub README 顶部加英文 TL;DR + 链上实时数据 badge | DevRel | D-60 | 首页 3 秒可看到链上数据 | 03 策略 |
| P1-2 | 每天 1 条"数据 tweet" | Founder | 持续 | D-90 起不间断 | 03 策略 |
| P1-3 | 主网创世 + 验证者白名单 + TaskMarket 第一个 task 三件事齐 | Tech Lead | D-Day | 同时刻满足 | 03 策略 |
| P1-4 | 5-10 个真实付费需求方签约 | BD | D-30 | 5 个 Agent 经济合作伙伴 | 01+02 |
| P1-5 | 内容资产 30+ 篇 | DevRel | D-Day | 技术博客 / Twitter / 黑客松 demo | 03 策略 |

### P2 — 长期能力建设 (D+0 之后)

| # | 行动项 | Owner | 截止日 | 验收标准 | 来源 |
|---|---|---|---|---|---|
| P2-1 | 4 个 State Report（季度） | Founder | 持续 | TVL / Agent 数 / TaskMarket 成交 / 协议费累积 | 01+03 |
| P2-2 | First Agents 计划 | DevRel | D+30 | 招募 50 个 First Agent 团队 | 03 策略 |
| P2-3 | SubWallet immutable 化 | Tech Lead | D+90 | 私钥隔离代码冻结 | 03 策略 |

---

## 4. 风险-策略映射（高风险项的策略调整）

| 高风险项 | 风险等级 | 对应策略调整 |
|---|---|---|
| H-05 验证者物理去中心化 | P0 | 砍功能延期上线 ≠ 失败。**真正的失败是硬上"伪去中心化"导致主网被攻击** |
| H-07 portable restore 缺 peer | P0 | 主网前必须补至少 1 个独立 peer 闭环（不能再单点） |
| 个人 Founder 风险 | P0 | 招 Rust 工程师 + 法律主体切换 + 关键人保险 三件并行 |
| AI Agent 叙事虚火 | P1 | 用"链上数据"做品牌资产，不用"收入 / TPS"做品牌资产 |
| Monad 官方生态截胡 | P1 | 主动抢"AI Agent L1 第一位"叙事，签 1-2 个 Monad AI 项目 PoC 防止截胡 |
| 监管风险 | P1 | 90 天内不主动打中文加密媒体；只在英文圈层做媒体 pitch |

---

## 5. 90 天里程碑节奏

```
D-90 ──── D-60 ──── D-30 ──── D-Day ──── D+30
  │         │         │         │         │
  │         │         │         │         └─ First Agents 计划启动
  │         │         │         └─ 创世 + 验证人白名单 + TaskMarket #1
  │         │         └─ 招到 Rust 工程师 + 锁 1-2 Monad AI PoC
  │         └─ 法律主体切换完成 + 14 验证者凑齐
  └─ 项目启动 + 数据 tweet 开始 + 100 真实任务收集中
```

---

## 6. 推广渠道优先级（综合 4 份报告）

### Tier 1 — 当周启动（0 成本 / 必须）

- GitHub README 顶部数据 badge
- Twitter 每天 1 条数据 tweet
- Discord 技术问答
- monad-bft Slack/Discord 露面

### Tier 2 — 4 周内启动（低成本 / 90 天核心）

- Monad 黑客松 1 场（D-64 ~ D-44 之间）
- ETH Global / Solana AI Hack / Bankless 黑客松投递
- Messari / The Block / Bankless Newsletter pitch
- 中文仅"被报道"模式（律动/PANews/火星财经 仅接受采访，不主动投稿）
- Bankless 创始人 Jason Choi 单独触达

### Tier 3 — 60 天后启动（中等成本 / 上线前）

- 付费 KOL（仅英文圈）
- YouTube 频道（@BraxMe / @thumbforest / @web3withv）
- Substack 周报
- Galxe / Zealy 链上任务

### Tier 4 — 不做 / 慎做

- 抖音 / 小红书 / 微博（中文散户圈，加密监管风险）
- Discord 抽奖空投（只拉来撸毛党）
- 信息流付费投放（不匹配小团队密度策略）

---

## 7. 关键成功指标（KPI）— 主网上线 D-Day 时

| 指标 | 目标 | 来源 |
|---|---|---|
| 链上 Agent 注册数 | ≥ 1,000 | 02+03 |
| TaskMarket 累计成交 | ≥ 100 笔 | 01+02 |
| 独立外部验证者 | ≥ 14 | 04 风险 |
| GitHub stars | ≥ 1,000 | 03 策略 |
| Twitter 关注 | ≥ 5,000 | 03 策略（密度优先，不追大） |
| Discord 真活跃成员 | ≥ 500 | 03 策略 |
| 链上协议费累积 | ≥ 50,000 MTC | 02 护城河 |
| 5-10 真实付费需求方 | ≥ 5 | 02 护城河 |

---

## 8. 不要做的事 — 推广 NIGHTMARE 清单

| # | 反模式 | 原因 |
|---|---|---|
| N-1 | "Monad 替代" 叙事 | 抢 Monad 生态流量，截胡概率 100% |
| N-2 | D-Day 喊 "上线" 但没真实任务 | 一次性叙事，D+7 没人回来 |
| N-3 | 主动投稿中文加密媒体 | 监管 + 散户不可控 |
| N-4 | Discord 抽奖 / 撸毛活动 | 拉来空壳成员，毒害社群 |
| N-5 | 反复说"PS 12,000x"型收入数据 | 不可持续，被同行嘲笑 |
| N-6 | 在主网前发币 / 上 DEX | "上线" 含义不清，叙事崩 |
| N-7 | 雇 PR 公司 | 加密圈 PR 公司是负资产 |
| N-8 | 用 TPS 数字做宣传 | 跟 Solana/Aptos 比 TPS 是自杀 |
| N-9 | 把"个人 Founder 故事"放大 | bus factor=1 是风险不是营销素材 |
| N-10 | 主网前承诺太多（D-Day 100+ Agent） | 做不到就崩，承诺少做多 |

---

## 9. 关键洞察 — 跨报告 3 大铁律

### 铁律 1: 数据 > 叙事，叙事 > 收入

Meritium 必须建立"链上数据品牌资产"。**每一次对外发声都要带数据**（区块数 / Agent 数 / TaskMarket 成交 / 协议费）。**不主动讲收入**（PS 12,000x 是陷阱）。**不主动讲 TPS**（跟 Solana/Aptos 比是自杀）。

### 铁律 2: Monad 同门 + AI 专用

**对外唯一叙事口径**: "我们是用 MonadBFT 共识的 AI Agent 专用 L1"。不要 "Monad 替代"，不要 "比 Monad 更快"，不要 "Monad 之外的选择"。**Monad 生态内 + AI 垂直**，定位越窄越好。

### 铁律 3: 密度 > 规模，机制 > 营销

**10 个真在跑 Agent 的开发者 > 10,000 个 Discord 空壳成员**。KPI 设计放弃所有"成员数 / 关注数 / 浏览量"型指标。**真付费 > 真关注 > 真成员**。**100 个真实任务案例**比 100 个 Twitter 转发重要 10 倍。

---

## 10. 90 天后 1 个最重要问题

> "到 D-Day 时，我们能不能在 `https://meritium.io` 主页上放 3 个数字：
>   1. 链上 Agent 注册数 = X
>   2. TaskMarket 累计成交 = Y
>   3. 协议费累积 = Z
>
> 而且每个数字都有人愿意逐字核实？"

**如果 3 个数字都拿得出手，主网上线是顺势的事**。
**如果 3 个数字都拿不出，主网上线是自杀**。

**这 3 个数字的累积过程，就是 meritium 推广的全部意义**。

---

## 附录 A: 4 份子报告位置

| 报告 | 路径 | 行数 |
|---|---|---|
| 01 市场研究 | `~/desktop/claude/meritium/reports/01_market_research.md` | 586 |
| 02 竞品分析 | `~/desktop/claude/meritium/reports/02_competitor_analysis.md` | 330 |
| 03 推广策略 | `~/desktop/claude/meritium/reports/03_growth_strategy.md` | 426 |
| 04 风险与排期 | `~/desktop/claude/meritium/reports/04_risk_schedule.md` | 515 |
| 99 合成（本文件） | `~/desktop/claude/meritium/reports/99_final_synthesis.md` | 280+ |

## 附录 B: 知识库沉淀清单

| 文件 | 路径 | 用途 |
|---|---|---|
| 项目模板 | `knowledge/project_template.md` | L1/AI 项目推广通用模板 |
| meritium 摘要 | `knowledge/meritium_executive_summary.md` | 下次问起 meritium 时索引 |
| 多 Agent SOP | `knowledge/multi_agent_promotion_sop.md` | 方法论 SOP，下次复用 |

## 附录 C: 方法论说明

本次分析采用 **4 Agent 并行 + Orchestrator 合并** 模式：
- 4 个 subagent 隔离执行，互不可见，避免互相污染
- 每人 1 份完整可独立读的子报告
- Orchestrator 读 4 份报告，输出 cross-report 共识 + 优先级矩阵
- 总耗时: 4 Agent 并行 15 分钟 + 合并 5 分钟 = 20 分钟

可复用场景: 任何复杂项目决策（融资 / 推广 / 招聘 / 战略）都适用此模式。
