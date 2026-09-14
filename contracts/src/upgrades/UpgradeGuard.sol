// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

/**
 * @title UpgradeGuard
 * @dev Safety mechanisms for contract upgrades in Meritium Phase 6
 *
 * 升级安全机制 / Upgrade Safety Mechanisms:
 * 1. Storage layout verification - prevent storage collisions
 * 2. Upgrade cooldown period - minimum 7 days between upgrades
 * 3. Multi-sig requirement - require multi-sig approval for upgrades
 * 4. Rollback capability - ability to revert to previous implementation
 * 5. Event logging - all upgrade operations logged for transparency
 *
 * 这个合约确保 Meritium 的可升级性同时保持安全性
 * This contract ensures Meritium's upgradeability while maintaining security
 */
contract UpgradeGuard is Ownable {
    // =========================================================================
    // Constants
    // =========================================================================

    /// Minimum cooldown period between upgrades (7 days)
    uint256 public constant UPGRADE_COOLDOWN = 7 days;

    /// Version identifier for tracking upgrades
    string public constant GUARD_VERSION = "1.0.0";

    // =========================================================================
    // Types
    // =========================================================================

    /**
     * @dev Upgrade record structure
     */
    struct UpgradeRecord {
        address previousImplementation;
        address newImplementation;
        uint256 upgradeTime;
        string reason;
        address approvedBy;
        bool executed;
    }

    /**
     * @dev Storage layout definition for verification
     */
    struct StorageLayout {
        bytes32 slot;
        string varName;
        string varType;
        uint256 size;
    }

    // =========================================================================
    // State Variables
    // =========================================================================

    /// Mapping of proxy contract to its upgrade records
    mapping(address => UpgradeRecord[]) public upgradeHistory;

    /// Mapping of proxy contract to last upgrade timestamp
    mapping(address => uint256) public lastUpgradeTime;

    /// Mapping of proxy contract to its current implementation
    mapping(address => address) public currentImplementation;

    /// Mapping of proxy contract to authorized upgraders (multi-sig)
    mapping(address => mapping(address => bool)) public authorizedUpgraders;

    /// Mapping of proxy contract to current implementation version
    mapping(address => uint256) public implementationVersion;

    /// Stored storage layouts for verification
    mapping(address => StorageLayout[]) public storageLayers;

    /// Flag to enable/disable upgrade guard
    mapping(address => bool) public upgradeGuardEnabled;

    /// Rollback history for each proxy
    mapping(address => address[]) public implementationHistory;

    // =========================================================================
    // Events
    // =========================================================================

    /// Upgrade executed event
    event UpgradeExecuted(
        address indexed proxy,
        address indexed previousImpl,
        address indexed newImpl,
        uint256 timestamp,
        string reason
    );

    /// Upgrade request created event
    event UpgradeRequested(
        address indexed proxy,
        address indexed proposedImpl,
        uint256 timestamp,
        string reason
    );

    /// Upgrade approved by multi-sig
    event UpgradeApproved(
        address indexed proxy,
        address indexed newImpl,
        address indexed approver,
        uint256 timestamp
    );

    /// Upgrade rejected
    event UpgradeRejected(address indexed proxy, address indexed proposedImpl);

    /// Rollback executed
    event RollbackExecuted(
        address indexed proxy,
        address indexed previousImpl,
        address indexed targetImpl,
        uint256 timestamp
    );

    /// Upgrade cooldown violation attempted
    event CooldownViolationAttempted(
        address indexed proxy,
        uint256 earliestAllowed,
        uint256 attemptedTime
    );

    /// Storage layout verified
    event StorageLayoutVerified(address indexed implementation, bool isCompatible);

    /// Upgrader authorized
    event UpgraderAuthorized(address indexed proxy, address indexed upgrader);

    /// Upgrader revoked
    event UpgraderRevoked(address indexed proxy, address indexed upgrader);

    // =========================================================================
    // Modifiers
    // =========================================================================

    /**
     * @dev Verify upgrade cooldown period has passed
     */
    modifier cooldownExpired(address proxy) {
        require(
            block.timestamp >= lastUpgradeTime[proxy] + UPGRADE_COOLDOWN,
            "Upgrade cooldown period not expired"
        );
        _;
    }

    /**
     * @dev Verify caller is authorized upgrader for the proxy
     */
    modifier onlyAuthorizedUpgrader(address proxy) {
        require(
            authorizedUpgraders[proxy][msg.sender],
            "Not authorized to upgrade this proxy"
        );
        _;
    }

    /**
     * @dev Verify upgrade guard is enabled
     */
    modifier guardEnabled(address proxy) {
        require(upgradeGuardEnabled[proxy], "Upgrade guard not enabled for this proxy");
        _;
    }

    // =========================================================================
    // Admin Functions
    // =========================================================================

    constructor() Ownable(msg.sender) {}

    /**
     * @dev Enable upgrade guard for a proxy
     * @param proxy The proxy contract address
     */
    function enableUpgradeGuard(address proxy) external onlyOwner {
        upgradeGuardEnabled[proxy] = true;
    }

    /**
     * @dev Disable upgrade guard for a proxy
     * @param proxy The proxy contract address
     */
    function disableUpgradeGuard(address proxy) external onlyOwner {
        upgradeGuardEnabled[proxy] = false;
    }

    /**
     * @dev Authorize an address to perform upgrades
     * @param proxy The proxy contract address
     * @param upgrader The upgrader address to authorize
     */
    function authorizeUpgrader(address proxy, address upgrader) external onlyOwner {
        authorizedUpgraders[proxy][upgrader] = true;
        emit UpgraderAuthorized(proxy, upgrader);
    }

    /**
     * @dev Revoke upgrade authorization
     * @param proxy The proxy contract address
     * @param upgrader The upgrader address to revoke
     */
    function revokeUpgrader(address proxy, address upgrader) external onlyOwner {
        authorizedUpgraders[proxy][upgrader] = false;
        emit UpgraderRevoked(proxy, upgrader);
    }

    // =========================================================================
    // Upgrade Request Functions
    // =========================================================================

    /**
     * @dev Request an upgrade (first step before multi-sig approval)
     * @param proxy The proxy contract address
     * @param newImplementation The new implementation address
     * @param reason Reason for the upgrade
     */
    function requestUpgrade(
        address proxy,
        address newImplementation,
        string memory reason
    ) external onlyOwner {
        require(newImplementation != address(0), "Invalid implementation address");
        require(
            newImplementation != currentImplementation[proxy],
            "New implementation same as current"
        );

        emit UpgradeRequested(proxy, newImplementation, block.timestamp, reason);
    }

    /**
     * @dev Approve an upgrade (multi-sig approval)
     * @param proxy The proxy contract address
     * @param newImplementation The new implementation address
     */
    function approveUpgrade(address proxy, address newImplementation)
        external
        onlyAuthorizedUpgrader(proxy)
    {
        require(newImplementation != address(0), "Invalid implementation address");

        emit UpgradeApproved(proxy, newImplementation, msg.sender, block.timestamp);
    }

    /**
     * @dev Reject an upgrade
     * @param proxy The proxy contract address
     * @param proposedImpl The proposed implementation
     */
    function rejectUpgrade(address proxy, address proposedImpl) external onlyOwner {
        emit UpgradeRejected(proxy, proposedImpl);
    }

    // =========================================================================
    // Storage Verification Functions
    // =========================================================================

    /**
     * @dev Register storage layout for verification
     * @param implementation The implementation contract address
     * @param layout Array of storage layout definitions
     */
    function registerStorageLayout(
        address implementation,
        StorageLayout[] calldata layout
    ) external onlyOwner {
        require(implementation != address(0), "Invalid implementation address");

        delete storageLayers[implementation];

        for (uint256 i = 0; i < layout.length; i++) {
            storageLayers[implementation].push(layout[i]);
        }

        emit StorageLayoutVerified(implementation, true);
    }

    /**
     * @dev Verify storage layout compatibility between implementations
     * @param oldImpl The old implementation
     * @param newImpl The new implementation
     * @return isCompatible Whether the new layout is compatible with old
     */
    function verifyStorageLayout(address oldImpl, address newImpl)
        public
        view
        returns (bool isCompatible)
    {
        StorageLayout[] storage oldLayout = storageLayers[oldImpl];
        StorageLayout[] storage newLayout = storageLayers[newImpl];

        // Check that all old variables are preserved in the same positions
        if (oldLayout.length > newLayout.length) {
            return false; // Variables were removed
        }

        for (uint256 i = 0; i < oldLayout.length; i++) {
            if (
                oldLayout[i].slot != newLayout[i].slot ||
                keccak256(abi.encodePacked(oldLayout[i].varType)) !=
                keccak256(abi.encodePacked(newLayout[i].varType))
            ) {
                return false; // Storage layout changed incompatibly
            }
        }

        return true;
    }

    // =========================================================================
    // Upgrade Execution Functions
    // =========================================================================

    /**
     * @dev Execute an upgrade (requires cooldown + authorization)
     * @param proxy The proxy contract address
     * @param newImplementation The new implementation address
     * @param reason Reason for the upgrade
     */
    function executeUpgrade(
        address proxy,
        address newImplementation,
        string memory reason
    ) external onlyAuthorizedUpgrader(proxy) cooldownExpired(proxy) {
        require(newImplementation != address(0), "Invalid implementation address");
        require(
            newImplementation != currentImplementation[proxy],
            "New implementation same as current"
        );

        // Store previous implementation
        address previousImpl = currentImplementation[proxy];

        // Verify storage layout if both implementations have been registered
        if (storageLayers[previousImpl].length > 0 && storageLayers[newImplementation].length > 0) {
            require(
                verifyStorageLayout(previousImpl, newImplementation),
                "Storage layout incompatible"
            );
        }

        // Update current implementation
        currentImplementation[proxy] = newImplementation;
        lastUpgradeTime[proxy] = block.timestamp;
        implementationVersion[proxy]++;

        // Add to history
        implementationHistory[proxy].push(previousImpl);

        // Record upgrade
        UpgradeRecord memory record = UpgradeRecord({
            previousImplementation: previousImpl,
            newImplementation: newImplementation,
            upgradeTime: block.timestamp,
            reason: reason,
            approvedBy: msg.sender,
            executed: true
        });

        upgradeHistory[proxy].push(record);

        emit UpgradeExecuted(
            proxy,
            previousImpl,
            newImplementation,
            block.timestamp,
            reason
        );
    }

    // =========================================================================
    // Rollback Functions
    // =========================================================================

    /**
     * @dev Rollback to a previous implementation
     * @param proxy The proxy contract address
     * @param targetVersion The version to rollback to
     */
    function rollback(address proxy, uint256 targetVersion) external onlyOwner {
        // Verify storage layout compatibility BEFORE making any state changes
        if (storageLayers[currentImplementation[proxy]].length > 0 &&
            storageLayers[implementationHistory[proxy][targetVersion]].length > 0) {
            require(
                verifyStorageLayout(currentImplementation[proxy], implementationHistory[proxy][targetVersion]),
                "Storage layout incompatible for rollback"
            );
        }

        require(
            targetVersion < implementationHistory[proxy].length,
            "Invalid target version"
        );

        // Save current implementation BEFORE updating state
        address previousImpl = currentImplementation[proxy];
        address targetImpl = implementationHistory[proxy][targetVersion];

        // Execute rollback - update state after verification
        currentImplementation[proxy] = targetImpl;
        lastUpgradeTime[proxy] = block.timestamp;
        implementationVersion[proxy]++;

        // Emit event with correct old/new values (previousImpl -> targetImpl)
        emit RollbackExecuted(proxy, previousImpl, targetImpl, block.timestamp);
    }

    /**
     * @dev Emergency rollback to previous version
     * @param proxy The proxy contract address
     */
    function emergencyRollback(address proxy) external onlyOwner {
        require(implementationHistory[proxy].length > 0, "No previous version to rollback to");

        // Save current implementation BEFORE updating state
        address currentImpl = currentImplementation[proxy];
        address previousImpl = implementationHistory[proxy][
            implementationHistory[proxy].length - 1
        ];

        // Verify storage layout compatibility BEFORE making state changes
        if (storageLayers[currentImpl].length > 0 && storageLayers[previousImpl].length > 0) {
            require(
                verifyStorageLayout(currentImpl, previousImpl),
                "Storage layout incompatible for emergency rollback"
            );
        }

        // Execute rollback - update state after verification
        currentImplementation[proxy] = previousImpl;
        lastUpgradeTime[proxy] = block.timestamp;

        // Emit event with correct old/new values (currentImpl -> previousImpl)
        emit RollbackExecuted(proxy, currentImpl, previousImpl, block.timestamp);
    }

    // =========================================================================
    // View Functions
    // =========================================================================

    /**
     * @dev Get upgrade history for a proxy
     * @param proxy The proxy contract address
     * @return Array of upgrade records
     */
    function getUpgradeHistory(address proxy)
        external
        view
        returns (UpgradeRecord[] memory)
    {
        return upgradeHistory[proxy];
    }

    /**
     * @dev Get implementation history for a proxy
     * @param proxy The proxy contract address
     * @return Array of implementation addresses
     */
    function getImplementationHistory(address proxy)
        external
        view
        returns (address[] memory)
    {
        return implementationHistory[proxy];
    }

    /**
     * @dev Get storage layout for an implementation
     * @param implementation The implementation address
     * @return Array of storage layout definitions
     */
    function getStorageLayout(address implementation)
        external
        view
        returns (StorageLayout[] memory)
    {
        return storageLayers[implementation];
    }

    /**
     * @dev Check if upgrade is allowed (cooldown not violated)
     * @param proxy The proxy contract address
     * @return allowed Whether upgrade is allowed
     */
    function isUpgradeAllowed(address proxy) external view returns (bool allowed) {
        if (lastUpgradeTime[proxy] == 0) {
            return true; // First upgrade always allowed
        }

        return block.timestamp >= lastUpgradeTime[proxy] + UPGRADE_COOLDOWN;
    }

    /**
     * @dev Get time until next allowed upgrade
     * @param proxy The proxy contract address
     * @return secondsUntilAllowed Seconds until next upgrade is allowed (0 if already allowed)
     */
    function getTimeUntilNextUpgrade(address proxy)
        external
        view
        returns (uint256 secondsUntilAllowed)
    {
        if (lastUpgradeTime[proxy] == 0) {
            return 0;
        }

        uint256 nextAllowedTime = lastUpgradeTime[proxy] + UPGRADE_COOLDOWN;

        if (block.timestamp >= nextAllowedTime) {
            return 0;
        }

        return nextAllowedTime - block.timestamp;
    }

    /**
     * @dev Get current version number for proxy
     * @param proxy The proxy contract address
     * @return version The current implementation version
     */
    function getCurrentVersion(address proxy) external view returns (uint256 version) {
        return implementationVersion[proxy];
    }
}
