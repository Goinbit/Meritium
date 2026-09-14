# ReputationOracle.sol 安全审计报告
# ReputationOracle.sol Security Audit Report

**审计日期 / Audit Date:** 2026-04-01
**审计范围 / Audit Scope:** ReputationOracle.sol (v1.0)
**审计者 / Auditor:** Meritium Security Team
**合约地址 / Contract Address:** TBD (部署后填充 / To be filled after deployment)

---

## 审计概要 / Audit Summary

ReputationOracle 是 Meritium PoAW（Proof-of-Agent-Work）经济激励系统的核心，负责计算 Agent 声誉分、任务完成率、质量分评分和最终奖励。本审计对 PoAW 计算精度、声誉操纵风险、授权权限和批量更新安全性进行了深入分析。

### 安全评分 / Security Score
**82/100** - Good but requires attention to calculation precision and access control

### 发现统计 / Findings Summary

| 严重性 / Severity | 数量 / Count | 状态 / Status |
|------------------|--------------|--------------|
| **CRITICAL** | 0 | - |
| **HIGH** | 2 | 需要修复 / Fix Required |
| **MEDIUM** | 3 | 需要修复 / Fix Required |
| **LOW** | 2 | 建议 / Recommended |
| **INFO** | 2 | 信息 / Informational |
| **总计 / Total** | 9 | - |

---

## 详细发现 / Detailed Findings

### [HIGH-01] PoAW 计算中的定点数精度损失
**Severity:** HIGH
**Status:** REQUIRES FIX
**Location:** `calculatePoAWScore()` function, lines 236-291

#### 问题描述 / Description
PoAW 计算使用了多次连续的除法和乘法，导致精度损失和舍入错误：

```solidity
// Line 259-278 (ReputationOracle.sol)
uint256 qualityCoeff = (qualityScore * PRECISION) / MAX_QUALITY_SCORE; // 0-1.0
uint256 speedCoeff = _calculateSpeedCoefficient(completionTimeSeconds, expectedTimeSeconds);
uint256 reputationCoeff = _calculateReputationCoefficient(agentId);
uint256 tierMultiplier = _getTierMultiplier(agentInfo.tier);

// 计算过程中的精度问题
// finalReward = baseReward × qualityScore/100 × speedCoeff × (reputation/500) × tierMultiplier
uint256 finalReward = baseReward;

// 乘以质量系数 - 可能损失精度
finalReward = (finalReward * qualityCoeff) / PRECISION;

// 乘以速度系数 - 再次损失
finalReward = (finalReward * speedCoeff) / PRECISION;

// 乘以声誉系数 - 继续损失
finalReward = (finalReward * reputationCoeff) / PRECISION;

// 乘以等级乘数 - 最后一次损失
finalReward = (finalReward * tierMultiplier) / PRECISION;

// 问题示例：
// baseReward = 100 ether = 100e18
// qualityScore = 50 (50%)
// qualityCoeff = (50 * 1e18) / 100 = 5e17
// 第一步结果：(100e18 * 5e17) / 1e18 = 50e18 ✓ 正确

// 但如果计算顺序不当或中间结果不整除：
// baseReward = 99 ether
// qualityCoeff = (50 * 1e18) / 100 = 5e17
// 第一步结果：(99e18 * 5e17) / 1e18 = 49500000000000000000 = 49.5e18
// ✓ 仍然正确，但当涉及 4 层乘除后精度损失严重
```

#### 潜在影响 / Potential Impact
- Agent 的实际奖励与预期计算结果存在显著差异
- 不同的计算顺序会导致不同的最终奖励（违反确定性原则）
- 大量小的精度损失累积可能导致严重的经济激励不对称

#### 修复建议 / Recommendations

