// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../../src/upgrades/MeritiumProxy.sol";
import "../../src/upgrades/ProxyAdmin.sol";
import "../../src/upgrades/UpgradeGuard.sol";

/**
 * @title UpgradePathTest suite — closes the src/upgrades/ 0% coverage gap
 * @notice Covers MeritiumProxy (hand-rolled EIP-1967), ProxyAdmin and
 *         UpgradeGuard. Tests assert ACTUAL behavior including quirks:
 *
 *  Quirk 1 (MeritiumProxy): `upgradeTo` / `changeAdmin` / `implementation` /
 *    `admin` are REAL functions on the proxy, so the Solidity dispatcher
 *    resolves them before fallback ever runs. The admin-dispatch branch
 *    inside `_fallback()` (`_delegate(address(this))`) is therefore dead
 *    code — admin calls hit the proxy functions directly. Tests pin this.
 *
 *  Quirk 2 (ProxyAdmin): `upgradeProxyAndCall` bubbles child revert data.
 *
 *  Quirk 3 (UpgradeGuard): `rollback` is exempt from the 7-day cooldown and
 *    does NOT push the abandoned implementation back into history; the first
 *    `executeUpgrade` records address(0) as the "previous" implementation.
 */
contract BoxV1 {
    uint256 public value;

    event ValueSet(uint256 indexed newValue);

    function initialize(uint256 _v) external {
        value = _v;
    }

    function setValue(uint256 _v) external {
        value = _v;
        emit ValueSet(_v);
    }

    function alwaysReverts() external pure {
        revert("boom");
    }
}

contract BoxV2 is BoxV1 {
    function doubleValue() external view returns (uint256) {
        return value * 2;
    }
}

contract BoxV3 is BoxV2 {}

// ===========================================================================
// MeritiumProxy
// ===========================================================================

