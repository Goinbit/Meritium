// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import { Test } from "forge-std/Test.sol";
import { AgentRegistry } from "../src/AgentRegistry.sol";
import { ReputationOracle } from "../src/ReputationOracle.sol";

/**
 * @title Where does an Agent's reputation come from? (M-13 / M-13b)
 * @dev Two contracts answer "what is this Agent's reputation?":
 *
 *      - `AgentRegistry.AgentInfo.reputation` — what the 0x1004 registration
 *        oracle decodes and the C++ execution layer copies into
 *        `AgentStateTable`, i.e. what `0x0101.getReputation` returns;
 *      - `ReputationOracle.getReputation()` — the score the task/reward
 *        contracts use, defaulting to `DEFAULT_REPUTATION` for an Agent that
 *        was never scored.
 *
 *      They agree at registration: a fresh Agent is 500 in both. And they now
 *      stay in sync: `ReputationOracle.updateReputation` /
 *      `batchUpdateReputation` / `applyReputationDecay` mirror the clamped
 *      live score into `AgentRegistry.setReputation`, which only the
 *      owner-authorized reputation writer may call. If the writer role is not
 *      configured, scoring reverts instead of silently leaving the snapshot
 *      stale.
 *
 *      This file pins both halves: the registration-time value, and that every
 *      oracle write reaches the registry word the 0x1004 decoder reads.
 */
