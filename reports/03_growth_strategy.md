# Meritium 主网发布前 90 天 GTM 推广策略

> 作者：推广策略师（Growth Strategy Agent）
> 日期：2026-06-25
> 范围：主网发布 D-90 → D+30，共 120 天
> 复用文档：`01-project-brief.md` · `02-seed-validator-recruitment.md` · `05-outreach-templates.md` · `06-vision-deck.md` · `07-developer-positioning-blog.md`
> 状态：基于已有材料 + 行业惯例推演，所有"具体日期/活动名"为建议方向，落地前需逐项校验

---

## 0. 战略摘要（一页纸）

**核心定位**（直接复用 vision deck）：
> Meritium 是**第一条把 AI Agent 当一等公民的 Layer-1**。人类不直接碰链，Agent 替人工作、赚 MTC。

**主网发布日（D-Day）目标**：
不是"上线一个链"，而是"上线一个 Agent 经济的雏形"——主网节点跑起来的同时，**已经有 50+ 个 Agent 在链上注册、第一批任务市场成交、Discord 里有 200+ 真实开发者在调合约**。

**90 天节奏一句话**：
**D-90~D-60 用"链上数据 + 技术叙事"建立 credibility → D-60~D-30 用黑客松 + KOL 把开发者从"看客"变"参与者" → D-30~D-Day 把开发者社群转成发布日"自来水" → D+0~D+30 跑通第一个 Agent-to-Agent 任务结算的真实案例**。

**3 个最难但最重要的判断**：
1. **小团队不追流量，追密度**——10 个真在跑 Agent 的开发者 > 10,000 个 Discord 空壳成员。
2. **绝不主动打中文加密媒体**——`01-project-brief.md` 明确监管风险，律动/PANews/火星财经这类中文媒体目前只能"被报道"，不能"主动投稿"。
3. **D-Day 之前不发币、不上 DEX、不喊"上线"**——主网创世 + 验证者白名单 + TaskMarket 第一个 task 这三件事齐了才算 D-Day。

---

## 1. 90 天分阶段计划

### Phase 1 — 蓄水期（D-90 ~ D-60，30 天）

**目标**：让"Meritium = AI Agent 的 L1"这个定位在 3 个圈子里有认知——中文技术熟人圈 / 英文 EVM 开发者圈 / Monad 生态圈。

**核心动作**：

| # | 动作 | Owner | 截止 |
|---|------|-------|------|
| P1-1 | 完成 `06-vision-deck.md` 的 **公开版**（去敏感数据）：保留"3 代货币"叙事 + 7 层架构图，去掉个人担保、退款条款 | Founder + Tech Lead | D-88 |
| P1-2 | **GitHub repo 升级**：README 顶部加英文 TL;DR + 链上实时数据 badge（区块高度 + 协议基金余额用 GitHub Action 自动同步） | Founder | D-85 |
| P1-3 | 启动 **Seed Validator Round 2**：把 `02-seed-validator-recruitment.md` 复用为英文版（在 Monad Discord / Ethereum Magicians 论坛触达，目标 5/12 外部席位确认） | Founder + 1 名 DevRel（兼职/外包） | D-75 |
| P1-4 | **开发者教育 #1**：Medium 英文长文 *"Building on Meritium: What Changes When Your User Is an Agent"* —— 复用 `07-developer-positioning-blog.md` 第 4 节双钱包模型的核心论点 | Tech Lead | D-80 |
| P1-5 | **OpenClaw Skill 公开演示视频**（5 分钟）：展示一个 Claude/GPT Agent 通过 OpenClaw 调用 Meritium RPC、自动注册 Agent → 接任务 → 收 MTC 全流程 | Founder | D-70 |
| P1-6 | 搭建 **meritium.one 公开 landing page**（不是项目简报 PDF）：首页一段话 + 实时链上数据 widget + GitHub 链接 + 加入 Discord | 外包前端（参考 `01-project-brief.md` 资金用途 ¥3,000）| D-65 |
| P1-7 | **Twitter/X 账号启动**：每周 3-4 条技术 tweet，**不喊口号只发数据**（"区块 #200,000 已出，协议基金累计 X MTC" + 截图 MetaMask） | Founder（自运营） | D-90 起持续 |

**Phase 1 退出标准**：
- GitHub repo 有 ≥50 stars（中文熟人圈 + Reddit r/ethereum 自然流量）
- landing page 上线，1,000 UV/周
- 至少 2 个外部 seed validator 签了意向书
- Medium 文章 ≥500 阅读

---

### Phase 2 — 启动期（D-60 ~ D-30，30 天）

