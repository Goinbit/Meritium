// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/ValidatorRegistry.sol";

/**
 * @title ValidatorRegistryTest
 * @notice Forge unit tests for C4 ValidatorRegistry
 * @dev 覆盖 register / requestExit / claimExit / slash / snapshot / view 函数
 *      + 边界 + 攻击向量 + 完整生命周期
 *
 *      跑测试: cd contracts && forge test -vv --match-contract ValidatorRegistryTest
 *      覆盖率: cd contracts && forge coverage --match-contract ValidatorRegistryTest
 */
contract ValidatorRegistryTest is Test {
    ValidatorRegistry public registry;

    address constant SLASH_MANAGER = address(0xCAFE);
    address constant V1 = address(0x1111);
    address constant V2 = address(0x2222);
    address constant V3 = address(0x3333);
    address constant OUTSIDER = address(0xDEAD);

    uint256 constant EPOCH_LENGTH = 50_000;

    // 33-byte compressed secp pubkey: 0x02/0x03 || x. This is the exact form the
    // chain uses as the BFT node_id, so the fixture matches what a real
    // validator registers (the old 32-byte form silently dropped the parity bit
    // and could not be turned back into a node_id by a node that did not already
    // have the key).
    bytes constant SECP_V1 =
        hex"021111111111111111111111111111111111111111111111111111111111111111";
    bytes constant SECP_V2 =
        hex"022222222222222222222222222222222222222222222222222222222222222222";
    bytes constant SECP_V3 =
        hex"023333333333333333333333333333333333333333333333333333333333333333";
    // Same x as V1, odd prefix: the other encoding of the same key pair.
    bytes constant SECP_V1_ODD =
        hex"031111111111111111111111111111111111111111111111111111111111111111";

    bytes constant BLS_48 =
        hex"000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f";
    bytes constant SIG_64 =
        hex"000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f";

    string constant IPPORT_V1 = "1.1.1.1:8000";
    string constant IPPORT_V2 = "2.2.2.2:8000";
    string constant IPPORT_V3 = "3.3.3.3:8000";

    // Cached in setUp — MUST NOT be read via `registry.MIN_STAKE()` inside a
    // vm.prank scope: the getter call consumes the prank (value expressions
    // evaluate before the external call), silently registering as the test
    // contract instead of the pranked address.
    uint256 minStake;

    function setUp() public {
        registry = new ValidatorRegistry(EPOCH_LENGTH, SLASH_MANAGER);
        minStake = registry.MIN_STAKE();
        // Fund test validators (each gets 100k MTC for plenty of headroom)
        vm.deal(V1, 100_000 ether);
        vm.deal(V2, 100_000 ether);
        vm.deal(V3, 100_000 ether);
        vm.deal(OUTSIDER, 100_000 ether);
        // Start at block 1 (epoch 0)
        vm.roll(1);
    }

    // =========================================================================
    // Constructor
    // =========================================================================

    function test_constructor_sets_immutables() public view {
        assertEq(registry.EPOCH_LENGTH(), EPOCH_LENGTH);
        assertEq(registry.slashManager(), SLASH_MANAGER);
    }

    function test_constructor_reverts_zero_epoch_length() public {
        vm.expectRevert("VR: zero epoch length");
        new ValidatorRegistry(0, SLASH_MANAGER);
    }

    function test_constructor_reverts_zero_slash_manager() public {
        vm.expectRevert("VR: zero slash manager");
        new ValidatorRegistry(EPOCH_LENGTH, address(0));
    }

    // =========================================================================
    // register()
    // =========================================================================

    function test_register_increments_active_count() public {
        assertEq(registry.activeValidatorCount(), 0);

        // V1 registers in epoch 0; effective epoch 1
        // To make it active in queries we need to roll to epoch 1
        vm.prank(V1);
        registry.register{ value: minStake }(SECP_V1, BLS_48, SIG_64, IPPORT_V1);

        // At epoch 0, V1 not yet active (registeredAtEpoch == 1)
        assertEq(registry.activeValidatorCount(), 0);

        // Roll to epoch 1
        vm.roll(EPOCH_LENGTH);
        assertEq(registry.activeValidatorCount(), 1);
    }

    function test_register_rejects_below_min_stake() public {
        vm.prank(V1);
        vm.expectRevert("VR: stake below min");
        registry.register{ value: minStake - 1 }(SECP_V1, BLS_48, SIG_64, IPPORT_V1);
    }

    function test_register_rejects_already_registered() public {
        vm.prank(V1);
        registry.register{ value: minStake }(SECP_V1, BLS_48, SIG_64, IPPORT_V1);

        vm.prank(V1);
        vm.expectRevert("VR: already registered");
        registry.register{ value: minStake }(SECP_V2, BLS_48, SIG_64, IPPORT_V1);
    }

    function test_register_rejects_duplicate_secp() public {
        vm.prank(V1);
        registry.register{ value: minStake }(SECP_V1, BLS_48, SIG_64, IPPORT_V1);

        vm.prank(V2);
        vm.expectRevert("VR: secp pubkey collision");
        registry.register{ value: minStake }(SECP_V1, BLS_48, SIG_64, IPPORT_V2);
    }

    function test_register_rejects_wrong_length_secp() public {
        vm.prank(V1);
        vm.expectRevert("VR: secp pubkey must be 33 bytes");
        registry.register{ value: minStake }(hex"1111", BLS_48, SIG_64, IPPORT_V1);
    }

    function test_register_rejects_uncompressed_prefix() public {
        // 0x04 is an uncompressed point marker, not a valid compressed key.
        bytes memory bad = hex"041111111111111111111111111111111111111111111111111111111111111111";
        vm.prank(V1);
        vm.expectRevert("VR: secp prefix must be 0x02/0x03");
        registry.register{ value: minStake }(bad, BLS_48, SIG_64, IPPORT_V1);
    }

    function test_register_rejects_same_x_other_parity() public {
        // (x, 02) and (x, 03) are the same key pair: knowing k gives n-k, so
        // one operator could register both if the uniqueness key were the whole
        // 33-byte string.
        vm.prank(V1);
        registry.register{ value: minStake }(SECP_V1, BLS_48, SIG_64, IPPORT_V1);

        vm.prank(V2);
        vm.expectRevert("VR: secp pubkey collision");
        registry.register{ value: minStake }(SECP_V1_ODD, BLS_48, SIG_64, IPPORT_V2);
    }

    function test_registered_key_is_returned_verbatim() public {
        vm.prank(V1);
        registry.register{ value: minStake }(SECP_V1_ODD, BLS_48, SIG_64, IPPORT_V1);

        ValidatorRegistry.Validator memory v = registry.validators(V1);
        assertEq(v.secpPubkey, SECP_V1_ODD, "33-byte key incl. prefix must survive storage");
        assertEq(v.secpPubkey.length, 33);
    }

    function test_register_rejects_invalid_bls_length() public {
        bytes memory bad_bls = hex"0102"; // 2 bytes, must be 48
        vm.prank(V1);
        vm.expectRevert("VR: bls pubkey must be 48 bytes");
        registry.register{ value: minStake }(SECP_V1, bad_bls, SIG_64, IPPORT_V1);
    }

    function test_register_rejects_invalid_sig_length() public {
        bytes memory bad_sig = hex"01"; // 1 byte, must be 64
        vm.prank(V1);
        vm.expectRevert("VR: sig must be 64 bytes");
        registry.register{ value: minStake }(SECP_V1, BLS_48, bad_sig, IPPORT_V1);
    }

    function test_register_rejects_empty_ipport() public {
        vm.prank(V1);
        vm.expectRevert("VR: bad ipPort");
        registry.register{ value: minStake }(SECP_V1, BLS_48, SIG_64, "");
    }

    function test_register_uses_correct_effective_epoch() public {
        vm.roll(EPOCH_LENGTH * 5); // currentEpoch = 5
        vm.prank(V1);
        registry.register{ value: minStake }(SECP_V1, BLS_48, SIG_64, IPPORT_V1);

        ValidatorRegistry.Validator memory v = registry.validators(V1);
        assertEq(v.registeredAtEpoch, 6); // epoch 5 + 1
    }

    // =========================================================================
    // requestExit() / claimExit()
    // =========================================================================

    function test_exit_must_wait_notice_period() public {
        _registerV1();
        vm.roll(EPOCH_LENGTH); // epoch 1, V1 active

        vm.prank(V1);
        registry.requestExit();

        // EXIT_NOTICE_EPOCHS = 2, so exitsAtEpoch = 1 + 2 = 3
        // At epoch 1 or 2, claim must fail
        vm.prank(V1);
        vm.expectRevert("VR: notice period not over");
        registry.claimExit();

        vm.roll(EPOCH_LENGTH * 2); // epoch 2
        vm.prank(V1);
        vm.expectRevert("VR: notice period not over");
        registry.claimExit();

        // At epoch 3, claim succeeds
        vm.roll(EPOCH_LENGTH * 3);
        vm.prank(V1);
        registry.claimExit(); // no revert
    }

    function test_claim_returns_correct_stake() public {
        _registerV1();
        uint256 balanceBefore = V1.balance;

        vm.roll(EPOCH_LENGTH);
        vm.prank(V1);
        registry.requestExit();

        vm.roll(EPOCH_LENGTH * 3);
        vm.prank(V1);
        registry.claimExit();

        // Got back FOUNDER_STAKE = 5_000 ether (MIN_STAKE)
        assertEq(V1.balance, balanceBefore + minStake);
    }

    function test_request_exit_reverts_if_already_exiting() public {
        _registerV1();
        vm.prank(V1);
        registry.requestExit();

        vm.prank(V1);
        vm.expectRevert("VR: already exiting");
        registry.requestExit();
    }

    function test_request_exit_reverts_if_not_registered() public {
        vm.prank(OUTSIDER);
        vm.expectRevert("VR: not registered");
        registry.requestExit();
    }

    // =========================================================================
    // snapshot() — chain runtime entry point
    // =========================================================================

    function test_snapshot_excludes_pending_exits() public {
        _registerV1();
        _registerV2();

        vm.roll(EPOCH_LENGTH); // epoch 1, both active
        (bytes[] memory secps,,,) = registry.snapshot();
        assertEq(secps.length, 2);

        vm.prank(V1);
        registry.requestExit(); // V1 exitsAtEpoch = 3

        // V1 still active in epoch 1 and 2 (until exitsAtEpoch reached)
        (secps,,,) = registry.snapshot();
        assertEq(secps.length, 2);

        vm.roll(EPOCH_LENGTH * 3); // epoch 3 — V1 exits
        (secps,,,) = registry.snapshot();
        assertEq(secps.length, 1);
        assertEq(secps[0], SECP_V2);
    }

    function test_snapshot_includes_active_in_current_epoch() public {
        _registerV1();
        vm.roll(EPOCH_LENGTH);
        _registerV2(); // V2 registers at epoch 1, effective epoch 2
        vm.roll(EPOCH_LENGTH * 2);

        (bytes[] memory secps,,,) = registry.snapshot();
        assertEq(secps.length, 2);
    }

    function test_snapshot_excludes_not_yet_effective() public {
        _registerV1();
        // Still at epoch 0 — V1 effective epoch is 1
        (bytes[] memory secps,,,) = registry.snapshot();
        assertEq(secps.length, 0);
    }

    // =========================================================================
    // slash() — onlySlashManager
    // =========================================================================

    function test_slash_only_callable_by_slash_manager() public {
        _registerV1();
        vm.roll(EPOCH_LENGTH);

        vm.prank(OUTSIDER);
        vm.expectRevert("VR: not slash manager");
        registry.slash(V1, 100 ether, "test");
    }

    function test_slash_reduces_stake() public {
        _registerV1();
        vm.roll(EPOCH_LENGTH);

        uint128 stakeBefore = registry.stakeOf(V1);

        vm.prank(SLASH_MANAGER);
        registry.slash(V1, 1 ether, "minor violation");

        assertEq(registry.stakeOf(V1), stakeBefore - 1 ether);
        assertEq(registry.totalSlashed(), 1 ether);
    }

    function test_slash_force_exits_below_min() public {
        _registerV1();
        vm.roll(EPOCH_LENGTH);

        // Slash enough to drop below MIN_STAKE
        uint128 amt = uint128(minStake - 1 ether);

        vm.prank(SLASH_MANAGER);
        registry.slash(V1, amt, "major fault");

        ValidatorRegistry.Validator memory v = registry.validators(V1);
        // Auto exit triggered: exitsAtEpoch = currentEpoch + EXIT_NOTICE_EPOCHS = 1 + 2 = 3
        assertEq(v.exitsAtEpoch, 3);
        // stake reduced
        assertLt(v.stake, minStake);
    }

    function test_slash_capped_at_current_stake() public {
        _registerV1();
        vm.roll(EPOCH_LENGTH);

        uint128 huge = type(uint128).max;
        vm.prank(SLASH_MANAGER);
        registry.slash(V1, huge, "everything");

        // Stake reduces to 0 (not negative); already MIN_STAKE was deposited
        assertEq(registry.stakeOf(V1), 0);
        assertEq(registry.totalSlashed(), uint256(uint128(minStake)));
    }

    // =========================================================================
    // currentEpoch() / activeValidatorCount() / totalStake()
    // =========================================================================

    function test_currentEpoch_derived_from_block_number() public {
        vm.roll(0);
        assertEq(registry.currentEpoch(), 0);
        vm.roll(EPOCH_LENGTH - 1);
        assertEq(registry.currentEpoch(), 0);
        vm.roll(EPOCH_LENGTH);
        assertEq(registry.currentEpoch(), 1);
        vm.roll(EPOCH_LENGTH * 5);
        assertEq(registry.currentEpoch(), 5);
    }

    function test_totalStake_sum_of_active() public {
        _registerV1();
        _registerV2();
        vm.roll(EPOCH_LENGTH);
        assertEq(registry.totalStake(), minStake * 2);
    }

    // =========================================================================
    // Lifecycle / capacity
    // =========================================================================

    function test_register_rejects_above_max_validators() public {
        // Reduce MAX_VALIDATORS effectively by deploying a fresh ValidatorRegistry
        // and filling to 100. Since MAX_VALIDATORS = 100 hardcoded, generate
        // 100 unique secpPubkeys + addresses
        for (uint256 i = 1; i <= 100; i++) {
            address op = address(uint160(0x10000 + i));
            vm.deal(op, 10_000 ether);
            vm.prank(op);
            registry.register{ value: minStake }(_key(i), BLS_48, SIG_64, "filler:8000");
        }
        // 101st registration must fail
        address op101 = address(0x99999);
        vm.deal(op101, 10_000 ether);
        vm.prank(op101);
        vm.expectRevert("VR: registry full");
        registry.register{ value: minStake }(_key(101), BLS_48, SIG_64, "filler:8000");
    }

    function test_full_lifecycle_register_serve_exit() public {
        // 1. Register at epoch 0
        _registerV1();
        ValidatorRegistry.Validator memory v = registry.validators(V1);
        assertEq(v.registeredAtEpoch, 1);

        // 2. Become active at epoch 1, serve through epochs 1-4
        vm.roll(EPOCH_LENGTH);
        assertEq(registry.activeValidatorCount(), 1);

        vm.roll(EPOCH_LENGTH * 4);
        assertEq(registry.activeValidatorCount(), 1);

        // 3. Request exit at epoch 4 — exitsAtEpoch = 6
        vm.prank(V1);
        registry.requestExit();
        v = registry.validators(V1);
        assertEq(v.exitsAtEpoch, 6);

        // 4. Still active in epochs 4 and 5
        assertEq(registry.activeValidatorCount(), 1);
        vm.roll(EPOCH_LENGTH * 5);
        assertEq(registry.activeValidatorCount(), 1);

        // 5. Inactive at epoch 6
        vm.roll(EPOCH_LENGTH * 6);
        assertEq(registry.activeValidatorCount(), 0);

        // 6. Claim stake
        uint256 balBefore = V1.balance;
        vm.prank(V1);
        registry.claimExit();
        assertEq(V1.balance, balBefore + minStake);
    }

    function test_register_then_slash_then_exit_full_flow() public {
        // Register with minStake + 100 so that after the 100 slash the stake
        // still equals MIN_STAKE and slash's below-min auto-exit does NOT
        // fire — this exercises the voluntary requestExit path.
        vm.prank(V1);
        registry.register{ value: minStake + 100 ether }(SECP_V1, BLS_48, SIG_64, IPPORT_V1);
        vm.roll(EPOCH_LENGTH);

        // Slash 100 MTC
        vm.prank(SLASH_MANAGER);
        registry.slash(V1, 100 ether, "test slash");
        assertEq(registry.stakeOf(V1), uint128(minStake));
        assertEq(registry.totalSlashed(), 100 ether);

        // V1 voluntarily exits
        vm.prank(V1);
        registry.requestExit();

        vm.roll(EPOCH_LENGTH * 3);
        uint256 balBefore = V1.balance;
        vm.prank(V1);
        registry.claimExit();
        // Got back remaining stake (the slashed 100 is burned)
        assertEq(V1.balance, balBefore + minStake);
    }

    // =========================================================================
    // Receive/fallback
    // =========================================================================

    function test_receive_reverts() public {
        vm.prank(V1);
        vm.expectRevert("VR: use register() to stake");
        (bool ok,) = address(registry).call{ value: 1 ether }("");
        ok; // expectRevert asserts the revert; under modern forge ok reads true here
    }

    function test_fallback_reverts() public {
        vm.prank(V1);
        vm.expectRevert("VR: invalid call");
        (bool ok,) = address(registry).call{ value: 0 }(abi.encodeWithSignature("nonexistent()"));
        ok; // expectRevert asserts the revert; under modern forge ok reads true here
    }

    // =========================================================================
    // Helpers
    // =========================================================================

    function _registerV1() internal {
        vm.prank(V1);
        registry.register{ value: minStake }(SECP_V1, BLS_48, SIG_64, IPPORT_V1);
    }

    function _registerV2() internal {
        vm.prank(V2);
        registry.register{ value: minStake }(SECP_V2, BLS_48, SIG_64, IPPORT_V2);
    }

    /// @dev A distinct 33-byte compressed key per seed (prefix 0x02 || x).
    function _key(uint256 seed) internal pure returns (bytes memory) {
        return abi.encodePacked(bytes1(0x02), bytes32(seed));
    }
}
