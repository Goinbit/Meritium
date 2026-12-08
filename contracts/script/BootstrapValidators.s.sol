// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import { Script, console } from "forge-std/Script.sol";
import { ValidatorRegistry } from "../src/ValidatorRegistry.sol";

/**
 * @title BootstrapValidators
 * @notice 创世后第一笔交易 — 把 5 个创始 validator 注册到 ValidatorRegistry
 * @dev C4 设计稿 Phase 2:见 deploy/C4-VALIDATOR-REGISTRY-DESIGN.md §5.2
 *
 * Usage:
 *   FOUNDRY_PRIVATE_KEY=0x... \
 *   REGISTRY_ADDRESS=0x... \
 *   forge script BootstrapValidators \
 *     --rpc-url http://43.103.2.62:8545 \
 *     --broadcast
 *
 * 必须的 env vars:
 *   REGISTRY_ADDRESS    — 部署后的 ValidatorRegistry 合约地址
 *   FOUNDRY_PRIVATE_KEY — 调用者私钥(必须有 ≥ 5 × FOUNDER_STAKE = 75,000 MTC)
 *
 * 真实公钥来源:
 *   - validator-1:   /root/devnet/validator-1/config/{id-bls,id-secp,node.toml}
 *   - validator-2~5: 待 C5 招募完成时由各 validator 自己 register(),不走此脚本
 *
 * 当前状态:
 *   只有 validator-1 (43.103.2.62) 有真实 BLS+secp 密钥。其余 4 个"创始人"
 *   实际是 Agent 钱包地址(EOA),没有 validator role。当 C5 招募完成后,
 *   每个种子 validator 自己生成密钥并调 register(),不走 bootstrap 脚本。
 *
 *   因此本脚本现状:**只 register validator-1**,其余 4 个标记 TODO 注释。
 *   完整 5+ founder + 10 seed = 15 mainnet 上线时,各自调 register() 累计达成。
 */
contract BootstrapValidators is Script {
    // =========================================================================
    // Configuration — load from env
    // =========================================================================

    address payable internal registryAddr;
    ValidatorRegistry internal registry;

    function setUp() public {
        registryAddr = payable(vm.envAddress("REGISTRY_ADDRESS"));
        registry = ValidatorRegistry(registryAddr);
    }

    // =========================================================================
    // validator-1 (43.103.2.62) — 现有 testnet 唯一 validator
    // 公钥从 monad-keystore recover 命令导出(见 ssh root@43 验证)
    // NameRecord 用 sign-name-record 工具(见 monad-peer-discovery/examples)
    // =========================================================================

    /// @dev validator-1 secp pubkey — the full 33-byte compressed key.
    /// The registry stores all 33 bytes because that is the BFT node_id;
    /// stripping the 0x02/0x03 prefix loses the parity bit and no amount of
    /// local configuration can put it back on a machine that lacks the key.
    bytes internal constant V1_SECP =
        hex"026fd7084518248779cea9c70c42da20d9f416c1918a519ac37fadb9eadf0175cd";

    /// @dev validator-1 BLS12-381 pubkey (48 bytes)
    bytes internal constant V1_BLS =
        hex"8a8db203d0433654f37aaa845b043e478b249cb7599149648fc9976c0073db2622d407af0d6f351519f024e07c61516c";

    /// @dev validator-1 NameRecord signature (64 bytes,address=43.103.2.62:8000, auth=8001)
    /// 注: testnet 当前用 0.0.0.0:8000 sig;主网换 43.103.2.62:8000 之前需要重签
    /// TODO 主网启动: 重签为 43.103.2.62:8000 的 NameRecord
    bytes internal constant V1_NAMEREC_PLACEHOLDER =
        hex"0458f7db234382dad1d223503fa26e25bfa691c1c3f74534b90a4d3ac386752347e991295fcdfb959ded046b775a2e651e3be62ee8f062f6ab0e339d26dcfae6";

    string internal constant V1_IPPORT = "43.103.2.62:8000";

    // =========================================================================
    // Run
    // =========================================================================

    function run() external {
        require(registryAddr != address(0), "REGISTRY_ADDRESS unset");

        uint256 founderKey = vm.envUint("FOUNDRY_PRIVATE_KEY");
        address founder = vm.addr(founderKey);

        console.log("=== BootstrapValidators ===");
        console.log("Registry:", registryAddr);
        console.log("Founder operator:", founder);
        console.log("Required: 1 x FOUNDER_STAKE =", registry.FOUNDER_STAKE());
        console.log("Founder balance:", founder.balance);
        require(founder.balance >= registry.FOUNDER_STAKE(), "founder needs >= 15,000 MTC");

        // === 注册 validator-1 ===
        vm.startBroadcast(founderKey);

        registry.register{ value: registry.FOUNDER_STAKE() }(
            V1_SECP, V1_BLS, V1_NAMEREC_PLACEHOLDER, V1_IPPORT
        );

        vm.stopBroadcast();

        console.log("validator-1 registered:");
        console.log("  secpPubkey: 0x6fd7...75cd");
        console.log("  ipPort:    ", V1_IPPORT);
        console.log("  effectiveAtEpoch:", registry.validators(founder).registeredAtEpoch);

        // === 验证 active count ===
        uint256 active = registry.activeValidatorCount();
        console.log("Active validators (should be 1 after this):", active);

        // === 提示后续 ===
        console.log("");
        console.log("Next:");
        console.log("  - 4 more founders + 10 seed validators must register() themselves");
        console.log(
            "  - Each calls register() with own keypair + 5,000 (seed) or 15,000 (founder) MTC"
        );
        console.log("  - Mainnet target: 15+ active validators");
        console.log("  - C5 recruitment templates: fundraising/02-seed-validator-recruitment.md");
    }
}
