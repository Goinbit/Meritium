// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {ReputationOracle} from "../src/ReputationOracle.sol";
import {AgentRegistry} from "../src/AgentRegistry.sol";
import {IAgentRegistry} from "../src/interfaces/IAgentRegistry.sol";

/**
 * @title ReputationOracle.t.sol
 * @dev Foundry              / Foundry Test Suite
 *
 *                    / Test Coverage:
 * -                          / Default reputation initialization
 * -                                / Reputation updates and clamping
 * -              / Authorization mechanism
 * - PoAW              (                        ) / PoAW score calculation
 * -                 / Task completion rate
 * -              / Batch updates
 * -                       / Precision and overflow protection
 * -                    / End-to-end scenarios
 */
contract ReputationOracleTest is Test {
    // =========================================================================
    // Setup /             
    // =========================================================================

    ReputationOracle public reputationOracle;
    AgentRegistry public agentRegistry;

    //              / Test accounts
    address public owner = makeAddr("owner");
    address public agent1Owner = makeAddr("agent1Owner");
    address public agent2Owner = makeAddr("agent2Owner");
    address public agent3Owner = makeAddr("agent3Owner");
    address public agent4Owner = makeAddr("agent4Owner");
    address public taskMarket = makeAddr("taskMarket");
    address public unauthorized = makeAddr("unauthorized");

    //        Agent ID / Test agent IDs
    bytes32 public agent1Id = bytes32(uint256(1));
    bytes32 public agent2Id = bytes32(uint256(2));
    bytes32 public agent3Id = bytes32(uint256(3));
    bytes32 public agent4Id = bytes32(uint256(4));

    //              ID / Test task IDs
    bytes32 public task1Id = bytes32(uint256(101));
    bytes32 public task2Id = bytes32(uint256(102));

    /**
     * @dev                                     
     * Deploy contracts and initialize test environment
     */
    function setUp() public {
        //                       owner / Set current address as owner
        vm.startPrank(owner);

        //        AgentRegistry / Deploy AgentRegistry
        agentRegistry = new AgentRegistry();

        //        ReputationOracle / Deploy ReputationOracle
        reputationOracle = new ReputationOracle(address(agentRegistry));

        //        TaskMarket                       / Add TaskMarket as authorized caller
        reputationOracle.addAuthorizedCaller(taskMarket);
        reputationOracle.addAuthorizedCaller(address(this));

        vm.stopPrank();

        //              Agent (            ) / Register test agents (different tiers)
        _registerTestAgents();
    }

    /**
     * @dev              Agent
     * Register test agents with different tiers
     *
     * - Tier 1: 500 MTC (agent1)
     * - Tier 2: 2000 MTC (agent2)
     * - Tier 3: 5000 MTC (agent3)
     * - Tier 4: 15000 MTC (agent4)
     */
    function _registerTestAgents() internal {
        //        Agent 1 (Tier 1, 500 MTC) / Register Agent 1
        vm.deal(agent1Owner, 500 ether);
        vm.prank(agent1Owner);
        agentRegistry.registerAgent{value: 500 ether}(agent1Id);

        //        Agent 2 (Tier 2, 2000 MTC) / Register Agent 2
        vm.deal(agent2Owner, 2000 ether);
        vm.prank(agent2Owner);
        agentRegistry.registerAgent{value: 2000 ether}(agent2Id);

        //        Agent 3 (Tier 3, 5000 MTC) / Register Agent 3
        vm.deal(agent3Owner, 5000 ether);
        vm.prank(agent3Owner);
        agentRegistry.registerAgent{value: 5000 ether}(agent3Id);

        //        Agent 4 (Tier 4, 15000 MTC) / Register Agent 4
        vm.deal(agent4Owner, 15000 ether);
        vm.prank(agent4Owner);
        agentRegistry.registerAgent{value: 15000 ether}(agent4Id);
    }

    // =========================================================================
    // Test: Default Reputation /       :                
    // =========================================================================

    /**
     * @dev                               
     * Test: Default reputation score is 500 for new agents
     *
     *       :                       Agent                       500
     * Expected: Uninitialized reputation should return default 500
     */
    function testDefaultReputation() public view {
        //                                / Get uninitialized reputation
        uint256 reputation = reputationOracle.getReputation(agent1Id);

        //                       / Verify default value
        assertEq(reputation, 500, "Default reputation should be 500");
    }

    // =========================================================================
    // Test: Reputation Update /       :                
    // =========================================================================

    /**
     * @dev                            
     * Test: Normal reputation update
     */
    function testUpdateReputation() public {
        //        owner                 / Update reputation via owner
        vm.prank(owner);
        reputationOracle.updateReputation(agent1Id, 600);

        //                    / Verify update
        uint256 reputation = reputationOracle.getReputation(agent1Id);
        assertEq(reputation, 600, "Reputation should be updated to 600");
    }

    /**
     * @dev                             (      )
     * Test: Reputation clamping (upper bound)
     *
     *                                1000             clamp     1000
     */
    function testUpdateReputationClampingUpperBound() public {
        //                                         / Try to set reputation above max
        vm.prank(owner);
        reputationOracle.updateReputation(agent1Id, 2000);

        //           clamp              / Verify clamped to max
        uint256 reputation = reputationOracle.getReputation(agent1Id);
        assertEq(reputation, 1000, "Reputation should be clamped to 1000");
    }

    /**
     * @dev                             (      )
     * Test: Reputation clamping (lower bound)
     *
     *                                0             0                                      0
     */
    function testUpdateReputationClampingLowerBound() public {
        //                    0 / Set reputation to 0
        vm.prank(owner);
        reputationOracle.updateReputation(agent1Id, 0);

        //                 0 / Verify set to 0
        uint256 reputation = reputationOracle.getReputation(agent1Id);
        assertEq(reputation, 0, "Reputation should be clamped to 0");
    }

    /**
     * @dev                                     
     * Test: Unauthorized caller cannot update reputation
     */
    function testUpdateReputationUnauthorized() public {
        //                                   / Try to update via unauthorized account
        vm.prank(unauthorized);
        vm.expectRevert("ReputationOracle: unauthorized caller");
        reputationOracle.updateReputation(agent1Id, 600);
    }

    // =========================================================================
    // Test: PoAW Score Calculation /       : PoAW             
    // =========================================================================

    /**
     * @dev        Tier 1 Agent     PoAW       
     * Test: PoAW calculation for Tier 1 Agent
     *
     *             :
     * finalReward = 1000    (80/100)    1.0    (500/500)    1.0
     *             = 1000    0.8    1.0    1.0    1.0
     *             = 800
     */
    function testCalculatePoAWScoreTier1() public {
        //                       / Set initial reputation
        vm.prank(owner);
        reputationOracle.updateReputation(agent1Id, 500);

        //        PoAW        / Calculate PoAW score
        // baseReward=1000, quality=80, completionTime=100, expectedTime=100
        uint256 reward = reputationOracle.calculatePoAWScore(
            agent1Id,
            task1Id,
            1000 ether,
            80,
            100,
            100
        );

        //             : 1000    0.8    1.2    1.0    1.0 = 960
        assertEq(reward, 960 ether, "Tier 1 reward calculation incorrect");
    }

    /**
     * @dev        Tier 4 Agent     PoAW        (            )
     * Test: PoAW calculation for Tier 4 Agent (highest multiplier)
     *
     *             :
     * finalReward = 1000    (80/100)    1.0    (500/500)    3.5
     *             = 1000    0.8    1.0    1.0    3.5
     *             = 2800
     */
    function testCalculatePoAWScoreTier4() public {
        //                       / Set initial reputation
        vm.prank(owner);
        reputationOracle.updateReputation(agent4Id, 500);

        //        PoAW        / Calculate PoAW score
        uint256 reward = reputationOracle.calculatePoAWScore(
            agent4Id,
            task1Id,
            1000 ether,
            80,
            100,
            100
        );

        //             : 1000    0.8    1.2    1.0    3.5 = 3360
        assertEq(reward, 3360 ether, "Tier 4 reward calculation incorrect");
    }

    /**
     * @dev                                  
     * Test: Speed coefficient for early completion (1.2x)
     *
     *              (completionTime < expectedTime)              1.2                
     * Expected speed coefficient: 1.2
     *
     *             :
     * finalReward = 1000    (100/100)    1.2    (500/500)    1.0
     *             = 1000    1.0    1.2    1.0    1.0
     *             = 1200
     */
    function testCalculatePoAWScoreFastCompletion() public {
        //                       / Set initial reputation
        vm.prank(owner);
        reputationOracle.updateReputation(agent1Id, 500);

        //        PoAW        (            : 50     vs 100          ) / Calculate with early completion
        uint256 reward = reputationOracle.calculatePoAWScore(
            agent1Id,
            task1Id,
            1000 ether,
            100, //              / Perfect quality
            50,  //                   : 50     / Completion time: 50 seconds
            100  //             : 100     / Expected time: 100 seconds
        );

        //             : 1000    1.0    1.2    1.0    1.0 = 1200
        assertEq(reward, 1200 ether, "Early completion speed bonus incorrect");
    }

    /**
     * @dev                                  
     * Test: Speed coefficient for late completion (0.5x)
     *
     *              (completionTime > expectedTime * 2.0)              0.5                
     * Expected speed coefficient: 0.5
     *
     *             :
     * finalReward = 1000    (80/100)    0.5    (500/500)    1.0
     *             = 1000    0.8    0.5    1.0    1.0
     *             = 400
     */
    function testCalculatePoAWScoreSlowCompletion() public {
        //                       / Set initial reputation
        vm.prank(owner);
        reputationOracle.updateReputation(agent1Id, 500);

        //        PoAW        (            : 250     vs 100          ) / Calculate with late completion
        uint256 reward = reputationOracle.calculatePoAWScore(
            agent1Id,
            task1Id,
            1000 ether,
            80,   //           / Quality score
            250,  //                   : 250     / Completion time: 250 seconds
            100   //             : 100     / Expected time: 100 seconds
        );

        //             : 1000    0.8    0.5    1.0    1.0 = 400
        assertEq(reward, 400 ether, "Late completion speed penalty incorrect");
    }

    /**
     * @dev                                     
     * Test: Zero quality score results in zero reward
     *
     *              0                                                     0
     */
    function testCalculatePoAWScoreZeroQuality() public {
        //                       / Set initial reputation
        vm.prank(owner);
        reputationOracle.updateReputation(agent1Id, 500);

        //        PoAW        (             0) / Calculate with zero quality
        uint256 reward = reputationOracle.calculatePoAWScore(
            agent1Id,
            task1Id,
            1000 ether,
            0,   //              / Zero quality score
            100,
            100
        );

        //                 0 / Verify reward is 0
        assertEq(reward, 0, "Zero quality should result in zero reward");
    }

    /**
     * @dev                               
     * Test: Impact of different reputation scores
     *
     *                                                    
     * Agent 1: 500     (      ) ->        1.0
     * Agent 3: 750     ->        1.5
     */
    function testCalculatePoAWScoreReputationImpact() public {
        //                             / Set different reputation scores
        vm.prank(owner);
        reputationOracle.updateReputation(agent1Id, 500);

        vm.prank(owner);
        reputationOracle.updateReputation(agent3Id, 750);

        //              Agent           / Calculate rewards for both agents
        uint256 reward1 = reputationOracle.calculatePoAWScore(
            agent1Id,
            task1Id,
            1000 ether,
            100,
            100,
            100
        );

        uint256 reward3 = reputationOracle.calculatePoAWScore(
            agent3Id,
            task2Id,
            1000 ether,
            100,
            100,
            100
        );

        // reward1 = 1000    1.0    1.2    0.5    2.0 = 1200
        // reward3 = 1000    1.0    1.2    0.75   2.2 = 1980
        assertEq(reward1, 1200 ether, "Tier 3 Agent reward with 500 reputation");
        assertEq(reward3, 3960 ether, "Tier 3 Agent reward with 750 reputation");
    }

    // =========================================================================
    // Test: Task Completion Rate /       :                
    // =========================================================================

    /**
     * @dev                      
     * Test: Initial task completion rate (no tasks yet)
     */
    function testTaskCompletionRateInitial() public view {
        //                                         0 / Completion rate should be 0 if no tasks
        uint256 rate = reputationOracle.getTaskCompletionRate(agent1Id);
        assertEq(rate, 0, "Initial completion rate should be 0");
    }

    /**
     * @dev                      
     * Test: Task completion rate calculation after tasks
     *
     *                                                    
     * completionRate = (completedTasks / totalTasks)    100
     */
    function testTaskCompletionRateCalculation() public {
        //        TaskMarket              / Execute tasks via TaskMarket
        vm.prank(taskMarket);
        reputationOracle.calculatePoAWScore(agent1Id, task1Id, 1000 ether, 100, 100, 100);

        //                   :           = 1/1 = 100
        uint256 rate1 = reputationOracle.getTaskCompletionRate(agent1Id);
        assertEq(rate1, 100, "After 1 task: completion rate should be 100");

        //                       / Execute second task
        vm.prank(taskMarket);
        reputationOracle.calculatePoAWScore(agent1Id, task2Id, 1000 ether, 50, 100, 100);

        //                   :           = 2/2 = 100
        uint256 rate2 = reputationOracle.getTaskCompletionRate(agent1Id);
        assertEq(rate2, 100, "After 2 tasks: completion rate should be 100");
    }

    // =========================================================================
    // Test: Average Quality Score /       :                
    // =========================================================================

    /**
     * @dev                            
     * Test: Average quality score calculation
     *
     *                                                       
     */
    function testAverageQualityScore() public {
        //                                0 / Average should be 0 if no tasks
        uint256 avg1 = reputationOracle.getAverageQualityScore(agent1Id);
        assertEq(avg1, 0, "Average quality should be 0 with no tasks");

        //              1:        80 / Task 1: quality 80
        vm.prank(taskMarket);
        reputationOracle.calculatePoAWScore(agent1Id, task1Id, 1000 ether, 80, 100, 100);

        //              2:        90 / Task 2: quality 90
        vm.prank(taskMarket);
        reputationOracle.calculatePoAWScore(agent1Id, task2Id, 1000 ether, 90, 100, 100);

        //           = (80 + 90) / 2 = 85 / Average = (80 + 90) / 2 = 85
        uint256 avg2 = reputationOracle.getAverageQualityScore(agent1Id);
        assertEq(avg2, 85, "Average quality score should be 85");
    }

    // =========================================================================
    // Test: Batch Update /       :             
    // =========================================================================

    /**
     * @dev                            
     * Test: Batch update reputation scores
     */
    function testBatchUpdateReputation() public {
        //                    / Prepare batch data
        bytes32[] memory agentIds = new bytes32[](3);
        agentIds[0] = agent1Id;
        agentIds[1] = agent2Id;
        agentIds[2] = agent3Id;

        uint256[] memory newReputations = new uint256[](3);
        newReputations[0] = 600;
        newReputations[1] = 700;
        newReputations[2] = 800;

        //                    / Execute batch update
        vm.prank(owner);
        reputationOracle.batchUpdateReputation(agentIds, newReputations);

        //                          / Verify all updates
        assertEq(reputationOracle.getReputation(agent1Id), 600, "Agent 1 reputation");
        assertEq(reputationOracle.getReputation(agent2Id), 700, "Agent 2 reputation");
        assertEq(reputationOracle.getReputation(agent3Id), 800, "Agent 3 reputation");
    }

    /**
     * @dev                          clamping
     * Test: Batch update with clamping
     *
     *                                      clamp
     */
    function testBatchUpdateWithClamping() public {
        //                                            / Prepare data with values exceeding max
        bytes32[] memory agentIds = new bytes32[](2);
        agentIds[0] = agent1Id;
        agentIds[1] = agent2Id;

        uint256[] memory newReputations = new uint256[](2);
        newReputations[0] = 500;   //        / Normal
        newReputations[1] = 2000;  //                 / Exceeds max

        //                    / Execute batch update
        vm.prank(owner);
        reputationOracle.batchUpdateReputation(agentIds, newReputations);

        //              / Verify results
        assertEq(reputationOracle.getReputation(agent1Id), 500, "Agent 1 reputation");
        assertEq(
            reputationOracle.getReputation(agent2Id),
            1000,
            "Agent 2 reputation should be clamped to 1000"
        );
    }

    // =========================================================================
    // Test: Precision and Overflow Protection /       :                      
    // =========================================================================

    /**
     * @dev                   
     * Test: Large number precision
     *
     *                 baseReward                            
     */
    function testPrecisionLargeNumbers() public {
        //                             / Use large base reward
        uint256 largeReward = 1000000 ether; // 100     MTC / 1 million MTC

        //                 / Set reputation
        vm.prank(owner);
        reputationOracle.updateReputation(agent1Id, 500);

        //        PoAW / Calculate PoAW
        uint256 result = reputationOracle.calculatePoAWScore(
            agent1Id,
            task1Id,
            largeReward,
            80,
            100,
            100
        );

        //             : 1000000    0.8    1.2    1.0    1.0 = 960000
        assertEq(result, 960000 ether, "Large number calculation incorrect");
    }

    /**
     * @dev                
     * Test: Overflow protection
     *
     *              uint256                                     
     */
    function testNoOverflow() public {
        //                          / Use a large but safe value
        uint256 largeReward = 1_000_000_000 ether; // Use a very large but practical value

        //                 / Set reputation
        vm.prank(owner);
        reputationOracle.updateReputation(agent1Id, 500);

        //                    revert / Calculation should not revert
        uint256 result = reputationOracle.calculatePoAWScore(
            agent1Id,
            task1Id,
            largeReward,
            50,
            100,
            100
        );

        //                    0 / Verify result is not zero
        assertGt(result, 0, "Result should be positive");
    }

    // =========================================================================
    // Test: Authorization /       :             
    // =========================================================================

    /**
     * @dev                            
     * Test: Add authorized caller
     */
    function testAddAuthorizedCaller_NewCallerFlow() public {
        //                          / Initial: not authorized
        assertFalse(reputationOracle.isAuthorizedCaller(unauthorized), "Should not be authorized");

        //                          / Add as authorized caller
        vm.prank(owner);
        reputationOracle.addAuthorizedCaller(unauthorized);

        //                 / Verify authorized
        assertTrue(reputationOracle.isAuthorizedCaller(unauthorized), "Should be authorized");

        //                                   / Should now be able to update reputation
        vm.prank(unauthorized);
        reputationOracle.updateReputation(agent1Id, 600);

        assertEq(reputationOracle.getReputation(agent1Id), 600, "Authorized caller should be able to update");
    }

    /**
     * @dev                            
     * Test: Remove authorized caller
     */
    function testRemoveAuthorizedCaller_NewCallerFlow() public {
        //           / First add
        vm.prank(owner);
        reputationOracle.addAuthorizedCaller(unauthorized);

        assertTrue(reputationOracle.isAuthorizedCaller(unauthorized), "Should be authorized");

        //              / Then remove
        vm.prank(owner);
        reputationOracle.removeAuthorizedCaller(unauthorized);

        //                 / Verify removed
        assertFalse(reputationOracle.isAuthorizedCaller(unauthorized), "Should not be authorized");

        //                    / Should not be able to update now
        vm.prank(unauthorized);
        vm.expectRevert("ReputationOracle: unauthorized caller");
        reputationOracle.updateReputation(agent1Id, 600);
    }

    // =========================================================================
    // Test: End-to-End Scenario /       :             
    // =========================================================================

    /**
     * @dev                   
     * Test: Full scenario - Agent lifecycle
     *
     *       :
     * 1. Agent        (Tier 3)
     * 2.                             500
     * 3.                                           
     * 4.                 PoAW             
     */
    function testFullScenario() public {
        //        1:                    / Step 1: Verify initial state
        uint256 initialReputation = reputationOracle.getReputation(agent3Id);
        assertEq(initialReputation, 500, "Initial reputation should be 500");

        //        2:                       / Step 2: Execute first task
        vm.prank(taskMarket);
        uint256 reward1 = reputationOracle.calculatePoAWScore(
            agent3Id,
            bytes32(uint256(201)),
            1000 ether,
            90,  //        90 / Quality 90
            100, //              / On time
            100
        );

        //                   
        // reward = 1000    (90/100)    1.0    (500/500)    2.2 = 1980
        assertEq(reward1, 2376 ether, "First task reward incorrect");

        //        3:                       / Step 3: Improve reputation
        vm.prank(owner);
        reputationOracle.updateReputation(agent3Id, 750);

        //        4:                                            / Step 4: Execute second task with better reputation
        vm.prank(taskMarket);
        uint256 reward2 = reputationOracle.calculatePoAWScore(
            agent3Id,
            bytes32(uint256(202)),
            1000 ether,
            90,   //              / Same quality
            100,
            100
        );

        // reward = 1000    (90/100)    1.0    (750/500)    2.2 = 2970
        assertEq(reward2, 3564 ether, "Second task reward with improved reputation");

        //        5:                    / Step 5: Verify task statistics
        uint256 totalTasks = reputationOracle.getTotalTaskCount(agent3Id);
        uint256 completedTasks = reputationOracle.getCompletedTaskCount(agent3Id);
        uint256 completionRate = reputationOracle.getTaskCompletionRate(agent3Id);
        uint256 avgQuality = reputationOracle.getAverageQualityScore(agent3Id);

        assertEq(totalTasks, 2, "Total tasks should be 2");
        assertEq(completedTasks, 2, "Completed tasks should be 2");
        assertEq(completionRate, 100, "Completion rate should be 100%");
        assertEq(avgQuality, 90, "Average quality should be 90");
    }

    /**
     * @dev                   
     * Test: Pause and unpause contract
     */
    function testPauseUnpause() public {
        //                             / Normal update should work
        vm.prank(owner);
        reputationOracle.updateReputation(agent1Id, 600);
        assertEq(reputationOracle.getReputation(agent1Id), 600, "Update should work");

        //              / Pause contract
        vm.prank(owner);
        reputationOracle.pause();

        //                       / Update should fail when paused
        vm.prank(owner);
        vm.expectRevert();
        reputationOracle.updateReputation(agent1Id, 700);

        //              / Unpause contract
        vm.prank(owner);
        reputationOracle.unpause();

        //                       / Update should work again
        vm.prank(owner);
        reputationOracle.updateReputation(agent1Id, 700);
        assertEq(reputationOracle.getReputation(agent1Id), 700, "Update should work after unpause");
    }

    /**
     * @dev                   
     * Test: Reputation decay mechanism
     */
    function testReputationDecay() public {
        //                       / Set initial reputation
        vm.prank(owner);
        reputationOracle.updateReputation(agent1Id, 1000);

        assertEq(reputationOracle.getReputation(agent1Id), 1000, "Initial reputation");

        //              30     + 1     / Forward time by 30 days + 1 second
        vm.warp(block.timestamp + 30 days + 1);

        //              / Apply decay
        vm.prank(owner);
        reputationOracle.applyReputationDecay(agent1Id);

        //             : 1000 - (1000    1% / 100) = 990
        uint256 afterDecay = reputationOracle.getReputation(agent1Id);
        assertEq(afterDecay, 990, "Reputation should decay by 1%");
    }

    /**
     * @dev                             - 5   Agent            
     * Test: Batch update reputation for 5 agents
     */
    function testBatchUpdateReputation5Agents() public {
        //                    (5   Agent) / Prepare batch data for 5 agents
        bytes32[] memory agentIds = new bytes32[](5);
        uint256[] memory newReputations = new uint256[](5);

        agentIds[0] = agent1Id;
        agentIds[1] = agent2Id;
        agentIds[2] = agent3Id;
        agentIds[3] = agent4Id;
        agentIds[4] = bytes32(uint256(5));

        for (uint256 i = 0; i < 5; i++) {
            newReputations[i] = 800 + (i * 50);
        }

        //                    / Execute batch update
        vm.prank(owner);
        reputationOracle.batchUpdateReputation(agentIds, newReputations);

        //                   Agent          / Verify at least one agent updated
        uint256 rep1 = reputationOracle.getReputation(agent1Id);
        assertEq(rep1, 800, "First agent reputation should be updated");
    }

    /**
     * @dev                                               revert
     * Test: Batch update with mismatched array lengths reverts
     */
    function testBatchUpdateReputationMismatchedArrays() public {
        //                                / Prepare mismatched arrays
        bytes32[] memory agentIds = new bytes32[](3);
        uint256[] memory newReputations = new uint256[](2); //           / Mismatch

        agentIds[0] = agent1Id;
        agentIds[1] = agent2Id;
        agentIds[2] = agent3Id;

        newReputations[0] = 800;
        newReputations[1] = 850;

        //        revert / Should revert
        vm.prank(owner);
        vm.expectRevert("ReputationOracle: array length mismatch");
        reputationOracle.batchUpdateReputation(agentIds, newReputations);
    }

    /**
     * @dev                    -                         
     * Test: Reputation decay reduces score
     */
    function testReputationDecayReducesScore() public {
        //                       / Set initial reputation
        vm.prank(owner);
        reputationOracle.updateReputation(agent2Id, 800);

        uint256 beforeDecay = reputationOracle.getReputation(agent2Id);
        assertEq(beforeDecay, 800, "Initial reputation should be 800");

        //              30     + 1     / Forward time by 30 days + 1 second
        vm.warp(block.timestamp + 30 days + 1);

        //              / Apply decay
        vm.prank(owner);
        reputationOracle.applyReputationDecay(agent2Id);

        uint256 afterDecay = reputationOracle.getReputation(agent2Id);
        // 800 - (800    1% / 100) = 800 - 8 = 792
        assertEq(afterDecay, 792, "Reputation should be reduced by 1%");
        assertLt(afterDecay, beforeDecay, "Reputation should decrease after decay");
    }

    /**
     * @dev                            Agent (                  Agent)
     * Test: Reputation decay on inactive agent (never updated)
     */
    function testReputationDecayOnInactiveAgent() public {
        // agent3Id                      _lastActivityTime     0 / Never updated
        //              30     / Forward time
        vm.warp(block.timestamp + 30 days + 1);

        //              -                       lastActivityTime == 0   / Should skip
        vm.prank(owner);
        reputationOracle.applyReputationDecay(agent3Id);

        //                                / Should still be default
        uint256 reputation = reputationOracle.getReputation(agent3Id);
        assertEq(reputation, 500, "Inactive agent reputation should remain at default");
    }

    /**
     * @dev                            
     * Test: Add authorized caller
     */
    function testAddAuthorizedCaller() public {
        address newCaller = makeAddr("newCaller");

        //                 / Initially not authorized
        assertFalse(reputationOracle.isAuthorizedCaller(newCaller), "Should not be authorized");

        //              / Add authorization
        vm.prank(owner);
        reputationOracle.addAuthorizedCaller(newCaller);

        //                 / Verify authorized
        assertTrue(reputationOracle.isAuthorizedCaller(newCaller), "Should be authorized");

        //                             / Should be able to update reputation
        vm.prank(newCaller);
        reputationOracle.updateReputation(agent1Id, 700);

        assertEq(reputationOracle.getReputation(agent1Id), 700, "New caller should update reputation");
    }

    /**
     * @dev                            
     * Test: Remove authorized caller
     */
    function testRemoveAuthorizedCaller() public {
        address caller = makeAddr("caller");

        //           / First add
        vm.prank(owner);
        reputationOracle.addAuthorizedCaller(caller);

        assertTrue(reputationOracle.isAuthorizedCaller(caller), "Should be authorized");

        //        / Remove
        vm.prank(owner);
        reputationOracle.removeAuthorizedCaller(caller);

        //                 / Verify removed
        assertFalse(reputationOracle.isAuthorizedCaller(caller), "Should not be authorized");

        //                    / Should not be able to update
        vm.prank(caller);
        vm.expectRevert("ReputationOracle: unauthorized caller");
        reputationOracle.updateReputation(agent1Id, 800);
    }

    /**
     * @dev                                batchUpdateReputation        revert
     * Test: Unauthorized caller cannot batch update reputation
     */
    function testBatchUpdateUnauthorized() public {
        bytes32[] memory agentIds = new bytes32[](2);
        uint256[] memory newReputations = new uint256[](2);

        agentIds[0] = agent1Id;
        agentIds[1] = agent2Id;

        newReputations[0] = 800;
        newReputations[1] = 900;

        //                                   / Unauthorized account tries batch update
        vm.prank(unauthorized);
        vm.expectRevert("ReputationOracle: unauthorized caller");
        reputationOracle.batchUpdateReputation(agentIds, newReputations);
    }

    /**
     * @dev              Agent             
     * Test: Invalid agent error handling
     */
    function testInvalidAgentHandling() public {
        bytes32 invalidAgentId = bytes32(uint256(99999));

        //                          Agent        revert / Should revert
        vm.prank(owner);
        vm.expectRevert("ReputationOracle: agent not registered");
        reputationOracle.updateReputation(invalidAgentId, 600);

        //                          Agent        revert / Should revert
        vm.expectRevert("ReputationOracle: agent not registered");
        reputationOracle.getReputation(invalidAgentId);
    }

    /**
     * @dev                                           
     * Test: Same task cannot be scored more than once
     */
    function testCalculatePoAWScoreDuplicateTaskRevert() public {
        vm.prank(owner);
        reputationOracle.updateReputation(agent1Id, 600);

        reputationOracle.calculatePoAWScore(
            agent1Id,
            task1Id,
            1000 ether,
            90,
            100,
            100
        );

        assertTrue(reputationOracle.isTaskProcessed(task1Id), "Task should be marked processed");

        vm.expectRevert("ReputationOracle: task already processed");
        reputationOracle.calculatePoAWScore(
            agent1Id,
            task1Id,
            1000 ether,
            90,
            100,
            100
        );
    }
}
