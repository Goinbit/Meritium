// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import { Test } from "forge-std/Test.sol";

import { FounderVesting } from "../src/FounderVesting.sol";

contract FounderVestingTest is Test {
    uint64 private constant SIX_MONTHS = 180 days;
    uint64 private constant TWENTY_FOUR_MONTHS = 720 days;
    uint256 private constant ALLOCATION = 2_400_000 ether;

    FounderVesting internal vesting;

    address internal admin = address(0xA11CE);
    address internal founder = address(0xF00D3);
    address internal founderNew = address(0xB0B);

    function setUp() public {
        uint64 startTs = uint64(block.timestamp);
        vesting = new FounderVesting(founder, startTs, SIX_MONTHS, TWENTY_FOUR_MONTHS, admin);

        vm.deal(address(vesting), ALLOCATION);
    }

    function testNoReleaseBeforeCliff() public {
        vm.warp(block.timestamp + SIX_MONTHS - 1);
        assertEq(vesting.releasableAmount(), 0);

        vm.prank(founder);
        vm.expectRevert("FounderVesting: no funds releasable");
        vesting.release();
    }

    function testReleaseAtCliffUnlocksAccumulatedAmount() public {
        vm.warp(block.timestamp + SIX_MONTHS);

        uint256 expected = (ALLOCATION * SIX_MONTHS) / TWENTY_FOUR_MONTHS;
        assertEq(vesting.releasableAmount(), expected);

        uint256 founderBefore = founder.balance;

        vm.prank(founder);
        uint256 released = vesting.release();

        assertEq(released, expected);
        assertEq(founder.balance, founderBefore + expected);
        assertEq(vesting.released(), expected);
    }

    function testReleaseLinearInTwoSteps() public {
        uint256 start = vesting.startTimestamp();

        vm.warp(start + 360 days);
        vm.prank(founder);
        uint256 first = vesting.release();
        assertEq(first, ALLOCATION / 2);

        vm.warp(start + 540 days);
        vm.prank(founder);
        uint256 second = vesting.release();
        assertEq(second, ALLOCATION / 4);

        assertEq(founder.balance, (ALLOCATION * 3) / 4);
        assertEq(vesting.released(), (ALLOCATION * 3) / 4);
    }

    function testReleaseAllAtEnd() public {
        vm.warp(block.timestamp + TWENTY_FOUR_MONTHS + 1);

        vm.prank(founder);
        uint256 amount = vesting.release();

        assertEq(amount, ALLOCATION);
        assertEq(founder.balance, ALLOCATION);
        assertEq(address(vesting).balance, 0);
    }

    function testAdminCanTriggerRelease() public {
        vm.warp(block.timestamp + SIX_MONTHS);

        uint256 founderBefore = founder.balance;

        vm.prank(admin);
        vesting.release();

        assertGt(founder.balance, founderBefore);
        assertEq(admin.balance, 0);
    }

    function testUpdateBeneficiaryByFounder() public {
        vm.prank(founder);
        vesting.updateBeneficiary(founderNew);

        vm.warp(block.timestamp + TWENTY_FOUR_MONTHS + 1);

        vm.prank(founderNew);
        vesting.release();

        assertEq(founder.balance, 0);
        assertEq(founderNew.balance, ALLOCATION);
    }

    function testUpdateBeneficiaryByAdmin() public {
        vm.prank(admin);
        vesting.updateBeneficiary(founderNew);

        assertEq(vesting.beneficiary(), founderNew);
    }

    function testUnauthorizedCannotUpdateBeneficiary() public {
        vm.prank(address(0xBAD));
        vm.expectRevert("FounderVesting: not authorized");
        vesting.updateBeneficiary(founderNew);
    }
}
