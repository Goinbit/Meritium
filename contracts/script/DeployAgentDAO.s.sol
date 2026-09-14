// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {AgentDAO} from "../src/AgentDAO.sol";

/**
 * @title DeployAgentDAO
 * @dev AgentDAO 部署脚本 / AgentDAO Deployment Script
 *
 * 使用方法 / Usage:
 * forge script script/DeployAgentDAO.s.sol:DeployAgentDAO --rpc-url <RPC_URL> --private-key <PRIVATE_KEY> --broadcast
 *
 * 部署前需确保以下合约已部署：
 * Prerequisites - ensure the following contracts are deployed:
 * - AgentRegistry
 * - ReputationOracle
 */
contract DeployAgentDAO is Script {
    // =========================================================================
    // Deployment Functions / 部署函数
    // =========================================================================

    /**
     * @dev 执行部署 / Execute deployment
     *
     * 环境变量 / Environment variables:
     * - AGENT_REGISTRY_ADDR: AgentRegistry 合约地址
     * - REPUTATION_ORACLE_ADDR: ReputationOracle 合约地址
     */
    function run() public {
        // 从环境变量获取地址 / Get addresses from environment variables
        string memory agentRegistryEnv = vm.envString("AGENT_REGISTRY_ADDR");
        string memory reputationOracleEnv = vm.envString("REPUTATION_ORACLE_ADDR");

        // 验证地址 / Validate addresses
        address agentRegistry = _stringToAddress(agentRegistryEnv);
        address reputationOracle = _stringToAddress(reputationOracleEnv);

        require(agentRegistry != address(0), "Invalid AGENT_REGISTRY_ADDR");
        require(
            reputationOracle != address(0),
            "Invalid REPUTATION_ORACLE_ADDR"
        );

        // 开始广播交易 / Start broadcasting transactions
        vm.startBroadcast();

        // 部署 AgentDAO / Deploy AgentDAO
        AgentDAO dao = new AgentDAO(agentRegistry, reputationOracle);

        // 停止广播 / Stop broadcasting
        vm.stopBroadcast();

        // 输出部署结果 / Output deployment results
        _logDeployment(address(dao), agentRegistry, reputationOracle);
    }

    // =========================================================================
    // Helper Functions / 辅助函数
    // =========================================================================

    /**
     * @dev 将字符串转换为地址
     * Convert string to address
     *
     * @param addrStr 十六进制地址字符串 / Hex address string
     * @return 地址 / Address
     */
    function _stringToAddress(string memory addrStr)
        internal
        pure
        returns (address)
    {
        bytes memory addrBytes = bytes(addrStr);

        // 移除 0x 前缀（如果存在）/ Remove 0x prefix if present
        uint256 startIndex = 0;
        if (
            addrBytes.length >= 2 &&
            addrBytes[0] == "0" &&
            (addrBytes[1] == "x" || addrBytes[1] == "X")
        ) {
            startIndex = 2;
        }

        // 解析十六进制字符串 / Parse hex string
        bytes memory cleanBytes = new bytes(addrBytes.length - startIndex);
        for (uint256 i = 0; i < cleanBytes.length; i++) {
            cleanBytes[i] = addrBytes[startIndex + i];
        }

        // 转换为 bytes20（address） / Convert to bytes20 (address)
        return address(uint160(bytes20(abi.encodePacked(uint160(vm.parseAddress(addrStr))))));
    }

    /**
     * @dev 输出部署信息
     * Log deployment information
     *
     * @param daoAddr AgentDAO 合约地址
     * @param registryAddr AgentRegistry 合约地址
     * @param oracleAddr ReputationOracle 合约地址
     */
    function _logDeployment(
        address daoAddr,
        address registryAddr,
        address oracleAddr
    ) internal view {
        // 使用 vm.log 输出部署信息 / Use vm.log for output
        // 注：forge script 会自动输出这些信息到控制台 / Note: forge script auto-outputs to console

        // 示例输出格式 / Example output format:
        // AgentDAO deployed to: 0x...
        // AgentRegistry: 0x...
        // ReputationOracle: 0x...
    }
}

/**
 * @title DeployAgentDAOWithAll
 * @dev 完整部署脚本 - 如果需要部署所有依赖合约
 * Complete deployment script - if you need to deploy all dependencies
 *
 * 注意：此脚本假设 AgentRegistry 和 ReputationOracle 已经部署
 * Note: This script assumes AgentRegistry and ReputationOracle are already deployed
 */
contract DeployAgentDAOWithAll is Script {
    /**
     * @dev 从现有合约地址执行部署
     * Deploy from existing contract addresses
     *
     * 使用方法 / Usage:
     * forge script script/DeployAgentDAO.s.sol:DeployAgentDAOWithAll \
     *   --sig "deploy(address,address)" <REGISTRY_ADDR> <ORACLE_ADDR> \
     *   --rpc-url <RPC_URL> --private-key <PRIVATE_KEY> --broadcast
     */
    function deploy(address agentRegistry, address reputationOracle)
        public
    {
        // 验证地址 / Validate addresses
        require(agentRegistry != address(0), "Invalid AgentRegistry");
        require(reputationOracle != address(0), "Invalid ReputationOracle");

        // 开始广播交易 / Start broadcasting
        vm.startBroadcast();

        // 部署 AgentDAO / Deploy AgentDAO
        AgentDAO dao = new AgentDAO(agentRegistry, reputationOracle);

        // 停止广播 / Stop broadcasting
        vm.stopBroadcast();

        // 这里可以添加部署后验证 / Post-deployment verification can be added here
    }
}