contract MeritiumProxyTest is Test {
    // EIP-1967 slots (mirror of MeritiumProxy constants)
    bytes32 constant IMPL_SLOT =
        0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc;
    bytes32 constant ADMIN_SLOT =
        0xb53127684a568b3173ae13b9f8a6016e243e63b6e8ee1178d6a717850b5d6103;

    MeritiumProxy proxy;
    BoxV1 implV1;
    BoxV2 implV2;
    address admin = makeAddr("admin");
    address user = makeAddr("user");

    function setUp() public {
        implV1 = new BoxV1();
        implV2 = new BoxV2();
        proxy = new MeritiumProxy(address(implV1), admin, "");
    }

    function _slotAsAddress(bytes32 slot) internal view returns (address a) {
        bytes32 v = vm.load(address(proxy), slot);
        a = address(uint160(uint256(v)));
    }

    // ---- constructor -------------------------------------------------------

    function test_constructor_writes_eip1967_slots() public view {
        assertEq(_slotAsAddress(IMPL_SLOT), address(implV1));
        assertEq(_slotAsAddress(ADMIN_SLOT), admin);
        assertEq(proxy.implementation(), address(implV1));
        assertEq(proxy.admin(), admin);
    }

    function test_constructor_reverts_zero_implementation() public {
        vm.expectRevert(bytes("MeritiumProxy: invalid implementation"));
        new MeritiumProxy(address(0), admin, "");
    }

    function test_constructor_reverts_zero_admin() public {
        vm.expectRevert(bytes("MeritiumProxy: invalid admin"));
        new MeritiumProxy(address(implV1), address(0), "");
    }

    function test_constructor_runs_initializer_in_proxy_storage() public {
        MeritiumProxy p =
            new MeritiumProxy(address(implV1), admin, abi.encodeCall(BoxV1.initialize, (42)));
        // value() is not a proxy function → fallback → delegatecall into impl
        // reading PROXY storage.
        BoxV1(address(p)).value();
        assertEq(BoxV1(address(p)).value(), 42);
        // Implementation storage untouched.
        assertEq(implV1.value(), 0);
    }

    function test_constructor_bubbles_initializer_revert() public {
        vm.expectRevert(bytes("boom"));
        new MeritiumProxy(address(implV1), admin, abi.encodeCall(BoxV1.alwaysReverts, ()));
    }

    // ---- fallback delegation ----------------------------------------------

    function test_fallback_delegates_and_writes_proxy_storage() public {
        vm.prank(user);
        BoxV1(address(proxy)).setValue(7);
        assertEq(BoxV1(address(proxy)).value(), 7);
        assertEq(implV1.value(), 0, "impl storage must stay untouched");
    }

    function test_fallback_returns_delegate_return_data() public view {
        assertEq(BoxV1(address(proxy)).value(), 0);
    }

    function test_plain_eth_reverts_when_impl_has_no_receive() public {
        // receive() → _fallback() → delegatecall with empty calldata into an
        // impl without receive/fallback → revert.
        (bool ok, ) = address(proxy).call{value: 1 ether}("");
        assertFalse(ok);
    }

    // ---- upgradeTo (real proxy function; dispatcher, not fallback) ---------

    function test_upgradeTo_by_admin() public {
        vm.prank(admin);
        vm.expectEmit(true, true, true, true, address(proxy));
        emit MeritiumProxy.Upgraded(address(implV2));
        proxy.upgradeTo(address(implV2));

        assertEq(proxy.implementation(), address(implV2));
        // New logic reachable through the same proxy storage.
        BoxV1(address(proxy)).setValue(21);
        assertEq(BoxV2(address(proxy)).doubleValue(), 42);
    }

    function test_upgradeTo_reverts_for_non_admin() public {
        vm.prank(user);
        vm.expectRevert(bytes("MeritiumProxy: only admin"));
        proxy.upgradeTo(address(implV2));
    }

    function test_upgradeTo_reverts_zero_address() public {
        vm.prank(admin);
        vm.expectRevert(bytes("MeritiumProxy: invalid implementation"));
        proxy.upgradeTo(address(0));
    }

    function test_upgradeTo_reverts_same_implementation() public {
        vm.prank(admin);
        vm.expectRevert(bytes("MeritiumProxy: same implementation"));
        proxy.upgradeTo(address(implV1));
    }

    function test_upgradeTo_reverts_eoa_target() public {
        vm.prank(admin);
        vm.expectRevert(bytes("MeritiumProxy: implementation not a contract"));
        proxy.upgradeTo(user);
    }

    // ---- changeAdmin --------------------------------------------------------

    function test_changeAdmin_rotates_admin_path() public {
        address newAdmin = makeAddr("newAdmin");
        vm.prank(admin);
        vm.expectEmit(true, true, true, true, address(proxy));
        emit MeritiumProxy.AdminChanged(admin, newAdmin);
        proxy.changeAdmin(newAdmin);

        assertEq(proxy.admin(), newAdmin);

        // Old admin loses the upgrade path…
        vm.prank(admin);
        vm.expectRevert(bytes("MeritiumProxy: only admin"));
        proxy.upgradeTo(address(implV2));

        // …new admin gains it.
        vm.prank(newAdmin);
        proxy.upgradeTo(address(implV2));
        assertEq(proxy.implementation(), address(implV2));
    }

    function test_changeAdmin_reverts_zero_address() public {
        vm.prank(admin);
        vm.expectRevert(bytes("MeritiumProxy: invalid admin"));
        proxy.changeAdmin(address(0));
    }

    function test_changeAdmin_reverts_same_admin() public {
        vm.prank(admin);
        vm.expectRevert(bytes("MeritiumProxy: same admin"));
        proxy.changeAdmin(admin);
    }

    function test_changeAdmin_reverts_for_non_admin() public {
        vm.prank(user);
        vm.expectRevert(bytes("MeritiumProxy: only admin"));
        proxy.changeAdmin(user);
    }
}

