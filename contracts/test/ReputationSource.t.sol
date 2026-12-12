// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import { Test } from "forge-std/Test.sol";
import { AgentRegistry } from "../src/AgentRegistry.sol";
import { ReputationOracle } from "../src/ReputationOracle.sol";

/**
 * @title Where does an Agent's reputation come from? (M-13)
 * @dev M-13 wires the 0x1004 registration system transaction to live
 *      `AgentRegistry` storage. The oracle decodes `AgentInfo.reputation`
 *      (full word at base+2) and the C++ execution layer copies whatever is in
 *      the transaction into `AgentStateTable`, which is what `0x0101
 *      .getReputation` reads back.
 *
 *      There is a second, canonical reputation store on chain:
 *      `ReputationOracle`, whose `getReputation()` returns 500 for an Agent
 *      that was never scored.
 *
 *      This test pins the disagreement instead of hiding it: for a freshly
 *      registered Agent the registry says 0 and the oracle says 500, so a live
 *      0x1004 would make the precompile report 0 while the DAO-facing contract
 *      reports 500. Deciding which value wins is the open product decision in
 *      `deploy/MAINNET_BLOCKERS.md` M-13; when it is made, update this test to
 *      assert the chosen behaviour (it must not keep asserting the split).
 *
 *      It also pins the layout facts that decision will depend on, so a
 *      storage change to `ReputationOracle` fails here rather than in a
 *      decoder nobody runs.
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

    function testFreshAgentHasTwoDifferentOnChainReputations() public view {
        bytes32 agentWord = vm.load(
            address(registry),
            bytes32(uint256(keccak256(abi.encode(agentId, bytes32(SLOT_AGENTS)))) + OFF_REPUTATION)
        );

        // What the 0x1004 oracle would carry into AgentStateTable, and therefore
        // what `0x0101.getReputation` would return.
        assertEq(uint256(agentWord), 0, "registry reputation is written once as 0");

        // What the canonical reputation contract returns for the same Agent.
        assertEq(
            reputation.getReputation(agentId),
            DEFAULT_REPUTATION,
            "ReputationOracle serves the 500 default for a never-scored Agent"
        );
    }

    function testReputationOracleStorageLayoutIsWhatTheDecoderWouldAssume() public view {
        bytes32 slot0 = vm.load(address(reputation), bytes32(uint256(0)));
        bytes32 slot1 = vm.load(address(reputation), bytes32(uint256(1)));
        bytes32 slot2 = vm.load(address(reputation), bytes32(uint256(2)));

        // Ownable._owner at slot 0; agentRegistry (immutable-like state var) at
        // slot 1 as an address; _reputations is the first mapping at slot 2.
        assertEq(address(uint160(uint256(slot0))), address(this), "slot 0 must be _owner");
        assertEq(
            address(uint160(uint256(slot1))), address(registry), "slot 1 must be agentRegistry"
        );
        assertEq(uint256(slot2), 0, "slot 2 is an empty mapping, not a scalar");

        // If an oracel chose to read ReputationOracle instead of the registry,
        // it would need this key: keccak256(agentId . slot 2).
        uint256 entry = uint256(keccak256(abi.encode(agentId, bytes32(SLOT_REPUTATIONS))));
        assertEq(vm.load(address(reputation), bytes32(entry)), bytes32(0), "never written");

        // ...and the 500 is not stored anywhere: it is a Solidity default in
        // `_getEffectiveReputation`, so an off-chain reader must replicate it.
        assertEq(DEFAULT_REPUTATION, 500);
    }

    /// The registration transaction carries the reputation, so "which source"
    /// is a choice made by whoever builds the 0x1004 entry — not something the
    /// execution layer can fix later.
    function testRegistrationReputationIsCarriedInTheTransactionNotDerived() public view {
        // The registry has no writer for the field, so it is constant 0 today...
        bytes32 agentWord = vm.load(
            address(registry),
            bytes32(uint256(keccak256(abi.encode(agentId, bytes32(SLOT_AGENTS)))) + OFF_REPUTATION)
        );
        assertEq(uint256(agentWord), 0);

        // ...while the allow-list of scoring writers is explicit and does not
        // include the registry, i.e. nothing will ever make them agree by
        // itself.
        assertTrue(reputation.isAuthorizedCaller(address(this)), "deployer is an authorized scorer");
        assertFalse(
            reputation.isAuthorizedCaller(address(registry)),
            "AgentRegistry is not a scoring writer"
        );
    }
}
