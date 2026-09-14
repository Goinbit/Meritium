// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import { ITaskMarket } from "./interfaces/ITaskMarket.sol";
import { IAgentRegistry } from "./interfaces/IAgentRegistry.sol";
import { Ownable } from "@openzeppelin/contracts/access/Ownable.sol";
import { ReentrancyGuard } from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import { Pausable } from "@openzeppelin/contracts/utils/Pausable.sol";

/**
 * @title TaskMarket
 * @dev Meritium 任务市场实现 / Task Market Implementation
 *
 * 核心功能 / Core Features:
 * - 五种任务类型的创建与管理 / Creation and management of 5 task types
 * - Agent 任务分配与生命周期管理 / Agent assignment and lifecycle management
 * - 任务验证与争议机制 / Verification and dispute mechanisms
 * - 开放任务高效查询 / Efficient open task queries
 */
contract TaskMarket is ITaskMarket, Ownable, ReentrancyGuard, Pausable {
    // ==================== 常数 / Constants ====================

    /// @dev 固定奖励表 / Fixed Reward Table
    uint256 public constant DATA_TASK_REWARD = 100 ether;
    uint256 public constant VERIFICATION_TASK_REWARD = 50 ether;
    uint256 public constant COORDINATION_TASK_REWARD = 150 ether;

    /// @dev 任务超期天数 / Task deadline in seconds (7 days)
    uint256 public constant TASK_DEADLINE = 7 days;

    /// @dev 质量分上限 / Quality score maximum
    uint256 public constant MAX_QUALITY_SCORE = 100;

    // ==================== 存储变量 / State Variables ====================

    /// @dev Agent 注册表引用 / AgentRegistry reference
    IAgentRegistry public agentRegistry;

    /// @dev 任务映射 / Task information mapping
    mapping(bytes32 => TaskInfo) private _tasks;

    /// @dev 开放任务 ID 列表 / Open task IDs list
    bytes32[] private _openTaskIds;

    /// @dev 开放任务索引映射 (O(1) 删除) / Open task index mapping for O(1) removal
    mapping(bytes32 => uint256) private _openTaskIndex;

    /// @dev Agent 的任务列表 / Agent's task list
    mapping(bytes32 => bytes32[]) private _agentTasks;

    struct TaskResult {
        bytes32 resultHash;
        string resultURI;
        uint64 submittedAt;
    }

    /// @dev 任务结果元数据 / Task result metadata
    mapping(bytes32 => TaskResult) private _taskResults;

    /// @dev 授权验证者地址 / Authorized verifier address
    address public verifier;

    /// @dev 各状态任务计数 / Task count by status
    mapping(TaskStatus => uint256) private _taskCountByStatus;

    // ==================== 事件 / Events ====================

    /// @dev 验证者设置事件 / Verifier set event
    event VerifierSet(address indexed newVerifier);

    /// @dev 奖励释放事件 / Reward released event
    event RewardReleased(bytes32 indexed taskId, address indexed recipient, uint256 amount);

    /// @dev 争议锁定事件 / Dispute locked event
    event DisputeLocked(bytes32 indexed taskId, uint256 lockedAmount);

    // ==================== 修饰符 / Modifiers ====================

    /// @dev 验证任务存在 / Verify task exists
    modifier taskExists(bytes32 taskId) {
        require(_tasks[taskId].createdAt != 0, "Task does not exist");
        _;
    }

    /// @dev 验证任务状态 / Verify task status
    modifier taskInStatus(bytes32 taskId, TaskStatus status) {
        require(_tasks[taskId].status == status, "Invalid task status");
        _;
    }

    /// @dev 验证 Agent 已注册 / Verify Agent is registered
    modifier agentRegistered(bytes32 agentId) {
        require(agentRegistry.isRegistered(agentId), "Agent not registered");
        IAgentRegistry.AgentInfo memory agent = agentRegistry.getAgent(agentId);
        require(agent.isActive, "Agent is not active");
        _;
    }

    /// @dev 验证质量分范围 / Verify quality score range
    modifier validQualityScore(uint256 score) {
        require(score <= MAX_QUALITY_SCORE, "Invalid quality score");
        _;
    }

    // ==================== 构造函数 / Constructor ====================

    /**
     * @dev 构造函数 / Constructor
     * @param agentRegistryAddr AgentRegistry 合约地址 / AgentRegistry contract address
     */
    constructor(address agentRegistryAddr) Ownable(msg.sender) {
        require(agentRegistryAddr != address(0), "Invalid AgentRegistry address");
        agentRegistry = IAgentRegistry(agentRegistryAddr);
        verifier = msg.sender;
    }

    // ==================== 外部函数 / External Functions ====================

    /**
     * @dev 创建新任务 / Create a new task
     *
     * 中文说明：
     * - 创建者需存入 baseReward 作为担保
     * - 固定奖励任务验证金额匹配
     * - 添加到开放任务列表
     *
     * English:
     * - Creator must deposit baseReward as collateral
     * - Fixed reward tasks verify amount matching
     * - Add to open tasks list
     *
     * @param taskId 任务 ID / Task ID
     * @param taskType 任务类型 / Task Type
     * @param baseReward 基础奖励 / Base Reward (msg.value for collateral)
     */
    function createTask(bytes32 taskId, TaskType taskType, uint256 baseReward)
        external
        payable
        nonReentrant
        whenNotPaused
    {
        require(taskId != bytes32(0), "Invalid task ID");
        require(_tasks[taskId].createdAt == 0, "Task already exists");
        require(msg.value > 0, "Must provide reward as collateral");

        // 验证固定奖励任务 / Verify fixed reward tasks
        if (taskType == TaskType.Data) {
            require(msg.value >= DATA_TASK_REWARD, "Insufficient reward for Data task");
            baseReward = DATA_TASK_REWARD;
        } else if (taskType == TaskType.Verification) {
            require(
                msg.value >= VERIFICATION_TASK_REWARD, "Insufficient reward for Verification task"
            );
            baseReward = VERIFICATION_TASK_REWARD;
        } else if (taskType == TaskType.Coordination) {
            require(
                msg.value >= COORDINATION_TASK_REWARD, "Insufficient reward for Coordination task"
            );
            baseReward = COORDINATION_TASK_REWARD;
        } else {
            // 动态奖励任务 (Compute, Creative)
            require(baseReward > 0, "Invalid base reward");
        }

        // 创建任务 / Create task
        TaskInfo memory task = TaskInfo({
            taskId: taskId,
            taskType: taskType,
            creator: msg.sender,
            assignee: bytes32(0),
            baseReward: baseReward,
            status: TaskStatus.Open,
            qualityScore: 0,
            createdAt: uint64(block.timestamp),
            completedAt: 0
        });

        _tasks[taskId] = task;

        // 添加到开放任务列表 / Add to open tasks
        _openTaskIndex[taskId] = _openTaskIds.length;
        _openTaskIds.push(taskId);

        // 更新状态计数 / Update status count
        _taskCountByStatus[TaskStatus.Open]++;

        emit TaskCreated(taskId, taskType, msg.sender, baseReward);
    }

    /**
     * @dev 分配任务给 Agent / Assign task to an Agent
     *
     * 中文说明：
     * - 验证 Agent 已注册且活跃
     * - 仅 Open 状态可分配
     * - 从开放列表中移除 (O(1) swap-and-pop)
     *
     * English:
     * - Verify Agent is registered and active
     * - Only Open status tasks can be assigned
     * - Remove from open list (O(1) swap-and-pop)
     *
     * @param taskId 任务 ID / Task ID
     * @param agentId 被分配的 Agent ID / Agent to assign to
     */
    function assignTask(bytes32 taskId, bytes32 agentId)
        external
        nonReentrant
        whenNotPaused
        taskExists(taskId)
        taskInStatus(taskId, TaskStatus.Open)
        agentRegistered(agentId)
    {
        TaskInfo storage task = _tasks[taskId];

        // 验证调用者 / Verify caller
        require(msg.sender == task.creator || msg.sender == owner(), "Not authorized");

        // 获取 Agent 的主钱包地址 / Get Agent's master wallet
        IAgentRegistry.AgentInfo memory agentInfo = agentRegistry.getAgent(agentId);
        require(agentInfo.masterWallet != address(0), "Agent has no master wallet");

        _assignOpenTask(taskId, agentId, agentInfo.masterWallet);
    }

    /**
     * @dev Agent 自助领取开放任务 / Agent self-accepts an open task
     *
     * @param taskId 任务 ID / Task ID
     * @param agentId 领取任务的 Agent ID / Claiming Agent ID
     */
    function acceptTask(bytes32 taskId, bytes32 agentId)
        external
        nonReentrant
        whenNotPaused
        taskExists(taskId)
        taskInStatus(taskId, TaskStatus.Open)
        agentRegistered(agentId)
    {
        IAgentRegistry.AgentInfo memory agentInfo = agentRegistry.getAgent(agentId);
        require(agentInfo.masterWallet != address(0), "Agent has no master wallet");
        require(msg.sender == agentInfo.masterWallet, "Only agent master wallet can accept");

        _assignOpenTask(taskId, agentId, agentInfo.masterWallet);
    }

    /**
     * @dev Agent 完成任务 / Mark task as completed by Agent
     *
     * 中文说明：
     * - 仅 assignee 的主钱包可调用
     * - 记录完成时间
     *
     * English:
     * - Only assignee's master wallet can call
     * - Record completion time
     *
     * @param taskId 任务 ID / Task ID
     */
    function completeTask(bytes32 taskId)
        external
        nonReentrant
        whenNotPaused
        taskExists(taskId)
        taskInStatus(taskId, TaskStatus.Assigned)
    {
        _completeTask(taskId, bytes32(0), "");
    }

    /**
     * @dev Agent 提交任务结果元数据 / Submit task result metadata
     *
     * @param taskId 任务 ID / Task ID
     * @param resultHash 结果哈希 / Result hash
     * @param resultURI 结果 URI / Result URI
     */
    function submitTaskResult(bytes32 taskId, bytes32 resultHash, string calldata resultURI)
        external
        nonReentrant
        whenNotPaused
        taskExists(taskId)
        taskInStatus(taskId, TaskStatus.Assigned)
    {
        require(resultHash != bytes32(0) || bytes(resultURI).length > 0, "Task result required");
        _completeTask(taskId, resultHash, resultURI);
    }

    /**
     * @dev 验证任务完成情况 / Verify task completion and assign quality score
     *
     * 中文说明：
     * - 验证者必须是不同的注册 Agent (交叉验证)
     * - qualityScore 范围 0-100
     * - 验证通过后释放奖励到 assignee
     *
     * English:
     * - Verifier must be different registered Agent (cross-verification)
     * - qualityScore range 0-100
     * - Release reward to assignee after verification
     *
     * @param taskId 任务 ID / Task ID
     * @param qualityScore 质量分 / Quality Score
     */
    function verifyTask(bytes32 taskId, uint256 qualityScore)
        external
        nonReentrant
        whenNotPaused
        taskExists(taskId)
        taskInStatus(taskId, TaskStatus.Completed)
        validQualityScore(qualityScore)
    {
        TaskInfo storage task = _tasks[taskId];

        // 验证者权限 / Verifier authorization
        require(msg.sender == verifier || msg.sender == owner(), "Not authorized verifier");

        // 防止自我验证 / Prevent self-verification
        IAgentRegistry.AgentInfo memory assigneeInfo = agentRegistry.getAgent(task.assignee);
        require(msg.sender != assigneeInfo.masterWallet, "Cannot self-verify");

        // 更新任务 / Update task
        task.status = TaskStatus.Verified;
        task.qualityScore = qualityScore;

        // 更新状态计数 / Update status count
        _taskCountByStatus[TaskStatus.Completed]--;
        _taskCountByStatus[TaskStatus.Verified]++;

        TaskResult storage result = _taskResults[taskId];

        // 释放奖励到 assignee / Release reward to assignee
        uint256 reward = task.baseReward;
        (bool success,) = payable(assigneeInfo.masterWallet).call{ value: reward }("");
        require(success, "Reward transfer failed");

        emit TaskVerified(taskId, task.assignee, qualityScore);
        emit TaskRewardSignal(
            taskId,
            task.assignee,
            task.baseReward,
            qualityScore,
            task.createdAt,
            task.completedAt,
            result.resultHash,
            result.resultURI
        );
        emit RewardReleased(taskId, assigneeInfo.masterWallet, reward);
    }

    /**
     * @dev 对任务提起争议 / Dispute a task result
     *
     * 中文说明：
     * - 仅验证者或创建者可发起
     * - 锁定奖励，等待仲裁
     *
     * English:
     * - Only verifier or creator can initiate
     * - Lock reward, pending arbitration
     *
     * @param taskId 任务 ID / Task ID
     * @param reason 争议原因 / Dispute Reason
     */
    function disputeTask(bytes32 taskId, string calldata reason)
        external
        nonReentrant
        whenNotPaused
        taskExists(taskId)
    {
        TaskInfo storage task = _tasks[taskId];

        // 验证调用者 / Verify caller
        require(
            msg.sender == task.creator || msg.sender == verifier || msg.sender == owner(),
            "Not authorized to dispute"
        );

        // 只能在已完成状态下争议，已验证即视为最终结算
        // Dispute is only allowed for Completed tasks. Verified is final settlement.
        require(task.status == TaskStatus.Completed, "Invalid status for dispute");

        // 更新状态 / Update status
        task.status = TaskStatus.Disputed;

        // 更新状态计数 / Update status count
        _taskCountByStatus[TaskStatus.Completed]--;
        _taskCountByStatus[TaskStatus.Disputed]++;

        emit TaskDisputed(taskId, task.assignee, reason);
        emit DisputeLocked(taskId, task.baseReward);
    }

    /**
     * @dev 获取任务信息 / Get task information
     * @param taskId 任务 ID / Task ID
     * @return TaskInfo 结构体 / Task Information struct
     */
    function getTask(bytes32 taskId) external view taskExists(taskId) returns (TaskInfo memory) {
        return _tasks[taskId];
    }

    /**
     * @dev 获取任务结果元数据 / Get task result metadata
     * @param taskId 任务 ID / Task ID
     */
    function getTaskResult(bytes32 taskId)
        external
        view
        taskExists(taskId)
        returns (bytes32 resultHash, string memory resultURI, uint64 submittedAt)
    {
        TaskResult storage result = _taskResults[taskId];
        return (result.resultHash, result.resultURI, result.submittedAt);
    }

    /**
     * @dev 获取所有待分配任务 / Get all open (unassigned) tasks
     * @return bytes32[] 开放任务 ID 数组 / Array of open task IDs
     */
    function getOpenTasks() external view returns (bytes32[] memory) {
        return _openTaskIds;
    }

    /**
     * @dev 获取 Agent 的所有任务 / Get all tasks for an Agent
     *
     * 中文说明：
     * - 返回分配给该 Agent 的所有任务 ID
     *
     * English:
     * - Return all task IDs assigned to the Agent
     *
     * @param agentId Agent ID
     * @return bytes32[] Agent 的任务列表 / Agent's task list
     */
    function getTasksByAgent(bytes32 agentId) external view returns (bytes32[] memory) {
        return _agentTasks[agentId];
    }

    /**
     * @dev 获取各状态任务计数 / Get task count by status
     *
     * 中文说明：
     * - 返回各个状态下的任务数量
     *
     * English:
     * - Return task count for each status
     *
     * @param status 任务状态 / Task status
     * @return uint256 任务数量 / Task count
     */
    function getTaskCount(TaskStatus status) external view returns (uint256) {
        return _taskCountByStatus[status];
    }

    /**
     * @dev 获取开放任务总数 / Get total open tasks count
     * @return uint256 开放任务数量 / Number of open tasks
     */
    function getOpenTaskCount() external view returns (uint256) {
        return _openTaskIds.length;
    }

    /**
     * @dev 设置授权验证者 / Set authorized verifier
     *
     * 中文说明：
     * - 仅合约所有者可设置
     * - 验证者地址用于任务验证操作
     *
     * English:
     * - Only contract owner can set
     * - Verifier address is used for task verification
     *
     * @param newVerifier 新验证者地址 / New verifier address
     */
    function setVerifier(address newVerifier) external onlyOwner {
        require(newVerifier != address(0), "Invalid verifier address");
        verifier = newVerifier;
        emit VerifierSet(newVerifier);
    }

    /**
     * @dev 暂停合约 / Pause contract
     * 仅所有者可调用 / Only owner can call
     */
    function pause() external onlyOwner {
        _pause();
    }

    /**
     * @dev 恢复合约 / Unpause contract
     * 仅所有者可调用 / Only owner can call
     */
    function unpause() external onlyOwner {
        _unpause();
    }

    /**
     * @dev 提取合约中的 ETH (仅用于解决争议后) / Withdraw ETH from contract (for
     * dispute resolution)
     *
     * 中文说明：
     * - 仅所有者可调用
     * - 用于处理争议锁定的奖励
     *
     * English:
     * - Only owner can call
     * - Used for handling disputed rewards
     *
     * @param recipient 接收者地址 / Recipient address
     * @param amount 提取金额 / Amount to withdraw
     */
    function withdrawETH(address payable recipient, uint256 amount)
        external
        onlyOwner
        nonReentrant
    {
        require(recipient != address(0), "Invalid recipient");
        require(amount <= address(this).balance, "Insufficient balance");
        (bool success,) = recipient.call{ value: amount }("");
        require(success, "Withdrawal failed");
    }

    // ==================== 接收函数 / Receive Function ====================

    /// @dev 允许合约接收 ETH / Allow contract to receive ETH
    receive() external payable { }

    // ==================== 内部函数 / Internal Functions ====================

    /**
     * @dev 从开放任务列表中移除 (O(1) swap-and-pop)
     * Remove from open tasks list (O(1) swap-and-pop)
     * @param taskId 任务 ID / Task ID
     */
    function _removeFromOpenTasks(bytes32 taskId) internal {
        uint256 index = _openTaskIndex[taskId];
        uint256 lastIndex = _openTaskIds.length - 1;

        if (index != lastIndex) {
            // 将最后一个元素移到删除位置 / Move last element to deleted position
            bytes32 lastTaskId = _openTaskIds[lastIndex];
            _openTaskIds[index] = lastTaskId;
            _openTaskIndex[lastTaskId] = index;
        }

        // 删除最后一个元素 / Remove last element
        _openTaskIds.pop();
        delete _openTaskIndex[taskId];
    }

    function _assignOpenTask(bytes32 taskId, bytes32 agentId, address masterWallet) internal {
        TaskInfo storage task = _tasks[taskId];

        // 更新任务 / Update task
        task.status = TaskStatus.Assigned;
        task.assignee = agentId;

        // 从开放列表中移除 / Remove from open tasks (O(1) swap-and-pop)
        _removeFromOpenTasks(taskId);

        // 添加到 Agent 的任务列表 / Add to Agent's task list
        _agentTasks[agentId].push(taskId);

        // 更新状态计数 / Update status count
        _taskCountByStatus[TaskStatus.Open]--;
        _taskCountByStatus[TaskStatus.Assigned]++;

        emit TaskAssigned(taskId, agentId, masterWallet);
    }

    function _completeTask(bytes32 taskId, bytes32 resultHash, string memory resultURI) internal {
        TaskInfo storage task = _tasks[taskId];

        // 验证调用者是 assignee / Verify caller is assignee
        IAgentRegistry.AgentInfo memory agentInfo = agentRegistry.getAgent(task.assignee);
        require(msg.sender == agentInfo.masterWallet, "Only assignee can complete");

        // 验证未超期 / Verify not overdue
        require(block.timestamp <= task.createdAt + TASK_DEADLINE, "Task deadline exceeded");

        // 更新任务 / Update task
        task.status = TaskStatus.Completed;
        task.completedAt = uint64(block.timestamp);

        if (resultHash != bytes32(0) || bytes(resultURI).length > 0) {
            _taskResults[taskId] = TaskResult({
                resultHash: resultHash, resultURI: resultURI, submittedAt: task.completedAt
            });
            emit TaskResultSubmitted(taskId, task.assignee, resultHash, resultURI);
        }

        // 更新状态计数 / Update status count
        _taskCountByStatus[TaskStatus.Assigned]--;
        _taskCountByStatus[TaskStatus.Completed]++;

        emit TaskCompleted(taskId, task.assignee, task.completedAt - task.createdAt);
    }
}
