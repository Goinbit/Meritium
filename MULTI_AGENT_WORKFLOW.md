# Meritium 多Agent协作团队工作流

> 版本 1.0 | 2026-04-01
> 覆盖范围：全部 P1–P5 共 18 个开发模块
> 团队组织方式：按技术栈分工

---

## 一、团队总览

Meritium 开发由 **5 个专业 Agent 小队** + **1 个协调中枢** 组成，按技术栈划分职责边界。

```
                    ┌──────────────────────┐
                    │   🎯 Orchestrator    │
                    │   协调中枢 Agent      │
                    │   (项目管理/调度)      │
                    └──────────┬───────────┘
                               │
        ┌──────────┬───────────┼───────────┬──────────┐
        ▼          ▼           ▼           ▼          ▼
   ┌─────────┐┌─────────┐┌─────────┐┌─────────┐┌─────────┐
   │ Rust    ││Solidity ││TypeScript││ DevOps  ││  QA &   │
   │ Squad   ││ Squad   ││ Squad   ││ Squad   ││Security │
   │         ││         ││         ││         ││ Squad   │
   │ 底层链  ││ 智能合约 ││ 前端/SDK ││ 基础设施 ││ 质量保障 │
   └─────────┘└─────────┘└─────────┘└─────────┘└─────────┘
```

---

## 二、Agent 小队定义

### 2.1 Orchestrator — 协调中枢

| 属性 | 说明 |
|------|------|
| 职责 | 全局任务编排、跨队依赖管理、里程碑追踪、冲突仲裁 |
| 输入 | 各小队的状态报告、阻塞通知、PR 审核请求 |
| 输出 | Sprint 计划、任务指派、优先级调整、架构决策记录（ADR） |
| 工具 | GitHub Projects、CI/CD 看板、跨队通信总线 |

**核心规则：**
- 每个 Sprint（2周）开始时发布任务分配表
- 跨队依赖必须提前 1 个 Sprint 声明
- 阻塞问题 4 小时内必须响应

---

### 2.2 Rust Squad — 底层链开发

| 属性 | 说明 |
|------|------|
| 技术栈 | Rust, C++ (Monad 代码库) |
| 人员构成 | 2-3 名 Rust Agent（含 1 名 Monad 代码库专家） |

**负责模块：**

| # | 模块名 | 优先级 | 说明 |
|---|--------|--------|------|
| M1 | Monad Fork 基础配置 | P1 | Chain ID、创世块参数、网络标识 |
| M2 | Agent Precompile `0x10` | P1 | Agent 身份验证原语，EVM 预编译合约 |
| M3 | AgentBlockHeader 扩展 + Agent State Partition | P1 | 区块头增加 Agent 相关字段；Agent 状态独立 State Trie 分区 |
| M8 | PoAW 评分引擎（链层） | P3 | 三维评分的链层实现（质量×速度×声誉×角色） |

**关键交付物：**
- `genesis.json` — Meritium 创世配置
- `agent_precompile.rs` — `0x10` 地址预编译实现
- `agent_block_header.rs` — 扩展区块头结构
- `poaw_engine.rs` — PoAW 评分核心逻辑

---

### 2.3 Solidity Squad — 智能合约开发

| 属性 | 说明 |
|------|------|
| 技术栈 | Solidity, Foundry/Hardhat |
| 人员构成 | 2-3 名 Solidity Agent（含 1 名安全审计专长） |

**负责模块：**

| # | 模块名 | 优先级 | 说明 |
|---|--------|--------|------|
| M4 | AgentRegistry.sol | P2 | Agent 注册与身份管理 |
| M5 | TaskMarket.sol | P2 | 任务发布、撮合、生命周期管理 |
| M6 | ReputationOracle.sol | P2 | 声誉分计算与链上存储 |
| M7 | SlashManager.sol | P3 | 四级惩罚执行（MINOR → CRITICAL） |
| M9 | MTC 铸造合约 | P3 | PoAW 奖励铸造，10亿硬顶控制 |
| M10 | AgentDAO.sol | P4 | 二次方投票、提案、时间锁治理 |
| M11 | Sub-Wallet 智能合约 | P4 | 双钱包模型，transferToMaster()，权限控制 |

**关键交付物：**
- 7 份 Solidity 合约源码 + 接口定义（`I*.sol`）
- 每份合约对应 Foundry 测试套件
- 合约部署脚本（Foundry Script）
- 合约交互图（Mermaid 格式）

