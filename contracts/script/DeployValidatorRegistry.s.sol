// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import "../src/ValidatorRegistry.sol";

/**
 * @title DeployValidatorRegistry
 * @notice Deploy ValidatorRegistry at mainnet/testnet genesis
 * @dev C4 设计稿 Phase 1 见 deploy/C4-VALIDATOR-REGISTRY-DESIGN.md
 *
 * Usage:
 *   FOUNDRY_PRIVATE_KEY=0x... \
 *   EPOCH_LENGTH=50000 \
 *   SLASH_MANAGER=0x... \
 *   forge script DeployValidatorRegistry \
 *     --rpc-url http://43.103.2.62:8545 \
 *     --broadcast
 *
 * Mainnet defaults:
 *   EPOCH_LENGTH=50000  (matches Monad testnet, ~5.5h @ 0.4s/block)
 *   SLASH_MANAGER       SlashManager.sol 部署后地址(需先部署)
 *
 * 部署后下一步:
 *   1. 记录 deploy address
 *   2. 跑 BootstrapValidators 注册 validator-1
 *   3. 改 monad-chain-config Rust 端读 storage 替代 validators.toml
 *   4. epoch_length 从 1_000_000 回归到 EPOCH_LENGTH 值
 */
contract DeployValidatorRegistry is Script {
    function run() external returns (ValidatorRegistry registry) {
        uint256 epochLength = vm.envOr("EPOCH_LENGTH", uint256(50_000));
        address slashManager = vm.envAddress("SLASH_MANAGER");

        require(epochLength > 0, "EPOCH_LENGTH must be positive");
        require(slashManager != address(0), "SLASH_MANAGER must be set");

        uint256 deployerKey = vm.envUint("FOUNDRY_PRIVATE_KEY");
        address deployer = vm.addr(deployerKey);

        console.log("=== DeployValidatorRegistry ===");
        console.log("Deployer:    ", deployer);
        console.log("EPOCH_LENGTH:", epochLength);
        console.log("SlashManager:", slashManager);
        console.log("");

        vm.startBroadcast(deployerKey);
        registry = new ValidatorRegistry(epochLength, slashManager);
        vm.stopBroadcast();

        console.log("ValidatorRegistry deployed:", address(registry));
        console.log("MIN_STAKE:                  ", registry.MIN_STAKE() / 1 ether, "MTC");
        console.log("FOUNDER_STAKE:              ", registry.FOUNDER_STAKE() / 1 ether, "MTC");
        console.log("EXIT_NOTICE_EPOCHS:         ", registry.EXIT_NOTICE_EPOCHS());
        console.log("MAX_VALIDATORS:             ", registry.MAX_VALIDATORS());
        console.log("");
        console.log("Next: forge script BootstrapValidators \\");
        console.log("        --rpc-url $RPC_URL --broadcast");
        console.log("      with REGISTRY_ADDRESS=", address(registry));
    }
}