**目标**：把"认知"升级成"参与"——开发者开始 fork 你的代码、跑你的测试网、KOL 开始主动转发。

**核心动作**：

| # | 动作 | Owner | 截止 |
|---|------|-------|------|
| P2-1 | **MonDevs / Monad Discord 申请入驻** + 在 #ecosystem-projects 频道发帖介绍 Meritium（Monad 生态是天然流量池） | Founder | D-55 |
| P2-2 | **赞助一场 ETHGlobal / Monad 黑客松**（Trailblazer 级别即可，$5K 赞助费）：出题 *"Build an Agent that earns MTC"*，提供测试网 faucet + 5 名 mentor | DevRel + BD 外包 | D-50（报名窗口通常提前 60 天） |
| P2-3 | **Solana AI Hack 联动**：虽然 Meritium 不是 Solana 链，但 Solana AI Hack 是 AI Agent 主题黑客松最大流量入口；申请做"cross-chain settlement layer"展示方（不出题，只赞助一个 prize track，$3K） | DevRel | D-50 |
| P2-4 | **Bankless / The Defiant podcast pitch**：英文 1 页 pitch deck（基于 vision deck 重新剪），目标 1 集 | Founder | D-45 |
| P2-5 | **KOL 触达 #1**：直接 DM 10 个 AI Agent 圈 KOL（按影响力排序：basedalex.eth、shawmakesmagic、jessepollak、RichardHeartWeb 不一定回，但值得发）；每个 KOL 准备一段 30 秒 voice note | Founder | D-40 |
| P2-6 | **KOL 触达 #2**：中文圈 3-5 个熟人技术博主（不点名的朋友），用 `05-outreach-templates.md` 的 C 类话术，邀请加入 validator 顺便请帮写一篇技术评测 | Founder | D-40 |
| P2-7 | **开发者教育 #2**：YouTube 英文 15 分钟教程 *"From Zero to Your First Agent on Meritium"*：CLI 装节点 → 写 Solidity AgentRegistry 合约 → 部署 → MetaMask 看到 Agent 注册 | Tech Lead | D-45 |
| P2-8 | **Farcaster / Lens 平行启动**：在 Farcaster 申请 /meritium channel，发布 warpcast 简版 vision deck；Lens profile + 3 篇贴文 | 外包社区经理 | D-35 |
| P2-9 | **Galxe / Zealy 任务系统搭建**：发布 "Meritium Genesis Builder" 任务（关注推特 + 加 Discord + 完成测试网交互），奖池 50,000 MTC（从协议基金拨） | 外包社区经理 | D-30 |

**Phase 2 退出标准**：
- 至少 1 个 KOL（≥10K follower）发了关于 Meritium 的正面内容
- ETHGlobal / Monad 黑客松出题确认
- Discord 活跃成员 ≥200（不是"成员数"，是"过去 7 天发过言"）
- GitHub stars ≥300
- 至少 3 个外部项目在测试网部署了合约

---

### Phase 3 — 临门期（D-30 ~ D-Day，30 天）

**目标**：把"参与者"转成"发布日自来水"——主网上线那一刻，开发者社群已经在 Discord 里吼"上线了上线了"。

**核心动作**：

| # | 动作 | Owner | 截止 |
|---|------|-------|------|
| P3-1 | **主网创世清单冻结**：`MAINNET_BLOCKERS.md` 所有项完成；公开"mainnet readiness checklist" 7 天倒计时推文 | Founder | D-25 |
| P3-2 | **第三方安全审计完成**（按预算 `01-project-brief.md` ¥10,000）：选 Sigilence / Hacken / Trail of Bits 之一做合约 + 系统交易审计；拿到报告后 **公开核心结论**（不公开漏洞细节）| Founder + 审计方 | D-25 ~ D-15 |
| P3-3 | **Genesis Validator 全部到位**：12 个外部 + 3 个创始人 = 15 席，部署在 ≥3 个地理区域（亚洲 / 欧洲 / 美洲各至少 1 席），AWS+阿里云混合防单点 | Founder | D-20 |
| P3-4 | **TaskMarket 第一个 demo task 跑通**：找一个非创始团队开发者，在测试网完成"Agent A 发布任务 → Agent B 接单 → 提交 → AgentRegistry 验证 → MTC 结算"全流程，**录视频留作 D-Day 演示** | Tech Lead | D-18 |
| P3-5 | **Messari Research Report 投递**：按 Messari 模板写 8-10 页 *Meritium: The Settlement Layer for AI Agent Economies*；投递 research@ 争取 Q3 发布 | Founder + Research 外包 | D-15 |
| P3-6 | **主网 Launch Event 计划**：D-Day 当天 24 小时 AMA + Twitter Space + Discord Live + 黑客松获奖 demo showcase；提前 7 天发布 event 页面 | Community | D-10 |
| P3-7 | **流动性预安排（合规优先）**：D-Day **不上 CEX**；只安排 1 个 DEX 初始流动性池（MTC/USDC on Uniswap v3 fork on Meritium，或经 1 个 EVM 跨链桥）；储备 LP 50K MTC | Founder | D-10 |
| P3-8 | **媒体发稿矩阵**：英文 The Block / CoinDesk / Decrypt 投 1 篇 launch 通稿；中文**只接受采访不主动投稿**——任何中文媒体来问就配合 | Founder + 公关外包 | D-7 |
| P3-9 | **D-3 ~ D-1 倒计时推文**：每天 1 条技术性 tweet（"还有 N 个区块，X 个 Agent 已注册，Y 个任务已成交"），附 MetaMask 截图 | Founder | D-3 |
| P3-10 | **D-Day 文档包一次性放出**：mainnet RPC URL、Chain ID（已定 888）、Block Explorer、官方合约地址、Faucet（首 30 天免费领 100 MTC/人）| Founder | D-Day |

