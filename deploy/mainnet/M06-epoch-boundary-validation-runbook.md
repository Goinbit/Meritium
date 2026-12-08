# M-06 Epoch-Boundary Validation Runbook (Option B Closure)

- **Date**: 2026-11-13 (updated for D-008)
- **Purpose**: Collect evidence to close M-06 after Option B code restore (`MERITIUM_MAINNET/TESTNET_CHAIN_CONFIG.epoch_length = 50_000` in `monad-fork/monad-bft/monad-chain-config/src/lib.rs`, D-008; M-06 waiver removed).
- **Current state**: `CODE UPDATED / PENDING VALIDATION` (no epoch-boundary runtime evidence; do not mark RESOLVED without evidence). Blockers/protocol gates pass on config; **gates do not prove runtime boundary safety**.
- **2026-12-08 — validator-set source now exists**: before this date a mainnet node had no on-chain validator set to transition *to* (the triedb FFI reads Monad's staking contract, which Meritium does not populate), so B-05 could not be meaningfully run. C4 now wires `ValidatorRegistry` storage into the BFT valset source (`monad-bft e6675191`). Running this matrix now requires `[meritium].validator_registry_address` in the node config — on `chain_id = 888` the node refuses to start without it. See `deploy/C4-VALIDATOR-REGISTRY-DESIGN.md` §0.
- **Prereqs**: suitable x86_64 Linux environment (see O-001/M-08 constraints), built binaries/images from the **tested** commit/submodule state (including D-008), access to logs/RPC/metrics. Use `deploy/scripts/emit-release-metadata.sh` to bind manifest hash + commits.

## 1. Scope

Validate that epoch boundaries at `epoch_length=50_000` are safe for Meritium chain configs, including:
- normal block production across boundaries
- validator-set transition / snapshot behavior (if applicable)
- restart and recovery across boundary
- system-tx/reward invariants continuity
- (preferred, if available) multi-validator/H-05-relevant topology

## 2. Required inputs (record in evidence)

- Repo commit, `monad-fork/monad` + `monad-fork/monad-bft` commits
- `deploy/protocol/protocol-manifest.v1.json` version + sha256
- Config files used (node/validators/forkpoint), chain id, network
- Binary/image hashes (`monad-node`, `monad`, `monad-rpc` as applicable)
- Environment: OS, kernel, CPU (AVX2), RAM/disk, single/multi-node topology

## 3. Test matrix (minimum)

| Case | Description | Pass criteria |
|---|---|---|
| B-01 | Fresh devnet/testnet boot with `epoch_length=50_000` | Chain starts, produces blocks, RPC healthy |
| B-02 | Cross first epoch boundary (N → N+1) | No stall/panic/consensus split; block height advances past boundary |
| B-03 | Cross multiple boundaries (≥2, or staged ranges) | Consistent behavior across boundaries |
| B-04 | Restart node(s) within 1 epoch before boundary and across boundary | State/consensus recover; no forkpoint/triedb inconsistency |
| B-05 | Validator-set/snapshot consistency at boundary | Expected validator set observed; no unexpected empty/invalid set transitions |
| B-06 | Recovery drill interaction (H-07 aligned) | Snapshot/restore path preserves ability to continue past boundary |
| B-07 | System tx / reward invariants | No invariant breaks at boundary (conservation, expected system tx behavior) |

> If full 50k-block boundaries are impractical in time, use a controlled dev/test config or accelerated harness **only if explicitly documented** as non-production-equivalent evidence, and follow with real-boundary observation before mainnet.

## 4. Evidence to capture

For each case:
- start/end block and epoch numbers, timestamps
- commands executed and exit codes
- relevant logs (consensus, execution, triedb/forkpoint, rpc) with excerpts around boundaries
- RPC queries (`eth_chainId`, `eth_blockNumber`, epoch/validator observations where available)
- screenshots/JSON outputs as needed
- failures, mitigations, reruns

Use/extend: `reports/audit/2026-11-11/M08-e2e-evidence-template.md` or create `M06-epoch-boundary-evidence-<date>.md`.

## 5. Pass/fail and closure

**PASS (for Option B closure evidence package):**
- B-01~B-05 pass on target-like environment with reproducible artifacts
- B-06/B-07 have at least scoped evidence or documented, risk-accepted gaps
- No unresolved consensus stalls, validator-set corruption, or invariant violations at boundaries

**FAIL / rollback:**
- Any boundary stall, panic, split, invalid validator set, or unrecoverable state inconsistency
- If observed, revert to governed workaround path only via explicit decision (do **not** silently reintroduce waiver); consider Option C (phased reduction)

## 6. Closure actions (after PASS)

- [ ] Update `deploy/MAINNET_BLOCKERS.md` M-06 to `✅ RESOLVED` with evidence links
- [ ] Update `reports/audit/2026-11-11/{decision_log.md,execution_backlog.md,index.md,00_synthesis.md}`
- [ ] Confirm `deploy/mainnet/waivers/active.md` has no M-06 entry
- [ ] Record release metadata (`deploy/scripts/emit-release-metadata.sh`) for the validated commit/config set
- [ ] Ensure CI/blockers/protocol-check remain green without waivers

## 7. Notes

- D-008 changed config in code; runtime behavior depends on deployed binaries/configs and network state — evidence must match the tested artifact set.
- Coordinate with H-05 (independent validators) and H-07 (recovery) for mainnet-grade confidence.
- Do not treat gate pass alone as boundary-safety proof.