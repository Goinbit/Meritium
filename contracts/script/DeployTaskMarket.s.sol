// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {console2} from "forge-std/console2.sol";
import {TaskMarket} from "../src/TaskMarket.sol";

/**
 * @title DeployTaskMarket
 * @dev TaskMarket 合约部署脚本 / TaskMarket contract deployment script
 *
 * 中文说明：
 * - 部署 TaskMarket 合约
 * - 配置初始化参数
 * - 保存部署地址
 *
 * English:
 * - Deploy TaskMarket contract
 * - Configure initialization parameters
 * - Save deployment addresses
 *
 * 使用方式 / Usage:
 * forge script script/DeployTaskMarket.s.sol --rpc-url <RPC_URL> --private-key <PRIVATE_KEY> --broadcast
 */
contract DeployTaskMarket is Script {
    // ==================== 部署变量 / Deployment Variables ====================

    /// @dev TaskMarket 合约实例 / TaskMarket contract instance
    TaskMarket public taskMarket;

    /// @dev 存储部署地址的文件 / File to store deployment addresses
    string public constant DEPLOYMENT_FILE = "deployments/TaskMarket.json";

    // ==================== 部署函数 / Deployment Functions ====================

    /**
     * @dev 主部署函数 / Main deployment function
     *
     * 中文说明：
     * - 读取环境配置
     * - 部署 TaskMarket 合约
     * - 初始化必要参数
     * - 保存部署信息
     *
     * English:
     * - Read environment configuration
     * - Deploy TaskMarket contract
     * - Initialize necessary parameters
     * - Save deployment information
     */
    function run() public {
        // ==================== 环境配置 / Environment Configuration ====================

        // 读取部署者的私钥 / Read deployer private key
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");

        // 读取 AgentRegistry 地址 / Read AgentRegistry address
        address agentRegistryAddr = vm.envAddress("AGENT_REGISTRY_ADDRESS");

        require(agentRegistryAddr != address(0), "AGENT_REGISTRY_ADDRESS not set in .env");

        // 开始广播交易 / Start broadcasting transactions
        vm.startBroadcast(deployerPrivateKey);

        // ==================== 部署合约 / Deploy Contract ====================

        console2.log("Deploying TaskMarket...");
        console2.log("AgentRegistry address:", agentRegistryAddr);

        taskMarket = new TaskMarket(agentRegistryAddr);

        console2.log("TaskMarket deployed at:", address(taskMarket));

        // ==================== 初始化参数 / Initialize Parameters ====================

        // 可选：设置授权验证者 / Optional: Set authorized verifier
        address verifierAddr = vm.envAddress("VERIFIER_ADDRESS");
        if (verifierAddr != address(0)) {
            taskMarket.setVerifier(verifierAddr);
            console2.log("Verifier set to:", verifierAddr);
        }

        // ==================== 暂停和恢复 / Pause & Unpause ====================

        // 注意：合约初始化时未暂停，如需暂停可在此添加
        // Note: Contract is not paused at initialization, add pause here if needed

        vm.stopBroadcast();

        // ==================== 保存部署信息 / Save Deployment Information ====================

        _saveDeploymentInfo(agentRegistryAddr, verifierAddr);

        console2.log("\n=== Deployment Summary ===");
        console2.log("TaskMarket:", address(taskMarket));
        console2.log("AgentRegistry:", agentRegistryAddr);
        if (verifierAddr != address(0)) {
            console2.log("Verifier:", verifierAddr);
        }
        console2.log("========================\n");
    }

    /**
     * @dev 保存部署信息到文件 / Save deployment information to file
     *
     * 中文说明：
     * - 将部署地址保存到 JSON 文件
     * - 包含时间戳和网络信息
     *
     * English:
     * - Save deployment addresses to JSON file
     * - Include timestamp and network information
     *
     * @param agentRegistryAddr AgentRegistry 合约地址 / AgentRegistry contract address
     * @param verifierAddr 验证者地址 / Verifier address
     */
    function _saveDeploymentInfo(address agentRegistryAddr, address verifierAddr) private {
        // 创建 JSON 内容 / Create JSON content
        string memory json = _getJsonContent(agentRegistryAddr, verifierAddr);

        // 获取部署目录 / Get deployment directory
        string memory deploymentsDir = "deployments";

        // 确保目录存在（需要手动创建）
        // Ensure directory exists (needs to be created manually)

        // 写入文件 / Write file
        vm.writeFile(DEPLOYMENT_FILE, json);

        console2.log("Deployment info saved to:", DEPLOYMENT_FILE);
    }

    /**
     * @dev 生成 JSON 内容 / Generate JSON content
     *
     * 中文说明：
     * - 格式化部署信息为 JSON
     *
     * English:
     * - Format deployment information as JSON
     *
     * @param agentRegistryAddr AgentRegistry 合约地址 / AgentRegistry contract address
     * @param verifierAddr 验证者地址 / Verifier address
     * @return string JSON 内容 / JSON content
     */
    function _getJsonContent(address agentRegistryAddr, address verifierAddr)
        private
        view
        returns (string memory)
    {
        return string(
            abi.encodePacked(
                "{\n"
                '  "taskMarket": "',
                _addressToString(address(taskMarket)),
                '",\n'
                '  "agentRegistry": "',
                _addressToString(agentRegistryAddr),
                '",\n'
                '  "verifier": "',
                _addressToString(verifierAddr),
                '",\n'
                '  "deployedAt": ',
                _uint256ToString(block.timestamp),
                ',\n'
                '  "chainId": ',
                _uint256ToString(block.chainid),
                ',\n'
                '  "blockNumber": ',
                _uint256ToString(block.number),
                '\n'
                "}\n"
            )
        );
    }

    /**
     * @dev 地址转字符串 / Convert address to string
     * @param addr 地址 / Address
     * @return string 字符串表示 / String representation
     */
    function _addressToString(address addr) private pure returns (string memory) {
        bytes memory data = abi.encodePacked(addr);
        bytes memory result = new bytes(42);

        result[0] = '0';
        result[1] = 'x';

        for (uint256 i = 0; i < 20; i++) {
            uint8 value = uint8(data[i]);
            uint8 hi = value / 16;
            uint8 lo = value % 16;

            result[2 + i * 2] = bytes1(_hexChar(hi));
            result[3 + i * 2] = bytes1(_hexChar(lo));
        }

        return string(result);
    }

    /**
     * @dev 整数转字符串 / Convert uint256 to string
     * @param value 整数值 / Integer value
     * @return string 字符串表示 / String representation
     */
    function _uint256ToString(uint256 value) private pure returns (string memory) {
        if (value == 0) {
            return "0";
        }

        uint256 temp = value;
        uint256 digits = 0;

        while (temp != 0) {
            digits++;
            temp /= 10;
        }

        bytes memory result = new bytes(digits);

        while (value != 0) {
            digits--;
            result[digits] = bytes1(uint8(48 + (value % 10)));
            value /= 10;
        }

        return string(result);
    }

    /**
     * @dev 十六进制字符转换 / Hex character conversion
     * @param value 值 (0-15) / Value (0-15)
     * @return bytes1 十六进制字符 / Hex character
     */
    function _hexChar(uint8 value) private pure returns (bytes1) {
        if (value < 10) {
            return bytes1(value + 48);
        } else {
            return bytes1(value + 87);
        }
    }
}

