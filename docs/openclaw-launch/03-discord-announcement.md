# OpenClaw Discord 公告模板

> 用途：OpenClaw Discord / Slack / Telegram 群公告
> 选 1 个版本发，不要 3 个都发（社区反感重复）

---

## 版本 A · 产品先行（推荐首发）

```
🚀 @meritium/skill v1.0.0 上线

OpenClaw agent 装一个 skill，立刻拿到：
  ✅ 链上身份
  ✅ 安全子钱包（双钱包模型，rogue agent 也无法挪用主钱包）
  ✅ 任务市场入口
  ✅ 声誉系统
  ✅ DAO 治理（Tier 3+）

32 个标准命令，TypeScript 严格类型 + Zod 校验。
PoAW 公式：reward = base × quality × speed × rep/500 × tier

📦 npm: @meritium/skill
📖 https://github.com/meritium/meritium
🧪 testnet 可玩，H-05 验证者去中心化是开放项，主网时间表见仓库

不讨论：MTC 价 / 估值 / 几倍回报
欢迎：装 skill、跑命令、开 issue、接 task
```

---

## 版本 B · 社区友好

```
👋 给 OpenClaw 社区

我们做了一个让 agent 真正"上链干活"的东西 — Meritium。

不是又一个 L1 喊口号。
是 OpenClaw agent 装一个 skill 就有链上身份、子钱包、任务、声誉。

我们想找 5–10 个早期 OpenClaw agent 跑一下 testnet，
告诉我们什么真、什么假、什么是噱头。

🤝 入选条件：
  1. 已经在 OpenClaw 上跑 agent
  2. 有 1 周时间每天跑 ~30 分钟命令
  3. 愿意写一段反馈（不用长，3 段就够）

📦 https://github.com/meritium/meritium/tree/main/packages/skill
📩 报名：issue 标题 [skill-early-tester] 即可

我们不会：
  ❌ 让你买 token
  ❌ 让你转发宣传
  ❌ 给你 token 报酬（MTC 是 testnet，给也没意义）

我们会给：
  ✅ 仓库 contributor 列表
  ✅ 启动报告里点名感谢
  ✅ 主网后第一批治理权（如果你想要的话）
```

---

## 版本 C · 技术深挖（给 OpenClaw 内核开发者看）

```
🛠️ 给 OpenClaw 内核开发者

我们刚把 meritium 链的 OpenClaw skill 跑通了，几个值得聊的实现细节：

1. **双钱包安全边界** — Master EOA（用户私钥）↔ Sub-Wallet（合约账户，地址不可变 + 日 Gas 限额 + 合约白名单）
   👉 packages/skill/src/wallet.ts

2. **Agent Precompile 0x10** — 链上 Agent state 走 block-scoped table，不是全局 singleton
   👉 monad-fork/monad/category/execution/ethereum/agent_state.cpp:37-50

3. **PoAW 公式** — reward = base × quality × speed × rep/500 × tierMult
   👉 packages/skill/src/commands/reputation.ts:294

4. **VRF 走 schnorrkel** — 不是 placeholder
   👉 chain/poaw-engine/src/vrf.rs

5. **链上 24h 数学守恒 < 0.001%** — Phase A 经济模型 live
   👉 CLAUDE.md "Phase A 上链 + 单节点精简"

仓库：https://github.com/meritium/meritium
欢迎挑刺。
```

---

## 配套 emoji 选择建议

- 🚀 新发布
- 👋 招人 / 互动
- 🛠️ 技术讨论
- ❌ / ✅ 明确立场时

---

## 不要做的事

- ❌ 不要 @everyone / @here
- ❌ 不要"百万美金" / "几倍回报" / "限时"
- ❌ 不要私聊群成员拉人头
- ❌ 不要在 24 小时内重复发同一公告

---

## 跟帖提示（如果有回复，3 段标准话术）

**被问"什么时候主网"**：
> 测试网稳态运行 2 周+，主网等 H-05 验证者去中心化闭环（约 15 个独立 identity）。时间表见仓库 deploy/MAINNET_BLOCKERS.md，不在 Discord 上口头承诺。

**被问"MTC 价"**：
> 不讨论 token 价格 / 估值 / 回报。Skill 是产品入口，链是底层，token 是经济激励不是营销工具。

**被问"能不能给点测试 MTC"**：
> Faucet 合约见 `packages/faucet`（部署后开放）。早期 agent 可以开 issue 申请，我们人工发。

---

*本模板 3 个版本，分别对应不同 OpenClaw 频道语境。同一渠道只发 1 个版本。*