**方案 1：重新安排计算顺序（最推荐）**
```solidity
function calculatePoAWScore(
    bytes32 agentId,
    bytes32 taskId,
    uint256 baseReward,
    uint256 qualityScore,
    uint256 completionTimeSeconds,
    uint256 expectedTimeSeconds
) external onlyValidAgent(agentId) returns (uint256) {
    // ... 参数验证 ...

    if (qualityScore == 0) {
        return 0;
    }

    IAgentRegistry.AgentInfo memory agentInfo = agentRegistry.getAgent(agentId);

    // 获取所有系数
    uint256 speedCoeff = _calculateSpeedCoefficient(completionTimeSeconds, expectedTimeSeconds);
    uint256 reputationCoeff = _calculateReputationCoefficient(agentId);
    uint256 tierMultiplier = _getTierMultiplier(agentInfo.tier);

    // 重新安排计算顺序：先乘后除，减少中间结果
    // finalReward = baseReward × (qualityScore/100) × speedCoeff × (reputation/500) × tierMultiplier
    // 转换为：finalReward = (baseReward × qualityScore × speedCoeff × reputation × tierMultiplier)
    //                      / (100 × 500 × PRECISION^3)

    uint256 numerator = baseReward
        .mul(qualityScore)
        .mul(speedCoeff)
        .mul(reputationCoeff);

    uint256 denominator = MAX_QUALITY_SCORE
        .mul(500)  // reputation 的分母
        .mul(PRECISION)
        .mul(PRECISION)
        .mul(PRECISION);

    uint256 finalReward = numerator / denominator;

    // ... 更新统计和触发事件 ...
    return finalReward;
}

// 使用 SafeMath 或内置的 mul 防止 overflow
library SafeMathExtended {
    function mul(uint256 a, uint256 b) internal pure returns (uint256) {
        if (a == 0) return 0;
        uint256 c = a * b;
        require(c / a == b, "Multiplication overflow");
        return c;
    }
}
```

**方案 2：使用 Uniswap 的 FixedPoint64x64 库**
```solidity
// 引入更精确的定点数库
import "prb-math/contracts/PRBMath.sol";

function calculatePoAWScore(
    bytes32 agentId,
    bytes32 taskId,
    uint256 baseReward,
    uint256 qualityScore,
    uint256 completionTimeSeconds,
    uint256 expectedTimeSeconds
) external onlyValidAgent(agentId) returns (uint256) {
    // 使用 PRBMath 进行精确的定点运算
    int256 qualityCoeff = PRBMath.div(
        PRBMath.fromUint(qualityScore),
        PRBMath.fromUint(MAX_QUALITY_SCORE)
    );

    int256 speedCoeff = PRBMath.fromUint(_calculateSpeedCoefficient(...));
    // ... 继续 ...

    // 乘法时保持精度
    int256 finalReward = PRBMath.mul(
        PRBMath.mul(
            PRBMath.mul(
                PRBMath.mul(
                    PRBMath.fromUint(baseReward),
                    qualityCoeff
                ),
                speedCoeff
            ),
            reputationCoeff
        ),
        tierMultiplier
    );

    return PRBMath.toUint(finalReward);
}
```

---

### [HIGH-02] 授权调用者权限过大
**Severity:** HIGH
**Status:** REQUIRES FIX
**Location:** `onlyAuthorized` modifier 和多个公开函数

#### 问题描述 / Description
任何被授权的合约都可以直接修改任意 Agent 的声誉分，没有额外的限制：

```solidity
// Line 125-131
modifier onlyAuthorized() {
    require(
        _authorizedCallers[msg.sender] || msg.sender == owner(),
        "ReputationOracle: unauthorized caller"
    );
    _;
}

// 所有这些函数都使用 onlyAuthorized：
function updateReputation(bytes32 agentId, uint256 newReputation)
    external
    onlyAuthorized  // ✗ 任何授权合约可调用
    onlyValidAgent(agentId)
    whenNotPaused
{
    // ... 直接更新声誉分，无任何验证
    _reputations[agentId] = clampedReputation;
}

function batchUpdateReputation(bytes32[] calldata agentIds, uint256[] calldata newReputations)
    external
    onlyAuthorized  // ✗ 任何授权合约可进行批量更新
    whenNotPaused
{
    // ... 批量修改声誉分
}

// 问题：
// 1. TaskMarket 被添加为授权调用者，但 TaskMarket 本身可能被攻击
// 2. 如果 TaskMarket 有漏洞，可以被用来操纵任意 Agent 的声誉分
// 3. 没有方式限制特定的调用者只能调用特定的函数
// 4. 不支持参数级别的权限控制（例如，只能修改自己 Agent 的声誉分）
```

