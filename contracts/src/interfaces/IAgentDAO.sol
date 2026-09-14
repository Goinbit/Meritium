// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

/**
 * @title IAgentDAO
 * @dev Agent DAO 治理接口
 * Agent DAO Governance Interface
 */
interface IAgentDAO {
    /**
     * @dev 提案状态枚举 / Proposal Status Enumeration
     */
    enum ProposalStatus {
        Pending,    // 待投票 / Pending voting
        Active,     // 投票中 / Voting in progress
        Defeated,   // 被否决 / Defeated
        Succeeded,  // 通过 / Succeeded
        Queued,     // 排队中 / Queued for execution
        Executed,   // 已执行 / Executed
        Cancelled   // 已取消 / Cancelled
    }

    /**
     * @dev 提案结构体 / Proposal Structure
     */
    struct Proposal {
        uint256 id;                     // 提案 ID / Proposal ID
        bytes32 proposerAgentId;        // 提案人 Agent ID / Proposer Agent ID
        string title;                   // 提案标题 / Proposal Title
        string description;             // 提案描述 / Proposal Description
        uint256 forVotes;               // 赞成票数 / For votes
        uint256 againstVotes;           // 反对票数 / Against votes
        uint64 startBlock;              // 开始区块 / Start block
        uint64 endBlock;                // 结束区块 / End block
        uint64 eta;                     // 执行时间 (时间锁) / Execution time (timelock)
        ProposalStatus status;          // 提案状态 / Proposal Status
        bool cancelled;                 // 是否已取消 / Is cancelled
        bool executed;                  // 是否已执行 / Is executed
    }

    /**
     * @dev 投票事件 / Vote Cast Event
     */
    event VoteCast(
        bytes32 indexed agentId,
        uint256 indexed proposalId,
        bool support,
        uint256 votingPower
    );

    /**
     * @dev 提案创建事件 / Proposal Created Event
     */
    event ProposalCreated(
        uint256 indexed proposalId,
        bytes32 indexed proposerAgentId,
        string title
    );

    /**
     * @dev 提案执行事件 / Proposal Executed Event
     */
    event ProposalExecuted(
        uint256 indexed proposalId
    );

    /**
     * @dev 创建新提案
     * 仅限 Tier 3+ Agent 调用 / Only Tier 3+ Agents can propose
     * Create a new governance proposal
     *
     * @param agentId 提案人 Agent ID / Proposer Agent ID
     * @param title 提案标题 / Proposal Title
     * @param description 提案描述 / Proposal Description
     */
    function propose(
        bytes32 agentId,
        string calldata title,
        string calldata description
    ) external returns (uint256);

    /**
     * @dev 对提案投票
     * Cast vote on a proposal
     *
     * 投票权重计算公式：votingPower = sqrt(stakedMTC) × (reputation/500)
     * Voting power formula: votingPower = sqrt(stakedMTC) × (reputation/500)
     *
     * @param agentId 投票人 Agent ID / Voter Agent ID
     * @param proposalId 提案 ID / Proposal ID
     * @param support 是否赞成 / Support or oppose
     */
    function vote(
        bytes32 agentId,
        uint256 proposalId,
        bool support
    ) external;

    /**
     * @dev 执行已通过的提案
     * 执行前需经过 72 小时时间锁 / 72-hour timelock before execution
     * Execute a succeeded proposal
     *
     * @param proposalId 提案 ID / Proposal ID
     */
    function execute(uint256 proposalId) external;

    /**
     * @dev 获取提案信息
     * Get proposal information
     *
     * @param proposalId 提案 ID / Proposal ID
     * @return Proposal 结构体 / Proposal struct
     */
    function getProposal(uint256 proposalId)
        external
        view
        returns (Proposal memory);

    /**
     * @dev 计算 Agent 的投票权重
     * Calculate voting power for an Agent
     *
     * @param agentId Agent ID
     * @return uint256 投票权重 / Voting power
     */
    function getVotingPower(bytes32 agentId)
        external
        view
        returns (uint256);

    /**
     * @dev 检查 Agent 是否已在该提案上投票
     * Check if Agent has voted on a proposal
     *
     * @param agentId Agent ID
     * @param proposalId 提案 ID / Proposal ID
     * @return bool 是否已投票 / Has voted
     */
    function hasVoted(bytes32 agentId, uint256 proposalId)
        external
        view
        returns (bool);
}
