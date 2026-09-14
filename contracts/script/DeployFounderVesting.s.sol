// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import "../src/FounderVesting.sol";

/**
 * @title DeployFounderVesting
 * @notice Deploys FounderVesting with configurable schedule.
 *
 * Required env:
 * - FOUNDER_VESTING_BENEFICIARY: beneficiary address
 *
 * Optional env:
 * - FOUNDER_VESTING_ADMIN: owner/admin address (default: beneficiary)
 * - FOUNDER_VESTING_START_TS: start timestamp (default: now)
 * - FOUNDER_VESTING_CLIFF_SECONDS: default 180 days
 * - FOUNDER_VESTING_DURATION_SECONDS: default 730 days
 */
contract DeployFounderVesting is Script {
    function run() external returns (FounderVesting vesting) {
        address beneficiary = vm.envAddress("FOUNDER_VESTING_BENEFICIARY");
        address admin;

        // vm.envOr for address is unavailable on some foundry versions.
        try vm.envAddress("FOUNDER_VESTING_ADMIN") returns (address adminFromEnv) {
            admin = adminFromEnv;
        } catch {
            admin = beneficiary;
        }

        uint64 startTs = uint64(vm.envOr("FOUNDER_VESTING_START_TS", block.timestamp));
        uint64 cliffSeconds = uint64(vm.envOr("FOUNDER_VESTING_CLIFF_SECONDS", uint256(180 days)));
        uint64 durationSeconds = uint64(vm.envOr("FOUNDER_VESTING_DURATION_SECONDS", uint256(730 days)));

        require(beneficiary != address(0), "beneficiary is zero");
        require(admin != address(0), "admin is zero");
        require(cliffSeconds <= durationSeconds, "cliff exceeds duration");

        vm.startBroadcast();
        vesting = new FounderVesting(
            beneficiary,
            startTs,
            cliffSeconds,
            durationSeconds,
            admin
        );
        vm.stopBroadcast();

        console2.log("FounderVesting deployed at:", address(vesting));
        console2.log("beneficiary:", beneficiary);
        console2.log("admin:", admin);
        console2.log("startTs:", startTs);
        console2.log("cliffSeconds:", cliffSeconds);
        console2.log("durationSeconds:", durationSeconds);
        console2.log("endTs:", uint256(startTs) + uint256(durationSeconds));
    }
}
