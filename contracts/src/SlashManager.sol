// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {ISlashManager} from "./interfaces/ISlashManager.sol";
import {IAgentRegistry} from "./interfaces/IAgentRegistry.sol";
import {IReputationOracle} from "./interfaces/IReputationOracle.sol";

/**
 * @title SlashManager
 * @dev 惩罚执行管理的完整实现 / Complete implementation of slash/penalty management
 *
 * 核心功能 / Core Features:
 * - 四级惩罚机制 (1%, 10%, 30%, 100%) / 4-level slash system
 * - Agent 永久封禁管理 / Agent permanent ban management
 * - 惩罚历史记录 / Slash history tracking
 * - 罚没资金池管理 / Slash pool management
 * - 自动升级机制 (3次MINOR自动升级MEDIUM) / Auto-escalation mechanism
 * - 授权惩罚者管理 / Authorized slasher management
 * - 紧急全额惩罚 / Emergency full slash
 *
 * 惩罚等级 / Slash Levels:
 * - MINOR (轻微违规): 1% 没收 / 1% confiscation
 * - MEDIUM (任务造假): 10% 没收 / 10% confiscation
 * - MAJOR (重复造假): 30% 没收 / 30% confiscation
 * - CRITICAL (攻击网络): 100% 没收 + 永久封禁 + 声誉归零 / 100% + permanent ban + rep to 0
 */
