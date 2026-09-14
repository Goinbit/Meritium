# SlashManager.sol 代码摘要 / Code Summary

## 关键数据结构 / Key Data Structures

### SlashRecord 结构体
```solidity
struct SlashRecord {
    bytes32 agentId;        // Agent ID
    SlashLevel level;       // 惩罚等级 (MINOR/MEDIUM/MAJOR/CRITICAL)
    uint256 slashedAmount;  // 被没收金额
    uint64 timestamp;       // 惩罚时间戳
    string reason;          // 惩罚原因
    bool executed;          // 是否已执行
}
```

### 存储映射概览
```solidity
// 惩罚历史: agentId → SlashRecord[]
mapping(bytes32 => SlashRecord[]) private _slashHistory;

// 永久封禁标志: agentId → bool
mapping(bytes32 => bool) private _banned;

// 累计惩罚金额: agentId → uint256
mapping(bytes32 => uint256) private _totalSlashed;

// 授权惩罚者: address → bool
mapping(address => bool) private _slashers;

// MINOR 计数用于自动升级: agentId → uint256
mapping(bytes32 => uint256) private _minorSlashCount;

// 罚没资金池余额
uint256 private _slashPool;
```

---

## 核心业务逻辑 / Core Business Logic

### slash() 函数的关键代码块

#### 1. 权限与状态验证
```solidity
function slash(
    bytes32 agentId,
    SlashLevel level,
    string calldata reason
)
    external
    onlySlasher              // 检查授权
    whenNotPaused            // 检查暂停状态
    nonReentrant             // 防重入
    onlyRegisteredAgent(agentId)  // 检查注册
    notBanned(agentId)       // 检查未被封禁
{
```

#### 2. 获取 Agent 信息与计算惩罚
```solidity
IAgentRegistry.AgentInfo memory agentInfo = 
    agentRegistry.getAgent(agentId);
require(agentInfo.stakedAmount > 0, "agent has no stake");

uint256 slashAmount = _calculateSlashAmount(
    agentInfo.stakedAmount,
    level
);
```

#### 3. CRITICAL 级别特殊处理
```solidity
if (level == SlashLevel.CRITICAL) {
    _banned[agentId] = true;  // 设置永久封禁
    agentRegistry.deactivateAgent(agentId);  // 停用 Agent
    emit AgentBanned(agentId, reason);
}
```

#### 4. 资金池和累计统计
```solidity
_slashPool += slashAmount;           // 累积到资金池
_totalSlashed[agentId] += slashAmount; // 累积该 Agent 的总惩罚
```

#### 5. 声誉分降低
```solidity
_reduceReputation(agentId, level);
```

#### 6. 自动升级逻辑
```solidity
if (level == SlashLevel.MINOR) {
    _minorSlashCount[agentId]++;
    if (_minorSlashCount[agentId] >= AUTO_ESCALATE_MINOR_COUNT) {
        // 自动升级为 MEDIUM
        SlashLevel escalatedLevel = SlashLevel.MEDIUM;
        uint256 escalatedAmount = _calculateSlashAmount(
            agentInfo.stakedAmount,
            escalatedLevel
        );
        _slashPool += escalatedAmount;
        _totalSlashed[agentId] += escalatedAmount;
        _reduceReputation(agentId, escalatedLevel);
        _minorSlashCount[agentId] = 0;

        // 记录升级后的惩罚
        _slashHistory[agentId].push(SlashRecord({
            agentId: agentId,
            level: escalatedLevel,
            slashedAmount: escalatedAmount,
            timestamp: uint64(block.timestamp),
            reason: string(abi.encodePacked(
                "Auto-escalated from MINOR: ", reason
            )),
            executed: true
        }));

        emit AutoEscalated(agentId, SlashLevel.MINOR, escalatedLevel);
        emit AgentSlashed(agentId, escalatedLevel, escalatedAmount, reason);
        return;  // 提前返回，避免记录重复
    }
}
```

#### 7. 记录历史与发出事件
```solidity
_slashHistory[agentId].push(SlashRecord({
    agentId: agentId,
    level: level,
    slashedAmount: slashAmount,
    timestamp: uint64(block.timestamp),
    reason: reason,
    executed: true
}));

emit AgentSlashed(agentId, level, slashAmount, reason);
```

