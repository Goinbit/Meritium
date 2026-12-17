// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import { Test } from "forge-std/Test.sol";
import { AgentRegistry } from "../src/AgentRegistry.sol";
import { TaskMarket } from "../src/TaskMarket.sol";
import { ReputationOracle } from "../src/ReputationOracle.sol";
import { SlashManager } from "../src/SlashManager.sol";
import { AgentDAO } from "../src/AgentDAO.sol";
import { ITaskMarket } from "../src/interfaces/ITaskMarket.sol";
import { ISlashManager } from "../src/interfaces/ISlashManager.sol";

contract GasReportTest is Test {
    AgentRegistry private registry;
    TaskMarket private taskMarket;
    ReputationOracle private oracle;
    SlashManager private slashManager;
    AgentDAO private dao;

    address private agentWallet;
    address private creator;
    address private verifier;

    bytes32 private agentId;
    bytes32 private taskId;

    function setUp() public {
        agentWallet = makeAddr("agent-wallet");
        creator = makeAddr("task-creator");
        verifier = makeAddr("task-verifier");

        vm.deal(agentWallet, 10_000 ether);
        vm.deal(creator, 10_000 ether);

        agentId = keccak256("gas-agent-1");
        taskId = keccak256("gas-task-1");

        registry = new AgentRegistry();
        oracle = new ReputationOracle(address(registry));
        taskMarket = new TaskMarket(address(registry));
        slashManager = new SlashManager(address(registry), address(oracle));
        dao = new AgentDAO(address(registry), address(oracle));

        taskMarket.setVerifier(verifier);
        oracle.addAuthorizedCaller(address(taskMarket));
        oracle.addAuthorizedCaller(address(slashManager));
        registry.setSlasher(address(slashManager), true);
        registry.setReputationWriter(address(oracle), true);
    }

    function _registerTier3Agent() private {
        vm.prank(agentWallet);
        registry.registerAgent{ value: 5000 ether }(agentId);
    }

    function _openAssignedCompletedTask() private {
        vm.prank(creator);
        taskMarket.createTask{ value: 200 ether }(taskId, ITaskMarket.TaskType.Compute, 200 ether);

        vm.prank(creator);
        taskMarket.assignTask(taskId, agentId);

        vm.prank(agentWallet);
        taskMarket.completeTask(taskId);
    }

    function test_gas_registerAgent_tier3() public {
        _registerTier3Agent();
    }

    function test_gas_createTask_compute() public {
        vm.prank(creator);
        taskMarket.createTask{ value: 200 ether }(taskId, ITaskMarket.TaskType.Compute, 200 ether);
    }

    function test_gas_assignTask() public {
        _registerTier3Agent();
        vm.prank(creator);
        taskMarket.createTask{ value: 200 ether }(taskId, ITaskMarket.TaskType.Compute, 200 ether);

        vm.prank(creator);
        taskMarket.assignTask(taskId, agentId);
    }

    function test_gas_completeTask() public {
        _registerTier3Agent();
        _openAssignedCompletedTask();
    }

    function test_gas_verifyTask() public {
        _registerTier3Agent();
        _openAssignedCompletedTask();

        vm.prank(verifier);
        taskMarket.verifyTask(taskId, 90);
    }

    function test_gas_slash_minor() public {
        _registerTier3Agent();
        slashManager.slash(agentId, ISlashManager.SlashLevel.MINOR, "gas-report");
    }

    function test_gas_createProposal() public {
        _registerTier3Agent();
        vm.prank(agentWallet);
        dao.propose(agentId, "gas proposal", "gas report");
    }

    function test_gas_voteProposal() public {
        _registerTier3Agent();
        vm.prank(agentWallet);
        uint256 proposalId = dao.propose(agentId, "gas proposal", "gas report");

        vm.roll(block.number + 1);
        vm.prank(agentWallet);
        dao.vote(agentId, proposalId, true);
    }
}