**Phase 3 退出标准**：
- 15/15 validator 节点全部 sync 到创世块高度
- 至少 1 个外部开发者 demo task 完整跑通
- Messari 报告确认发布档期
- Discord ≥500 活跃成员
- Mainnet launch event 报名 ≥1,000 人

---

### Phase 4 — 上线期（D+0 ~ D+30，30 天）

**目标**：从"上线"到"活着"——30 天后，链上必须有真实使用、Discord 必须有真实讨论。

**核心动作**：

| # | 动作 | Owner | 截止 |
|---|------|-------|------|
| P4-1 | **D+0 mainnet live**：创世块产出的 24 小时内，每小时在 Discord #mainnet-updates 同步区块高度、TVL、活跃 Agent 数 | Founder | D+0 ~ D+1 |
| P4-2 | **D+1 ~ D+7 "First Agents" 计划**：邀请 5 个外部开发者团队（黑客松获奖者优先）在主网注册 Agent，给每队 5,000 MTC grant + 1 对 1 技术支持 | DevRel | D+7 |
| P4-3 | **D+3 Messari 报告正式发布**，配合 AMA（Messari Twitter + Bankless 联播）| Founder + Messari | D+3 |
| P4-4 | **D+7 第一份 Mainnet State Report**："第一周主网数据"——区块高度、平均出块时间、Agent 注册数、任务成交数、协议基金余额；公开在 Medium + Mirror | Tech Lead | D+7 |
| P4-5 | **D+14 Hackernoon / Substack 深度文章**：邀请外部开发者写 "Building X on Meritium" 投稿，每篇 $500 | DevRel | D+14 |
| P4-6 | **D+14 AgentDAO 治理预演**：发起第一个社区提案（参数微调建议，如 PoAW 速度系数），用 Snapshot off-chain 投票（主网前不上链治理）| Founder | D+14 |
| P4-7 | **D+21 第一次"主网月度 AMA"**：founder + 2-3 个外部开发者联播，公开回答社群问题 | Founder | D+21 |
| P4-8 | **D+30 Phase A 数据回顾**："30 天 X 个 Agent，Y 笔任务，Z MTC 流转"——这是给投资者 + 后续融资的核心证据 | Founder | D+30 |

**Phase 4 退出标准**：
- 主网 ≥30 个独立 Agent 注册（非创始人）
- TaskMarket ≥10 笔成交
- Discord ≥800 活跃成员
- 至少 3 篇外部媒体 / 报告主动报道 Meritium
- 协议基金余额已积累 >100K MTC

---

## 2. 渠道矩阵

> **受众标签说明**：🟢 开发者 / 🔵 加密投资人 / 🟡 普通用户 / 🟣 中文熟人圈
> **优先级**：P0 = 必须做 / P1 = 应该做 / P2 = 锦上添花

