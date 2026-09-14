# Meritium 合约模块安全基线报告（2026-04-14）

## 1. 范围与方法

- 范围：`contracts/src` 核心模块
  - `AgentRegistry`
  - `TaskMarket`
  - `ReputationOracle`
  - `AgentDAO`
  - `SlashManager`
  - `MTCToken`
  - `SubWallet` / `SubWalletFactory`
- 方法：
  - 代码静态审查（权限、状态机、资金流、边界条件）
  - 与当前测试基线交叉验证（`forge test` 全绿）
  - 业务逻辑与链下兼容性检查（SDK/运维场景）

---

## 2. 模块级分析

### 2.1 AgentRegistry

**职责**
- Agent 注册、质押、分级、降级/停用。

**权限模型**
- `owner`：可配置 slasher (`setSlasher`)。
- `masterWallet`：可 `deactivateAgent`、`upgradeTier`。
- `slasher|owner`：可 `slashStake`、`forceDeactivateAgent`。

**关键状态机**
- 注册：`registerAgent` 建立唯一 `agentId <-> wallet`。
- 质押扣罚：`slashStake` 可能触发 tier 下降或停用。

**风险与建议**
- 高：`upgradeTier` 注释写“应等于差额”，代码是 `>=`。
  - 如果用户超额充值，`stakedAmount` 可超过目标等级阈值，但 `tier` 只加 1，后续再升级可能因为差额计算下溢而失败（逻辑锁死）。
  - 建议：
    1. 强制 `msg.value == additionalStakeNeeded`，或
    2. 允许超额并按最终质押重算 tier（最多升到匹配 tier）。
- 中：`slashStake` 直接向 `collector` 外部调用转账，虽然有 `nonReentrant`，但建议保留 pull-payment 方案作为未来扩展。

### 2.2 TaskMarket

**职责**
- 任务创建、分配、完成、验证、争议。

**权限模型**
- `task creator | owner`：`assignTask`
- `assignee masterWallet`：`completeTask`
- `verifier | owner`：`verifyTask`
- `creator | verifier | owner`：`disputeTask`
- `owner`：`setVerifier`、`withdrawETH`、pause

**关键状态机**
- `Open -> Assigned -> Completed -> Verified`
- `Completed|Verified -> Disputed`

**风险与建议**
- 高：`Verified` 后已转账奖励，再进入 `Disputed` 时并无追回机制。
  - 当前 `DisputeLocked` 事件会造成“锁定奖励”的语义与真实资金流不一致。
  - 建议：
    1. 将支付延后到争议窗口结束后；或
    2. 引入托管与仲裁结算（claim 模式）。
- 中：`withdrawETH` 是 owner 全提通道，业务上依赖运营可信假设。
  - 建议：多签 + timelock。
- 中：任务验证与 PoAW 发币/声誉更新未在合约内强耦合，链下编排错误可能导致“已验证未记账/已记账未验证”。
  - 建议：定义单一编排入口或原子化协调器。

### 2.3 ReputationOracle

**职责**
- 声誉更新、PoAW 奖励系数计算、统计指标、衰减。

**权限模型**
- `authorized callers | owner`：`updateReputation`、`calculatePoAWScore`、batch
- `owner`：授权管理、衰减触发、pause

**关键状态机**
- 声誉值 `0..1000` clamp。
- `calculatePoAWScore` 会更新任务计数和质量统计。

**风险与建议**
- 高：`calculatePoAWScore(agentId, taskId, ...)` 对 `taskId` 无幂等保护。
  - 授权调用者可重复对同一任务计分，导致统计与奖励重复累计。
  - 建议：增加 `processedTask[taskId]` 或 `(agentId, taskId)` 去重。
- 中：`batchUpdateReputation` 会跳过无效 agent，但调用方无法获知跳过明细。
  - 建议：返回处理统计或事件中标记 skipped。

### 2.4 AgentDAO

**职责**
- 提案、投票、队列、timelock 执行。

**权限模型**
- Tier3+ 且 agent owner 可提案。
- active agent 且 owner 匹配可投票。
- 取消：提案人或合约 owner。
- 治理参数（`setQuorumVotes`）由 owner 直接控制。

**关键状态机**
- `Pending -> Queued -> Executed`
- `Cancelled` 可从未执行状态进入。

**风险与建议**
- 中：`activeProposalIds` 只增不减，`getActiveProposals` 会包含已执行/已取消提案。
  - 建议：在 `queue/execute/cancel` 维护活跃集合，或改为按状态过滤返回。
- 中：`quorumVotes` 可被 owner 任意改，去中心化治理风险较高。
  - 建议：治理参数纳入 DAO 自治（提案生效）。