contract ReputationSourceTest is Test {
    /// `ReputationOracle.DEFAULT_REPUTATION` — the score of a never-scored Agent.
    uint256 internal constant DEFAULT_REPUTATION = 500;

    /// `ReputationOracle._reputations` — `mapping(bytes32 => uint256)`.
    uint256 internal constant SLOT_REPUTATIONS = 2;

    /// `AgentInfo.reputation` inside `_agents` (see AgentRegistryLayout.t.sol).
    uint256 internal constant SLOT_AGENTS = 1;
    uint256 internal constant OFF_REPUTATION = 2;

    AgentRegistry internal registry;
    ReputationOracle internal reputation;
    address internal wallet = address(0xA11CE);
    address internal wallet2 = address(0xA11CF);
    bytes32 internal agentId = keccak256("agent/m13-reputation");
    bytes32 internal agentId2 = keccak256("agent/m13-reputation-2");

    function setUp() public {
        registry = new AgentRegistry();
        reputation = new ReputationOracle(address(registry));
        registry.setReputationWriter(address(reputation), true);

        vm.deal(wallet, 20_000 ether);
        vm.prank(wallet);
        registry.registerAgent{ value: 500 ether }(agentId);
    }

    function _registerSecondAgent() internal {
        vm.deal(wallet2, 20_000 ether);
        vm.prank(wallet2);
        registry.registerAgent{ value: 500 ether }(agentId2);
    }

    /// The value the chain writes at registration and the value the oracle
    /// serves for the same Agent are the same number. The old registry code
    /// wrote 0 here, which made `0x0101.getReputation` report 0 forever and
    /// made every `requireReputation` gate in the Skill reject a fresh Agent.
    function testFreshAgentHasOneOnChainReputation() public view {
        bytes32 agentWord = vm.load(
            address(registry),
            bytes32(uint256(keccak256(abi.encode(agentId, bytes32(SLOT_AGENTS)))) + OFF_REPUTATION)
        );

        assertEq(uint256(agentWord), DEFAULT_REPUTATION, "registry word carries the default score");
        assertEq(registry.getAgent(agentId).reputation, DEFAULT_REPUTATION, "getter agrees");
        assertEq(reputation.getReputation(agentId), DEFAULT_REPUTATION, "oracle agrees");
    }

    /// The constants in the registry must be the same values the oracle uses.
    /// They are independent declarations, so this is the drift guard.
    function testRegistryReputationConstantsMatchOracle() public view {
        assertEq(registry.INITIAL_REPUTATION(), reputation.DEFAULT_REPUTATION());
        assertEq(registry.INITIAL_REPUTATION(), DEFAULT_REPUTATION);
        assertEq(registry.MAX_REPUTATION(), reputation.MAX_REPUTATION());
    }

    /// Layout facts a decoder would need if it ever read the oracle instead of
    /// the registry (the option that was rejected — see M-13): slot 0 is OZ
    /// `_owner`, slot 1 is `agentRegistry`, slot 2 is `_reputations`, and the
    /// 500 is a Solidity default rather than stored data.
    function testReputationOracleLayoutIsWhatADecoderWouldAssume() public view {
        bytes32 slot0 = vm.load(address(reputation), bytes32(uint256(0)));
        bytes32 slot1 = vm.load(address(reputation), bytes32(uint256(1)));
        bytes32 slot2 = vm.load(address(reputation), bytes32(uint256(2)));

        assertEq(address(uint160(uint256(slot0))), address(this), "slot 0 must be _owner");
        assertEq(
            address(uint160(uint256(slot1))), address(registry), "slot 1 must be agentRegistry"
        );
        assertEq(uint256(slot2), 0, "slot 2 is an empty mapping, not a scalar");

        uint256 entry = uint256(keccak256(abi.encode(agentId, bytes32(SLOT_REPUTATIONS))));
        assertEq(vm.load(address(reputation), bytes32(entry)), bytes32(0), "never written");
    }

    /// M-13b write-through: scoring now moves the registry word, the getter,
    /// and the oracle together. The registry word is what the 0x1004 decoder
    /// reads, so the next snapshot emitted cannot be stale.
    function testScoringWritesThroughToTheRegistry() public {
        reputation.updateReputation(agentId, 620);

        bytes32 agentWord = vm.load(
            address(registry),
            bytes32(uint256(keccak256(abi.encode(agentId, bytes32(SLOT_AGENTS)))) + OFF_REPUTATION)
        );

        assertEq(reputation.getReputation(agentId), 620, "oracle moved");
        assertEq(registry.getAgent(agentId).reputation, 620, "registry getter followed");
        assertEq(uint256(agentWord), 620, "registry storage word followed");
        assertTrue(registry.isReputationWriter(address(reputation)), "oracle is the writer");
    }

    /// The mirrored value is the clamped one, not the raw input.
    function testClampedScoreIsWhatGetsMirrored() public {
        reputation.updateReputation(agentId, 2000);
        assertEq(reputation.getReputation(agentId), 1000, "oracle clamps high");
        assertEq(registry.getAgent(agentId).reputation, 1000, "registry mirrors clamped high");

        reputation.updateReputation(agentId, 0);
        assertEq(reputation.getReputation(agentId), 0, "oracle accepts zero");
        assertEq(registry.getAgent(agentId).reputation, 0, "registry mirrors zero");
    }

    /// Batch updates mirror every valid entry, and skip unknown IDs without
    /// leaving a half-written registry entry.
    function testBatchUpdateWritesThrough() public {
        _registerSecondAgent();
        bytes32[] memory ids = new bytes32[](3);
        uint256[] memory scores = new uint256[](3);
        ids[0] = agentId;
        scores[0] = 700;
        ids[1] = bytes32(uint256(999));
        scores[1] = 123;
        ids[2] = agentId2;
        scores[2] = 300;

        reputation.batchUpdateReputation(ids, scores);

        assertEq(registry.getAgent(agentId).reputation, 700, "first agent mirrored");
        assertEq(registry.getAgent(agentId2).reputation, 300, "second agent mirrored");
        assertEq(reputation.getReputation(agentId), 700, "oracle first");
        assertEq(reputation.getReputation(agentId2), 300, "oracle second");
    }

    /// Decay is also a reputation write and must reach the registry.
    function testDecayWritesThrough() public {
        reputation.updateReputation(agentId, 600);
        vm.warp(block.timestamp + 31 days);
        reputation.applyReputationDecay(agentId);

        assertEq(reputation.getReputation(agentId), 594, "1% decay on oracle");
        assertEq(registry.getAgent(agentId).reputation, 594, "1% decay mirrored to registry");
    }

    /// Fail loud, not stale: with the writer role removed, scoring reverts and
    /// neither side moves. This is why deployment scripts must call
    /// `setReputationWriter(reputationOracle, true)`.
    function testUnwiredOracleRevertsInsteadOfSilentlyDrifting() public {
        registry.setReputationWriter(address(reputation), false);

        vm.expectRevert("AgentRegistry: unauthorized reputation writer");
        reputation.updateReputation(agentId, 620);

        assertEq(reputation.getReputation(agentId), DEFAULT_REPUTATION, "oracle rolled back");
        assertEq(registry.getAgent(agentId).reputation, DEFAULT_REPUTATION, "registry unchanged");
        assertTrue(reputation.isAuthorizedCaller(address(this)), "deployer is still a scorer");
    }
}
