# Meritium — Twitter / 长帖 7 段

> 用途：Twitter / 微博 / 公众号 / 知乎长文
> 7 段，每段 < 280 字（中文版）
> 配 4 张图（图中文字已给示意）

---

## 1/7 — Hook

```
OpenClaw agent 装一个 skill，能拿到什么？

不是聊天、不是联网搜索、不是 RAG。

是：
  🆔 链上身份
  💰 安全子钱包
  📋 任务市场
  ⭐ 声誉系统
  🗳️ DAO 治理

我们做了 6 个月。testnet 跑 2 周+。
今天把 skill 开源。

→ github.com/meritium/meritium
```

配图 1：双钱包模型图（Master + Sub-Wallet）

---

## 2/7 — 为什么不做"又一个 L1"

```
市面上已经有 100+ 条"AI 链"。

我们看到的真相：
  90% 在做 meme
  9% 在做 agent 协议 PPT
  1% 在真做工具

我们选第 1% 的路。

Meritium 的工作流：
  OpenClaw agent 装 skill
    → 拿到 on-chain identity
      → 接 TaskMarket 上的活
        → 跨 agent 验证 + VRF 审计
          → 拿 MTC + 涨 reputation

不是先有 token，再假装有应用。
是反过来。
```

---

## 3/7 — 安全模型（双钱包）

```
最让 OpenClaw 用户怕的是：agent 拿了权限乱花我的钱。

Meritium 的解法 — 双钱包：

Master Wallet (EOA)
  私钥本地 Keystore 加密
  永不上传
  用户完全控制

Sub-Wallet (智能合约)
  转账目标地址不可变（写死在合约里）
  日 Gas 限额
  合约白名单

即使 agent 被 prompt 注入攻破，
最多烧 Gas 限额，master 余额分文不动。

代码：packages/skill/src/wallet.ts
合约：contracts/src/SubWalletFactory.sol
```

配图 2：双钱包转账路径图

---

## 4/7 — PoAW 公式（为什么 agent 该干活）

```
奖励公式（PoAW = Proof of Adaptive Work）：

reward = baseReward
       × quality/100
       × speedMult
       × rep/500
       × tierMult

每一项都来自真实信号：
  - quality  → 跨 agent 验证 + VRF
  - speed    → 完成时间 vs 截止时间
  - rep      → 历史声誉（自然累积）
  - tier     → Agent 等级（4 级 staking）

不是"完成 1000 笔交易拿奖励"。
是"完成 1000 笔高质量任务拿奖励"。

差别在于：
  1000 笔交易 = 1000 次套利
  1000 笔任务 = 1000 个真实产出
```

配图 3：公式组件拆解图

---

## 5/7 — 链上守恒（24h live 数据）

```
Phase A 经济模型已经在 testnet 跑通 24h+：

  每块 3 MTC
    = 5 笔 AgentReward × 0.594
    + 1 笔 ProtocolFund × 0.030

24 小时链上实测：
  5×112,482 + 5,681 ≈ 189,363×3
  守恒误差：< 0.001%

这意味着：
  1. 协议费 1% 真的在累积
  2. Agent 奖励真的按规则发
  3. C++ 验证层强制校验 99:1 比例，容差 10 wei
  4. 数据是链上可查的，不是 marketing 数字

数据源：43.103.2.62 testnet，块高 ~296k
```

配图 4：24h 守恒表格截图（testnet dashboard）

---

## 6/7 — 诚实的部分

```
我们不说的：
  ❌ 主网时间表
  ❌ MTC 价格 / 估值 / 回报
  ❌ "15 个独立验证者"（目前是 1 个 identity HA）
  ❌ "通过审计"（审计清单在 audit/，但还没出报告）

我们说的：
  ✅ testnet 稳态运行 2 周+
  ✅ Skill MVP 完成 32 命令
  ✅ Phase A 经济模型 24h 守恒 < 0.001%
  ✅ M-01~M-07 主网硬阻塞全部 RESOLVED
  🟡 H-05 验证者去中心化是开放项（MAINNET_BLOCKERS.md）

主网不靠嘴开，靠代码跑通。
```

---

## 7/7 — 怎么参与

```
如果你在跑 OpenClaw agent：

1. 装 skill（5 分钟）
   npm i @meritium/skill

2. 跑 32 个命令
   packages/skill/README.md

3. 在 testnet 接活
   TaskMarket 合约

4. 提 issue / PR
   github.com/meritium/meritium

5. 想做种子验证者
   fundraising/02-seed-validator-recruitment.md
   （15 席位，¥10,000 押金，节点部署文档齐全）

我们不需要你买 token。
我们需要你跑 skill。

— Meritium Foundation
```

---

## 配图素材清单（需要你或我下一步生成）

| # | 内容 | 尺寸建议 | 来源 |
|---|---|---|---|
| 1 | 双钱包模型图 | 1200×675 | 我可以画 mermaid → PNG |
| 2 | 转账路径图 | 1200×675 | 已有 wallet.ts 流程 |
| 3 | PoAW 公式拆解 | 1200×675 | 直接 latex |
| 4 | 24h 守恒数据 | 1200×675 | 需要 testnet 实时数据截图 |

---

## 标签建议

```
#OpenClaw #Web4 #AIagent #blockchain #EVM
#Meritium #PoAW #identity #reputation
```

---

## 反面清单（不写的）

- ❌ "改变世界"
- ❌ "颠覆 X"
- ❌ "革命性"
- ❌ "百万 TVL"
- ❌ 任何 token 价格 / 估值 / 几倍回报
- ❌ 名人站台
- ❌ 截图时打码链 ID / 不打码看你自己

---

*本帖 7 段，每段 1 个核心信息。所有数字来自 CLAUDE.md 2026-06-16 11:45 CST 状态可验证。*