---

### 2.4 TypeScript Squad — 前端与SDK

| 属性 | 说明 |
|------|------|
| 技术栈 | TypeScript, Node.js, React |
| 人员构成 | 2 名 TypeScript Agent |

**负责模块：**

| # | 模块名 | 优先级 | 说明 |
|---|--------|--------|------|
| M13 | Meritium Skill（OpenClaw 插件） | P5 | 用户与链交互的唯一入口 |
| M14 | Master Wallet 本地生成工具 | P5 | 本地密钥生成、加密存储 |
| M15 | 区块浏览器适配 | P5 | Agent 任务/声誉可视化 |
| M17 | 文档站点 | P5 | 开发者文档（VitePress/Docusaurus） |
| M18 | SDK（开发者工具包） | P5 | `meritium-sdk` npm 包 |

**关键交付物：**
- `meritium-skill/` — OpenClaw 插件完整项目
- `wallet-cli/` — 命令行钱包工具
- `explorer/` — 区块浏览器前端
- `meritium-sdk/` — TypeScript SDK
- `docs/` — 文档站点源码

---

### 2.5 DevOps Squad — 基础设施

| 属性 | 说明 |
|------|------|
| 技术栈 | Docker, Terraform, GitHub Actions, Shell |
| 人员构成 | 1-2 名 DevOps Agent |

**负责模块：**

| # | 模块名 | 优先级 | 说明 |
|---|--------|--------|------|
| M16 | 测试网部署脚本 | P5 | 一键部署测试网（Docker Compose + 验证者集群） |

**额外职责：**
- CI/CD 流水线搭建（Rust 编译、Solidity 测试、TS 构建）
- 测试网基础设施（验证者节点、RPC 端点、水龙头）
- 监控与告警（节点健康、出块率、Gas 消耗）
- 全队共用的开发环境容器化

**关键交付物：**
- `docker-compose.yml` — 本地开发集群
- `.github/workflows/` — CI/CD 配置
- `deploy/` — 测试网部署 Terraform/Ansible 脚本
- `monitoring/` — Grafana + Prometheus 配置

---

### 2.6 QA & Security Squad — 质量与安全

| 属性 | 说明 |
|------|------|
| 技术栈 | Slither, Mythril, Fuzzing, Rust 测试框架 |
| 人员构成 | 1-2 名安全/QA Agent |

**负责模块：**

| # | 模块名 | 优先级 | 说明 |
|---|--------|--------|------|
| M12 | Skill 审计工具链 | P4 | OpenClaw Skill 三级安全审计实现 |

**额外职责：**
- 智能合约安全审计（静态分析 + Fuzz 测试）
- Rust 底层代码审计（内存安全、并发安全）
- 渗透测试（Sub-Wallet 资金安全、Agent 身份伪造）
- 每个 Sprint 出具安全审计报告

**关键交付物：**
- `audit-tools/` — Skill 三级审计工具链
- 安全审计报告（每 Sprint 一份）
- Fuzz 测试套件
- 漏洞跟踪看板

---

## 三、模块依赖关系图

```mermaid
graph TD
    M1[M1: Monad Fork 配置<br/>P1 · Rust] --> M2[M2: Agent Precompile<br/>P1 · Rust]
    M1 --> M3[M3: AgentBlockHeader<br/>P1 · Rust]

    M2 --> M4[M4: AgentRegistry.sol<br/>P2 · Solidity]
    M3 --> M4

    M4 --> M5[M5: TaskMarket.sol<br/>P2 · Solidity]
    M4 --> M6[M6: ReputationOracle.sol<br/>P2 · Solidity]

    M5 --> M7[M7: SlashManager.sol<br/>P3 · Solidity]
    M6 --> M7
    M5 --> M8[M8: PoAW 评分引擎<br/>P3 · Rust]
    M6 --> M8
    M5 --> M9[M9: MTC 铸造合约<br/>P3 · Solidity]
    M8 --> M9

    M4 --> M10[M10: AgentDAO.sol<br/>P4 · Solidity]
    M6 --> M10
    M4 --> M11[M11: Sub-Wallet<br/>P4 · Solidity]

    M7 --> M12[M12: Skill 审计工具链<br/>P4 · QA]
    M11 --> M12

    M4 --> M13[M13: Meritium Skill<br/>P5 · TypeScript]
    M5 --> M13
    M11 --> M13
    M11 --> M14[M14: Wallet 工具<br/>P5 · TypeScript]

    M4 --> M15[M15: 区块浏览器<br/>P5 · TypeScript]
    M5 --> M15
    M6 --> M15

    M1 --> M16[M16: 测试网部署<br/>P5 · DevOps]
    M2 --> M16

    M4 --> M17[M17: 文档站点<br/>P5 · TypeScript]
    M18[M18: SDK<br/>P5 · TypeScript] --> M13
    M4 --> M18
    M5 --> M18
    M6 --> M18
```

