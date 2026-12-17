// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import { Test } from "forge-std/Test.sol";
import { TaskMarket } from "../src/TaskMarket.sol";
import { ITaskMarket } from "../src/interfaces/ITaskMarket.sol";
import { IAgentRegistry } from "../src/interfaces/IAgentRegistry.sol";

/**
 * @title TaskMarketTest
 * @dev TaskMarket                             / Complete test suite for TaskMarket contract
 *
 *              / Test Coverage:
 * -              / Task creation
 * -              / Task assignment
 * -              / Task completion
 * -              / Task verification
 * -              / Task disputes
 * -                          / Full lifecycle
 * -              / Edge cases
 */
contract TaskMarketTest is Test {
    // ====================                    / Test Contract Instances ====================

    TaskMarket public taskMarket;
    MockAgentRegistry public agentRegistry;

    // ====================              / Test Accounts ====================

    address public creator = address(0x1);
    address public agentMasterWallet = address(0x2);
    address public verifier = address(0x3);
    address public owner = address(0x4);

    // ====================              / Test Constants ====================

    bytes32 public agentId = bytes32(uint256(1));
    bytes32 public taskId = bytes32(uint256(100));
    uint256 public computeTaskReward = 500 ether;

    // ====================              / Setup Functions ====================

    /**
     * @dev                       / Initialize test environment
     *
     *
     * -        MockAgentRegistry
     * -        TaskMarket
     * -              Agent
     * -
     *
     * English:
     * - Deploy MockAgentRegistry
     * - Deploy TaskMarket
     * - Register test Agent
     * - Set verifier
     */
    function setUp() public {
        vm.deal(creator, 10_000 ether);
        vm.deal(agentMasterWallet, 10_000 ether);
        vm.deal(verifier, 10_000 ether);

        vm.prank(owner);
        agentRegistry = new MockAgentRegistry();

        vm.prank(owner);
        taskMarket = new TaskMarket(address(agentRegistry));

        vm.prank(owner);
        taskMarket.setVerifier(verifier);

        //              Agent / Register test Agent
        vm.prank(agentMasterWallet);
        agentRegistry.registerAgent(agentId);
    }

    // ====================                    / Task Creation Tests ====================

    /**
     * @dev                          / Test creating compute task
     *
     *
     * -
     * -
     * -
     */
    function testCreateTaskCompute() public {
        //        / Arrange
        uint256 reward = computeTaskReward;

        //        / Act
        vm.prank(creator);
        taskMarket.createTask{ value: reward }(taskId, ITaskMarket.TaskType.Compute, reward);

        //        / Assert
        ITaskMarket.TaskInfo memory task = taskMarket.getTask(taskId);
        assertEq(task.taskId, taskId);
        assertEq(uint256(task.taskType), uint256(ITaskMarket.TaskType.Compute));
        assertEq(task.creator, creator);
        assertEq(task.baseReward, reward);
        assertEq(uint256(task.status), uint256(ITaskMarket.TaskStatus.Open));
        assertEq(taskMarket.getOpenTaskCount(), 1);
    }

    /**
     * @dev                          (            ) / Test creating data task (fixed reward)
     *
     *
     * -
     * -                          DATA_TASK_REWARD
     */
    function testCreateTaskData() public {
        //        / Arrange
        uint256 fixedReward = taskMarket.DATA_TASK_REWARD();

        //        / Act
        vm.prank(creator);
        taskMarket.createTask{ value: fixedReward }(
            taskId,
            ITaskMarket.TaskType.Data,
            0 //                                   / Actual value will be set to fixed amount
        );

        //        / Assert
        ITaskMarket.TaskInfo memory task = taskMarket.getTask(taskId);
        assertEq(task.baseReward, fixedReward);
        assertEq(uint256(task.taskType), uint256(ITaskMarket.TaskType.Data));
    }

    /**
     * @dev                          / Test creating verification task
     *
     *
     * -
     */
    function testCreateTaskVerification() public {
        //        / Arrange
        uint256 fixedReward = taskMarket.VERIFICATION_TASK_REWARD();

        //        / Act
        vm.prank(creator);
        taskMarket.createTask{ value: fixedReward }(taskId, ITaskMarket.TaskType.Verification, 0);

        //        / Assert
        ITaskMarket.TaskInfo memory task = taskMarket.getTask(taskId);
        assertEq(task.baseReward, fixedReward);
    }

    /**
     * @dev                          / Test creating coordination task
     *
     *
     * -
     */
    function testCreateTaskCoordination() public {
        //        / Arrange
        uint256 fixedReward = taskMarket.COORDINATION_TASK_REWARD();

        //        / Act
        vm.prank(creator);
        taskMarket.createTask{ value: fixedReward }(taskId, ITaskMarket.TaskType.Coordination, 0);

        //        / Assert
        ITaskMarket.TaskInfo memory task = taskMarket.getTask(taskId);
        assertEq(task.baseReward, fixedReward);
    }

    /**
     * @dev                          / Test creating creative task
     *
     *
     * -
     */
    function testCreateTaskCreative() public {
        //        / Arrange
        uint256 reward = 750 ether;

        //        / Act
        vm.prank(creator);
        taskMarket.createTask{ value: reward }(taskId, ITaskMarket.TaskType.Creative, reward);

        //        / Assert
        ITaskMarket.TaskInfo memory task = taskMarket.getTask(taskId);
        assertEq(task.baseReward, reward);
        assertEq(uint256(task.taskType), uint256(ITaskMarket.TaskType.Creative));
    }

    /**
     * @dev                                / Test creating duplicate task fails
     *
     *
     * -              taskId
     */
    function testCreateTaskDuplicateFails() public {
        //        / Arrange
        uint256 reward = computeTaskReward;

        //                 / Act & Assert
        vm.prank(creator);
        taskMarket.createTask{ value: reward }(taskId, ITaskMarket.TaskType.Compute, reward);

        vm.prank(creator);
        vm.expectRevert("Task already exists");
        taskMarket.createTask{ value: reward }(taskId, ITaskMarket.TaskType.Compute, reward);
    }

    /**
     * @dev                                      / Test creating task without reward fails
     *
     *
     * -
     */
    function testCreateTaskNoRewardFails() public {
        vm.prank(creator);
        vm.expectRevert("Must provide reward as collateral");
        taskMarket.createTask(taskId, ITaskMarket.TaskType.Compute, computeTaskReward);
    }

    // ====================                    / Task Assignment Tests ====================

    /**
     * @dev                             Agent / Test assigning task to registered Agent
     *
     *
     * -                          Assigned
     * -
     * -        Agent
     */
    function testAssignTask() public {
        //        / Arrange
        _createOpenTask();

        //        / Act
        vm.prank(creator);
        taskMarket.assignTask(taskId, agentId);

        //        / Assert
        ITaskMarket.TaskInfo memory task = taskMarket.getTask(taskId);
        assertEq(uint256(task.status), uint256(ITaskMarket.TaskStatus.Assigned));
        assertEq(task.assignee, agentId);
        assertEq(taskMarket.getOpenTaskCount(), 0);

        bytes32[] memory agentTasks = taskMarket.getTasksByAgent(agentId);
        assertEq(agentTasks.length, 1);
        assertEq(agentTasks[0], taskId);
    }

    /**
     * @dev                                Agent        / Test assigning to unregistered Agent fails
     *
     *
     * -                 Agent
     */
    function testAssignTaskUnregisteredAgentFails() public {
        //        / Arrange
        _createOpenTask();
        bytes32 unregisteredAgentId = bytes32(uint256(999));

        //                 / Act & Assert
        vm.prank(creator);
        vm.expectRevert("Agent not registered");
        taskMarket.assignTask(taskId, unregisteredAgentId);
    }

    /**
     * @dev                                      / Test assigning already assigned task fails
     *
     *
     * -                    Open
     */
    function testAssignTaskAlreadyAssignedFails() public {
        //        / Arrange
        _createOpenTask();
        vm.prank(creator);
        taskMarket.assignTask(taskId, agentId);

        //                 / Act & Assert
        bytes32 anotherAgentId = bytes32(uint256(2));
        vm.prank(agentMasterWallet);
        agentRegistry.registerAgent(anotherAgentId);

        vm.prank(creator);
        vm.expectRevert("Invalid task status");
        taskMarket.assignTask(taskId, anotherAgentId);
    }

    /**
     * @dev                                         / Test unauthorized task assignment fails
     *
     *
     * -
     */
    function testAssignTaskUnauthorizedFails() public {
        //        / Arrange
        _createOpenTask();

        //                 / Act & Assert
        vm.prank(address(0x5)); //                 / Unrelated address
        vm.expectRevert("Not authorized");
        taskMarket.assignTask(taskId, agentId);
    }

    function testAcceptTaskByAgentCanClaimOpenTask() public {
        _createOpenTask();

        vm.prank(agentMasterWallet);
        taskMarket.acceptTask(taskId, agentId);

        ITaskMarket.TaskInfo memory task = taskMarket.getTask(taskId);
        assertEq(uint256(task.status), uint256(ITaskMarket.TaskStatus.Assigned));
        assertEq(task.assignee, agentId);
        assertEq(taskMarket.getOpenTaskCount(), 0);

        bytes32[] memory agentTasks = taskMarket.getTasksByAgent(agentId);
        assertEq(agentTasks.length, 1);
        assertEq(agentTasks[0], taskId);
    }

    function testAcceptTaskRejectsNonAgentWallet() public {
        _createOpenTask();

        vm.prank(address(0x5));
        vm.expectRevert("Only agent master wallet can accept");
        taskMarket.acceptTask(taskId, agentId);
    }

    // ====================                    / Task Completion Tests ====================

    /**
     * @dev                    / Test completing task
     *
     *
     * -                          Completed
     * -
     */
    function testCompleteTask() public {
        //        / Arrange
        _assignTaskToAgent();

        //        / Act
        vm.prank(agentMasterWallet);
        taskMarket.completeTask(taskId);

        //        / Assert
        ITaskMarket.TaskInfo memory task = taskMarket.getTask(taskId);
        assertEq(uint256(task.status), uint256(ITaskMarket.TaskStatus.Completed));
        assertGt(task.completedAt, 0);
    }

    /**
     * @dev           assignee                    / Test completing task by non-assignee fails
     *
     *
     * -              assignee
     */
    function testCompleteTaskUnauthorizedFails() public {
        //        / Arrange
        _assignTaskToAgent();

        //                 / Act & Assert
        vm.prank(address(0x5));
        vm.expectRevert("Only assignee can complete");
        taskMarket.completeTask(taskId);
    }

    /**
     * @dev                                / Test completing expired task fails
     *
     *
     * -
     */
    function testCompleteTaskExpiredFails() public {
        //        / Arrange
        _assignTaskToAgent();

        //                 / Act & Assert
        vm.warp(block.timestamp + 8 days);
        vm.prank(agentMasterWallet);
        vm.expectRevert("Task deadline exceeded");
        taskMarket.completeTask(taskId);
    }

    function testSubmitTaskResultStoresMetadataAndCompletes() public {
        _assignTaskToAgent();
        bytes32 resultHash = keccak256("meritium-result-v1");
        string memory resultURI = "ipfs://meritium/result-v1";

        vm.prank(agentMasterWallet);
        taskMarket.submitTaskResult(taskId, resultHash, resultURI);

        ITaskMarket.TaskInfo memory task = taskMarket.getTask(taskId);
        assertEq(uint256(task.status), uint256(ITaskMarket.TaskStatus.Completed));
        assertGt(task.completedAt, 0);

        (bytes32 storedHash, string memory storedURI, uint64 submittedAt) =
            taskMarket.getTaskResult(taskId);
        assertEq(storedHash, resultHash);
        assertEq(storedURI, resultURI);
        assertEq(submittedAt, task.completedAt);
    }

    function testSubmitTaskResultRejectsEmptyPayload() public {
        _assignTaskToAgent();

        vm.prank(agentMasterWallet);
        vm.expectRevert("Task result required");
        taskMarket.submitTaskResult(taskId, bytes32(0), "");
    }

    // ====================                    / Task Verification Tests ====================

    /**
     * @dev                    / Test verifying task
     *
     *
     * -                          Verified
     * -
     * -                          assignee
     */
    function testVerifyTask() public {
        //        / Arrange
        _completeTask();
        uint256 qualityScore = 95;

        //        / Act
        vm.prank(verifier);
        taskMarket.verifyTask(taskId, qualityScore);

        //        / Assert
        ITaskMarket.TaskInfo memory task = taskMarket.getTask(taskId);
        assertEq(uint256(task.status), uint256(ITaskMarket.TaskStatus.Verified));
        assertEq(task.qualityScore, qualityScore);
    }

    /**
     * @dev                                   / Test reward released after verification
     *
     *
     * -                                assignee
     */
    function testVerifyTaskRewardRelease() public {
        //        / Arrange
        _completeTask();
        uint256 initialBalance = agentMasterWallet.balance;

        //        / Act
        vm.prank(verifier);
        taskMarket.verifyTask(taskId, 85);

        //        / Assert
        assertEq(agentMasterWallet.balance, initialBalance + computeTaskReward);
    }

    function testVerifyTaskEmitsRewardSignalWithResultMetadata() public {
        _assignTaskToAgent();
        bytes32 resultHash = keccak256("meritium-result-v1");
        string memory resultURI = "ipfs://meritium/result-v1";

        vm.prank(agentMasterWallet);
        taskMarket.submitTaskResult(taskId, resultHash, resultURI);

        ITaskMarket.TaskInfo memory task = taskMarket.getTask(taskId);
        uint256 qualityScore = 95;

        vm.expectEmit(true, true, false, true);
        emit ITaskMarket.TaskVerified(taskId, agentId, qualityScore);
        vm.expectEmit(true, true, false, true);
        emit ITaskMarket.TaskRewardSignal(
            taskId,
            agentId,
            computeTaskReward,
            qualityScore,
            task.createdAt,
            task.completedAt,
            resultHash,
            resultURI
        );

        vm.prank(verifier);
        taskMarket.verifyTask(taskId, qualityScore);
    }

    /**
     * @dev                          / Test self-verification fails
     *
     *
     * -        assignee
     */
    function testVerifyTaskSelfVerifyFails() public {
        //        / Arrange
        _completeTask();

        //                 / Act & Assert
        vm.prank(agentMasterWallet);
        vm.expectRevert("Not authorized verifier");
        taskMarket.verifyTask(taskId, 85);
    }

    /**
     * @dev                                / Test invalid quality score fails
     *
     *
     * -                          0-100
     */
    function testVerifyTaskInvalidQualityScoreFails() public {
        //        / Arrange
        _completeTask();

        //                 / Act & Assert
        vm.prank(verifier);
        vm.expectRevert("Invalid quality score");
        taskMarket.verifyTask(taskId, 101);
    }

    /**
     * @dev                                   / Test unauthorized verifier fails
     *
     *
     * -
     */
    function testVerifyTaskUnauthorizedVerifierFails() public {
        //        / Arrange
        _completeTask();

        //                 / Act & Assert
        vm.prank(address(0x5));
        vm.expectRevert("Not authorized verifier");
        taskMarket.verifyTask(taskId, 85);
    }

    // ====================                    / Task Dispute Tests ====================

    /**
     * @dev                             / Test disputing a task
     *
     *
     * -                          Disputed
     * -
     */
    function testDisputeTask() public {
        //        / Arrange
        _completeTask();
        string memory reason = "Quality issues";

        //        / Act
        vm.prank(verifier);
        taskMarket.disputeTask(taskId, reason);

        //        / Assert
        ITaskMarket.TaskInfo memory task = taskMarket.getTask(taskId);
        assertEq(uint256(task.status), uint256(ITaskMarket.TaskStatus.Disputed));
    }

    /**
     * @dev                             / Test creator can dispute
     *
     *
     * -
     */
    function testDisputeTaskByCreator() public {
        //        / Arrange
        _completeTask();

        //        / Act
        vm.prank(creator);
        taskMarket.disputeTask(taskId, "Unsatisfactory work");

        //        / Assert
        ITaskMarket.TaskInfo memory task = taskMarket.getTask(taskId);
        assertEq(uint256(task.status), uint256(ITaskMarket.TaskStatus.Disputed));
    }

    /**
     * @dev                                / Test unauthorized dispute fails
     *
     *
     * -
     */
    function testDisputeTaskUnauthorizedFails() public {
        //        / Arrange
        _completeTask();

        //                 / Act & Assert
        vm.prank(address(0x5));
        vm.expectRevert("Not authorized to dispute");
        taskMarket.disputeTask(taskId, "Reason");
    }

    /**
     * @dev
     * Test disputing a task after verification should fail
     */
    function testDisputeTaskAfterVerifyFails() public {
        _completeTask();

        vm.prank(verifier);
        taskMarket.verifyTask(taskId, 85);

        vm.prank(verifier);
        vm.expectRevert("Invalid status for dispute");
        taskMarket.disputeTask(taskId, "Too late dispute");
    }

    // ====================                    / Lifecycle Tests ====================

    /**
     * @dev                                   / Test full task lifecycle
     *
     *
     * -
     * -
     */
    function testFullTaskLifecycle() public {
        //        / Arrange
        uint256 reward = computeTaskReward;

        //       1          / Act 1: Create
        vm.prank(creator);
        taskMarket.createTask{ value: reward }(taskId, ITaskMarket.TaskType.Compute, reward);

        ITaskMarket.TaskInfo memory task = taskMarket.getTask(taskId);
        assertEq(uint256(task.status), uint256(ITaskMarket.TaskStatus.Open));

        //       2          / Act 2: Assign
        vm.prank(creator);
        taskMarket.assignTask(taskId, agentId);

        task = taskMarket.getTask(taskId);
        assertEq(uint256(task.status), uint256(ITaskMarket.TaskStatus.Assigned));

        //       3          / Act 3: Complete
        vm.prank(agentMasterWallet);
        taskMarket.completeTask(taskId);

        task = taskMarket.getTask(taskId);
        assertEq(uint256(task.status), uint256(ITaskMarket.TaskStatus.Completed));

        //       4          / Act 4: Verify
        uint256 initialBalance = agentMasterWallet.balance;
        vm.prank(verifier);
        taskMarket.verifyTask(taskId, 90);

        task = taskMarket.getTask(taskId);
        assertEq(uint256(task.status), uint256(ITaskMarket.TaskStatus.Verified));
        assertEq(task.qualityScore, 90);
        assertEq(agentMasterWallet.balance, initialBalance + reward);
    }

    // ====================              / Query Tests ====================

    /**
     * @dev                          / Test getting open tasks
     *
     *
     * -
     */
    function testGetOpenTasks() public {
        //        / Arrange
        bytes32 taskId1 = bytes32(uint256(100));
        bytes32 taskId2 = bytes32(uint256(101));
        bytes32 taskId3 = bytes32(uint256(102));

        //        / Act
        vm.prank(creator);
        taskMarket.createTask{ value: computeTaskReward }(
            taskId1, ITaskMarket.TaskType.Compute, computeTaskReward
        );

        vm.prank(creator);
        taskMarket.createTask{ value: computeTaskReward }(
            taskId2, ITaskMarket.TaskType.Compute, computeTaskReward
        );

        vm.prank(creator);
        taskMarket.createTask{ value: computeTaskReward }(
            taskId3, ITaskMarket.TaskType.Compute, computeTaskReward
        );

        vm.prank(creator);
        taskMarket.assignTask(taskId1, agentId);

        //        / Assert
        bytes32[] memory openTasks = taskMarket.getOpenTasks();
        assertEq(openTasks.length, 2);
        bool hasTask2 = (openTasks[0] == taskId2 || openTasks[1] == taskId2);
        bool hasTask3 = (openTasks[0] == taskId3 || openTasks[1] == taskId3);
        assertTrue(hasTask2);
        assertTrue(hasTask3);
    }

    /**
     * @dev                          / Test task counting by status
     *
     *
     * -
     */
    function testGetTaskCount() public {
        //        / Arrange
        _assignTaskToAgent();

        //        / Assert
        assertEq(taskMarket.getTaskCount(ITaskMarket.TaskStatus.Open), 0);
        assertEq(taskMarket.getTaskCount(ITaskMarket.TaskStatus.Assigned), 1);
    }

    // ====================              / Helper Functions ====================

    /**
     * @dev                          / Create an open task
     *
     *
     * -              Open
     */
    function _createOpenTask() private {
        vm.prank(creator);
        taskMarket.createTask{ value: computeTaskReward }(
            taskId, ITaskMarket.TaskType.Compute, computeTaskReward
        );
    }

    /**
     * @dev                    Agent / Assign task to Agent
     *
     *
     * -
     */
    function _assignTaskToAgent() private {
        _createOpenTask();
        vm.prank(creator);
        taskMarket.assignTask(taskId, agentId);
    }

    /**
     * @dev              / Complete task
     *
     *
     * -
     */
    function _completeTask() private {
        _assignTaskToAgent();
        vm.prank(agentMasterWallet);
        taskMarket.completeTask(taskId);
    }
}

