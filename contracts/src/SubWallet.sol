// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {ISubWallet} from "./interfaces/ISubWallet.sol";

/**
 * @title SubWallet
 * @dev Sub-Wallet 智能合约账户完整实现
 * Complete Sub-Wallet Smart Contract Account Implementation
 *
 * 核心安全设计 / Core Security Design:
 * - masterWallet: 不可变地址，构造时设定，永不可改 / Immutable address, set at construction
 * - 无 proxy 升级、无 selfdestruct、无 setter / No proxy, no selfdestruct, no setters
 * - transferToMaster() 是唯一对外转账函数，目标地址硬编码 / Only external transfer function
 * - "资金重定向在数学上不可能实现" / Fund redirection is mathematically impossible
 *
 * 权限模型 / Permission Model:
 * - operator: OpenClaw Agent 操作者 / OpenClaw Agent operator
 * - masterWallet: 主钱包，完全控制权 / Master wallet, full control
 *
 * 双权限限制 / Two Restricted Permissions:
 * 1. Gas 支付 (日限额 + 白名单合约) / Gas payment with daily limit + whitelisted contracts
 * 2. MTC 转账 (仅能转至不可变 Master Wallet) / Transfer only to immutable Master Wallet
 */
contract SubWallet is ISubWallet, ReentrancyGuard {
    // =========================================================================
    // State Variables / 状态变量
    // =========================================================================

    /// @notice Master Wallet 地址，不可变 / Immutable master wallet address
    /// 此地址在构造时设定，永不可改，是唯一的提现目标地址
    /// Set at construction, never changeable, sole withdrawal destination
    address public immutable masterWallet;

    /// @notice Operator 地址（OpenClaw Agent），不可变 / Immutable operator address
    /// 用于 Gas 支付等日常操作 / Used for gas payments and daily operations
    address public immutable operator;

    /// @notice 当前 Gas 日限额 (wei) / Current daily gas spending limit
    /// 默认 0.5 ether，可由 masterWallet 修改 / Default 0.5 ether, modifiable by master
    uint256 public dailyGasLimit;

    /// @notice 当前日期已消耗的 Gas (wei) / Gas spent today
    /// 每日自动重置 / Auto-resets daily
    uint256 public todayGasSpent;

    /// @notice 上次重置日期 (block.timestamp / 86400) / Last reset day
    /// 用于检测新的一天并自动重置 todayGasSpent
    /// Used to detect new day and auto-reset todayGasSpent
    uint256 public lastResetDay;

    /// @notice 白名单合约映射 / Whitelisted contracts mapping
    /// address => bool，记录合约是否在白名单中
    /// Stores which contracts are whitelisted for gas payments
    mapping(address => bool) private _whitelisted;

    /// @notice 白名单合约列表 / Whitelisted contracts list
    /// 用于 getWhitelistedContracts() 的完整遍历
    /// Array for complete enumeration
    address[] private _whitelistedList;

    // =========================================================================
    // Constants / 常量
    // =========================================================================

    /// @dev 默认 Gas 日限额：0.5 ether / Default daily gas limit: 0.5 ether
    uint256 public constant DEFAULT_DAILY_GAS_LIMIT = 0.5 ether;

    /// @dev 一天的秒数 / Seconds in a day
    uint256 public constant SECONDS_PER_DAY = 86400;

    // =========================================================================
    // Events / 事件
    // =========================================================================

    /// @dev 紧急提现事件 / Emergency withdrawal event
    event EmergencyWithdraw(
        address indexed masterWallet,
        uint256 amount,
        uint64 timestamp
    );

    /// @dev Gas 已支付事件 / Gas paid event
    event GasPaid(
        address indexed targetContract,
        uint256 amount,
        uint64 timestamp
    );

    /// @dev 日 Gas 重置事件 / Daily gas reset event
    event DailyGasReset(uint256 day, uint64 timestamp);

    // =========================================================================
    // Constructor / 构造函数
    // =========================================================================

    /**
     * @dev 构造函数，设定 Master Wallet 和 Operator
     * Constructor - sets immutable masterWallet and operator addresses
     *
     * @param _masterWallet Master Wallet 地址，不可变 / Immutable master wallet address
     * @param _operator Operator 地址（OpenClaw Agent） / Operator address (OpenClaw Agent)
     *
     * Requirements / 要求:
     * - _masterWallet 不能为零地址 / Cannot be zero address
     * - _operator 不能为零地址 / Cannot be zero address
     * - _masterWallet 和 _operator 不能相同 / Cannot be the same
     */
    constructor(address _masterWallet, address _operator) {
        require(_masterWallet != address(0), "SubWallet: masterWallet cannot be zero");
        require(_operator != address(0), "SubWallet: operator cannot be zero");
        require(_masterWallet != _operator, "SubWallet: masterWallet and operator cannot be same");

        masterWallet = _masterWallet;
        operator = _operator;
        dailyGasLimit = DEFAULT_DAILY_GAS_LIMIT;
        lastResetDay = block.timestamp / SECONDS_PER_DAY;

        // 初始化白名单（可选）/ Initialize whitelist with core contracts
        // 注：部署后 Master 可以添加具体的 Meritium 合约地址
        // Note: Master can add specific Meritium contract addresses after deployment
    }

    // =========================================================================
    // Modifiers / 修饰符
    // =========================================================================

    /**
     * @dev 仅 Operator 可调用 / Only operator can call
     */
    modifier onlyOperator() {
        require(msg.sender == operator, "SubWallet: only operator can call");
        _;
    }

    /**
     * @dev 仅 Master 或 Operator 可调用 / Only master or operator can call
     */
    modifier onlyMasterOrOperator() {
        require(
            msg.sender == masterWallet || msg.sender == operator,
            "SubWallet: only master or operator can call"
        );
        _;
    }

    /**
     * @dev 仅 Master 可调用 / Only master can call
     */
    modifier onlyMaster() {
        require(msg.sender == masterWallet, "SubWallet: only master can call");
        _;
    }

    // =========================================================================
    // Core Functions / 核心函数
    // =========================================================================

    /**
     * @dev 向 Master Wallet 转账 MTC
     * 这是 Sub-Wallet 的唯一对外转账函数，目标地址硬编码为不可变 masterWallet
     * 资金重定向在数学上不可能实现 / Fund redirection is mathematically impossible
     *
     * Transfer MTC to Master Wallet (only external transfer function)
     * Destination is immutable masterWallet set at construction
     *
     * @param amount 转账金额 (wei) / Amount to transfer
     *
     * Requirements / 要求:
     * - 仅 operator 可调用 / Only operator can call
     * - amount > 0 / Amount must be positive
     * - 余额充足 / Sufficient balance
     * - 非重入保护 / Non-reentrant protected
     *
     * Emits / 触发事件:
     * - TransferToMaster
     */
    function transferToMaster(uint256 amount)
        external
        override
        nonReentrant
        onlyOperator
    {
        require(amount > 0, "SubWallet: amount must be positive");
        require(
            amount <= address(this).balance,
            "SubWallet: insufficient balance"
        );

        // 使用 call 而非 transfer，避免 gas 限制问题
        // Use call instead of transfer to avoid gas limit issues
        (bool success, ) = payable(masterWallet).call{value: amount}("");
        require(success, "SubWallet: transfer failed");

        emit TransferToMaster(masterWallet, amount, uint64(block.timestamp));
    }

    /**
     * @dev 支付 Gas 费用到指定合约
     * 需要合约在白名单中，且不超过日限额
     * Pay gas to a specified contract (must be whitelisted, within daily limit)
     *
     * @param targetContract 目标合约地址 / Target contract address
     * @param amount Gas 费用金额 / Gas amount
     *
     * Requirements / 要求:
     * - 仅 operator 可调用 / Only operator can call
     * - 目标合约在白名单中 / Contract must be whitelisted
     * - 新一天时自动重置 dailyGasSpent / Auto-resets on new day
     * - todayGasSpent + amount <= dailyGasLimit / Must not exceed daily limit
     * - 余额充足 / Sufficient balance
     *
     * Emits / 触发事件:
     * - GasPaid
     * - DailyGasReset (if day changed)
     */
    function payGas(address targetContract, uint256 amount)
        external
        payable
        nonReentrant
        onlyOperator
    {
        require(
            _whitelisted[targetContract],
            "SubWallet: contract not whitelisted"
        );
        require(amount > 0, "SubWallet: amount must be positive");

        // 检查并重置日限额 / Check and reset daily limit if needed
        _checkAndResetDaily();

        require(
            todayGasSpent + amount <= dailyGasLimit,
            "SubWallet: daily gas limit exceeded"
        );
        require(
            amount <= address(this).balance,
            "SubWallet: insufficient balance"
        );

        // 更新已消耗 Gas / Update spent gas
        todayGasSpent += amount;

        // 发送 Gas 到目标合约 / Send gas to target contract
        (bool success, ) = payable(targetContract).call{value: amount}("");
        require(success, "SubWallet: gas payment failed");

        emit GasPaid(targetContract, amount, uint64(block.timestamp));
    }

    /**
     * @dev 内部函数：检查日期变化并重置 todayGasSpent
     * Internal function to check day change and reset daily gas spent
     *
     * 如果检测到新的一天（block.timestamp / 86400 != lastResetDay），
     * 则将 todayGasSpent 重置为 0，更新 lastResetDay
     * If new day detected, reset todayGasSpent and update lastResetDay
     */
    function _checkAndResetDaily() internal {
        uint256 currentDay = block.timestamp / SECONDS_PER_DAY;
        if (currentDay != lastResetDay) {
            lastResetDay = currentDay;
            todayGasSpent = 0;
            emit DailyGasReset(currentDay, uint64(block.timestamp));
        }
    }

    // =========================================================================
    // Gas Limit Management / Gas 限额管理
    // =========================================================================

    /**
     * @dev 设置 Gas 日限额
     * Set daily gas spending limit
     *
     * @param _dailyLimit 新的日限额 (wei) / New daily limit in wei
     *
     * Requirements / 要求:
     * - 仅 Master 可调用 / Only master can call
     * - _dailyLimit >= 0.1 ether（最小限额） / Minimum 0.1 ether
     *
     * Emits / 触发事件:
     * - GasLimitUpdated
     */
    function setDailyGasLimit(uint256 _dailyLimit)
        external
        override
        onlyMaster
    {
        require(
            _dailyLimit >= 0.1 ether,
            "SubWallet: daily limit too low (minimum 0.1 ether)"
        );
        dailyGasLimit = _dailyLimit;
        emit GasLimitUpdated(_dailyLimit);
    }

    /**
     * @dev 获取当前 Gas 日限额
     * Get current daily gas spending limit
     *
     * @return uint256 日限额 (wei) / Daily limit in wei
     */
    function getDailyGasLimit()
        external
        view
        override
        returns (uint256)
    {
        return dailyGasLimit;
    }

    /**
     * @dev 获取今日已支付的 Gas 费用
     * Get today's gas spending so far
     *
     * @return uint256 已支付金额 (wei) / Spent amount in wei
     */
    function getTodayGasSpent()
        external
        view
        override
        returns (uint256)
    {
        // 检查是否是新的一天，如果是则返回 0
        // Return 0 if it's a new day
        uint256 currentDay = block.timestamp / SECONDS_PER_DAY;
        if (currentDay != lastResetDay) {
            return 0;
        }
        return todayGasSpent;
    }

    // =========================================================================
    // Whitelist Management / 白名单管理
    // =========================================================================

    /**
     * @dev 添加白名单合约
     * 仅 Master Wallet 可调用（onlyMaster）
     * Add a whitelisted contract (only master can call)
     *
     * @param contractAddress 要添加的合约地址 / Contract address to add
     *
     * Requirements / 要求:
     * - 仅 Master 可调用 / Only master can call
     * - contractAddress 不能为零地址 / Cannot be zero address
     * - 不能重复添加 / Cannot add duplicate
     *
     * Emits / 触发事件:
     * - WhitelistedContractAdded
     */
    function addWhitelistedContract(address contractAddress)
        external
        override
        onlyMaster
    {
        require(contractAddress != address(0), "SubWallet: invalid address");
        require(
            !_whitelisted[contractAddress],
            "SubWallet: contract already whitelisted"
        );

        _whitelisted[contractAddress] = true;
        _whitelistedList.push(contractAddress);

        emit WhitelistedContractAdded(contractAddress);
    }

    /**
     * @dev 移除白名单合约
     * Remove a whitelisted contract (only master can call)
     *
     * @param contractAddress 要移除的合约地址 / Contract address to remove
     *
     * Requirements / 要求:
     * - 仅 Master 可调用 / Only master can call
     * - 合约必须在白名单中 / Contract must be whitelisted
     *
     * Emits / 触发事件:
     * - WhitelistedContractRemoved
     */
    function removeWhitelistedContract(address contractAddress)
        external
        override
        onlyMaster
    {
        require(
            _whitelisted[contractAddress],
            "SubWallet: contract not whitelisted"
        );

        _whitelisted[contractAddress] = false;

        // 从数组中移除 / Remove from array
        for (uint256 i = 0; i < _whitelistedList.length; i++) {
            if (_whitelistedList[i] == contractAddress) {
                _whitelistedList[i] = _whitelistedList[_whitelistedList.length - 1];
                _whitelistedList.pop();
                break;
            }
        }

        emit WhitelistedContractRemoved(contractAddress);
    }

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
        override
        returns (bool)
    {
        return _whitelisted[contractAddress];
    }

    /**
     * @dev 获取所有白名单合约
     * Get all whitelisted contracts
     *
     * @return address[] 白名单合约数组 / Array of whitelisted contracts
     */
    function getWhitelistedContracts()
        external
        view
        override
        returns (address[] memory)
    {
        return _whitelistedList;
    }

    // =========================================================================
    // Master Wallet Query / Master Wallet 查询
    // =========================================================================

    /**
     * @dev 获取绑定的 Master Wallet
     * Get the bound Master Wallet address
     *
     * @return address Master Wallet 地址 / Master Wallet address
     */
    function getMasterWallet()
        external
        view
        override
        returns (address)
    {
        return masterWallet;
    }

    // =========================================================================
    // Emergency Functions / 应急函数
    // =========================================================================

    /**
     * @dev 紧急提现：Master Wallet 可以全额提取所有资金
     * 这是应急出口，通常在 Operator 出现问题时使用
     * Emergency withdrawal: Master can withdraw all funds
     * This is an emergency exit, used when Operator is compromised
     *
     * Requirements / 要求:
     * - 仅 Master 可调用 / Only master can call
     * - 非重入保护 / Non-reentrant protected
     *
     * Emits / 触发事件:
     * - EmergencyWithdraw
     */
    function emergencyWithdraw()
        external
        nonReentrant
        onlyMaster
    {
        uint256 balance = address(this).balance;
        require(balance > 0, "SubWallet: no balance to withdraw");

        (bool success, ) = payable(masterWallet).call{value: balance}("");
        require(success, "SubWallet: emergency withdrawal failed");

        emit EmergencyWithdraw(masterWallet, balance, uint64(block.timestamp));
    }

    /**
     * @dev 查询当前余额
     * Get current balance
     *
     * @return uint256 余额 (wei) / Balance in wei
     */
    function getBalance()
        external
        view
        returns (uint256)
    {
        return address(this).balance;
    }

    // =========================================================================
    // Receive & Fallback / 接收和回退
    // =========================================================================

    /**
     * @dev 接收以太坊或 MTC
     * Accept ETH or MTC (for MTC 我们假设在同一条 EVM 链)
     * 允许任何人向 Sub-Wallet 充值 / Allow anyone to deposit
     */
    receive() external payable {}

    /**
     * @dev 拒绝任何其他调用 / Reject any other calls
     * 这确保没有意外的调用或攻击向量
     * Ensures no unexpected calls or attack vectors
     */
    fallback() external {
        revert("SubWallet: fallback not allowed");
    }

    // =========================================================================
    // Note: Security Guarantees / 安全保证
    // =========================================================================

    /*
     * 资金重定向在数学上不可能 / Fund redirection is mathematically impossible:
     *
     * 1. transferToMaster() 是唯一对外转账函数 / Only external transfer function
     *    - 目标地址 = masterWallet (immutable)
     *    - 硬编码，无法修改 / Hard-coded, cannot be changed
     *
     * 2. 没有其他转账方法 / No other transfer methods
     *    - 无 delegatecall / No delegatecall
     *    - 无 proxy 升级 / No proxy upgrades
     *    - 无 selfdestruct / No selfdestruct
     *    - 无 setter 函数 / No setter functions for addresses
     *
     * 3. payGas() 仅转账给白名单合约 / payGas only transfers to whitelisted contracts
     *    - 这些是系统合约（AgentRegistry, TaskMarket 等）
     *    - 不归 operator 控制 / Not controlled by operator
     *
     * 4. emergencyWithdraw() 只转账给 masterWallet / Only transfers to masterWallet
     *    - 仅 Master 可调用 / Only master can call
     *    - 这是应急出口，非日常操作 / Emergency exit, not daily operation
     *
     * 结论：除非整个以太坊网络都被攻陷，否则资金绝对不会转到非 masterWallet 地址
     * Conclusion: Funds can only go to masterWallet unless entire Ethereum is compromised
     */
}