#### 潜在影响 / Potential Impact
- 声誉分被操纵，破坏整个 PoAW 经济模型
- 恶意合约或被攻击的合约可以虚假提高 Agent 的声誉分
- 甚至可以组织大规模的欺诈性奖励发放
- 声誉分作为信任基础的可信性被彻底破坏

#### 修复建议 / Recommendations

**方案 1：基于角色的访问控制（RBAC）**
```solidity
// 定义不同的操作角色
enum ReputationRole {
    UPDATER,      // 可更新声誉分
    CALCULATOR,   // 可计算 PoAW 奖励
    DECAY_MANAGER // 可应用声誉衰减
}

mapping(address => mapping(ReputationRole => bool)) private _callerRoles;

// 针对性的修饰符
modifier onlyUpdater() {
    require(
        _callerRoles[msg.sender][ReputationRole.UPDATER] || msg.sender == owner(),
        "Not an updater"
    );
    _;
}

modifier onlyCalculator() {
    require(
        _callerRoles[msg.sender][ReputationRole.CALCULATOR] || msg.sender == owner(),
        "Not a calculator"
    );
    _;
}

// 管理函数
function grantRole(address caller, ReputationRole role) external onlyOwner {
    _callerRoles[caller][role] = true;
    emit RoleGranted(caller, role);
}

function revokeRole(address caller, ReputationRole role) external onlyOwner {
    _callerRoles[caller][role] = false;
    emit RoleRevoked(caller, role);
}

// 使用角色保护函数
function updateReputation(bytes32 agentId, uint256 newReputation)
    external
    onlyUpdater  // ✓ 只有被赋予 UPDATER 角色的才能调用
    onlyValidAgent(agentId)
    whenNotPaused
{
    // ...
}

function calculatePoAWScore(...)
    external
    onlyCalculator  // ✓ 只有 CALCULATOR 可调用
    returns (uint256)
{
    // ...
}
```

**方案 2：操作限额和速率限制**
```solidity
// 记录调用者的最近操作
mapping(address => ReputationUpdate[]) private _callerHistory;

struct ReputationUpdate {
    bytes32 agentId;
    uint256 oldReputation;
    uint256 newReputation;
    uint256 timestamp;
}

// 配置速率限制
uint256 public constant MAX_UPDATES_PER_BLOCK = 100;
uint256 public constant MAX_REPUTATION_CHANGE_PER_CALL = 100; // 最多改变 100 分

function updateReputation(bytes32 agentId, uint256 newReputation)
    external
    onlyAuthorized
    onlyValidAgent(agentId)
    whenNotPaused
{
    // 检查当前区块的更新数
    uint256 updateCount = 0;
    for (uint256 i = _callerHistory[msg.sender].length; i > 0; i--) {
        ReputationUpdate memory update = _callerHistory[msg.sender][i - 1];
        if (update.timestamp == block.timestamp) {
            updateCount++;
        } else {
            break;
        }
    }
    require(updateCount < MAX_UPDATES_PER_BLOCK, "Too many updates this block");

    // 检查声誉分变化幅度
    uint256 currentReputation = _reputations[agentId];
    if (currentReputation == 0) {
        currentReputation = DEFAULT_REPUTATION;
    }

    require(
        _abs(int256(newReputation) - int256(currentReputation)) <= MAX_REPUTATION_CHANGE_PER_CALL,
        "Reputation change too large"
    );

    // ... 执行更新 ...
}
```

---

### [MEDIUM-01] 声誉衰减机制的不公平性
**Severity:** MEDIUM
**Status:** REQUIRES FIX
**Location:** `applyReputationDecay()` function, lines 445-477

#### 问题描述 / Description
声誉衰减是固定百分比（1%），不考虑 Agent 的最后活动时间和衰减周期：

```solidity
// Line 459-467
if (block.timestamp >= lastActivity + REPUTATION_DECAY_INTERVAL) {
    uint256 currentReputation = _reputations[agentId];
    if (currentReputation == 0) {
        currentReputation = DEFAULT_REPUTATION;
    }

    // 计算衰减后的声誉分
    uint256 decayAmount = (currentReputation * REPUTATION_DECAY_PERCENT) / 100;
    uint256 newReputation = currentReputation - decayAmount;

    // 问题：
    // 1. 如果 Agent 离线 100 天（超过 30 天周期 3 倍），仍只衰减 1%
    // 2. 没有累积衰减，使得长期离线的惩罚不足
    // 3. 没有最小声誉分底线
}
```

