# Meritium 跨合约 Invariant 基线报告（2026-04-14）

## 1. 目的

建立可持续执行的跨合约安全基线，覆盖以下高风险一致性问题：
- 任务结算资金守恒
- 罚没池账实一致
- 计分幂等（防重复计分）

本报告对应测试文件：
- `contracts/test/CrossContractInvariants.t.sol`

---

## 2. 覆盖范围

涉及合约：
- `TaskMarket`
- `ReputationOracle`
- `SlashManager`
- `AgentRegistry`（作为状态来源/约束）

涉及处理器：
- `CrossContractInvariantHandler`

处理器动作集（随机调用）：
- `createTask`
- `assignTask`
- `completeTask`
- `verifyAndScoreTask`
- `disputeTask`
- `slashAgent`

---

## 3. 不变量定义

### I-01 任务结算守恒
表达式：
- `address(taskMarket).balance + totalReleased == totalDeposited`

含义：
- 创建任务沉淀的抵押金额，必须要么仍在 `TaskMarket`，要么已经释放给执行方；不得凭空增减。

### I-02 罚没池账实一致
表达式：
- `address(slashManager).balance >= slashManager.getSlashPoolBalance()`

含义：
- 罚没池账面余额不得超过合约真实可用余额。

### I-03 计分幂等
表达式：
- `duplicateScoreSucceeded == false`

含义：
- 同一 `taskId` 在 `ReputationOracle.calculatePoAWScore` 中不可重复成功记分。

---

## 4. 执行命令与结果

执行命令：
```bash
cd contracts
env NO_PROXY='*' HTTP_PROXY='' HTTPS_PROXY='' ALL_PROXY='' forge test --match-contract CrossContractInvariantsTest
```

结果摘要：
- `invariant_taskSettlementConservation`: PASS
- `invariant_slashPoolBackedByBalance`: PASS
- `invariant_reputationTaskScoringIsIdempotent`: PASS

运行参数（Foundry invariant 默认）：
- 每条 invariant `runs: 256`
- 每条 invariant `calls: 128000`
- `reverts: 0`

全量回归：
- `forge test` => `242 passed, 0 failed`

---

## 5. 风险结论

当前基线结论：
- 三条关键跨合约一致性约束在高调用量随机动作下稳定成立。
- 结合此前 P0/P1 修复，核心资金流与幂等控制进入“可审计可持续验证”状态。

残余风险（需持续观察）：
- 业务新增流程若绕开 `verifyAndScoreTask` 协调路径，可能引入新的一致性缺口。
- 上线后如扩展争议仲裁逻辑，应同步扩展 I-01（结算守恒）公式与 handler 动作。

---

## 6. 持续验证建议

建议纳入 CI：
1. PR 级：执行 `forge test --match-contract CrossContractInvariantsTest`
2. Nightly：执行全量 `forge test`
3. 发布前：固定 seed 重放 + 保存 trace 摘要到审计产物目录

建议阈值：
- `runs` 至少 256
- 关键发布分支可提高到 512 或 1024（视 CI 时长）