---

## 内部工具函数 / Internal Utility Functions

### _calculateSlashAmount() - 惩罚金额计算

```solidity
function _calculateSlashAmount(
    uint256 stakedAmount,
    SlashLevel level
) internal pure returns (uint256) {
    uint256 rate;
    
    if (level == SlashLevel.MINOR) {
        rate = MINOR_RATE;      // 100
    } else if (level == SlashLevel.MEDIUM) {
        rate = MEDIUM_RATE;     // 1000
    } else if (level == SlashLevel.MAJOR) {
        rate = MAJOR_RATE;      // 3000
    } else if (level == SlashLevel.CRITICAL) {
        rate = CRITICAL_RATE;   // 10000
    } else {
        revert("invalid slash level");
    }

    return (stakedAmount * rate) / BASIS_POINTS;  // 除以 10000
}
```

**计算示例**:
- MINOR: 500 ether * 100 / 10000 = 5 ether
- MEDIUM: 500 ether * 1000 / 10000 = 50 ether
- MAJOR: 500 ether * 3000 / 10000 = 150 ether
- CRITICAL: 500 ether * 10000 / 10000 = 500 ether

### _reduceReputation() - 声誉分降低

```solidity
function _reduceReputation(bytes32 agentId, SlashLevel level) internal {
    uint256 reduction;

    if (level == SlashLevel.MINOR) {
        reduction = MINOR_REP_REDUCTION;      // 50
    } else if (level == SlashLevel.MEDIUM) {
        reduction = MEDIUM_REP_REDUCTION;     // 150
    } else if (level == SlashLevel.MAJOR) {
        reduction = MAJOR_REP_REDUCTION;      // 300
    } else if (level == SlashLevel.CRITICAL) {
        reduction = CRITICAL_REP_REDUCTION;   // 1000
    }

    // 调用 ReputationOracle 获取当前声誉
    try reputationOracle.getReputation(agentId) returns (uint256 currentRep) {
        uint256 newRep;
        if (currentRep >= reduction) {
            newRep = currentRep - reduction;
        } else {
            newRep = 0;  // 防止下溢
        }
        reputationOracle.updateReputation(agentId, newRep);
    } catch {
        // Fallback: 如果获取失败，直接设为 0
        reputationOracle.updateReputation(agentId, 0);
    }
}
```

---

## 扩展管理函数 / Extended Management Functions

### Slasher 管理

```solidity
function addSlasher(address slasher) external onlyOwner {
    require(slasher != address(0), "invalid slasher address");
    require(!_slashers[slasher], "already a slasher");
    
    _slashers[slasher] = true;
    emit SlasherAdded(slasher);
}

function removeSlasher(address slasher) external onlyOwner {
    require(_slashers[slasher], "not a slasher");
    
    _slashers[slasher] = false;
    emit SlasherRemoved(slasher);
}
```

### 紧急全额惩罚

```solidity
function emergencySlash(bytes32 agentId)
    external
    onlyOwner
    whenNotPaused
    nonReentrant
{
    require(agentRegistry.isRegistered(agentId), "agent not registered");
    
    IAgentRegistry.AgentInfo memory agentInfo = agentRegistry.getAgent(agentId);
    require(agentInfo.stakedAmount > 0, "agent has no stake");

    // 全额没收
    uint256 slashAmount = agentInfo.stakedAmount;
    _slashPool += slashAmount;
    _totalSlashed[agentId] += slashAmount;

    // 设置封禁
    _banned[agentId] = true;

    // 停用 Agent
    if (agentInfo.isActive) {
        agentRegistry.deactivateAgent(agentId);
    }

    // 声誉归零
    try reputationOracle.updateReputation(agentId, 0) {} catch {}

    // 记录
    _slashHistory[agentId].push(SlashRecord({
        agentId: agentId,
        level: SlashLevel.CRITICAL,
        slashedAmount: slashAmount,
        timestamp: uint64(block.timestamp),
        reason: "Emergency slash by owner",
        executed: true
    }));

    emit EmergencySlashed(agentId, slashAmount);
    emit AgentBanned(agentId, "Emergency slash");
}
```

