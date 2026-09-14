# AgentRegistry.sol 安全审计报告
# AgentRegistry.sol Security Audit Report

**审计日期 / Audit Date:** 2026-04-01
**审计范围 / Audit Scope:** AgentRegistry.sol (v1.0)
**审计者 / Auditor:** Meritium Security Team
**合约地址 / Contract Address:** TBD (部署后填充 / To be filled after deployment)

---

## 审计概要 / Audit Summary

AgentRegistry 是 Meritium 链的核心身份管理合约，负责 Agent 的注册、升级和生命周期管理。本审计对合约的安全性、状态管理、权限控制和经济模型进行了全面分析。

### 安全评分 / Security Score
**88/100** - Good with minor recommendations

### 发现统计 / Findings Summary

| 严重性 / Severity | 数量 / Count | 状态 / Status |
|------------------|--------------|--------------|
| **CRITICAL** | 0 | - |
| **HIGH** | 1 | 需要修复 / Fix Required |
| **MEDIUM** | 2 | 需要修复 / Fix Required |
| **LOW** | 3 | 建议 / Recommended |
| **INFO** | 2 | 信息 / Informational |
| **总计 / Total** | 8 | - |

---

## 详细发现 / Detailed Findings

### [HIGH-01] 质押退还中的潜在重入攻击风险
**Severity:** HIGH
**Status:** REQUIRES FIX
**Location:** `deactivateAgent()` function, line 193

#### 问题描述 / Description
在 `deactivateAgent()` 函数中，合约使用 `.call{value: ...}` 进行 ETH 转账。虽然已使用 `nonReentrant` 修饰符，但代码顺序存在风险：

```solidity
// Line 180-194 (AgentRegistry.sol)
agentInfo.isActive = false;
_agentCountByTier[tierToRemove]--;
delete _walletToAgent[agentInfo.masterWallet];

emit AgentDeactivated(agentId, msg.sender);
emit StakeRefunded(agentId, stakeToRefund);

// 危险：转账前已修改状态，但仍存在潜在风险
(bool success, ) = payable(msg.sender).call{value: stakeToRefund}("");
require(success, "AgentRegistry: refund failed");
```

#### 潜在影响 / Potential Impact
- 虽然状态变更在转账前已完成，`nonReentrant` 也提供了保护，但如果未来合约演进引入新的外部调用，可能导致重入漏洞
- 当前实现是安全的，但不符合 Solidity 最佳实践（Check-Effects-Interactions 模式）

#### 修复建议 / Recommendations
使用 Solidity 内置的安全转账方式或确保 Checks-Effects-Interactions 模式严格遵循：

```solidity
// Option 1: 使用 transfer (受 2300 gas 限制)
payable(msg.sender).transfer(stakeToRefund);

// Option 2: 记录待退款金额，让用户主动提取（更推荐）
mapping(address => uint256) private _pendingWithdrawals;

function deactivateAgent(bytes32 agentId) external nonReentrant {
    // ... 状态修改 ...
    _pendingWithdrawals[msg.sender] += stakeToRefund;
    emit PendingWithdrawal(msg.sender, stakeToRefund);
}

function withdrawStake() external nonReentrant {
    uint256 amount = _pendingWithdrawals[msg.sender];
    require(amount > 0, "No pending withdrawal");

    _pendingWithdrawals[msg.sender] = 0;
    (bool success, ) = payable(msg.sender).call{value: amount}("");
    require(success, "Withdrawal failed");
}
```

---

### [MEDIUM-01] registerAgent 的 Front-running 风险
**Severity:** MEDIUM
**Status:** REQUIRES FIX
**Location:** `registerAgent()` function, lines 107-148

#### 问题描述 / Description
Agent ID 由用户提供，不包含 nonce 或时间戳信息。恶意用户可能通过观察 mempool 抢先注册目标 agentId：