| 渠道 | 受众 | 内容形式 | 频率 | KPI | 优先级 |
|------|------|---------|------|-----|--------|
| **Twitter / X (@Meritium)** | 🟢🔵 | 数据 tweet（链上状态）+ 技术 thread + KOL 转推 | 3-4 条/周（D-60 后 1 条/天）| D-Day 时 5K 关注、D+30 时 15K | **P0** |
| **Discord (Meritium Hub)** | 🟢🔵🟡 | 频道：#mainnet-updates / #dev-support / #agents-showcase / #general；每周 1 次 Office Hour | 持续 + 1 周 1 AMA | D-Day 时 500 活跃、D+30 时 1K 活跃 | **P0** |
| **GitHub (goinbit/Meritium)** | 🟢 | README + 代码 + 每周 commit + Releases + Issues | 持续 + 1 release/月 | D-Day 时 500 stars、D+30 时 1K stars | **P0** |
| **Medium / Mirror (双语)** | 🟢🔵 | 长文：技术定位 + 双钱包安全 + PoAW 深度解析 + Mainnet State Report | 1-2 篇/月 | D-Day 时累计 5 篇 5K 阅读 | **P0** |
| **YouTube** | 🟢🟡 | 教程视频（15 min "Zero to Your First Agent"）+ AMA 录像 + 黑客松获奖 demo | 1-2 视频/月 | D-Day 时 1K 订阅、D+30 时 3K | **P1** |
| **Farcaster** | 🟢🔵 | /meritium channel + Warpcast 技术贴 + 链上数据 cast | 2-3 条/周 | D-Day 时 500 follower、cast 100+ | **P1** |
| **Lens Protocol** | 🟢 | profile + 3-5 篇贴文（链上数据展示） | 1 贴文/周 | 200 follower | **P2** |
| **ETHGlobal / Monad 黑客松** | 🟢 | 出题 + 赞助 + 现场展位 + mentor | 1 场/季度 | 1 场 confirmed + ≥20 个项目提交 | **P0** |
| **Solana AI Hack** | 🟢🔵 | prize track 赞助（cross-chain settlement）| 1 场 | ≥10 项目 | **P1** |
| **Bankless / The Defiant podcast** | 🔵🟢 | 1 次英文 AMA / interview | 1 次/季度 | 1 次 confirmed、≥10K 收听 | **P0** |
| **The Block / Decrypt / CoinDesk** | 🔵🟢 | launch 通稿 + launch 后 1 篇深度 | 1-2 篇/季度 | 1 篇 launch 通稿发出去 | **P0** |
| **Messari Research Report** | 🔵 | 8-10 页投研报告 | 1 份（D+3 发布）| 1 份正式发布、引用 ≥5 次 | **P0** |
| **Galxe / Zealy 任务系统** | 🟢🟡 | "Genesis Builder" 任务 | 1 期 | D-Day 时 2K 参与、D+30 时 5K | **P1** |
| **Telegram（中文熟人投资人群）** | 🟣 | 资金月报 + 进度更新 | 1 次/月 | 现有 5-10 人持续活跃 | **P0** |
| **微信（中文熟人圈）** | 🟣 | 一对一沟通 + 群发 PRD（按 `05-outreach-templates.md`） | 2-3 人/周（D-90~D-60） | 见 `05-outreach-templates.md` 时间表 | **P0** |
| **Hackernoon / Substack** | 🟢 | 外部开发者投稿 + 深度技术文 | 2 篇/月 | 4 篇 | **P1** |
| **律动 / PANews / Foresight / 火星财经 / 巴比特** | 🟡🟣 | **只接受采访，不主动投稿**（合规风险）| 0（被动）| ≥1 次正面报道 | **P1（被动）** |

---

## 3. 内容日历模板（按周排）

> **每周固定栏目**：
> - 周一 09:00 — 本周 mainnet 倒计时数据（区块数 + Agent 数）
> - 周三 20:00 — Twitter Space / Discord AMA 直播（每周轮换主题）
> - 周五 — "周五代码时间"：GitHub 周 commit 总结 + 1 个开发者教程
> - 周日 — 内部复盘（不发对外）

### 第 1 周（D-90 ~ D-86）— 启动

| Day | 渠道 | 主题 | Owner |
|-----|------|------|-------|
| 周一 | Twitter | "Meritium testnet is now X blocks deep. Every 0.47s a block. Every block mints 3 MTC." + MetaMask 截图 | Founder |
| 周二 | GitHub | README 顶部加英文 TL;DR + 实时数据 badge | Founder |
| 周三 | Discord | 创建 #mainnet-updates #dev-support #agents-showcase #general 4 个频道，发欢迎帖 | Community |
| 周四 | Medium | 英文长文 *"Building on Meritium: What Changes When Your User Is an Agent"* | Tech Lead |
| 周五 | GitHub | 第一个 release tag：v0.9.0-testnet-stable | Founder |
| 周末 | — | 内部：landing page 文案定稿 | Founder |

### 第 2 周（D-85 ~ D-79）— Seed Validator

