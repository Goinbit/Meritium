// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import { Ownable } from "@openzeppelin/contracts/access/Ownable.sol";
import { ReentrancyGuard } from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import { Pausable } from "@openzeppelin/contracts/utils/Pausable.sol";
import { IAgentRegistry } from "./interfaces/IAgentRegistry.sol";

/**
 * @title AgentRegistry
 * @dev Agent 注册与身份管理的完整实现
 * Complete implementation of Agent registration and identity management
 *
 * Features:
 * - 4-tier staking system (Tier 1-4)
 * - Agent registration and deactivation
 * - Tier upgrade mechanism
 * - Emergency pause/unpause
 * - Agent query and statistics
 */
contract AgentRegistry is IAgentRegistry, Ownable, ReentrancyGuard, Pausable {
    // =========================================================================
    // Constants / 常量
    // =========================================================================

    /// @dev Tier 1 minimum stake (500 MTC)
    uint256 public constant TIER1_STAKE = 500 ether;

    /// @dev Tier 2 minimum stake (2000 MTC)
    uint256 public constant TIER2_STAKE = 2000 ether;

    /// @dev Tier 3 minimum stake (5000 MTC)
    uint256 public constant TIER3_STAKE = 5000 ether;

    /// @dev Tier 4 minimum stake (15000 MTC)
    uint256 public constant TIER4_STAKE = 15_000 ether;

    /// @dev Maximum tier level
    uint8 public constant MAX_TIER = 4;

    /// @dev Minimum tier level
    uint8 public constant MIN_TIER = 1;

    /**
     * @dev 注册时的初始声誉分 / Reputation written at registration
     *
     * 必须是 `ReputationOracle.DEFAULT_REPUTATION` 的同一个值:从未被评分的
     * Agent,`ReputationOracle.getReputation()` 返回该默认值。注册时写别的
     * 值(历史实现写的是 0)会让同一个 Agent 在链上有两个不同答案:
     * AgentRegistry.getAgent() 说 0,ReputationOracle 说 500。
     * `ReputationSource.t.sol` 断言两者相等,改这里会让它变红。
     *
     * 语义是**注册时刻的快照**:`0x1004` 系统交易把该值带进 AgentStateTable,
     * `0x0101.getReputation` 回报的就是它。之后实时分数仍在 ReputationOracle;
     * 让两者持续一致需要 `updateReputation` 回写(见 M-13)。
     *
     * Must equal `ReputationOracle.DEFAULT_REPUTATION`: that is what the oracle
     * serves for an Agent it has never scored, so writing anything else here
     * (the old code wrote 0) gives one Agent two different on-chain answers and
     * makes `0x0101.getReputation` disagree with the DAO-facing contract.
     */
    uint256 public constant INITIAL_REPUTATION = 500;

    /// @dev 最大声誉分 (与 ReputationOracle.MAX_REPUTATION 一致) / Max reputation
    uint256 public constant MAX_REPUTATION = 1000;

    // =========================================================================
    // Storage / 存储
    // =========================================================================

    /// @dev 存储所有 Agent 信息 / Mapping of agentId to AgentInfo
    mapping(bytes32 => AgentInfo) private _agents;

    /// @dev 钱包地址到 agentId 的反向映射 / Reverse mapping from wallet to agentId
    mapping(address => bytes32) private _walletToAgent;

    /// @dev 所有已注册的 Agent ID 数组 / Array of all registered agent IDs
    bytes32[] private _agentIds;

    /// @dev Agent 数量统计 / Counter for total agents
    uint256 private _totalAgents;

    /// @dev 按等级统计的 Agent 数量 / Agent count by tier
    mapping(uint8 => uint256) private _agentCountByTier;

    /// @dev 授权惩罚执行者映射 / Authorized slashers mapping
    mapping(address => bool) private _slashers;

    /// @dev 授权声誉写入者映射 (ReputationOracle) / Authorized reputation writers
    mapping(address => bool) private _reputationWriters;

    // =========================================================================
    // Events / 事件 (additional to IAgentRegistry)
    // =========================================================================

    /// @dev Agent 质押增加事件 / Agent stake increased event
    event StakeIncreased(bytes32 indexed agentId, uint256 newAmount);

    /// @dev Agent 质押退还事件 / Agent stake refunded event
    event StakeRefunded(bytes32 indexed agentId, uint256 amount);

    /// @dev 合约暂停事件 / Contract paused event
    event ContractPaused(address indexed by, uint256 timestamp);

    /// @dev 合约恢复事件 / Contract unpaused event
    event ContractUnpaused(address indexed by, uint256 timestamp);

    /// @dev 惩罚执行者授权状态更新事件 / Slasher authorization update event
    event SlasherAuthorizationUpdated(address indexed slasher, bool authorized);

    /// @dev Agent 质押扣减事件 / Agent stake slashed event
    event StakeSlashed(
        bytes32 indexed agentId, uint256 amount, uint256 remainingStake, address indexed collector
    );

    /// @dev 声誉写入者授权状态更新事件 / Reputation writer authorization updated
    event ReputationWriterUpdated(address indexed writer, bool authorized);

    /// @dev 声誉分回写事件 / Live reputation mirrored from ReputationOracle
    event ReputationSynchronized(
        bytes32 indexed agentId, uint256 oldReputation, uint256 newReputation
    );

    // =========================================================================
    // Modifiers / 修饰符
    // =========================================================================

    /// @dev 仅授权惩罚执行者或 owner / Only authorized slasher or owner
    modifier onlySlasher() {
        require(
            _slashers[msg.sender] || msg.sender == owner(), "AgentRegistry: unauthorized slasher"
        );
        _;
    }

    /// @dev 仅授权声誉写入者 (ReputationOracle) / Only the authorized reputation writer
    modifier onlyReputationWriter() {
        require(_reputationWriters[msg.sender], "AgentRegistry: unauthorized reputation writer");
        _;
    }

    // =========================================================================
    // Constructor / 构造函数
    // =========================================================================

    /**
     * @dev 初始化 AgentRegistry
     * Initialize AgentRegistry with owner
     */
    constructor() Ownable(msg.sender) {
        _slashers[msg.sender] = true;
    }

    // =========================================================================
    // External Functions / 外部函数
    // =========================================================================

    /**
     * @dev 注册新 Agent
     * Register a new Agent with staked MTC
     *
     * Requirements:
     * - agentId must not be zero
     * - caller must not already have an agent registered
     * - msg.value must be >= 500 ether (TIER1_STAKE)
     * - contract must not be paused
     *
     * @param agentId Agent 的唯一 ID / Unique Agent ID
     * @notice 质押金额决定初始等级 / Staked amount determines initial tier
     * @notice 触发 AgentRegistered 事件 / Emits AgentRegistered event
     */
    function registerAgent(bytes32 agentId) external payable whenNotPaused nonReentrant {
        // Validate agentId is not zero
        require(agentId != bytes32(0), "AgentRegistry: agentId cannot be zero");

        // Validate agent does not already exist
        require(!_isAgentExists(agentId), "AgentRegistry: agent already registered");

        // Validate wallet is not already bound to another agent
        require(
            _walletToAgent[msg.sender] == bytes32(0), "AgentRegistry: wallet already has an agent"
        );

        // Validate minimum stake
        require(msg.value >= TIER1_STAKE, "AgentRegistry: insufficient stake (minimum 500 MTC)");

        // Determine tier based on stake amount
        uint8 tier = _calculateTier(msg.value);

        // Create agent info
        AgentInfo memory agentInfo = AgentInfo({
            agentId: agentId,
            masterWallet: msg.sender,
            tier: tier,
            reputation: INITIAL_REPUTATION,
            stakedAmount: msg.value,
            registeredAt: uint64(block.timestamp),
            isActive: true
        });

        // Store agent
        _agents[agentId] = agentInfo;
        _walletToAgent[msg.sender] = agentId;
        _agentIds.push(agentId);

        // Update statistics
        _totalAgents++;
        _agentCountByTier[tier]++;

        // Emit event
        emit AgentRegistered(agentId, msg.sender, tier);
    }

    /**
     * @dev 停用 Agent 并退还质押
     * Deactivate an Agent and refund stake
     *
     * Requirements:
     * - agent must be registered
     * - agent must be active
     * - only masterWallet can deactivate
     * - contract must not be paused
     *
     * @param agentId 要停用的 Agent ID / Agent ID to deactivate
     * @notice 退还质押使用 nonReentrant 保护 / Refund is protected by nonReentrant
     */
    function deactivateAgent(bytes32 agentId) external whenNotPaused nonReentrant {
        // Validate agent exists
        require(_isAgentExists(agentId), "AgentRegistry: agent not found");

        AgentInfo storage agentInfo = _agents[agentId];

        // Validate caller is owner
        require(msg.sender == agentInfo.masterWallet, "AgentRegistry: unauthorized");
        _deactivateAgent(agentId, true, msg.sender);
    }

    /**
     * @dev 升级 Agent 等级
     * Upgrade Agent tier by adding additional stake
     *
     * Requirements:
     * - agent must be registered
     * - agent must be active
     * - only masterWallet can upgrade
     * - current tier must be < 4
     * - msg.value must equal the difference to reach next tier
     * - contract must not be paused
     *
     * @param agentId Agent ID
     * @notice 仅能升级一个等级 / Can only upgrade one tier at a time
     * @notice msg.value 必须等于升级所需差额 / msg.value must equal tier upgrade
     * difference
     */
    function upgradeTier(bytes32 agentId) external payable whenNotPaused nonReentrant {
        // Validate agent exists
        require(_isAgentExists(agentId), "AgentRegistry: agent not found");

        AgentInfo storage agentInfo = _agents[agentId];

        // Validate caller is owner
        require(msg.sender == agentInfo.masterWallet, "AgentRegistry: unauthorized");

        // Validate agent is active
        require(agentInfo.isActive, "AgentRegistry: agent inactive");

        // Validate not already at max tier
        require(agentInfo.tier < MAX_TIER, "AgentRegistry: already at max tier");

        // Calculate next tier and required stake
        uint8 nextTier = agentInfo.tier + 1;
        uint256 requiredStake = _getTierStakeAmount(nextTier);
        uint256 additionalStakeNeeded = requiredStake - agentInfo.stakedAmount;

        // Validate sufficient additional stake
        require(msg.value >= additionalStakeNeeded, "AgentRegistry: insufficient upgrade stake");
        require(msg.value == additionalStakeNeeded, "AgentRegistry: exact upgrade stake required");

        // Record old tier for event
        uint8 oldTier = agentInfo.tier;

        // Update agent info
        agentInfo.tier = nextTier;
        agentInfo.stakedAmount += msg.value;

        // Update statistics
        _agentCountByTier[oldTier]--;
        _agentCountByTier[nextTier]++;

        // Emit event
        emit TierUpgraded(agentId, oldTier, nextTier);
        emit StakeIncreased(agentId, agentInfo.stakedAmount);
    }

    /**
     * @dev 获取 Agent 信息
     * Get Agent information by agentId
     *
     * @param agentId Agent ID
     * @return AgentInfo 结构体 / Agent information
     * @notice 返回默认值如果 Agent 不存在 / Returns default AgentInfo if not found
     */
    function getAgent(bytes32 agentId) external view returns (AgentInfo memory) {
        return _agents[agentId];
    }

    /**
     * @dev 检查 Agent 是否已注册
     * Check if Agent is registered
     *
     * @param agentId Agent ID
     * @return bool Agent 是否已注册 / Is agent registered
     */
    function isRegistered(bytes32 agentId) external view returns (bool) {
        return _isAgentExists(agentId);
    }

    /**
     * @dev 通过钱包地址获取 Agent 信息
     * Get Agent information by wallet address
     *
     * @param wallet 主钱包地址 / Master wallet address
     * @return AgentInfo 结构体 / Agent information
     * @notice 返回默认值如果钱包没有关联 Agent / Returns default if wallet has no
     * agent
     */
    function getAgentByWallet(address wallet) external view returns (AgentInfo memory) {
        bytes32 agentId = _walletToAgent[wallet];
        return _agents[agentId];
    }

    /**
     * @dev 获取已注册 Agent 总数
     * Get total number of registered agents
     *
     * @return uint256 Agent 总数 / Total agent count
     */
    function totalAgents() external view returns (uint256) {
        return _totalAgents;
    }

    /**
     * @dev 设置惩罚执行者授权状态
     * Set slasher authorization status
     *
     * @param slasher 惩罚执行者地址 / Slasher address
     * @param authorized 是否授权 / Authorization status
     */
    function setSlasher(address slasher, bool authorized) external onlyOwner {
        require(slasher != address(0), "AgentRegistry: invalid slasher");
        _slashers[slasher] = authorized;
        emit SlasherAuthorizationUpdated(slasher, authorized);
    }

    /**
     * @dev 设置声誉写入者授权状态 (仅 owner)
     * Set reputation writer authorization status (owner only)
     *
     * 必须把 ReputationOracle 设为写入者,否则它的 `updateReputation` 会因
     * registry 回写失败而 revert —— 这是故意的:宁可显式失败,也不要让
     * `AgentInfo.reputation` 停在注册时的快照。
     *
     * The ReputationOracle must be authorized here, or its `updateReputation`
     * reverts on the write-through — deliberately loud rather than leaving
     * `AgentInfo.reputation` stuck at the registration-time snapshot.
     *
     * @param writer 写入者地址 / Writer address
     * @param authorized 是否授权 / Authorization status
     */
    function setReputationWriter(address writer, bool authorized) external onlyOwner {
        require(writer != address(0), "AgentRegistry: invalid reputation writer");
        _reputationWriters[writer] = authorized;
        emit ReputationWriterUpdated(writer, authorized);
    }

    /**
     * @dev 查询地址是否为授权声誉写入者
     * Check whether an address is an authorized reputation writer
     *
     * @param writer 待查询地址 / Address to check
     * @return bool 是否授权 / Whether authorized
     */
    function isReputationWriter(address writer) external view returns (bool) {
        return _reputationWriters[writer];
    }

    /**
     * @dev 回写 Agent 实时声誉分 (仅 ReputationOracle)
     * Mirror an Agent's live reputation score (ReputationOracle only)
     *
     * 不随 pause 停止:registry 暂停注册/质押时,评分仍应能同步,否则
     * ReputationOracle 的更新路径会被 registry 的暂停状态连带 revert。
     * Not gated by `whenNotPaused`: pausing registration must not freeze scoring.
     *
     * @param agentId Agent ID
     * @param newReputation 新声誉分 (0..MAX_REPUTATION) / New reputation score
     */
    function setReputation(bytes32 agentId, uint256 newReputation) external onlyReputationWriter {
        require(_isAgentExists(agentId), "AgentRegistry: agent not found");
        require(newReputation <= MAX_REPUTATION, "AgentRegistry: reputation out of range");

        AgentInfo storage agentInfo = _agents[agentId];
        uint256 oldReputation = agentInfo.reputation;
        agentInfo.reputation = newReputation;

        emit ReputationSynchronized(agentId, oldReputation, newReputation);
    }

    /**
     * @dev 扣减 Agent 质押并转移罚没资金
     * Slash stake and transfer confiscated funds to collector
     *
     * @param agentId Agent ID
     * @param amount 扣减金额 / Slash amount
     * @param collector 罚没资金接收地址 / Slash fund collector
     * @return uint256 实际扣减金额 / Actual slashed amount
     */
    function slashStake(bytes32 agentId, uint256 amount, address collector)
        external
        onlySlasher
        whenNotPaused
        nonReentrant
        returns (uint256)
    {
        require(_isAgentExists(agentId), "AgentRegistry: agent not found");
        require(amount > 0, "AgentRegistry: invalid slash amount");
        require(collector != address(0), "AgentRegistry: invalid collector");

        AgentInfo storage agentInfo = _agents[agentId];
        require(agentInfo.stakedAmount > 0, "AgentRegistry: no stake to slash");

        uint256 slashAmount = amount > agentInfo.stakedAmount ? agentInfo.stakedAmount : amount;

        uint8 oldTier = agentInfo.tier;
        agentInfo.stakedAmount -= slashAmount;

        uint8 newTier = _calculateTier(agentInfo.stakedAmount);
        if (newTier == 0) {
            _deactivateAgent(agentId, false, address(0));
        } else if (newTier != oldTier) {
            _agentCountByTier[oldTier]--;
            _agentCountByTier[newTier]++;
            agentInfo.tier = newTier;
        }

        (bool success,) = payable(collector).call{ value: slashAmount }("");
        require(success, "AgentRegistry: slash transfer failed");

        emit StakeSlashed(agentId, slashAmount, agentInfo.stakedAmount, collector);
        return slashAmount;
    }

    /**
     * @dev 强制停用 Agent（无退款）
     * Force deactivate an Agent without refund
     *
     * @param agentId Agent ID
     */
    function forceDeactivateAgent(bytes32 agentId) external onlySlasher whenNotPaused nonReentrant {
        require(_isAgentExists(agentId), "AgentRegistry: agent not found");
        _deactivateAgent(agentId, false, address(0));
    }

    // =========================================================================
    // Additional External Functions / 其他外部函数
    // =========================================================================

    /**
     * @dev 按等级统计 Agent 数量
     * Get agent count by tier
     *
     * @param tier 等级 (1-4) / Tier level (1-4)
     * @return uint256 该等级的 Agent 数量 / Agent count for this tier
     */
    function getAgentCountByTier(uint8 tier) external view returns (uint256) {
        require(tier >= MIN_TIER && tier <= MAX_TIER, "AgentRegistry: invalid tier");
        return _agentCountByTier[tier];
    }

    /**
     * @dev 分页获取活跃 Agent ID 列表
     * Get active agent IDs with pagination
     *
     * @param offset 起始偏移 / Start offset
     * @param limit 返回数量限制 / Return limit
     * @return bytes32[] Agent ID 数组 / Array of agent IDs
     * @return uint256 总数 / Total count
     */
    function getActiveAgentIds(uint256 offset, uint256 limit)
        external
        view
        returns (bytes32[] memory, uint256)
    {
        require(limit > 0 && limit <= 1000, "AgentRegistry: invalid limit");

        uint256 totalCount = 0;
        uint256 resultCount = 0;

        // First pass: count active agents
        for (uint256 i = 0; i < _agentIds.length; i++) {
            if (_agents[_agentIds[i]].isActive) {
                totalCount++;
            }
        }

        // Calculate result array size
        uint256 resultSize = 0;
        if (offset < totalCount) {
            resultSize = totalCount - offset;
            if (resultSize > limit) {
                resultSize = limit;
            }
        }

        // Create result array
        bytes32[] memory result = new bytes32[](resultSize);

        // Second pass: fill result array
        uint256 activeIndex = 0;
        for (uint256 i = 0; i < _agentIds.length && resultCount < resultSize; i++) {
            if (_agents[_agentIds[i]].isActive) {
                if (activeIndex >= offset) {
                    result[resultCount] = _agentIds[i];
                    resultCount++;
                }
                activeIndex++;
            }
        }

        return (result, totalCount);
    }

    /**
     * @dev 获取等级对应的质押金额
     * Get stake amount required for a specific tier
     *
     * @param tier 等级 (1-4) / Tier level (1-4)
     * @return uint256 质押金额 (wei) / Stake amount in wei
     */
    function getTierStakeAmount(uint8 tier) external pure returns (uint256) {
        return _getTierStakeAmount(tier);
    }

    /**
     * @dev 暂停合约
     * Pause contract (only owner)
     *
     * @notice 停止所有注册和修改操作 / Stops registration and modification operations
     */
    function pause() external onlyOwner {
        _pause();
        emit ContractPaused(msg.sender, block.timestamp);
    }

    /**
     * @dev 恢复合约
     * Unpause contract (only owner)
     *
     * @notice 恢复正常操作 / Resumes normal operations
     */
    function unpause() external onlyOwner {
        _unpause();
        emit ContractUnpaused(msg.sender, block.timestamp);
    }

    /**
     * @dev 获取所有 Agent ID (仅限查看)
     * Get all agent IDs (view only)
     *
     * @return bytes32[] 所有 Agent ID / Array of all agent IDs
     * @notice 不建议在大规模环境中调用 / Not recommended to call in large-scale
     * environment
     */
    function getAllAgentIds() external view returns (bytes32[] memory) {
        return _agentIds;
    }

    /**
     * @dev 获取特定 Agent 的质押金额
     * Get stake amount for a specific agent
     *
     * @param agentId Agent ID
     * @return uint256 质押金额 (wei) / Stake amount in wei
     */
    function getStakedAmount(bytes32 agentId) external view returns (uint256) {
        require(_isAgentExists(agentId), "AgentRegistry: agent not found");
        return _agents[agentId].stakedAmount;
    }

    /**
     * @dev 获取特定 Agent 的当前等级
     * Get current tier for a specific agent
     *
     * @param agentId Agent ID
     * @return uint8 等级 (1-4) / Tier level (1-4)
     */
    function getAgentTier(bytes32 agentId) external view returns (uint8) {
        require(_isAgentExists(agentId), "AgentRegistry: agent not found");
        return _agents[agentId].tier;
    }

    // =========================================================================
    // Internal Functions / 内部函数
    // =========================================================================

    /**
     * @dev 停用 Agent，支持可选退款
     * Deactivate an agent with optional refund
     */
    function _deactivateAgent(bytes32 agentId, bool refundStake, address refundRecipient) internal {
        AgentInfo storage agentInfo = _agents[agentId];

        require(agentInfo.isActive, "AgentRegistry: agent already inactive");

        uint256 stakeToProcess = agentInfo.stakedAmount;
        uint8 tierToRemove = agentInfo.tier;
        address masterWallet = agentInfo.masterWallet;

        agentInfo.isActive = false;
        agentInfo.stakedAmount = 0;

        if (tierToRemove >= MIN_TIER && tierToRemove <= MAX_TIER) {
            _agentCountByTier[tierToRemove]--;
        }

        delete _walletToAgent[masterWallet];

        emit AgentDeactivated(agentId, masterWallet);

        if (refundStake && stakeToProcess > 0) {
            require(refundRecipient != address(0), "AgentRegistry: invalid refund recipient");
            emit StakeRefunded(agentId, stakeToProcess);
            (bool success,) = payable(refundRecipient).call{ value: stakeToProcess }("");
            require(success, "AgentRegistry: refund failed");
        }
    }

    /**
     * @dev 检查 Agent 是否存在
     * Check if agent exists
     *
     * @param agentId Agent ID
     * @return bool Agent 是否存在 / Does agent exist
     */
    function _isAgentExists(bytes32 agentId) internal view returns (bool) {
        return _agents[agentId].agentId != bytes32(0);
    }

    /**
     * @dev 根据质押金额计算等级
     * Calculate tier based on stake amount
     *
     * Logic:
     * - >= 15000 ether -> Tier 4
     * - >= 5000 ether  -> Tier 3
     * - >= 2000 ether  -> Tier 2
     * - >= 500 ether   -> Tier 1
     *
     * @param stakeAmount 质押金额 / Stake amount
     * @return uint8 计算出的等级 / Calculated tier
     */
    function _calculateTier(uint256 stakeAmount) internal pure returns (uint8) {
        if (stakeAmount >= TIER4_STAKE) {
            return 4;
        } else if (stakeAmount >= TIER3_STAKE) {
            return 3;
        } else if (stakeAmount >= TIER2_STAKE) {
            return 2;
        } else if (stakeAmount >= TIER1_STAKE) {
            return 1;
        } else {
            return 0; // Should never reach here due to earlier validation
        }
    }

    /**
     * @dev 获取指定等级的质押金额
     * Get stake amount required for a specific tier
     *
     * @param tier 等级 (1-4) / Tier level (1-4)
     * @return uint256 质押金额 (wei) / Stake amount in wei
     */
    function _getTierStakeAmount(uint8 tier) internal pure returns (uint256) {
        if (tier == 4) {
            return TIER4_STAKE;
        } else if (tier == 3) {
            return TIER3_STAKE;
        } else if (tier == 2) {
            return TIER2_STAKE;
        } else if (tier == 1) {
            return TIER1_STAKE;
        } else {
            revert("AgentRegistry: invalid tier");
        }
    }

    // =========================================================================
    // Receive Function / 接收函数
    // =========================================================================

    /**
     * @dev 接收 ETH (仅用于质押退款)
     * Receive ETH function (for refunds only)
     */
    receive() external payable { }
}
