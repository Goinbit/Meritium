// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/**
 * Meritium Upgradeable Proxy / Meritium 可升级代理合约
 * EIP-1967 标准的透明代理实现
 * Implements transparent proxy pattern following EIP-1967 standard
 */

/**
 * @title MeritiumProxy
 * @dev 可升级代理合约，支持功能升级和管理员保护
 * Upgradeable proxy contract supporting function upgrades and admin protection
 */
contract MeritiumProxy {
    /**
     * EIP-1967 标准的实现地址存储槽
     * EIP-1967 standard implementation address storage slot
     */
    bytes32 private constant IMPLEMENTATION_SLOT =
        0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc;

    /**
     * EIP-1967 标准的管理员地址存储槽
     * EIP-1967 standard admin address storage slot
     */
    bytes32 private constant ADMIN_SLOT =
        0xb53127684a568b3173ae13b9f8a6016e243e63b6e8ee1178d6a717850b5d6103;

    /**
     * 管理员变更事件 / Admin changed event
     */
    event AdminChanged(address indexed previousAdmin, address indexed newAdmin);

    /**
     * 实现升级事件 / Implementation upgraded event
     */
    event Upgraded(address indexed implementation);

    /**
     * 构造函数 / Constructor
     *
     * @param _implementation 初始实现合约地址 / Initial implementation contract address
     * @param _admin 管理员地址 / Admin address
     * @param _data 初始化数据，用于调用实现合约的初始化函数 / Initialization data
     */
    constructor(
        address _implementation,
        address _admin,
        bytes memory _data
    ) payable {
        require(
            _implementation != address(0),
            "MeritiumProxy: invalid implementation"
        );
        require(_admin != address(0), "MeritiumProxy: invalid admin");

        // 存储实现地址 / Store implementation address
        StorageSlot.getAddressSlot(IMPLEMENTATION_SLOT).value = _implementation;

        // 存储管理员地址 / Store admin address
        StorageSlot.getAddressSlot(ADMIN_SLOT).value = _admin;

        // 如果有初始化数据，调用实现合约 / If there's initialization data, call implementation
        //
        // BUGFIX (2026-11-04): 旧实现复用 `_delegate(_implementation)`，而
        // `_delegate` 用 `calldatasize()` 复制 calldata —— 运行期 fallback 场景
        // 这是消息本体，但在构造器里 calldata 是【构造参数】（impl/admin/_data
        // 的 ABI 编码），于是 delegatecall 的 payload 变成整段构造参数而非
        // `_data`，任何带初始化数据的部署必然 revert。MainnetDeploy.s.sol
        // 部署 MTCToken 代理时传 `initialize(address)` 正中此雷。
        // 现改为标准 OZ 模式：显式对 `_data` 做 delegatecall 并透传 revert 数据。
        if (_data.length > 0) {
            (bool ok, bytes memory returndata) = _implementation.delegatecall(_data);
            if (!ok) {
                if (returndata.length > 0) {
                    assembly {
                        revert(add(32, returndata), mload(returndata))
                    }
                }
                revert("MeritiumProxy: init failed");
            }
        }
    }

    /**
     * 后备函数：将所有调用委托给实现合约
     * Fallback function: delegate all calls to implementation
     */
    fallback() external payable {
        _fallback();
    }

    /**
     * 接收 Ether / Receive Ether
     */
    receive() external payable {
        _fallback();
    }

    /**
     * 内部方法：后备逻辑
     * Internal: Fallback logic
     */
    function _fallback() internal {
        // 检查是否是管理员调用管理函数 / Check if admin is calling admin functions
        if (msg.sender == StorageSlot.getAddressSlot(ADMIN_SLOT).value) {
            // 管理员可以调用升级和管理员变更函数 / Admin can call upgrade and admin change functions
            if (msg.sig == this.upgradeTo.selector) {
                _delegate(address(this));
                return;
            } else if (msg.sig == this.changeAdmin.selector) {
                _delegate(address(this));
                return;
            }
        }

        // 其他所有调用都委托给实现合约 / All other calls delegate to implementation
        address impl = StorageSlot.getAddressSlot(IMPLEMENTATION_SLOT).value;
        _delegate(impl);
    }

    /**
     * 内部方法：委托调用
     * Internal: Delegate call
     *
     * @param _implementation 要委托到的实现地址 / Implementation address to delegate to
     */
    function _delegate(address _implementation) internal {
        assembly {
            // 复制 calldata / Copy calldata
            calldatacopy(0, 0, calldatasize())

            // 执行委托调用 / Execute delegatecall
            let result := delegatecall(gas(), _implementation, 0, calldatasize(), 0, 0)

            // 复制返回数据 / Copy return data
            returndatacopy(0, 0, returndatasize())

            // 根据调用结果返回或回滚 / Return or revert based on call result
            switch result
            case 0 {
                revert(0, returndatasize())
            }
            default {
                return(0, returndatasize())
            }
        }
    }

    /**
     * 升级实现合约
     * Upgrade implementation contract
     * 仅管理员可调用 / Only admin can call
     *
     * @param _newImplementation 新实现合约地址 / New implementation address
     */
    function upgradeTo(address _newImplementation) external {
        require(
            msg.sender == StorageSlot.getAddressSlot(ADMIN_SLOT).value,
            "MeritiumProxy: only admin"
        );
        require(
            _newImplementation != address(0),
            "MeritiumProxy: invalid implementation"
        );

        address oldImpl = StorageSlot.getAddressSlot(IMPLEMENTATION_SLOT).value;
        require(oldImpl != _newImplementation, "MeritiumProxy: same implementation");

        // 检查新实现是否为合约 / Check if new implementation is a contract
        require(isContract(_newImplementation), "MeritiumProxy: implementation not a contract");

        // 更新实现地址 / Update implementation address
        StorageSlot.getAddressSlot(IMPLEMENTATION_SLOT).value = _newImplementation;

        emit Upgraded(_newImplementation);
    }

    /**
     * 变更管理员地址
     * Change admin address
     * 仅管理员可调用 / Only admin can call
     *
     * @param _newAdmin 新管理员地址 / New admin address
     */
    function changeAdmin(address _newAdmin) external {
        require(
            msg.sender == StorageSlot.getAddressSlot(ADMIN_SLOT).value,
            "MeritiumProxy: only admin"
        );
        require(_newAdmin != address(0), "MeritiumProxy: invalid admin");

        address oldAdmin = StorageSlot.getAddressSlot(ADMIN_SLOT).value;
        require(oldAdmin != _newAdmin, "MeritiumProxy: same admin");

        StorageSlot.getAddressSlot(ADMIN_SLOT).value = _newAdmin;

        emit AdminChanged(oldAdmin, _newAdmin);
    }

    /**
     * 获取当前实现地址
     * Get current implementation address
     *
     * @return 实现合约地址 / Implementation address
     */
    function implementation() external view returns (address) {
        return StorageSlot.getAddressSlot(IMPLEMENTATION_SLOT).value;
    }

    /**
     * 获取当前管理员地址
     * Get current admin address
     *
     * @return 管理员地址 / Admin address
     */
    function admin() external view returns (address) {
        return StorageSlot.getAddressSlot(ADMIN_SLOT).value;
    }

    /**
     * 内部方法：检查地址是否为合约
     * Internal: Check if address is a contract
     *
     * @param _addr 要检查的地址 / Address to check
     * @return 是否为合约 / Whether it's a contract
     */
    function isContract(address _addr) internal view returns (bool) {
        uint256 size;
        assembly {
            size := extcodesize(_addr)
        }
        return size > 0;
    }
}

/**
 * 存储槽库 / Storage Slot Library
 */
library StorageSlot {
    struct AddressSlot {
        address value;
    }

    /**
     * 获取指定槽位的地址存储 / Get address storage at slot
     *
     * @param slot 槽位 / Slot
     * @return r 地址存储 / Address storage
     */
    function getAddressSlot(bytes32 slot)
        internal
        pure
        returns (AddressSlot storage r)
    {
        assembly {
            r.slot := slot
        }
    }
}