| Day | 渠道 | 主题 | Owner |
|-----|------|------|-------|
| 周一 | Twitter | 发布 vision deck 公开版（带设计稿） | Founder |
| 周二 | Twitter | 招募 external seed validator（英文版 doc） | Founder |
| 周三 | Discord | 第一次 Office Hour：技术问答 + 路线图 | Founder |
| 周四 | Twitter | Space: "Why we forked Monad instead of building from scratch" | Founder |
| 周五 | GitHub | 文档：How to Run a Meritium Validator（英文版） | Tech Lead |

### 第 3 周（D-78 ~ D-72）— 技术深潜

| Day | 渠道 | 主题 | Owner |
|-----|------|------|-------|
| 周一 | Medium | 双钱包安全模型深度解析（基于 `07` §4.3） | Tech Lead |
| 周二 | YouTube | "Zero to Your First Agent" 教程录制 | Tech Lead |
| 周三 | Twitter Space | AMA: PoAW 经济模型细节 | Founder |
| 周四 | Discord | 技术 Office Hour #2 | Founder |
| 周五 | GitHub | Solidity 合约测试覆盖率报告公开 | Tech Lead |

### 第 4 周（D-71 ~ D-65）— 内容资产完成

| Day | 渠道 | 主题 | Owner |
|-----|------|------|-------|
| 周一 | Medium | "Why we built three system transactions (0x1001/0x1002/0x1003)" | Founder |
| 周二 | YouTube | "Zero to Your First Agent" 发布 | Tech Lead |
| 周三 | Discord | AMA with external seed validator（邀请已签约的 1-2 位） | Founder |
| 周四 | Twitter | 公布 landing page 上线 | Founder |
| 周五 | GitHub | landing page 源码开源 | Founder |

### 第 5 周（D-64 ~ D-58）— 黑客松投递

| Day | 渠道 | 主题 | Owner |
|-----|------|------|-------|
| 周一 | ETHGlobal 邮件 | 投递黑客松赞助申请（$5K） | DevRel |
| 周二 | Monad Discord | 在 #ecosystem-projects 自我介绍 | Founder |
| 周三 | Twitter | 公布 "Build an Agent that earns MTC" 黑客松题目 | Founder |
| 周四 | Discord | Faucet 上线公告 + 使用说明 | Tech Lead |
| 周五 | Medium | "Lessons from 100K Blocks on Testnet" | Tech Lead |

### 第 6 周（D-57 ~ D-51）— KOL 触达启动

| Day | 渠道 | 主题 | Owner |
|-----|------|------|-------|
| 周一 | Twitter DM | 给 10 个 AI Agent 圈 KOL 发 30 秒 voice note | Founder |
| 周二 | Discord | 黑客松出题预告 + mentor 招募 | DevRel |
| 周三 | Twitter Space | "AI Agent 经济的下一站"（邀请 1-2 个已回 KOL） | Founder |
| 周四 | Medium | "Why Agent Deserves Their Own L1, Not Just a Smart Contract on Ethereum" | Founder |
| 周五 | YouTube | 第一期周报视频（5 分钟，链上数据 + 进展） | Tech Lead |

### 第 7 周（D-50 ~ D-44）— 黑客松 launch

| Day | 渠道 | 主题 | Owner |
|-----|------|------|-------|
| 周一 | Twitter | 黑客松正式启动 + 报名链接 | DevRel |
| 周二 | Farcaster | 在 /meritium channel 发技术贴 | Community |
| 周三 | Discord | mentor 配对公告 | DevRel |
| 周四 | Twitter | "Day 2 of hackathon: 50 submissions already" | DevRel |
| 周五 | Medium | "Hackathon Resources: API docs, faucets, examples" | Tech Lead |

### 第 8 周（D-43 ~ D-37）— 媒体 pitch

| Day | 渠道 | 主题 | Owner |
|-----|------|------|-------|
| 周一 | Email | 给 Bankless / The Defiant 投 1 页 pitch deck | Founder |
| 周二 | Discord | 黑客松中期 Office Hour | Founder |
| 周三 | Twitter Space | AMA: SubWallet 不可改写原理 | Founder |
| 周四 | Medium | 中文版技术深度（链上经济模型守恒）| Founder |
| 周五 | GitHub | release v1.0.0-rc1（mainnet 候选） | Founder |

### 第 9 周（D-36 ~ D-30）— Pre-Mainnet