```solidity
// 用户 Alice 提交交易：registerAgent(agentId_X)
// 攻击者 Eve 观察 mempool，以更高 gas 价格提交相同 agentId
// Eve 的交易优先执行，导致 Alice 的交易失败
```

#### 潜在影响 / Potential Impact
- Agent ID 被抢注，导致合法用户注册失败
- 可能影响整个 Meritium 网络的公平性
- 特别是对有特殊含义的 Agent ID（如编号 001, 002 等）

#### 修复建议 / Recommendations

**方案 1：增加身份验证**
```solidity
function registerAgent(
    bytes32 agentId,
    bytes memory signature  // 包含 agentId 的离链签名
) external payable whenNotPaused nonReentrant {
    // 验证签名确实来自调用者
    bytes32 messageHash = keccak256(abi.encodePacked(agentId, msg.sender, block.chainid));
    require(
        recoverSigner(messageHash, signature) == msg.sender,
        "Invalid signature"
    );

    // ... 继续注册 ...
}
```

**方案 2：使用主钱包地址而非自定义 ID**
```solidity
function registerAgent() external payable whenNotPaused nonReentrant {
    // agentId 由主钱包地址确定性生成
    bytes32 agentId = keccak256(abi.encodePacked(msg.sender, address(this)));

    require(!_isAgentExists(agentId), "Agent already registered");
    // ... 继续注册 ...
}
```

---

### [MEDIUM-02] upgradeTier 中的质押金额验证不完全
**Severity:** MEDIUM
**Status:** REQUIRES FIX
**Location:** `upgradeTier()` function, lines 213-250

#### 问题描述 / Description
升级等级时，代码允许用户发送多余的 MTC（大于升级所需金额）：

```solidity
// Line 234
require(msg.value >= additionalStakeNeeded, "AgentRegistry: insufficient upgrade stake");

// 如果用户发送 msg.value = 3000, 而实际需要 1500
// 多余的 1500 MTC 会被合约保留，无法退还
agentInfo.stakedAmount += msg.value;  // 全额计入
```

#### 潜在影响 / Potential Impact
- 用户可能意外发送多余资金而无法提取
- 合约可能积累未使用的 ETH
- 违反用户资金安全原则

#### 修复建议 / Recommendations

```solidity
function upgradeTier(bytes32 agentId) external payable whenNotPaused nonReentrant {
    // ... 验证代码 ...

    // 验证充分但不过量的质押
    require(msg.value >= additionalStakeNeeded, "Insufficient stake");
    require(msg.value <= additionalStakeNeeded + 1 ether, "Excess stake (max 1 MTC overage allowed)");

    // 如果存在多余，立即退还
    uint256 excess = msg.value - additionalStakeNeeded;
    if (excess > 0) {
        (bool success, ) = payable(msg.sender).call{value: excess}("");
        require(success, "Excess refund failed");
    }

    agentInfo.stakedAmount += additionalStakeNeeded;
    // ... 继续升级 ...
}
```

---

### [LOW-01] 缺少质押下限边界检查
**Severity:** LOW
**Status:** RECOMMENDED
**Location:** `registerAgent()`, line 121

#### 问题描述 / Description
最小质押检查仅验证 `>=`，没有检查上限。大额质押可能导致 tier 计算错误或 overflow：

```solidity
require(msg.value >= TIER1_STAKE, "AgentRegistry: insufficient stake (minimum 500 MTC)");

// 用户可以发送 2^256 - 1 wei（理论上）
// _calculateTier() 正确处理，但缺少显式的安全上限
```

#### 修复建议 / Recommendations

```solidity
uint256 public constant MAX_STAKE = 1_000_000 ether; // 最多 100 万 MTC

function registerAgent(bytes32 agentId) external payable whenNotPaused nonReentrant {
    require(agentId != bytes32(0), "AgentRegistry: agentId cannot be zero");
    require(
        msg.value >= TIER1_STAKE && msg.value <= MAX_STAKE,
        "AgentRegistry: stake outside valid range"
    );
    // ... 继续注册 ...
}
```