contract SlashManager is ISlashManager, Ownable, ReentrancyGuard, Pausable {
    // =========================================================================
    // Constants / 常量
    // =========================================================================

    /// @dev MINOR 级别惩罚比例 (1%, basis points) / MINOR slash rate: 1%
    uint256 public constant MINOR_RATE = 100;

    /// @dev MEDIUM 级别惩罚比例 (10%) / MEDIUM slash rate: 10%
    uint256 public constant MEDIUM_RATE = 1000;

    /// @dev MAJOR 级别惩罚比例 (30%) / MAJOR slash rate: 30%
    uint256 public constant MAJOR_RATE = 3000;

    /// @dev CRITICAL 级别惩罚比例 (100%) / CRITICAL slash rate: 100%
    uint256 public constant CRITICAL_RATE = 10000;

    /// @dev Basis points 基数 (万分点) / Basis points divisor
    uint256 public constant BASIS_POINTS = 10000;

    /// @dev MINOR 级别声誉扣减 / MINOR reputation reduction
    uint256 public constant MINOR_REP_REDUCTION = 50;

    /// @dev MEDIUM 级别声誉扣减 / MEDIUM reputation reduction
    uint256 public constant MEDIUM_REP_REDUCTION = 150;

    /// @dev MAJOR 级别声誉扣减 / MAJOR reputation reduction
    uint256 public constant MAJOR_REP_REDUCTION = 300;

    /// @dev CRITICAL 级别声誉扣减 (归零) / CRITICAL reputation reduction (to zero)
    uint256 public constant CRITICAL_REP_REDUCTION = 1000;

    /// @dev 自动升级阈值 (3次MINOR自动升级MEDIUM) / Auto-escalation threshold
    uint256 public constant AUTO_ESCALATE_MINOR_COUNT = 3;

    // =========================================================================
    // Storage / 存储
    // =========================================================================

    /// @dev AgentRegistry 接口引用 / AgentRegistry interface reference
    IAgentRegistry public agentRegistry;

    /// @dev ReputationOracle 接口引用 / ReputationOracle interface reference
    IReputationOracle public reputationOracle;

    /// @dev 惩罚历史映射: agentId => SlashRecord[] / Slash history mapping
    mapping(bytes32 => SlashRecord[]) private _slashHistory;

    /// @dev 永久封禁映射: agentId => bool / Banned agents mapping
    mapping(bytes32 => bool) private _banned;

    /// @dev 累计惩罚金额映射: agentId => totalSlashed / Total slashed amount per agent
    mapping(bytes32 => uint256) private _totalSlashed;

    /// @dev 授权惩罚者映射: address => bool / Authorized slashers mapping
    mapping(address => bool) private _slashers;

    /// @dev 罚没资金池余额 / Slash pool balance (for future burning/compensation)
    uint256 private _slashPool;

    /// @dev MINOR 级别惩罚次数计数: agentId => count / Minor slash count per agent
    mapping(bytes32 => uint256) private _minorSlashCount;

    // =========================================================================
    // Events / 事件 (additional to ISlashManager)
    // =========================================================================

    /// @dev Slasher 被授权事件 / Slasher authorized event
    event SlasherAdded(address indexed slasher);

    /// @dev Slasher 被移除事件 / Slasher removed event
    event SlasherRemoved(address indexed slasher);

    /// @dev 罚没资金被提取事件 / Slash pool withdrawn event
    event SlashPoolWithdrawn(address indexed recipient, uint256 amount);

    /// @dev Agent 被永久封禁事件 / Agent permanently banned event
    event AgentBanned(bytes32 indexed agentId, string reason);

    /// @dev 自动升级事件 / Auto-escalation event
    event AutoEscalated(bytes32 indexed agentId, SlashLevel oldLevel, SlashLevel newLevel);

    /// @dev 紧急惩罚事件 / Emergency slash event
    event EmergencySlashed(bytes32 indexed agentId, uint256 amount);

    // =========================================================================
    // Modifiers / 修饰符
    // =========================================================================

    /**
     * @dev 检查调用者是否为授权惩罚者或合约所有者
     * Check if caller is authorized slasher or owner
     */
    modifier onlySlasher() {
        require(
            _slashers[msg.sender] || msg.sender == owner(),
            "SlashManager: not authorized slasher"
        );
        _;
    }

    /**
     * @dev 检查 Agent 是否已注册
     * Check if Agent is registered
     */
    modifier onlyRegisteredAgent(bytes32 agentId) {
        require(
            agentRegistry.isRegistered(agentId),
            "SlashManager: agent not registered"
        );
        _;
    }

    /**
     * @dev 检查 Agent 是否未被封禁
     * Check if Agent is not banned
     */
    modifier notBanned(bytes32 agentId) {
        require(!_banned[agentId], "SlashManager: agent is banned");
        _;
    }

    // =========================================================================
    // Constructor / 构造函数
    // =========================================================================

    /**
     * @dev 初始化 SlashManager
     * Initialize SlashManager with AgentRegistry and ReputationOracle
     *
     * @param _agentRegistry AgentRegistry 合约地址 / AgentRegistry contract address
     * @param _reputationOracle ReputationOracle 合约地址 / ReputationOracle contract address
     */
    constructor(address _agentRegistry, address _reputationOracle)
        Ownable(msg.sender)
    {
        require(
            _agentRegistry != address(0),
            "SlashManager: invalid AgentRegistry address"
        );
        require(
            _reputationOracle != address(0),
            "SlashManager: invalid ReputationOracle address"
        );

        agentRegistry = IAgentRegistry(_agentRegistry);
        reputationOracle = IReputationOracle(_reputationOracle);

        // 授权所有者为初始 slasher / Authorize owner as initial slasher
        _slashers[msg.sender] = true;
    }

    // =========================================================================
    // External Functions / 外部函数
    // =========================================================================

    /**
     * @dev 执行惩罚操作
     * Execute a slash on an Agent
     *
     * 逻辑 / Logic:
     * 1. 验证 Agent 已注册且未被封禁 / Verify agent is registered and not banned
     * 2. 从 AgentRegistry 查询质押金额 / Query staked amount from AgentRegistry
     * 3. 计算惩罚金额 / Calculate slash amount
     * 4. 如果为 CRITICAL，设置封禁标志 + 停用 Agent / Set ban flag + deactivate agent if CRITICAL
     * 5. 将惩罚金额存入罚没池 / Transfer to slash pool
     * 6. 根据等级降低声誉分 / Reduce reputation by level
     * 7. 检查自动升级条件 (3次MINOR自动升级MEDIUM) / Check auto-escalation (3 MINOR -> MEDIUM)
     * 8. 记录惩罚历史 / Record slash history
     * 9. 触发事件 / Emit event
     *
     * @param agentId Agent ID
     * @param level 惩罚等级 / Slash level
     * @param reason 惩罚原因 / Reason for slash
     */
    function slash(
        bytes32 agentId,
        SlashLevel level,
        string calldata reason
    )
        external
        onlySlasher
        whenNotPaused
        nonReentrant
        onlyRegisteredAgent(agentId)
        notBanned(agentId)
    {
        uint256 slashAmount = _executeSlash(agentId, level);

        // CRITICAL 级别处理 / Handle CRITICAL level
        if (level == SlashLevel.CRITICAL) {
            _banned[agentId] = true;
            IAgentRegistry.AgentInfo memory current = agentRegistry.getAgent(agentId);
            if (current.isActive) {
                agentRegistry.forceDeactivateAgent(agentId);
            }
            emit AgentBanned(agentId, reason);
        }

        // 检查 MINOR 自动升级 / Check auto-escalation for MINOR
        if (level == SlashLevel.MINOR) {
            _minorSlashCount[agentId]++;
            if (
                _minorSlashCount[agentId] >= AUTO_ESCALATE_MINOR_COUNT
                && _slashHistory[agentId].length > 0
            ) {
                // 执行自动升级为 MEDIUM / Auto-escalate to MEDIUM
                SlashLevel escalatedLevel = SlashLevel.MEDIUM;
                uint256 escalatedAmount = _executeSlash(agentId, escalatedLevel);
                _minorSlashCount[agentId] = 0;

                // 记录升级后的惩罚 / Record escalated slash
                _slashHistory[agentId].push(
                    SlashRecord({
                        agentId: agentId,
                        level: escalatedLevel,
                        slashedAmount: escalatedAmount,
                        timestamp: uint64(block.timestamp),
                        reason: string(
                            abi.encodePacked(
                                "Auto-escalated from MINOR: ",
                                reason
                            )
                        ),
                        executed: true
                    })
                );

                emit AutoEscalated(agentId, SlashLevel.MINOR, escalatedLevel);
                emit AgentSlashed(agentId, escalatedLevel, escalatedAmount, reason);
                return;
            }
        } else {
            // 重置 MINOR 计数 / Reset MINOR counter
            _minorSlashCount[agentId] = 0;
        }

        // 记录惩罚历史 / Record slash history
        _slashHistory[agentId].push(
            SlashRecord({
                agentId: agentId,
                level: level,
                slashedAmount: slashAmount,
                timestamp: uint64(block.timestamp),
                reason: reason,
                executed: true
            })
        );

        // 触发事件 / Emit event
        emit AgentSlashed(agentId, level, slashAmount, reason);
    }

    /**
     * @dev 获取 Agent 的所有惩罚历史
     * Get all slash history for an Agent
     *
     * @param agentId Agent ID
     * @return SlashRecord[] 惩罚记录数组 / Array of slash records
     */
    function getSlashHistory(bytes32 agentId)
        external
        view
        returns (SlashRecord[] memory)
    {
        return _slashHistory[agentId];
    }

    /**
     * @dev 获取特定惩罚等级的惩罚金额
     * Calculate slash amount for a given level
     *
     * @param agentId Agent ID
     * @param level 惩罚等级 / Slash level
     * @return uint256 惩罚金额 / Slash amount
     */
    function getSlashAmount(bytes32 agentId, SlashLevel level)
        external
        view
        onlyRegisteredAgent(agentId)
        returns (uint256)
    {
        IAgentRegistry.AgentInfo memory agentInfo = agentRegistry.getAgent(
            agentId
        );
        return _calculateSlashAmount(agentInfo.stakedAmount, level);
    }

    /**
     * @dev 检查 Agent 是否被永久封禁
     * Check if Agent is permanently banned
     *
     * @param agentId Agent ID
     * @return bool 是否被封禁 / Is banned
     */
    function isBanned(bytes32 agentId) external view returns (bool) {
        return _banned[agentId];
    }

    /**
     * @dev 获取 Agent 的惩罚次数
     * Get the number of times an Agent has been slashed
     *
     * @param agentId Agent ID
     * @return uint256 惩罚次数 / Number of slash records
     */
    function getSlashCount(bytes32 agentId)
        external
        view
        returns (uint256)
    {
        return _slashHistory[agentId].length;
    }

    /**
     * @dev 获取 Agent 的累计惩罚金额
     * Get total amount slashed from an Agent
     *
     * @param agentId Agent ID
     * @return uint256 累计惩罚金额 / Total slashed amount
     */
    function getTotalSlashed(bytes32 agentId)
        external
        view
        returns (uint256)
    {
        return _totalSlashed[agentId];
    }

    /**
     * @dev 获取罚没资金池余额
     * Get current slash pool balance
     *
     * @return uint256 罚没池余额 / Slash pool balance
     */
    function getSlashPoolBalance() external view returns (uint256) {
        return _slashPool;
    }

    /**
     * @dev 检查地址是否为授权惩罚者
     * Check if an address is an authorized slasher
     *
     * @param slasher 检查的地址 / Address to check
     * @return bool 是否为授权惩罚者 / Is authorized slasher
     */
    function isSlasher(address slasher) external view returns (bool) {
        return _slashers[slasher];
    }

    /**
     * @dev 添加授权惩罚者
     * Add an authorized slasher
     *
     * @param slasher 要授权的地址 / Address to authorize
     */
    function addSlasher(address slasher)
        external
        onlyOwner
    {
        require(slasher != address(0), "SlashManager: invalid slasher address");
        require(!_slashers[slasher], "SlashManager: already a slasher");

        _slashers[slasher] = true;
        emit SlasherAdded(slasher);
    }

    /**
     * @dev 移除授权惩罚者
     * Remove an authorized slasher
     *
     * @param slasher 要移除的地址 / Address to remove
     */
    function removeSlasher(address slasher)
        external
        onlyOwner
    {
        require(_slashers[slasher], "SlashManager: not a slasher");

        _slashers[slasher] = false;
        emit SlasherRemoved(slasher);
    }

    /**
     * @dev 提取罚没资金池
     * Withdraw from slash pool (for burning or compensation)
     *
     * 使用低级调用 (low-level call) 转账 MTC token
     * Uses low-level call to transfer MTC token to treasury address
     *
     * @param to 接收地址 / Recipient address
     * @param amount 提取金额 / Amount to withdraw
     *
     * Requirements:
     * - 仅所有者可调用 / Only owner can call
     * - to 地址不能为零 / Recipient address cannot be zero
     * - amount 必须大于 0 / Amount must be positive
     * - amount 不能超过罚没池余额 / Amount must not exceed pool balance
     *
     * 注意: 此函数假设 MTC token 已部署并可通过 IERC20 接口转账
     * Note: Assumes MTC token is deployed and accessible via IERC20 interface
     */
    function withdrawSlashPool(address to, uint256 amount)
        external
        onlyOwner
        nonReentrant
    {
        require(to != address(0), "SlashManager: invalid recipient address");
        require(amount > 0, "SlashManager: amount must be greater than 0");
        require(amount <= _slashPool, "SlashManager: insufficient pool balance");
        require(address(this).balance >= amount, "SlashManager: insufficient contract balance");

        // 更新罚没池余额 / Update slash pool balance
        _slashPool -= amount;

        // 使用 ETH 的情况下直接转账 / Direct ETH transfer if using ETH
        // 实际的 MTC token 转账应该通过如下方式：
        // Actual MTC token transfer should be done via low-level call or interface:
        //
        // 方式 1: 使用接口调用 (如果 MTC 是 ERC20)
        // Method 1: Use interface call (if MTC is ERC20)
        // IERC20(mtcTokenAddress).transfer(to, amount);
        //
        // 方式 2: 使用低级调用 (更灵活)
        // Method 2: Use low-level call (more flexible)
        // bytes memory payload = abi.encodeWithSignature("transfer(address,uint256)", to, amount);
        // (bool success, ) = mtcTokenAddress.call(payload);
        //
        // 目前实现：如果合约有 ETH 余额，使用 ETH 转账
        // Current implementation: Transfer ETH if available
        (bool success, ) = payable(to).call{value: amount}("");
        require(success, "SlashManager: withdrawal transfer failed");

        emit SlashPoolWithdrawn(to, amount);
    }

    /**
     * @dev 紧急全额惩罚 Agent
     * Emergency full slash of an Agent (100% + ban + rep to 0)
     *
     * 仅 owner 可调用，对已注册的任何 Agent 有效（即使已被禁用）
     * Only owner can call, works on any registered agent (even if banned)
     *
     * @param agentId Agent ID
     */
    function emergencySlash(bytes32 agentId)
        external
        onlyOwner
        whenNotPaused
        nonReentrant
    {
        require(
            agentRegistry.isRegistered(agentId),
            "SlashManager: agent not registered"
        );

        IAgentRegistry.AgentInfo memory agentInfo = agentRegistry.getAgent(agentId);
        require(agentInfo.stakedAmount > 0, "SlashManager: agent has no stake");

        uint256 slashAmount = agentRegistry.slashStake(agentId, type(uint256).max, address(this));
        _slashPool += slashAmount;
        _totalSlashed[agentId] += slashAmount;

        // 设置封禁 / Set ban
        _banned[agentId] = true;

        // 停用 Agent / Deactivate agent
        IAgentRegistry.AgentInfo memory current = agentRegistry.getAgent(agentId);
        if (current.isActive) {
            agentRegistry.forceDeactivateAgent(agentId);
        }

        // 声誉归零 / Reputation to zero
        try reputationOracle.updateReputation(agentId, 0) {} catch {}

        // 记录紧急惩罚 / Record emergency slash
        _slashHistory[agentId].push(
            SlashRecord({
                agentId: agentId,
                level: SlashLevel.CRITICAL,
                slashedAmount: slashAmount,
                timestamp: uint64(block.timestamp),
                reason: "Emergency slash by owner",
                executed: true
            })
        );

        emit EmergencySlashed(agentId, slashAmount);
        emit AgentBanned(agentId, "Emergency slash");
    }

    /**
     * @dev 暂停合约功能
     * Pause contract (emergency stop)
     */
    function pause() external onlyOwner {
        _pause();
    }

    /**
     * @dev 恢复合约功能
     * Unpause contract
     */
    function unpause() external onlyOwner {
        _unpause();
    }

    // =========================================================================
    // Internal Functions / 内部函数
    // =========================================================================

    /**
     * @dev 计算惩罚金额
     * Calculate slash amount based on level
     *
     * @param stakedAmount 质押金额 / Staked amount
     * @param level 惩罚等级 / Slash level
     * @return uint256 惩罚金额 / Slash amount
     */
    function _calculateSlashAmount(uint256 stakedAmount, SlashLevel level)
        internal
        pure
        returns (uint256)
    {
        uint256 rate;
        if (level == SlashLevel.MINOR) {
            rate = MINOR_RATE;
        } else if (level == SlashLevel.MEDIUM) {
            rate = MEDIUM_RATE;
        } else if (level == SlashLevel.MAJOR) {
            rate = MAJOR_RATE;
        } else if (level == SlashLevel.CRITICAL) {
            rate = CRITICAL_RATE;
        } else {
            revert("SlashManager: invalid slash level");
        }

        return (stakedAmount * rate) / BASIS_POINTS;
    }

    /**
     * @dev 根据等级降低声誉分
     * Reduce reputation based on slash level
     *
     * @param agentId Agent ID
     * @param level 惩罚等级 / Slash level
     */
    function _reduceReputation(bytes32 agentId, SlashLevel level)
        internal
    {
        uint256 reduction;

        if (level == SlashLevel.MINOR) {
            reduction = MINOR_REP_REDUCTION;
        } else if (level == SlashLevel.MEDIUM) {
            reduction = MEDIUM_REP_REDUCTION;
        } else if (level == SlashLevel.MAJOR) {
            reduction = MAJOR_REP_REDUCTION;
        } else if (level == SlashLevel.CRITICAL) {
            reduction = CRITICAL_REP_REDUCTION;
        }

        // 调用 ReputationOracle 更新声誉分
        // Call ReputationOracle to update reputation
        try reputationOracle.getReputation(agentId) returns (uint256 currentRep) {
            uint256 newRep;
            if (currentRep >= reduction) {
                newRep = currentRep - reduction;
            } else {
                newRep = 0;
            }
            reputationOracle.updateReputation(agentId, newRep);
        } catch {
            // 如果获取声誉失败，使用默认处理 / Fallback if reputation query fails
            reputationOracle.updateReputation(agentId, 0);
        }
    }

    /**
     * @dev 执行一次真实扣罚并同步内部统计
     * Execute one slash with real stake deduction and accounting sync
     */
    function _executeSlash(bytes32 agentId, SlashLevel level) internal returns (uint256) {
        IAgentRegistry.AgentInfo memory agentInfo = agentRegistry.getAgent(agentId);
        require(agentInfo.stakedAmount > 0, "SlashManager: agent has no stake");

        uint256 expectedAmount = _calculateSlashAmount(agentInfo.stakedAmount, level);
        uint256 actualAmount = agentRegistry.slashStake(agentId, expectedAmount, address(this));

        _slashPool += actualAmount;
        _totalSlashed[agentId] += actualAmount;
        _reduceReputation(agentId, level);

        return actualAmount;
    }

    /**
     * @dev 接收来自 AgentRegistry 的罚没资金
     * Receive slashed funds from AgentRegistry
     */
    receive() external payable {}
}
