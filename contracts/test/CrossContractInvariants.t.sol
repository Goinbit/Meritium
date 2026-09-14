// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";
import {AgentRegistry} from "../src/AgentRegistry.sol";
import {TaskMarket} from "../src/TaskMarket.sol";
import {ReputationOracle} from "../src/ReputationOracle.sol";
import {SlashManager} from "../src/SlashManager.sol";
import {IAgentRegistry} from "../src/interfaces/IAgentRegistry.sol";
import {ITaskMarket} from "../src/interfaces/ITaskMarket.sol";
import {ISlashManager} from "../src/interfaces/ISlashManager.sol";

contract CrossContractInvariantHandler is Test {
    AgentRegistry public registry;
    TaskMarket public taskMarket;
    ReputationOracle public reputationOracle;
    SlashManager public slashManager;

    bytes32[] internal _agentIds;
    address[] internal _agentWallets;
    address[] internal _creators;

    bytes32[] internal _taskIds;
    uint256 internal _nonce;

    uint256 public totalDeposited;
    uint256 public totalReleased;
    bool public duplicateScoreSucceeded;

    constructor(
        AgentRegistry _registry,
        TaskMarket _taskMarket,
        ReputationOracle _reputationOracle,
        SlashManager _slashManager,
        bytes32[] memory agentIds_,
        address[] memory agentWallets_,
        address[] memory creators_
    ) {
        registry = _registry;
        taskMarket = _taskMarket;
        reputationOracle = _reputationOracle;
        slashManager = _slashManager;
        _agentIds = agentIds_;
        _agentWallets = agentWallets_;
        _creators = creators_;
    }

    function createTask(uint256 seed, uint8 taskTypeSeed, uint256 rewardSeed) external {
        if (_taskIds.length >= 64) return;

        ITaskMarket.TaskType taskType = ITaskMarket.TaskType(taskTypeSeed % 5);
        uint256 reward = _rewardFor(taskType, rewardSeed);
        address creator = _creators[seed % _creators.length];
        bytes32 taskId = keccak256(abi.encodePacked("task", seed, _nonce++));

        vm.prank(creator);
        try taskMarket.createTask{value: reward}(taskId, taskType, reward) {
            _taskIds.push(taskId);
            totalDeposited += reward;
        } catch {}
    }

    function assignTask(uint256 taskSeed, uint256 agentSeed) external {
        if (_taskIds.length == 0) return;
        bytes32 taskId = _taskIds[taskSeed % _taskIds.length];
        bytes32 agentId = _agentIds[agentSeed % _agentIds.length];

        try taskMarket.getTask(taskId) returns (ITaskMarket.TaskInfo memory task) {
            if (task.status != ITaskMarket.TaskStatus.Open) return;
            vm.prank(task.creator);
            try taskMarket.assignTask(taskId, agentId) {} catch {}
        } catch {}
    }

    function completeTask(uint256 taskSeed) external {
        if (_taskIds.length == 0) return;
        bytes32 taskId = _taskIds[taskSeed % _taskIds.length];

        try taskMarket.getTask(taskId) returns (ITaskMarket.TaskInfo memory task) {
            if (task.status != ITaskMarket.TaskStatus.Assigned) return;
            IAgentRegistry.AgentInfo memory info = registry.getAgent(task.assignee);
            vm.prank(info.masterWallet);
            try taskMarket.completeTask(taskId) {} catch {}
        } catch {}
    }

    function verifyAndScoreTask(
        uint256 taskSeed,
        uint8 qualitySeed,
        uint256 completionSeed,
        uint256 expectedSeed
    ) external {
        if (_taskIds.length == 0) return;
        bytes32 taskId = _taskIds[taskSeed % _taskIds.length];

        try taskMarket.getTask(taskId) returns (ITaskMarket.TaskInfo memory task) {
            if (task.status != ITaskMarket.TaskStatus.Completed) return;

            uint256 quality = uint256(qualitySeed) % 101;
            uint256 completion = (completionSeed % 200) + 1;
            uint256 expected = (expectedSeed % 200) + 1;

            vm.prank(address(this));
            try taskMarket.verifyTask(taskId, quality) {
                totalReleased += task.baseReward;
            } catch {
                return;
            }

            if (!reputationOracle.isTaskProcessed(taskId)) {
                try reputationOracle.calculatePoAWScore(
                    task.assignee,
                    taskId,
                    task.baseReward,
                    quality,
                    completion,
                    expected
                ) {} catch {}
            }

            if (reputationOracle.isTaskProcessed(taskId)) {
                try reputationOracle.calculatePoAWScore(
                    task.assignee,
                    taskId,
                    task.baseReward,
                    quality,
                    completion,
                    expected
                ) {
                    duplicateScoreSucceeded = true;
                } catch {}
            }
        } catch {}
    }

    function disputeTask(uint256 taskSeed) external {
        if (_taskIds.length == 0) return;
        bytes32 taskId = _taskIds[taskSeed % _taskIds.length];

        try taskMarket.getTask(taskId) returns (ITaskMarket.TaskInfo memory task) {
            if (task.status != ITaskMarket.TaskStatus.Completed) return;
            vm.prank(task.creator);
            try taskMarket.disputeTask(taskId, "invariant_dispute") {} catch {}
        } catch {}
    }

    function slashAgent(uint256 agentSeed, uint8 levelSeed) external {
        bytes32 agentId = _agentIds[agentSeed % _agentIds.length];
        ISlashManager.SlashLevel level = ISlashManager.SlashLevel(levelSeed % 4);
        try slashManager.slash(agentId, level, "invariant_slash") {} catch {}
    }

    function _rewardFor(ITaskMarket.TaskType taskType, uint256 rewardSeed) internal view returns (uint256) {
        if (taskType == ITaskMarket.TaskType.Data) return taskMarket.DATA_TASK_REWARD();
        if (taskType == ITaskMarket.TaskType.Verification) return taskMarket.VERIFICATION_TASK_REWARD();
        if (taskType == ITaskMarket.TaskType.Coordination) return taskMarket.COORDINATION_TASK_REWARD();
        return ((rewardSeed % 100) + 1) * 1 ether;
    }
}