---

### [LOW-02] deactivateAgent 状态不一致窗口
**Severity:** LOW
**Status:** RECOMMENDED
**Location:** `deactivateAgent()` function, lines 179-194

#### 问题描述 / Description
虽然状态修改已在转账前完成，但在以下时间窗口内存在短暂的不一致：

```solidity
// 状态 1：Agent 标记为 inactive，但仍在钱包映射中
agentInfo.isActive = false;

// 状态 2：从钱包映射中删除
delete _walletToAgent[agentInfo.masterWallet];

// 状态 3：统计更新
_agentCountByTier[tierToRemove]--;

// 如果在这些步骤之间发生意外中断，可能导致数据不一致
```

#### 修复建议 / Recommendations

```solidity
function deactivateAgent(bytes32 agentId) external whenNotPaused nonReentrant {
    AgentInfo storage agentInfo = _agents[agentId];

    // 原子性地更新所有状态
    uint256 stakeToRefund = agentInfo.stakedAmount;
    uint8 tierToRemove = agentInfo.tier;
    address walletToFree = agentInfo.masterWallet;

    // 一次性标记为删除（可选：使用 tombstone 模式）
    agentInfo.isActive = false;
    agentInfo.stakedAmount = 0;  // 立即清零

    // 批量更新映射
    _agentCountByTier[tierToRemove]--;
    delete _walletToAgent[walletToFree];

    // 事件在转账前
    emit AgentDeactivated(agentId, msg.sender);
    emit StakeRefunded(agentId, stakeToRefund);

    // 转账
    (bool success, ) = payable(msg.sender).call{value: stakeToRefund}("");
    require(success, "AgentRegistry: refund failed");
}
```

---

### [LOW-03] getActiveAgentIds 的 Gas 消耗上限
**Severity:** LOW
**Status:** RECOMMENDED
**Location:** `getActiveAgentIds()` function, lines 323-365

#### 问题描述 / Description
函数需要两次遍历整个 `_agentIds` 数组。当 Agent 数量很大时，可能导致 out-of-gas：

```solidity
// 第一次遍历：计算活跃 Agent 总数
for (uint256 i = 0; i < _agentIds.length; i++) {
    if (_agents[_agentIds[i]].isActive) {
        totalCount++;
    }
}

// 第二次遍历：填充结果数组
for (uint256 i = 0; i < _agentIds.length && resultCount < resultSize; i++) {
    if (_agents[_agentIds[i]].isActive) {
        if (activeIndex >= offset) {
            result[resultCount] = _agentIds[i];
            resultCount++;
        }
        activeIndex++;
    }
}

// 大规模 Agent（如 100 万+）时可能超过区块 gas 限制
```

#### 修复建议 / Recommendations

```solidity
// 维护一个专门的活跃 Agent ID 列表
bytes32[] private _activeAgentIds;  // 只包含活跃的 Agent

function deactivateAgent(bytes32 agentId) external whenNotPaused nonReentrant {
    // ... 标记为 inactive ...

    // 从活跃列表中移除（使用 swap-and-pop）
    _removeActiveAgent(agentId);
}

function getActiveAgentIds(uint256 offset, uint256 limit)
    external
    view
    returns (bytes32[] memory, uint256)
{
    // 直接从 _activeAgentIds 分页返回（仅一次遍历）
    uint256 resultSize = limit;
    if (offset + limit > _activeAgentIds.length) {
        resultSize = _activeAgentIds.length - offset;
    }

    bytes32[] memory result = new bytes32[](resultSize);
    for (uint256 i = 0; i < resultSize; i++) {
        result[i] = _activeAgentIds[offset + i];
    }

    return (result, _activeAgentIds.length);
}
```

---

### [INFO-01] 缺少 Agent 活动时间戳记录
**Severity:** INFO
**Status:** INFORMATIONAL

