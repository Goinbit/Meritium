// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import { Test } from "forge-std/Test.sol";
import { AgentRegistry } from "../src/AgentRegistry.sol";
import { IAgentRegistry } from "../src/interfaces/IAgentRegistry.sol";

/**
 * @title AgentRegistry raw storage layout (M-13)
 * @dev The Rust 0x1004 registration oracle reads `AgentRegistry` storage
 *      directly instead of calling the ABI:
 *
 *        chain/meritium-node/src/agent_registration_oracle.rs
 *
 *      It assumes `_agents` is slot 1, `_agentIds` is slot 3, and inside
 *      `AgentInfo` that wallet+tier share one packed word, reputation is a
 *      full word at base+2, and registeredAt+isActive share a word at base+4.
 *
 *      `deploy/scripts/check-agent-registry-layout.sh` compares those
 *      constants with `forge inspect`. This test covers the other half: it
 *      registers an Agent through the public API and decodes the exact words
 *      the oracle would read, then checks them against the contract getters.
 *      If the struct or the inherited OZ slots move, one of the two fails.
 */
contract AgentRegistryLayoutTest is Test {
    uint256 internal constant SLOT_AGENTS = 1;
    uint256 internal constant SLOT_AGENT_IDS = 3;
    uint256 internal constant OFF_WALLET_TIER = 1;
    uint256 internal constant OFF_REPUTATION = 2;
    uint256 internal constant OFF_REGISTRATION = 4;

    AgentRegistry internal registry;
    address internal wallet = address(0xA11CE);
    bytes32 internal agentId = keccak256("agent/m13");

    function setUp() public {
        registry = new AgentRegistry();
        vm.deal(wallet, 20_000 ether);
        vm.prank(wallet);
        registry.registerAgent{ value: 500 ether }(agentId);
    }

    function agentsSlot(bytes32 id) internal pure returns (uint256) {
        return uint256(keccak256(abi.encode(id, bytes32(SLOT_AGENTS))));
    }

    function testSlotZeroIsOwnableNotAgentStorage() public view {
        // The dead decoder read `_agents` from slot 0, which is OZ's `_owner`.
        // Keep that visible: if this ever changes, the old constants would
        // silently start "working" for the wrong reason.
        bytes32 slotZero = vm.load(address(registry), bytes32(uint256(0)));
        assertEq(address(uint160(uint256(slotZero))), address(this), "slot 0 must be _owner");
    }

    function testRegisteredAgentDecodesFromTheOraclesWords() public {
        uint256 base = agentsSlot(agentId);

        bytes32 walletWord = vm.load(address(registry), bytes32(base + OFF_WALLET_TIER));
        bytes32 reputationWord = vm.load(address(registry), bytes32(base + OFF_REPUTATION));
        bytes32 registrationWord = vm.load(address(registry), bytes32(base + OFF_REGISTRATION));

        // Exactly the offsets the Rust decoder applies.
        address decodedWallet = address(uint160(uint256(walletWord)));
        uint8 decodedTier = uint8(uint256(walletWord) >> 160); // byte 11
        uint256 decodedReputation = uint256(reputationWord);
        uint64 decodedRegisteredAt = uint64(uint256(registrationWord)); // bytes 24..32
        bool decodedActive = uint8(uint256(registrationWord) >> 64) != 0; // byte 23

        IAgentRegistry.AgentInfo memory info = registry.getAgent(agentId);
        assertEq(decodedWallet, info.masterWallet, "wallet");
        assertEq(decodedWallet, wallet, "wallet is the registering account");
        assertEq(decodedTier, info.tier, "tier");
        assertEq(decodedTier, 1, "500 MTC stake is Tier 1");
        assertEq(decodedReputation, info.reputation, "reputation");
        assertEq(decodedRegisteredAt, info.registeredAt, "registeredAt");
        assertEq(decodedActive, info.isActive, "isActive");
        assertTrue(decodedActive, "freshly registered Agent must be active");
        assertGt(decodedRegisteredAt, 0, "registeredAt must be non-zero");
    }

    function testAgentIdsArrayIsAtSlotThree() public {
        assertEq(
            uint256(vm.load(address(registry), bytes32(SLOT_AGENT_IDS))),
            1,
            "_agentIds.length at slot 3"
        );
        bytes32 element = vm.load(address(registry), keccak256(abi.encode(uint256(SLOT_AGENT_IDS))));
        assertEq(element, agentId, "_agentIds[0] at keccak256(slot 3)");
    }

    function testReputationWordIsTheFieldTheContractServes() public {
        // The contract never writes a non-zero reputation: `registerAgent`
        // stores 0 and nothing else touches the field (ReputationOracle keeps
        // its own score). A live 0x1004 would therefore carry reputation 0,
        // which is blocker M-13. This test pins that starting state and proves
        // base+2 is nevertheless the right word, so a future writer only has
        // to store the score where the getter already reads it.
        uint256 base = agentsSlot(agentId);
        assertEq(uint256(vm.load(address(registry), bytes32(base + OFF_REPUTATION))), 0);
        assertEq(registry.getAgent(agentId).reputation, 0);

        vm.store(address(registry), bytes32(base + OFF_REPUTATION), bytes32(uint256(500)));
        assertEq(registry.getAgent(agentId).reputation, 500, "base+2 is AgentInfo.reputation");
    }
}