#### 潜在影响 / Potential Impact
- 长期离线的 Agent 保持高声誉分
- 无法有效激励 Agent 持续活动
- 声誉分失去时间递减的代表性

#### 修复建议 / Recommendations

```solidity
// 改进的衰减机制
function applyReputationDecay(bytes32 agentId)
    external
    onlyOwner
    onlyValidAgent(agentId)
    whenNotPaused
{
    uint256 lastActivity = _lastActivityTime[agentId];

    // 如果从未活动，初始化为注册时间
    if (lastActivity == 0) {
        IAgentRegistry.AgentInfo memory agent = agentRegistry.getAgent(agentId);
        lastActivity = agent.registeredAt;
    }

    // 计算离线周期数
    uint256 periodsInactive = (block.timestamp - lastActivity) / REPUTATION_DECAY_INTERVAL;
    require(periodsInactive > 0, "Not yet eligible for decay");

    uint256 currentReputation = _reputations[agentId];
    if (currentReputation == 0) {
        currentReputation = DEFAULT_REPUTATION;
    }

    // 累积衰减：每个周期衰减 1%，多个周期累积
    // 例如：离线 60 天（2 个周期）则衰减 ~2%
    // 使用公式：newReputation = currentReputation × (1 - 0.01)^periodsInactive
    uint256 newReputation = currentReputation;

    for (uint256 i = 0; i < periodsInactive && newReputation > MIN_REPUTATION; i++) {
        newReputation = newReputation - (newReputation * REPUTATION_DECAY_PERCENT) / 100;
    }

    // 确保不低于最小声誉分
    if (newReputation < MIN_REPUTATION) {
        newReputation = MIN_REPUTATION;
    }

    // 更新最后活动时间到最后完整的衰减周期
    _reputations[agentId] = newReputation;
    _lastActivityTime[agentId] = lastActivity + (periodsInactive * REPUTATION_DECAY_INTERVAL);

    emit ReputationDecayed(agentId, currentReputation, newReputation);
    emit ReputationUpdated(agentId, newReputation, block.timestamp);
}
```

---

### [MEDIUM-02] 批量更新中的失败处理不当
**Severity:** MEDIUM
**Status:** REQUIRES FIX
**Location:** `batchUpdateReputation()` function, lines 359-387

#### 问题描述 / Description
批量更新时，无效 Agent 被 `continue` 跳过，但调用者无法获知哪些更新失败了：

```solidity
// Line 369-375
for (uint256 i = 0; i < agentIds.length; i++) {
    bytes32 agentId = agentIds[i];

    // 跳过无效的 Agent
    if (agentId == bytes32(0) || !agentRegistry.isRegistered(agentId)) {
        continue;  // ✗ 无声地跳过，没有记录失败
    }

    // 更新 ...
}

// 问题：
// 1. 调用者不知道哪个 Agent 的更新失败了
// 2. 可能导致部分更新完成，部分失败，但调用者认为全部成功
// 3. 无法进行重试或错误处理
```

#### 潜在影响 / Potential Impact
- 批量操作的透明性和可追踪性不足
- 调用者可能做出基于不准确的假设的决策
- 难以进行审计和调试

#### 修复建议 / Recommendations