// ===========================================================================
// ProxyAdmin
// ===========================================================================

contract ProxyAdminTest is Test {
    ProxyAdmin proxyAdmin;
    MeritiumProxy proxy;
    BoxV1 implV1;
    BoxV2 implV2;
    address owner = makeAddr("owner");
    address stranger = makeAddr("stranger");

    function setUp() public {
        proxyAdmin = new ProxyAdmin(owner);
        implV1 = new BoxV1();
        implV2 = new BoxV2();
        // ProxyAdmin IS the proxy's admin.
        proxy = new MeritiumProxy(address(implV1), address(proxyAdmin), "");
    }

    function test_constructor_reverts_zero_owner() public {
        vm.expectRevert(bytes("ProxyAdmin: invalid owner"));
        new ProxyAdmin(address(0));
    }

    function test_upgradeProxy_upgrades_and_records_history() public {
        vm.prank(owner);
        vm.expectEmit(true, true, true, true, address(proxyAdmin));
        emit ProxyAdmin.UpgradeExecuted(
            address(proxy), address(implV1), address(implV2), "v2 rollout"
        );
        proxyAdmin.upgradeProxy(address(proxy), address(implV2), "v2 rollout");

        assertEq(proxy.implementation(), address(implV2));
        assertEq(proxyAdmin.getUpgradeHistoryCount(), 1);

        ProxyAdmin.UpgradeRecord memory r = proxyAdmin.getUpgradeHistory(0);
        assertEq(r.proxy, address(proxy));
        assertEq(r.oldImplementation, address(implV1));
        assertEq(r.newImplementation, address(implV2));
        assertEq(r.timestamp, block.timestamp);
        assertEq(r.reason, "v2 rollout");
    }

    function test_upgradeProxy_reverts_for_non_owner() public {
        vm.prank(stranger);
        vm.expectRevert(bytes("ProxyAdmin: only owner"));
        proxyAdmin.upgradeProxy(address(proxy), address(implV2), "nope");
    }

    function test_upgradeProxy_input_validation() public {
        vm.startPrank(owner);
        vm.expectRevert(bytes("ProxyAdmin: invalid proxy"));
        proxyAdmin.upgradeProxy(address(0), address(implV2), "x");

        vm.expectRevert(bytes("ProxyAdmin: invalid implementation"));
        proxyAdmin.upgradeProxy(address(proxy), address(0), "x");

        vm.expectRevert(bytes("ProxyAdmin: reason required"));
        proxyAdmin.upgradeProxy(address(proxy), address(implV2), "");
        vm.stopPrank();
    }

    function test_upgradeProxyAndCall_initializes_new_implementation() public {
        vm.prank(owner);
        proxyAdmin.upgradeProxyAndCall(
            address(proxy),
            address(implV2),
            abi.encodeCall(BoxV1.setValue, (99)),
            "v2 + set"
        );
        assertEq(BoxV2(address(proxy)).doubleValue(), 198);
    }

    function test_upgradeProxyAndCall_bubbles_child_revert_data() public {
        vm.prank(owner);
        vm.expectRevert(bytes("boom"));
        proxyAdmin.upgradeProxyAndCall(
            address(proxy),
            address(implV2),
            abi.encodeCall(BoxV1.alwaysReverts, ()),
            "boom path"
        );
        // Whole tx reverted → the upgrade that happened before the init call
        // rolls back too (same transaction, atomic).
        assertEq(proxy.implementation(), address(implV1));
    }

    function test_changeProxyAdmin() public {
        address newAdmin = makeAddr("newAdmin");
        vm.prank(owner);
        proxyAdmin.changeProxyAdmin(address(proxy), newAdmin);
        assertEq(proxy.admin(), newAdmin);

        vm.prank(owner);
        vm.expectRevert(bytes("ProxyAdmin: invalid admin"));
        proxyAdmin.changeProxyAdmin(address(proxy), address(0));
    }

    function test_history_views() public {
        // Empty-history reverts must be checked BEFORE any upgrade lands.
        vm.expectRevert(bytes("ProxyAdmin: no upgrade history"));
        proxyAdmin.getLastUpgradeRecord();
        vm.expectRevert(bytes("ProxyAdmin: no upgrade history for proxy"));
        proxyAdmin.getLastProxyUpgradeRecord(address(proxy));

        vm.startPrank(owner);
        proxyAdmin.upgradeProxy(address(proxy), address(implV2), "first");
        proxyAdmin.upgradeProxy(address(proxy), address(implV1), "second");
        vm.stopPrank();

        assertEq(proxyAdmin.getUpgradeHistoryCount(), 2);
        assertEq(proxyAdmin.getLastUpgradeRecord().reason, "second");

        ProxyAdmin.UpgradeRecord[] memory forProxy =
            proxyAdmin.getProxyUpgradeHistory(address(proxy));
        assertEq(forProxy.length, 2);

        assertEq(proxyAdmin.getLastProxyUpgradeRecord(address(proxy)).reason, "second");

        vm.expectRevert(bytes("ProxyAdmin: index out of bounds"));
        proxyAdmin.getUpgradeHistory(2);
    }

    function test_owner_rotation() public {
        address newOwner = makeAddr("newOwner");
        vm.prank(owner);
        vm.expectEmit(true, true, true, true, address(proxyAdmin));
        emit ProxyAdmin.OwnerChanged(owner, newOwner);
        proxyAdmin.changeOwner(newOwner);

        vm.prank(owner);
        vm.expectRevert(bytes("ProxyAdmin: only owner"));
        proxyAdmin.upgradeProxy(address(proxy), address(implV2), "x");

        vm.prank(newOwner);
        proxyAdmin.upgradeProxy(address(proxy), address(implV2), "from new owner");
    }

    function test_getters() public view {
        assertEq(proxyAdmin.getProxyImplementation(address(proxy)), address(implV1));
        assertEq(proxyAdmin.getProxyAdmin(address(proxy)), address(proxyAdmin));
        assertEq(proxyAdmin.owner(), owner);
    }
}

