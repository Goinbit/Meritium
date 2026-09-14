# SlashManager 快速参考 / Quick Reference Guide

## 核心 API / Core API

### 执行惩罚 / Execute Slash
```solidity
function slash(
    bytes32 agentId,
    ISlashManager.SlashLevel level,
    string calldata reason
) external
```
**权限**: Owner 或授权 slasher
**修饰符**: nonReentrant, whenNotPaused

---

## 惩罚等级与比例 / Slash Levels & Rates

| 等级 | 比例 | 常量 | 声誉扣减 | 效果 |
|------|------|------|---------|------|
| `MINOR` | 1% | 100 bp | 50 | 轻微违规 |
| `MEDIUM` | 10% | 1000 bp | 150 | 任务造假 |
| `MAJOR` | 30% | 3000 bp | 300 | 重复造假 |
| `CRITICAL` | 100% | 10000 bp | 1000 (→0) | **永久封禁** |

---

## 关键特性 / Key Features

### 1. 自动升级 / Auto-Escalation
```
规则: 同一 Agent 3 次 MINOR → 自动升级为 MEDIUM
└─ 自动触发，无需人工干预
   Triggers automatically, no manual action needed
```

### 2. 永久封禁 / Permanent Ban
```
CRITICAL 级别效果:
├─ 100% 质押没收 / Confiscate 100%
├─ Agent 停用 / Agent deactivated
├─ 声誉分归零 / Reputation → 0
├─ 设置 banned 标志 / Set banned flag
└─ 无法再次惩罚 / Cannot be slashed again
```

### 3. 罚没资金池 / Slash Pool
```
所有被没收的质押金额累积在池中:
├─ Owner 可任意提取 / Owner can withdraw
└─ 用于销毁或补偿 / For burning or compensation
```

---

## 使用场景 / Usage Scenarios

### 场景 1: 轻微违规 (延迟提交)
```solidity
slashManager.slash(
    agentId,
    ISlashManager.SlashLevel.MINOR,
    "Late task submission"
);
```
**效果**: 1% 没收，声誉 -50

---

### 场景 2: 任务造假 (虚假结果)
```solidity
slashManager.slash(
    agentId,
    ISlashManager.SlashLevel.MEDIUM,
    "Fraudulent task result"
);
```
**效果**: 10% 没收，声誉 -150

---

### 场景 3: 重复作弊 (多次造假)
```solidity
slashManager.slash(
    agentId,
    ISlashManager.SlashLevel.MAJOR,
    "Repeated fraudulent submissions"
);
```
**效果**: 30% 没收，声誉 -300

---

### 场景 4: 恶意攻击 (网络威胁)
```solidity
slashManager.slash(
    agentId,
    ISlashManager.SlashLevel.CRITICAL,
    "Network attack detected"
);
```
**效果**: 100% 没收 + 永久封禁 + 声誉归零

---

### 场景 5: 紧急全额没收
```solidity
slashManager.emergencySlash(agentId);
```
**效果**: 同 CRITICAL，但仅 Owner 可调用

---

## Slasher 管理 / Slasher Management

### 添加授权惩罚者
```solidity
slashManager.addSlasher(0xSlasherAddress);
```

### 移除授权惩罚者
```solidity
slashManager.removeSlasher(0xSlasherAddress);
```

### 检查授权状态
```solidity
bool isAuthorized = slashManager.isSlasher(0xSlasherAddress);
```

---

## 查询 API / Query Functions

### 获取惩罚历史
```solidity
ISlashManager.SlashRecord[] memory history =
    slashManager.getSlashHistory(agentId);

// 访问记录字段
for (uint i = 0; i < history.length; i++) {
    bytes32 id = history[i].agentId;
    ISlashManager.SlashLevel level = history[i].level;
    uint256 amount = history[i].slashedAmount;
    uint64 time = history[i].timestamp;
    string memory reason = history[i].reason;
    bool executed = history[i].executed;
}
```

### 计算惩罚金额
```solidity
uint256 slashAmount = slashManager.getSlashAmount(
    agentId,
    ISlashManager.SlashLevel.MEDIUM
);
// 返回值: 质押金额的 10%
```

### 检查是否被封禁
```solidity
bool isBanned = slashManager.isBanned(agentId);
```

### 获取惩罚次数
```solidity
uint256 count = slashManager.getSlashCount(agentId);
```

### 获取累计惩罚金额
```solidity
uint256 total = slashManager.getTotalSlashed(agentId);
```

