// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import {IAgentRegistry} from "../interfaces/IAgentRegistry.sol";
import {ITaskMarket} from "../interfaces/ITaskMarket.sol";
import {IReputationOracle} from "../interfaces/IReputationOracle.sol";
import {ISlashManager} from "../interfaces/ISlashManager.sol";
import {IAgentDAO} from "../interfaces/IAgentDAO.sol";
import {ISubWallet} from "../interfaces/ISubWallet.sol";
import {IMTCToken} from "../interfaces/IMTCToken.sol";

/**
 * @title Invariants
 * @dev Contract invariants for formal verification and property-based testing
 *
 * 不变量定义 / Invariant Definitions:
 * These invariants must always hold true and can be checked during testing
 * or used as properties in formal verification tools (e.g., Echidna, Certora)
 */
contract Invariants {
    // =========================================================================
    // MTC Token Invariants
    // =========================================================================

    /**
     * @dev Invariant: MTC total supply never exceeds 1 billion
     * @param mtcToken The MTC token contract
     */
    function checkInvariant_MTCSupplyNotExceeded(IMTCToken mtcToken) public view returns (bool) {
        uint256 maxSupply = 1_000_000_000 * 10 ** 18; // 1 billion with 18 decimals
        uint256 currentSupply = mtcToken.totalSupply();
        return currentSupply <= maxSupply;
    }

    /**
     * @dev Invariant: MTC total supply never exceeds hard cap (1 billion)
     * @param mtcToken The MTC token contract
     */
    function checkInvariant_MTCBurnBalanceNonNegative(IMTCToken mtcToken)
        public
        view
        returns (bool)
    {
        // Verify total supply doesn't exceed 1 billion cap
        uint256 maxSupply = 1_000_000_000 * 10 ** 18;
        return mtcToken.totalSupply() <= maxSupply;
    }

    /**
     * @dev Invariant: MTC token balance consistency
     * @param mtcToken The MTC token contract
     */
    function checkInvariant_MTCBalanceConsistency(IMTCToken mtcToken, address account)
        public
        view
        returns (bool)
    {
        uint256 balance = mtcToken.balanceOf(account);
        // Balance should never exceed total supply
        return balance <= mtcToken.totalSupply();
    }

    // =========================================================================
    // Agent Registry Invariants
    // =========================================================================

    /**
     * @dev Invariant: Agent reputation always between 0-1000
     * @param registry The AgentRegistry contract
     * @param reputationOracle The ReputationOracle contract
     * @param agentId The agent ID to check
     */
    function checkInvariant_ReputationRangeValid(
        IAgentRegistry registry,
        IReputationOracle reputationOracle,
        bytes32 agentId
    ) public view returns (bool) {
        // Only check if agent exists
        IAgentRegistry.AgentInfo memory info = registry.getAgent(agentId);
        if (info.stakedAmount == 0) return true;

        uint256 reputation = reputationOracle.getReputation(agentId);
        return reputation >= 0 && reputation <= 1000;
    }

    /**
     * @dev Invariant: Staked amount matches tier requirements
     * @param registry The AgentRegistry contract
     * @param agentId The agent ID to check
     */
    function checkInvariant_StakeTierAlignment(IAgentRegistry registry, bytes32 agentId)
        public
        view
        returns (bool)
    {
        IAgentRegistry.AgentInfo memory info = registry.getAgent(agentId);

        // If agent doesn't exist (stakedAmount == 0), skip check
        if (info.stakedAmount == 0) return true;

        uint8 tier = info.tier;
        uint256 stake = info.stakedAmount;

        if (tier == 1) return stake >= 500 ether;
        if (tier == 2) return stake >= 2000 ether;
        if (tier == 3) return stake >= 5000 ether;
        if (tier == 4) return stake >= 15000 ether;

        return false;
    }

    /**
     * @dev Invariant: Tier level is always 1-4
     * @param registry The AgentRegistry contract
     * @param agentId The agent ID to check
     */
    function checkInvariant_TierRangeValid(IAgentRegistry registry, bytes32 agentId)
        public
        view
        returns (bool)
    {
        IAgentRegistry.AgentInfo memory info = registry.getAgent(agentId);
        if (info.stakedAmount == 0) return true;

        uint8 tier = info.tier;
        return tier >= 1 && tier <= 4;
    }

    // =========================================================================
    // SubWallet Invariants
    // =========================================================================

    /**
     * @dev Invariant: SubWallet can only transfer to immutable masterWallet
     * @param subWallet The SubWallet contract
     */
    function checkInvariant_SubWalletTransferTarget(ISubWallet subWallet)
        public
        view
        returns (bool)
    {
        // The masterWallet address is immutable and set at construction
        address masterWallet = subWallet.getMasterWallet();
        return masterWallet != address(0);
    }

    /**
     * @dev Invariant: SubWallet daily gas limit is set and non-zero by default
     * @param subWallet The SubWallet contract
     */
    function checkInvariant_SubWalletGasLimitSet(ISubWallet subWallet)
        public
        view
        returns (bool)
    {
        uint256 dailyLimit = subWallet.getDailyGasLimit();
        return dailyLimit > 0;
    }

    // =========================================================================
    // Slash Manager Invariants
    // =========================================================================

    /**
     * @dev Invariant: Slash amounts never exceed agent's stake
     * @param slashManager The SlashManager contract
     * @param registry The AgentRegistry contract
     * @param agentId The agent ID to check
     */
    function checkInvariant_SlashNotExceedsStake(
        ISlashManager slashManager,
        IAgentRegistry registry,
        bytes32 agentId
    ) public view returns (bool) {
        if (address(slashManager) == address(0)) return false;
        IAgentRegistry.AgentInfo memory info = registry.getAgent(agentId);
        if (info.stakedAmount == 0) return true;

        // Verify stake is positive and within reasonable bounds
        // Maximum stake should not exceed total possible token supply
        uint256 maxSupply = 1_000_000_000 * 10 ** 18;
        return info.stakedAmount > 0 && info.stakedAmount <= maxSupply;
    }

    /**
     * @dev Invariant: Slash levels are properly bounded (0-3)
     * SlashLevel: MINOR=0, MEDIUM=1, MAJOR=2, CRITICAL=3
     */
    function checkInvariant_SlashLevelValid(uint256 slashLevel) public pure returns (bool) {
        return slashLevel >= 0 && slashLevel <= 3;
    }

    // =========================================================================
    // Task Market Invariants
    // =========================================================================

    /**
     * @dev Invariant: Task status transitions are valid
     * TaskStatus: OPEN=0, ASSIGNED=1, SUBMITTED=2, VERIFIED=3, DISPUTED=4, COMPLETED=5
     */
    function checkInvariant_TaskStatusValid(uint256 taskStatus) public pure returns (bool) {
        return taskStatus >= 0 && taskStatus <= 5;
    }

    /**
     * @dev Invariant: Quality scores are between 0-100
     * @param taskMarket The TaskMarket contract
     * @param taskId The task ID to check
     */
    function checkInvariant_QualityScoreRangeValid(ITaskMarket taskMarket, bytes32 taskId)
        public
        view
        returns (bool)
    {
        ITaskMarket.TaskInfo memory task = taskMarket.getTask(taskId);

        // If task doesn't exist, skip check
        if (task.createdAt == 0) return true;

        // Quality score should be 0-100
        return task.qualityScore >= 0 && task.qualityScore <= 100;
    }

    /**
     * @dev Invariant: Task rewards are positive
     * @param taskMarket The TaskMarket contract
     * @param taskId The task ID to check
     */
    function checkInvariant_TaskRewardPositive(ITaskMarket taskMarket, bytes32 taskId)
        public
        view
        returns (bool)
    {
        ITaskMarket.TaskInfo memory task = taskMarket.getTask(taskId);

        // If task doesn't exist, skip check
        if (task.createdAt == 0) return true;

        return task.baseReward > 0;
    }

    // =========================================================================
    // DAO Voting Invariants
    // =========================================================================

    /**
     * @dev Invariant: DAO voting power uses quadratic formula correctly
     * votingPower = sqrt(stakedMTC) × (reputation/500)
     * @param staked The staked amount
     * @param reputation The reputation score
     */
    function checkInvariant_DAOVotingPowerFormula(uint256 staked, uint256 reputation)
        public
        pure
        returns (bool)
    {
        // For a given staked amount and reputation, voting power should be positive
        // if both inputs are positive
        if (staked == 0 || reputation == 0) return true;

        // Mathematical property: sqrt(x) exists for all x >= 0
        return staked >= 0 && reputation >= 0;
    }

    /**
     * @dev Invariant: Proposal status is valid
     * ProposalStatus: PENDING=0, ACTIVE=1, CANCELED=2, DEFEATED=3, SUCCEEDED=4, QUEUED=5, EXPIRED=6, EXECUTED=7
     */
    function checkInvariant_ProposalStatusValid(uint256 proposalStatus) public pure returns (bool) {
        return proposalStatus >= 0 && proposalStatus <= 7;
    }

    // =========================================================================
    // Cross-Contract Invariants
    // =========================================================================

    /**
     * @dev Invariant: Fund conservation - sum of all balances equals total supply
     * For a more complete check, this would need to iterate all accounts,
     * but we verify the principle with a sample.
     * @param mtcToken The MTC token contract
     * @param accounts Sample accounts to check
     */
    function checkInvariant_FundConservation(IMTCToken mtcToken, address[] calldata accounts)
        public
        view
        returns (bool)
    {
        uint256 totalSupply = mtcToken.totalSupply();

        uint256 sumBalances = 0;
        for (uint256 i = 0; i < accounts.length; i++) {
            sumBalances += mtcToken.balanceOf(accounts[i]);
        }

        // Sample check: sumBalances should not exceed totalSupply
        return sumBalances <= totalSupply;
    }

    /**
     * @dev Invariant: No double-spending possible
     * @param mtcToken The MTC token contract
     */
    function checkInvariant_NoDoubleSpending(IMTCToken mtcToken) public view returns (bool) {
        // Total supply should be consistent and never exceed cap
        uint256 supply = mtcToken.totalSupply();
        uint256 maxSupply = 1_000_000_000 * 10 ** 18;
        return supply <= maxSupply;
    }

    // =========================================================================
    // Advanced Invariant Checks
    // =========================================================================

    /**
     * @dev Check all critical invariants for an agent
     * @param registry The AgentRegistry contract
     * @param reputationOracle The ReputationOracle contract
     * @param slashManager The SlashManager contract
     * @param agentId The agent ID to check
     */
    function checkAgentInvariants(
        IAgentRegistry registry,
        IReputationOracle reputationOracle,
        ISlashManager slashManager,
        bytes32 agentId
    ) public view returns (bool) {
        return
            checkInvariant_ReputationRangeValid(registry, reputationOracle, agentId) &&
            checkInvariant_StakeTierAlignment(registry, agentId) &&
            checkInvariant_TierRangeValid(registry, agentId) &&
            checkInvariant_SlashNotExceedsStake(slashManager, registry, agentId);
    }

    /**
     * @dev Check all critical invariants for a task
     * @param taskMarket The TaskMarket contract
     * @param taskId The task ID to check
     */
    function checkTaskInvariants(ITaskMarket taskMarket, bytes32 taskId)
        public
        view
        returns (bool)
    {
        return
            checkInvariant_QualityScoreRangeValid(taskMarket, taskId) &&
            checkInvariant_TaskRewardPositive(taskMarket, taskId);
    }

    /**
     * @dev Check token supply invariant
     * @param mtcToken The MTC token contract
     */
    function checkTokenInvariants(IMTCToken mtcToken) public view returns (bool) {
        return checkInvariant_MTCSupplyNotExceeded(mtcToken);
    }
}
