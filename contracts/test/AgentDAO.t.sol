// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {AgentDAO} from "../src/AgentDAO.sol";
import {AgentRegistry} from "../src/AgentRegistry.sol";
import {ReputationOracle} from "../src/ReputationOracle.sol";
import {IAgentDAO} from "../src/interfaces/IAgentDAO.sol";

/**
 * @title AgentDAO Test Suite
 * @dev AgentDAO                    / Comprehensive test suite for AgentDAO
 *
 *                
 * -                            
 * -                      
 * -             
 * - 72                      
 * -                   
 * -                   
 *
 * Test coverage:
 * - Quadratic voting power calculation
 * - Proposal creation and management
 * - Voting mechanism
 * - 72-hour timelock execution
 * - Quorum verification
 * - Error scenario handling
 */
contract AgentDAOTest is Test {
    // =========================================================================
    // Test State /             
    // =========================================================================

    AgentDAO public dao;
    AgentRegistry public registry;
    ReputationOracle public reputationOracle;

    //              / Test accounts
    address public owner;
    address public wallet1; // Tier 1 (500 MTC)
    address public wallet2; // Tier 2 (2000 MTC)
    address public wallet3; // Tier 3 (5000 MTC)
    address public wallet4; // Tier 4 (15000 MTC)

    // Agent IDs
    bytes32 public agentId1;
    bytes32 public agentId2;
    bytes32 public agentId3;
    bytes32 public agentId4;

    // =========================================================================
    // Setup /                
    // =========================================================================

    function setUp() public {
        //                 / Initialize addresses
        owner = address(this);
        wallet1 = address(0x1111);
        wallet2 = address(0x2222);
        wallet3 = address(0x3333);
        wallet4 = address(0x4444);

        //           Agent IDs / Initialize Agent IDs
        agentId1 = keccak256(abi.encodePacked("agent1"));
        agentId2 = keccak256(abi.encodePacked("agent2"));
        agentId3 = keccak256(abi.encodePacked("agent3"));
        agentId4 = keccak256(abi.encodePacked("agent4"));

        //              / Deploy contracts
        registry = new AgentRegistry();
        reputationOracle = new ReputationOracle(address(registry));
        dao = new AgentDAO(address(registry), address(reputationOracle));

        //                       ETH / Allocate ETH to test accounts
        vm.deal(wallet1, 20000 ether);
        vm.deal(wallet2, 20000 ether);
        vm.deal(wallet3, 20000 ether);
        vm.deal(wallet4, 20000 ether);

        //        Agent / Register agents
        _registerAgents();

        //                       / Set initial reputation
        _setReputation(agentId1, 500);
        _setReputation(agentId2, 600);
        _setReputation(agentId3, 800);
        _setReputation(agentId4, 1000);
    }

    // =========================================================================
    // Helper Functions /             
    // =========================================================================

    /**
     * @dev                    Agent / Register all test agents
     */
    function _registerAgents() private {
        // Tier 1: 500 MTC
        vm.prank(wallet1);
        registry.registerAgent{value: 500e18}(agentId1);

        // Tier 2: 2000 MTC
        vm.prank(wallet2);
        registry.registerAgent{value: 2000e18}(agentId2);

        // Tier 3: 5000 MTC
        vm.prank(wallet3);
        registry.registerAgent{value: 5000e18}(agentId3);

        // Tier 4: 15000 MTC
        vm.prank(wallet4);
        registry.registerAgent{value: 15000e18}(agentId4);
    }

    /**
     * @dev        Agent           / Set agent reputation
     */
    function _setReputation(bytes32 agentId, uint256 reputation) private {
        reputationOracle.updateReputation(agentId, reputation);
    }

    /**
     * @dev              / Advance blocks
     */
    function _advanceBlocks(uint256 blockCount) private {
        vm.roll(block.number + blockCount);
    }

    /**
     * @dev              / Advance time
     */
    function _advanceTime(uint256 timeInSeconds) private {
        vm.warp(block.timestamp + timeInSeconds);
    }

    // =========================================================================
    // Test: Voting Power Calculation /                         
    // =========================================================================

    /**
     * @dev        Tier 1             
     * Test Tier 1 voting power calculation
     *
     * Tier 1: 500 MTC, reputation 500
     * votingPower = sqrt(500)    (500 / 500) = 22.36    1.0     22
     */
    function testVotingPowerTier1() public view {
        uint256 votingPower = dao.getVotingPower(agentId1);

        // sqrt(500)     22.36,    1.0 = 22
        //                    / Allow rounding tolerance
        assertGt(votingPower, 20);
        assertLt(votingPower, 25);
    }

    /**
     * @dev        Tier 2             
     * Test Tier 2 voting power calculation
     *
     * Tier 2: 2000 MTC, reputation 600
     * votingPower = sqrt(2000)    (600 / 500) = 44.72    1.2     53.66
     */
    function testVotingPowerTier2() public view {
        uint256 votingPower = dao.getVotingPower(agentId2);

        // sqrt(2000)     44.72,    1.2 = 53.66
        assertGt(votingPower, 50);
        assertLt(votingPower, 56);
    }

    /**
     * @dev        Tier 3             
     * Test Tier 3 voting power calculation
     *
     * Tier 3: 5000 MTC, reputation 800
     * votingPower = sqrt(5000)    (800 / 500) = 70.71    1.6     113.14
     */
    function testVotingPowerTier3() public view {
        uint256 votingPower = dao.getVotingPower(agentId3);

        // sqrt(5000)     70.71,    1.6 = 113.14
        assertGt(votingPower, 110);
        assertLt(votingPower, 116);
    }

    /**
     * @dev        Tier 4             
     * Test Tier 4 voting power calculation
     *
     * Tier 4: 15000 MTC, reputation 1000
     * votingPower = sqrt(15000)    (1000 / 500) = 122.47    2.0     244.95
     */
    function testVotingPowerTier4() public view {
        uint256 votingPower = dao.getVotingPower(agentId4);

        // sqrt(15000)     122.47,    2.0 = 244.95
        assertGt(votingPower, 240);
        assertLt(votingPower, 250);
    }

    /**
     * @dev                 Agent                 0
     * Test inactive agent has zero voting power
     */
    function testVotingPowerInactiveAgent() public {
        //        Agent
        vm.prank(wallet3);
        registry.deactivateAgent(agentId3);

        uint256 votingPower = dao.getVotingPower(agentId3);
        assertEq(votingPower, 0);
    }

    // =========================================================================
    // Test: Proposal Creation /                   
    // =========================================================================

    /**
     * @dev        Tier 3 Agent                   
     * Test Tier 3 agent can successfully create proposal
     */
    function testProposeSuccessTier3() public {
        uint256 proposalId = _createProposal(agentId3, "Test Proposal", "Description");

        assertEq(proposalId, 0);
        IAgentDAO.Proposal memory proposal = dao.getProposal(proposalId);
        assertEq(proposal.proposerAgentId, agentId3);
        assertEq(uint8(proposal.status), uint8(IAgentDAO.ProposalStatus.Pending));
    }

    /**
     * @dev        Tier 4 Agent                   
     * Test Tier 4 agent can successfully create proposal
     */
    function testProposeSuccessTier4() public {
        uint256 proposalId = _createProposal(agentId4, "Test Proposal 2", "Description 2");

        assertEq(proposalId, 0);
        IAgentDAO.Proposal memory proposal = dao.getProposal(proposalId);
        assertEq(proposal.proposerAgentId, agentId4);
    }

    /**
     * @dev        Tier 2 Agent                   
     * Test Tier 2 agent cannot propose
     */
    function testProposeTier2Revert() public {
        vm.prank(wallet2);
        vm.expectRevert("Agent tier must be >= 3 to propose");
        dao.propose(agentId2, "Invalid Proposal", "Description");
    }

    /**
     * @dev        Tier 1 Agent                   
     * Test Tier 1 agent cannot propose
     */
    function testProposeTier1Revert() public {
        vm.prank(wallet1);
        vm.expectRevert("Agent tier must be >= 3 to propose");
        dao.propose(agentId1, "Invalid Proposal", "Description");
    }

    /**
     * @dev                 Agent                   
     * Test inactive agent cannot propose
     */
    function testProposeInactiveAgentRevert() public {
        vm.prank(wallet3);
        registry.deactivateAgent(agentId3);

        vm.prank(wallet3);
        vm.expectRevert("Agent is not active");
        dao.propose(agentId3, "Invalid Proposal", "Description");
    }

    // =========================================================================
    // Test: Voting Mechanism /                   
    // =========================================================================

    /**
     * @dev                   
     * Test voting for
     */
    function testVoteFor() public {
        uint256 proposalId = _createProposal(agentId3, "Test Proposal", "Description");
        _advanceBlocks(1); //        voting delay

        _vote(agentId4, proposalId, true);

        IAgentDAO.Proposal memory proposal = dao.getProposal(proposalId);
        assertGt(proposal.forVotes, 0);
        assertEq(proposal.againstVotes, 0);
    }

    /**
     * @dev                   
     * Test voting against
     */
    function testVoteAgainst() public {
        uint256 proposalId = _createProposal(agentId3, "Test Proposal", "Description");
        _advanceBlocks(1);

        _vote(agentId4, proposalId, false);

        IAgentDAO.Proposal memory proposal = dao.getProposal(proposalId);
        assertEq(proposal.forVotes, 0);
        assertGt(proposal.againstVotes, 0);
    }

    /**
     * @dev                            
     * Test duplicate voting is rejected
     */
    function testVoteDuplicateRevert() public {
        uint256 proposalId = _createProposal(agentId3, "Test Proposal", "Description");
        _advanceBlocks(1);

        _vote(agentId4, proposalId, true);

        vm.expectRevert("Agent has already voted");
        _vote(agentId4, proposalId, true);
    }

    /**
     * @dev                                           
     * Test voting before voting period starts is rejected
     */
    function testVoteBeforeVotingStartsRevert() public {
        uint256 proposalId = _createProposal(agentId3, "Test Proposal", "Description");
        //                 / Don't advance blocks

        vm.expectRevert("Voting has not started");
        _vote(agentId4, proposalId, true);
    }

    /**
     * @dev                                     
     * Test voting after voting period ends is rejected
     */
    function testVoteAfterVotingEndsRevert() public {
        uint256 proposalId = _createProposal(agentId3, "Test Proposal", "Description");
        _advanceBlocks(40322); // move strictly past endBlock

        vm.expectRevert("Voting has ended");
        _vote(agentId4, proposalId, true);
    }

    /**
     * @dev                 Agent             
     * Test inactive agent cannot vote
     */
    function testVoteInactiveAgentRevert() public {
        uint256 proposalId = _createProposal(agentId3, "Test Proposal", "Description");
        _advanceBlocks(1);

        vm.prank(wallet4);
        registry.deactivateAgent(agentId4);

        vm.expectRevert("Agent is not active");
        _vote(agentId4, proposalId, true);
    }

    /**
     * @dev                                  
     * Test cannot vote on cancelled proposal
     */
    function testVoteCancelledProposalRevert() public {
        uint256 proposalId = _createProposal(agentId3, "Test Proposal", "Description");
        _advanceBlocks(1);

        dao.cancel(proposalId);

        vm.expectRevert("Proposal is cancelled");
        _vote(agentId4, proposalId, true);
    }

    /**
     * @dev        hasVoted       
     * Test hasVoted function
     */
    function testHasVoted() public {
        uint256 proposalId = _createProposal(agentId3, "Test Proposal", "Description");
        _advanceBlocks(1);

        assertFalse(dao.hasVoted(agentId4, proposalId));

        _vote(agentId4, proposalId, true);

        assertTrue(dao.hasVoted(agentId4, proposalId));
    }

    // =========================================================================
    // Test: Proposal Execution /                   
    // =========================================================================

    /**
     * @dev                   
     * Test proposal succeeds
     */
    function testProposalSucceeded() public {
        dao.setQuorumVotes(300);
        uint256 proposalId = _createProposal(agentId3, "Test Proposal", "Description");
        _advanceBlocks(1);

        // Agent 3     4        / Agent 3 and 4 vote for
        _vote(agentId3, proposalId, true);
        _vote(agentId4, proposalId, true);

        //                       / Advance to voting end
        _advanceBlocks(40321);

        //              / Queue proposal
        dao.queue(proposalId);

        IAgentDAO.Proposal memory proposal = dao.getProposal(proposalId);
        assertEq(uint8(proposal.status), uint8(IAgentDAO.ProposalStatus.Queued));
        assertGt(proposal.forVotes, proposal.againstVotes);
    }

    /**
     * @dev                      
     * Test proposal defeated
     */
    function testProposalDefeated() public {
        uint256 proposalId = _createProposal(agentId3, "Test Proposal", "Description");
        _advanceBlocks(1);

        //        Agent 1        / Only Agent 1 votes against
        _vote(agentId1, proposalId, false);

        //                       / Advance to voting end
        _advanceBlocks(40321);

        //              -              / Try to queue - should fail
        vm.expectRevert("Proposal does not have majority");
        dao.queue(proposalId);
    }

    /**
     * @dev                                      ->        ->        ->        72h ->       
     * Test full governance cycle: propose -> vote -> queue -> wait 72h -> execute
     */
    function testFullGovernanceCycle() public {
        dao.setQuorumVotes(300);
        // 1.              / Create proposal
        uint256 proposalId = _createProposal(agentId3, "Full Cycle Test", "Description");
        _advanceBlocks(1);

        // 2.        / Vote
        _vote(agentId3, proposalId, true);
        _vote(agentId4, proposalId, true);

        // 3.                       / Advance to voting end
        _advanceBlocks(40321);

        // 4.              / Queue proposal
        dao.queue(proposalId);

        IAgentDAO.Proposal memory proposal = dao.getProposal(proposalId);
        assertEq(uint8(proposal.status), uint8(IAgentDAO.ProposalStatus.Queued));

        // 5.                                / Before timelock, execution should fail
        vm.expectRevert("Timelock has not expired");
        dao.execute(proposalId);

        // 6.        72        / Advance 72 hours
        _advanceTime(72 hours);

        // 7.              / Execute proposal
        dao.execute(proposalId);

        proposal = dao.getProposal(proposalId);
        assertEq(uint8(proposal.status), uint8(IAgentDAO.ProposalStatus.Executed));
        assertTrue(proposal.executed);
    }

    /**
     * @dev                                        
     * Test execution fails before timelock expires
     */
    function testExecuteBeforeTimelockRevert() public {
        dao.setQuorumVotes(300);
        uint256 proposalId = _createProposal(agentId3, "Test Proposal", "Description");
        _advanceBlocks(1);

        _vote(agentId3, proposalId, true);
        _vote(agentId4, proposalId, true);

        _advanceBlocks(40321);
        dao.queue(proposalId);

        //           1        / Advance only 1 hour
        _advanceTime(1 hours);

        vm.expectRevert("Timelock has not expired");
        dao.execute(proposalId);
    }

    /**
     * @dev                                           
     * Test queue fails when quorum not met
     */
    function testQueueQuorumNotMetRevert() public {
        //                                / Lower quorum for testing
        dao.setQuorumVotes(1e18);

        uint256 proposalId = _createProposal(agentId3, "Test Proposal", "Description");
        _advanceBlocks(1);

        //        Agent 1        / Only Agent 1 votes
        _vote(agentId1, proposalId, true);

        //                       / Advance to voting end
        _advanceBlocks(40321);

        //                          / Increase quorum requirement
        dao.setQuorumVotes(1000e18);

        //              -                                      / Try to queue - should fail (quorum not met)
        vm.expectRevert("Quorum not met");
        dao.queue(proposalId);
    }

    /**
     * @dev                   
     * Test proposal cancellation
     */
    function testCancelProposal() public {
        uint256 proposalId = _createProposal(agentId3, "Test Proposal", "Description");

        //                    / Cancel by proposer
        vm.prank(wallet3);
        dao.cancel(proposalId);

        IAgentDAO.Proposal memory proposal = dao.getProposal(proposalId);
        assertTrue(proposal.cancelled);
        assertEq(uint8(proposal.status), uint8(IAgentDAO.ProposalStatus.Cancelled));
    }

    /**
     * @dev                          owner             
     * Test only proposer or owner can cancel
     */
    function testCancelOnlyProposerOrOwner() public {
        uint256 proposalId = _createProposal(agentId3, "Test Proposal", "Description");

        //                          / Non-proposer tries to cancel
        vm.expectRevert("Only proposer or owner can cancel");
        vm.prank(wallet4);
        dao.cancel(proposalId);
    }

    /**
     * @dev                                     
     * Test cannot cancel executed proposal
     */
    function testCancelExecutedProposalRevert() public {
        dao.setQuorumVotes(300);
        uint256 proposalId = _createProposal(agentId3, "Test Proposal", "Description");
        _advanceBlocks(1);

        _vote(agentId3, proposalId, true);
        _vote(agentId4, proposalId, true);
        _advanceBlocks(40321);
        dao.queue(proposalId);
        _advanceTime(72 hours);
        dao.execute(proposalId);

        vm.expectRevert("Cannot cancel executed proposal");
        dao.cancel(proposalId);
    }

    // =========================================================================
    // Test: Admin Functions /                      
    // =========================================================================

    /**
     * @dev                         
     * Test setting quorum votes
     */
    function testSetQuorumVotes() public {
        uint256 newQuorum = 5000e18;
        dao.setQuorumVotes(newQuorum);

        assertEq(dao.quorumVotes(), newQuorum);
    }

    /**
     * @dev              owner                         
     * Test only owner can set quorum votes
     */
    function testSetQuorumVotesOnlyOwner() public {
        vm.prank(wallet1);
        vm.expectRevert();
        dao.setQuorumVotes(5000e18);
    }

    /**
     * @dev                      
     * Test pause and unpause
     */
    function testPauseAndUnpause() public {
        uint256 proposalId = _createProposal(agentId3, "Test Proposal", "Description");

        dao.pause();

        _advanceBlocks(1);

        vm.expectRevert();
        _vote(agentId4, proposalId, true);

        dao.unpause();

        _vote(agentId4, proposalId, true);

        IAgentDAO.Proposal memory proposal = dao.getProposal(proposalId);
        assertGt(proposal.forVotes, 0);
    }

    // =========================================================================
    // Test: Helper and Query Functions /                            
    // =========================================================================

    /**
     * @dev                         
     * Test getting proposal count
     */
    function testGetProposalCount() public {
        assertEq(dao.getProposalCount(), 0);

        _createProposal(agentId3, "Proposal 1", "Description 1");
        assertEq(dao.getProposalCount(), 1);

        _createProposal(agentId4, "Proposal 2", "Description 2");
        assertEq(dao.getProposalCount(), 2);
    }

    /**
     * @dev                               
     * Test getting active proposals
     */
    function testGetActiveProposals() public {
        uint256 proposalId1 = _createProposal(agentId3, "Proposal 1", "Description 1");
        uint256 proposalId2 = _createProposal(agentId4, "Proposal 2", "Description 2");

        uint256[] memory activeProposals = dao.getActiveProposals();
        assertEq(activeProposals.length, 2);
        assertEq(activeProposals[0], proposalId1);
        assertEq(activeProposals[1], proposalId2);
    }

    // =========================================================================
    // Internal Helper Functions /                   
    // =========================================================================

    /**
     * @dev                            
     * Shortcut function to create proposal
     */
    function _createProposal(
        bytes32 agentId,
        string memory title,
        string memory description
    ) internal returns (uint256) {
        vm.prank(_walletForAgent(agentId));
        return dao.propose(agentId, title, description);
    }

    function _vote(bytes32 agentId, uint256 proposalId, bool support) internal {
        vm.prank(_walletForAgent(agentId));
        dao.vote(agentId, proposalId, support);
    }

    function _walletForAgent(bytes32 agentId) internal view returns (address) {
        if (agentId == agentId1) return wallet1;
        if (agentId == agentId2) return wallet2;
        if (agentId == agentId3) return wallet3;
        if (agentId == agentId4) return wallet4;
        revert("Unknown agentId");
    }
}