### 2.5 SlashManager

**职责**
- 分级惩罚、自动升级、封禁、罚没池管理、紧急惩罚。

**权限模型**
- `slasher|owner`：`slash`
- `owner`：slasher 管理、`withdrawSlashPool`、`emergencySlash`、pause

**关键状态机**
- `MINOR/MEDIUM/MAJOR/CRITICAL`
- 3 次 `MINOR` 触发 `MEDIUM` 自动升级
- `CRITICAL` 触发 ban + 停用

**风险与建议**
- 高：`withdrawSlashPool` 的 fallback 分支可能“少转账但已全额扣减账面池余额”。
  - 这会造成账实偏差。
  - 建议：转账失败应 revert；或仅按实际转出金额扣减 `_slashPool`。
- 中：自动升级逻辑依赖链上历史长度与计数器，行为复杂，建议增加不变量测试（计数器重置、升级后金额一致性）。

### 2.6 MTCToken

**职责**
- ERC20 + PoAW 铸造 + 分阶段排放。

**权限模型**
- `minter`：`mintReward`
- `owner`：`add/removeMinter`、`setEpochLength`

**关键状态机**
- 每 epoch 上限 + 生命周期阶段切换。
- 总量硬顶约束。

**风险与建议**
- 中：`setEpochLength` 可由 owner 随意改动，能显著改变短期发行曲线。
  - 建议：多签 + timelock，或限制调整幅度/频率。
- 中：`mintReward` 与任务幂等性依赖上游（token 层不校验 task 重复）。
  - 建议：在 minter 协议层统一幂等约束。

### 2.7 SubWallet / SubWalletFactory

**职责**
- 主钱包安全归集、日限额 gas 支付、白名单受控调用。

**权限模型**
- `operator`：`transferToMaster`、`payGas`
- `master`：限额管理、白名单管理、紧急提现
- Factory：任何人可创建（受 master 唯一映射约束）

**关键状态机**
- 日限额自动重置。
- 仅固定 `masterWallet` 出金。

**风险与建议**
- 中：`masterToSubWallet` 一主钱包仅一实例，不支持 operator 轮换后的新实例迁移策略。
  - 建议：补充 rotate/upgrade 路径（例如允许注销后重建）。
- 低：`payGas` 是 `payable` 但无需 `msg.value`，建议去掉以减少误用。

---

## 3. 业务逻辑与兼容性评估

### 3.1 合约间耦合完整性
- 当前核心流程可跑通（测试全绿），但“任务验证 -> 声誉更新 -> 发币”的原子一致性主要靠链下编排。
- 建议将该流程协议化：
  - 方案 A：单入口协调合约。
  - 方案 B：引入任务结算状态哈希与一次性结算证明。

### 3.2 SDK / 运维兼容性
- SDK 和脚本层应明确以下约束：
  - `TaskMarket` 争议窗口内禁止把 `Verified` 当终态。
  - `ReputationOracle`、`MTCToken` 调用必须携带幂等键。
  - `AgentRegistry.upgradeTier` 在修复前避免超额 `msg.value`。

### 3.3 可升级与治理兼容性
- 当前核心合约多为不可升级直连部署，治理参数集中在 owner。
- 建议主网前采用：
  - owner 迁移到多签；
  - 高风险治理函数加 timelock；
  - 发版前输出权限矩阵并做一次 dry-run。

---

## 4. 优先级修复路线图

### P0（主网上线前必须）
1. `TaskMarket` 争议/奖励结算语义修复（避免“先支付后争议”）。
2. `ReputationOracle.calculatePoAWScore` 增加 task 幂等保护。
3. `AgentRegistry.upgradeTier` 处理超额充值导致的 tier/质押不一致。
4. `SlashManager.withdrawSlashPool` 账实一致性修复（失败即回滚或按实扣减）。

### P1（主网上线前强烈建议）
1. owner 高权限函数迁移到多签 + timelock。
2. `AgentDAO.getActiveProposals` 改为真实活跃集合。
3. 任务结算流程原子化（减少链下编排分叉风险）。

### P2（上线后迭代）
1. SubWalletFactory 增加 operator 轮换迁移能力。
2. 补齐跨合约 invariants：
   - 任务终态与奖励账本一致
   - 惩罚池账面与余额一致
   - 声誉与发币调用幂等一致

---

## 5. 当前结论

- 代码质量：中高（测试覆盖与回归状态良好）。
- 安全状态：可进入主网准备阶段，但存在 4 项高优先逻辑风险（P0）。
- 建议：先完成 P0，再冻结版本进入主网预演。
