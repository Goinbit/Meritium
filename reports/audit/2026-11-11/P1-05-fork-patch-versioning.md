# P1-05 monad-fork Patch Set Versioning & Upgrade Notes (Draft)

- **Date**: 2026-11-14 (updated; prior 2026-11-13)
- **Scope**: `monad-fork/monad` and `monad-fork/monad-bft` submodules and Meritium-specific integration points.
- **Status**: Draft inventory/process; complements `deploy/B1-*-PATCHES*` and in-repo docs.

## 1. Current submodule state (observed snapshots)

### 2026-11-15 snapshot (latest local capture)
- Source: `reports/audit/2026-11-15/fork-diff/` (generated 2026-11-15T09:58:46Z, repo `d3e76f4`)
- `monad-fork/monad`: HEAD `613bc91 feat(meritium): M-03/M-04/M-05 execution-layer fixes + test updates` (**dirty**)
  - Status: modified submodule pointer `third_party/yellowpaper`; untracked `.DS_Store`, `third_party/.DS_Store` (local noise candidates; verify/exclude before freeze)
- `monad-fork/monad-bft`: HEAD `70d9d82 fix(system-calls): test-system-sender-key feature for downstream test builds` (**dirty**)
  - Status: modified `monad-chain-config/src/lib.rs`, modified submodule pointer `monad-execution`; untracked `.DS_Store`
  - Key observed diff (D-008): `MERITIUM_MAINNET_CHAIN_CONFIG.epoch_length` and `MERITIUM_TESTNET_CHAIN_CONFIG.epoch_length` changed `1_000_000 -> 50_000` (waiver-removal config restoration; runtime validation pending)

### 2026-11-14 snapshot
- Source: `reports/audit/2026-11-14/fork-diff/` (prior capture; retained for comparison)

> **Release hygiene**: do not tag RC/release from dirty submodule state without explicit inventory, rationale, and committed provenance. Record exact commits, submodule gitlinks, and diff summaries in release metadata (`deploy/scripts/emit-release-metadata.sh`) and freeze artifacts.

## 2. Known Meritium patch/integration surfaces (non-exhaustive)

| Area | Location | Purpose | Risk |
|---|---|---|---|
| Chain config (epoch/ids) | `monad-bft/monad-chain-config/src/lib.rs` | Meritium chain IDs, epoch lengths (M-06/D-008), activations | Consensus/config drift, boundary behavior |
| System tx validation/gen | `monad-bft/monad-system-calls/*`, validators/executors | 0x1001-0x1004 Meritium system calls, reward/audit/verification/registration paths | Consensus correctness, determinism |
| Txpool/oracle bundle wiring | `monad-bft/monad-eth-txpool*`, `monad-bft/monad-node/*` | Meritium oracle bundle integration (M7) | Proposal/validation parity |
| C++ execution/system tx | `monad-fork/monad/category/execution/monad/*` | System tx acceptance/execution, rewards, agent state/precompile support | Chain execution correctness |
| Node config | `monad-bft/monad-node-config/src/meritium.rs` | `[meritium]` config surface | Ops/config compatibility |
| Patch bundles/docs | `deploy/B1-monad-bft-patches/`, `deploy/B1-*.md` | Documented patch application/intent | Drift from actual code |

## 3. Versioning process (recommended)

1. **Baseline pinning**: record upstream/base commit for each submodule and Meritium patch commit in every RC/release.
2. **Patch manifest**: maintain a machine-readable list (future: `deploy/protocol/fork-patches.json`) with file paths, rationale, PR/commit refs, and test evidence.
3. **Change classification**:
   - Consensus-critical (epoch, system tx rules, validation, state roots): require P0-04-style determinism/replay evidence + review
   - Config/ops: require manifest/gate/doc sync
   - Tooling/docs: standard review
4. **Submodule hygiene**: avoid carrying ad-hoc dirty state into release tags; capture diffs as commits/patch files with clear provenance.

## 4. Upgrade checklist

- [ ] Diff submodules against previous pinned release; classify each change
- [ ] Re-run manifest/protocol checks and update manifest hash/bindings if needed
- [ ] Re-run deterministic replay and relevant unit/integration tests in target environment
- [ ] Validate node config compatibility (`[meritium]`, chain ids, epoch params)
- [ ] Update `MAINNET_BLOCKERS`, decision log, release metadata, and audit docs
- [ ] Rehearse upgrade/rollback and snapshot/recovery (H-07)

## 5. Immediate follow-ups

- [x] Capture observed dirty submodule state snapshot (2026-11-14, above)
- [x] Add reproducible snapshot collector: `deploy/scripts/collect-fork-diff.sh` and capture snapshots `reports/audit/2026-11-14/fork-diff/`, `reports/audit/2026-11-15/fork-diff/` (status/diffstat/patch artifacts)
- [ ] Generate/commit full diff inventory and provenance for RC/release tagging (including submodule gitlink changes and rationale)
- [ ] Link M-06/D-008 and all Meritium system-tx/precompile patches to explicit evidence
- [ ] Add CI/release checks that reject unknown submodule drift for tagged releases (future hardening)