// ===========================================================================
// UpgradeGuard
// ===========================================================================

contract UpgradeGuardTest is Test {
    UpgradeGuard guard;
    address proxyAddr = makeAddr("proxy");
    address implA = makeAddr("implA");
    address implB = makeAddr("implB");
    address implC = makeAddr("implC");
    address upgrader = makeAddr("upgrader");
    address stranger = makeAddr("stranger");

    // NOTE: cooldownExpired modifier has NO first-upgrade exemption — it
    // requires block.timestamp >= lastUpgradeTime(0) + 7 days. Production
    // chains always satisfy this (real unix time); the forge default of 1
    // does not, so warp deterministically before any executeUpgrade.
    function setUp() public {
        guard = new UpgradeGuard();
        vm.warp(7 days + 1);
    }

    function _layout(
        uint256 slot,
        string memory name,
        string memory typ
    ) internal pure returns (UpgradeGuard.StorageLayout memory) {
        return UpgradeGuard.StorageLayout({
            slot: bytes32(slot),
            varName: name,
            varType: typ,
            size: 32
        });
    }

    function _registerCompatLayouts() internal {
        UpgradeGuard.StorageLayout[] memory la = new UpgradeGuard.StorageLayout[](2);
        la[0] = _layout(0, "value", "uint256");
        la[1] = _layout(1, "owner", "address");
        guard.registerStorageLayout(implA, la);

        UpgradeGuard.StorageLayout[] memory lb = new UpgradeGuard.StorageLayout[](3);
        lb[0] = _layout(0, "value", "uint256");
        lb[1] = _layout(1, "owner", "address");
        lb[2] = _layout(2, "extra", "uint256"); // appended only → compatible
        guard.registerStorageLayout(implB, lb);
    }

    // ---- admin surface ------------------------------------------------------

    function test_admin_surface_and_events() public {
        vm.startPrank(stranger);
        vm.expectRevert();
        guard.enableUpgradeGuard(proxyAddr);
        vm.expectRevert();
        guard.authorizeUpgrader(proxyAddr, upgrader);
        vm.stopPrank();

        guard.enableUpgradeGuard(proxyAddr);
        assertTrue(guard.upgradeGuardEnabled(proxyAddr));

        vm.expectEmit(true, true, true, true);
        emit UpgradeGuard.UpgraderAuthorized(proxyAddr, upgrader);
        guard.authorizeUpgrader(proxyAddr, upgrader);
        assertTrue(guard.authorizedUpgraders(proxyAddr, upgrader));

        vm.expectEmit(true, true, true, true);
        emit UpgradeGuard.UpgraderRevoked(proxyAddr, upgrader);
        guard.revokeUpgrader(proxyAddr, upgrader);
        assertFalse(guard.authorizedUpgraders(proxyAddr, upgrader));

        guard.disableUpgradeGuard(proxyAddr);
        assertFalse(guard.upgradeGuardEnabled(proxyAddr));
    }

    function test_requestUpgrade_emits_and_validates() public {
        vm.expectEmit(true, true, true, true);
        emit UpgradeGuard.UpgradeRequested(proxyAddr, implA, block.timestamp, "initial");
        guard.requestUpgrade(proxyAddr, implA, "initial");

        vm.expectRevert(bytes("Invalid implementation address"));
        guard.requestUpgrade(proxyAddr, address(0), "x");

        // "same as current" only checkable once currentImplementation is set.
        guard.authorizeUpgrader(proxyAddr, upgrader);
        vm.prank(upgrader);
        guard.executeUpgrade(proxyAddr, implA, "first");
        vm.expectRevert(bytes("New implementation same as current"));
        guard.requestUpgrade(proxyAddr, implA, "dup");
    }

    function test_approveUpgrade_requires_authorization() public {
        vm.expectRevert(bytes("Not authorized to upgrade this proxy"));
        guard.approveUpgrade(proxyAddr, implA);

        guard.authorizeUpgrader(proxyAddr, upgrader);
        vm.prank(upgrader);
        vm.expectEmit(true, true, true, true);
        emit UpgradeGuard.UpgradeApproved(proxyAddr, implA, upgrader, block.timestamp);
        guard.approveUpgrade(proxyAddr, implA);
    }

    function test_rejectUpgrade_emits() public {
        vm.expectEmit(true, true, true, true);
        emit UpgradeGuard.UpgradeRejected(proxyAddr, implA);
        guard.rejectUpgrade(proxyAddr, implA);
    }

    // ---- storage layout verification ---------------------------------------

    function test_verifyStorageLayout_paths() public {
        _registerCompatLayouts();
        assertTrue(guard.verifyStorageLayout(implA, implB));

        // implC changes the type at slot 1 → incompatible.
        UpgradeGuard.StorageLayout[] memory lc = new UpgradeGuard.StorageLayout[](2);
        lc[0] = _layout(0, "value", "uint256");
        lc[1] = _layout(1, "owner", "bytes32"); // type changed!
        guard.registerStorageLayout(implC, lc);
        assertFalse(guard.verifyStorageLayout(implA, implC));

        // Shrinking (removing variables) → incompatible.
        UpgradeGuard.StorageLayout[] memory lsmall = new UpgradeGuard.StorageLayout[](1);
        lsmall[0] = _layout(0, "value", "uint256");
        guard.registerStorageLayout(address(0xBEEF), lsmall);
        assertFalse(guard.verifyStorageLayout(implA, address(0xBEEF)));

        // Unregistered implementations → trivially compatible (no data).
        assertTrue(guard.verifyStorageLayout(makeAddr("x"), makeAddr("y")));
    }

    function test_registerStorageLayout_replaces_previous() public {
        _registerCompatLayouts();
        UpgradeGuard.StorageLayout[] memory l1 = new UpgradeGuard.StorageLayout[](1);
        l1[0] = _layout(5, "moved", "uint256");
        guard.registerStorageLayout(implA, l1);

        UpgradeGuard.StorageLayout[] memory stored = guard.getStorageLayout(implA);
        assertEq(stored.length, 1, "old entries must be deleted, not appended");
        assertEq(stored[0].slot, bytes32(uint256(5)));
    }

    // ---- executeUpgrade + cooldown -----------------------------------------

    function test_executeUpgrade_lifecycle() public {
        guard.authorizeUpgrader(proxyAddr, upgrader);

        vm.prank(upgrader);
        vm.expectEmit(true, true, true, true);
        emit UpgradeGuard.UpgradeExecuted(
            proxyAddr, address(0), implA, block.timestamp, "first"
        );
        guard.executeUpgrade(proxyAddr, implA, "first");

        assertEq(guard.currentImplementation(proxyAddr), implA);
        assertEq(guard.implementationVersion(proxyAddr), 1);
        assertEq(guard.lastUpgradeTime(proxyAddr), block.timestamp);
        // Quirk 3: first upgrade records address(0) as "previous".
        assertEq(guard.getImplementationHistory(proxyAddr)[0], address(0));
        assertEq(guard.getUpgradeHistory(proxyAddr).length, 1);

        // Cooldown blocks immediate re-upgrade.
        assertFalse(guard.isUpgradeAllowed(proxyAddr));
        assertGt(guard.getTimeUntilNextUpgrade(proxyAddr), 0);
        vm.prank(upgrader);
        vm.expectRevert(bytes("Upgrade cooldown period not expired"));
        guard.executeUpgrade(proxyAddr, implB, "too soon");

        // After 7 days it goes through.
        vm.warp(block.timestamp + 7 days + 1);
        assertTrue(guard.isUpgradeAllowed(proxyAddr));
        assertEq(guard.getTimeUntilNextUpgrade(proxyAddr), 0);
        vm.prank(upgrader);
        guard.executeUpgrade(proxyAddr, implB, "second");
        assertEq(guard.currentImplementation(proxyAddr), implB);
        assertEq(guard.implementationVersion(proxyAddr), 2);
    }

    function test_executeUpgrade_requires_authorization() public {
        vm.prank(stranger);
        vm.expectRevert(bytes("Not authorized to upgrade this proxy"));
        guard.executeUpgrade(proxyAddr, implA, "nope");
    }

    function test_executeUpgrade_enforces_storage_layout_when_registered() public {
        _registerCompatLayouts(); // A → B compatible
        guard.authorizeUpgrader(proxyAddr, upgrader);

        // Register implC with a slot-1 TYPE change so its layout exists and
        // the executeUpgrade check actually engages.
        UpgradeGuard.StorageLayout[] memory lc = new UpgradeGuard.StorageLayout[](2);
        lc[0] = _layout(0, "value", "uint256");
        lc[1] = _layout(1, "owner", "bytes32"); // type changed!
        guard.registerStorageLayout(implC, lc);

        vm.prank(upgrader);
        guard.executeUpgrade(proxyAddr, implA, "first");
        vm.warp(block.timestamp + 7 days + 1);

        // A → C: registered layouts with incompatible slot-1 types.
        vm.prank(upgrader);
        vm.expectRevert(bytes("Storage layout incompatible"));
        guard.executeUpgrade(proxyAddr, implC, "bad layout");

        // A → B: compatible.
        vm.prank(upgrader);
        guard.executeUpgrade(proxyAddr, implB, "good layout");
        assertEq(guard.currentImplementation(proxyAddr), implB);
    }

    // ---- rollback paths ------------------------------------------------------

    function _upgradeTwice() internal returns (address v1, address v2) {
        v1 = makeAddr("implV1");
        v2 = makeAddr("implV2");
        guard.authorizeUpgrader(proxyAddr, upgrader);
        vm.prank(upgrader);
        guard.executeUpgrade(proxyAddr, v1, "first");
        vm.warp(block.timestamp + 7 days + 1);
        vm.prank(upgrader);
        guard.executeUpgrade(proxyAddr, v2, "second");
        // history = [address(0), v1]
    }

    function test_rollback_to_recorded_version() public {
        (address v1, address v2) = _upgradeTwice();

        vm.expectEmit(true, true, true, true);
        emit UpgradeGuard.RollbackExecuted(proxyAddr, v2, v1, block.timestamp);
        guard.rollback(proxyAddr, 1); // version index 1 = v1

        assertEq(guard.currentImplementation(proxyAddr), v1);
        // Quirk 3: rollback bumps version but does NOT extend history.
        assertEq(guard.getImplementationHistory(proxyAddr).length, 2);
        assertEq(guard.implementationVersion(proxyAddr), 3);
    }

    function test_rollback_reverts_invalid_target() public {
        _upgradeTwice();
        vm.expectRevert(bytes("Invalid target version"));
        guard.rollback(proxyAddr, 2); // length is 2 → valid indexes 0,1
    }

    function test_rollback_only_owner() public {
        _upgradeTwice();
        vm.prank(stranger);
        vm.expectRevert();
        guard.rollback(proxyAddr, 0);
    }

    function test_emergencyRollback_targets_last_recorded() public {
        (, address v2) = _upgradeTwice();

        vm.expectEmit(true, true, true, true);
        emit UpgradeGuard.RollbackExecuted(proxyAddr, v2, _lastHistoryImpl(), block.timestamp);
        guard.emergencyRollback(proxyAddr);
        assertEq(guard.currentImplementation(proxyAddr), _lastHistoryImpl());

        vm.expectRevert(bytes("No previous version to rollback to"));
        guard.emergencyRollback(makeAddr("freshProxy"));
    }

    // helper so the emergency test can reference history[0] (= address(0))
    function _lastHistoryImpl() internal view returns (address) {
        return guard.getImplementationHistory(proxyAddr)[1];
    }

    function test_version_tracking() public {
        _upgradeTwice();
        assertEq(guard.getCurrentVersion(proxyAddr), 2);
        assertEq(guard.getCurrentVersion(makeAddr("untouched")), 0);
    }
}

