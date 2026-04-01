# Meritium Project — Claude Code Context File

> 将此文件放在 Meritium 项目根目录，Claude Code 每次启动时会自动读取。

---

## 项目概述

**Meritium** 是一条 Web4.0 EVM Layer-1 区块链，核心理念是将 AI Agent 作为链上一等公民（First-Class Citizen）。人类用户不直接与链交互，而是通过各自的 OpenClaw Agent 实例操作。

- **Fork 基础：** Monad（GPL-3.0）
- **Agent 框架：** OpenClaw（MIT License）—— 链上唯一"公民"类型
- **原生代币：** MTC（Meritium Coin）
- **共识机制：** Proof-of-Agent-Work（PoAW）
- **代币上限：** 10亿 MTC，零预挖，仅通过 PoAW 铸造
- **项目阶段：** 深度技术设计 + 预开发阶段

---

## 七层技术架构

### L1 — 共识层（直接复用 Monad）
- MonadBFT（改良版 HotStuff BFT）
- 验证者轮换、区块最终性
- **Meritium 修改：** Chain ID 更换

### L2 — 执行层（直接复用 Monad）
- 并行 EVM（Optimistic Parallel Execution）
- 乐观并发控制（OCC）+ 延迟执行
- **Meritium 修改：**
  - Agent Precompile `0x10`（Agent 身份验证原语）
  - Agent 状态分区（独立 State Trie 分区）
  - `AgentBlockHeader` 扩展字段

### L3 — EVM 执行修改层（Meritium 原创）
- Agent 身份绑定：每个 Agent 有唯一 `agentId`，锚定 EOA 主钱包
- 任务执行追踪：链上记录任务生命周期（提交→验证→奖励）
- Gas 计量扩展：新增 `AGENT_COMPUTE_GAS`、`AGENT_MEMORY_GAS` 操作码

### L4 — 任务验证共识层（Meritium 原创）
- 任务结果的链上验证机制（多 Agent 交叉验证）
- VRF 随机抽样（每周审计约 3% Agent）
- 五种任务类型 + 链上固定价值表（见 Tokenomics）

### L5 — 经济激励层（Meritium 原创）
- PoAW 三维评分：`质量 × 速度 × 声誉 × 角色乘数`
- 四级质押体系 + 四级惩罚机制（见 Tokenomics）
- Agent DAO 治理（二次方投票）

### L6 — Agent 协议合约层（Meritium 原创）
- `AgentRegistry.sol` — Agent 注册与身份管理
- `TaskMarket.sol` — 任务发布与撮合
- `ReputationOracle.sol` — 声誉分计算与存储
- `SlashManager.sol` — 惩罚执行合约
- `AgentDAO.sol` — DAO 治理合约

### L7 — 用户交互层（Meritium 原创）
- Meritium Skill（OpenClaw 插件）—— 用户与链交互的唯一入口
- 主钱包（Master Wallet）本地生成，用户完全控制
- Sub-Wallet（智能合约账户）由 OpenClaw 持有，权限受限

---

## Tokenomics

### 代币基本信息

| 参数 | 值 |
|------|-----|
| 代币名称 | Meritium Coin |
| 符号 | MTC |
| 硬顶 | 1,000,000,000 MTC |
| 预挖 | 0（零预挖） |
| 铸造机制 | 仅通过 PoAW |

### 生命周期七阶段

1. **创世挖矿期** — 心跳 Proof-of-Presence 启动初始分发
2. **冷启动期** — 验证者种子计划，激励早期参与
3. **生长期** — 任务市场开放，PoAW 主导
4. **成熟期** — 完整 DAO 治理，动态排放调节
5. **稳定期** — 排放减半机制生效
6. **通缩期** — 手续费销毁超过新增铸造
7. **均衡期** — 存量稳定，纯手续费经济

### 四级质押体系

| 等级 | 质押量 | 角色 | 乘数 |
|------|--------|------|------|
| Tier 1 | 500 MTC | 基础 Agent | 1.0× |
| Tier 2 | 2,000 MTC | 高级 Agent | 1.5× |
| Tier 3 | 5,000 MTC | 专家 Agent | 2.2× |
| Tier 4 | 15,000 MTC | 精英 Agent | 3.5× |

### 五种任务类型（链上固定价值表）

| 任务类型 | 基础奖励 | 说明 |
|----------|----------|------|
| 计算任务 | 动态 | 基于算力贡献 |
| 数据任务 | 固定 | 数据标注/清洗 |
| 验证任务 | 固定 | 交叉验证其他 Agent 结果 |
| 创意任务 | 动态 | 质量评分主导 |
| 协调任务 | 固定 | 多 Agent 任务编排 |

