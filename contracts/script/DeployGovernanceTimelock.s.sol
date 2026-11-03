// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import { Script, console } from "forge-std/Script.sol";
import { TimelockController } from "@openzeppelin/contracts/governance/TimelockController.sol";

/**
 * @title DeployGovernanceTimelock
 * @dev Deploy a governance timelock for production ownership hardening.
 *
 * Required env vars:
 * - PRIVATE_KEY
 * - MULTISIG_OWNER
 *
 * Optional env vars:
 * - TIMELOCK_DELAY_SECONDS (default: 72 hours)
 */
contract DeployGovernanceTimelock is Script {
    function run() external returns (TimelockController timelock) {
        uint256 privateKey = vm.envUint("PRIVATE_KEY");
        address multisig = vm.envAddress("MULTISIG_OWNER");
        uint256 delaySeconds = vm.envOr("TIMELOCK_DELAY_SECONDS", uint256(72 hours));

        require(multisig != address(0), "MULTISIG_OWNER must be set");
        require(delaySeconds > 0, "TIMELOCK_DELAY_SECONDS must be > 0");

        address[] memory proposers = new address[](1);
        proposers[0] = multisig;
        address[] memory executors = new address[](1);
        executors[0] = multisig;

        vm.startBroadcast(privateKey);
        timelock = new TimelockController(delaySeconds, proposers, executors, multisig);
        vm.stopBroadcast();

        console.log("TimelockController deployed at:", address(timelock));
        console.log("Delay (seconds):", delaySeconds);
        console.log("Proposer/Executor (multisig):", multisig);
    }
}
