// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import { Script, console } from "forge-std/Script.sol";
import { AgentRegistry } from "../src/AgentRegistry.sol";
import { TaskMarket } from "../src/TaskMarket.sol";
import { ReputationOracle } from "../src/ReputationOracle.sol";
import { SlashManager } from "../src/SlashManager.sol";
import { AgentDAO } from "../src/AgentDAO.sol";
import { MTCToken } from "../src/MTCToken.sol";

/**
 * @title TransferOwnershipToTimelock
 * @dev Transfer core contract ownership from deployer/multisig to governance timelock.
 *
 * Required env vars:
 * - PRIVATE_KEY
 * - TIMELOCK_ADDRESS
 * - AGENT_REGISTRY_ADDRESS
 * - TASK_MARKET_ADDRESS
 * - REPUTATION_ORACLE_ADDRESS
 * - SLASH_MANAGER_ADDRESS
 * - AGENT_DAO_ADDRESS
 * - MTC_TOKEN_ADDRESS
 */
contract TransferOwnershipToTimelock is Script {
    function run() external {
        uint256 privateKey = vm.envUint("PRIVATE_KEY");
        address timelock = vm.envAddress("TIMELOCK_ADDRESS");

        address agentRegistry = vm.envAddress("AGENT_REGISTRY_ADDRESS");
        address taskMarket = vm.envAddress("TASK_MARKET_ADDRESS");
        address reputationOracle = vm.envAddress("REPUTATION_ORACLE_ADDRESS");
        address slashManager = vm.envAddress("SLASH_MANAGER_ADDRESS");
        address agentDAO = vm.envAddress("AGENT_DAO_ADDRESS");
        address mtcToken = vm.envAddress("MTC_TOKEN_ADDRESS");

        require(timelock != address(0), "TIMELOCK_ADDRESS must be set");

        vm.startBroadcast(privateKey);

        AgentRegistry(payable(agentRegistry)).transferOwnership(timelock);
        TaskMarket(payable(taskMarket)).transferOwnership(timelock);
        ReputationOracle(reputationOracle).transferOwnership(timelock);
        SlashManager(payable(slashManager)).transferOwnership(timelock);
        AgentDAO(agentDAO).transferOwnership(timelock);
        MTCToken(mtcToken).transferOwnership(timelock);

        vm.stopBroadcast();

        console.log("Ownership transferred to timelock:", timelock);
        console.log("AgentRegistry:", agentRegistry);
        console.log("TaskMarket:", taskMarket);
        console.log("ReputationOracle:", reputationOracle);
        console.log("SlashManager:", slashManager);
        console.log("AgentDAO:", agentDAO);
        console.log("MTCToken:", mtcToken);
    }
}