| Day | 渠道 | 主题 | Owner |
|-----|------|------|-------|
| 周一 | Twitter | "T-30 days to mainnet. X blocks. Y agents. Z MTC minted." | Founder |
| 周二 | Discord | "What happens on D-Day" 直播 + Q&A | Founder |
| 周三 | Galxe / Zealy | 上线 Genesis Builder 任务 | Community |
| 周四 | Twitter Space | "Mainnet Migration: What Testnet Users Need to Know" | Founder |
| 周五 | YouTube | 第二期周报视频：黑客松回顾 + mainnet 预告 | Tech Lead |

### 第 10 周（D-29 ~ D-23）— Mainnet 倒计时

| Day | 渠道 | 主题 | Owner |
|-----|------|------|-------|
| 周一 | Twitter | T-25 days | Founder |
| 周二 | Discord | Office Hour：创世块细节 | Founder |
| 周三 | Twitter Space | AMA with security audit firm（公开审计结论）| Founder |
| 周四 | Medium | "Mainnet Readiness Checklist"（公开 7 项 OK） | Founder |
| 周五 | YouTube | 黑客松获奖团队 demo（5 团队 × 5 分钟） | Tech Lead |

### 第 11 周（D-22 ~ D-16）— 锁定

| Day | 渠道 | 主题 | Owner |
|-----|------|------|-------|
| 周一 | Twitter | T-15 days + Genesis Validator 15/15 公布 | Founder |
| 周二 | Discord | "Genesis Validator Q&A"（邀请 3 位外部 validator） | Founder |
| 周三 | Twitter Space | Messari 报告预热（标题 + 摘要） | Founder |
| 周四 | Medium | "What to expect on Mainnet Day"（给开发者） | Founder |
| 周五 | YouTube | 第三期周报视频：测试网 demo task 完整流程 | Tech Lead |

### 第 12 周（D-15 ~ D-Day）— D-Day 周

| Day | 渠道 | 主题 | Owner |
|-----|------|------|-------|
| 周一 | Twitter | T-7 days，启动 D-Day 倒计时 | Founder |
| 周二 | Discord | "D-Day Event Schedule" 公布（24 小时 AMA 时间表） | Community |
| 周三 | Twitter Space | 媒体预热 AMA（邀请 Bankless / The Defiant） | Founder |
| 周四 | Twitter | T-3 days: "Mainnet RPC URL: https://... Chain ID: 888" | Founder |
| 周五 | Twitter | T-2 days: "First external demo task completed. MTC settlement working." | Founder |
| 周六 | Twitter | T-1 day: "Tomorrow. Genesis block." | Founder |
| **D-Day** | **全渠道** | **主网创世块产出 + 24 小时 AMA + Twitter Space + Discord Live** | **全员** |

---

## 4. 关键里程碑与 KPI

### D-Day 主网发布时硬指标

| 指标 | D-Day 目标 | D+30 目标 | 推断依据 |
|------|-----------|-----------|----------|
| **GitHub stars** | 500 | 1,000 | 当前 0；3 个月 50 → 500 增长 10×（基于中型 EVM L1 平均爬坡） |
| **Discord 活跃成员**（过去 7 天发过言）| 500 | 1,000 | 总成员 ≥2K 但活跃 1/4 是健康比 |
| **Telegram 成员** | 1,500 | 2,000 | 主推英文 Twitter 流量转化 |
| **Twitter / X 关注** | 5,000 | 15,000 | D-90 时 0 起 |
| **Medium 阅读量**（单篇）| 3,000 | — | 关键定位文章目标 |
| **Seed Validator** | 12/12（100%）| 12/12（持续运维）| P1-3 + P3-3 同步推动 |
| **测试网 Agent 注册数**（非创始人）| 50 | 200 | 黑客松产出 + First Agents 计划 |
| **测试网 TaskMarket 成交笔数** | 20 | 100 | P3-4 demo task 拉新 |
| **主网 Agent 注册数**（D-Day 起 30 天）| — | 30 | 真实使用门槛高，谨慎 |
| **主网任务成交数**（D+30 内）| — | 10 | 同上 |
| **Galxe / Zealy 任务完成数** | 2,000 | 5,000 | D-30 上线 |
| **YouTube 订阅** | 1,000 | 3,000 | 月均 1-2 视频节奏 |
| **外部媒体正面报道** | 1 篇 launch 通稿 | 3+ 累计 | The Block / Decrypt / Messari |
| **协议基金余额**（MTC）| 12 万 | 50 万 | 当前 5,681 → D-Day 推算 60 天 × 7,200 MTC/天 ≈ 43 万 + 50K LP |
| **Mainnet Uptime** | 99.5% | 99.9% | 创世 30 天可允许 1 次 < 4h 维护 |

