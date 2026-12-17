# M-13b part 1 — reputation write-through (2026-12-17)

Closes the "reputation is a registration-time snapshot" half of M-13b.
The live `ReputationOracle` score is now mirrored into `AgentRegistry`,
which is the storage the `0x1004` registration oracle decodes into
`AgentStateTable` (and therefore what `0x0101.getReputation` returns).

## 1. What changed

| File | Change |
|---|---|
| `contracts/src/AgentRegistry.sol` | new `MAX_REPUTATION = 1000`; owner-only writer role (`setReputationWriter`, `isReputationWriter`); `setReputation(bytes32,uint256)` guarded by `onlyReputationWriter`, rejects unknown agents and values `> MAX_REPUTATION`, emits `ReputationSynchronized`; **not** gated by `whenNotPaused` so pausing registration cannot freeze scoring; new `_reputationWriters` mapping appended after `_slashers` (no existing slot moves) |
| `contracts/src/interfaces/IAgentRegistry.sol` | declares `setReputationWriter`, `isReputationWriter`, `setReputation`; `MockAgentRegistry` in `TaskMarket.t.sol` implements them |
| `contracts/src/ReputationOracle.sol` | `updateReputation`, `batchUpdateReputation`, `applyReputationDecay` now call `agentRegistry.setReputation(...)` after updating their own mapping |
| `contracts/script/DeployAll.s.sol` | step 5: `agentRegistry.setReputationWriter(reputationOracle, true)` |
| `contracts/script/MainnetDeploy.s.sol` | Phase 2 permission matrix: `AgentRegistry(payable(...)).setReputationWriter(reputationOracle, true)` |
| `contracts/script/DeployReputationOracle.s.sol` | authorizes the freshly deployed oracle as writer (assumes registry owner is the broadcaster, which is the script's default) |
| `deploy/scripts/deploy-mainnet-ready.sh` | `cast send … setReputationWriter(address,bool) <oracle> true` |
| `contracts/src/verification/Echidna.sol` | constructor wires the writer role |

### Fail-loud semantics

If the role was never granted (or was revoked), `ReputationOracle.updateReputation`
reverts with `AgentRegistry: unauthorized reputation writer` and rolls back the
oracle write too. This is deliberate: a forgotten deployment wiring step shows
up as a reverted scoring call, not as a silently stale `0x0101` score. Tests
pin this in `testUnwiredOracleRevertsInsteadOfSilentlyDrifting`.

### Boundary of the fix

This is the **contract layer** of M-13b. It does not yet prove a live chain
round-trip:

- The `0x1004` producer still re-emits every agent every block
  (`registrations_for_block`), so once a live oracle is wired the next block's
  snapshot carries the new score. Removing that `O(agents)` full replay is
  M-13b part 2.
- The live oracle itself is still blocked on M-13's validator-side same-source
  read decision (proposer-only oracle is rejected by positional comparison).
- `AgentStateTable::update_reputation` still has no caller; `0x0101` updates
  through the next `0x1004` registration-style write.

## 2. Tests (all local, no chain)

```bash
cd contracts && forge fmt --check          # clean
cd contracts && forge test                 # 388 passed / 0 failed (24 suites)
```

New/changed tests:

- `ReputationSourceTest` (8): fresh agent = 500 in registry word/getter/oracle;
  `INITIAL_REPUTATION`/`MAX_REPUTATION` match oracle constants; oracle layout
  unchanged; scoring writes through (getter + raw storage word + writer flag);
  clamped score is mirrored; batch update mirrors valid agents and skips
  unknown; decay mirrors the 1% decayed score; unwired oracle reverts and rolls
  back.
- `AgentRegistryTest` (+8): writer role is owner-only; zero address rejected;
  toggle emits `ReputationWriterUpdated`; unauthorized `setReputation`
  rejected; authorized writer moves the getter and the exact storage word the
  decoder reads, emits `ReputationSynchronized`; unknown agent rejected;
  `> 1000` rejected; `setReputation` still works while the registry is paused.

Every test that deploys `ReputationOracle` and exercises a scoring path wires
`registry.setReputationWriter(address(oracle), true)` in `setUp`
(`ReputationOracle.t.sol`, `AgentDAO.t.sol`, `SlashManager.t.sol`,
`Integration.t.sol`, `E2ERegression.t.sol`, `CoreSmoke.t.sol`,
`CrossContractInvariants.t.sol`, `EconomicInvariants.t.sol`,
`GasReport.t.sol`, `StressTest.t.sol`).

## 3. Gates

```bash
./deploy/scripts/check-mainnet-blockers.sh   # 70 PASS / 0 FAIL
./deploy/scripts/verify-all.sh               # PASS=17 FAIL=0 SKIP=0
```

`check-mainnet-blockers.sh` gained 4 checks (66 → 70):

1. `AgentRegistry.setReputation` is declared `external onlyReputationWriter`;
2. `updateReputation`/`batchUpdateReputation` call
   `agentRegistry.setReputation(agentId, clampedReputation)`;
3. `applyReputationDecay` calls `agentRegistry.setReputation(agentId, newReputation)`;
4. every deploy path (`MainnetDeploy`, `DeployAll`, `DeployReputationOracle`,
   `deploy-mainnet-ready.sh`) contains `setReputationWriter`.

`check-agent-registry-layout.sh` remains 10 PASS / 0 FAIL: the new mapping is
appended after `_slashers`, so `_agents` (slot 1), `_agentIds` (slot 3) and the
`AgentInfo` packing offsets derived from `forge inspect` are untouched.

## 4. CI

Push commit `4e141fe` → CI run
[`49950272086`](https://github.com/Goinbit/Meritium/actions/runs/49950272086):
9/9 jobs success. Solidity job log:

- `AgentRegistry storage-layout gate` → `Summary: PASS=10 FAIL=0`
- `Run tests` → `Ran 24 test suites … 388 tests passed, 0 failed, 0 skipped`
- `Run gas snapshot` → same `388 tests passed, 0 failed, 0 skipped`
- `Protocol Manifest Checks` → `0x1004 calldata ABI binding` `PASS=13 FAIL=0`

## 5. Reproduce

```bash
cd contracts && forge test --match-contract ReputationSourceTest   # 8/8
cd contracts && forge test --match-contract AgentRegistryTest      # includes +8
cd contracts && forge test                                        # 388 passed
./deploy/scripts/check-mainnet-blockers.sh                        # 70 PASS
./deploy/scripts/verify-all.sh                                    # 17 PASS
```

## 6. What is still open

- **M-13b part 2**: event-driven `0x1004` sync; no longer re-emitting all
  agents every block. Needs Rust/consensus-path work and Linux CI chain evidence.
- **M-13 live E2E**: validator-side same-source read architecture (two
  candidates documented in `deploy/MAINNET_BLOCKERS.md`), then
  deploy → register → score → `0x0101.getReputation` chain proof.
- Whitepaper "ordinary Agent starts at 100" vs on-chain 500 remains a docs/code
  inconsistency; the implemented value is 500 (oracle default).
