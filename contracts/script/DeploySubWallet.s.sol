// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import {SubWallet} from "../src/SubWallet.sol";
import {SubWalletFactory} from "../src/SubWalletFactory.sol";

/**
 * @title DeploySubWallet
 * @dev SubWallet 和 SubWalletFactory 部署脚本
 * Deployment script for SubWallet and SubWalletFactory
 *
 * 使用方法 / Usage:
 * forge script script/DeploySubWallet.s.sol --rpc-url <RPC_URL> --broadcast
 *
 * 或在本地测试 / Or for local testing:
 * forge script script/DeploySubWallet.s.sol
 */
contract DeploySubWallet is Script {
    // =========================================================================
    // State Variables for Deployment / 部署状态变量
    // =========================================================================

    SubWalletFactory public subWalletFactory;

    // 部署事件（用于追踪） / Deployment events for tracking
    event SubWalletFactoryDeployed(address indexed factoryAddress);
    event SampleSubWalletsCreated(
        address indexed masterWallet1,
        address indexed masterWallet2,
        address subWallet1,
        address subWallet2
    );

    // =========================================================================
    // Main Deployment Function / 主要部署函数
    // =========================================================================

    function run() public {
        // 从环境变量获取部署者私钥 / Get deployer private key from environment
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");

        // 使用部署者账户开始广播 / Start broadcasting with deployer account
        vm.startBroadcast(deployerPrivateKey);

        // 步骤 1: 部署 SubWalletFactory / Step 1: Deploy SubWalletFactory
        subWalletFactory = new SubWalletFactory();
        console.log("SubWalletFactory deployed at:", address(subWalletFactory));
        emit SubWalletFactoryDeployed(address(subWalletFactory));

        // 步骤 2: 部署示例 SubWallet（可选）
        // Step 2: Deploy sample SubWallets (optional)
        // 注意：这些是示例，实际部署时应根据需要修改
        // Note: These are samples, modify based on actual needs

        // 示例 1: 部署一个示例 SubWallet
        // Example 1: Deploy a sample SubWallet
        address exampleMaster = msg.sender; // 部署者作为 Master / Deployer as Master
        address exampleOperator = vm.envAddress("OPERATOR_ADDRESS"); // 从环境变量获取 Operator

        address sampleSubWallet1 = subWalletFactory.createSubWallet(
            exampleMaster,
            exampleOperator
        );
        console.log("Sample SubWallet 1 created at:", sampleSubWallet1);

        // 步骤 3: 添加白名单合约（可选）
        // Step 3: Add whitelisted contracts (optional)
        // 这些应该是 Meritium 的核心合约：AgentRegistry, TaskMarket 等
        // These should be Meritium core contracts: AgentRegistry, TaskMarket, etc.

        SubWallet subWallet1 = SubWallet(payable(sampleSubWallet1));

        // 添加示例白名单合约 / Add sample whitelisted contracts
        // 注意：在实际部署时，这些地址应该来自已部署的 Meritium 合约
        // Note: In production, these addresses should come from deployed Meritium contracts
        address agentRegistry = vm.envOr(
            "AGENT_REGISTRY",
            address(0x1111111111111111111111111111111111111111)
        );
        address taskMarket = vm.envOr(
            "TASK_MARKET",
            address(0x2222222222222222222222222222222222222222)
        );
        address reputationOracle = vm.envOr(
            "REPUTATION_ORACLE",
            address(0x3333333333333333333333333333333333333333)
        );

        if (agentRegistry != address(0)) {
            subWallet1.addWhitelistedContract(agentRegistry);
            console.log("Added AgentRegistry to whitelist:", agentRegistry);
        }

        if (taskMarket != address(0)) {
            subWallet1.addWhitelistedContract(taskMarket);
            console.log("Added TaskMarket to whitelist:", taskMarket);
        }

        if (reputationOracle != address(0)) {
            subWallet1.addWhitelistedContract(reputationOracle);
            console.log("Added ReputationOracle to whitelist:", reputationOracle);
        }

        // 结束广播 / Stop broadcasting
        vm.stopBroadcast();

        // 步骤 4: 输出部署信息 / Step 4: Output deployment info
        console.log("=== SubWallet Deployment Summary ===");
        console.log("SubWalletFactory:", address(subWalletFactory));
        console.log("Sample SubWallet 1:", sampleSubWallet1);
        console.log("Master Wallet:", exampleMaster);
        console.log("Operator:", exampleOperator);
        console.log("=====================================");
    }

    // =========================================================================
    // Helper Functions for Testing / 测试辅助函数
    // =========================================================================

    /**
     * @dev 仅用于测试：快速验证部署
     * For testing only: Quick deployment verification
     */
    function verify() public {
        require(
            address(subWalletFactory) != address(0),
            "SubWalletFactory not deployed"
        );
        console.log("SubWalletFactory verification passed");
    }
}

/**
 * @title DeploySubWalletLocal
 * @dev 本地测试部署脚本（不需要 PRIVATE_KEY 和 OPERATOR_ADDRESS 环境变量）
 * Local testing deployment script (doesn't require env variables)
 *
 * 使用方法 / Usage:
 * forge script script/DeploySubWallet.s.sol:DeploySubWalletLocal
 */
