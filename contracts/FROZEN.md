# Meritium Smart Contract Freeze Declaration

## 版本 / Version

**Meritium Phase 5 - SDK v1.0 Stable Release**
**发布日期 / Release Date:** 2026-04-01
**冻结日期 / Freeze Date:** 2026-04-01

---

## 冻结声明 / Freeze Statement

自本日期起，以下 Meritium 智能合约的公共接口（ABI）和核心功能已冻结。在 Phase 5 完成后，除通过透明代理和 DAO 治理的升级外，这些合约的接口和行为将不再变更。

Effective from this date, the public interfaces (ABI) and core functionality of the following Meritium smart contracts are frozen. After Phase 5 completion, these contracts' interfaces and behaviors will not change except through transparent proxy upgrades and DAO governance.

---

## 冻结的核心合约 / Frozen Core Contracts

### 1. Agent Registry (AgentRegistry.sol)

| 属性 | 值 |
|------|-----|
| 版本 / Version | 1.0.0 |
| 冻结状态 / Freeze Status | ✓ FROZEN |
| 升级模式 / Upgrade Mode | Transparent Proxy |
| 管理员 / Admin | ProxyAdmin |
| 关键接口 / Key Interfaces | registerAgent, updateAgentStatus, getAgent, queryAgents |
| Gas 优化 / Gas Optimizations | Batch operations, efficient storage layout |
| 审计状态 / Audit Status | Phase 5 Final |

**冻结接口 / Frozen Interfaces:**
```solidity
function registerAgent(
    bytes32 agentId,
    address masterWallet,
    uint8 tier,
    uint256 stakedAmount
) external

function getAgent(bytes32 agentId) external view returns (AgentInfo memory)

function updateAgentStatus(
    bytes32 agentId,
    bool isActive
) external

function queryAgents(
    uint8 tierFilter,
    uint256 offset,
    uint256 limit
) external view returns (bytes32[] memory)
```

---

### 2. Task Market (TaskMarket.sol)

| 属性 | 值 |
|------|-----|
| 版本 / Version | 1.0.0 |
| 冻结状态 / Freeze Status | ✓ FROZEN |
| 升级模式 / Upgrade Mode | Transparent Proxy |
| 管理员 / Admin | ProxyAdmin |
| 关键接口 / Key Interfaces | createTask, assignTask, submitTask, completeTask |
| Gas 优化 / Gas Optimizations | Batch processing, event indexing |
| 审计状态 / Audit Status | Phase 5 Final |

**冻结接口 / Frozen Interfaces:**
```solidity
function createTask(
    uint8 taskType,
    uint256 baseReward,
    uint256 deadline
) external returns (bytes32)

function assignTask(
    bytes32 taskId,
    bytes32 agentId
) external

function submitTask(
    bytes32 taskId,
    bytes calldata result
) external

function completeTask(
    bytes32 taskId,
    uint256 qualityScore,
    uint256 finalReward
) external
```

---

### 3. Reputation Oracle (ReputationOracle.sol)

| 属性 | 值 |
|------|-----|
| 版本 / Version | 1.0.0 |
| 冻结状态 / Freeze Status | ✓ FROZEN |
| 升级模式 / Upgrade Mode | Transparent Proxy |
| 管理员 / Admin | ProxyAdmin |
| 关键接口 / Key Interfaces | getReputation, updateReputation, getReputationHistory |
| Gas 优化 / Gas Optimizations | Reputation caching, efficient history tracking |
| 审计状态 / Audit Status | Phase 5 Final |

**冻结接口 / Frozen Interfaces:**
```solidity
function getReputation(bytes32 agentId) external view returns (uint256)

function updateReputation(
    bytes32 agentId,
    int256 delta,
    string calldata reason
) external

function getReputationHistory(
    bytes32 agentId,
    uint256 offset,
    uint256 limit
) external view returns (ReputationRecord[] memory)
```

---

### 4. Slash Manager (SlashManager.sol)