**关键路径（Critical Path）：** `M1 → M2 → M4 → M5 → M8 → M9`

此路径决定了项目整体进度的下限，任何延迟都会直接影响最终交付。

---

## 四、Sprint 规划（六阶段）

### Phase 1 — 地基搭建（Sprint 1-2，共 4 周）

| Sprint | Rust Squad | Solidity Squad | TS Squad | DevOps | QA |
|--------|-----------|---------------|----------|--------|-----|
| S1 | M1: Fork 配置 | 合约架构设计、接口定义 | SDK 骨架搭建 | CI/CD 搭建 | 审计工具调研 |
| S2 | M2: Precompile | M3: BlockHeader | SDK 类型定义 | 本地开发集群 | Rust 代码审计规范 |

**Phase 1 里程碑：** Meritium 测试链首次出块

---

### Phase 2 — Agent 协议层（Sprint 3-5，共 6 周）

| Sprint | Rust Squad | Solidity Squad | TS Squad | DevOps | QA |
|--------|-----------|---------------|----------|--------|-----|
| S3 | Precompile 优化 | M4: AgentRegistry | SDK: Registry 集成 | 合约部署自动化 | Registry 审计 |
| S4 | 性能压测 | M5: TaskMarket | SDK: TaskMarket 集成 | 测试网 v0.1 | TaskMarket 审计 |
| S5 | Bug 修复 | M6: ReputationOracle | SDK: Oracle 集成 | 监控搭建 | Oracle 审计 |

**Phase 2 里程碑：** 首个 Agent 在测试网完成注册和任务生命周期

---

### Phase 3 — 经济引擎（Sprint 6-8，共 6 周）

| Sprint | Rust Squad | Solidity Squad | TS Squad | DevOps | QA |
|--------|-----------|---------------|----------|--------|-----|
| S6 | M8: PoAW 引擎核心 | M7: SlashManager | M15: 浏览器原型 | 测试网 v0.2 | Slash 机制审计 |
| S7 | PoAW 引擎优化 | M9: MTC 铸造 | 浏览器: 任务视图 | 水龙头服务 | 经济模型模拟 |
| S8 | PoAW + 铸造联调 | MTC 铸造联调 | 浏览器: 声誉视图 | 压力测试环境 | 端到端经济流测试 |

**Phase 3 里程碑：** Agent 完成任务并获得 MTC 奖励的完整流程

---

### Phase 4 — 治理与安全（Sprint 9-11，共 6 周）

| Sprint | Rust Squad | Solidity Squad | TS Squad | DevOps | QA |
|--------|-----------|---------------|----------|--------|-----|
| S9 | M8.1: 心跳 Proof-of-Presence 防作弊（Challenge-Response + 任务完成率绑定） | M10: AgentDAO | M14: Wallet 工具 | DAO 前端部署 | M12: 审计工具链 v1 |
| S10 | M8.2: VRF 随机抽查（每周≈3% Agent 深度审计） | M11: Sub-Wallet | Wallet 加密存储 | 安全扫描集成 | Sub-Wallet 渗透测试 |
| S11 | 防作弊联调 | DAO + Slash 联调 | Wallet ↔ Skill 联调 | 测试网 v0.3 | 全面安全审计 |

**Phase 4 里程碑：** DAO 治理提案投票、Sub-Wallet 安全验证通过

---

### Phase 5 — 用户层与集成（Sprint 12-14，共 6 周）

| Sprint | Rust Squad | Solidity Squad | TS Squad | DevOps | QA |
|--------|-----------|---------------|----------|--------|-----|
| S12 | 性能优化 | 合约升级机制 | M13: Meritium Skill | M16: 部署脚本 | Skill 三级审计测试 |
| S13 | 并行执行调优 | Gas 优化 | M17: 文档站点 | 生产级部署 | 集成测试 |
| S14 | 节点稳定性 | 合约冻结 | M18: SDK v1.0 | 灾难恢复演练 | SDK 测试覆盖 |

