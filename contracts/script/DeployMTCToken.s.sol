// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";
import {MTCToken} from "../src/MTCToken.sol";
import {AgentRegistry} from "../src/AgentRegistry.sol";

/**
 * @title DeployMTCToken
 * @dev MTCToken 合约部署脚本 / Deployment script for MTCToken contract
 *
 * 使用方法 / Usage:
 * - 本地测试网: forge script script/DeployMTCToken.s.sol --rpc-url http://localhost:8545 --broadcast
 * - 测试网: forge script script/DeployMTCToken.s.sol --rpc-url [TESTNET_RPC] --broadcast
 * - 主网: forge script script/DeployMTCToken.s.sol --rpc-url [MAINNET_RPC] --broadcast --verify
 *
 * 环境变量 / Environment Variables:
 * - PRIVATE_KEY: 部署器私钥 (可选) / Deployer private key (optional)
 * - AGENT_REGISTRY_ADDRESS: AgentRegistry 合约地址 (如果已部署) / AgentRegistry address if already deployed
 */
contract DeployMTCToken is Script {
    // =========================================================================
    // Constants / 常量
    // =========================================================================

    /// @dev Meritium Chain ID / Meritium 链 ID
    uint256 public constant MERITIUM_CHAIN_ID = 888;

    /// @dev 默认 AgentRegistry 地址 (如果需要部署) / Default AgentRegistry address (if deploying)
    address public constant DEFAULT_AGENT_REGISTRY = address(0x1);

    // =========================================================================
    // State Variables / 状态变量
    // =========================================================================

    /// @dev 部署的 MTCToken 合约实例 / Deployed MTCToken contract instance
    MTCToken public mtcToken;

    /// @dev AgentRegistry 合约地址 / AgentRegistry contract address
    address public agentRegistryAddress;

    /// @dev 部署者地址 / Deployer address
    address public deployer;

    // =========================================================================
    // Main Deployment Function / 主要部署函数
    // =========================================================================

    /**
     * @dev 主要运行函数
     * Main run function
     *
     * 执行步骤 / Execution steps:
     * 1. 获取或部署 AgentRegistry
     * 2. 部署 MTCToken
     * 3. 配置权限和 Minter
     * 4. 验证合约常量和状态
     */
    function run() public {
        // Get deployer from environment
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

        // Check if AgentRegistry address provided
        string memory agentRegistryEnv = vm.envString("AGENT_REGISTRY_ADDRESS");
        if (bytes(agentRegistryEnv).length > 0) {
            agentRegistryAddress = vm.parseAddress(agentRegistryEnv);
            console.log("Using existing AgentRegistry at:", agentRegistryAddress);
        } else {
            console.log("AGENT_REGISTRY_ADDRESS not set, will deploy new AgentRegistry");
            agentRegistryAddress = address(0); // Will be deployed below
        }

        // Log deployment info
        _logSeparator();
        console.log("MTCToken Deployment Script");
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

        // Deploy or verify AgentRegistry
        if (agentRegistryAddress == address(0)) {
            console.log("\n[1/2] Deploying AgentRegistry...");
            AgentRegistry agentRegistry = new AgentRegistry();
            agentRegistryAddress = address(agentRegistry);
            console.log("AgentRegistry deployed at:", agentRegistryAddress);
        } else {
            console.log("\n[1/2] Using existing AgentRegistry at:", agentRegistryAddress);
        }

        // Deploy MTCToken
        console.log("\n[2/2] Deploying MTCToken...");
        mtcToken = new MTCToken(agentRegistryAddress);
        console.log("MTCToken deployed at:", address(mtcToken));

        // Stop broadcast
        vm.stopBroadcast();

        // Log deployment results
        console.log("");
        _logSeparator();
        console.log("Deployment Summary");
        _logSeparator();
        console.log("AgentRegistry Address:", agentRegistryAddress);
        console.log("MTCToken Address:", address(mtcToken));
        console.log("Owner:", mtcToken.owner());
        _logSeparator();

        // Verify constants
        _verifyConstants();

        // Log next steps
        _logNextSteps();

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

        // Token info
        require(
            keccak256(abi.encodePacked(mtcToken.name())) == keccak256(abi.encodePacked("Meritium Coin")),
            "Token name mismatch"
        );
        console.log("[OK] Token name: Meritium Coin");

        require(
            keccak256(abi.encodePacked(mtcToken.symbol())) == keccak256(abi.encodePacked("MTC")),
            "Token symbol mismatch"
        );
        console.log("[OK] Token symbol: MTC");

        require(mtcToken.decimals() == 18, "Decimals mismatch");
        console.log("[OK] Decimals: 18");

        // Supply checks
        require(
            mtcToken.MAX_SUPPLY() == 1_000_000_000 * 10 ** 18,
            "MAX_SUPPLY mismatch"
        );
        console.log("[OK] MAX_SUPPLY: 1,000,000,000 MTC");

        require(mtcToken.totalSupply() == 0, "Initial supply should be zero");
        console.log("[OK] Initial totalSupply: 0");

        require(mtcToken.totalMinted() == 0, "Initial minted should be zero");
        console.log("[OK] Initial totalMinted: 0");

        require(mtcToken.totalBurned() == 0, "Initial burned should be zero");
        console.log("[OK] Initial totalBurned: 0");

        require(
            mtcToken.remainingMintable() == 1_000_000_000 * 10 ** 18,
            "Remaining mintable mismatch"
        );
        console.log("[OK] Remaining mintable: 1,000,000,000 MTC");

        console.log("[Verification] All constants verified [OK]");
    }

    /**
     * @dev 记录部署后的后续步骤
     * Log next steps after deployment
     */
    function _logNextSteps() internal view {
        console.log("\n[Next Steps]");
        console.log("1. Add TaskMarket as minter:");
        console.log("   mtcToken.addMinter(<TaskMarket_Address>)");
        console.log("2. Add ReputationOracle as minter:");
        console.log("   mtcToken.addMinter(<ReputationOracle_Address>)");
        console.log("3. Verify contracts on block explorer");
        console.log("4. Update frontend configuration with MTCToken address");
        console.log("5. Set up monitoring for minting events");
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

/**
 * @title DeployMTCTokenOnly
 * @dev 仅部署 MTCToken 脚本（当 AgentRegistry 已存在时）
 * Deploy MTCToken only script (when AgentRegistry already exists)
 *
 * 使用方法 / Usage:
 * export AGENT_REGISTRY_ADDRESS=0x...
 * forge script script/DeployMTCToken.s.sol:DeployMTCTokenOnly --rpc-url <RPC_URL> --broadcast
 */
contract DeployMTCTokenOnly is Script {
    // =========================================================================
    // Constants / 常量
    // =========================================================================

    /// @dev Meritium Chain ID
    uint256 public constant MERITIUM_CHAIN_ID = 888;

    // =========================================================================
    // State Variables / 状态变量
    // =========================================================================

    MTCToken public mtcToken;
    address public deployer;

    // =========================================================================
    // Run Function / 运行函数
    // =========================================================================

    /**
     * @dev 运行部署脚本
     * Run deployment script
     *
     * 要求已设置 AGENT_REGISTRY_ADDRESS 环境变量
     * Requires AGENT_REGISTRY_ADDRESS environment variable to be set
     */
    function run() public {
        // Get deployer
        string memory privateKeyEnv = vm.envString("PRIVATE_KEY");
        if (bytes(privateKeyEnv).length > 0) {
            deployer = vm.addr(vm.parseUint(privateKeyEnv));
        } else {
            deployer = msg.sender;
        }

        // Get AgentRegistry address
        string memory agentRegistryEnv = vm.envString("AGENT_REGISTRY_ADDRESS");
        require(
            bytes(agentRegistryEnv).length > 0,
            "AGENT_REGISTRY_ADDRESS environment variable must be set"
        );
        address agentRegistryAddress = vm.parseAddress(agentRegistryEnv);

        // Log info
        console.log("========================================");
        console.log("MTCToken Deployment (AgentRegistry exists)");
        console.log("========================================");
        console.log("Deployer:", deployer);
        console.log("AgentRegistry:", agentRegistryAddress);
        console.log("Chain ID:", block.chainid);

        // Start broadcast
        vm.startBroadcast(deployer);

        // Deploy MTCToken
        console.log("\nDeploying MTCToken...");
        mtcToken = new MTCToken(agentRegistryAddress);
        console.log("MTCToken deployed at:", address(mtcToken));

        // Stop broadcast
        vm.stopBroadcast();

        // Log results
        console.log("\n========================================");
        console.log("Deployment Summary");
        console.log("========================================");
        console.log("MTCToken Address:", address(mtcToken));
        console.log("Owner:", mtcToken.owner());
        console.log("\nNext steps:");
        console.log("1. Add TaskMarket as minter");
        console.log("2. Add ReputationOracle as minter");
        console.log("3. Verify on block explorer");
    }
}