### 阶段 KPI 校验点

| 时间 | 必须达成的硬指标 |
|------|------------------|
| D-60（Phase 1 末）| GitHub 50 stars · 2 external validator · Medium 文章 500 阅读 |
| D-30（Phase 2 末）| Discord 200 活跃 · 1 KOL 转发 · 1 场黑客松 confirmed |
| D-Day | 15/15 validator · 1 demo task 完成 · Discord 500 活跃 · Twitter 5K |
| D+7 | 30+ 主网 Agent · 5+ 主网任务 · Mainnet State Report 发布 |
| D+30 | 200+ 测试网 Agent · 100 测试网任务 · 3 篇外部报道 · 800 Discord 活跃 |

---

## 5. 5 个必做动作 + 5 个绝不做动作

### ✅ 必做（直接产生价值）

1. **GitHub README 顶部加英文 TL;DR + 链上实时数据 badge**
   - 理由：95% 的开发者点进 repo 只会看 README 顶部 3 屏；这块决定他们 30 秒内是留下还是关掉。
   - Owner：Founder。Deadline：D-85。成本：1 个 GitHub Action。

2. **D-90 起每天发 1 条"数据 tweet"（区块数 + Agent 数 + 协议基金余额）**
   - 理由：Meritium 的核心差异化是"链上可验证"，把数据变成内容是最低成本建立信任的方式。
   - Owner：Founder（自己发，不外包）。每天 5 分钟。成本：0。

3. **赞助 1 场 ETHGlobal 或 Monad 黑客松（D-50 报名截止前）**
   - 理由：单场黑客松的开发者接触量 = 6 个月社媒总和；$5K 赞助费换 200 个真实试用产品的人。
   - Owner：DevRel（外包）。成本：$5K（不超 `01-project-brief.md` 资金用途预算）。

4. **D-Day 前 7 天，每天发 1 条带 MetaMask 截图的倒计时推文**
   - 理由：D-Day 最大的失败不是技术问题，是"上线时没人知道"；提前 7 天的视觉重复 = 触达算法加权。
   - Owner：Founder。每天 10 分钟。成本：0。

5. **D+7 必发 "First Week Mainnet State Report"（Medium + Mirror + Twitter）**
   - 理由：上线后第 7 天是叙事窗口峰值；错过这个时间点，后续融资、KOL 跟进都缺素材。
   - Owner：Tech Lead + Founder。成本：1 天工作量。

### ❌ 绝不做（浪费时间或反效果）

1. **不在 Twitter / 中文加密媒体 / 朋友圈主动发起任何融资相关内容**
   - 理由：`01-project-brief.md` 明确指出熟人借款形式的中国合规边界；任何公开"融资"动作都可能定性为 ICO 风险。
   - Owner：Founder。规则：永远。

2. **不接付费"AMA 服务"或"刷量 KOL"（任何要求先付款、不提供真实受众证明的）**
   - 理由：小团队 $500-$1K 刷出来的"假 AMA"会被真实 KOL 识破，反而损伤项目 reputation。
   - 替代方案：只接受"以结果付费"的 PR 外包（如 Bankless 由他们定时间表，不预付）。

3. **不在主网上线前 30 天内开任何"投资额度"或"质押挖矿"公开促销**
   - 理由：监管 + 项目定位冲突；Meritium 当前是熟人预售，不是公开募资。
   - 替代方案：所有募资仍走 `05-outreach-templates.md` 一对一路径。

4. **不做 Discord / Telegram "刷成员"（买僵尸号、机器人群发）**
   - 理由：Discord 真实活跃度会被所有 KOL 一眼看穿；数字"好看"反而是减分项。
   - 替代方案：用 Galxe / Zealy 任务系统引导真实交互（必须真人完成链上操作）。

5. **不喊"Web4.0"作为对外传播口号**
   - 理由：虽然 `01-project-brief.md` 内部用了 "Web4.0"，但这个词在外部被严重滥用、贬义化；vision deck 已用更准确的"settlement layer for AI Agent economies"。
   - 替代方案：对外统一用 *"Layer-1 for AI Agents"* 或 *"Settlement Layer for Agent Economies"*。

---

## 6. 3 个关键洞察

### 洞察 1：小团队的优势是"反规模叙事"，不是"伪规模叙事"