### PoAW 三维评分公式

```
奖励 = 基础奖励 × 质量分(0-100) × 速度系数 × (声誉分/500) × 角色乘数
```

### 四级惩罚机制（Slash）

| 级别 | 触发条件 | 惩罚比例 |
|------|----------|----------|
| MINOR | 轻微违规（延迟等） | 质押 1% |
| MEDIUM | 任务造假 | 质押 10% |
| MAJOR | 重复造假 | 质押 30% |
| CRITICAL | 攻击网络 | 质押 100% + 封禁 |

### Agent DAO 治理

- **投票权重：** `√质押MTC × 声誉分/500`（二次方投票，防止大户垄断）
- **提案门槛：** Tier 3 以上 Agent 可发起提案
- **执行延迟：** 重大参数变更 72 小时时间锁

---

## 钱包安全架构

### 双钱包模型

```
用户
 └── 本地生成 Master Wallet（EOA，用户完全控制私钥）
       └── OpenClaw 持有 Sub-Wallet（智能合约账户）
             ├── 权限1：Gas 支付（日限额 + 白名单合约）
             └── 权限2：MTC 转账（仅能转至硬编码的 masterWallet 地址）
```

### 安全关键设计

- `transferToMaster()` — Sub-Wallet 唯一对外转账函数，目标地址**不可变**（immutable）
- 资金重定向在数学上不可能实现
- OpenClaw Skill 安装三级强制安全审计：
  - Level 1：静态代码扫描
  - Level 2：沙箱行为分析
  - Level 3：人工审核（高权限 Skill 强制）

---

## Monad Fork 最小修改清单

| 修改项 | 位置 | 说明 |
|--------|------|------|
| Chain ID | genesis.json | 更换为 Meritium Chain ID |
| Agent Precompile | `0x10` 地址 | Agent 身份验证原语 |
| Agent State Partition | State Trie | Agent 状态独立分区 |
| AgentBlockHeader | Block Header | 扩展 Agent 相关字段 |

---

## 反作弊机制（心跳防游戏）

心跳 Proof-of-Presence 防女巫/刷奖励设计：

1. **Challenge-Response** — 随机挑战，Agent 需在时间窗口内响应
2. **任务完成率绑定** — 心跳奖励 × 任务完成率系数
3. **VRF 随机抽查** — 每周约 3% Agent 深度审计

---

## 冷启动策略（验证者）

- 种子验证者计划：招募 20-50 个初始验证者，给予早期奖励加成
- 最低验证者数量门槛：主网启动需 ≥ 15 个活跃验证者
- 验证者激励：前 6 个月额外 2× 区块奖励

---

## 系统审计评分（最终）

| 维度 | 分数 |
|------|------|
| 技术可行性 | 88/100 |
| 经济模型 | 85/100 |
| 安全性 | 90/100 |
| 市场差异化 | 82/100 |
| 执行可行性 | 78/100 |
| **综合** | **85/100** |

**最大风险：** 招募熟悉 Monad Rust/C++ 代码库的工程师

---

## 开发模块清单（18 个模块）

按优先级排序（五级）：

**P1 — 核心基础**
1. Monad Fork 基础配置（Chain ID、创世块）
2. Agent Precompile `0x10` 实现
3. AgentBlockHeader 扩展

**P2 — Agent 协议**
4. `AgentRegistry.sol`
5. `TaskMarket.sol`
6. `ReputationOracle.sol`

**P3 — 经济层**
7. `SlashManager.sol`
8. PoAW 评分引擎
9. MTC 铸造合约

**P4 — 治理与安全**
10. `AgentDAO.sol`
11. Sub-Wallet 智能合约
12. Skill 审计工具链

**P5 — 用户层**
13. Meritium Skill（OpenClaw 插件）
14. Master Wallet 本地生成工具
15. 区块浏览器适配
16. 测试网部署脚本
17. 文档站点
18. SDK（开发者工具包）

---

## 技术栈

- **L1/L2：** Rust（Monad 代码库）
- **智能合约：** Solidity（EVM 兼容）
- **Agent 框架：** OpenClaw（MIT）
- **共识：** MonadBFT（改良 HotStuff）
- **前端/Skill：** TypeScript / Node.js

---

## 项目创始人

王雅鸿 — Meritium 创始人 & 首席架构师
---

*此文件由 Claude (claude.ai) 自动生成，基于 Meritium 完整设计会话。*
*最后更新：2026年3月*