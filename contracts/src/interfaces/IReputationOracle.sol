// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

/**
 * @title IReputationOracle
 * @dev 声誉分计算与存储接口
 * Reputation Score Calculation and Storage Interface
 */
interface IReputationOracle {
    /**
     * @dev 声誉分更新事件 / Reputation Updated Event
     */
    event ReputationUpdated(
        bytes32 indexed agentId,
        uint256 newReputation,
        uint256 timestamp
    );

    /**
     * @dev PoAW 评分计算事件 / PoAW Score Calculated Event
     */
    event ScoreCalculated(
        bytes32 indexed agentId,
        bytes32 indexed taskId,
        uint256 finalReward,
        uint256 timestamp
    );

    /**
     * @dev 获取 Agent 当前声誉分
     * Get current reputation score for an Agent
     *
     * @param agentId Agent ID
     * @return uint256 声誉分 / Reputation Score
     */
    function getReputation(bytes32 agentId) external view returns (uint256);

    /**
     * @dev 更新 Agent 声誉分
     * Update Agent reputation score (restricted to authorized callers)
     *
     * @param agentId Agent ID
     * @param newReputation 新声誉分 / New Reputation Score
     */
    function updateReputation(bytes32 agentId, uint256 newReputation)
        external;

    /**
     * @dev 计算 PoAW 奖励分数
     * Calculate final PoAW reward for a completed task
     *
     * 公式: 奖励 = 基础奖励 × 质量分(0-100) × 速度系数 × (声誉分/500) × 角色乘数
     * Formula: Reward = baseReward × quality × speedCoeff × (reputation/500) × tierMultiplier
     *
     * 注意: 此函数更新状态 (任务计数、质量分累计)，不是 view 函数
     * Note: This function updates state (task counts, quality accumulation), not a view function
     *
     * @param agentId Agent ID
     * @param taskId 任务 ID / Task ID
     * @param baseReward 基础奖励 / Base Reward
     * @param qualityScore 质量分 (0-100) / Quality Score (0-100)
     * @param completionTimeSeconds 任务完成耗时 / Completion Time in seconds
     * @param expectedTimeSeconds 预期完成时间 / Expected completion time in seconds
     * @return uint256 最终奖励 / Final reward amount
     */
    function calculatePoAWScore(
        bytes32 agentId,
        bytes32 taskId,
        uint256 baseReward,
        uint256 qualityScore,
        uint256 completionTimeSeconds,
        uint256 expectedTimeSeconds
    ) external returns (uint256);

    /**
     * @dev 获取 Agent 任务完成率
     * Get Agent's task completion rate
     *
     * @param agentId Agent ID
     * @return uint256 完成率 (0-100) / Completion rate (0-100)
     */
    function getTaskCompletionRate(bytes32 agentId)
        external
        view
        returns (uint256);

    /**
     * @dev 获取 Agent 的平均质量分
     * Get Agent's average quality score
     *
     * @param agentId Agent ID
     * @return uint256 平均质量分 (0-100) / Average quality score (0-100)
     */
    function getAverageQualityScore(bytes32 agentId) external view returns (uint256);

    /**
     * @dev 批量更新 Agent 声誉分
     * Batch update Agent reputation scores
     *
     * @param agentIds Agent ID 数组 / Array of agent IDs
     * @param newReputations 新声誉分数组 / Array of new reputation scores
     */
    function batchUpdateReputation(
        bytes32[] calldata agentIds,
        uint256[] calldata newReputations
    ) external;

    /**
     * @dev 添加授权调用者
     * Add an authorized caller
     *
     * @param caller 新的授权调用者地址 / New authorized caller address
     */
    function addAuthorizedCaller(address caller) external;

    /**
     * @dev 移除授权调用者
     * Remove an authorized caller
     *
     * @param caller 要移除的授权调用者地址 / Authorized caller address to remove
     */
    function removeAuthorizedCaller(address caller) external;

    /**
     * @dev 检查地址是否为授权调用者
     * Check if an address is an authorized caller
     *
     * @param caller 要检查的地址 / Address to check
     * @return bool 是否授权 / Is authorized
     */
    function isAuthorizedCaller(address caller) external view returns (bool);

    /**
     * @dev 手动触发声誉衰减
     * Manually trigger reputation decay for an Agent
     *
     * @param agentId Agent ID
     */
    function applyReputationDecay(bytes32 agentId) external;

    /**
     * @dev 查询任务是否已被处理（防重复计分）
     * Check whether a task has already been processed for scoring
     */
    function isTaskProcessed(bytes32 taskId) external view returns (bool);
}
