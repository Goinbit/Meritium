// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import { Test } from "forge-std/Test.sol";
import { AgentRegistry } from "../../src/AgentRegistry.sol";
import { TaskMarket } from "../../src/TaskMarket.sol";
import { ReputationOracle } from "../../src/ReputationOracle.sol";
import { SlashManager } from "../../src/SlashManager.sol";
import { AgentDAO } from "../../src/AgentDAO.sol";
import { ITaskMarket } from "../../src/interfaces/ITaskMarket.sol";
import { ISlashManager } from "../../src/interfaces/ISlashManager.sol";

contract CoreSmokeTest is Test {
    AgentRegistry private registry;
    TaskMarket private taskMarket;
    ReputationOracle private oracle;
    SlashManager private slashManager;
    AgentDAO private dao;

    address private creator;
    address private verifier;
    address private agentWallet;
    bytes32 private agentId;
    bytes32 private taskId;

    function setUp() public {
        creator = makeAddr("smoke-creator");
        verifier = makeAddr("smoke-verifier");
        agentWallet = makeAddr("smoke-agent");
        vm.deal(creator, 20_000 ether);
        vm.deal(agentWallet, 20_000 ether);

        agentId = keccak256("smoke-agent-id");
        taskId = keccak256("smoke-task-id");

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

    function test_smoke_task_flow() public {
        vm.prank(agentWallet);
        registry.registerAgent{ value: 6000 ether }(agentId);

        vm.prank(creator);
        taskMarket.createTask{ value: 200 ether }(taskId, ITaskMarket.TaskType.Compute, 200 ether);

        vm.prank(creator);
        taskMarket.assignTask(taskId, agentId);

        vm.prank(agentWallet);
        taskMarket.completeTask(taskId);

        vm.prank(verifier);
        taskMarket.verifyTask(taskId, 88);

        assertEq(uint8(taskMarket.getTask(taskId).status), uint8(ITaskMarket.TaskStatus.Verified));
    }

    function test_smoke_slash_and_dao_flow() public {
        address voter = makeAddr("smoke-voter");
        bytes32 voterId = keccak256("smoke-voter-id");
        vm.deal(voter, 5000 ether);

        vm.prank(agentWallet);
        registry.registerAgent{ value: 6000 ether }(agentId);
        vm.prank(voter);
        registry.registerAgent{ value: 500 ether }(voterId);

        uint256 beforeStake = registry.getAgent(agentId).stakedAmount;
        slashManager.slash(agentId, ISlashManager.SlashLevel.MINOR, "smoke");
        uint256 afterStake = registry.getAgent(agentId).stakedAmount;
        assertLt(afterStake, beforeStake);

        vm.prank(agentWallet);
        uint256 proposalId = dao.propose(agentId, "smoke-proposal", "smoke");

        vm.roll(block.number + 1);
        vm.prank(agentWallet);
        dao.vote(agentId, proposalId, true);
        vm.prank(voter);
        dao.vote(voterId, proposalId, true);

        assertTrue(dao.hasVoted(agentId, proposalId));
    }
}