// ===========================================================================
// Integration: Proxy + ProxyAdmin + UpgradeGuard as policy layer
// ===========================================================================

contract UpgradeIntegrationTest is Test {
    function test_full_governed_upgrade_flow() public {
        address ownerAddr = makeAddr("owner");
        ProxyAdmin admin = new ProxyAdmin(ownerAddr);
        UpgradeGuard guard = new UpgradeGuard();

        BoxV1 v1 = new BoxV1();
        BoxV2 v2 = new BoxV2();
        MeritiumProxy proxy = new MeritiumProxy(address(v1), address(admin), "");

        // Governance: record intent, then execute after cooldown, then upgrade
        // via ProxyAdmin which is the proxy's actual admin.
        guard.enableUpgradeGuard(address(proxy));
        guard.authorizeUpgrader(address(proxy), ownerAddr);
        guard.requestUpgrade(address(proxy), address(v2), "add doubleValue");

        vm.warp(7 days + 2);
        vm.prank(ownerAddr);
        guard.executeUpgrade(address(proxy), address(v2), "approved v2");

        vm.prank(ownerAddr);
        admin.upgradeProxy(address(proxy), address(v2), "approved v2");

        assertEq(proxy.implementation(), address(v2));
        BoxV1(address(proxy)).setValue(11);
        assertEq(BoxV2(address(proxy)).doubleValue(), 22);
        assertEq(guard.currentImplementation(address(proxy)), address(v2));
    }
}
