// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {SlashManager} from "../src/SlashManager.sol";
import {console} from "forge-std/console.sol";

/**
 * @title DeploySlashManager
 * @dev SlashManager 合约部署脚本 / SlashManager contract deployment script
 *
 * 使用方法 / Usage:
 *
 * 本地测试网:
 * forge script script/DeploySlashManager.s.sol --rpc-url http://localhost:8545 --broadcast -vvv
 *
 * 指定 AgentRegistry 和 ReputationOracle 地址:
 * forge script script/DeploySlashManager.s.sol \
 *   --constructor-args "0x1234..." "0x5678..." \
 *   --rpc-url http://localhost:8545 \
 *   --broadcast -vvv
 */
contract DeploySlashManager is Script {
    // =========================================================================
    // Deployment Parameters / 部署参数
    // =========================================================================

    /// @dev AgentRegistry 合约地址 / AgentRegistry contract address
    /// 如果为 address(0)，将从环境变量或使用示例地址 / If address(0), will use environment variable or placeholder
    address public agentRegistryAddress = address(0);

    /// @dev ReputationOracle 合约地址 / ReputationOracle contract address
    /// 如果为 address(0)，将从环境变量或使用示例地址 / If address(0), will use environment variable or placeholder
    address public reputationOracleAddress = address(0);

    /// @dev 部署的 SlashManager 合约实例 / Deployed SlashManager instance
    SlashManager public slashManager;

    // =========================================================================
    // Main Deployment Function / 主部署函数
    // =========================================================================

    /**
     * @dev 运行部署 / Run deployment
     */
    function run() public {
        // 获取部署者地址 / Get deployer address
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        console.log("Deploying SlashManager from address:", deployer);

        // 加载依赖合约地址 / Load dependency contract addresses
        _loadAddresses();

        // 验证依赖合约地址 / Validate dependency addresses
        require(
            agentRegistryAddress != address(0),
            "AgentRegistry address must be set"
        );
        require(
            reputationOracleAddress != address(0),
            "ReputationOracle address must be set"
        );

        console.log("AgentRegistry address:", agentRegistryAddress);
        console.log("ReputationOracle address:", reputationOracleAddress);

        // 开始广播事务 / Start broadcasting transactions
        vm.startBroadcast(deployerPrivateKey);

        // 部署 SlashManager / Deploy SlashManager
        slashManager = new SlashManager(agentRegistryAddress, reputationOracleAddress);

        vm.stopBroadcast();

        // 输出部署信息 / Output deployment info
        _logDeploymentInfo(deployer);
    }

    // =========================================================================
    // Helper Functions / 辅助函数
    // =========================================================================

    /**
     * @dev 加载或设置依赖合约地址
     * Load or set dependency contract addresses
     *
     * 优先级 / Priority:
     * 1. 环境变量 / Environment variables
     * 2. .env 文件配置 / .env file configuration
     * 3. 硬编码的示例地址 / Hardcoded example addresses
     */
    function _loadAddresses() internal {
        // 从环境变量加载 AgentRegistry 地址 / Load AgentRegistry from env
        if (bytes(vm.envString("AGENT_REGISTRY_ADDRESS")).length != 0) {
            agentRegistryAddress = vm.envAddress("AGENT_REGISTRY_ADDRESS");
        }
        // 从环境变量加载 ReputationOracle 地址 / Load ReputationOracle from env
        if (bytes(vm.envString("REPUTATION_ORACLE_ADDRESS")).length != 0) {
            reputationOracleAddress = vm.envAddress(
                "REPUTATION_ORACLE_ADDRESS"
            );
        }

        // 如果未设置，使用示例地址（仅用于演示，实际部署需真实地址）
        // If not set, use example addresses (for demo only, real deployment needs actual addresses)
        if (agentRegistryAddress == address(0)) {
            console.log(
                "WARNING: AgentRegistry address not set, please set AGENT_REGISTRY_ADDRESS env var"
            );
            // 示例地址，需要替换为实际地址
            // agentRegistryAddress = 0x1234567890123456789012345678901234567890;
        }

        if (reputationOracleAddress == address(0)) {
            console.log(
                "WARNING: ReputationOracle address not set, please set REPUTATION_ORACLE_ADDRESS env var"
            );
            // 示例地址，需要替换为实际地址
            // reputationOracleAddress = 0x0987654321098765432109876543210987654321;
        }
    }

    /**
     * @dev 输出部署信息 / Output deployment info
     *
     * @param deployer 部署者地址 / Deployer address
     */
    function _logDeploymentInfo(address deployer) internal view {
        console.log("\n========== Deployment Summary ==========");
        console.log("Deployer:", deployer);
        console.log("SlashManager address:", address(slashManager));
        console.log("AgentRegistry address:", agentRegistryAddress);
        console.log("ReputationOracle address:", reputationOracleAddress);
        console.log("========================================\n");

        // 输出部署配置信息 / Output deployment configuration
        console.log("Slash Rates (basis points):");
        console.log("  MINOR: 100 (1%)");
        console.log("  MEDIUM: 1000 (10%)");
        console.log("  MAJOR: 3000 (30%)");
        console.log("  CRITICAL: 10000 (100%)");

        console.log("\nReputation Reductions:");
        console.log("  MINOR: 50");
        console.log("  MEDIUM: 150");
        console.log("  MAJOR: 300");
        console.log("  CRITICAL: 1000 (zero)");

        console.log("\nAuto-escalation:");
        console.log("  Threshold: 3 MINOR -> auto-escalate to MEDIUM");

        console.log("\nNext steps:");
        console.log("1. Authorize SlashManager in ReputationOracle:");
        console.log("   reputationOracle.authorizeCaller(slashManagerAddress)");
        console.log("2. Add any additional slashers if needed:");
        console.log("   slashManager.addSlasher(slasherAddress)");
        console.log("3. Verify deployment with:");
        console.log("   cast call <slashManagerAddress> 'agentRegistry()(address)'");
    }
}