contract CrossContractInvariantsTest is StdInvariant, Test {
    AgentRegistry internal registry;
    TaskMarket internal taskMarket;
    ReputationOracle internal reputationOracle;
    SlashManager internal slashManager;
    CrossContractInvariantHandler internal handler;

    bytes32 internal agentId1;
    bytes32 internal agentId2;
    bytes32 internal agentId3;

    address internal agentWallet1 = address(0x101);
    address internal agentWallet2 = address(0x102);
    address internal agentWallet3 = address(0x103);
    address internal creator1 = address(0x201);
    address internal creator2 = address(0x202);

    function setUp() public {
        registry = new AgentRegistry();
        taskMarket = new TaskMarket(address(registry));
        reputationOracle = new ReputationOracle(address(registry));
        slashManager = new SlashManager(address(registry), address(reputationOracle));

        agentId1 = keccak256("inv-agent-1");
        agentId2 = keccak256("inv-agent-2");
        agentId3 = keccak256("inv-agent-3");

        vm.deal(agentWallet1, 30_000 ether);
        vm.deal(agentWallet2, 30_000 ether);
        vm.deal(agentWallet3, 30_000 ether);
        vm.deal(creator1, 100_000 ether);
        vm.deal(creator2, 100_000 ether);

        vm.prank(agentWallet1);
        registry.registerAgent{value: 5000 ether}(agentId1);
        vm.prank(agentWallet2);
        registry.registerAgent{value: 5000 ether}(agentId2);
        vm.prank(agentWallet3);
        registry.registerAgent{value: 5000 ether}(agentId3);

        reputationOracle.addAuthorizedCaller(address(slashManager));
        agentRegistrySetups();

        bytes32[] memory agentIds = new bytes32[](3);
        agentIds[0] = agentId1;
        agentIds[1] = agentId2;
        agentIds[2] = agentId3;
        address[] memory wallets = new address[](3);
        wallets[0] = agentWallet1;
        wallets[1] = agentWallet2;
        wallets[2] = agentWallet3;
        address[] memory creators = new address[](2);
        creators[0] = creator1;
        creators[1] = creator2;

        handler = new CrossContractInvariantHandler(
            registry,
            taskMarket,
            reputationOracle,
            slashManager,
            agentIds,
            wallets,
            creators
        );

        taskMarket.setVerifier(address(handler));
        reputationOracle.addAuthorizedCaller(address(handler));
        slashManager.addSlasher(address(handler));

        targetContract(address(handler));
    }

    function agentRegistrySetups() internal {
        registry.setSlasher(address(slashManager), true);
    }

    function invariant_taskSettlementConservation() public view {
        assertEq(
            address(taskMarket).balance + handler.totalReleased(),
            handler.totalDeposited(),
            "TaskMarket collateral conservation violated"
        );
    }

    function invariant_slashPoolBackedByBalance() public view {
        assertGe(
            address(slashManager).balance,
            slashManager.getSlashPoolBalance(),
            "SlashManager pool exceeds real balance"
        );
    }

    function invariant_reputationTaskScoringIsIdempotent() public view {
        assertFalse(
            handler.duplicateScoreSucceeded(),
            "Duplicate task scoring succeeded unexpectedly"
        );
    }
}
