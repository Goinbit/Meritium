// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/**
 * Meritium ProxyAdmin / Meritium 代理管理合约
 * 管理所有可升级合约的升级和管理员变更
 * Manages upgrades and admin changes for all upgradeable contracts
 */

/**
 * @title ProxyAdmin
 * @dev ProxyAdmin 合约，用于管理透明代理的升级和管理
 * ProxyAdmin contract for managing transparent proxy upgrades and administration
 */
contract ProxyAdmin {
    /**
     * 所有者地址，通常是 DAO 多签或时间锁合约
     * Owner address, typically DAO multi-sig or timelock contract
     */
    address public owner;

    /**
     * 升级历史记录 / Upgrade history
     */
    struct UpgradeRecord {
        address proxy;
        address oldImplementation;
        address newImplementation;
        uint256 timestamp;
        string reason;
    }

    /**
     * 升级历史列表 / Upgrade history list
     */
    UpgradeRecord[] public upgradeHistory;

    /**
     * 所有者变更事件 / Owner changed event
     */
    event OwnerChanged(address indexed previousOwner, address indexed newOwner);

    /**
     * 升级执行事件 / Upgrade executed event
     */
    event UpgradeExecuted(
        address indexed proxy,
        address indexed oldImplementation,
        address indexed newImplementation,
        string reason
    );

    /**
     * 升级回滚事件 / Upgrade rolled back event
     */
    event UpgradeRolledBack(
        address indexed proxy,
        address indexed implementation,
        string reason
    );

    /**
     * 构造函数 / Constructor
     *
     * @param _owner 初始所有者地址 / Initial owner address
     */
    constructor(address _owner) {
        require(_owner != address(0), "ProxyAdmin: invalid owner");
        owner = _owner;
    }

    /**
     * 修饰符：仅所有者可调用 / Modifier: only owner can call
     */
    modifier onlyOwner() {
        require(msg.sender == owner, "ProxyAdmin: only owner");
        _;
    }

    /**
     * 变更所有者 / Change owner
     *
     * @param _newOwner 新所有者地址 / New owner address
     */
    function changeOwner(address _newOwner) external onlyOwner {
        require(_newOwner != address(0), "ProxyAdmin: invalid owner");
        address previousOwner = owner;
        owner = _newOwner;
        emit OwnerChanged(previousOwner, _newOwner);
    }

    /**
     * 升级代理的实现合约
     * Upgrade proxy implementation
     *
     * @param _proxy 代理合约地址 / Proxy address
     * @param _newImplementation 新实现合约地址 / New implementation address
     * @param _reason 升级原因 / Upgrade reason
     */
    function upgradeProxy(
        address _proxy,
        address _newImplementation,
        string calldata _reason
    ) external onlyOwner {
        require(_proxy != address(0), "ProxyAdmin: invalid proxy");
        require(_newImplementation != address(0), "ProxyAdmin: invalid implementation");
        require(bytes(_reason).length > 0, "ProxyAdmin: reason required");

        // 获取当前实现 / Get current implementation
        address oldImplementation = IMeritiumProxy(_proxy).implementation();

        // 调用代理的升级函数 / Call proxy's upgrade function
        IMeritiumProxy(_proxy).upgradeTo(_newImplementation);

        // 记录升级历史 / Record upgrade history
        upgradeHistory.push(
            UpgradeRecord({
                proxy: _proxy,
                oldImplementation: oldImplementation,
                newImplementation: _newImplementation,
                timestamp: block.timestamp,
                reason: _reason
            })
        );

        emit UpgradeExecuted(_proxy, oldImplementation, _newImplementation, _reason);
    }

    /**
     * 升级代理的实现合约并初始化
     * Upgrade proxy implementation and initialize
     *
     * @param _proxy 代理合约地址 / Proxy address
     * @param _newImplementation 新实现合约地址 / New implementation address
     * @param _initData 初始化数据 / Initialization data
     * @param _reason 升级原因 / Upgrade reason
     */
    function upgradeProxyAndCall(
        address _proxy,
        address _newImplementation,
        bytes calldata _initData,
        string calldata _reason
    ) external onlyOwner {
        require(_proxy != address(0), "ProxyAdmin: invalid proxy");
        require(_newImplementation != address(0), "ProxyAdmin: invalid implementation");
        require(bytes(_reason).length > 0, "ProxyAdmin: reason required");

        // 获取当前实现 / Get current implementation
        address oldImplementation = IMeritiumProxy(_proxy).implementation();

        // 升级代理 / Upgrade proxy
        IMeritiumProxy(_proxy).upgradeTo(_newImplementation);

        // 执行初始化调用 / Execute initialization call
        if (_initData.length > 0) {
            (bool success, bytes memory returndata) = _proxy.call(_initData);
            if (!success) {
                if (returndata.length > 0) {
                    assembly {
                        let returndata_size := mload(returndata)
                        revert(add(32, returndata), returndata_size)
                    }
                } else {
                    revert("ProxyAdmin: initialization failed");
                }
            }
        }

        // 记录升级历史 / Record upgrade history
        upgradeHistory.push(
            UpgradeRecord({
                proxy: _proxy,
                oldImplementation: oldImplementation,
                newImplementation: _newImplementation,
                timestamp: block.timestamp,
                reason: _reason
            })
        );

        emit UpgradeExecuted(_proxy, oldImplementation, _newImplementation, _reason);
    }

    /**
     * 变更代理的管理员
     * Change proxy's admin
     *
     * @param _proxy 代理合约地址 / Proxy address
     * @param _newAdmin 新管理员地址 / New admin address
     */
    function changeProxyAdmin(address _proxy, address _newAdmin) external onlyOwner {
        require(_proxy != address(0), "ProxyAdmin: invalid proxy");
        require(_newAdmin != address(0), "ProxyAdmin: invalid admin");

        IMeritiumProxy(_proxy).changeAdmin(_newAdmin);
    }

    /**
     * 获取代理的当前实现地址
     * Get proxy's current implementation
     *
     * @param _proxy 代理合约地址 / Proxy address
     * @return 实现合约地址 / Implementation address
     */
    function getProxyImplementation(address _proxy) external view returns (address) {
        return IMeritiumProxy(_proxy).implementation();
    }

    /**
     * 获取代理的当前管理员地址
     * Get proxy's current admin
     *
     * @param _proxy 代理合约地址 / Proxy address
     * @return 管理员地址 / Admin address
     */
    function getProxyAdmin(address _proxy) external view returns (address) {
        return IMeritiumProxy(_proxy).admin();
    }

    /**
     * 获取升级历史数量
     * Get number of upgrade records
     *
     * @return 升级记录数 / Number of upgrade records
     */
    function getUpgradeHistoryCount() external view returns (uint256) {
        return upgradeHistory.length;
    }

    /**
     * 获取特定的升级记录
     * Get specific upgrade record
     *
     * @param _index 记录索引 / Record index
     * @return 升级记录 / Upgrade record
     */
    function getUpgradeHistory(uint256 _index)
        external
        view
        returns (UpgradeRecord memory)
    {
        require(_index < upgradeHistory.length, "ProxyAdmin: index out of bounds");
        return upgradeHistory[_index];
    }

    /**
     * 获取特定代理的升级历史
     * Get upgrade history for a specific proxy
     *
     * @param _proxy 代理地址 / Proxy address
     * @return 该代理的所有升级记录 / All upgrade records for the proxy
     */
    function getProxyUpgradeHistory(address _proxy)
        external
        view
        returns (UpgradeRecord[] memory)
    {
        uint256 count = 0;

        // 先统计符合条件的记录数 / First count matching records
        for (uint256 i = 0; i < upgradeHistory.length; i++) {
            if (upgradeHistory[i].proxy == _proxy) {
                count++;
            }
        }

        // 创建结果数组 / Create result array
        UpgradeRecord[] memory result = new UpgradeRecord[](count);
        uint256 resultIndex = 0;

        // 填充结果数组 / Fill result array
        for (uint256 i = 0; i < upgradeHistory.length; i++) {
            if (upgradeHistory[i].proxy == _proxy) {
                result[resultIndex] = upgradeHistory[i];
                resultIndex++;
            }
        }

        return result;
    }

    /**
     * 获取最后一条升级记录
     * Get the last upgrade record
     *
     * @return 最后一条升级记录，如果没有则回滚 / Last upgrade record or revert if none
     */
    function getLastUpgradeRecord() external view returns (UpgradeRecord memory) {
        require(upgradeHistory.length > 0, "ProxyAdmin: no upgrade history");
        return upgradeHistory[upgradeHistory.length - 1];
    }

    /**
     * 获取特定代理的最后一条升级记录
     * Get the last upgrade record for a specific proxy
     *
     * @param _proxy 代理地址 / Proxy address
     * @return 最后一条升级记录，如果没有则回滚 / Last upgrade record or revert if none
     */
    function getLastProxyUpgradeRecord(address _proxy)
        external
        view
        returns (UpgradeRecord memory)
    {
        for (uint256 i = upgradeHistory.length; i > 0; i--) {
            if (upgradeHistory[i - 1].proxy == _proxy) {
                return upgradeHistory[i - 1];
            }
        }
        revert("ProxyAdmin: no upgrade history for proxy");
    }
}

/**
 * MeritiumProxy 接口 / MeritiumProxy Interface
 */
interface IMeritiumProxy {
    function upgradeTo(address newImplementation) external;

    function changeAdmin(address newAdmin) external;

    function implementation() external view returns (address);

    function admin() external view returns (address);
}
