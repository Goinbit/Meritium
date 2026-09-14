// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/ProtocolFund.sol";

contract ProtocolFundTest is Test {
    ProtocolFund public fund;

    address constant MEMBER1 = address(0x1111);
    address constant MEMBER2 = address(0x2222);
    address constant MEMBER3 = address(0x3333);
    address constant RECIPIENT = address(0x9999);
    address constant OUTSIDER = address(0xDEAD);

    function setUp() public {
        fund = new ProtocolFund(MEMBER1, MEMBER2, MEMBER3);
        // Fund the contract with 100 ETH
        vm.deal(address(fund), 100 ether);
    }

    // =========================================================================
    // Constructor
    // =========================================================================

    function test_constructor_sets_members() public view {
        assertEq(fund.member1(), MEMBER1);
        assertEq(fund.member2(), MEMBER2);
        assertEq(fund.member3(), MEMBER3);
    }

    function test_constructor_reverts_zero_address() public {
        vm.expectRevert("ProtocolFund: zero address");
        new ProtocolFund(address(0), MEMBER2, MEMBER3);
    }

    function test_constructor_reverts_duplicate_members() public {
        vm.expectRevert("ProtocolFund: duplicate members");
        new ProtocolFund(MEMBER1, MEMBER1, MEMBER3);
    }

    // =========================================================================
    // Receive
    // =========================================================================

    function test_receive_emits_event() public {
        vm.expectEmit(true, false, false, true);
        emit ProtocolFund.FundsReceived(address(this), 1 ether);
        (bool ok,) = address(fund).call{ value: 1 ether }("");
        assertTrue(ok);
    }

    function test_get_balance() public view {
        assertEq(fund.getBalance(), 100 ether);
    }

    // =========================================================================
    // Membership
    // =========================================================================

    function test_is_member_true() public view {
        assertTrue(fund.isMember(MEMBER1));
        assertTrue(fund.isMember(MEMBER2));
        assertTrue(fund.isMember(MEMBER3));
    }

    function test_is_member_false() public view {
        assertFalse(fund.isMember(OUTSIDER));
    }

    // =========================================================================
    // Propose
    // =========================================================================

    function test_propose_creates_proposal() public {
        vm.prank(MEMBER1);
        uint256 id = fund.propose(RECIPIENT, 10 ether, "dev salary");

        assertEq(id, 0);
        (address to, uint256 amount,, uint256 approvalCount,, bool executed,) = fund.proposals(id);
        assertEq(to, RECIPIENT);
        assertEq(amount, 10 ether);
        assertEq(approvalCount, 1); // auto-approved by proposer
        assertFalse(executed);
    }

    function test_propose_reverts_non_member() public {
        vm.prank(OUTSIDER);
        vm.expectRevert("ProtocolFund: not a member");
        fund.propose(RECIPIENT, 1 ether, "nope");
    }

    function test_propose_reverts_zero_recipient() public {
        vm.prank(MEMBER1);
        vm.expectRevert("ProtocolFund: zero recipient");
        fund.propose(address(0), 1 ether, "bad");
    }

    function test_propose_reverts_excessive_amount() public {
        vm.prank(MEMBER1);
        vm.expectRevert("ProtocolFund: amount exceeds available balance");
        fund.propose(RECIPIENT, 999 ether, "too much");
    }

    // =========================================================================
    // Approve
    // =========================================================================

    function test_approve_increments_count() public {
        vm.prank(MEMBER1);
        uint256 id = fund.propose(RECIPIENT, 5 ether, "test");

        vm.prank(MEMBER2);
        fund.approve(id);

        (,,, uint256 approvalCount, uint256 readyAt,,) = fund.proposals(id);
        assertEq(approvalCount, 2);
        assertGt(readyAt, 0); // timelock started
    }

    function test_approve_reverts_double_approval() public {
        vm.prank(MEMBER1);
        uint256 id = fund.propose(RECIPIENT, 5 ether, "test");

        vm.prank(MEMBER1);
        vm.expectRevert("ProtocolFund: already approved");
        fund.approve(id);
    }

    function test_approve_starts_timelock_at_threshold() public {
        vm.prank(MEMBER1);
        uint256 id = fund.propose(RECIPIENT, 5 ether, "test");

        // After 1 approval, readyAt should still be 0
        (,,,, uint256 readyAt1,,) = fund.proposals(id);
        assertEq(readyAt1, 0);

        // After 2nd approval (threshold met), readyAt should be set
        vm.prank(MEMBER2);
        fund.approve(id);

        (,,,, uint256 readyAt2,,) = fund.proposals(id);
        assertEq(readyAt2, block.timestamp + fund.TIMELOCK_DURATION());
    }

    // =========================================================================
    // Execute
    // =========================================================================

    function test_execute_after_timelock() public {
        vm.prank(MEMBER1);
        uint256 id = fund.propose(RECIPIENT, 10 ether, "salary");

        vm.prank(MEMBER2);
        fund.approve(id);

        // Fast-forward past timelock
        vm.warp(block.timestamp + fund.TIMELOCK_DURATION());

        uint256 balBefore = RECIPIENT.balance;

        vm.prank(MEMBER3);
        fund.execute(id);

        assertEq(RECIPIENT.balance, balBefore + 10 ether);

        (,,,,, bool executed,) = fund.proposals(id);
        assertTrue(executed);
    }

    function test_execute_reverts_before_timelock() public {
        vm.prank(MEMBER1);
        uint256 id = fund.propose(RECIPIENT, 5 ether, "test");

        vm.prank(MEMBER2);
        fund.approve(id);

        // Don't warp — still within timelock
        vm.prank(MEMBER1);
        vm.expectRevert("ProtocolFund: timelock active");
        fund.execute(id);
    }

    function test_execute_reverts_without_quorum() public {
        vm.prank(MEMBER1);
        uint256 id = fund.propose(RECIPIENT, 5 ether, "test");

        // Only 1 approval, need 2
        vm.prank(MEMBER1);
        vm.expectRevert("ProtocolFund: not yet approved");
        fund.execute(id);
    }

    function test_execute_reverts_double_execution() public {
        vm.prank(MEMBER1);
        uint256 id = fund.propose(RECIPIENT, 5 ether, "test");

        vm.prank(MEMBER2);
        fund.approve(id);

        vm.warp(block.timestamp + fund.TIMELOCK_DURATION());

        vm.prank(MEMBER1);
        fund.execute(id);

        vm.prank(MEMBER1);
        vm.expectRevert("ProtocolFund: already executed");
        fund.execute(id);
    }

    // =========================================================================
    // Cancel
    // =========================================================================

    function test_cancel_prevents_execution() public {
        vm.prank(MEMBER1);
        uint256 id = fund.propose(RECIPIENT, 5 ether, "test");

        vm.prank(MEMBER2);
        fund.approve(id);

        // Cancel before timelock expires
        vm.prank(MEMBER3);
        fund.cancel(id);

        vm.warp(block.timestamp + fund.TIMELOCK_DURATION());

        vm.prank(MEMBER1);
        vm.expectRevert("ProtocolFund: cancelled");
        fund.execute(id);
    }

    // =========================================================================
    // View: hasApproved
    // =========================================================================

    function test_has_approved() public {
        vm.prank(MEMBER1);
        uint256 id = fund.propose(RECIPIENT, 1 ether, "test");

        assertTrue(fund.hasApproved(id, MEMBER1));
        assertFalse(fund.hasApproved(id, MEMBER2));
    }

    // =========================================================================
    // Full lifecycle: propose → approve → wait → execute
    // =========================================================================

    function test_full_lifecycle() public {
        // Step 1: Member1 proposes
        vm.prank(MEMBER1);
        uint256 id = fund.propose(RECIPIENT, 20 ether, "Q2 dev grant");

        // Step 2: Member3 approves (quorum reached)
        vm.prank(MEMBER3);
        fund.approve(id);

        // Step 3: Wait 48 hours
        vm.warp(block.timestamp + 48 hours);

        // Step 4: Member2 executes
        uint256 balBefore = RECIPIENT.balance;
        vm.prank(MEMBER2);
        fund.execute(id);

        assertEq(RECIPIENT.balance, balBefore + 20 ether);
        assertEq(fund.getBalance(), 80 ether);
    }

    // =========================================================================
    // Constants
    // =========================================================================

    function test_constants() public view {
        assertEq(fund.TIMELOCK_DURATION(), 48 hours);
        assertEq(fund.THRESHOLD(), 2);
    }
}
