// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import { Test } from "forge-std/Test.sol";
import { AgentRegistry } from "../src/AgentRegistry.sol";
import { IAgentRegistry } from "../src/interfaces/IAgentRegistry.sol";

/**
 * @title AgentRegistry Test Suite
 * @dev Foundry              / Comprehensive test suite for AgentRegistry
 */
contract AgentRegistryTest is Test {
    // =========================================================================
    // Test State /
    // =========================================================================

    AgentRegistry public registry;
    address public owner;
    address public agent1;
    address public agent2;
    address public agent3;
    bytes32 public agentId1;
    bytes32 public agentId2;
    bytes32 public agentId3;

    event ReputationWriterUpdated(address indexed writer, bool authorized);
    event ReputationSynchronized(
        bytes32 indexed agentId, uint256 oldReputation, uint256 newReputation
    );

    // =========================================================================
    // Setup /
    // =========================================================================

    function setUp() public {
        // Setup addresses
        owner = address(this);
        agent1 = address(0x1111);
        agent2 = address(0x2222);
        agent3 = address(0x3333);

        // Setup agent IDs
        agentId1 = keccak256(abi.encodePacked("agent1"));
        agentId2 = keccak256(abi.encodePacked("agent2"));
        agentId3 = keccak256(abi.encodePacked("agent3"));

        // Deploy contract
        registry = new AgentRegistry();

        // Fund test accounts
        vm.deal(agent1, 20_000 ether);
        vm.deal(agent2, 20_000 ether);
        vm.deal(agent3, 20_000 ether);
    }

    // =========================================================================
    // Registration Tests /
    // =========================================================================

    /**
     * testRegisterAgentTier1
     *                       Tier 1                  Agent
     * Test purpose: Verify Tier 1 (minimum stake) agent registration
     */
    function testRegisterAgentTier1() public {
        vm.prank(agent1);
        registry.registerAgent{ value: 500 ether }(agentId1);

        IAgentRegistry.AgentInfo memory agentInfo = registry.getAgent(agentId1);

        assertEq(agentInfo.agentId, agentId1);
        assertEq(agentInfo.masterWallet, agent1);
        assertEq(agentInfo.tier, 1);
        assertEq(agentInfo.stakedAmount, 500 ether);
        assertTrue(agentInfo.isActive);
        // Registration seeds the score the ReputationOracle serves for an
        // unscored Agent, not 0 (the old behaviour made every
        // `requireReputation` gate reject a fresh Agent).
        assertEq(agentInfo.reputation, registry.INITIAL_REPUTATION());
        assertEq(agentInfo.reputation, 500);
    }

    /**
     * testRegisterAgentTier2
     *                       Tier 2 Agent
     * Test purpose: Verify Tier 2 agent registration
     */
    function testRegisterAgentTier2() public {
        vm.prank(agent1);
        registry.registerAgent{ value: 2000 ether }(agentId1);

        IAgentRegistry.AgentInfo memory agentInfo = registry.getAgent(agentId1);

        assertEq(agentInfo.tier, 2);
        assertEq(agentInfo.stakedAmount, 2000 ether);
    }

    /**
     * testRegisterAgentTier3
     *                       Tier 3 Agent
     * Test purpose: Verify Tier 3 agent registration
     */
    function testRegisterAgentTier3() public {
        vm.prank(agent1);
        registry.registerAgent{ value: 5000 ether }(agentId1);

        IAgentRegistry.AgentInfo memory agentInfo = registry.getAgent(agentId1);

        assertEq(agentInfo.tier, 3);
        assertEq(agentInfo.stakedAmount, 5000 ether);
    }

    /**
     * testRegisterAgentTier4
     *                       Tier 4                  Agent
     * Test purpose: Verify Tier 4 (maximum stake) agent registration
     */
    function testRegisterAgentTier4() public {
        vm.prank(agent1);
        registry.registerAgent{ value: 15_000 ether }(agentId1);

        IAgentRegistry.AgentInfo memory agentInfo = registry.getAgent(agentId1);

        assertEq(agentInfo.tier, 4);
        assertEq(agentInfo.stakedAmount, 15_000 ether);
        assertTrue(agentInfo.isActive);
    }

    /**
     * testRegisterAgentInsufficientStake
     *
     * Test purpose: Verify registration fails with insufficient stake
     */
    function testRegisterAgentInsufficientStake() public {
        vm.prank(agent1);
        vm.expectRevert(bytes("AgentRegistry: insufficient stake (minimum 500 MTC)"));
        registry.registerAgent{ value: 499 ether }(agentId1);
    }

    /**
     * testRegisterAgentZeroAgentId
     *                          agentId
     * Test purpose: Verify registration fails with zero agentId
     */
    function testRegisterAgentZeroAgentId() public {
        vm.prank(agent1);
        vm.expectRevert(bytes("AgentRegistry: agentId cannot be zero"));
        registry.registerAgent{ value: 500 ether }(bytes32(0));
    }

    /**
     * testRegisterAgentDuplicate
     *                                         agentId
     * Test purpose: Verify duplicate registration with same agentId fails
     */
    function testRegisterAgentDuplicate() public {
        // Register first time
        vm.prank(agent1);
        registry.registerAgent{ value: 500 ether }(agentId1);

        // Try register again with same ID
        vm.prank(agent2);
        vm.expectRevert(bytes("AgentRegistry: agent already registered"));
        registry.registerAgent{ value: 500 ether }(agentId1);
    }

    /**
     * testRegisterAgentWalletAlreadyHasAgent
     *                                                     Agent
     * Test purpose: Verify same wallet cannot register two agents
     */
    function testRegisterAgentWalletAlreadyHasAgent() public {
        // Register first agent
        vm.prank(agent1);
        registry.registerAgent{ value: 500 ether }(agentId1);

        // Try register second agent with same wallet
        vm.prank(agent1);
        vm.expectRevert(bytes("AgentRegistry: wallet already has an agent"));
        registry.registerAgent{ value: 500 ether }(agentId2);
    }

    /**
     * testRegisterAgentEventEmission
     *
     * Test purpose: Verify AgentRegistered event is emitted correctly
     */
    function testRegisterAgentEventEmission() public {
        vm.prank(agent1);
        vm.expectEmit(true, true, true, true);
        emit IAgentRegistry.AgentRegistered(agentId1, agent1, 1);
        registry.registerAgent{ value: 500 ether }(agentId1);
    }

    // =========================================================================
    // Deactivation Tests /
    // =========================================================================

    /**
     * testDeactivateAgent
     *                       Agent
     * Test purpose: Verify agent deactivation and stake refund
     */
    function testDeactivateAgent() public {
        // Register agent
        vm.prank(agent1);
        registry.registerAgent{ value: 500 ether }(agentId1);

        // Get balance before deactivation
        uint256 balanceBefore = agent1.balance;

        // Deactivate agent
        vm.prank(agent1);
        registry.deactivateAgent(agentId1);

        // Verify balance increased
        uint256 balanceAfter = agent1.balance;
        assertEq(balanceAfter, balanceBefore + 500 ether);

        // Verify agent is inactive
        IAgentRegistry.AgentInfo memory agentInfo = registry.getAgent(agentId1);
        assertFalse(agentInfo.isActive);
    }

    /**
     * testDeactivateAgentUnauthorized
     *                          owner        Agent
     * Test purpose: Verify non-owner cannot deactivate agent
     */
    function testDeactivateAgentUnauthorized() public {
        // Register agent
        vm.prank(agent1);
        registry.registerAgent{ value: 500 ether }(agentId1);

        // Try deactivate from different address
        vm.prank(agent2);
        vm.expectRevert(bytes("AgentRegistry: unauthorized"));
        registry.deactivateAgent(agentId1);
    }

    /**
     * testDeactivateAgentNotFound
     *                                         Agent
     * Test purpose: Verify deactivating non-existent agent fails
     */
    function testDeactivateAgentNotFound() public {
        vm.prank(agent1);
        vm.expectRevert(bytes("AgentRegistry: agent not found"));
        registry.deactivateAgent(agentId1);
    }

    /**
     * testDeactivateAgentAlreadyInactive
     *                                         Agent
     * Test purpose: Verify deactivating already inactive agent fails
     */
    function testDeactivateAgentAlreadyInactive() public {
        // Register and deactivate
        vm.prank(agent1);
        registry.registerAgent{ value: 500 ether }(agentId1);

        vm.prank(agent1);
        registry.deactivateAgent(agentId1);

        // Try deactivate again
        vm.prank(agent1);
        vm.expectRevert(bytes("AgentRegistry: agent already inactive"));
        registry.deactivateAgent(agentId1);
    }

    /**
     * testDeactivateAgentEventEmission
     *
     * Test purpose: Verify deactivation events are emitted correctly
     */
    function testDeactivateAgentEventEmission() public {
        vm.prank(agent1);
        registry.registerAgent{ value: 500 ether }(agentId1);

        vm.prank(agent1);
        vm.expectEmit(true, true, true, true);
        emit IAgentRegistry.AgentDeactivated(agentId1, agent1);
        registry.deactivateAgent(agentId1);
    }

    // =========================================================================
    // Tier Upgrade Tests /
    // =========================================================================

    /**
     * testUpgradeTierTier1toTier2
     *                          Tier 1           Tier 2
     * Test purpose: Verify upgrade from Tier 1 to Tier 2
     */
    function testUpgradeTierTier1toTier2() public {
        // Register as Tier 1
        vm.prank(agent1);
        registry.registerAgent{ value: 500 ether }(agentId1);

        // Upgrade to Tier 2 (need 1500 more ether)
        vm.prank(agent1);
        registry.upgradeTier{ value: 1500 ether }(agentId1);

        IAgentRegistry.AgentInfo memory agentInfo = registry.getAgent(agentId1);
        assertEq(agentInfo.tier, 2);
        assertEq(agentInfo.stakedAmount, 2000 ether);
    }

    /**
     * testUpgradeTierTier2toTier3
     *                          Tier 2           Tier 3
     * Test purpose: Verify upgrade from Tier 2 to Tier 3
     */
    function testUpgradeTierTier2toTier3() public {
        vm.prank(agent1);
        registry.registerAgent{ value: 2000 ether }(agentId1);

        vm.prank(agent1);
        registry.upgradeTier{ value: 3000 ether }(agentId1);

        IAgentRegistry.AgentInfo memory agentInfo = registry.getAgent(agentId1);
        assertEq(agentInfo.tier, 3);
        assertEq(agentInfo.stakedAmount, 5000 ether);
    }

    /**
     * testUpgradeTierTier3toTier4
     *                          Tier 3           Tier 4
     * Test purpose: Verify upgrade from Tier 3 to Tier 4
     */
    function testUpgradeTierTier3toTier4() public {
        vm.prank(agent1);
        registry.registerAgent{ value: 5000 ether }(agentId1);

        vm.prank(agent1);
        registry.upgradeTier{ value: 10_000 ether }(agentId1);

        IAgentRegistry.AgentInfo memory agentInfo = registry.getAgent(agentId1);
        assertEq(agentInfo.tier, 4);
        assertEq(agentInfo.stakedAmount, 15_000 ether);
    }

    /**
     * testUpgradeTierAlreadyMax
     *
     * Test purpose: Verify upgrade fails when already at max tier
     */
    function testUpgradeTierAlreadyMax() public {
        vm.prank(agent1);
        registry.registerAgent{ value: 15_000 ether }(agentId1);

        vm.prank(agent1);
        vm.expectRevert(bytes("AgentRegistry: already at max tier"));
        registry.upgradeTier{ value: 1 ether }(agentId1);
    }

    /**
     * testUpgradeTierInsufficientStake
     *
     * Test purpose: Verify upgrade fails with insufficient additional stake
     */
    function testUpgradeTierInsufficientStake() public {
        vm.prank(agent1);
        registry.registerAgent{ value: 500 ether }(agentId1);

        vm.prank(agent1);
        vm.expectRevert(bytes("AgentRegistry: insufficient upgrade stake"));
        registry.upgradeTier{ value: 1000 ether }(agentId1);
    }

    /**
     * testUpgradeTierOverpayFails
     *
     * Test purpose: Verify upgrade fails when sending more than exact required stake
     */
    function testUpgradeTierOverpayFails() public {
        vm.prank(agent1);
        registry.registerAgent{ value: 500 ether }(agentId1);

        vm.prank(agent1);
        vm.expectRevert(bytes("AgentRegistry: exact upgrade stake required"));
        registry.upgradeTier{ value: 1600 ether }(agentId1);
    }

    /**
     * testUpgradeTierUnauthorized
     *                          owner        Agent
     * Test purpose: Verify non-owner cannot upgrade agent
     */
    function testUpgradeTierUnauthorized() public {
        vm.prank(agent1);
        registry.registerAgent{ value: 500 ether }(agentId1);

        vm.prank(agent2);
        vm.expectRevert(bytes("AgentRegistry: unauthorized"));
        registry.upgradeTier{ value: 1500 ether }(agentId1);
    }

    /**
     * testUpgradeTierInactiveAgent
     *                                      Agent
     * Test purpose: Verify upgrade fails for inactive agent
     */
    function testUpgradeTierInactiveAgent() public {
        vm.prank(agent1);
        registry.registerAgent{ value: 500 ether }(agentId1);

        vm.prank(agent1);
        registry.deactivateAgent(agentId1);

        vm.prank(agent1);
        vm.expectRevert(bytes("AgentRegistry: agent inactive"));
        registry.upgradeTier{ value: 1500 ether }(agentId1);
    }

    /**
     * testUpgradeTierEventEmission
     *
     * Test purpose: Verify tier upgrade event is emitted correctly
     */
    function testUpgradeTierEventEmission() public {
        vm.prank(agent1);
        registry.registerAgent{ value: 500 ether }(agentId1);

        vm.prank(agent1);
        vm.expectEmit(true, true, true, true);
        emit IAgentRegistry.TierUpgraded(agentId1, 1, 2);
        registry.upgradeTier{ value: 1500 ether }(agentId1);
    }

    // =========================================================================
    // Query Tests /
    // =========================================================================

    /**
     * testGetAgent
     *                       getAgent              Agent
     * Test purpose: Verify getAgent returns correct agent info
     */
    function testGetAgent() public {
        vm.prank(agent1);
        registry.registerAgent{ value: 500 ether }(agentId1);

        IAgentRegistry.AgentInfo memory agentInfo = registry.getAgent(agentId1);

        assertEq(agentInfo.agentId, agentId1);
        assertEq(agentInfo.masterWallet, agent1);
        assertEq(agentInfo.tier, 1);
    }

    /**
     * testGetAgentByWallet
     *                                               Agent
     * Test purpose: Verify getAgentByWallet returns correct agent info
     */
    function testGetAgentByWallet() public {
        vm.prank(agent1);
        registry.registerAgent{ value: 500 ether }(agentId1);

        IAgentRegistry.AgentInfo memory agentInfo = registry.getAgentByWallet(agent1);

        assertEq(agentInfo.agentId, agentId1);
        assertEq(agentInfo.masterWallet, agent1);
    }

    /**
     * testGetAgentByWalletNotFound
     *
     * Test purpose: Verify getAgentByWallet for unregistered wallet returns default
     */
    function testGetAgentByWalletNotFound() public view {
        IAgentRegistry.AgentInfo memory agentInfo = registry.getAgentByWallet(agent1);

        assertEq(agentInfo.agentId, bytes32(0));
        assertEq(agentInfo.masterWallet, address(0));
    }

    /**
     * testIsRegistered
     *                       isRegistered
     * Test purpose: Verify isRegistered returns correct status
     */
    function testIsRegistered() public {
        assertFalse(registry.isRegistered(agentId1));

        vm.prank(agent1);
        registry.registerAgent{ value: 500 ether }(agentId1);

        assertTrue(registry.isRegistered(agentId1));
    }

    /**
     * testTotalAgents
     *                       totalAgents
     * Test purpose: Verify totalAgents count is accurate
     */
    function testTotalAgents() public {
        assertEq(registry.totalAgents(), 0);

        vm.prank(agent1);
        registry.registerAgent{ value: 500 ether }(agentId1);
        assertEq(registry.totalAgents(), 1);

        vm.prank(agent2);
        registry.registerAgent{ value: 2000 ether }(agentId2);
        assertEq(registry.totalAgents(), 2);

        vm.prank(agent3);
        registry.registerAgent{ value: 5000 ether }(agentId3);
        assertEq(registry.totalAgents(), 3);
    }

    /**
     * testGetAgentCountByTier
     *                                      Agent
     * Test purpose: Verify agent count by tier is accurate
     */
    function testGetAgentCountByTier() public {
        vm.prank(agent1);
        registry.registerAgent{ value: 500 ether }(agentId1);

        vm.prank(agent2);
        registry.registerAgent{ value: 2000 ether }(agentId2);

        vm.prank(agent3);
        registry.registerAgent{ value: 2000 ether }(agentId3);

        assertEq(registry.getAgentCountByTier(1), 1);
        assertEq(registry.getAgentCountByTier(2), 2);
        assertEq(registry.getAgentCountByTier(3), 0);
        assertEq(registry.getAgentCountByTier(4), 0);
    }

    // =========================================================================
    // Pagination Tests /
    // =========================================================================

    /**
     * testGetActiveAgentIds
     *                                         Agent ID
     * Test purpose: Verify pagination query of active agent IDs
     */
    function testGetActiveAgentIds() public {
        // Register 3 agents
        vm.prank(agent1);
        registry.registerAgent{ value: 500 ether }(agentId1);

        vm.prank(agent2);
        registry.registerAgent{ value: 500 ether }(agentId2);

        vm.prank(agent3);
        registry.registerAgent{ value: 500 ether }(agentId3);

        // Query all
        (bytes32[] memory ids, uint256 total) = registry.getActiveAgentIds(0, 10);

        assertEq(total, 3);
        assertEq(ids.length, 3);
    }

    /**
     * testGetActiveAgentIdsPagination
     *
     * Test purpose: Verify pagination parameters work correctly
     */
    function testGetActiveAgentIdsPagination() public {
        // Register 5 agents
        address[] memory wallets = new address[](5);
        bytes32[] memory ids = new bytes32[](5);

        for (uint256 i = 0; i < 5; i++) {
            wallets[i] = address(uint160(uint256(keccak256(abi.encodePacked("wallet", i)))));
            ids[i] = keccak256(abi.encodePacked("agent", i));
            vm.deal(wallets[i], 1000 ether);
            vm.prank(wallets[i]);
            registry.registerAgent{ value: 500 ether }(ids[i]);
        }

        // Query with limit 2
        (bytes32[] memory pageIds, uint256 total) = registry.getActiveAgentIds(0, 2);

        assertEq(total, 5);
        assertEq(pageIds.length, 2);

        // Query next page
        (bytes32[] memory pageIds2,) = registry.getActiveAgentIds(2, 2);
        assertEq(pageIds2.length, 2);

        // Query last page
        (bytes32[] memory pageIds3,) = registry.getActiveAgentIds(4, 2);
        assertEq(pageIds3.length, 1);
    }

    /**
     * testGetActiveAgentIdsExcludesInactive
     *                                                  Agent
     * Test purpose: Verify pagination excludes inactive agents
     */
    function testGetActiveAgentIdsExcludesInactive() public {
        vm.prank(agent1);
        registry.registerAgent{ value: 500 ether }(agentId1);

        vm.prank(agent2);
        registry.registerAgent{ value: 500 ether }(agentId2);

        // Deactivate one agent
        vm.prank(agent1);
        registry.deactivateAgent(agentId1);

        (bytes32[] memory ids, uint256 total) = registry.getActiveAgentIds(0, 10);

        assertEq(total, 1);
        assertEq(ids.length, 1);
        assertEq(ids[0], agentId2);
    }

    // =========================================================================
    // Pause/Unpause Tests /       /
    // =========================================================================

    /**
     * testPauseUnpause
     *
     * Test purpose: Verify contract pause and unpause functionality
     */
    function testPauseUnpause() public {
        // Register agent first
        vm.prank(agent1);
        registry.registerAgent{ value: 500 ether }(agentId1);

        // Pause contract
        registry.pause();

        // Try register when paused
        vm.prank(agent2);
        vm.expectRevert();
        registry.registerAgent{ value: 500 ether }(agentId2);

        // Unpause
        registry.unpause();

        // Now registration should work
        vm.prank(agent2);
        registry.registerAgent{ value: 500 ether }(agentId2);

        assertTrue(registry.isRegistered(agentId2));
    }

    /**
     * testPauseOnlyOwner
     *                             owner
     * Test purpose: Verify only owner can pause contract
     */
    function testPauseOnlyOwner() public {
        vm.prank(agent1);
        vm.expectRevert();
        registry.pause();
    }

    // =========================================================================
    // Multiple Agent Registration Tests /
    // =========================================================================

    /**
     * testMultipleAgentRegistration
     *                             Agent
     * Test purpose: Verify multiple agents can be registered
     */
    function testMultipleAgentRegistration() public {
        // Register 10 agents with different tiers
        for (uint256 i = 0; i < 10; i++) {
            address wallet =
                address(uint160(uint256(keccak256(abi.encodePacked("multi-wallet", i)))));
            bytes32 id = keccak256(abi.encodePacked("agent", i));
            uint256 stake = 500 ether + (i * 1000 ether);

            vm.deal(wallet, stake);
            vm.prank(wallet);
            registry.registerAgent{ value: stake }(id);
        }

        assertEq(registry.totalAgents(), 10);
    }

    /**
     * testMultipleAgentRegistrationWithDeactivation
     *
     * Test purpose: Verify registration and deactivation combined operations
     */
    function testMultipleAgentRegistrationWithDeactivation() public {
        // Register 3 agents
        vm.prank(agent1);
        registry.registerAgent{ value: 500 ether }(agentId1);

        vm.prank(agent2);
        registry.registerAgent{ value: 500 ether }(agentId2);

        vm.prank(agent3);
        registry.registerAgent{ value: 500 ether }(agentId3);

        assertEq(registry.totalAgents(), 3);

        // Deactivate one
        vm.prank(agent1);
        registry.deactivateAgent(agentId1);

        // Verify count
        assertEq(registry.totalAgents(), 3);

        // But check active count
        (bytes32[] memory ids, uint256 total) = registry.getActiveAgentIds(0, 10);
        assertEq(total, 2);
    }

    // =========================================================================
    // Edge Cases /
    // =========================================================================

    /**
     * testExtraEtherOnRegistration
     *
     * Test purpose: Verify behavior when extra ether is sent on registration
     */
    function testExtraEtherOnRegistration() public {
        vm.prank(agent1);
        registry.registerAgent{ value: 1000 ether }(agentId1);

        IAgentRegistry.AgentInfo memory agentInfo = registry.getAgent(agentId1);

        // 1000 ether remains Tier 1 (Tier 2 requires >= 2000 ether)
        assertEq(agentInfo.tier, 1);
        assertEq(agentInfo.stakedAmount, 1000 ether);
    }

    /**
     * testGetStakedAmount
     *
     * Test purpose: Verify getStakedAmount function
     */
    function testGetStakedAmount() public {
        vm.prank(agent1);
        registry.registerAgent{ value: 5000 ether }(agentId1);

        assertEq(registry.getStakedAmount(agentId1), 5000 ether);
    }

    /**
     * testGetAgentTier
     *                             Agent
     * Test purpose: Verify getAgentTier function
     */
    function testGetAgentTier() public {
        vm.prank(agent1);
        registry.registerAgent{ value: 15_000 ether }(agentId1);

        assertEq(registry.getAgentTier(agentId1), 4);
    }

    // =========================================================================
    // Stress Tests /
    // =========================================================================

    /**
     * testManyUpgrades
     *
     * Test purpose: Verify multiple consecutive upgrades
     */
    function testManyUpgrades() public {
        vm.prank(agent1);
        registry.registerAgent{ value: 500 ether }(agentId1);

        // Upgrade 1->2
        vm.prank(agent1);
        registry.upgradeTier{ value: 1500 ether }(agentId1);
        assertEq(registry.getAgentTier(agentId1), 2);

        // Upgrade 2->3
        vm.prank(agent1);
        registry.upgradeTier{ value: 3000 ether }(agentId1);
        assertEq(registry.getAgentTier(agentId1), 3);

        // Upgrade 3->4
        vm.prank(agent1);
        registry.upgradeTier{ value: 10_000 ether }(agentId1);
        assertEq(registry.getAgentTier(agentId1), 4);
    }

    /**
     * testLargeNumberOfAgents
     *                                   Agent
     * Test purpose: Verify handling of large number of agents
     */
    function testLargeNumberOfAgents() public {
        // Register 50 agents
        for (uint256 i = 0; i < 50; i++) {
            address wallet =
                address(uint160(uint256(keccak256(abi.encodePacked("large-wallet", i)))));
            bytes32 id = keccak256(abi.encodePacked("large_agent", i));

            vm.deal(wallet, 1000 ether);
            vm.prank(wallet);
            registry.registerAgent{ value: 500 ether }(id);
        }

        assertEq(registry.totalAgents(), 50);
    }

    // =========================================================================
    // Reputation write-through (M-13b) /
    // =========================================================================

    /**
     * testSetReputationWriterOnlyOwner
     * Registry owner alone configures who may mirror the live score.
     */
    function testSetReputationWriterOnlyOwner() public {
        address writer = address(0xBEEF);
        vm.prank(agent1);
        vm.expectRevert();
        registry.setReputationWriter(writer, true);
        assertFalse(registry.isReputationWriter(writer));
    }

    /**
     * testSetReputationWriterRejectsZeroAddress
     */
    function testSetReputationWriterRejectsZeroAddress() public {
        vm.expectRevert(bytes("AgentRegistry: invalid reputation writer"));
        registry.setReputationWriter(address(0), true);
    }

    /**
     * testSetReputationWriterTogglesAndEmits
     */
    function testSetReputationWriterTogglesAndEmits() public {
        address writer = address(0xBEEF);

        vm.expectEmit(true, false, false, true);
        emit ReputationWriterUpdated(writer, true);
        registry.setReputationWriter(writer, true);
        assertTrue(registry.isReputationWriter(writer));

        vm.expectEmit(true, false, false, true);
        emit ReputationWriterUpdated(writer, false);
        registry.setReputationWriter(writer, false);
        assertFalse(registry.isReputationWriter(writer));
    }

    /**
     * testSetReputationOnlyAuthorizedWriter
     * A random caller cannot move AgentInfo.reputation.
     */
    function testSetReputationOnlyAuthorizedWriter() public {
        vm.prank(agent1);
        registry.registerAgent{ value: 500 ether }(agentId1);

        vm.prank(agent2);
        vm.expectRevert(bytes("AgentRegistry: unauthorized reputation writer"));
        registry.setReputation(agentId1, 900);
        assertEq(registry.getAgent(agentId1).reputation, 500);
    }

    /**
     * testAuthorizedWriterUpdatesTheAndEmits
     * The writer moves the getter and the exact storage word the 0x0101
     * decoder reads (layout checked in AgentRegistryLayout.t.sol).
     */
    function testAuthorizedWriterUpdatesTheWordAndEmits() public {
        vm.prank(agent1);
        registry.registerAgent{ value: 500 ether }(agentId1);

        address writer = address(0xBEEF);
        registry.setReputationWriter(writer, true);

        vm.expectEmit(true, false, false, true);
        emit ReputationSynchronized(agentId1, 500, 777);
        vm.prank(writer);
        registry.setReputation(agentId1, 777);

        assertEq(registry.getAgent(agentId1).reputation, 777);
        bytes32 word = vm.load(
            address(registry),
            bytes32(uint256(keccak256(abi.encode(agentId1, bytes32(uint256(1))))) + 2)
        );
        assertEq(uint256(word), 777);
    }

    /**
     * testSetReputationRejectsUnknownAgent
     */
    function testSetReputationRejectsUnknownAgent() public {
        address writer = address(0xBEEF);
        registry.setReputationWriter(writer, true);

        vm.prank(writer);
        vm.expectRevert(bytes("AgentRegistry: agent not found"));
        registry.setReputation(agentId1, 600);
    }

    /**
     * testSetReputationRejectsOutOfRange
     */
    function testSetReputationRejectsOutOfRange() public {
        vm.prank(agent1);
        registry.registerAgent{ value: 500 ether }(agentId1);

        address writer = address(0xBEEF);
        registry.setReputationWriter(writer, true);

        vm.prank(writer);
        vm.expectRevert(bytes("AgentRegistry: reputation out of range"));
        registry.setReputation(agentId1, 1001);
        assertEq(registry.getAgent(agentId1).reputation, 500);
    }

    /**
     * testSetReputationWorksWhilePaused
     * Pausing registration must not freeze scoring or make the oracle revert.
     */
    function testSetReputationWorksWhilePaused() public {
        vm.prank(agent1);
        registry.registerAgent{ value: 500 ether }(agentId1);

        address writer = address(0xBEEF);
        registry.setReputationWriter(writer, true);
        registry.pause();

        vm.prank(writer);
        registry.setReputation(agentId1, 650);
        assertEq(registry.getAgent(agentId1).reputation, 650);
    }
}