---

## 修饰符定义 / Modifier Definitions

```solidity
// 检查授权
modifier onlySlasher() {
    require(
        _slashers[msg.sender] || msg.sender == owner(),
        "SlashManager: not authorized slasher"
    );
    _;
}

// 检查注册
modifier onlyRegisteredAgent(bytes32 agentId) {
    require(
        agentRegistry.isRegistered(agentId),
        "SlashManager: agent not registered"
    );
    _;
}

// 检查未封禁
modifier notBanned(bytes32 agentId) {
    require(!_banned[agentId], "SlashManager: agent is banned");
    _;
}
```

---

## 测试覆盖示例 / Test Coverage Examples

### 基础功能测试
```solidity
function testSlashMinor() public {
    uint256 slashAmount = slashManager.getSlashAmount(
        agentId1,
        ISlashManager.SlashLevel.MINOR
    );
    assertEq(slashAmount, 5 ether, "1% of 500");

    vm.prank(slasher);
    slashManager.slash(agentId1, ISlashManager.SlashLevel.MINOR, "Test");

    ISlashManager.SlashRecord[] memory history = 
        slashManager.getSlashHistory(agentId1);
    assertEq(history.length, 1);
    assertEq(history[0].slashedAmount, 5 ether);
}
```

### 自动升级测试
```solidity
function testAutoEscalation() public {
    // 第 1、2 次 MINOR
    vm.prank(owner);
    slashManager.slash(agentId, SlashLevel.MINOR, "1");
    vm.prank(owner);
    slashManager.slash(agentId, SlashLevel.MINOR, "2");

    // 第 3 次 MINOR → 触发自动升级
    vm.prank(owner);
    slashManager.slash(agentId, SlashLevel.MINOR, "3");

    // 验证: 应有多条记录，包括自动升级的 MEDIUM
    uint256 slashCount = slashManager.getSlashCount(agentId);
    assertGe(slashCount, 2);

    // 验证池: 5 + 5 + 5 + 50 = 65
    uint256 expectedPool = 65 * 1 ether;
    assertEq(slashManager.getSlashPoolBalance(), expectedPool);
}
```

---

## 常数与配置 / Constants & Configuration

```solidity
// 惩罚比例 (basis points)
uint256 public constant MINOR_RATE = 100;       // 1%
uint256 public constant MEDIUM_RATE = 1000;     // 10%
uint256 public constant MAJOR_RATE = 3000;      // 30%
uint256 public constant CRITICAL_RATE = 10000;  // 100%
uint256 public constant BASIS_POINTS = 10000;

// 声誉扣减
uint256 public constant MINOR_REP_REDUCTION = 50;
uint256 public constant MEDIUM_REP_REDUCTION = 150;
uint256 public constant MAJOR_REP_REDUCTION = 300;
uint256 public constant CRITICAL_REP_REDUCTION = 1000;

// 自动升级阈值
uint256 public constant AUTO_ESCALATE_MINOR_COUNT = 3;
```

---

## 安全检查点 / Security Checkpoints

| 检查 | 位置 | 目的 |
|------|------|------|
| `onlySlasher` | slash() 入口 | 权限控制 |
| `whenNotPaused` | slash() 入口 | 紧急停止 |
| `nonReentrant` | 涉及转账的函数 | 防重入 |
| `onlyRegisteredAgent` | slash() 入口 | Agent 验证 |
| `notBanned` | slash() 入口 | 防止二次惩罚 |
| 零值检查 | _reduceReputation() | 防止下溢 |
| Try-catch | reputationOracle 调用 | 故障容错 |

---

## 部署依赖关系 / Deployment Dependencies

```
SlashManager
├── 依赖: AgentRegistry
│   └── 方法: isRegistered(), getAgent(), deactivateAgent()
├── 依赖: ReputationOracle
│   └── 方法: getReputation(), updateReputation()
└── 继承:
    ├── Ownable (OpenZeppelin)
    ├── ReentrancyGuard (OpenZeppelin)
    └── Pausable (OpenZeppelin)
```

---

**生成日期**: 2026-04-01
**代码质量**: Production-ready