// ==================== 验证脚本 / Verification Script ====================

/**
 * @title VerifyTaskMarketDeployment
 * @dev 验证 TaskMarket 部署的辅助脚本 / Helper script to verify TaskMarket deployment
 *
 * 中文说明：
 * - 验证合约部署成功
 * - 检查合约初始状态
 * - 验证关键参数设置
 *
 * English:
 * - Verify contract deployment success
 * - Check contract initial state
 * - Verify critical parameters setup
 *
 * 使用方式 / Usage:
 * forge script script/DeployTaskMarket.s.sol:VerifyTaskMarketDeployment --rpc-url <RPC_URL>
 */
contract VerifyTaskMarketDeployment is Script {
    /**
     * @dev 运行验证 / Run verification
     *
     * @param taskMarketAddr TaskMarket 合约地址 / TaskMarket contract address
     * @param agentRegistryAddr AgentRegistry 合约地址 / AgentRegistry contract address
     */
    function verify(address taskMarketAddr, address agentRegistryAddr) public view {
        require(taskMarketAddr.code.length > 0, "TaskMarket not deployed");
        require(agentRegistryAddr.code.length > 0, "AgentRegistry not deployed");

        TaskMarket taskMarket = TaskMarket(payable(taskMarketAddr));

        console2.log("=== TaskMarket Verification ===");
        console2.log("TaskMarket address:", taskMarketAddr);
        console2.log("Code size:", taskMarketAddr.code.length, "bytes");

        // 验证常数 / Verify constants
        console2.log("\n=== Constants ===");
        console2.log("DATA_TASK_REWARD:", taskMarket.DATA_TASK_REWARD());
        console2.log("VERIFICATION_TASK_REWARD:", taskMarket.VERIFICATION_TASK_REWARD());
        console2.log("COORDINATION_TASK_REWARD:", taskMarket.COORDINATION_TASK_REWARD());

        // 验证初始状态 / Verify initial state
        console2.log("\n=== Initial State ===");
        console2.log("Open task count:", taskMarket.getOpenTaskCount());

        console2.log("\n=== Verification Complete ===\n");
    }
}