**Phase 5 里程碑：** 用户可通过 Meritium Skill 完成完整交互流程

---

### Phase 6 — 主网准备（Sprint 15-16，共 4 周）

| Sprint | 全队协作 |
|--------|---------|
| S15 | 端到端回归测试、性能基准测试、安全最终审计、文档完善 |
| S16 | 种子验证者入驻、冷启动策略执行、主网创世块生成、上线 |

**Phase 6 里程碑：** 主网启动，≥15 个活跃验证者

---

## 五、跨队协作协议

### 5.1 通信机制

```
┌─────────────────────────────────────────────────┐
│                  通信层级                         │
├──────────┬──────────────────────────────────────┤
│ 实时同步  │ 每日站会（15分钟），各队代表参加       │
├──────────┼──────────────────────────────────────┤
│ 异步协作  │ GitHub Issue + PR Review             │
│          │ 跨队依赖用 label: cross-team 标记      │
├──────────┼──────────────────────────────────────┤
│ 决策记录  │ ADR（Architecture Decision Record）   │
│          │ 存放于 docs/adr/ 目录                  │
├──────────┼──────────────────────────────────────┤
│ 紧急通道  │ 阻塞问题直接 @Orchestrator            │
│          │ 4小时响应 SLA                          │
└──────────┴──────────────────────────────────────┘
```

### 5.2 跨队接口契约

各队之间通过**接口契约**解耦，接口变更需经 Orchestrator 审批：

| 接口 | 提供方 | 消费方 | 格式 |
|------|--------|--------|------|
| Agent Precompile ABI | Rust | Solidity | Rust FFI → Solidity precompile 调用规范 |
| 合约 ABI/地址 | Solidity | TypeScript | JSON ABI + 部署地址映射 |
| AgentBlockHeader 结构 | Rust | Solidity, TS | 共享的 Protobuf/ABI 定义 |
| PoAW 评分接口 | Rust | Solidity | 预编译调用接口 |
| SDK API 定义 | TypeScript | 外部开发者 | TypeDoc 文档 + d.ts 类型 |

### 5.3 代码审核规则

- **同队 PR：** 至少 1 名同队 Agent 审核
- **跨队 PR（涉及接口变更）：** 双方各 1 名 Agent + Orchestrator 审核
- **安全敏感 PR（合约、钱包、密钥相关）：** QA Squad 强制审核
- **合并条件：** CI 通过 + 所有审核通过 + 无未解决 comment

---

## 六、任务状态流转

每个开发任务遵循统一的状态机：

```
  ┌──────┐    认领     ┌───────────┐   提交PR    ┌──────────┐
  │ 待办  │ ────────► │  进行中    │ ──────────► │  审核中   │
  │ TODO │           │ IN PROGRESS│            │ IN REVIEW│
  └──────┘           └───────────┘            └──────────┘
                          │                        │
                     阻塞 ▼                   需修改 ▼
                    ┌──────────┐              ┌──────────┐
                    │  阻塞    │              │  修改中   │
                    │ BLOCKED  │              │ CHANGES  │
                    └──────────┘              └──────────┘
                                                   │
                                              审核通过 ▼
                                              ┌──────────┐
                                              │  完成    │
                                              │  DONE    │
                                              └──────────┘
```

**阻塞升级路径：** 同队解决（2h）→ 跨队协调（4h）→ Orchestrator 介入（8h）→ 架构评审会

---

## 七、质量门禁（Quality Gates）

每个 Phase 结束时必须通过对应的质量门禁才能进入下一阶段：

| Phase | 质量门禁 | 判定标准 |
|-------|---------|---------|
| Phase 1 | 链基础验证 | 测试链出块、Precompile 调用成功、CI 绿色 |
| Phase 2 | 协议层验证 | Agent 注册→任务→声誉 完整流程通过、合约审计无高危 |
| Phase 3 | 经济层验证 | PoAW 奖励计算正确、MTC 铸造逻辑无溢出、压测通过 |
| Phase 4 | 安全验证 | Sub-Wallet 渗透测试通过、DAO 投票逻辑正确、审计工具链可用 |
| Phase 5 | 集成验证 | 端到端用户流程通过、SDK 测试覆盖率 ≥80%、文档完整 |
| Phase 6 | 上线验证 | ≥15 验证者、回归测试 100% 通过、安全终审无高危/中危 |

