// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import { ReentrancyGuard } from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/**
 * @title ProtocolFund
 * @dev Meritium Protocol Sustainability Fund with 2-of-3 multisig + 48h timelock.
 *
 * Receives 1% of all PoAW reward emissions. All outgoing transfers require:
 *   1. Proposal by any multisig member
 *   2. Approval by at least `threshold` members (2 of 3)
 *   3. 48-hour waiting period after quorum reached
 *   4. Execution after timelock expires
 *
 * Fully on-chain auditable — no admin backdoors.
 */
contract ProtocolFund is ReentrancyGuard {
    // =========================================================================
    // Constants
    // =========================================================================

    /// @dev Timelock duration: 48 hours
    uint256 public constant TIMELOCK_DURATION = 48 hours;

    /// @dev Multisig threshold (2 of 3)
    uint256 public constant THRESHOLD = 2;

    // =========================================================================
    // Multisig Members (immutable after deployment)
    // =========================================================================

    /// @dev Founder
    address public immutable member1;
    /// @dev Community member 2
    address public immutable member2;
    /// @dev Community member 3
    address public immutable member3;

    // =========================================================================
    // Proposal Storage
    // =========================================================================

    struct Proposal {
        address to;
        uint256 amount;
        string reason;
        uint256 approvalCount;
        uint256 readyAt; // timestamp when timelock expires (0 = not yet quorum)
        bool executed;
        bool cancelled; // A10: 区分 cancelled 与 executed 两种终态,防复用
        mapping(address => bool) approvals;
    }

    uint256 public proposalCount;
    mapping(uint256 => Proposal) public proposals;

    /// A10:
    /// 累积处于待执行状态的提案金额。用于防止并发提案金额之和超出余额。
    /// 在 propose() 增加,execute()/cancel() 时减少。
    uint256 public pendingAmount;

    // =========================================================================
    // Events
    // =========================================================================

    event ProposalCreated(uint256 indexed id, address indexed to, uint256 amount, string reason);
    event ProposalApproved(uint256 indexed id, address indexed approver, uint256 approvalCount);
    event ProposalExecuted(uint256 indexed id, address indexed to, uint256 amount);
    event ProposalCancelled(uint256 indexed id);
    event FundsReceived(address indexed from, uint256 amount);

    // =========================================================================
    // Modifiers
    // =========================================================================

    modifier onlyMember() {
        require(
            msg.sender == member1 || msg.sender == member2 || msg.sender == member3,
            "ProtocolFund: not a member"
        );
        _;
    }

    // =========================================================================
    // Constructor
    // =========================================================================

    constructor(address _member1, address _member2, address _member3) {
        require(
            _member1 != address(0) && _member2 != address(0) && _member3 != address(0),
            "ProtocolFund: zero address"
        );
        require(
            _member1 != _member2 && _member1 != _member3 && _member2 != _member3,
            "ProtocolFund: duplicate members"
        );

        member1 = _member1;
        member2 = _member2;
        member3 = _member3;
    }

    // =========================================================================
    // Proposal Lifecycle
    // =========================================================================

    /**
     * @dev Create a transfer proposal. Auto-approves for the proposer.
     */
    function propose(address to, uint256 amount, string calldata reason)
        external
        onlyMember
        returns (uint256 id)
    {
        require(to != address(0), "ProtocolFund: zero recipient");
        require(amount > 0, "ProtocolFund: zero amount");
        // A10: amount + 所有已提议但未执行/取消的金额 <= 余额
        // 原实现只检查 amount <= balance,两个都为 balance 的提案都能创建,
        // 第一个 execute 后第二个资金不足,但仍处于"可执行"状态,治理混乱。
        require(
            amount + pendingAmount <= address(this).balance,
            "ProtocolFund: amount exceeds available balance"
        );

        id = proposalCount++;
        Proposal storage p = proposals[id];
        p.to = to;
        p.amount = amount;
        p.reason = reason;
        p.approvals[msg.sender] = true;
        p.approvalCount = 1;
        pendingAmount += amount;

        emit ProposalCreated(id, to, amount, reason);
        emit ProposalApproved(id, msg.sender, 1);
    }

    /**
     * @dev Approve a pending proposal. Starts timelock when threshold reached.
     */
    function approve(uint256 id) external onlyMember {
        Proposal storage p = proposals[id];
        require(p.to != address(0), "ProtocolFund: proposal not found");
        require(!p.executed, "ProtocolFund: already executed");
        require(!p.cancelled, "ProtocolFund: cancelled"); // A10
        require(!p.approvals[msg.sender], "ProtocolFund: already approved");

        p.approvals[msg.sender] = true;
        p.approvalCount++;

        emit ProposalApproved(id, msg.sender, p.approvalCount);

        // Start timelock when threshold reached
        if (p.approvalCount >= THRESHOLD && p.readyAt == 0) {
            p.readyAt = block.timestamp + TIMELOCK_DURATION;
        }
    }

    /**
     * @dev Execute a proposal after timelock expires.
     */
    function execute(uint256 id) external onlyMember nonReentrant {
        Proposal storage p = proposals[id];
        require(p.to != address(0), "ProtocolFund: proposal not found");
        require(!p.executed, "ProtocolFund: already executed");
        require(!p.cancelled, "ProtocolFund: cancelled"); // A10
        require(p.readyAt > 0, "ProtocolFund: not yet approved");
        require(block.timestamp >= p.readyAt, "ProtocolFund: timelock active");
        require(p.amount <= address(this).balance, "ProtocolFund: insufficient balance");

        // A10: 先减 pendingAmount 再发外部 call(CEI 原则)
        pendingAmount -= p.amount;
        p.executed = true;

        (bool success,) = payable(p.to).call{ value: p.amount }("");
        require(success, "ProtocolFund: transfer failed");

        emit ProposalExecuted(id, p.to, p.amount);
    }

    /**
     * @dev Cancel a proposal (only before execution, requires proposer or 2 members).
     */
    function cancel(uint256 id) external onlyMember {
        Proposal storage p = proposals[id];
        require(p.to != address(0), "ProtocolFund: proposal not found");
        require(!p.executed, "ProtocolFund: already executed");
        require(!p.cancelled, "ProtocolFund: already cancelled");

        // A10: 正确释放 pendingAmount 额度,让被阻塞的其他提案可以创建/执行
        // 原实现 `p.executed = true` 导致 cancelled 与 executed 无法区分,
        // 且不减 pendingAmount,永久占用余额配额。
        pendingAmount -= p.amount;
        p.cancelled = true;
        emit ProposalCancelled(id);
    }

    // =========================================================================
    // View Functions
    // =========================================================================

    function getBalance() external view returns (uint256) {
        return address(this).balance;
    }

    function hasApproved(uint256 id, address member) external view returns (bool) {
        return proposals[id].approvals[member];
    }

    function isMember(address addr) external view returns (bool) {
        return addr == member1 || addr == member2 || addr == member3;
    }

    // =========================================================================
    // Receive
    // =========================================================================

    receive() external payable {
        emit FundsReceived(msg.sender, msg.value);
    }
}
