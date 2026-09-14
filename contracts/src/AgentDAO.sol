// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {IAgentDAO} from "./interfaces/IAgentDAO.sol";
import {IAgentRegistry} from "./interfaces/IAgentRegistry.sol";
import {IReputationOracle} from "./interfaces/IReputationOracle.sol";

/**
 * @title AgentDAO
 * @dev Agent 治理合约 - 实现二次方投票、提案机制、72h 时间锁
 * Agent Governance Contract - Implements quadratic voting, proposal mechanism, 72h timelock
 *
 * 核心特性 / Key Features:
 * - 二次方投票权重: sqrt(stakedMTC) × (reputation/500)
 * - Tier 3+ 可提案，Tier 1/2 可投票但不能提案
 * - 72 小时时间锁执行，防止恶意快速执行
 * - 法定人数门槛，防止低参与度通过提案
 *
 * Quadratic voting power: sqrt(stakedMTC) × (reputation/500)
 * Tier 3+ can propose, Tier 1/2 can vote but not propose
 * 72-hour timelock execution, prevents malicious rapid execution
 * Quorum threshold prevents low participation passing
 */
contract AgentDAO is IAgentDAO, Ownable, Pausable {
    // =========================================================================
    // Constants / 常量
    // =========================================================================

    /// @dev 投票周期（以区块计）- 7 天，按 15s/块计 / Voting period in blocks - 7 days at 15s/block
    uint64 public constant VOTING_PERIOD = 40320;

    /// @dev 时间锁持续时间 - 72 小时 / Timelock duration - 72 hours
    uint256 public constant TIMELOCK_DURATION = 72 hours;

    /// @dev 定点数精度 / Fixed-point precision
    uint256 public constant PRECISION = 1e18;

    /// @dev Tier 3 最小质押额 (wei 单位) / Tier 3 minimum stake (in wei)
    uint256 public constant TIER_3_STAKE = 5000e18; // 5000 MTC

    /// @dev 投票延迟（区块数）/ Voting delay in blocks
    uint64 public constant VOTING_DELAY = 1;

    // =========================================================================
    // State Variables / 状态变量
    // =========================================================================

    /// @dev AgentRegistry 引用 / AgentRegistry reference
    IAgentRegistry public agentRegistry;

    /// @dev ReputationOracle 引用 / ReputationOracle reference
    IReputationOracle public reputationOracle;

    /// @dev 提案计数器 / Proposal counter
    uint256 public proposalCount;

    /// @dev 法定人数阈值（投票权重） / Quorum threshold (voting power)
    uint256 public quorumVotes = 1000e18; // 默认 1000 个投票权重单位

    /// @dev 提案 ID => 提案信息 / Proposal ID => Proposal info
    mapping(uint256 => Proposal) public proposals;

    /// @dev 提案 ID => (Agent ID => 是否已投票) / Proposal ID => (Agent ID => has voted)
    mapping(uint256 => mapping(bytes32 => bool)) public hasVotedMapping;

    /// @dev 活跃提案 ID 列表 / List of active proposal IDs
    uint256[] public activeProposalIds;

    // =========================================================================
    // Events / 事件
    // =========================================================================

    /// @dev 提案排队事件 / Proposal queued event
    event ProposalQueued(uint256 indexed proposalId, uint64 eta);

    /// @dev 提案取消事件 / Proposal cancelled event
    event ProposalCancelled(uint256 indexed proposalId);

    /// @dev 法定人数设置事件 / Quorum set event
    event QuorumVotesSet(uint256 newQuorumVotes);

    /// @dev 投票周期设置事件 / Voting period set event
    event VotingPeriodSet(uint64 newVotingPeriod);

    // =========================================================================
    // Modifiers / 修饰符
    // =========================================================================

    /// @dev 检查提案存在性 / Check proposal exists
    modifier proposalExists(uint256 proposalId) {
        require(proposalId < proposalCount, "Proposal does not exist");
        _;
    }

    // =========================================================================
    // Constructor / 构造函数
    // =========================================================================

    /**
     * @dev 初始化 AgentDAO 合约
     * Initialize AgentDAO contract
     *
     * @param _agentRegistry AgentRegistry 合约地址
     * @param _reputationOracle ReputationOracle 合约地址
     */
    constructor(address _agentRegistry, address _reputationOracle) Ownable(msg.sender) {
        require(_agentRegistry != address(0), "Invalid AgentRegistry");
        require(_reputationOracle != address(0), "Invalid ReputationOracle");

        agentRegistry = IAgentRegistry(_agentRegistry);
        reputationOracle = IReputationOracle(_reputationOracle);
    }

    // =========================================================================
    // External Functions / 外部函数
    // =========================================================================

    /**
     * @dev 创建新提案（仅 Tier 3+ Agent）
     * Create a new proposal (Tier 3+ Agents only)
     *
     * @param agentId 提案人 Agent ID / Proposer Agent ID
     * @param title 提案标题 / Proposal title
     * @param description 提案描述 / Proposal description
     * @return uint256 提案 ID / Proposal ID
     */
    function propose(
        bytes32 agentId,
        string calldata title,
        string calldata description
    ) external whenNotPaused returns (uint256) {
        // 验证 Agent 信息 / Validate Agent
        IAgentRegistry.AgentInfo memory agent = agentRegistry.getAgent(agentId);
        require(agent.isActive, "Agent is not active");
        require(agent.masterWallet == msg.sender, "Caller is not agent owner");
        require(agent.tier >= 3, "Agent tier must be >= 3 to propose");

        // 创建提案 / Create proposal
        uint256 proposalId = proposalCount++;
        uint64 startBlock = uint64(block.number) + VOTING_DELAY;
        uint64 endBlock = startBlock + VOTING_PERIOD;

        proposals[proposalId] = Proposal({
            id: proposalId,
            proposerAgentId: agentId,
            title: title,
            description: description,
            forVotes: 0,
            againstVotes: 0,
            startBlock: startBlock,
            endBlock: endBlock,
            eta: 0,
            status: ProposalStatus.Pending,
            cancelled: false,
            executed: false
        });

        // 添加到活跃提案列表 / Add to active proposals
        activeProposalIds.push(proposalId);

        emit ProposalCreated(proposalId, agentId, title);
        return proposalId;
    }

    /**
     * @dev 对提案投票
     * Cast a vote on a proposal
     *
     * @param agentId 投票人 Agent ID / Voter Agent ID
     * @param proposalId 提案 ID / Proposal ID
     * @param support 赞成(true)或反对(false) / Support (true) or oppose (false)
     */
    function vote(
        bytes32 agentId,
        uint256 proposalId,
        bool support
    ) external whenNotPaused proposalExists(proposalId) {
        Proposal storage proposal = proposals[proposalId];

        // 验证提案状态 / Validate proposal status
        require(!proposal.cancelled, "Proposal is cancelled");
        require(!proposal.executed, "Proposal is already executed");
        require(
            uint64(block.number) >= proposal.startBlock,
            "Voting has not started"
        );
        require(uint64(block.number) <= proposal.endBlock, "Voting has ended");

        // 验证 Agent / Validate Agent
        IAgentRegistry.AgentInfo memory agent = agentRegistry.getAgent(agentId);
        require(agent.isActive, "Agent is not active");
        require(agent.masterWallet == msg.sender, "Caller is not agent owner");

        // 验证未重复投票 / Prevent double voting
        require(
            !hasVotedMapping[proposalId][agentId],
            "Agent has already voted"
        );

        // 标记已投票 / Mark as voted
        hasVotedMapping[proposalId][agentId] = true;

        // 计算投票权重 / Calculate voting power
        uint256 votingPower = _calculateVotingPower(agentId);

        // 记录投票 / Record vote
        if (support) {
            proposal.forVotes += votingPower;
        } else {
            proposal.againstVotes += votingPower;
        }

        emit VoteCast(agentId, proposalId, support, votingPower);
    }

    /**
     * @dev 将通过的提案进入队列，开始时间锁
     * Queue a succeeded proposal, starting the timelock
     *
     * @param proposalId 提案 ID / Proposal ID
     */
    function queue(uint256 proposalId) external proposalExists(proposalId) {
        Proposal storage proposal = proposals[proposalId];

        // 验证提案已结束投票 / Verify voting has ended
        require(uint64(block.number) > proposal.endBlock, "Voting not ended");

        // 验证提案未被取消或执行 / Verify proposal not cancelled or executed
        require(!proposal.cancelled, "Proposal is cancelled");
        require(!proposal.executed, "Proposal is already executed");

        // 验证提案通过 / Verify proposal passed
        require(
            proposal.forVotes > proposal.againstVotes,
            "Proposal does not have majority"
        );
        require(
            proposal.forVotes + proposal.againstVotes >= quorumVotes,
            "Quorum not met"
        );

        // 设置 eta 并转移到 Queued 状态 / Set eta and move to Queued status
        proposal.eta = uint64(block.timestamp) + uint64(TIMELOCK_DURATION);
        proposal.status = ProposalStatus.Queued;

        emit ProposalQueued(proposalId, proposal.eta);
    }

    /**
     * @dev 执行已排队的提案（时间锁到期后）
     * Execute a queued proposal (after timelock expires)
     *
     * @param proposalId 提案 ID / Proposal ID
     */
    function execute(uint256 proposalId) external proposalExists(proposalId) {
        Proposal storage proposal = proposals[proposalId];

        // 验证提案状态 / Verify proposal status
        require(proposal.status == ProposalStatus.Queued, "Proposal not queued");
        require(!proposal.executed, "Proposal already executed");
        require(!proposal.cancelled, "Proposal is cancelled");

        // 验证时间锁已过期 / Verify timelock has expired
        require(
            block.timestamp >= proposal.eta,
            "Timelock has not expired"
        );

        // 标记为已执行 / Mark as executed
        proposal.executed = true;
        proposal.status = ProposalStatus.Executed;

        emit ProposalExecuted(proposalId);
    }

    /**
     * @dev 取消提案（仅提案人或 owner）
     * Cancel a proposal (proposer or owner only)
     *
     * @param proposalId 提案 ID / Proposal ID
     */
    function cancel(uint256 proposalId) external proposalExists(proposalId) {
        Proposal storage proposal = proposals[proposalId];

        // 验证权限：仅提案人或 owner 可取消 / Verify permission
        require(
            msg.sender == owner() ||
            agentRegistry.getAgent(proposal.proposerAgentId).masterWallet ==
                msg.sender,
            "Only proposer or owner can cancel"
        );

        // 验证状态 / Verify state
        require(!proposal.executed, "Cannot cancel executed proposal");

        proposal.cancelled = true;
        proposal.status = ProposalStatus.Cancelled;

        emit ProposalCancelled(proposalId);
    }

    // =========================================================================
    // View Functions / 查看函数
    // =========================================================================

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
        proposalExists(proposalId)
        returns (Proposal memory)
    {
        return proposals[proposalId];
    }

    /**
     * @dev 计算 Agent 的投票权重
     * Calculate voting power for an Agent
     *
     * 公式 / Formula: votingPower = sqrt(stakedMTC) × (reputation/500)
     * 例子 / Example: Tier 3 (5000 MTC staked), reputation 800
     *   => sqrt(5000) × 800/500 = 70.71 × 1.6 = 113.14
     *
     * @param agentId Agent ID
     * @return uint256 投票权重 / Voting power
     */
    function getVotingPower(bytes32 agentId)
        external
        view
        returns (uint256)
    {
        return _calculateVotingPower(agentId);
    }

    /**
     * @dev 检查 Agent 是否已投票
     * Check if Agent has voted on a proposal
     *
     * @param agentId Agent ID
     * @param proposalId 提案 ID / Proposal ID
     * @return bool 是否已投票 / Has voted
     */
    function hasVoted(bytes32 agentId, uint256 proposalId)
        external
        view
        proposalExists(proposalId)
        returns (bool)
    {
        return hasVotedMapping[proposalId][agentId];
    }

    /**
     * @dev 获取提案总数
     * Get total proposal count
     *
     * @return uint256 提案总数 / Total proposals
     */
    function getProposalCount() external view returns (uint256) {
        return proposalCount;
    }

    /**
     * @dev 获取活跃提案列表
     * Get active proposal IDs
     *
     * @return uint256[] 活跃提案 ID 数组 / Active proposal ID array
     */
    function getActiveProposals() external view returns (uint256[] memory) {
        return activeProposalIds;
    }

    // =========================================================================
    // Admin Functions / 管理员函数
    // =========================================================================

    /**
     * @dev 设置法定人数阈值
     * Set quorum votes threshold
     *
     * @param newQuorum 新的法定人数（投票权重单位）/ New quorum in voting power units
     */
    function setQuorumVotes(uint256 newQuorum) external onlyOwner {
        require(newQuorum > 0, "Quorum must be > 0");
        quorumVotes = newQuorum;
        emit QuorumVotesSet(newQuorum);
    }

    /**
     * @dev 暂停合约
     * Pause the contract
     */
    function pause() external onlyOwner {
        _pause();
    }

    /**
     * @dev 恢复合约
     * Unpause the contract
     */
    function unpause() external onlyOwner {
        _unpause();
    }

    // =========================================================================
    // Internal Functions / 内部函数
    // =========================================================================

    /**
     * @dev 计算二次方投票权重
     * Calculate quadratic voting power
     *
     * 公式 / Formula:
     *   votingPower = sqrt(stakedMTC_in_ether) × (reputation / 500)
     *
     * 使用定点数和 Babylonian method 计算平方根
     * Using fixed-point arithmetic and Babylonian method for sqrt
     *
     * @param agentId Agent ID
     * @return uint256 投票权重 / Voting power
     */
    function _calculateVotingPower(bytes32 agentId)
        internal
        view
        returns (uint256)
    {
        // 获取 Agent 信息 / Get Agent info
        IAgentRegistry.AgentInfo memory agent = agentRegistry.getAgent(agentId);

        // 如果 Agent 不活跃，返回 0 / Return 0 if inactive
        if (!agent.isActive) {
            return 0;
        }

        // 获取声誉分 / Get reputation
        uint256 reputation = reputationOracle.getReputation(agentId);

        // 计算 sqrt(stakedMTC) / Calculate sqrt(staked amount)
        // 质押金额单位为 wei，需要转换为 ether 单位以便计算
        // Staked amount is in wei, convert to ether for sqrt calculation
        uint256 stakedInEther = agent.stakedAmount / 1e18;

        // 使用 Babylonian method 计算平方根 / Use Babylonian method for sqrt
        // sqrtStaked is in PRECISION units (1e18)
        uint256 sqrtStaked = _sqrt(stakedInEther * PRECISION);

        // 投票权重 = sqrt(staked) × (reputation / 500) / Voting power = sqrt(staked) × (reputation / 500)
        // sqrtStaked 已在 PRECISION 中，将其乘以 reputation，然后除以 (500 * PRECISION)
        // sqrtStaked is already in PRECISION, multiply by reputation, divide by (500 * PRECISION)
        // sqrtStaked is scaled by 1e9 (because input was scaled by 1e18 before sqrt),
        // so divide by 500 * 1e9 to keep integer voting power in expected units.
        uint256 votingPower = (sqrtStaked * reputation) / (500 * 1e9);

        return votingPower;
    }

    /**
     * @dev Babylonian method 计算平方根
     * Babylonian method for computing square root
     *
     * 迭代公式 / Iterative formula:
     *   x_{n+1} = (x_n + y / x_n) / 2
     *
     * @param y 输入值 / Input value
     * @return uint256 平方根 / Square root
     */
    function _sqrt(uint256 y) internal pure returns (uint256) {
        if (y == 0) {
            return 0;
        }

        // 初始猜测 / Initial guess
        uint256 z = (y + 1) / 2;
        uint256 x = y;

        // 迭代直到收敛 / Iterate until convergence
        while (z < x) {
            x = z;
            z = (x + y / x) / 2;
        }

        return x;
    }
}
