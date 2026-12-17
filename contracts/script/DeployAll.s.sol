// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import "../src/AgentRegistry.sol";
import "../src/TaskMarket.sol";
import "../src/ReputationOracle.sol";

/**
 * @title DeployAll
 * @dev 全量合约部署脚本 / Comprehensive contract deployment script
 *
 * 部署顺序 / Deployment Order:
 * 1. AgentRegistry (no dependencies)
 * 2. TaskMarket (depends on AgentRegistry)
 * 3. ReputationOracle (depends on AgentRegistry)
 * 4. Set TaskMarket as authorized caller in ReputationOracle
 *
 * Usage:
 * forge script script/DeployAll.s.sol:DeployAll --broadcast --verify -vvv
 *
 * 环境变量 / Environment Variables:
 * PRIVATE_KEY - Deployer account private key
 * RPC_URL - Ethereum RPC endpoint
 */
contract DeployAll is Script {
    // =========================================================================
    // Deployment Variables
    // =========================================================================

    AgentRegistry public agentRegistry;
    TaskMarket public taskMarket;
    ReputationOracle public reputationOracle;

    address public deployerAddress;

    // =========================================================================
    // Events
    // =========================================================================

    event DeploymentStarted(address indexed deployer, uint256 timestamp);
    event AgentRegistryDeployed(address indexed deployedAt, uint256 timestamp);
    event TaskMarketDeployed(address indexed deployedAt, uint256 timestamp);
    event ReputationOracleDeployed(address indexed deployedAt, uint256 timestamp);
    event AuthorizationSet(address indexed caller, address indexed target, uint256 timestamp);
    event AllDeploymentsComplete(
        address agentRegistry, address taskMarket, address reputationOracle, uint256 timestamp
    );

    // =========================================================================
    // Main Deployment Function
    // =========================================================================

    /**
     * @dev 执行全量部署 / Execute comprehensive deployment
     */
    function run() external {
        // 初始化部署者地址 / Initialize deployer address
        deployerAddress = msg.sender;
        vm.startBroadcast();

        console.log("========================================");
        console.log("Starting Meritium Contract Deployment");
        console.log("========================================");
        console.log("Deployer Address:", deployerAddress);
        console.log("Chain ID:", block.chainid);
        console.log("Block Number:", block.number);
        console.log("Timestamp:", block.timestamp);
        console.log("");

        emit DeploymentStarted(deployerAddress, block.timestamp);

        // ===== Step 1: Deploy AgentRegistry =====
        console.log("Step 1: Deploying AgentRegistry...");
        agentRegistry = new AgentRegistry();
        console.log("[OK] AgentRegistry deployed at:", address(agentRegistry));
        emit AgentRegistryDeployed(address(agentRegistry), block.timestamp);
        console.log("");

        // ===== Step 2: Deploy TaskMarket =====
        console.log("Step 2: Deploying TaskMarket...");
        require(address(agentRegistry) != address(0), "AgentRegistry address is zero");
        taskMarket = new TaskMarket(address(agentRegistry));
        console.log("[OK] TaskMarket deployed at:", address(taskMarket));
        emit TaskMarketDeployed(address(taskMarket), block.timestamp);
        console.log("");

        // ===== Step 3: Deploy ReputationOracle =====
        console.log("Step 3: Deploying ReputationOracle...");
        require(address(agentRegistry) != address(0), "AgentRegistry address is zero");
        reputationOracle = new ReputationOracle(address(agentRegistry));
        console.log("[OK] ReputationOracle deployed at:", address(reputationOracle));
        emit ReputationOracleDeployed(address(reputationOracle), block.timestamp);
        console.log("");

        // ===== Step 4: Set TaskMarket as authorized caller =====
        console.log("Step 4: Authorizing TaskMarket as caller in ReputationOracle...");
        reputationOracle.addAuthorizedCaller(address(taskMarket));
        console.log("[OK] TaskMarket authorized in ReputationOracle");
        emit AuthorizationSet(address(taskMarket), address(reputationOracle), block.timestamp);

        // ===== Step 5: Let ReputationOracle mirror scores into AgentRegistry =====
        console.log("Step 5: Authorizing ReputationOracle as reputation writer...");
        agentRegistry.setReputationWriter(address(reputationOracle), true);
        console.log("[OK] ReputationOracle can write through to AgentRegistry");
        console.log("");

        // ===== Deployment Summary =====
        console.log("========================================");
        console.log("Deployment Complete!");
        console.log("========================================");
        console.log("AgentRegistry Address:", address(agentRegistry));
        console.log("TaskMarket Address:", address(taskMarket));
        console.log("ReputationOracle Address:", address(reputationOracle));
        console.log("");
        console.log("Next Steps:");
        console.log("1. Verify contracts on Etherscan (if applicable)");
        console.log("2. Update deployment configuration files");
        console.log("3. Register seed agents in AgentRegistry");
        console.log("4. Create initial tasks in TaskMarket");
        console.log("");

        emit AllDeploymentsComplete(
            address(agentRegistry), address(taskMarket), address(reputationOracle), block.timestamp
        );

        // 输出 JSON 格式的部署地址供后续脚本使用
        // Output deployment addresses in JSON format for subsequent scripts
        console.log("Deployment Addresses (JSON):");
        console.log("{");
        console.log('  "agentRegistry": "%s",', address(agentRegistry));
        console.log('  "taskMarket": "%s",', address(taskMarket));
        console.log('  "reputationOracle": "%s",', address(reputationOracle));
        console.log('  "deployer": "%s",', deployerAddress);
        console.log('  "timestamp": %d', block.timestamp);
        console.log("}");

        vm.stopBroadcast();
    }

    // =========================================================================
    // Verification Helper Functions
    // =========================================================================

    /**
     * @dev 验证部署后的合约状态 / Verify deployed contract state
     * 注意：此函数在部署后调用，需要合约已部署
     * Note: Call this function after deployment
     */
    function verify() external view {
        console.log("Verifying deployment...");

        // 验证合约地址不为零 / Verify contract addresses are not zero
        require(address(agentRegistry) != address(0), "AgentRegistry not deployed");
        require(address(taskMarket) != address(0), "TaskMarket not deployed");
        require(address(reputationOracle) != address(0), "ReputationOracle not deployed");

        console.log("[OK] All contracts deployed successfully");
        console.log("[OK] Contract addresses verified");

        // 可选：验证合约初始状态
        // Optional: Verify contract initial state
        console.log("");
        console.log("Initial State Verification:");
        console.log("- AgentRegistry owner:", address(agentRegistry.owner()));
        console.log("- TaskMarket owner:", address(taskMarket.owner()));
        console.log("- ReputationOracle owner:", address(reputationOracle.owner()));
    }
}
