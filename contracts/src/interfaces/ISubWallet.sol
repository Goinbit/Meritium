// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

/**
 * @title ISubWallet
 * @dev Sub-Wallet 智能合约账户接口
 * Sub-Wallet Smart Contract Account Interface
 *
 * Sub-Wallet 由 OpenClaw 持有，具有两项受限权限：
 * Sub-Wallet is held by OpenClaw with two restricted permissions:
 * 1. Gas 支付 (日限额 + 白名单合约) / Gas payment (daily limit + whitelisted contracts)
 * 2. MTC 转账 (仅能转至不可变的 Master Wallet) / MTC transfer (only to immutable Master Wallet)
 */
interface ISubWallet {
    /**
     * @dev Master Wallet 地址更新事件 / Master Wallet Updated Event
     */
    event MasterWalletSet(address indexed masterWallet);

    /**
     * @dev 向 Master Wallet 转账事件 / Transfer to Master Event
     */
    event TransferToMaster(
        address indexed masterWallet,
        uint256 amount,
        uint64 timestamp
    );

    /**
     * @dev Gas 日限额更新事件 / Gas Limit Updated Event
     */
    event GasLimitUpdated(uint256 newDailyLimit);

    /**
     * @dev 白名单合约添加事件 / Whitelisted Contract Added Event
     */
    event WhitelistedContractAdded(address indexed contractAddress);

    /**
     * @dev 白名单合约移除事件 / Whitelisted Contract Removed Event
     */
    event WhitelistedContractRemoved(address indexed contractAddress);

    /**
     * @dev 获取绑定的 Master Wallet
     * Get the bound Master Wallet address
     *
     * @return address Master Wallet 地址 / Master Wallet address
     */
    function getMasterWallet() external view returns (address);

    /**
     * @dev 向 Master Wallet 转账 MTC
     * 这是 Sub-Wallet 唯一对外转账函数，目标地址为不可变 Master Wallet
     * Transfer MTC to Master Wallet
     * This is the only external transfer function, destination is immutable
     *
     * @param amount 转账金额 / Amount to transfer
     */
    function transferToMaster(uint256 amount) external;

    /**
     * @dev 设置 Gas 日限额
     * Set daily gas spending limit
     *
     * @param dailyLimit 新的日限额 (wei) / New daily limit in wei
     */
    function setDailyGasLimit(uint256 dailyLimit) external;

    /**
     * @dev 获取当前 Gas 日限额
     * Get current daily gas spending limit
     *
     * @return uint256 日限额 / Daily limit in wei
     */
    function getDailyGasLimit() external view returns (uint256);

    /**
     * @dev 获取今日已支付的 Gas 费用
     * Get today's gas spending so far
     *
     * @return uint256 已支付金额 / Spent amount in wei
     */
    function getTodayGasSpent() external view returns (uint256);

    /**
     * @dev 添加白名单合约
     * 仅限该 Sub-Wallet 的所有者或授权管理员调用
     * Add a whitelisted contract for gas payments
     *
     * @param contractAddress 合约地址 / Contract address
     */
    function addWhitelistedContract(address contractAddress) external;

    /**
     * @dev 移除白名单合约
     * Remove a whitelisted contract
     *
     * @param contractAddress 合约地址 / Contract address
     */
    function removeWhitelistedContract(address contractAddress) external;

    /**
     * @dev 检查合约是否在白名单中
     * Check if a contract is whitelisted
     *
     * @param contractAddress 合约地址 / Contract address
     * @return bool 是否在白名单 / Is whitelisted
     */
    function isWhitelistedContract(address contractAddress)
        external
        view
        returns (bool);

    /**
     * @dev 获取所有白名单合约
     * Get all whitelisted contracts
     *
     * @return address[] 白名单合约数组 / Array of whitelisted contracts
     */
    function getWhitelistedContracts()
        external
        view
        returns (address[] memory);
}