### 获取资金池余额
```solidity
uint256 poolBalance = slashManager.getSlashPoolBalance();
```

---

## 资金管理 / Fund Management

### 从罚没池提取资金
```solidity
slashManager.withdrawSlashPool(
    recipientAddress,
    amountInWei
);
```
**权限**: Owner only
**修饰符**: nonReentrant

---

## 合约管理 / Contract Management

### 暂停所有惩罚操作
```solidity
slashManager.pause();
```

### 恢复惩罚操作
```solidity
slashManager.unpause();
```

---

## 事件日志 / Events

### 惩罚执行事件
```solidity
event AgentSlashed(
    bytes32 indexed agentId,
    SlashLevel level,
    uint256 slashedAmount,
    string reason
);
```

### Agent 被永久封禁
```solidity
event AgentBanned(
    bytes32 indexed agentId,
    string reason
);
```

### 自动升级事件
```solidity
event AutoEscalated(
    bytes32 indexed agentId,
    SlashLevel oldLevel,
    SlashLevel newLevel
);
```

---

## 错误处理 / Error Messages

| 错误信息 | 原因 |
|---------|------|
| `not authorized slasher` | 调用者无权执行惩罚 |
| `agent not registered` | Agent 未注册 |
| `agent is banned` | Agent 已被永久封禁 |
| `invalid slasher address` | Slasher 地址无效 |
| `already a slasher` | 该地址已是 slasher |
| `not a slasher` | 该地址不是 slasher |
| `invalid recipient address` | 接收地址无效 |
| `insufficient pool balance` | 资金池余额不足 |
| `agent has no stake` | Agent 没有质押 |
| `Paused` | 合约已暂停 |

---

## 实战示例 / Real-World Examples

### 例 1: 监测与自动惩罚
```solidity
// 在某个监测合约中
if (fraudDetected(agentId)) {
    slashManager.slash(
        agentId,
        ISlashManager.SlashLevel.MEDIUM,
        string(abi.encodePacked(
            "Fraud detected in task ",
            taskId
        ))
    );
}
```

### 例 2: 多 Agent 协调惩罚
```solidity
// 惩罚一个 Agent 组
bytes32[] memory fraudulentAgents = getHarmfulAgents();
for (uint i = 0; i < fraudulentAgents.length; i++) {
    if (!slashManager.isBanned(fraudulentAgents[i])) {
        slashManager.slash(
            fraudulentAgents[i],
            ISlashManager.SlashLevel.MAJOR,
            "Coordinated fraud detected"
        );
    }
}
```

### 例 3: 定期审计与扣分
```solidity
// 在 VRF 随机抽样中
function auditAgent(bytes32 agentId) internal {
    uint256 completionRate =
        reputationOracle.getTaskCompletionRate(agentId);

    if (completionRate < 80) {
        slashManager.slash(
            agentId,
            ISlashManager.SlashLevel.MINOR,
            "Low task completion rate"
        );
    }
}
```

---

## 部署检查清单 / Deployment Checklist

- [ ] AgentRegistry 地址确认
- [ ] ReputationOracle 地址确认
- [ ] SlashManager 已部署
- [ ] 在 ReputationOracle 中授权 SlashManager
- [ ] 添加需要的额外 slasher
- [ ] 测试基本的 slash 功能
- [ ] 验证事件日志正常
- [ ] 测试权限控制
- [ ] 测试 pause/unpause
- [ ] 检查资金池余额跟踪

---

## 常见问题 / FAQ

**Q: 如何撤销一个惩罚?**
A: 目前不支持撤销。所有惩罚记录都是永久的，无法修改。

**Q: 已被 CRITICAL 惩罚的 Agent 可以恢复吗?**
A: 不可以。CRITICAL 级别是永久的，设置的 banned 标志无法移除。

**Q: 罚没资金池可以自动销毁吗?**
A: 不能。需要 Owner 手动调用 withdrawSlashPool() 来处理。

**Q: 自动升级是否会触发多次?**
A: 不会。累计 3 次 MINOR 后自动升级为 MEDIUM，计数器重置。

**Q: CRITICAL 级别是否影响其他 Agent?**
A: 不会。每个 Agent 的惩罚独立，不会影响其他 Agent。

---

## 性能考虑 / Performance Considerations

- **Gas 消耗**: 单次 slash 约 50k-200k gas（取决于历史长度）
- **存储增长**: 每条 SlashRecord 约 160 bytes
- **查询效率**: getSlashHistory() 返回完整数组（适合链下查询）

---

**最后更新**: 2026-04-01
**版本**: 1.0