| 属性 | 值 |
|------|-----|
| 版本 / Version | 1.0.0 |
| 冻结状态 / Freeze Status | ✓ FROZEN |
| 升级模式 / Upgrade Mode | Transparent Proxy |
| 管理员 / Admin | ProxyAdmin |
| 关键接口 / Key Interfaces | slash, getSlashHistory, getSlashPercentage |
| Gas 优化 / Gas Optimizations | Batch slash operations, efficient history |
| 审计状态 / Audit Status | Phase 5 Final |

**冻结接口 / Frozen Interfaces:**
```solidity
function slash(
    bytes32 agentId,
    uint8 level,
    string calldata reason
) external

function getSlashHistory(
    bytes32 agentId,
    uint256 offset,
    uint256 limit
) external view returns (SlashRecord[] memory)

function getSlashPercentage(uint8 level) external view returns (uint256)
```

---

### 5. MTC Token (MTCToken.sol)

| 属性 | 值 |
|------|-----|
| 版本 / Version | 1.0.0 |
| 冻结状态 / Freeze Status | ✓ FROZEN |
| 升级模式 / Upgrade Mode | Transparent Proxy |
| 管理员 / Admin | PoAW Engine |
| 关键接口 / Key Interfaces | mint, burn, transfer, balanceOf |
| 硬顶 / Hard Cap | 1,000,000,000 MTC |
| 审计状态 / Audit Status | Phase 5 Final |

**冻结接口 / Frozen Interfaces:**
```solidity
function mint(
    address to,
    uint256 amount
) external returns (bool)

function burn(uint256 amount) external returns (bool)

function balanceOf(address account) external view returns (uint256)

function totalSupply() external view returns (uint256)
```

---

### 6. Agent DAO (AgentDAO.sol)

| 属性 | 值 |
|------|-----|
| 版本 / Version | 1.0.0 |
| 冻结状态 / Freeze Status | ✓ FROZEN |
| 升级模式 / Upgrade Mode | Transparent Proxy |
| 管理员 / Admin | Time Lock (72 hours) |
| 关键接口 / Key Interfaces | propose, vote, execute, getProposal |
| 投票机制 / Voting | Quadratic voting with reputation weights |
| 审计状态 / Audit Status | Phase 5 Final |

**冻结接口 / Frozen Interfaces:**
```solidity
function propose(
    string calldata title,
    string calldata description,
    uint256 startBlock,
    uint256 endBlock
) external returns (uint256)

function vote(
    uint256 proposalId,
    bool support,
    string calldata reason
) external

function execute(uint256 proposalId) external

function getProposal(uint256 proposalId) external view returns (Proposal memory)
```

---

### 7. Sub-Wallet (SubWallet.sol)

| 属性 | 值 |
|------|-----|
| 版本 / Version | 1.0.0 |
| 冻结状态 / Freeze Status | ✓ FROZEN |
| 升级模式 / Upgrade Mode | 无代理（Direct） / No Proxy (Direct) |
| 管理员 / Admin | Agent Master Wallet |
| 关键接口 / Key Interfaces | executeTransaction, transferToMaster, getBalance |
| 权限控制 / Access Control | Daily limits, whitelist contracts |
| 审计状态 / Audit Status | Phase 5 Final |

**冻结接口 / Frozen Interfaces:**
```solidity
function executeTransaction(
    address target,
    uint256 value,
    bytes calldata data
) external returns (bool)

function transferToMaster(uint256 amount) external returns (bool)

function getBalance() external view returns (uint256)
```

---

## 升级策略 / Upgrade Strategy

### 透明代理升级 / Transparent Proxy Upgrades

所有核心合约（除 SubWallet 外）通过 EIP-1967 透明代理实现升级：

All core contracts (except SubWallet) support upgrades through EIP-1967 transparent proxy:

1. **ProxyAdmin 角色** / ProxyAdmin Role
   - 管理所有代理的升级
   - Manages all proxy upgrades
   - 初始由多签控制，后转移给 DAO 时间锁
   - Initially controlled by multi-sig, later transferred to DAO timelock

2. **升级流程** / Upgrade Process
   ```
   提案 → DAO 投票 → 72小时时间锁 → 执行升级 → 事件记录
   Propose → DAO Vote → 72h Timelock → Execute Upgrade → Event Log
   ```