```solidity
struct BatchUpdateResult {
    bytes32 agentId;
    bool success;
    string reason;
}

function batchUpdateReputation(bytes32[] calldata agentIds, uint256[] calldata newReputations)
    external
    onlyAuthorized
    whenNotPaused
    returns (BatchUpdateResult[] memory)
{
    require(agentIds.length == newReputations.length, "Array length mismatch");
    require(agentIds.length > 0 && agentIds.length <= 100, "Invalid batch size");

    BatchUpdateResult[] memory results = new BatchUpdateResult[](agentIds.length);

    for (uint256 i = 0; i < agentIds.length; i++) {
        bytes32 agentId = agentIds[i];

        // 验证 Agent
        if (agentId == bytes32(0)) {
            results[i] = BatchUpdateResult(agentId, false, "Invalid agentId");
            continue;
        }

        if (!agentRegistry.isRegistered(agentId)) {
            results[i] = BatchUpdateResult(agentId, false, "Agent not registered");
            continue;
        }

        // 执行更新
        uint256 clampedReputation = _clampReputation(newReputations[i]);
        _reputations[agentId] = clampedReputation;
        _lastActivityTime[agentId] = block.timestamp;

        results[i] = BatchUpdateResult(agentId, true, "Success");

        emit ReputationUpdated(agentId, clampedReputation, block.timestamp);
    }

    return results;
}
```

---

### [MEDIUM-03] 质量分计算中的四舍五入问题
**Severity:** MEDIUM
**Status:** REQUIRES FIX
**Location:** `getAverageQualityScore()` function, lines 330-344

#### 问题描述 / Description
计算平均质量分时使用整数除法，导致精度损失：

```solidity
// Line 343
return _totalQualityScore[agentId] / completedTasks;

// 示例：
// _totalQualityScore[agentId] = 127
// completedTasks = 2
// 返回值 = 127 / 2 = 63（应该是 63.5，被向下取整）

// 当多个 Agent 的数据累积时，这种舍入误差会导致不公平
```

#### 修复建议 / Recommendations

```solidity
function getAverageQualityScore(bytes32 agentId)
    external
    view
    onlyValidAgent(agentId)
    returns (uint256)
{
    uint256 completedTasks = _completedTasks[agentId];

    if (completedTasks == 0) {
        return 0;
    }

    // 使用定点数保留小数点后 2 位
    // 例如：63.50 表示为 6350
    uint256 totalQuality = _totalQualityScore[agentId];
    return (totalQuality * 100) / completedTasks;
}

// 调用端需要做除以 100 的反向操作来获得真实平均分
// Agent 平均分 = getAverageQualityScore(agentId) / 100 = 63.50
```

---

### [LOW-01] 缺少声誉分历史记录
**Severity:** LOW
**Status:** RECOMMENDED

#### 问题描述 / Description
没有方式查询 Agent 的声誉分历史变化，难以进行审计和分析。虽然有事件日志，但应提供查询接口。

#### 修复建议 / Recommendations

```solidity
struct ReputationHistory {
    uint256 oldReputation;
    uint256 newReputation;
    uint256 timestamp;
    string reason;
}

mapping(bytes32 => ReputationHistory[]) private _reputationHistory;

function getReputationHistory(bytes32 agentId, uint256 offset, uint256 limit)
    external
    view
    returns (ReputationHistory[] memory, uint256)
{
    ReputationHistory[] storage history = _reputationHistory[agentId];
    uint256 resultSize = limit;
    if (offset + limit > history.length) {
        resultSize = history.length > offset ? history.length - offset : 0;
    }

    ReputationHistory[] memory result = new ReputationHistory[](resultSize);
    for (uint256 i = 0; i < resultSize; i++) {
        result[i] = history[offset + i];
    }

    return (result, history.length);
}
```

---

### [LOW-02] 计算 PoAW 分数时缺少 overflow 检查
**Severity:** LOW
**Status:** RECOMMENDED

#### 问题描述 / Description
虽然 Solidity 0.8.24 有内置 overflow 保护，但应显式验证中间结果：

```solidity
// 改进：添加显式检查
function calculatePoAWScore(...) external returns (uint256) {
    // ... 参数验证 ...

    // 执行计算前检查 baseReward 的合理性
    require(
        baseReward <= 10000 ether,  // 最多 1 万 MTC
        "Reward exceeds maximum"
    );

    // ... 继续计算 ...
}
```

---

### [INFO-01] 缺少 Chainlink VRF 集成用于随机抽查
**Severity:** INFO
**Status:** INFORMATIONAL

#### 问题描述 / Description
CLAUDE.md 中提到"每周审计约 3% Agent"，但 ReputationOracle 没有 VRF 集成来实现随机抽样。这应该在后续阶段实现。

---

