// SPDX-License-Identifier: GPL-3.0-or-later
pragma solidity ^0.8.20;

import {Script} from "forge-std/Script.sol";
import {AgentRegistry} from "../src/AgentRegistry.sol";

/// @notice Deploy AgentRegistry to a Meritium chain.
///
/// ## Usage
///
/// ```bash
/// FOUNDRY_PRIVATE_KEY=0x... \
///   forge script contracts/script/DeployAgentRegistry.s.sol \
///   --rpc-url http://43.103.2.62:8545 \
///   --broadcast
/// ```
///
/// Captures the deployed address in the broadcast log; copy it into
/// `node.toml` as `[meritium].agent_registry_address` and restart the
/// validator binary to activate the M5 write path.
contract DeployAgentRegistry is Script {
    function run() external returns (AgentRegistry) {
        // 500 MTC stake floor (= 500e18 wei) matches the Tier 1
        // documented threshold in CLAUDE.md §Tokenomics.
        uint256 minStake = 500 ether;

        // Slash manager defaults to msg.sender for testnet bring-up.
        // Mainnet should set this to the SlashManager.sol contract.
        address slashManager = vm.addr(vm.envUint("FOUNDRY_PRIVATE_KEY"));

        vm.startBroadcast();
        AgentRegistry registry = new AgentRegistry(minStake, slashManager);
        vm.stopBroadcast();

        return registry;
    }
}