contract DeploySubWalletLocal is Script {
    function run() public {
        // 本地测试无需广播 / No broadcasting needed for local testing

        // 创建测试账户 / Create test accounts
        address masterWallet = address(0x1234567890123456789012345678901234567890);
        address operator = address(uint160(uint256(keccak256("deploy-subwallet-local-operator"))));

        console.log("Deploying SubWalletFactory locally...");

        // 部署工厂 / Deploy factory
        SubWalletFactory factory = new SubWalletFactory();
        console.log("SubWalletFactory:", address(factory));

        // 创建示例 SubWallet / Create sample SubWallet
        address subWalletAddr = factory.createSubWallet(masterWallet, operator);
        console.log("SubWallet:", subWalletAddr);

        // 验证 / Verify
        assert(factory.getSubWallet(masterWallet) == subWalletAddr);
        console.log("Local deployment verification passed!");

        // 输出信息 / Output info
        console.log("=== Local Test Deployment ===");
        console.log("Factory:", address(factory));
        console.log("SubWallet:", subWalletAddr);
        console.log("Master:", masterWallet);
        console.log("Operator:", operator);
        console.log("=============================");
    }
}

/**
 * @title DeploySubWalletWithInitialization
 * @dev 完整初始化部署脚本
 * Complete initialization deployment script with setup
 *
 * 这个脚本部署 SubWallet 并进行完整初始化，包括：
 * This script deploys and fully initializes SubWallet with:
 * - Factory 部署 / Factory deployment
 * - SubWallet 创建 / SubWallet creation
 * - 白名单合约添加 / Whitelist contracts
 * - 初始 Gas 限额设置 / Initial gas limit setup
 *
 * 使用方法 / Usage:
 * forge script script/DeploySubWallet.s.sol:DeploySubWalletWithInitialization --rpc-url <RPC_URL> --broadcast
 */
contract DeploySubWalletWithInitialization is Script {
    function run() public {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address operatorAddress = vm.envAddress("OPERATOR_ADDRESS");

        // 部署合约地址 / Deployed contract addresses
        address agentRegistry = vm.envOr(
            "AGENT_REGISTRY",
            address(uint160(uint256(keccak256("deploy-subwallet-agent-registry"))))
        );
        address taskMarket = vm.envOr(
            "TASK_MARKET",
            address(uint160(uint256(keccak256("deploy-subwallet-task-market"))))
        );
        address slashManager = vm.envOr(
            "SLASH_MANAGER",
            address(uint160(uint256(keccak256("deploy-subwallet-slash-manager"))))
        );
        address reputationOracle = vm.envOr(
            "REPUTATION_ORACLE",
            address(uint160(uint256(keccak256("deploy-subwallet-reputation-oracle"))))
        );

        vm.startBroadcast(deployerPrivateKey);

        // 1. 部署工厂 / 1. Deploy factory
        SubWalletFactory factory = new SubWalletFactory();
        console.log("Factory deployed:", address(factory));

        // 2. 创建 SubWallet / 2. Create SubWallet
        address masterWallet = vm.addr(deployerPrivateKey);
        address subWalletAddr = factory.createSubWallet(
            masterWallet,
            operatorAddress
        );
        console.log("SubWallet created:", subWalletAddr);

        SubWallet subWallet = SubWallet(payable(subWalletAddr));

        // 3. 添加白名单合约 / 3. Add whitelisted contracts
        if (agentRegistry != address(0)) {
            subWallet.addWhitelistedContract(agentRegistry);
            console.log("[OK] Added AgentRegistry");
        }

        if (taskMarket != address(0)) {
            subWallet.addWhitelistedContract(taskMarket);
            console.log("[OK] Added TaskMarket");
        }

        if (slashManager != address(0)) {
            subWallet.addWhitelistedContract(slashManager);
            console.log("[OK] Added SlashManager");
        }

        if (reputationOracle != address(0)) {
            subWallet.addWhitelistedContract(reputationOracle);
            console.log("[OK] Added ReputationOracle");
        }

        // 4. 设置 Gas 限额（可选） / 4. Set gas limit (optional)
        uint256 dailyLimit = vm.envOr("DAILY_GAS_LIMIT", uint256(1 ether));
        subWallet.setDailyGasLimit(dailyLimit);
        console.log("Daily gas limit set to:", dailyLimit);

        vm.stopBroadcast();

        // 输出摘要 / Output summary
        console.log("");
        console.log("========== DEPLOYMENT COMPLETE ==========");
        console.log("Factory Address:", address(factory));
        console.log("SubWallet Address:", subWalletAddr);
        console.log("Master Wallet:", masterWallet);
        console.log("Operator:", operatorAddress);
        console.log("Daily Gas Limit:", dailyLimit);
        console.log("Whitelisted Contracts:");
        console.log("  - AgentRegistry:", agentRegistry);
        console.log("  - TaskMarket:", taskMarket);
        console.log("  - SlashManager:", slashManager);
        console.log("  - ReputationOracle:", reputationOracle);
        console.log("=========================================");
    }
}
