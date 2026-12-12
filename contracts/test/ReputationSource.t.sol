// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import { Test } from "forge-std/Test.sol";
import { AgentRegistry } from "../src/AgentRegistry.sol";
import { ReputationOracle } from "../src/ReputationOracle.sol";

/**
 * @title Where does an Agent's reputation come from? (M-13)
 * @dev Two contracts answer "what is this Agent's reputation?":
 *
 *      - `AgentRegistry.AgentInfo.reputation` — what the 0x1004 registration
 *        oracle decodes and the C++ execution layer copies into
 *        `AgentStateTable`, i.e. what `0x0101.getReputation` returns;
 *      - `ReputationOracle.getReputation()` — the score the task/reward
 *        contracts use, defaulting to `DEFAULT_REPUTATION` for an Agent that
 *        was never scored.
 *
 *      They must agree at registration: a fresh Agent is 500 in both. That is
 *      the fix this file pins. They are *not* kept in sync afterwards —
 *      `ReputationOracle.updateReputation` does not write back to the registry
 *      and the registry is not an authorized scorer — so `0x1004` carries a
 *      registration-time snapshot. Making that snapshot live is the write-back
 *      step of M-13; when it lands, extend this file rather than deleting the
 *      last test, which documents why they can drift today.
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
    bytes32 internal agentId = keccak256("agent/m13-reputation");

    function setUp() public {
        registry = new AgentRegistry();
        reputation = new ReputationOracle(address(registry));
        vm.deal(wallet, 20_000 ether);
        vm.prank(wallet);
        registry.registerAgent{ value: 500 ether }(agentId);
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

    /// The constant in the registry must be the same value the oracle defaults
    /// to. They are independent declarations, so this is the drift guard.
    function testRegistryInitialReputationEqualsOracleDefault() public view {
        assertEq(registry.INITIAL_REPUTATION(), reputation.DEFAULT_REPUTATION());
        assertEq(registry.INITIAL_REPUTATION(), DEFAULT_REPUTATION);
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

    /// Why the two values can still diverge after registration: scoring writes
    /// only go to the oracle, and the registry is not an authorized scorer, so
    /// nothing makes the registry copy follow. This is the motivation for the
    /// write-back step, not an endorsement of the drift.
    function testScoringDoesNotReachTheRegistryYet() public {
        reputation.updateReputation(agentId, 620);

        assertEq(reputation.getReputation(agentId), 620, "oracle moved");
        assertEq(
            registry.getAgent(agentId).reputation,
            DEFAULT_REPUTATION,
            "registry is still the registration-time snapshot"
        );
        assertFalse(
            reputation.isAuthorizedCaller(address(registry)),
            "AgentRegistry is not a scoring writer"
        );
        assertTrue(reputation.isAuthorizedCaller(address(this)), "deployer is an authorized scorer");
    }
}