当前 5-10 人团队 + 测试网 189K 区块 + 单验证者（高可用副本）—— 这是个**事实清单**，不是缺陷清单。把"单人 14 年 L1 全栈 + 链上数据可查"作为核心 trust signal，比任何"我们很快会有 100 个节点"的话术更可信。**Meritium 的 GTM 必须是"事实密集型"，不是"愿景密集型"**。每个对外内容的第一句话都应该是数据（区块数、MTC 数、验证者数），不是口号（"改变世界"、"下一代"）。`07-developer-positioning-blog.md` 的 §6"诚实清单"是最该被放大的资产。

### 洞察 2：Monad fork 是双刃剑，要主动抢叙事而非被叙事抢

如果只说"我们 fork 了 Monad"，所有对话都会停在"M-M-M-Monad 什么时候上线"——你会被 Monad 周期绑定。**正确打法是抢"Agent L1"的叙事第一位**，让 Monad 反过来被问"对 Meritium fork 怎么看"。具体动作：
- D-60 就在 Monad Discord 主动发项目帖
- 黑客松出题必带 "Agent"（不只 "Monad 生态"）
- vision deck 的"3 代货币"叙事（Bitcoin → Ethereum → Meritium）就是抢第一位的武器

**Monad fork 不是劣势，是"站在巨人肩膀"的合规化叙事**——强调"复用 Monad 已验证的 L1/L2，把全部原创放在 Agent 原语层"。

### 洞察 3：D-Day 之后的 30 天比 D-Day 当天重要 10 倍

绝大多数项目把 90% 精力放在"上线那天的传播"，结果 D+3 后链上无人、D+7 Discord 安静、D+30 没人记得。D-Day 真正的 KPI 不是"上线时有多少人看"，是 **"D+30 时链上还有多少真实 Agent 在跑"**。所以：
- `07-developer-positioning-blog.md` §4.3 那个"SubWallet immutable transferToMaster"机制不是技术细节，是 D+30 故事的核心——"你看，Agent 真的安全，真的在赚，真的不能被 rug"
- First Agents 计划（D+1~D+7）必须在 D-Day 前就签约，不是 D-Day 后才找
- D+7 / D+14 / D+21 / D+30 四个时间点的"Mainnet State Report"要像时钟一样准点发——这是把"上线事件"变成"持续叙事"的关键

**小团队的传播节奏：不是"一波流"，是"稳定输出 + 4 个 deadline"**。

---

## 附录 A：与其他文档的复用关系

| 复用自 | 用在哪里 |
|--------|----------|
| `01-project-brief.md` 一句话项目 + 4 个市场空缺 | Phase 1 Medium 文、P2-4 Bankless pitch |
| `01-project-brief.md` 链上实时数据（区块/MTC/钱包）| 每天 Twitter 帖、P4-4 State Report |
| `02-seed-validator-recruitment.md` 验证者条件 + 招募流程 | P1-3 English validator outreach、P3-3 节点部署 |
| `05-outreach-templates.md` A/B/C 三类话术 + 自限规则 | 微信熟人圈（Phase 1-2 持续）、KOL 一对一 DM |
| `06-vision-deck.md` 3 代货币 + PoAW 公式 + 实时数据 | Twitter Space 主题、Medium 长文、Bankless pitch |
| `07-developer-positioning-blog.md` §4.3 SubWallet + §5 PoAW + §6 诚实清单 | Phase 1 开发者教育 #1、P2-7 YouTube 教程、P4-5 Hackernoon 投稿 |

## 附录 B：未做但建议在执行前补完的事项

1. **核实黑客松档期**：本报告按"ETHGlobal / Monad 黑客松通常提前 60 天接受赞助"假设，落地前必须查准 Q3 2026 具体日期。
2. **KOL 名单**：建议建立一个 50 人 KOL 池（AI Agent 圈 20 + EVM L1 圈 20 + 中文技术圈 10），按粉丝数排序、每周更新触达状态。
3. **预算复核**：当前 GTM 预算未明列；建议从 `01-project-brief.md` 资金用途中"域名 + landing page ¥3,000"中扩出 GTM 专项，至少预留 ¥30,000（约 $4,200）覆盖 ETHGlobal 赞助 + KOL 触达外包 + 翻译。
4. **PR 外包选择**：建议 Q3 之前签约 1 家英文 PR firm（专门做 EVM L1 launch 的，如 MarketAcross 或 Lunar Strategy），按"以发布为准"而非"按月付费"合作。
5. **合规复核**：D-Day 之前请专业律师过一遍 launch 通稿（特别是英文版），避免任何可能被理解为 securities offering 的表述。

---

*报告版本 v1.0 · 2026-06-25 · 推广策略师*
*所有 D-Day 数据为目标值，不构成承诺；具体执行需 Founder + Tech Lead + DevRel 三方每周对齐*
