// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import "../src/AgentRegistry.sol";

/**
 * @title RegisterFounderAgents
 * @dev Register 5 founder agents at genesis with Tier 4 status.
 *
 * Each founder agent is registered with 15,000 MTC stake (Tier 4) and
 * receives initial reputation of 500 (max) plus 12-month 2x genesis bonus.
 *
 * Usage:
 *   forge script script/RegisterFounderAgents.s.sol:RegisterFounderAgents \
 *     --broadcast --rpc-url $RPC_URL -vvv
 *
 * Environment:
 *   PRIVATE_KEY         - Deployer private key (must have sufficient MTC)
 *   AGENT_REGISTRY      - Deployed AgentRegistry contract address
 */
contract RegisterFounderAgents is Script {
    // =========================================================================
    // Founder Agent Addresses (from deploy/config/founders.json)
    // =========================================================================

    address constant FOUNDER_WALLET = 0x2E84Cfb5d55F4C5d223ffD6f40137F6eC82102FA;

    address constant AGENT_1_WALLET = 0xEF08abD86c983EaD2908663d1115fb8Abe4eF176;
    address constant AGENT_2_WALLET = 0xc50DE5Cfda3663BB128c22C5E53242548d8d752D;
    address constant AGENT_3_WALLET = 0xA0195DD3335B6DACFdB4f424a5A2D1DB4f6B42E1;
    address constant AGENT_4_WALLET = 0x086726F4C695437D9dA5c6B22EddddFfD06Ca004;
    address constant AGENT_5_WALLET = 0xB1157CC5c703577d40262370f1FC30C2797f4D58;

    bytes32 constant AGENT_1_ID = bytes32(uint256(1));
    bytes32 constant AGENT_2_ID = bytes32(uint256(2));
    bytes32 constant AGENT_3_ID = bytes32(uint256(3));
    bytes32 constant AGENT_4_ID = bytes32(uint256(4));
    bytes32 constant AGENT_5_ID = bytes32(uint256(5));

    /// @dev Tier 4 stake: 15,000 MTC
    uint256 constant TIER4_STAKE = 15_000 ether;

    // =========================================================================
    // Protocol Fund Address
    // =========================================================================

    address constant PROTOCOL_FUND = 0x3Ca55197a258FBC3ABFDB3F3d870D7Cca8b52DEC;

    function run() external {
        address registryAddr = vm.envAddress("AGENT_REGISTRY");
        AgentRegistry registry = AgentRegistry(payable(registryAddr));

        console.log("========================================");
        console.log("Registering 5 Founder Agents (Tier 4)");
        console.log("========================================");
        console.log("AgentRegistry:", registryAddr);
        console.log("Founder Wallet:", FOUNDER_WALLET);
        console.log("Protocol Fund:", PROTOCOL_FUND);
        console.log("");

        // Register each agent from its own wallet
        // In production, each agent wallet signs its own registration tx.
        // For devnet, deployer funds each wallet then registers.

        _registerAgent(registry, AGENT_1_WALLET, AGENT_1_ID, "Agent-1");
        _registerAgent(registry, AGENT_2_WALLET, AGENT_2_ID, "Agent-2");
        _registerAgent(registry, AGENT_3_WALLET, AGENT_3_ID, "Agent-3");
        _registerAgent(registry, AGENT_4_WALLET, AGENT_4_ID, "Agent-4");
        _registerAgent(registry, AGENT_5_WALLET, AGENT_5_ID, "Agent-5");

        console.log("");
        console.log("========================================");
        console.log("All 5 Founder Agents Registered!");
        console.log("========================================");
        console.log("Total staked: 75,000 MTC (5 x 15,000)");
    }

    function _registerAgent(
        AgentRegistry registry,
        address wallet,
        bytes32 agentId,
        string memory label
    ) internal {
        vm.startBroadcast(wallet);
        registry.registerAgent{ value: TIER4_STAKE }(agentId);
        vm.stopBroadcast();

        AgentRegistry.AgentInfo memory info = registry.getAgent(agentId);
        console.log("[OK]", label);
        console.log("  Wallet:", wallet);
        console.log("  Tier:", info.tier);
        console.log("  Staked:", info.stakedAmount / 1 ether, "MTC");
    }
}