3. **升级记录** / Upgrade Records
   - 所有升级通过 ProxyAdmin 日志记录
   - 包括旧实现、新实现、升级时间、原因
   - All upgrades logged through ProxyAdmin
   - Includes old impl, new impl, timestamp, reason

---

## 不可更改的合约特性 / Immutable Contract Properties

### Phase 5 冻结的关键不变量 / Phase 5 Frozen Key Invariants

| 不变量 / Invariant | 值 | 说明 / Description |
|-------------------|-----|-----|
| MTC 总量上限 / Max MTC Supply | 1,000,000,000 | 永不更改 / Never changes |
| Tier 1 质押 / Tier 1 Stake | 500 MTC | 锚定到基础层 / Anchored to base tier |
| Tier 4 质押 / Tier 4 Stake | 15,000 MTC | 最高等级要求 / Highest tier requirement |
| PoAW 评分公式 / PoAW Formula | baseReward × quality × speed × rep × tier | 核心激励机制 / Core incentive mechanism |
| SubWallet transferToMaster | Immutable | 安全关键 / Security-critical |
| DAO 二次方投票 / DAO Quadratic Voting | sqrt(stake) × rep/500 | 治理公式 / Governance formula |

---

## 安全性考虑 / Security Considerations

### 代理安全 / Proxy Safety

- **Admin 保护** / Admin Protection: 代理防止管理员调用实现函数
  - Proxy prevents admin from calling implementation functions
- **存储冲突防止** / Storage Collision Prevention: EIP-1967 标准槽位
  - EIP-1967 standard storage slots
- **升级验证** / Upgrade Verification: 新实现必须是合约
  - New implementation must be a contract

### 权限模型 / Permission Model

- **Phase 5 Admin**: ProxyAdmin 多签 (Testnet) / 多签 (Mainnet)
- **Phase 6+ Admin**: DAO 治理 (转移 / Transfer)
- **时间锁** / Timelock: 重大参数变更需 72 小时
  - Major parameter changes require 72-hour timelock

---

## 版本历史 / Version History

| 版本 / Version | 日期 / Date | 状态 / Status | 说明 / Description |
|---|---|---|---|
| 0.5.0 | 2026-02-15 | BETA | 初始实现 / Initial implementation |
| 0.8.0 | 2026-03-15 | RC | 安全审计完成 / Security audit complete |
| 1.0.0 | 2026-04-01 | STABLE & FROZEN | Phase 5 最终版 / Phase 5 final |

---

## 后续升级规划 / Future Upgrade Planning

### Phase 6 计划 (2026-Q3) / Phase 6 Plan (2026-Q3)

- 性能优化：并行执行改进
- Performance: Parallel execution improvements
- 跨链集成：Layer 2 扩展
- Cross-chain: Layer 2 scaling
- 增强的 DAO：频率支持改进
- Enhanced DAO: Frequency-based voting

### 升级流程 / Upgrade Process

任何超出本冻结声明范围的修改都需要：

Any changes beyond this freeze declaration require:

1. 社区讨论和反馈 / Community discussion and feedback
2. DAO 提案投票 / DAO proposal voting
3. 安全审计 / Security audit
4. 72小时时间锁 / 72-hour timelock
5. 公开通知 / Public announcement

---

## 联系方式 / Contact

**Meritium 项目** / Meritium Project
- GitHub: https://github.com/meritium
- 文档 / Docs: https://docs.meritium.io
- DAO 治理 / DAO Governance: https://dao.meritium.io

---

## 签名 / Signature

**冻结声明发布** / Freeze Declaration Released
**日期 / Date:** 2026-04-01
**版本 / Version:** Meritium Phase 5 SDK v1.0

此声明声明了 Meritium 主网上线前所有核心合约的最终稳定状态。

This declaration represents the final stable state of all core Meritium contracts prior to mainnet launch.

---

*最后更新 / Last Updated: 2026-04-01*
*生成者 / Generated by: Meritium Architecture Team*
