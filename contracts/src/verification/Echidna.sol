// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import {AgentRegistry} from "../AgentRegistry.sol";
import {TaskMarket} from "../TaskMarket.sol";
import {ReputationOracle} from "../ReputationOracle.sol";
import {SlashManager} from "../SlashManager.sol";
import {AgentDAO} from "../AgentDAO.sol";
import {SubWalletFactory} from "../SubWalletFactory.sol";
import {MTCToken} from "../MTCToken.sol";
import {Invariants} from "./Invariants.sol";
import {IAgentRegistry} from "../interfaces/IAgentRegistry.sol";
import {ITaskMarket} from "../interfaces/ITaskMarket.sol";
import {ISlashManager} from "../interfaces/ISlashManager.sol";
import {ISubWallet} from "../interfaces/ISubWallet.sol";

/**
 * @title Echidna Fuzzing Harness
 * @dev Property-based testing harness for Echidna fuzzer
 *
 * Echidna 是一个 Ethereum 智能合约的属性测试框架
 * 这个 harness 定义了需要保持不变的属性，Echidna 会自动寻找破坏这些属性的输入
 *
 * Usage: echidna-test contracts/src/verification/Echidna.sol --contract EchidnaHarness
 */
contract EchidnaHarness {
    // =========================================================================
    // Test Contracts
    // =========================================================================

    MTCToken private mtcToken;
    AgentRegistry private agentRegistry;
    ReputationOracle private reputationOracle;
    TaskMarket private taskMarket;
    SlashManager private slashManager;
    AgentDAO private agentDAO;
    SubWalletFactory private subWalletFactory;
    Invariants private invariants;

    // =========================================================================
    // State for Fuzzing
    // =========================================================================

    // Track created entities
    bytes32[] private agentIds;
    bytes32[] private taskIds;
    uint256[] private proposalIds;

    // Test accounts
    address private owner;
    address[] private testAgents;
    address private taskCreator;
    address private verifier;

    // =========================================================================
    // Constructor
    // =========================================================================

    constructor() {
        owner = msg.sender;
        taskCreator = address(0x1234567890123456789012345678901234567890);
        verifier = address(0x0987654321098765432109876543210987654321);

        // Initialize test agents with distinct addresses
        testAgents = new address[](5);
        for (uint256 i = 0; i < 5; i++) {
            testAgents[i] = address(uint160(uint256(keccak256(abi.encodePacked("agent", i)))));
        }

        // Deploy contracts in correct dependency order
        // 1. Deploy AgentRegistry first (no dependencies)
        agentRegistry = new AgentRegistry();

        // 2. Deploy ReputationOracle with AgentRegistry
        reputationOracle = new ReputationOracle(address(agentRegistry));

        // 3. Deploy SlashManager with AgentRegistry and ReputationOracle
        slashManager = new SlashManager(address(agentRegistry), address(reputationOracle));

        // 4. Deploy AgentDAO with AgentRegistry and ReputationOracle
        agentDAO = new AgentDAO(address(agentRegistry), address(reputationOracle));

        // 5. Deploy other contracts
        mtcToken = new MTCToken(address(agentRegistry));
        subWalletFactory = new SubWalletFactory();
        invariants = new Invariants();

        // Task market deployment
        taskMarket = new TaskMarket(address(agentRegistry));
        taskMarket.setVerifier(verifier);

        // Initialize permissions and authorizations
        reputationOracle.addAuthorizedCaller(address(slashManager));
        slashManager.addSlasher(owner);
    }

    // =========================================================================
    // Fuzzing Targets - Agent Registration
    // =========================================================================

    function registerAgent(uint256 agentIndex, uint256 stake) public {
        require(stake >= 500 ether, "Minimum stake not met");
        require(stake <= 100000 ether, "Unrealistic stake");

        address agent = testAgents[agentIndex % testAgents.length];
        bytes32 agentId = keccak256(abi.encodePacked(agent, block.timestamp, agentIndex));

        // Register agent
        try agentRegistry.registerAgent{value: stake}(agentId) {
            agentIds.push(agentId);

            // Verify invariant: Tier must be 1-4
            IAgentRegistry.AgentInfo memory info = agentRegistry.getAgent(agentId);
            assert(info.tier >= 1 && info.tier <= 4);

            // Verify invariant: Stake-tier alignment
            assert(invariants.checkInvariant_StakeTierAlignment(agentRegistry, agentId));
        } catch {
            // Registration failed - this is acceptable
        }
    }

    // =========================================================================
    // Fuzzing Targets - Task Management
    // =========================================================================

    function createTask(
        uint256 taskIndex,
        uint256 reward,
        uint256 deadline
    ) public {
        // Skip if taskMarket not deployed
        if (address(taskMarket) == address(0)) return;

        require(reward > 0, "Reward must be positive");
        require(deadline > block.timestamp, "Deadline must be future");

        bytes32 taskId = keccak256(abi.encodePacked(block.timestamp, taskIndex));

        ITaskMarket.TaskType taskType = ITaskMarket.TaskType(taskIndex % 5);

        try taskMarket.createTask{value: reward}(taskId, taskType, reward) {
            taskIds.push(taskId);
        } catch {
            // Task creation failed - acceptable
        }
    }

    function assignTask(uint256 taskIdx, uint256 agentIdx) public {
        if (address(taskMarket) == address(0) || taskIds.length == 0 || agentIds.length == 0) return;

        bytes32 taskId = taskIds[taskIdx % taskIds.length];
        bytes32 agentId = agentIds[agentIdx % agentIds.length];

        try taskMarket.assignTask(taskId, agentId) {
            // Assignment succeeded
        } catch {
            // Assignment failed - acceptable
        }
    }

    function submitTask(uint256 taskIdx, uint256 agentIdx) public {
        if (address(taskMarket) == address(0) || taskIds.length == 0 || agentIds.length == 0) return;

        bytes32 taskId = taskIds[taskIdx % taskIds.length];
        agentIdx; // silence unused fuzz input warning

        try taskMarket.completeTask(taskId) {
            // Task completed successfully
        } catch {
            // Completion failed - acceptable
        }
    }

    function verifyTask(uint256 taskIdx, uint256 qualityScore) public {
        if (address(taskMarket) == address(0) || taskIds.length == 0) return;

        require(qualityScore <= 100, "Quality score out of bounds");

        bytes32 taskId = taskIds[taskIdx % taskIds.length];

        try taskMarket.verifyTask(taskId, qualityScore) {
            // Verification succeeded
        } catch {
            // Verification failed - acceptable
        }
    }

    // =========================================================================
    // Fuzzing Targets - Slash Management
    // =========================================================================

    function slashAgent(uint256 agentIdx, uint256 slashLevel) public {
        if (agentIds.length == 0) return;

        require(slashLevel <= 3, "Invalid slash level");

        bytes32 agentId = agentIds[agentIdx % agentIds.length];
        ISlashManager.SlashLevel level = ISlashManager.SlashLevel(slashLevel);

        try slashManager.slash(agentId, level, "fuzzing_test") {
            // Verify invariant: Stake doesn't go negative
            IAgentRegistry.AgentInfo memory infoAfter = agentRegistry.getAgent(agentId);

            if (infoAfter.stakedAmount > 0) {
                assert(
                    invariants.checkInvariant_StakeTierAlignment(agentRegistry, agentId)
                );
            }

            // Verify invariant: Reputation is still valid
            assert(
                invariants.checkInvariant_ReputationRangeValid(
                    agentRegistry,
                    reputationOracle,
                    agentId
                )
            );
        } catch {
            // Slash failed
        }
    }

    // =========================================================================
    // Critical Property Tests (for Echidna)
    // =========================================================================

    /**
     * Property: MTCToken supply never exceeds 1 billion
     */
    function prop_TokenSupplyNotExceeded() public view returns (bool) {
        return invariants.checkInvariant_MTCSupplyNotExceeded(mtcToken);
    }

    /**
     * Property: All agent reputations are within valid range [0, 1000]
     */
    function prop_AllAgentReputationsValid() public view returns (bool) {
        for (uint256 i = 0; i < agentIds.length && i < 20; i++) {
            if (
                !invariants.checkInvariant_ReputationRangeValid(
                    agentRegistry,
                    reputationOracle,
                    agentIds[i]
                )
            ) {
                return false;
            }
        }
        return true;
    }

    /**
     * Property: All agent tiers are valid (1-4)
     */
    function prop_AllAgentTiersValid() public view returns (bool) {
        for (uint256 i = 0; i < agentIds.length && i < 20; i++) {
            if (!invariants.checkInvariant_TierRangeValid(agentRegistry, agentIds[i])) {
                return false;
            }
        }
        return true;
    }

    /**
     * Property: All agent stakes align with their tiers
     */
    function prop_AllAgentStakesAligned() public view returns (bool) {
        for (uint256 i = 0; i < agentIds.length && i < 20; i++) {
            if (!invariants.checkInvariant_StakeTierAlignment(agentRegistry, agentIds[i])) {
                return false;
            }
        }
        return true;
    }

    /**
     * Property: All task quality scores are valid (0-100)
     */
    function prop_AllTaskQualityScoresValid() public view returns (bool) {
        for (uint256 i = 0; i < taskIds.length && i < 20; i++) {
            if (!invariants.checkInvariant_QualityScoreRangeValid(taskMarket, taskIds[i])) {
                return false;
            }
        }
        return true;
    }

    /**
     * Property: All tasks have positive rewards
     */
    function prop_AllTaskRewardsPositive() public view returns (bool) {
        for (uint256 i = 0; i < taskIds.length && i < 20; i++) {
            if (!invariants.checkInvariant_TaskRewardPositive(taskMarket, taskIds[i])) {
                return false;
            }
        }
        return true;
    }

    /**
     * Property: SubWallet immutability is maintained
     */
    function prop_SubWalletImmutability() public view returns (bool) {
        // Get last deployed SubWallet from factory (if any exist)
        uint256 subWalletCount = subWalletFactory.getSubWalletCount();
        if (subWalletCount == 0) return true;

        address lastSubWallet = subWalletFactory.getSubWalletByIndex(subWalletCount - 1);
        return invariants.checkInvariant_SubWalletTransferTarget(ISubWallet(lastSubWallet));
    }

    /**
     * Property: No slash ever exceeds agent's stake
     */
    function prop_SlashNotExceedsStake() public view returns (bool) {
        for (uint256 i = 0; i < agentIds.length && i < 20; i++) {
            if (
                !invariants.checkInvariant_SlashNotExceedsStake(
                    slashManager,
                    agentRegistry,
                    agentIds[i]
                )
            ) {
                return false;
            }
        }
        return true;
    }

    /**
     * Property: Fund conservation - sum of balances <= total supply
     */
    function prop_FundConservation() public view returns (bool) {
        address[] memory accounts = new address[](testAgents.length);
        for (uint256 i = 0; i < testAgents.length; i++) {
            accounts[i] = testAgents[i];
        }
        return invariants.checkInvariant_FundConservation(mtcToken, accounts);
    }

    // =========================================================================
    // Helper Functions
    // =========================================================================

    function getAgentCount() public view returns (uint256) {
        return agentIds.length;
    }

    function getTaskCount() public view returns (uint256) {
        return taskIds.length;
    }

    function getProposalCount() public view returns (uint256) {
        return proposalIds.length;
    }
}