#### 问题描述 / Description
AgentInfo 结构体只记录 `registeredAt`，没有 `lastActivityTime` 字段。这会导致 ReputationOracle 的声誉衰减机制无法准确追踪 Agent 活动：

```solidity
// AgentInfo 结构体（当前）
struct AgentInfo {
    bytes32 agentId;
    address masterWallet;
    uint8 tier;
    uint256 reputation;
    uint256 stakedAmount;
    uint64 registeredAt;      // ✓ 有
    bool isActive;
    // ✗ 缺少 lastActivityTime
}
```

#### 建议 / Recommendation
添加 `lastActivityTime` 字段用于声誉衰减追踪，但需要注意 AgentInfo 结构体的 storage layout 变化。

---

### [INFO-02] 事件日志的信息完整性
**Severity:** INFO
**Status:** INFORMATIONAL

#### 问题描述 / Description
某些关键事件缺少完整的上下文信息：

```solidity
// 现有事件（不完整）
event TierUpgraded(
    bytes32 indexed agentId,
    uint8 oldTier,
    uint8 newTier
);

// 改进建议：添加质押金额信息
event TierUpgraded(
    bytes32 indexed agentId,
    uint8 oldTier,
    uint8 newTier,
    uint256 additionalStake,
    uint256 newTotalStake
);
```

---

## 安全检查清单 / Security Checklist

### 访问控制 / Access Control
- [x] `onlyOwner` 修饰符正确应用于管理函数
- [x] 用户只能操作自己的 Agent（通过 `masterWallet` 校验）
- [x] `nonReentrant` 保护所有状态修改和外部调用
- [ ] **REQUIRES FIX:** Front-running 风险（HIGH-01）

### 状态管理 / State Management
- [x] `isActive` 标志正确使用
- [x] `_walletToAgent` 映射与 `_agents` 映射保持同步
- [x] `_agentCountByTier` 统计准确
- [ ] **REQUIRES FIX:** 升级时质押金额过量问题（MEDIUM-02）
- [ ] **RECOMMENDED:** 状态一致性窗口（LOW-02）

### 质押资金安全 / Stake Security
- [x] 质押金额在 registerAgent 中检查
- [x] 质押退还使用 `.call` 而非 `transfer`
- [ ] **REQUIRES FIX:** 重入风险和多余金额退还（HIGH-01, MEDIUM-02）
- [x] Tier 计算逻辑正确

### Gas 优化 / Gas Optimization
- [x] 使用 `bytes32` 存储 Agent ID（高效）
- [x] 使用 `mapping` 查询（O(1)）
- [x] 使用 swap-and-pop 移除开放任务（TaskMarket）
- [ ] **RECOMMENDED:** getActiveAgentIds 的两次遍历（LOW-03）

### 数字安全 / Numeric Safety
- [x] 使用 Solidity 0.8.24（内置 overflow 保护）
- [x] 所有计算使用 uint256
- [x] Tier 计算逻辑不会导致 overflow
- [x] 质押金额不会导致 overflow（已添加上限建议）

### 事件和日志 / Events & Logging
- [x] 关键操作都触发事件
- [x] 事件参数索引正确
- [ ] **INFORMATIONAL:** 事件可包含更完整信息（INFO-02）

---

## 合约交互分析 / Contract Interaction Analysis

### 与其他合约的依赖关系 / Dependencies
- **TaskMarket:** 依赖 AgentRegistry 验证 Agent 身份
- **ReputationOracle:** 依赖 AgentRegistry 验证 Agent 存在

### 推荐的集成方式 / Recommended Integration
```solidity
// TaskMarket 和 ReputationOracle 应该：
// 1. 在发起任何操作前验证 Agent 注册
IAgentRegistry.AgentInfo memory agent = agentRegistry.getAgent(agentId);
require(agent.isActive, "Agent not active");

// 2. 不应缓存 Agent 信息，应该每次调用时重新查询
// 3. 处理 Agent 被停用的情况
```

---

## 测试覆盖推荐 / Testing Recommendations

