// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import { Test } from "forge-std/Test.sol";
import { TimelockController } from "@openzeppelin/contracts/governance/TimelockController.sol";
import { AgentRegistry } from "../src/AgentRegistry.sol";
import { TaskMarket } from "../src/TaskMarket.sol";
import { MTCToken } from "../src/MTCToken.sol";

/**
 * @title GovernanceTimelockTest
 * @dev Governance hardening tests: owner-sensitive actions must go through timelock.
 */
contract GovernanceTimelockTest is Test {
    AgentRegistry internal registry;
    TaskMarket internal taskMarket;
    MTCToken internal mtcToken;
    TimelockController internal timelock;

    uint256 internal constant DELAY = 2 days;
    bytes32 internal constant ZERO = bytes32(0);

    function setUp() public {
        registry = new AgentRegistry();
        taskMarket = new TaskMarket(address(registry));
        mtcToken = new MTCToken(address(registry));

        address[] memory proposers = new address[](1);
        proposers[0] = address(this);
        address[] memory executors = new address[](1);
        executors[0] = address(this);
        timelock = new TimelockController(DELAY, proposers, executors, address(this));

        taskMarket.transferOwnership(address(timelock));
        mtcToken.transferOwnership(address(timelock));
    }

    function testDirectOwnerCallsRevertAfterOwnershipTransfer() public {
        vm.expectRevert();
        taskMarket.setVerifier(address(0xBEEF));

        vm.expectRevert();
        mtcToken.setEpochLength(1);
    }

    function testTimelockCanExecuteSetVerifier() public {
        address newVerifier = address(0xBEEF);
        bytes memory data = abi.encodeCall(TaskMarket.setVerifier, (newVerifier));
        bytes32 salt = keccak256("set-verifier");

        timelock.schedule(address(taskMarket), 0, data, ZERO, salt, DELAY);
        vm.warp(block.timestamp + DELAY);
        timelock.execute(address(taskMarket), 0, data, ZERO, salt);

        assertEq(taskMarket.verifier(), newVerifier);
    }

    function testTimelockCanExecuteSetEpochLength() public {
        bytes memory data = abi.encodeCall(MTCToken.setEpochLength, (1));
        bytes32 salt = keccak256("set-epoch-length");

        timelock.schedule(address(mtcToken), 0, data, ZERO, salt, DELAY);
        vm.warp(block.timestamp + DELAY);
        timelock.execute(address(mtcToken), 0, data, ZERO, salt);

        vm.roll(block.number + 2);
        assertEq(mtcToken.getCurrentEpoch(), 2);
    }
}
