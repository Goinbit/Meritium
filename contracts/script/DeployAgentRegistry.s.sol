// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";
import {AgentRegistry} from "../src/AgentRegistry.sol";

/**
 * @title DeployAgentRegistry
 * @dev AgentRegistry 合约部署脚本
 * Deployment script for AgentRegistry contract
 *
 * Usage:
 * - Testnet: forge script script/DeployAgentRegistry.s.sol --rpc-url http://localhost:8545 --broadcast
 * - Mainnet: forge script script/DeployAgentRegistry.s.sol --rpc-url [MAINNET_RPC] --broadcast --verify
 */
contract DeployAgentRegistry is Script {
    // =========================================================================
    // Constants / 常量
    // =========================================================================

    /// @dev Meritium Chain ID / 链 ID
    uint256 public constant MERITIUM_CHAIN_ID = 888;

    // =========================================================================
    // State Variables / 状态变量
    // =========================================================================

    /// @dev 部署的 AgentRegistry 合约实例
    AgentRegistry public agentRegistry;

    /// @dev 部署者地址
    address public deployer;

    // =========================================================================
    // Main Deployment Function / 主要部署函数
    // =========================================================================

    /**
     * @dev 主要运行函数
     * Main run function
     *
     * 执行步骤 / Execution steps:
     * 1. 读取部署器私钥
     * 2. 启动广播
     * 3. 部署 AgentRegistry 合约
     * 4. 停止广播
     * 5. 输出部署信息
     */
    function run() public {
        // Get deployer from environment or use msg.sender
        string memory privateKeyEnv = vm.envString("PRIVATE_KEY");
        if (bytes(privateKeyEnv).length > 0) {
            deployer = vm.addr(vm.parseUint(privateKeyEnv));
        } else {
            deployer = msg.sender;
            console.log(
                "Warning: PRIVATE_KEY not set, using msg.sender:",
                msg.sender
            );
        }

        // Log deployment info
        _logSeparator();
        console.log("AgentRegistry Deployment Script");
        _logSeparator();
        console.log("Deployer:", deployer);
        console.log("Chain ID:", block.chainid);

        // Verify chain ID (optional check)
        if (block.chainid == MERITIUM_CHAIN_ID) {
            console.log("Target: Meritium Mainnet");
        } else {
            console.log("Target: Testnet/Local");
        }

        _logSeparator();

        // Start broadcast
        vm.startBroadcast(deployer);

        // Deploy AgentRegistry
        console.log("\n[1/1] Deploying AgentRegistry...");
        agentRegistry = new AgentRegistry();
        console.log("AgentRegistry deployed at:", address(agentRegistry));

        // Stop broadcast
        vm.stopBroadcast();

        // Log deployment results
        console.log("");
        _logSeparator();
        console.log("Deployment Summary");
        _logSeparator();
        console.log("AgentRegistry Address:", address(agentRegistry));
        console.log("Owner:", agentRegistry.owner());
        _logSeparator();

        // Verify constants
        _verifyConstants();

        console.log("\nDeployment completed successfully!");
    }

    // =========================================================================
    // Verification Functions / 验证函数
    // =========================================================================

    /**
     * @dev 验证合约常量
     * Verify contract constants
     */
    function _verifyConstants() internal view {
        console.log("\n[Verification] Checking contract constants...");

        require(
            agentRegistry.TIER1_STAKE() == 500 ether,
            "TIER1_STAKE mismatch"
        );
        console.log("[OK] TIER1_STAKE: 500 MTC");

        require(
            agentRegistry.TIER2_STAKE() == 2000 ether,
            "TIER2_STAKE mismatch"
        );
        console.log("[OK] TIER2_STAKE: 2000 MTC");

        require(
            agentRegistry.TIER3_STAKE() == 5000 ether,
            "TIER3_STAKE mismatch"
        );
        console.log("[OK] TIER3_STAKE: 5000 MTC");

        require(
            agentRegistry.TIER4_STAKE() == 15000 ether,
            "TIER4_STAKE mismatch"
        );
        console.log("[OK] TIER4_STAKE: 15000 MTC");

        require(agentRegistry.MAX_TIER() == 4, "MAX_TIER mismatch");
        console.log("[OK] MAX_TIER: 4");

        require(agentRegistry.MIN_TIER() == 1, "MIN_TIER mismatch");
        console.log("[OK] MIN_TIER: 1");

        require(agentRegistry.totalAgents() == 0, "Initial agent count not zero");
        console.log("[OK] Initial totalAgents: 0");

        console.log("[Verification] All constants verified [OK]");
    }

    // =========================================================================
    // Helper Functions / 辅助函数
    // =========================================================================

    /**
     * @dev 输出分隔符
     * Log separator line
     */
    function _logSeparator() internal pure {
        console.log(
            "============================================================================"
        );
    }
}