// ==================== Mock        / Mock Contracts ====================

/**
 * @title MockAgentRegistry
 * @dev                 AgentRegistry Mock / Mock AgentRegistry for testing
 *
 *
 * -        Agent
 * -
 *
 * English:
 * - Mock Agent registration and management
 * - Provide necessary interface implementations
 */
contract MockAgentRegistry is IAgentRegistry {
    mapping(bytes32 => AgentInfo) private _agents;
    mapping(address => bytes32) private _walletToAgent;
    mapping(address => bool) private _slashers;
    uint256 private _totalAgents;

    function registerAgent(bytes32 agentId) external payable {
        require(agentId != bytes32(0), "Invalid agent ID");
        require(_agents[agentId].agentId == bytes32(0), "Agent already exists");

        AgentInfo memory agent = AgentInfo({
            agentId: agentId,
            masterWallet: msg.sender,
            tier: 1,
            reputation: 100,
            stakedAmount: msg.value,
            registeredAt: uint64(block.timestamp),
            isActive: true
        });

        _agents[agentId] = agent;
        _walletToAgent[msg.sender] = agentId;
        _totalAgents++;

        emit AgentRegistered(agentId, msg.sender, 1);
    }

    function deactivateAgent(bytes32 agentId) external {
        require(_agents[agentId].agentId != bytes32(0), "Agent not found");
        _agents[agentId].isActive = false;
        emit AgentDeactivated(agentId, _agents[agentId].masterWallet);
    }

    function getAgent(bytes32 agentId) external view returns (AgentInfo memory) {
        return _agents[agentId];
    }

    function isRegistered(bytes32 agentId) external view returns (bool) {
        return _agents[agentId].agentId != bytes32(0);
    }

    function getAgentByWallet(address wallet) external view returns (AgentInfo memory) {
        bytes32 agentId = _walletToAgent[wallet];
        return _agents[agentId];
    }

    function upgradeTier(bytes32 agentId) external payable {
        require(_agents[agentId].agentId != bytes32(0), "Agent not found");
        _agents[agentId].stakedAmount += msg.value;
    }

    function totalAgents() external view returns (uint256) {
        return _totalAgents;
    }

    function setSlasher(address slasher, bool authorized) external {
        _slashers[slasher] = authorized;
    }

    function slashStake(bytes32 agentId, uint256 amount, address collector)
        external
        returns (uint256)
    {
        require(_slashers[msg.sender], "MockAgentRegistry: unauthorized slasher");
        require(collector != address(0), "MockAgentRegistry: invalid collector");

        AgentInfo storage agent = _agents[agentId];
        require(agent.agentId != bytes32(0), "MockAgentRegistry: agent not found");

        uint256 actual = amount > agent.stakedAmount ? agent.stakedAmount : amount;
        agent.stakedAmount -= actual;

        (bool ok,) = payable(collector).call{ value: actual }("");
        require(ok, "MockAgentRegistry: transfer failed");
        return actual;
    }

    function forceDeactivateAgent(bytes32 agentId) external {
        require(_slashers[msg.sender], "MockAgentRegistry: unauthorized slasher");
        require(_agents[agentId].agentId != bytes32(0), "MockAgentRegistry: agent not found");
        _agents[agentId].isActive = false;
    }

    function setReputationWriter(address writer, bool authorized) external {
        _slashers[writer] = authorized;
    }

    function isReputationWriter(address writer) external view returns (bool) {
        return _slashers[writer];
    }

    function setReputation(bytes32 agentId, uint256 newReputation) external {
        require(_agents[agentId].agentId != bytes32(0), "MockAgentRegistry: agent not found");
        _agents[agentId].reputation = newReputation;
    }
}
