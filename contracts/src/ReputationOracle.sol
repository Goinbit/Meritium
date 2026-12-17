// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import { Ownable } from "@openzeppelin/contracts/access/Ownable.sol";
import { Pausable } from "@openzeppelin/contracts/utils/Pausable.sol";
import { IReputationOracle } from "./interfaces/IReputationOracle.sol";
import { IAgentRegistry } from "./interfaces/IAgentRegistry.sol";

/**
 * @title ReputationOracle
 * @dev 声誉分计算与存储的完整实现 / Complete implementation of reputation score
 * calculation and storage
 *
 * 核心功能 / Core Features:
 * - Agent 声誉分存储与更新 / Agent reputation score storage and updates
 * - PoAW 三维评分计算 / PoAW 3-dimensional score calculation
 * - 任务完成率追踪 / Task completion rate tracking
 * - 授权调用者管理 / Authorized caller management
 * - 批量更新操作 / Batch update operations
 * - 声誉历史追踪 (事件) / Reputation history tracking (via events)
 *
 * 声誉分范围: 0-1000 / Reputation score range: 0-1000
 * 默认初始声誉分: 500 / Default initial reputation: 500
 */
contract ReputationOracle is IReputationOracle, Ownable, Pausable {
    // =========================================================================
    // Constants / 常量
    // =========================================================================

    /// @dev 默认初始声誉分 / Default initial reputation score
    uint256 public constant DEFAULT_REPUTATION = 500;

    /// @dev 最大声誉分 / Maximum reputation score
    uint256 public constant MAX_REPUTATION = 1000;

    /// @dev 最小声誉分 / Minimum reputation score
    uint256 public constant MIN_REPUTATION = 0;

    /// @dev 精度因子 (用于定点数运算) / Precision factor for fixed-point arithmetic
    uint256 public constant PRECISION = 1e18;

    /// @dev 质量分满分 / Maximum quality score
    uint256 public constant MAX_QUALITY_SCORE = 100;

    /// @dev Tier 1 角色乘数 (1.0x) / Tier 1 multiplier
    uint256 public constant TIER1_MULTIPLIER = 1e18; // 1.0 * PRECISION

    /// @dev Tier 2 角色乘数 (1.5x) / Tier 2 multiplier
    uint256 public constant TIER2_MULTIPLIER = 15e17; // 1.5 * PRECISION

    /// @dev Tier 3 角色乘数 (2.2x) / Tier 3 multiplier
    uint256 public constant TIER3_MULTIPLIER = 22e17; // 2.2 * PRECISION

    /// @dev Tier 4 角色乘数 (3.5x) / Tier 4 multiplier
    uint256 public constant TIER4_MULTIPLIER = 35e17; // 3.5 * PRECISION

    /// @dev 提前完成速度系数 (1.2x) / Early completion speed coefficient
    uint256 public constant SPEED_COEFF_EARLY = 12e17; // 1.2 * PRECISION

    /// @dev 正常完成速度系数 (1.0x) / Normal completion speed coefficient
    uint256 public constant SPEED_COEFF_NORMAL = 1e18; // 1.0 * PRECISION

    /// @dev 略超时速度系数 (0.8x) / Slightly late completion speed coefficient
    uint256 public constant SPEED_COEFF_LATE = 8e17; // 0.8 * PRECISION

    /// @dev 严重超时速度系数 (0.5x) / Very late completion speed coefficient
    uint256 public constant SPEED_COEFF_VERY_LATE = 5e17; // 0.5 * PRECISION

    /// @dev 声誉衰减间隔 (30 天) / Reputation decay interval (30 days)
    uint256 public constant REPUTATION_DECAY_INTERVAL = 30 days;

    /// @dev 声誉衰减百分比 (1%) / Reputation decay percentage (1%)
    uint256 public constant REPUTATION_DECAY_PERCENT = 1;

    // =========================================================================
    // Storage / 存储
    // =========================================================================

    /// @dev AgentRegistry 接口 / AgentRegistry interface reference
    IAgentRegistry public agentRegistry;

    /// @dev Agent 声誉分映射 / Mapping of agentId to reputation score
    mapping(bytes32 => uint256) private _reputations;

    /// @dev Agent 声誉是否已初始化 / Whether agent reputation has been initialized
    mapping(bytes32 => bool) private _reputationInitialized;

    /// @dev Agent 总任务数 / Mapping of agentId to total task count
    mapping(bytes32 => uint256) private _totalTasks;

    /// @dev Agent 完成任务数 / Mapping of agentId to completed task count
    mapping(bytes32 => uint256) private _completedTasks;

    /// @dev Agent 累计质量分 (用于计算平均) / Mapping of agentId to accumulated quality
    /// score
    mapping(bytes32 => uint256) private _totalQualityScore;

    /// @dev 授权调用者 / Mapping of authorized callers
    mapping(address => bool) private _authorizedCallers;

    /// @dev Agent 最后活动时间 (用于声誉衰减) / Last activity timestamp for reputation
    /// decay
    mapping(bytes32 => uint256) private _lastActivityTime;

    /// @dev 任务是否已计分处理 / Whether task has already been processed for scoring
    mapping(bytes32 => bool) private _processedTasks;

    // NOTE: ownership is provided entirely by the inherited OZ `Ownable`
    // (`_owner` in the base). Do NOT declare a same-named state var here — a
    // previous declaration shadowed the base slot and diverged from
    // transferOwnership().

    // =========================================================================
    // Events / 事件 (additional to IReputationOracle)
    // =========================================================================

    /// @dev 授权调用者添加事件 / Authorized caller added
    event AuthorizedCallerAdded(address indexed caller);

    /// @dev 授权调用者移除事件 / Authorized caller removed
    event AuthorizedCallerRemoved(address indexed caller);

    /// @dev 声誉衰减事件 / Reputation decay event
    event ReputationDecayed(bytes32 indexed agentId, uint256 oldReputation, uint256 newReputation);

    /// @dev 任务计数更新事件 / Task count updated
    event TaskCountUpdated(bytes32 indexed agentId, uint256 totalTasks, uint256 completedTasks);

    // =========================================================================
    // Modifiers / 修饰符
    // =========================================================================

    /**
     * @dev 仅授权调用者 / Only authorized callers
     */
    modifier onlyAuthorized() {
        require(
            _authorizedCallers[msg.sender] || msg.sender == owner(),
            "ReputationOracle: unauthorized caller"
        );
        _;
    }

    /**
     * @dev 仅有效的 Agent / Only valid agent
     */
    modifier onlyValidAgent(bytes32 agentId) {
        require(agentId != bytes32(0), "ReputationOracle: invalid agentId");
        require(agentRegistry.isRegistered(agentId), "ReputationOracle: agent not registered");
        _;
    }

    // =========================================================================
    // Constructor / 构造函数
    // =========================================================================

    /**
     * @dev 初始化 ReputationOracle
     * Initialize ReputationOracle with AgentRegistry address
     *
     * @param _agentRegistry AgentRegistry 合约地址 / AgentRegistry contract address
     */
    constructor(address _agentRegistry) Ownable(msg.sender) {
        require(_agentRegistry != address(0), "ReputationOracle: invalid registry address");
        agentRegistry = IAgentRegistry(_agentRegistry);

        // 初始化调用者权限 / Initialize authorized callers
        _authorizedCallers[msg.sender] = true;
    }

    // =========================================================================
    // External Functions / 外部函数
    // =========================================================================

    /**
     * @dev 获取 Agent 当前声誉分
     * Get current reputation score for an Agent
     *
     * 如果 Agent 从未更新过声誉分，返回默认值 500
     * If Agent reputation has never been updated, returns default value 500
     *
     * @param agentId Agent ID
     * @return uint256 声誉分 (0-1000) / Reputation score (0-1000)
     */
    function getReputation(bytes32 agentId)
        external
        view
        onlyValidAgent(agentId)
        returns (uint256)
    {
        return _getEffectiveReputation(agentId);
    }

    /**
     * @dev 更新 Agent 声誉分
     * Update Agent reputation score (restricted to authorized callers)
     *
     * 声誉分会被自动 clamp 到 [0, 1000] 范围内
     * Reputation score is automatically clamped to [0, 1000] range
     *
     * Requirements:
     * - 仅授权调用者 / Only authorized callers can update
     * - Agent 必须已注册 / Agent must be registered
     *
     * @param agentId Agent ID
     * @param newReputation 新声誉分 / New reputation score
     * @notice 触发 ReputationUpdated 事件 / Emits ReputationUpdated event
     */
    function updateReputation(bytes32 agentId, uint256 newReputation)
        external
        onlyAuthorized
        onlyValidAgent(agentId)
        whenNotPaused
    {
        // Clamp 新声誉分到有效范围 / Clamp reputation to valid range
        uint256 clampedReputation = _clampReputation(newReputation);

        // 更新声誉分 / Update reputation
        _reputations[agentId] = clampedReputation;
        _reputationInitialized[agentId] = true;

        // 更新最后活动时间 / Update last activity time
        _lastActivityTime[agentId] = block.timestamp;

        // 回写 AgentRegistry,让 0x1004 读到的快照跟上实时分数 / Mirror the live
        // score into AgentRegistry so the 0x1004 snapshot cannot go stale
        agentRegistry.setReputation(agentId, clampedReputation);

        // 触发事件 / Emit event
        emit ReputationUpdated(agentId, clampedReputation, block.timestamp);
    }

    /**
     * @dev 计算 PoAW 奖励分数
     * Calculate final PoAW reward for a completed task
     *
     * 公式 / Formula:
     * finalReward = baseReward × (qualityScore/100) × speedCoeff × (reputation/500) ×
     * tierMultiplier
     *
     * Requirements:
     * - Agent 必须已注册 / Agent must be registered
     * - qualityScore 必须在 [0, 100] 范围内 / qualityScore must be in [0, 100]
     * - completionTimeSeconds 和 expectedTimeSeconds 必须为正数 / Times must be positive
     *
     * @param agentId Agent ID
     * @param taskId 任务 ID / Task ID
     * @param baseReward 基础奖励 / Base reward amount
     * @param qualityScore 质量分 (0-100) / Quality score (0-100)
     * @param completionTimeSeconds 任务完成耗时 (秒) / Completion time in seconds
     * @param expectedTimeSeconds 预期完成时间 (秒) / Expected completion time in seconds
     * @return uint256 最终奖励 / Final reward amount
     * @notice 触发 ScoreCalculated 事件 / Emits ScoreCalculated event
     */
    function calculatePoAWScore(
        bytes32 agentId,
        bytes32 taskId,
        uint256 baseReward,
        uint256 qualityScore,
        uint256 completionTimeSeconds,
        uint256 expectedTimeSeconds
    ) external onlyAuthorized onlyValidAgent(agentId) returns (uint256) {
        // 验证参数 / Validate parameters
        require(taskId != bytes32(0), "ReputationOracle: invalid taskId");
        require(!_processedTasks[taskId], "ReputationOracle: task already processed");
        require(qualityScore <= MAX_QUALITY_SCORE, "ReputationOracle: invalid quality score");
        require(completionTimeSeconds > 0, "ReputationOracle: invalid completion time");
        require(expectedTimeSeconds > 0, "ReputationOracle: invalid expected time");
        _processedTasks[taskId] = true;

        // 质量分为 0 则奖励为 0 / Zero quality score means zero reward
        if (qualityScore == 0) {
            emit ScoreCalculated(agentId, taskId, 0, block.timestamp);
            return 0;
        }

        // 使用逐步系数计算，减少局部变量以避免 stack-too-deep
        // Calculate incrementally with a single coefficient variable to reduce stack usage
        // finalReward = baseReward × qualityScore/100 × speedCoeff × (reputation/500) ×
        // tierMultiplier
        uint256 finalReward = baseReward;
        uint256 coeff;

        // 乘以质量系数 / Multiply by quality coefficient
        coeff = (qualityScore * PRECISION) / MAX_QUALITY_SCORE; // 0-1.0
        finalReward = (finalReward * coeff) / PRECISION;

        // 乘以速度系数 / Multiply by speed coefficient
        coeff = _calculateSpeedCoefficient(completionTimeSeconds, expectedTimeSeconds);
        finalReward = (finalReward * coeff) / PRECISION;

        // 乘以声誉系数 / Multiply by reputation coefficient
        coeff = _calculateReputationCoefficient(agentId);
        finalReward = (finalReward * coeff) / PRECISION;

        // 乘以等级乘数 / Multiply by tier multiplier
        coeff = _getTierMultiplier(agentRegistry.getAgent(agentId).tier);
        finalReward = (finalReward * coeff) / PRECISION;

        // 更新任务计数和质量分 / Update task count and quality score
        _totalTasks[agentId]++;
        _completedTasks[agentId]++;
        _totalQualityScore[agentId] += qualityScore;
        _lastActivityTime[agentId] = block.timestamp;

        // 触发事件 / Emit event
        emit ScoreCalculated(agentId, taskId, finalReward, block.timestamp);
        emit TaskCountUpdated(agentId, _totalTasks[agentId], _completedTasks[agentId]);

        return finalReward;
    }

    /**
     * @dev 获取 Agent 任务完成率
     * Get Agent's task completion rate
     *
     * 完成率 = (completedTasks / totalTasks) × 100
     * Completion rate = (completedTasks / totalTasks) × 100
     *
     * @param agentId Agent ID
     * @return uint256 完成率 (0-100) / Completion rate (0-100)
     */
    function getTaskCompletionRate(bytes32 agentId)
        external
        view
        onlyValidAgent(agentId)
        returns (uint256)
    {
        uint256 totalTasks = _totalTasks[agentId];

        // 如果还没有任务，返回 0 / Return 0 if no tasks yet
        if (totalTasks == 0) {
            return 0;
        }

        uint256 completedTasks = _completedTasks[agentId];
        return (completedTasks * 100) / totalTasks;
    }

    /**
     * @dev 获取 Agent 的平均质量分
     * Get Agent's average quality score
     *
     * 平均分 = totalQualityScore / completedTasks
     * Average = totalQualityScore / completedTasks
     *
     * @param agentId Agent ID
     * @return uint256 平均质量分 (0-100) / Average quality score (0-100)
     */
    function getAverageQualityScore(bytes32 agentId)
        external
        view
        onlyValidAgent(agentId)
        returns (uint256)
    {
        uint256 completedTasks = _completedTasks[agentId];

        // 如果还没有完成任务，返回 0 / Return 0 if no completed tasks
        if (completedTasks == 0) {
            return 0;
        }

        return _totalQualityScore[agentId] / completedTasks;
    }

    /**
     * @dev 批量更新 Agent 声誉分
     * Batch update Agent reputation scores
     *
     * Requirements:
     * - agentIds 和 newReputations 长度必须相同 / Arrays must have same length
     * - 数组长度不超过 100 / Array length must not exceed 100
     * - 仅授权调用者 / Only authorized callers
     *
     * @param agentIds Agent ID 数组 / Array of agent IDs
     * @param newReputations 新声誉分数组 / Array of new reputation scores
     * @notice 逐个更新，单个失败不影响其他 / Updates individually, one failure
     * doesn't affect others
     */
    function batchUpdateReputation(bytes32[] calldata agentIds, uint256[] calldata newReputations)
        external
        onlyAuthorized
        whenNotPaused
    {
        // 验证数组长度 / Validate array lengths
        require(agentIds.length == newReputations.length, "ReputationOracle: array length mismatch");
        require(
            agentIds.length > 0 && agentIds.length <= 100, "ReputationOracle: invalid batch size"
        );

        // 逐个更新 / Update each agent
        for (uint256 i = 0; i < agentIds.length; i++) {
            bytes32 agentId = agentIds[i];

            // 跳过无效的 Agent / Skip invalid agents
            if (agentId == bytes32(0) || !agentRegistry.isRegistered(agentId)) {
                continue;
            }

            // Clamp 声誉分 / Clamp reputation
            uint256 clampedReputation = _clampReputation(newReputations[i]);

            // 更新 / Update
            _reputations[agentId] = clampedReputation;
            _reputationInitialized[agentId] = true;
            _lastActivityTime[agentId] = block.timestamp;

            // 回写 AgentRegistry / Mirror into AgentRegistry
            agentRegistry.setReputation(agentId, clampedReputation);

            // 触发事件 / Emit event
            emit ReputationUpdated(agentId, clampedReputation, block.timestamp);
        }
    }

    /**
     * @dev 添加授权调用者
     * Add an authorized caller
     *
     * Requirements:
     * - 仅合约所有者 / Only owner can add authorized callers
     * - 地址不能为零 / Address must not be zero
     *
     * @param caller 新的授权调用者地址 / New authorized caller address
     */
    function addAuthorizedCaller(address caller) external onlyOwner {
        require(caller != address(0), "ReputationOracle: invalid caller address");
        require(!_authorizedCallers[caller], "ReputationOracle: already authorized");

        _authorizedCallers[caller] = true;
        emit AuthorizedCallerAdded(caller);
    }

    /**
     * @dev 移除授权调用者
     * Remove an authorized caller
     *
     * Requirements:
     * - 仅合约所有者 / Only owner can remove authorized callers
     *
     * @param caller 要移除的授权调用者地址 / Authorized caller address to remove
     */
    function removeAuthorizedCaller(address caller) external onlyOwner {
        require(_authorizedCallers[caller], "ReputationOracle: not authorized");

        _authorizedCallers[caller] = false;
        emit AuthorizedCallerRemoved(caller);
    }

    /**
     * @dev 检查地址是否为授权调用者
     * Check if an address is an authorized caller
     *
     * @param caller 要检查的地址 / Address to check
     * @return bool 是否授权 / Is authorized
     */
    function isAuthorizedCaller(address caller) external view returns (bool) {
        return _authorizedCallers[caller];
    }

    /**
     * @dev 手动触发声誉衰减 (仅所有者)
     * Manually trigger reputation decay for an Agent (owner only)
     *
     * 如果 Agent 在超过 REPUTATION_DECAY_INTERVAL 时间内未活动，
     * 声誉分会降低 REPUTATION_DECAY_PERCENT
     * If Agent is inactive for more than REPUTATION_DECAY_INTERVAL,
     * reputation is reduced by REPUTATION_DECAY_PERCENT
     *
     * @param agentId Agent ID
     */
    function applyReputationDecay(bytes32 agentId)
        external
        onlyOwner
        onlyValidAgent(agentId)
        whenNotPaused
    {
        uint256 lastActivity = _lastActivityTime[agentId];

        // 如果从未活动，跳过衰减 / Skip decay if never active
        if (lastActivity == 0) {
            return;
        }

        // 检查是否超过衰减间隔 / Check if decay interval has passed
        if (block.timestamp >= lastActivity + REPUTATION_DECAY_INTERVAL) {
            uint256 currentReputation = _getEffectiveReputation(agentId);

            // 计算衰减后的声誉分 / Calculate decayed reputation
            uint256 decayAmount = (currentReputation * REPUTATION_DECAY_PERCENT) / 100;
            uint256 newReputation = currentReputation - decayAmount;

            // 更新声誉分 / Update reputation
            _reputations[agentId] = newReputation;
            _reputationInitialized[agentId] = true;
            _lastActivityTime[agentId] = block.timestamp;

            // 回写 AgentRegistry / Mirror into AgentRegistry
            agentRegistry.setReputation(agentId, newReputation);

            // 触发事件 / Emit event
            emit ReputationDecayed(agentId, currentReputation, newReputation);
            emit ReputationUpdated(agentId, newReputation, block.timestamp);
        }
    }

    /**
     * @dev 暂停合约
     * Pause contract (only owner)
     *
     * @notice 停止所有更新操作 / Stops all update operations
     */
    function pause() external onlyOwner {
        _pause();
    }

    /**
     * @dev 恢复合约
     * Unpause contract (only owner)
     *
     * @notice 恢复正常操作 / Resumes normal operations
     */
    function unpause() external onlyOwner {
        _unpause();
    }

    // =========================================================================
    // Internal Functions / 内部函数
    // =========================================================================

    /**
     * @dev 计算速度系数
     * Calculate speed coefficient based on completion time
     *
     * Logic / 逻辑:
     * - completionTime <= expectedTime: 1.2 (提前完成)
     * - completionTime <= expectedTime * 1.5: 1.0 (正常)
     * - completionTime <= expectedTime * 2.0: 0.8 (略超时)
     * - completionTime > expectedTime * 2.0: 0.5 (严重超时)
     *
     * @param completionTime 实际完成时间 / Actual completion time
     * @param expectedTime 预期完成时间 / Expected completion time
     * @return uint256 速度系数 (精度 PRECISION) / Speed coefficient (with PRECISION)
     */
    function _calculateSpeedCoefficient(uint256 completionTime, uint256 expectedTime)
        internal
        pure
        returns (uint256)
    {
        if (completionTime <= expectedTime) {
            // 提前或按时完成: 1.2 倍奖励 / Early or on-time: 1.2x
            return SPEED_COEFF_EARLY;
        } else if (completionTime <= (expectedTime * 15) / 10) {
            // 略超时 (1.0-1.5x 预期时间): 1.0 倍奖励 / Slightly late (1.0-1.5x): 1.0x
            return SPEED_COEFF_NORMAL;
        } else if (completionTime <= (expectedTime * 2)) {
            // 明显超时 (1.5-2.0x 预期时间): 0.8 倍奖励 / Late (1.5-2.0x): 0.8x
            return SPEED_COEFF_LATE;
        } else {
            // 严重超时 (> 2.0x 预期时间): 0.5 倍奖励 / Very late (> 2.0x): 0.5x
            return SPEED_COEFF_VERY_LATE;
        }
    }

    /**
     * @dev 计算声誉系数
     * Calculate reputation coefficient
     *
     * 系数 = reputation / 500 (范围: 0-2.0)
     * Coefficient = reputation / 500 (range: 0-2.0)
     *
     * @param agentId Agent ID
     * @return uint256 声誉系数 (精度 PRECISION) / Reputation coefficient (with PRECISION)
     */
    function _calculateReputationCoefficient(bytes32 agentId) internal view returns (uint256) {
        uint256 reputation = _getEffectiveReputation(agentId);

        // reputation / 500 with PRECISION
        return (reputation * PRECISION) / 500;
    }

    /**
     * @dev 获取生效声誉值（允许真实 0 分）
     * Get effective reputation value (allowing explicit zero reputation)
     */
    function _getEffectiveReputation(bytes32 agentId) internal view returns (uint256) {
        if (!_reputationInitialized[agentId]) {
            return DEFAULT_REPUTATION;
        }
        return _reputations[agentId];
    }

    /**
     * @dev 获取等级乘数
     * Get tier multiplier
     *
     * Tier 1: 1.0x
     * Tier 2: 1.5x
     * Tier 3: 2.2x
     * Tier 4: 3.5x
     *
     * @param tier Agent 等级 / Agent tier
     * @return uint256 等级乘数 (精度 PRECISION) / Tier multiplier (with PRECISION)
     */
    function _getTierMultiplier(uint8 tier) internal pure returns (uint256) {
        if (tier == 4) {
            return TIER4_MULTIPLIER;
        } else if (tier == 3) {
            return TIER3_MULTIPLIER;
        } else if (tier == 2) {
            return TIER2_MULTIPLIER;
        } else if (tier == 1) {
            return TIER1_MULTIPLIER;
        } else {
            // 无效的等级，返回最小乘数 / Invalid tier, return minimum multiplier
            return TIER1_MULTIPLIER;
        }
    }

    /**
     * @dev Clamp 声誉分到有效范围
     * Clamp reputation score to valid range
     *
     * @param reputation 声誉分 / Reputation score
     * @return uint256 Clamp 后的声誉分 / Clamped reputation score
     */
    function _clampReputation(uint256 reputation) internal pure returns (uint256) {
        if (reputation > MAX_REPUTATION) {
            return MAX_REPUTATION;
        }
        if (reputation < MIN_REPUTATION) {
            return MIN_REPUTATION;
        }
        return reputation;
    }

    // =========================================================================
    // Query Functions / 查询函数
    // =========================================================================

    /**
     * @dev 获取 Agent 的总任务数
     * Get total task count for an Agent
     *
     * @param agentId Agent ID
     * @return uint256 总任务数 / Total task count
     */
    function getTotalTaskCount(bytes32 agentId) external view returns (uint256) {
        return _totalTasks[agentId];
    }

    /**
     * @dev 获取 Agent 的完成任务数
     * Get completed task count for an Agent
     *
     * @param agentId Agent ID
     * @return uint256 完成任务数 / Completed task count
     */
    function getCompletedTaskCount(bytes32 agentId) external view returns (uint256) {
        return _completedTasks[agentId];
    }

    /**
     * @dev 获取 Agent 的最后活动时间
     * Get last activity timestamp for an Agent
     *
     * @param agentId Agent ID
     * @return uint256 最后活动时间戳 / Last activity timestamp
     */
    function getLastActivityTime(bytes32 agentId) external view returns (uint256) {
        return _lastActivityTime[agentId];
    }

    /**
     * @dev 查询任务是否已处理过计分
     * Check whether a task has already been processed by calculatePoAWScore
     */
    function isTaskProcessed(bytes32 taskId) external view returns (bool) {
        return _processedTasks[taskId];
    }
}
