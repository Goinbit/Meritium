// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import { Test } from "forge-std/Test.sol";
import { AgentRegistry } from "../src/AgentRegistry.sol";
import { TaskMarket } from "../src/TaskMarket.sol";
import { ReputationOracle } from "../src/ReputationOracle.sol";
import { SlashManager } from "../src/SlashManager.sol";
import { AgentDAO } from "../src/AgentDAO.sol";
import { SubWalletFactory } from "../src/SubWalletFactory.sol";
import { MTCToken } from "../src/MTCToken.sol";
import { ITaskMarket } from "../src/interfaces/ITaskMarket.sol";
import { IAgentRegistry } from "../src/interfaces/IAgentRegistry.sol";
import { ISlashManager } from "../src/interfaces/ISlashManager.sol";
import { IAgentDAO } from "../src/interfaces/IAgentDAO.sol";

contract MeritiumIntegrationTest is Test {
    AgentRegistry private registry;
    TaskMarket private taskMarket;
    ReputationOracle private oracle;
    SlashManager private slashManager;
    AgentDAO private dao;
    SubWalletFactory private subWalletFactory;
    MTCToken private mtcToken;

    address private agent1Wallet;
    address private agent2Wallet;
    address private creator;
    address private verifier;

    bytes32 private agent1Id;
    bytes32 private agent2Id;
    bytes32 private taskId;

    function setUp() public {
        agent1Wallet = makeAddr("integration-agent-1");
        agent2Wallet = makeAddr("integration-agent-2");
        creator = makeAddr("integration-creator");
        verifier = makeAddr("integration-verifier");

        vm.deal(agent1Wallet, 20_000 ether);
        vm.deal(agent2Wallet, 20_000 ether);
        vm.deal(creator, 20_000 ether);

        agent1Id = keccak256("integration-agent-id-1");
        agent2Id = keccak256("integration-agent-id-2");
        taskId = keccak256("integration-task-id-1");

        registry = new AgentRegistry();
        oracle = new ReputationOracle(address(registry));
        taskMarket = new TaskMarket(address(registry));
        slashManager = new SlashManager(address(registry), address(oracle));
        dao = new AgentDAO(address(registry), address(oracle));
        subWalletFactory = new SubWalletFactory();
        mtcToken = new MTCToken(address(registry));

        taskMarket.setVerifier(verifier);
        oracle.addAuthorizedCaller(address(taskMarket));
        oracle.addAuthorizedCaller(address(slashManager));
        registry.setSlasher(address(slashManager), true);
        registry.setReputationWriter(address(oracle), true);
    }

    function test_integration_taskLifecycle() public {
        vm.prank(agent1Wallet);
        registry.registerAgent{ value: 5000 ether }(agent1Id);

        vm.prank(creator);
        taskMarket.createTask{ value: 200 ether }(taskId, ITaskMarket.TaskType.Compute, 200 ether);

        vm.prank(creator);
        taskMarket.assignTask(taskId, agent1Id);

        vm.prank(agent1Wallet);
        taskMarket.completeTask(taskId);

        vm.prank(verifier);
        taskMarket.verifyTask(taskId, 90);

        ITaskMarket.TaskInfo memory task = taskMarket.getTask(taskId);
        assertEq(uint8(task.status), uint8(ITaskMarket.TaskStatus.Verified));
        assertEq(task.qualityScore, 90);
        assertEq(task.assignee, agent1Id);
    }

    function test_integration_slashFlow() public {
        vm.prank(agent1Wallet);
        registry.registerAgent{ value: 5000 ether }(agent1Id);

        IAgentRegistry.AgentInfo memory beforeInfo = registry.getAgent(agent1Id);
        slashManager.slash(agent1Id, ISlashManager.SlashLevel.MINOR, "integration-slash");
        IAgentRegistry.AgentInfo memory afterInfo = registry.getAgent(agent1Id);

        assertLt(afterInfo.stakedAmount, beforeInfo.stakedAmount);
        assertTrue(afterInfo.isActive);
    }

    function test_integration_daoFlow() public {
        vm.prank(agent1Wallet);
        registry.registerAgent{ value: 5000 ether }(agent1Id);

        vm.prank(agent2Wallet);
        registry.registerAgent{ value: 500 ether }(agent2Id);

        vm.prank(agent1Wallet);
        uint256 proposalId =
            dao.propose(agent1Id, "integration-proposal", "integration-description");

        vm.roll(block.number + 1);

        vm.prank(agent1Wallet);
        dao.vote(agent1Id, proposalId, true);

        vm.prank(agent2Wallet);
        dao.vote(agent2Id, proposalId, true);

        IAgentDAO.Proposal memory proposal = dao.getProposal(proposalId);
        assertGt(proposal.forVotes, 0);
        assertEq(proposal.againstVotes, 0);
        assertTrue(dao.hasVoted(agent1Id, proposalId));
    }

    function test_integration_subWalletFactoryFlow() public {
        address subWallet = subWalletFactory.createSubWallet(agent1Wallet, creator);
        assertTrue(subWallet != address(0));
        assertEq(subWalletFactory.getSubWallet(agent1Wallet), subWallet);
        assertEq(subWalletFactory.getSubWalletCount(), 1);
    }

    function test_integration_mtcTokenDeployment() public view {
        assertTrue(address(mtcToken) != address(0));
        assertEq(mtcToken.totalMinted(), 0);
    }
}
