// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

/**
 * @title ITaskMarket
 * @dev 任务发布与撮合接口
 * Task Creation, Assignment and Verification Interface
 */
interface ITaskMarket {
    /**
     * @dev 任务类型枚举 / Task Type Enumeration
     */
    enum TaskType {
        Compute, // 计算任务 / Compute Task
        Data, // 数据任务 / Data Task (annotation/cleaning)
        Verification, // 验证任务 / Verification Task
        Creative, // 创意任务 / Creative Task
        Coordination // 协调任务 / Coordination Task
    }

    /**
     * @dev 任务状态枚举 / Task Status Enumeration
     */
    enum TaskStatus {
        Open, // 待分配 / Open for assignment
        Assigned, // 已分配 / Assigned to Agent
        Completed, // 已完成 / Task completed
        Verified, // 已验证 / Verification passed
        Disputed // 有争议 / Under dispute
    }

    /**
     * @dev 任务信息结构体 / Task Information Structure
     */
    struct TaskInfo {
        bytes32 taskId; // 任务 ID / Task Identifier
        TaskType taskType; // 任务类型 / Task Type
        address creator; // 任务创建者 / Task Creator
        bytes32 assignee; // 被分配的 Agent ID / Assigned Agent ID
        uint256 baseReward; // 基础奖励 / Base Reward (in wei)
        TaskStatus status; // 任务状态 / Current Status
        uint256 qualityScore; // 质量分 (0-100) / Quality Score
        uint64 createdAt; // 创建时间戳 / Creation Timestamp
        uint64 completedAt; // 完成时间戳 / Completion Timestamp
    }

    /**
     * @dev 任务创建事件 / Task Created Event
     */
    event TaskCreated(
        bytes32 indexed taskId, TaskType taskType, address indexed creator, uint256 baseReward
    );

    /**
     * @dev 任务分配事件 / Task Assigned Event
     */
    event TaskAssigned(bytes32 indexed taskId, bytes32 indexed agentId, address indexed assignee);

    /**
     * @dev 任务完成事件 / Task Completed Event
     */
    event TaskCompleted(bytes32 indexed taskId, bytes32 indexed agentId, uint256 completionTime);

    /**
     * @dev 任务结果提交事件 / Task Result Submitted Event
     */
    event TaskResultSubmitted(
        bytes32 indexed taskId, bytes32 indexed agentId, bytes32 resultHash, string resultURI
    );

    /**
     * @dev 任务验证事件 / Task Verified Event
     */
    event TaskVerified(bytes32 indexed taskId, bytes32 indexed agentId, uint256 qualityScore);

    /**
     * @dev 任务奖励信号事件 / Reward signal event for PoAW indexing
     */
    event TaskRewardSignal(
        bytes32 indexed taskId,
        bytes32 indexed agentId,
        uint256 baseReward,
        uint256 qualityScore,
        uint64 createdAt,
        uint64 completedAt,
        bytes32 resultHash,
        string resultURI
    );

    /**
     * @dev 任务争议事件 / Task Disputed Event
     */
    event TaskDisputed(bytes32 indexed taskId, bytes32 indexed agentId, string reason);

    /**
     * @dev 创建新任务
     * Create a new task
     *
     * @param taskId 任务 ID / Task ID
     * @param taskType 任务类型 / Task Type
     * @param baseReward 基础奖励 / Base Reward
     */
    function createTask(bytes32 taskId, TaskType taskType, uint256 baseReward) external payable;

    /**
     * @dev 分配任务给 Agent
     * Assign task to an Agent
     *
     * @param taskId 任务 ID / Task ID
     * @param agentId 被分配的 Agent ID / Agent to assign to
     */
    function assignTask(bytes32 taskId, bytes32 agentId) external;

    /**
     * @dev Agent 自助领取开放任务
     * Agent self-accepts an open task
     *
     * @param taskId 任务 ID / Task ID
     * @param agentId 领取任务的 Agent ID / Claiming Agent ID
     */
    function acceptTask(bytes32 taskId, bytes32 agentId) external;

    /**
     * @dev Agent 完成任务
     * Mark task as completed by Agent
     *
     * @param taskId 任务 ID / Task ID
     */
    function completeTask(bytes32 taskId) external;

    /**
     * @dev Agent 提交任务结果元数据
     * Submit task result metadata
     *
     * @param taskId 任务 ID / Task ID
     * @param resultHash 结果哈希 / Result hash
     * @param resultURI 结果 URI / Result URI
     */
    function submitTaskResult(bytes32 taskId, bytes32 resultHash, string calldata resultURI)
        external;

    /**
     * @dev 验证任务完成情况
     * Verify task completion and assign quality score
     *
     * @param taskId 任务 ID / Task ID
     * @param qualityScore 质量分 (0-100) / Quality Score
     */
    function verifyTask(bytes32 taskId, uint256 qualityScore) external;

    /**
     * @dev 对任务提起争议
     * Dispute a task result
     *
     * @param taskId 任务 ID / Task ID
     * @param reason 争议原因 / Dispute Reason
     */
    function disputeTask(bytes32 taskId, string calldata reason) external;

    /**
     * @dev 获取任务信息
     * Get task information
     *
     * @param taskId 任务 ID / Task ID
     * @return TaskInfo 结构体 / Task Information struct
     */
    function getTask(bytes32 taskId) external view returns (TaskInfo memory);

    /**
     * @dev 获取任务结果元数据
     * Get task result metadata
     *
     * @param taskId 任务 ID / Task ID
     * @return resultHash 结果哈希 / Result hash
     * @return resultURI 结果 URI / Result URI
     * @return submittedAt 提交时间戳 / Submission timestamp
     */
    function getTaskResult(bytes32 taskId)
        external
        view
        returns (bytes32 resultHash, string memory resultURI, uint64 submittedAt);

    /**
     * @dev 获取所有待分配任务
     * Get all open (unassigned) tasks
     *
     * @return bytes32[] 开放任务 ID 数组 / Array of open task IDs
     */
    function getOpenTasks() external view returns (bytes32[] memory);
}