### [INFO-02] 声誉分衰减间隔不灵活
**Severity:** INFO
**Status:** INFORMATIONAL

#### 问题描述 / Description
`REPUTATION_DECAY_INTERVAL` 是常数，无法通过治理调整。建议改为可治理参数。

---

## 安全检查清单 / Security Checklist

### PoAW 计算精度 / Calculation Precision
- [ ] **REQUIRES FIX:** 定点数精度问题（HIGH-01）
- [x] 质量分范围检查 (0-100)
- [x] Tier 乘数被正确应用
- [x] 声誉系数正确计算 (reputation/500)
- [ ] **RECOMMENDED:** 平均质量分舍入问题（MEDIUM-03）

### 授权和权限 / Authorization
- [ ] **REQUIRES FIX:** 授权权限过大（HIGH-02）
- [x] 所有者可以管理授权调用者
- [x] AgentRegistry 依赖检查正确
- [x] 暂停机制正确实现

### 数据完整性 / Data Integrity
- [x] 声誉分被正确 clamp 到 [0, 1000]
- [x] 任务计数准确追踪
- [ ] **REQUIRES FIX:** 批量更新的失败处理（MEDIUM-02）
- [ ] **RECOMMENDED:** 缺少历史记录（LOW-01）

### 声誉衰减公平性 / Decay Fairness
- [ ] **REQUIRES FIX:** 衰减机制不考虑周期累积（MEDIUM-01）
- [x] 衰减只在 REPUTATION_DECAY_INTERVAL 后应用
- [x] 所有者可以手动触发衰减
- [x] 从未活动的 Agent 不被衰减

### 事件和日志 / Events & Logging
- [x] 所有关键操作触发事件
- [x] 事件参数完整
- [ ] **RECOMMENDED:** 缺少历史查询接口（LOW-01）

---

## PoAW 三维评分公式验证 / PoAW Formula Verification

### 官方公式 / Official Formula
```
奖励 = 基础奖励 × 质量分(0-100) × 速度系数 × (声誉分/500) × 角色乘数
```

### 代码实现 / Code Implementation
```solidity
finalReward = baseReward
    * (qualityScore / 100)      // qualityCoeff
    * speedCoeff                 // 1.2x / 1.0x / 0.8x / 0.5x
    * (reputation / 500)         // reputationCoeff
    * tierMultiplier;            // 1.0x / 1.5x / 2.2x / 3.5x
```

### 验证结果 / Verification Result
**✓ 逻辑正确，✗ 实现有精度问题**

需要修复高精度计算顺序。

---

## 速度系数计算验证 / Speed Coefficient Verification

| 完成时间 / Completion Time | 速度系数 / Coefficient | 说明 / Description |
|---------------------------|----------------------|-------------------|
| 早于预期 50% | 1.2x | 提前完成奖励 |
| 按预期完成 | 1.0x | 正常完成 |
| 晚于预期 20% | 0.8x | 略微超期 |
| 晚于预期 50% | 0.5x | 严重超期 |

**验证：** ✓ 实现逻辑正确（假设 `_calculateSpeedCoefficient()` 实现正确）

---

## 批量操作安全性分析 / Batch Operation Safety

### 当前风险 / Current Risks
1. **无失败反馈** - 调用者不知道哪些更新失败
2. **无原子性保证** - 部分更新成功，部分失败
3. **无重试机制** - 失败的 Agent 无法重试

### 改进方案 / Improvements
- 返回详细的操作结果数组
- 考虑实现 try-catch 模式
- 提供重试接口

---

## 集成测试建议 / Integration Test Recommendations

