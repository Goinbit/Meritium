// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import { Test } from "forge-std/Test.sol";
import { AgentRegistry } from "../../src/AgentRegistry.sol";
import { TaskMarket } from "../../src/TaskMarket.sol";
import { ReputationOracle } from "../../src/ReputationOracle.sol";
import { SlashManager } from "../../src/SlashManager.sol";
import { AgentDAO } from "../../src/AgentDAO.sol";
import { SubWalletFactory } from "../../src/SubWalletFactory.sol";
import { MTCToken } from "../../src/MTCToken.sol";
import { ITaskMarket } from "../../src/interfaces/ITaskMarket.sol";
import { IAgentDAO } from "../../src/interfaces/IAgentDAO.sol";
import { ISlashManager } from "../../src/interfaces/ISlashManager.sol";

contract E2ERegression is Test {
    AgentRegistry private registry;
    TaskMarket private taskMarket;
    ReputationOracle private oracle;
    SlashManager private slashManager;
    AgentDAO private dao;
    SubWalletFactory private subWalletFactory;
    MTCToken private mtcToken;

    address private creator;
    address private verifier;
    address private agent1;
    address private agent2;
    bytes32 private agentId1;
    bytes32 private agentId2;
    bytes32 private taskId1;

    function setUp() public {
        creator = makeAddr("e2e-creator");
        verifier = makeAddr("e2e-verifier");
        agent1 = makeAddr("e2e-agent1");
        agent2 = makeAddr("e2e-agent2");
        vm.deal(creator, 50_000 ether);
        vm.deal(agent1, 50_000 ether);
        vm.deal(agent2, 50_000 ether);

        agentId1 = keccak256("e2e-agent-id-1");
        agentId2 = keccak256("e2e-agent-id-2");
        taskId1 = keccak256("e2e-task-id-1");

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

    function test_regression_agent_task_reputation_dao_flow() public {
        vm.prank(agent1);
        registry.registerAgent{ value: 6000 ether }(agentId1);
        vm.prank(agent2);
        registry.registerAgent{ value: 500 ether }(agentId2);

        vm.prank(creator);
        taskMarket.createTask{ value: 300 ether }(taskId1, ITaskMarket.TaskType.Compute, 300 ether);
        vm.prank(creator);
        taskMarket.assignTask(taskId1, agentId1);
        vm.prank(agent1);
        taskMarket.completeTask(taskId1);
        vm.prank(verifier);
        taskMarket.verifyTask(taskId1, 92);

        assertEq(uint8(taskMarket.getTask(taskId1).status), uint8(ITaskMarket.TaskStatus.Verified));

        vm.prank(agent1);
        uint256 proposalId = dao.propose(agentId1, "e2e-proposal", "desc");
        vm.roll(block.number + 1);

        vm.prank(agent1);
        dao.vote(agentId1, proposalId, true);
        vm.prank(agent2);
        dao.vote(agentId2, proposalId, true);

        IAgentDAO.Proposal memory proposal = dao.getProposal(proposalId);
        assertGt(proposal.forVotes, 0);
        assertTrue(dao.hasVoted(agentId1, proposalId));
    }

    function test_regression_slash_and_subwallet_flow() public {
        vm.prank(agent1);
        registry.registerAgent{ value: 6000 ether }(agentId1);

        uint256 beforeStake = registry.getAgent(agentId1).stakedAmount;
        slashManager.slash(agentId1, ISlashManager.SlashLevel.MINOR, "e2e-slash");
        uint256 afterStake = registry.getAgent(agentId1).stakedAmount;
        assertLt(afterStake, beforeStake);

        address subWallet = subWalletFactory.createSubWallet(agent1, creator);
        assertTrue(subWallet != address(0));
        assertEq(subWalletFactory.getSubWallet(agent1), subWallet);
    }

    function test_regression_token_deploy_sanity() public view {
        assertTrue(address(mtcToken) != address(0));
        assertEq(mtcToken.totalMinted(), 0);
    }
}
