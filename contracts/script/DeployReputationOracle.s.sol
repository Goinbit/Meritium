// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import { Script } from "forge-std/Script.sol";
import { console } from "forge-std/console.sol";
import { ReputationOracle } from "../src/ReputationOracle.sol";
import { AgentRegistry } from "../src/AgentRegistry.sol";

/**
 * @title DeployReputationOracle.s.sol
 * @dev ReputationOracle 合约部署脚本 / Deployment script for ReputationOracle
 *
 * 使用方法 / Usage:
 *
 * 本地部署 (Local deployment):
 * forge script script/DeployReputationOracle.s.sol --rpc-url http://localhost:8545 --broadcast
 *
 * 指定 AgentRegistry 地址 (Specify AgentRegistry address):
 * forge script script/DeployReputationOracle.s.sol --rpc-url http://localhost:8545 --broadcast \
 *   --sig "deploy(address)" 0x1234567890123456789012345678901234567890
 *
 * 测试网部署 (Testnet deployment):
 * forge script script/DeployReputationOracle.s.sol --rpc-url <TESTNET_RPC_URL> \
 *   --broadcast --verify --etherscan-api-key <API_KEY>
 */
contract DeployReputationOracle is Script {
    // =========================================================================
    // Constants / 常量
    // =========================================================================

    /// @dev 部署器地址环境变量 / Deployer address environment variable
    string private constant DEPLOYER_ENV = "DEPLOYER_ADDRESS";

    /// @dev AgentRegistry 地址环境变量 / AgentRegistry address environment variable
    string private constant AGENT_REGISTRY_ENV = "AGENT_REGISTRY_ADDRESS";

    // =========================================================================
    // State / 状态
    // =========================================================================

    /// @dev 部署器地址 / Deployer address
    address public deployerAddress;

    /// @dev AgentRegistry 地址 / AgentRegistry contract address
    address public agentRegistryAddress;

    /// @dev 已部署的 ReputationOracle 地址 / Deployed ReputationOracle address
    address public deployedReputationOracle;

    // =========================================================================
    // Main Deployment Function / 主部署函数
    // =========================================================================

    /**
     * @dev 主要部署函数
     * Main deployment function
     *
     * 将自动从环境变量读取 AgentRegistry 地址，如果未设置则会部署新的
     * AgentRegistry
     * Automatically reads AgentRegistry address from environment variables
     * If not set, will deploy a new AgentRegistry instance
     *
     * 需要的环境变量 / Required environment variables:
     * - DEPLOYER_ADDRESS: 部署器地址 / Deployer address (optional, defaults to msg.sender)
     * - AGENT_REGISTRY_ADDRESS: AgentRegistry 地址 / AgentRegistry address (optional)
     */
    function run() public virtual {
        // 读取或设置部署器地址 / Read or set deployer address
        _setDeployerAddress();

        // 读取或部署 AgentRegistry / Read or deploy AgentRegistry
        _setupAgentRegistry();

        // 开始广播交易 / Start transaction broadcasting
        vm.startBroadcast(deployerAddress);

        // 部署 ReputationOracle / Deploy ReputationOracle
        _deployReputationOracle();

        // 结束广播 / End broadcasting
        vm.stopBroadcast();

        // 打印结果 / Print results
        _printDeploymentResults();
    }

    /**
     * @dev 带参数的部署函数 - 指定 AgentRegistry 地址
     * Deployment function with parameters - specify AgentRegistry address
     *
     * 使用此函数指定现有的 AgentRegistry 地址
     * Use this function to specify an existing AgentRegistry address
     *
     * @param _agentRegistry AgentRegistry 合约地址 / AgentRegistry contract address
     *
     * 使用方法 / Usage:
     * forge script script/DeployReputationOracle.s.sol --rpc-url <RPC_URL> --broadcast \
     *   --sig "deploy(address)" 0x1234567890123456789012345678901234567890
     */
    function deploy(address _agentRegistry) public {
        // 验证 AgentRegistry 地址 / Validate AgentRegistry address
        require(_agentRegistry != address(0), "AgentRegistry address cannot be zero");

        // 设置部署器地址 / Set deployer address
        deployerAddress = msg.sender;
        agentRegistryAddress = _agentRegistry;

        // 开始广播 / Start broadcasting
        vm.startBroadcast(deployerAddress);

        // 部署 ReputationOracle / Deploy ReputationOracle
        _deployReputationOracle();

        // 结束广播 / End broadcasting
        vm.stopBroadcast();

        // 打印结果 / Print results
        _printDeploymentResults();
    }

    // =========================================================================
    // Internal Functions / 内部函数
    // =========================================================================

    /**
     * @dev 设置部署器地址
     * Set deployer address from environment or use tx.origin
     */
    function _setDeployerAddress() internal {
        // 尝试从环境变量读取 / Try to read from environment
        string memory deployerEnv = vm.envString(DEPLOYER_ENV);

        if (bytes(deployerEnv).length > 0) {
            // 从环境变量获取 / Get from environment
            deployerAddress = vm.parseAddress(deployerEnv);
            console.log("Using deployer address from environment:", deployerAddress);
        } else {
            // 使用 tx.origin (在 broadcast 时) / Use tx.origin (during broadcast)
            deployerAddress = tx.origin;
            console.log("Using tx.origin as deployer:", deployerAddress);
        }
    }

    /**
     * @dev 设置或部署 AgentRegistry
     * Setup or deploy AgentRegistry
     *
     * 策略:
     * 1. 尝试从环境变量读取现有的 AgentRegistry 地址
     * 2. 如果未设置，检查 script 目录下的部署记录
     * 3. 如果仍未找到，部署新的 AgentRegistry 实例
     *
     * Strategy:
     * 1. Try to read existing AgentRegistry address from environment
     * 2. If not set, check for deployment records
     * 3. If still not found, deploy a new AgentRegistry instance
     */
    function _setupAgentRegistry() internal {
        // 尝试从环境变量读取 / Try to read from environment
        try vm.envAddress(AGENT_REGISTRY_ENV) returns (address registryAddress) {
            agentRegistryAddress = registryAddress;
            console.log("Using AgentRegistry from environment:", agentRegistryAddress);
            return;
        } catch { }

        // 如果环境变量中没有，则部署新的 AgentRegistry / Deploy new if not in
        // environment
        console.log("AgentRegistry address not found in environment. Need to deploy or specify it.");
        console.log(
            "Please set AGENT_REGISTRY_ADDRESS environment variable or use deploy(address) function"
        );

        // 临时部署 AgentRegistry (用于测试) / Temporary deployment for testing
        vm.startBroadcast(deployerAddress);
        AgentRegistry agentRegistry = new AgentRegistry();
        agentRegistryAddress = address(agentRegistry);
        vm.stopBroadcast();

        console.log("Deployed new AgentRegistry at:", agentRegistryAddress);
    }

    /**
     * @dev 部署 ReputationOracle 合约
     * Deploy ReputationOracle contract
     */
    function _deployReputationOracle() internal {
        console.log("=== Deploying ReputationOracle ===");
        console.log("Deployer:", deployerAddress);
        console.log("AgentRegistry:", agentRegistryAddress);

        // 部署合约 / Deploy contract
        ReputationOracle reputationOracle = new ReputationOracle(agentRegistryAddress);
        deployedReputationOracle = address(reputationOracle);

        // 允许 ReputationOracle 回写 AgentRegistry / Let the oracle mirror scores
        // 需要 registry owner 是当前广播账户(本脚本默认如此)。
        AgentRegistry(payable(agentRegistryAddress))
            .setReputationWriter(deployedReputationOracle, true);

        console.log("ReputationOracle deployed at:", deployedReputationOracle);
        console.log("ReputationOracle authorized as reputation writer in AgentRegistry");
    }

    /**
     * @dev 打印部署结果
     * Print deployment results and configuration
     */
    function _printDeploymentResults() internal view {
        console.log("");
        console.log("=== Deployment Summary ===");
        console.log("Deployer Address:", deployerAddress);
        console.log("AgentRegistry Address:", agentRegistryAddress);
        console.log("ReputationOracle Address:", deployedReputationOracle);
        console.log("");
        console.log("=== Configuration ===");
        console.log("Default Reputation: 500");
        console.log("Max Reputation: 1000");
        console.log("Min Reputation: 0");
        console.log("");
        console.log("=== Tier Multipliers ===");
        console.log("Tier 1: 1.0x");
        console.log("Tier 2: 1.5x");
        console.log("Tier 3: 2.2x");
        console.log("Tier 4: 3.5x");
        console.log("");
        console.log("=== Next Steps ===");
        console.log("1. Add TaskMarket as authorized caller:");
        console.log("   reputationOracle.addAuthorizedCaller(taskMarketAddress)");
        console.log("");
        console.log("2. Add other authorized contracts as needed");
        console.log("");
        console.log("3. Configure PoAW reward parameters in TaskMarket");
        console.log("");
    }

    // =========================================================================
    // Helper Functions / 辅助函数
    // =========================================================================

    /**
     * @dev 验证部署结果
     * Verify deployment results
     *
     * 这个函数可以用来验证合约是否正确部署
     * This function can be used to verify if contracts are correctly deployed
     */
    function verify() public view {
        require(deployedReputationOracle != address(0), "ReputationOracle not deployed");

        console.log("Verification Results:");
        console.log("ReputationOracle is at:", deployedReputationOracle);
        console.log("Code size:", deployedReputationOracle.code.length);

        require(deployedReputationOracle.code.length > 0, "ReputationOracle code is empty");
        console.log("[OK] Deployment verified!");
    }
}

/**
 * @title DeployReputationOracleWithVerification.s.sol
 * @dev 带验证的完整部署脚本 / Complete deployment script with verification
 *
 * 这个脚本在部署后自动验证合约
 * This script automatically verifies the contract after deployment
 */
contract DeployReputationOracleWithVerification is DeployReputationOracle {
    /**
     * @dev 覆盖 run 函数，添加验证步骤
     * Override run function to add verification
     */
    function run() public override {
        // 执行标准部署流程 / Execute standard deployment
        super.run();

        // 验证部署结果 / Verify deployment
        verify();
    }
}