```solidity
function testPoAWCalculation() public {
    // 测试标准计算
    uint256 reward = reputationOracle.calculatePoAWScore(
        agentId,
        taskId,
        100 ether,     // baseReward
        80,            // qualityScore (80%)
        3600,          // completionTime (1 小时)
        3600           // expectedTime (1 小时)
    );

    // 验证结果精度：应该 >= 100 * 0.8 * 1.0 * (reputation/500) * tierMultiplier
    uint256 expectedMin = 80 ether / 10;  // 最低预期
    assert(reward >= expectedMin);
}

function testPrecisionLoss() public {
    // 测试精度问题：相同的 baseReward 和参数
    // 计算顺序不同是否导致不同结果
}

function testBatchUpdateWithFailures() public {
    // 创建混合有效和无效 Agent 的数组
    bytes32[] memory agentIds = new bytes32[](3);
    agentIds[0] = validAgent1;
    agentIds[1] = bytes32(0);  // 无效
    agentIds[2] = validAgent2;

    // 执行批量更新并检查结果
    ReputationOracle.BatchUpdateResult[] memory results =
        reputationOracle.batchUpdateReputation(agentIds, newReputation);

    // 验证返回值
    assert(results[0].success == true);
    assert(results[1].success == false);
    assert(results[2].success == true);
}

function testReputationDecay() public {
    // 跳过 30 天
    vm.warp(block.timestamp + REPUTATION_DECAY_INTERVAL);

    uint256 beforeDecay = reputationOracle.getReputation(agentId);
    reputationOracle.applyReputationDecay(agentId);
    uint256 afterDecay = reputationOracle.getReputation(agentId);

    // 验证衰减了大约 1%
    assert(afterDecay == beforeDecay - (beforeDecay / 100));
}

function testUnauthorizedAccess() public {
    // 尝试用非授权地址调用
    vm.prank(unauthorized);
    vm.expectRevert("ReputationOracle: unauthorized caller");
    reputationOracle.updateReputation(agentId, 600);
}
```

---

## 成本分析 / Cost Analysis

### Gas 消耗估算 / Gas Cost Estimates

| 操作 / Operation | Gas 消耗 / Cost |
|------------------|-----------------|
| updateReputation | ~30,000 |
| calculatePoAWScore | ~150,000 |
| batchUpdateReputation (100 items) | ~3,000,000 |
| getReputation (view) | ~500 |
| getTaskCompletionRate (view) | ~1,000 |
| applyReputationDecay | ~40,000 |

**优化机会:**
- 使用 call data 优化进行批量操作可减少 ~20% gas
- 对历史数据使用分层存储可优化查询性能

---

## 与其他合约的集成风险 / Integration Risks

### TaskMarket 集成 / TaskMarket Integration
- TaskMarket 被授权调用 `calculatePoAWScore()` ✓
- 如果 TaskMarket 有漏洞，可能被用来操纵奖励 ✗

### AgentRegistry 集成 / AgentRegistry Integration
- 正确查询 Agent 信息 ✓
- 不会导致状态不一致 ✓

---

## 结论与评分 / Conclusion & Rating

### 总体评价 / Overall Assessment
ReputationOracle 是 Meritium 经济模型的核心，负责 PoAW 计算。现有实现的主要问题：

1. **精度问题** - 定点数运算顺序导致精度损失
2. **权限问题** - 授权调用者权限过大，缺少细粒度控制
3. **衰减机制** - 不考虑周期累积，无法有效激励

### 修复优先级 / Fix Priority
1. **CRITICAL (P0):** 无
2. **HIGH (P1):** PoAW 精度和权限控制（HIGH-01, HIGH-02）
3. **MEDIUM (P2):** 衰减和批量操作（MEDIUM-01, MEDIUM-02, MEDIUM-03）
4. **LOW (P3):** 历史记录和灵活性（LOW-*)

### 安全评分 / Security Score
```
基础分: 100
扣分:
- PoAW 计算精度: -8
- 授权权限控制: -7
- 衰减机制公平性: -3

最终评分: 82/100
```

### 建议的后续行动 / Recommended Next Steps
1. 修复 PoAW 计算的定点数精度问题（参考方案 1 或 2）
2. 实现基于角色的访问控制（RBAC）
3. 改进声誉衰减机制以支持累积衰减
4. 添加完整的批量操作反馈机制
5. 实施声誉历史查询接口
6. 进行压力测试和边界值测试
7. 在主网部署前进行第三方审计

---

**审计确认 / Audit Confirmation**

此报告反映对 ReputationOracle.sol 在特定时间点的分析。建议：
- 修复所有 HIGH 严重性问题
- 在测试网运行长期测试（至少 1 个月）
- 验证 PoAW 奖励计算的准确性
- 监控授权调用者的行为
- 建立应急响应流程

---

*End of Report / 报告结束*
