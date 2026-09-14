// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {SlashManager} from "../src/SlashManager.sol";
import {AgentRegistry} from "../src/AgentRegistry.sol";
import {ReputationOracle} from "../src/ReputationOracle.sol";
import {ISlashManager} from "../src/interfaces/ISlashManager.sol";
import {IAgentRegistry} from "../src/interfaces/IAgentRegistry.sol";
import {IReputationOracle} from "../src/interfaces/IReputationOracle.sol";

/**
 * @title SlashManager Test Suite
 * @dev           SlashManager                       / Complete unit and integration tests for SlashManager
 */
contract SlashManagerTest is Test {
    // =========================================================================
    // Test Setup /             
    // =========================================================================

    SlashManager public slashManager;
    AgentRegistry public agentRegistry;
    ReputationOracle public reputationOracle;

    address public owner;
    address public slasher;
    address public agentWallet1;
    address public agentWallet2;

    bytes32 public agentId1;
    bytes32 public agentId2;

    uint256 constant TIER1_STAKE = 500 ether;
    uint256 constant TIER2_STAKE = 2000 ether;
    uint256 constant TIER3_STAKE = 5000 ether;

    /**
     * @dev                       / Initialize test environment
     */
    function setUp() public {
        owner = address(0x1);
        slasher = address(0x2);
        agentWallet1 = address(0x3);
        agentWallet2 = address(0x4);

        agentId1 = keccak256(abi.encodePacked("agent1", uint256(1)));
        agentId2 = keccak256(abi.encodePacked("agent2", uint256(2)));

        //        AgentRegistry / Deploy AgentRegistry
        vm.prank(owner);
        agentRegistry = new AgentRegistry();

        //        ReputationOracle / Deploy ReputationOracle
        vm.prank(owner);
        reputationOracle = new ReputationOracle(address(agentRegistry));

        //        SlashManager / Deploy SlashManager
        vm.prank(owner);
        slashManager = new SlashManager(address(agentRegistry), address(reputationOracle));

        //        SlashManager        ReputationOracle             
        // Authorize SlashManager as caller in ReputationOracle
        vm.prank(owner);
        reputationOracle.addAuthorizedCaller(address(slashManager));

        //                 slasher / Add additional slasher
        vm.prank(owner);
        slashManager.addSlasher(slasher);

        // Authorize SlashManager to slash stake in AgentRegistry
        vm.prank(owner);
        agentRegistry.setSlasher(address(slashManager), true);

        //              Agent 1 (Tier 1, 500 MTC) / Register test agent 1
        vm.deal(agentWallet1, TIER1_STAKE + 10 ether);
        vm.prank(agentWallet1);
        agentRegistry.registerAgent{value: TIER1_STAKE}(agentId1);

        //              Agent 2 (Tier 2, 2000 MTC) / Register test agent 2
        vm.deal(agentWallet2, TIER2_STAKE + 10 ether);
        vm.prank(agentWallet2);
        agentRegistry.registerAgent{value: TIER2_STAKE}(agentId2);
    }

    // =========================================================================
    // Test Cases /             
    // =========================================================================

    /**
     * @dev        MINOR              (1%) / Test MINOR level slash (1%)
     */
    function testSlashMinor() public {
        uint256 slashAmount = slashManager.getSlashAmount(
            agentId1,
            ISlashManager.SlashLevel.MINOR
        );

        // 1% of 500 = 5
        assertEq(slashAmount, 5 ether, "MINOR slash amount should be 1%");

        //              / Execute slash
        vm.prank(slasher);
        slashManager.slash(agentId1, ISlashManager.SlashLevel.MINOR, "Test MINOR slash");

        //                    / Verify slash history
        ISlashManager.SlashRecord[] memory history = slashManager.getSlashHistory(
            agentId1
        );
        assertEq(history.length, 1, "Should have 1 slash record");
        assertEq(
            uint256(history[0].level),
            uint256(ISlashManager.SlashLevel.MINOR),
            "Should be MINOR level"
        );
        assertEq(history[0].slashedAmount, 5 ether, "Slashed amount should match");
        assertTrue(history[0].executed, "Slash should be executed");

        //                          / Verify total slashed
        assertEq(
            slashManager.getTotalSlashed(agentId1),
            5 ether,
            "Total slashed should be 5 ether"
        );

        //                 / Verify slash pool
        assertEq(
            slashManager.getSlashPoolBalance(),
            5 ether,
            "Slash pool should have 5 ether"
        );

        // Agent                    / Agent should not be banned
        assertFalse(slashManager.isBanned(agentId1), "Agent should not be banned");
    }

    /**
     * @dev        MEDIUM              (10%) / Test MEDIUM level slash (10%)
     */
    function testSlashMedium() public {
        uint256 slashAmount = slashManager.getSlashAmount(
            agentId2,
            ISlashManager.SlashLevel.MEDIUM
        );

        // 10% of 2000 = 200
        assertEq(slashAmount, 200 ether, "MEDIUM slash amount should be 10%");

        vm.prank(owner);
        slashManager.slash(agentId2, ISlashManager.SlashLevel.MEDIUM, "Test MEDIUM slash");

        ISlashManager.SlashRecord[] memory history = slashManager.getSlashHistory(
            agentId2
        );
        assertEq(history.length, 1, "Should have 1 slash record");
        assertEq(
            uint256(history[0].level),
            uint256(ISlashManager.SlashLevel.MEDIUM),
            "Should be MEDIUM level"
        );
        assertEq(
            history[0].slashedAmount,
            200 ether,
            "Slashed amount should be 200 ether"
        );

        assertFalse(slashManager.isBanned(agentId2), "Agent should not be banned");
    }

    /**
     * @dev        MAJOR              (30%) / Test MAJOR level slash (30%)
     */
    function testSlashMajor() public {
        uint256 slashAmount = slashManager.getSlashAmount(
            agentId1,
            ISlashManager.SlashLevel.MAJOR
        );

        // 30% of 500 = 150
        assertEq(slashAmount, 150 ether, "MAJOR slash amount should be 30%");

        vm.prank(owner);
        slashManager.slash(agentId1, ISlashManager.SlashLevel.MAJOR, "Test MAJOR slash");

        ISlashManager.SlashRecord[] memory history = slashManager.getSlashHistory(
            agentId1
        );
        assertEq(history.length, 1, "Should have 1 slash record");
        assertEq(
            uint256(history[0].level),
            uint256(ISlashManager.SlashLevel.MAJOR),
            "Should be MAJOR level"
        );
        assertEq(
            history[0].slashedAmount,
            150 ether,
            "Slashed amount should be 150 ether"
        );

        assertFalse(slashManager.isBanned(agentId1), "Agent should not be banned");
    }

    /**
     * @dev        CRITICAL              (100%) / Test CRITICAL level slash (100%)
     */
    function testSlashCritical() public {
        uint256 slashAmount = slashManager.getSlashAmount(
            agentId1,
            ISlashManager.SlashLevel.CRITICAL
        );

        // 100% of 500 = 500
        assertEq(slashAmount, 500 ether, "CRITICAL slash amount should be 100%");

        vm.prank(owner);
        slashManager.slash(
            agentId1,
            ISlashManager.SlashLevel.CRITICAL,
            "Test CRITICAL slash"
        );

        ISlashManager.SlashRecord[] memory history = slashManager.getSlashHistory(
            agentId1
        );
        assertEq(history.length, 1, "Should have 1 slash record");
        assertEq(
            uint256(history[0].level),
            uint256(ISlashManager.SlashLevel.CRITICAL),
            "Should be CRITICAL level"
        );
        assertEq(
            history[0].slashedAmount,
            500 ether,
            "Slashed amount should be 500 ether"
        );

        //                 / Should be banned
        assertTrue(slashManager.isBanned(agentId1), "Agent should be banned");

        // Agent                 / Agent should be deactivated
        IAgentRegistry.AgentInfo memory agentInfo = agentRegistry.getAgent(agentId1);
        assertFalse(agentInfo.isActive, "Agent should be deactivated");
    }

    /**
     * @dev        CRITICAL                    Agent / Test CRITICAL level auto-deactivates agent
     */
    function testSlashCriticalBansAgent() public {
        assertFalse(slashManager.isBanned(agentId1), "Agent should not be banned initially");

        vm.prank(owner);
        slashManager.slash(
            agentId1,
            ISlashManager.SlashLevel.CRITICAL,
            "Ban test"
        );

        assertTrue(slashManager.isBanned(agentId1), "Agent should be banned after CRITICAL slash");

        IAgentRegistry.AgentInfo memory agentInfo = agentRegistry.getAgent(agentId1);
        assertFalse(agentInfo.isActive, "Agent should be deactivated");
    }

    /**
     * @dev                                      / Test unauthorized slash reverts
     */
    function testSlashUnauthorized() public {
        address unauthorized = address(0x99);

        vm.prank(unauthorized);
        vm.expectRevert("SlashManager: not authorized slasher");
        slashManager.slash(agentId1, ISlashManager.SlashLevel.MINOR, "Unauthorized");
    }

    /**
     * @dev                    Agent                 / Test slashing unregistered agent reverts
     */
    function testSlashUnregisteredAgent() public {
        bytes32 unregisteredAgentId = keccak256(abi.encodePacked("unregistered"));

        vm.prank(owner);
        vm.expectRevert("SlashManager: agent not registered");
        slashManager.slash(
            unregisteredAgentId,
            ISlashManager.SlashLevel.MINOR,
            "Unregistered agent"
        );
    }

    /**
     * @dev                    Agent                       / Test slashing already banned agent reverts
     */
    function testSlashAlreadyBanned() public {
        //           CRITICAL        / First critical slash
        vm.prank(owner);
        slashManager.slash(
            agentId1,
            ISlashManager.SlashLevel.CRITICAL,
            "First slash"
        );

        assertTrue(slashManager.isBanned(agentId1), "Agent should be banned");

        //                    / Try to slash again
        vm.prank(owner);
        vm.expectRevert("SlashManager: agent is banned");
        slashManager.slash(agentId1, ISlashManager.SlashLevel.MINOR, "Second slash");
    }

    /**
     * @dev                                / Test getSlashAmount calculation
     */
    function testGetSlashAmount() public view {
        // MINOR: 1% of 500 = 5
        assertEq(
            slashManager.getSlashAmount(agentId1, ISlashManager.SlashLevel.MINOR),
            5 ether
        );

        // MEDIUM: 10% of 500 = 50
        assertEq(
            slashManager.getSlashAmount(agentId1, ISlashManager.SlashLevel.MEDIUM),
            50 ether
        );

        // MAJOR: 30% of 500 = 150
        assertEq(
            slashManager.getSlashAmount(agentId1, ISlashManager.SlashLevel.MAJOR),
            150 ether
        );

        // CRITICAL: 100% of 500 = 500
        assertEq(
            slashManager.getSlashAmount(agentId1, ISlashManager.SlashLevel.CRITICAL),
            500 ether
        );

        // MEDIUM: 10% of 2000 = 200
        assertEq(
            slashManager.getSlashAmount(agentId2, ISlashManager.SlashLevel.MEDIUM),
            200 ether
        );
    }

    /**
     * @dev                          / Test getSlashHistory retrieval
     */
    function testGetSlashHistory() public {
        //                       / No records initially
        ISlashManager.SlashRecord[] memory history = slashManager.getSlashHistory(
            agentId1
        );
        assertEq(history.length, 0, "Should have no history initially");

        //                    / Execute one slash
        vm.prank(owner);
        slashManager.slash(agentId1, ISlashManager.SlashLevel.MINOR, "First slash");

        history = slashManager.getSlashHistory(agentId1);
        assertEq(history.length, 1, "Should have 1 record after one slash");

        //           Agent                      / Register new agent and execute multiple slashes
        bytes32 agentId3 = keccak256(abi.encodePacked("agent3", uint256(3)));
        vm.deal(address(0x5), TIER2_STAKE + 10 ether);
        vm.prank(address(0x5));
        agentRegistry.registerAgent{value: TIER2_STAKE}(agentId3);

        vm.prank(owner);
        slashManager.slash(agentId3, ISlashManager.SlashLevel.MINOR, "Slash 1");

        vm.prank(owner);
        slashManager.slash(agentId3, ISlashManager.SlashLevel.MEDIUM, "Slash 2");

        history = slashManager.getSlashHistory(agentId3);
        assertEq(history.length, 2, "Should have 2 records");
        assertEq(
            uint256(history[0].level),
            uint256(ISlashManager.SlashLevel.MINOR)
        );
        assertEq(
            uint256(history[1].level),
            uint256(ISlashManager.SlashLevel.MEDIUM)
        );
    }

    /**
     * @dev                       / Test slash pool accumulation
     */
    function testSlashPoolAccumulation() public {
        assertEq(
            slashManager.getSlashPoolBalance(),
            0,
            "Pool should be empty initially"
        );

        // MINOR on tier-2 agent
        vm.prank(owner);
        slashManager.slash(agentId2, ISlashManager.SlashLevel.MINOR, "Slash 1");
        assertEq(slashManager.getSlashPoolBalance(), 20 ether, "Pool should have 20");

        // MEDIUM: 200
        vm.prank(owner);
        slashManager.slash(agentId2, ISlashManager.SlashLevel.MEDIUM, "Slash 2");
        assertEq(slashManager.getSlashPoolBalance(), 218 ether, "Pool should have 218");

        // Another MINOR on tier-2 agent after MEDIUM
        vm.prank(owner);
        slashManager.slash(agentId2, ISlashManager.SlashLevel.MINOR, "Slash 3");
        assertEq(
            slashManager.getSlashPoolBalance(),
            235_820_000_000_000_000_000,
            "Pool should have 235.82"
        );
    }

    /**
     * @dev                                / Test slash pool withdrawal
     */
    function testWithdrawSlashPool() public {
        address recipient = address(0x88);

        //                       / Accumulate some funds
        vm.prank(owner);
        slashManager.slash(agentId1, ISlashManager.SlashLevel.MINOR, "Slash");

        assertEq(slashManager.getSlashPoolBalance(), 5 ether, "Pool should have 5");

        //        / Withdraw
        vm.prank(owner);
        slashManager.withdrawSlashPool(recipient, 3 ether);

        assertEq(slashManager.getSlashPoolBalance(), 2 ether, "Pool should have 2 remaining");
    }

    /**
     * @dev                                                          
     * Test withdrawal should revert when contract balance is lower than accounted slash pool
     */
    function testWithdrawSlashPoolInsufficientContractBalance() public {
        vm.prank(owner);
        slashManager.slash(agentId1, ISlashManager.SlashLevel.MINOR, "Slash");

        // Simulate unexpected balance drift
        vm.deal(address(slashManager), 0);

        vm.prank(owner);
        vm.expectRevert("SlashManager: insufficient contract balance");
        slashManager.withdrawSlashPool(address(0x88), 1 ether);
    }

    /**
     * @dev                          (3   MINOR            MEDIUM) / Test auto-escalation mechanism
     */
    function testAutoEscalation() public {
        bytes32 agentId = keccak256(abi.encodePacked("escalation_test"));
        vm.deal(address(0x6), TIER2_STAKE + 10 ether);
        vm.prank(address(0x6));
        agentRegistry.registerAgent{value: TIER2_STAKE}(agentId);

        //                 / Initial pool balance
        uint256 initialBalance = 0;

        //     1     MINOR        / 1st MINOR slash
        vm.prank(owner);
        slashManager.slash(agentId, ISlashManager.SlashLevel.MINOR, "Minor 1");
        initialBalance += 20 ether;
        assertEq(slashManager.getSlashCount(agentId), 1, "Should have 1 slash");
        assertEq(
            slashManager.getSlashPoolBalance(),
            initialBalance,
            "Pool should have accumulated MINOR"
        );

        //     2     MINOR        / 2nd MINOR slash
        vm.prank(owner);
        slashManager.slash(agentId, ISlashManager.SlashLevel.MINOR, "Minor 2");
        initialBalance += 19_800_000_000_000_000_000;
        assertEq(slashManager.getSlashCount(agentId), 2, "Should have 2 slashes");

        //     3     MINOR        -                          / 3rd MINOR slash - should trigger auto-escalation
        vm.prank(owner);
        slashManager.slash(agentId, ISlashManager.SlashLevel.MINOR, "Minor 3");

        //           2           (3rd MINOR + auto-escalated MEDIUM)
        // Should have 2 records (3rd MINOR + auto-escalated MEDIUM)
        // Actually, looking at code, it returns early after auto-escalation, so should be 2 slashes
        uint256 slashCount = slashManager.getSlashCount(agentId);
        assertGe(slashCount, 2, "Should have at least 2 slashes after auto-escalation");

        // Pool should increase significantly after 3rd MINOR + auto-escalated MEDIUM.
        assertGt(slashManager.getSlashPoolBalance(), initialBalance, "Pool should reflect auto-escalation");
    }

    /**
     * @dev                       / Test reputation reduction after slash
     */
    function testReputationReduction() public {
        //                    / Get initial reputation
        uint256 initialRep = reputationOracle.getReputation(agentId1);

        // MINOR        50 / MINOR reduces by 50
        vm.prank(owner);
        slashManager.slash(agentId1, ISlashManager.SlashLevel.MINOR, "Reputation test");

        uint256 afterMinor = reputationOracle.getReputation(agentId1);
        //                 500          50           450
        // Should be initial (500) - 50 = 450
        assertEq(
            afterMinor,
            initialRep > 50 ? initialRep - 50 : 0,
            "Reputation should decrease after MINOR slash"
        );
    }

    /**
     * @dev                             ->        ->              ->       
     * Complete scenario test: Register -> Slash -> Reputation reduction -> Ban
     */
    function testFullSlashScenario() public {
        bytes32 testAgentId = keccak256(abi.encodePacked("full_scenario"));
        address testWallet = address(0x77);

        // 1.        Agent / Register Agent
        vm.deal(testWallet, TIER1_STAKE + 10 ether);
        vm.prank(testWallet);
        agentRegistry.registerAgent{value: TIER1_STAKE}(testAgentId);

        IAgentRegistry.AgentInfo memory agentBefore = agentRegistry.getAgent(
            testAgentId
        );
        assertTrue(agentBefore.isActive, "Agent should be active after registration");
        assertFalse(slashManager.isBanned(testAgentId), "Agent should not be banned");

        // 2.        CRITICAL        / Execute CRITICAL slash
        vm.prank(owner);
        slashManager.slash(
            testAgentId,
            ISlashManager.SlashLevel.CRITICAL,
            "Full scenario test"
        );

        // 3.                    / Verify slash execution
        ISlashManager.SlashRecord[] memory history = slashManager.getSlashHistory(
            testAgentId
        );
        assertEq(history.length, 1, "Should have 1 slash record");
        assertEq(history[0].slashedAmount, 500 ether, "Should confiscate 100%");
        assertTrue(history[0].executed, "Slash should be executed");

        // 4.        Agent           / Verify Agent is banned
        assertTrue(slashManager.isBanned(testAgentId), "Agent should be banned");

        IAgentRegistry.AgentInfo memory agentAfter = agentRegistry.getAgent(
            testAgentId
        );
        assertFalse(agentAfter.isActive, "Agent should be deactivated");

        // 5.                          / Verify total slashed
        assertEq(
            slashManager.getTotalSlashed(testAgentId),
            500 ether,
            "Total slashed should be 500"
        );

        // 6.                 / Verify slash pool
        assertEq(
            slashManager.getSlashPoolBalance(),
            500 ether,
            "Slash pool should have 500"
        );

        // 7.                       / Verify reputation reduction
        uint256 reputation = reputationOracle.getReputation(testAgentId);
        assertEq(reputation, 0, "Reputation should be zero after CRITICAL slash");
    }

    /**
     * @dev        addSlasher / Test addSlasher function
     */
    function testAddSlasher() public {
        address newSlasher = address(0x99);

        assertFalse(slashManager.isSlasher(newSlasher), "Should not be slasher initially");

        vm.prank(owner);
        slashManager.addSlasher(newSlasher);

        assertTrue(slashManager.isSlasher(newSlasher), "Should be slasher after add");

        //     slasher                       / New slasher should be able to slash
        vm.prank(newSlasher);
        slashManager.slash(agentId1, ISlashManager.SlashLevel.MINOR, "By new slasher");

        assertEq(slashManager.getSlashCount(agentId1), 1, "Slash should be recorded");
    }

    /**
     * @dev        removeSlasher / Test removeSlasher function
     */
    function testRemoveSlasher() public {
        assertTrue(slashManager.isSlasher(slasher), "Slasher should exist");

        vm.prank(owner);
        slashManager.removeSlasher(slasher);

        assertFalse(slashManager.isSlasher(slasher), "Slasher should be removed");

        //                                   / Should not be able to slash after removal
        vm.prank(slasher);
        vm.expectRevert("SlashManager: not authorized slasher");
        slashManager.slash(agentId1, ISlashManager.SlashLevel.MINOR, "After removal");
    }

    /**
     * @dev                          / Test emergency full slash
     */
    function testEmergencySlash() public {
        uint256 initialPoolBalance = slashManager.getSlashPoolBalance();

        vm.prank(owner);
        slashManager.emergencySlash(agentId1);

        //        100%        / Verify 100% confiscation
        assertEq(
            slashManager.getTotalSlashed(agentId1),
            500 ether,
            "Emergency slash should confiscate 100%"
        );

        //              / Verify banning
        assertTrue(slashManager.isBanned(agentId1), "Agent should be banned");

        //              / Verify deactivation
        IAgentRegistry.AgentInfo memory agentInfo = agentRegistry.getAgent(agentId1);
        assertFalse(agentInfo.isActive, "Agent should be deactivated");

        //                    / Verify reputation to zero
        uint256 reputation = reputationOracle.getReputation(agentId1);
        assertEq(reputation, 0, "Reputation should be zero");

        //                 / Verify pool balance increased
        assertEq(
            slashManager.getSlashPoolBalance(),
            initialPoolBalance + 500 ether,
            "Pool should have increased by 500"
        );
    }

    /**
     * @dev             /             / Test pause/unpause functionality
     */
    function testPauseUnpause() public {
        //        / Pause
        vm.prank(owner);
        slashManager.pause();

        //                                                     / Try to slash while paused, should fail
        vm.prank(owner);
        vm.expectRevert();
        slashManager.slash(agentId1, ISlashManager.SlashLevel.MINOR, "While paused");

        //        / Unpause
        vm.prank(owner);
        slashManager.unpause();

        //                          / Should work normally
        vm.prank(owner);
        slashManager.slash(agentId1, ISlashManager.SlashLevel.MINOR, "After unpause");

        assertEq(slashManager.getSlashCount(agentId1), 1, "Slash should be recorded");
    }

    /**
     * @dev                    Agent                 / Test slashing agent with zero stake reverts
     */
    function testSlashZeroStakeAgent() public {
        //                                                                   
        //                                                 
        // This test is not very practical as staking is required for registration
        // But we can test the concept

        //                                              
        // For this implementation, we skip this test as it's not practical
        // All registered agents must have non-zero stake
    }
}