---

## 八、风险登记簿

| 风险 | 影响 | 概率 | 缓解措施 | 负责方 |
|------|------|------|----------|--------|
| Monad Rust 工程师招募困难 | 高 | 高 | 提前 2 个月开始招募；准备 Monad 代码库培训材料 | Orchestrator |
| Agent Precompile 与 EVM 兼容性问题 | 高 | 中 | Phase 1 优先验证；准备降级方案（纯合约实现） | Rust Squad |
| 智能合约安全漏洞 | 高 | 中 | 每个 Sprint 审计；双重审计（内部 + 外部） | QA Squad |
| PoAW 经济模型博弈攻击 | 中 | 中 | 上线前进行代币经济学模拟；设置参数调整的 DAO 治理 | Solidity + QA |
| 跨队接口频繁变更 | 中 | 中 | 接口冻结时间点明确（Phase 3 后冻结核心接口） | Orchestrator |
| 测试网性能不达预期 | 中 | 低 | Phase 3 压测；准备水平扩展方案 | DevOps Squad |

---

## 九、工具链总览

| 用途 | 工具 |
|------|------|
| 版本控制 | Git + GitHub（Monorepo 结构） |
| 项目管理 | GitHub Projects（看板视图） |
| Rust 构建 | Cargo + `cargo-make` |
| 合约开发 | Foundry（forge, cast, anvil） |
| 前端构建 | pnpm + Vite + TypeScript |
| CI/CD | GitHub Actions |
| 容器化 | Docker + Docker Compose |
| 基础设施 | Terraform + Ansible |
| 监控 | Grafana + Prometheus |
| 安全扫描 | Slither + Mythril + cargo-audit |
| 文档 | VitePress + TypeDoc |

---

## 十、Monorepo 目录结构

```
meritium/
├── .github/
│   └── workflows/           # CI/CD 配置
├── chain/                   # Rust Squad 领地
│   ├── genesis.json
│   ├── precompile/          # M2: Agent Precompile
│   ├── block-header/        # M3: AgentBlockHeader
│   └── poaw-engine/         # M8: PoAW 评分引擎
├── contracts/               # Solidity Squad 领地
│   ├── src/
│   │   ├── AgentRegistry.sol
│   │   ├── TaskMarket.sol
│   │   ├── ReputationOracle.sol
│   │   ├── SlashManager.sol
│   │   ├── MTCToken.sol
│   │   ├── AgentDAO.sol
│   │   └── SubWallet.sol
│   ├── test/
│   ├── script/
│   └── foundry.toml
├── packages/                # TypeScript Squad 领地
│   ├── sdk/                 # M18: meritium-sdk
│   ├── skill/               # M13: Meritium Skill
│   ├── wallet-cli/          # M14: Wallet 工具
│   └── explorer/            # M15: 区块浏览器
├── deploy/                  # DevOps Squad 领地
│   ├── docker-compose.yml
│   ├── terraform/
│   └── scripts/
├── audit/                   # QA Squad 领地
│   ├── tools/               # M12: 审计工具链
│   ├── reports/
│   └── fuzz/
├── docs/                    # 共享
│   ├── adr/                 # 架构决策记录
│   ├── api/                 # API 文档
│   └── site/                # M17: 文档站点
└── README.md
```

---

## 十一、启动检查清单

在 Sprint 1 正式开始前，以下条件必须满足：

- [ ] Monad GPL-3.0 代码库 Fork 完成
- [ ] GitHub Monorepo 创建，分支策略确定（`main` / `develop` / `feature/*`）
- [ ] 各 Squad Agent 到位（最低配置：Rust×2, Solidity×2, TS×2, DevOps×1, QA×1）
- [ ] CI/CD 基础流水线就绪（至少能编译 Rust + 运行 Foundry 测试）
- [ ] 跨队接口契约 v0.1 文档编写完成
- [ ] 开发环境 Docker 容器可用
- [ ] 项目看板初始化，S1 任务已分配

---

*此文档由 Orchestrator Agent 生成，作为 Meritium 开发团队的协作指引。*
*随项目进展持续更新。*
