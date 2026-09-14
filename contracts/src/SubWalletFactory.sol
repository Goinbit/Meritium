// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import {SubWallet} from "./SubWallet.sol";

/**
 * @title SubWalletFactory
 * @dev Sub-Wallet 工厂合约，用于批量创建 Sub-Wallet 实例
 * SubWallet factory contract for creating multiple SubWallet instances
 *
 * Features / 特性:
 * - 创建 SubWallet 实例 / Create SubWallet instances
 * - 使用 CREATE2 确定性地址 / CREATE2 deterministic addresses
 * - 查询 Master Wallet 对应的 Sub-Wallet / Query SubWallet by Master Wallet
 * - 记录所有已创建的 SubWallet / Track all created SubWallets
 */
contract SubWalletFactory {
    // =========================================================================
    // Events / 事件
    // =========================================================================

    /**
     * @dev SubWallet 创建事件 / SubWallet created event
     */
    event SubWalletCreated(
        address indexed masterWallet,
        address indexed operator,
        address indexed subWallet,
        uint256 timestamp
    );

    // =========================================================================
    // State Variables / 状态变量
    // =========================================================================

    /// @notice Master Wallet => SubWallet 映射 / Mapping of master wallet to sub-wallet
    mapping(address => address) public masterToSubWallet;

    /// @notice 所有已创建的 SubWallet 列表 / Array of all created SubWallets
    address[] public allSubWallets;

    // =========================================================================
    // Constructor / 构造函数
    // =========================================================================

    /**
     * @dev 工厂合约构造函数
     * Factory contract constructor
     */
    constructor() {}

    // =========================================================================
    // Core Functions / 核心函数
    // =========================================================================

    /**
     * @dev 创建新的 SubWallet 实例
     * Create a new SubWallet instance
     *
     * 使用 CREATE2 来生成确定性地址，调用者可以预测 SubWallet 地址
     * Uses CREATE2 for deterministic address, caller can predict SubWallet address
     *
     * @param masterWallet Master Wallet 地址 / Master wallet address
     * @param operator Operator 地址（OpenClaw Agent） / Operator address
     * @return subWalletAddress 新创建的 SubWallet 地址 / Address of new SubWallet
     *
     * Requirements / 要求:
     * - masterWallet 不能为零地址 / Cannot be zero address
     * - operator 不能为零地址 / Cannot be zero address
     * - masterWallet 不能已有对应的 SubWallet / Cannot already have a SubWallet
     *
     * Emits / 触发事件:
     * - SubWalletCreated
     */
    function createSubWallet(
        address masterWallet,
        address operator
    )
        external
        returns (address subWalletAddress)
    {
        require(masterWallet != address(0), "SubWalletFactory: masterWallet cannot be zero");
        require(operator != address(0), "SubWalletFactory: operator cannot be zero");
        require(
            masterToSubWallet[masterWallet] == address(0),
            "SubWalletFactory: SubWallet already exists for this master"
        );

        // 使用 CREATE2 确保地址确定性 / Use CREATE2 for deterministic address
        // salt = keccak256(abi.encode(masterWallet, operator))
        bytes32 salt = keccak256(abi.encode(masterWallet, operator));

        subWalletAddress = address(
            new SubWallet{salt: salt}(masterWallet, operator)
        );

        // 记录映射 / Record mapping
        masterToSubWallet[masterWallet] = subWalletAddress;
        allSubWallets.push(subWalletAddress);

        emit SubWalletCreated(
            masterWallet,
            operator,
            subWalletAddress,
            block.timestamp
        );
    }

    /**
     * @dev 计算 SubWallet 的地址（CREATE2）
     * Calculate SubWallet address without actually creating it
     *
     * 这允许调用者预测 SubWallet 的地址，然后提前向其转账
     * This allows callers to predict the SubWallet address before creation
     *
     * @param masterWallet Master Wallet 地址 / Master wallet address
     * @param operator Operator 地址 / Operator address
     * @return 预测的 SubWallet 地址 / Predicted SubWallet address
     */
    function predictSubWalletAddress(
        address masterWallet,
        address operator
    )
        external
        view
        returns (address)
    {
        bytes32 salt = keccak256(abi.encode(masterWallet, operator));

        bytes memory bytecode = abi.encodePacked(
            type(SubWallet).creationCode,
            abi.encode(masterWallet, operator)
        );

        bytes32 bytecodeHash = keccak256(bytecode);

        bytes32 hash = keccak256(
            abi.encodePacked(
                bytes1(0xff),
                address(this),
                salt,
                bytecodeHash
            )
        );

        return address(uint160(uint256(hash)));
    }

    // =========================================================================
    // Query Functions / 查询函数
    // =========================================================================

    /**
     * @dev 根据 Master Wallet 查询对应的 SubWallet
     * Get SubWallet address by Master Wallet address
     *
     * @param masterWallet Master Wallet 地址 / Master wallet address
     * @return SubWallet 地址，如果不存在则返回零地址
     *         SubWallet address, or zero address if not found
     */
    function getSubWallet(address masterWallet)
        external
        view
        returns (address)
    {
        return masterToSubWallet[masterWallet];
    }

    /**
     * @dev 获取所有已创建的 SubWallet 数量
     * Get total count of created SubWallets
     *
     * @return uint256 SubWallet 数量 / Count of SubWallets
     */
    function getSubWalletCount()
        external
        view
        returns (uint256)
    {
        return allSubWallets.length;
    }

    /**
     * @dev 获取指定索引的 SubWallet 地址
     * Get SubWallet address by index
     *
     * @param index 索引 / Index
     * @return SubWallet 地址 / SubWallet address
     *
     * Requirements / 要求:
     * - index < getSubWalletCount() / Index must be valid
     */
    function getSubWalletByIndex(uint256 index)
        external
        view
        returns (address)
    {
        require(index < allSubWallets.length, "SubWalletFactory: index out of bounds");
        return allSubWallets[index];
    }

    /**
     * @dev 获取所有已创建的 SubWallet 列表
     * Get all created SubWallets
     *
     * @return address[] 所有 SubWallet 地址的数组 / Array of all SubWallet addresses
     *
     * Warning / 警告:
     * 如果创建了大量 SubWallet，此函数返回的数据可能很大
     * If many SubWallets have been created, returned data may be large
     */
    function getAllSubWallets()
        external
        view
        returns (address[] memory)
    {
        return allSubWallets;
    }

    /**
     * @dev 检查 Master Wallet 是否已有 SubWallet
     * Check if Master Wallet already has a SubWallet
     *
     * @param masterWallet Master Wallet 地址 / Master wallet address
     * @return bool 是否已有 SubWallet / Has SubWallet
     */
    function hasSubWallet(address masterWallet)
        external
        view
        returns (bool)
    {
        return masterToSubWallet[masterWallet] != address(0);
    }
}
