// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import { Script, console } from "forge-std/Script.sol";
import { ValidatorRegistry } from "../src/ValidatorRegistry.sol";

/**
 * @title RegisterValidator47
 * @notice C4 + Option B 迁移阶段 B3:把 validator-2 (47.82.156.191) 的 standby 身份注册到
 * ValidatorRegistry
 * @dev BootstrapValidators.s.sol 已经注册 V1 (43.103.2.62) by founder wallet — operator slot
 * taken。
 *      V2 必须用一个未占 operator slot 的 wallet 调 register(),且需要 ≥15K MTC
 * stake。
 *
 * Usage:
 *   FOUNDRY_PRIVATE_KEY=0x... \
 *   REGISTRY_ADDRESS=0xf99b129B2732753fD158eE60Ca622448d46Bd10b \
 *   forge script RegisterValidator47 \
 *     --rpc-url http://43.103.2.62:8545 \
 *     --broadcast --slow --legacy
 *
 * 47-standby 身份(预 staged 在 /root/devnet/validator-standby/ on 47.82.156.191):
 *   secp pubkey:  0x023994a4b7c22fb7761564634d3a5dbcf211119e0da2fd71d11db8fae0743b6c91
 *   BLS pubkey:
 * 0x950f9fd757f877e077c3e4f2af7eea4cfc507eb3d65adefcd18e04833e4673a95cecbb33a36f25796acea83fb7ae46ae
 *   NameRecord:   47.82.156.191:8000, auth=8001, seq=0
 *   sig (65B):
 * 6b6ae14453c724ad5ff2c25bba8ba7d259cc4b2d6f7e92e9f4c1d0be12c516e955655c5877c84b321edeb3a7e6a57d2f0c7923a3360200f838b49c066388709300
 */
contract RegisterValidator47 is Script {
    address payable internal registryAddr;
    ValidatorRegistry internal registry;

    function setUp() public {
        registryAddr = payable(vm.envAddress("REGISTRY_ADDRESS"));
        registry = ValidatorRegistry(registryAddr);
    }

    /// @dev 47-standby secp pubkey, prefix-stripped (0x02 dropped per BootstrapValidators
    /// convention) 原 33B: 0x023994a4b7c22fb7761564634d3a5dbcf211119e0da2fd71d11db8fae0743b6c91
    /// 去 prefix: 0x3994a4b7c22fb7761564634d3a5dbcf211119e0da2fd71d11db8fae0743b6c91
    bytes32 internal constant V2_SECP =
        0x3994a4b7c22fb7761564634d3a5dbcf211119e0da2fd71d11db8fae0743b6c91;

    /// @dev 47-standby BLS12-381 pubkey (48 bytes)
    bytes internal constant V2_BLS =
        hex"950f9fd757f877e077c3e4f2af7eea4cfc507eb3d65adefcd18e04833e4673a95cecbb33a36f25796acea83fb7ae46ae";

    /// @dev 47-standby NameRecord signature (64 bytes — last 0x00 recovery byte stripped per
    /// contract sig.length==64 requirement) 完整 65B:
    /// 6b6ae14453c724ad5ff2c25bba8ba7d259cc4b2d6f7e92e9f4c1d0be12c516e955655c5877c84b321edeb3a7e6a57d2f0c7923a3360200f838b49c066388709300
    /// 去 recovery:
    /// 6b6ae14453c724ad5ff2c25bba8ba7d259cc4b2d6f7e92e9f4c1d0be12c516e955655c5877c84b321edeb3a7e6a57d2f0c7923a3360200f838b49c0663887093
    bytes internal constant V2_NAMEREC =
        hex"6b6ae14453c724ad5ff2c25bba8ba7d259cc4b2d6f7e92e9f4c1d0be12c516e955655c5877c84b321edeb3a7e6a57d2f0c7923a3360200f838b49c0663887093";

    string internal constant V2_IPPORT = "47.82.156.191:8000";

    function run() external {
        require(registryAddr != address(0), "REGISTRY_ADDRESS unset");

        uint256 v2OperatorKey = vm.envUint("FOUNDRY_PRIVATE_KEY");
        address v2Operator = vm.addr(v2OperatorKey);

        console.log("=== RegisterValidator47 ===");
        console.log("Registry:", registryAddr);
        console.log("V2 operator wallet:", v2Operator);
        console.log("FOUNDER_STAKE:", registry.FOUNDER_STAKE());
        console.log("V2 operator balance:", v2Operator.balance);
        require(v2Operator.balance >= registry.FOUNDER_STAKE(), "V2 operator needs >= 15,000 MTC");

        uint256 currentEpochBefore = registry.currentEpoch();
        uint256 activeBefore = registry.activeValidatorCount();
        console.log("Current epoch (before):", currentEpochBefore);
        console.log("Active validators (before):", activeBefore);

        vm.startBroadcast(v2OperatorKey);

        registry.register{ value: registry.FOUNDER_STAKE() }(V2_SECP, V2_BLS, V2_NAMEREC, V2_IPPORT);

        vm.stopBroadcast();

        console.log("");
        console.log("V2 (47.82.156.191) registered:");
        console.log("  operator:        ", v2Operator);
        console.log("  secpPubkey:      0x3994...6c91");
        console.log("  ipPort:          ", V2_IPPORT);
        console.log("  effectiveAtEpoch:", registry.validators(v2Operator).registeredAtEpoch);
        console.log("Active validators (after):", registry.activeValidatorCount());

        console.log("");
        console.log("Next:");
        console.log(
            "  - 47 will join active set at epoch",
            registry.validators(v2Operator).registeredAtEpoch
        );
        console.log("  - Until then chain runs single-validator (43 only)");
        console.log("  - At next epoch boundary BFT will request 2/2 quorum from {43, 47}");
        console.log(
            "  - REQUIRED before that: 47 must be running with synced ledger + triedb + bootstrap to 43"
        );
    }
}