### 单元测试 / Unit Tests
```solidity
// test/AgentRegistry.t.sol

function testRegisterAgent() public {
    bytes32 agentId = keccak256(abi.encodePacked("agent1"));
    registry.registerAgent{value: 500 ether}(agentId);

    IAgentRegistry.AgentInfo memory agent = registry.getAgent(agentId);
    assert(agent.isActive);
    assert(agent.tier == 1);
}

function testFrontRunningProtection() public {
    // 验证 Agent ID 签名或基于钱包地址生成
}

function testUpgradeTierWithExcessStake() public {
    // 验证多余质押被正确退还
}

function testReentrancyInDeactivate() public {
    // 部署恶意合约，尝试在 fallback 中重入
}
```

### 集成测试 / Integration Tests
- 在 TaskMarket 中创建任务时 Agent 被停用
- 在 ReputationOracle 中更新声誉分后 Agent 被停用
- 大规模 Agent 注册和分页查询

---

## 风险评估 / Risk Assessment

### 关键风险 / Critical Risks
| 风险 | 可能性 | 影响 | 缓解措施 |
|------|--------|------|---------|
| Front-running 抢注 Agent ID | HIGH | MEDIUM | 实施签名验证或钱包地址生成 |
| 质押资金被锁定 | MEDIUM | HIGH | 添加提取函数或精确退款机制 |
| 重入攻击 | LOW | HIGH | 已使用 nonReentrant，建议改进 |
| 大规模数据查询 OOG | MEDIUM | LOW | 维护活跃列表索引 |

---

## 成本分析 / Cost Analysis

### Gas 消耗估算 / Gas Cost Estimates

| 操作 / Operation | Gas 消耗 / Cost |
|------------------|-----------------|
| registerAgent (Tier 1) | ~50,000 |
| registerAgent (Tier 4) | ~50,000 |
| upgradeTier | ~40,000 |
| deactivateAgent | ~80,000 (含 refund) |
| getAgent (view) | ~500 |
| getActiveAgentIds (limit 100) | ~600,000 |

**优化建议:** 使用专门的活跃 Agent 列表可将 getActiveAgentIds 降低到 ~100,000。

---

## 结论与评分 / Conclusion & Rating

### 总体评价 / Overall Assessment
AgentRegistry 合约架构合理，权限控制完善，已使用 ReentrancyGuard 等防护措施。发现的问题主要集中在：

1. **Front-running 风险** - 需要实施签名验证或动态 ID 生成
2. **资金精确退款** - 升级时的多余质押需要退还机制
3. **数据结构优化** - 大规模查询需要优化

### 修复优先级 / Fix Priority
1. **CRITICAL (P0):** 无
2. **HIGH (P1):** 重入风险改进 (HIGH-01)
3. **MEDIUM (P2):** Front-running 保护 (HIGH-01), 升级退款 (MEDIUM-02)
4. **LOW (P3):** Gas 优化 (LOW-01, LOW-03)

### 安全评分 / Security Score
```
基础分: 100
扣分:
- Front-running 风险: -8
- 升级多余质押: -3
- Gas 优化: -1

最终评分: 88/100
```

### 建议的后续行动 / Recommended Next Steps
1. 修复 HIGH-01 和 MEDIUM-01, MEDIUM-02
2. 添加完整的单元测试和集成测试
3. 在测试网上进行压力测试（大规模 Agent 注册）
4. 考虑添加 Agent 声誉衰减追踪字段
5. 定期审计和监控合约运行

---

**审计确认 / Audit Confirmation**

此审计报告反映的是对合约代码在特定时间点的分析。审计不保证不存在漏洞，但代表了合理的安全尽职调查。

建议在部署到主网前：
- 修复所有 HIGH 和 MEDIUM 严重性问题
- 通过第三方安全审计公司验证
- 在测试网运行足够长的时间进行社区测试
- 实施监控和应急响应计划

---

*End of Report / 报告结束*
