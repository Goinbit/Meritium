# M-06 Epoch-Boundary Validation Runbook (Option B Closure)

- **Date**: 2026-11-13 (updated 2026-12-21 for devnet evidence)
- **Purpose**: Collect evidence to close M-06 after Option B code restore (`MERITIUM_MAINNET/TESTNET_CHAIN_CONFIG.epoch_length = 50_000` in `monad-fork/monad-bft/monad-chain-config/src/lib.rs`, D-008; M-06 waiver removed).
- **Current state**: 🟡 PARTIAL — devnet runtime evidence exists (2026-12-10: three 64-block boundaries with the boot-time fallback, run `48295003630`; a registry-sourced boundary at block 319, run `48464997128`). **Those runs use one validator and a 64-block epoch**, so they are explicitly *not production-equivalent*. On 2026-12-18 run `50310480047` added a 3-validator devnet (independent keys/name records/engines, 3-of-3 quorum) that crossed three 64-block boundaries and logged all 3 proposers/voters; it still installed the same 3-member fallback set at every boundary. Follow-up run `50326851428` attached a deployed `ValidatorRegistry` and changed membership: block 255 installed a 4-member set (3 online + 1 offline spare, chain kept committing), then after `requestExit()` block 319 installed the 3-member set again. On 2026-12-19 run `50439433958` (`23fc22b`) extended that same devnet: `slash()` on previously voting node-3's operator was filtered out at boundary block 447 (2-member set), a stop/restart of active member node-3 stalled at block 434 and recovered to 438 against the same chain data after `epoch_start_delay = 32` activated the locked set, and the excluded node-3 staying offline while the 2 active members kept producing (558 → 574); emission stayed exact at blocks 431/496/617. On 2026-12-21 run `50738228491` (`77d0f12`, `node_count=4`) booted 4 equal-stake validators + 1 offline spare: boundary 319 installed 5 members, `requestExit()` shrank it to 4 at boundary 383, and after `epoch_start_delay = 32` activated the set, stopping active voting member node-4 did not stall production (486 → 501 with 3/4 = 15000 > 2/3×20000); after restart, `slash(node-4, 1 wei)` filtered it out at boundary 575 (3-member set logged by active node-1..3), excluded node-4 offline production ran 688 → 703, and emission stayed exact at blocks 435/527/625/740. Restarted node-4 did not catch up across epochs (stayed at block 436), which is an explicit remaining gap. Still unobserved: network-partition/Byzantine tolerance, loss of more than one active member, automatic cross-epoch catch-up of a lagging restarted node, multi-machine topology (H-05), physical key isolation (H-02), a 50,000-block public-testnet/mainnet boundary, and a third-party audit. Do not mark RESOLVED without the matrix below.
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
>
> **2026-12-10 accelerated evidence (non-production-equivalent):** `deploy/scripts/devnet.sh verify-epoch` + `deploy/scripts/devnet-registry.sh run` on chain id 20260402 with `epoch_length=64`, `epoch_start_delay=32`. Runs `48295003630` / `48464997128` cover B-01, B-02, B-03, B-05 (single-entry set, both fallback and registry source), B-07 (exact `3 MTC × height` at 195 and 335) and a restart-with-registry variant of B-04. B-06 and multi-validator/slash cases are still open.
>
> **2026-12-12 partial B-06:** run `48913647594` restarted `monad-node` and the C++ engine after a 0x1004 registration and confirmed `0x0101` still returned `verifyAgent/isRegistered/tier = 0x01`, i.e. `warm_from_triedb` restored the AgentStateTable without replaying the registration. This is a single-validator restart, not a snapshot/restore drill or a multi-validator restart.
>
> **2026-12-18 update:** 0x1004 and AgentStateTable precompile reads were retired by M-13 option D (`monad 0df5e68`, `monad-bft 139801fa`); run `50247631641` restarts via `devnet.sh down/up` and `0x0101` still reads the real `AgentRegistry` contract storage (tier 1 / reputation 750); post-removal re-verification run `50255917568` is green, and the final gas/manifest re-verification run `50262301164` is also green. That is still a single-validator restart, not an epoch-boundary matrix or snapshot/restore drill.
>
> **2026-12-18 multi-validator devnet (non-production-equivalent):** run [`50310480047`](https://github.com/Goinbit/Meritium/actions/runs/50310480047) added `deploy/scripts/devnet-multi.sh`: 3 independent validators (own deterministic throwaway BLS+secp keys, signed name records, triedb/ledger/sockets, C++ engines; ports 8000/8001, 9000/9001, 10000/10001; stake 1 each → BFT threshold 3-of-3) on one loopback host, chain id 20260402, `epoch_length=64`. `verify` at block 49 matched exact emission (`147 MTC = 3 × 49`); `verify-epoch` reached block 195, every node logged 3 reads at blocks 63/127/191 each naming all 3 secp + 3 BLS keys, 3 `fallback_len=3`, 3 `received validator set data`, each node saw proposals and votes from all 3 validators, total `585 MTC = 3 × 195`, and all 3 node process pairs + RPC stayed alive. **Covered by this run:** B-02/B-03/B-07 with a multi-validator set, and leader rotation / all-validator voting across boundaries. **Still open in that run:** it had no `validator_registry_address`, so every boundary installed the same 3-member fallback set. Evidence: [`docs/evidence/2026-12-18-m06-multi-validator-devnet.md`](../../docs/evidence/2026-12-18-m06-multi-validator-devnet.md).
>
> **2026-12-18 registry membership change (non-production-equivalent):** run [`50326851428`](https://github.com/Goinbit/Meritium/actions/runs/50326851428) (`b599638`, green) added `deploy/scripts/devnet-multi-registry.sh`. It deployed `ValidatorRegistry(64, deployer)` at `0x8464135c8F25Da09e49BC8782676a84730C318bC`, registered the 3 live node keys plus an offline spare using public Anvil keys #1..#4 (5000 MTC stake each; all 4 `register` receipts succeeded), wrote `validator_registry_address` into all 3 `node.toml`s, and restarted the 3 nodes with chain data kept. At boundary block 255 (logged epoch 5) every node logged `validator set sourced from on-chain ValidatorRegistry` with `valset_len=4`, paired with `valset sourced from C4 oracle (option B)` and a triedb read containing all 4 secp + 4 BLS keys. Only 3 members were online (`15000 > 13334` 4-member quorum threshold), and the chain continued committing while the spare was never a proposal/vote author. After `requestExit()` returned `exitsAtEpoch=6`, boundary block 319 (logged epoch 6) installed a 3-member set on every node with the spare key `03c71816…0ea0cea3` absent. At block 332 emission was still exact (`996 MTC = 3 × 332`; each Agent `197.208`, Fund `9.96`), block height grew 325→332 in 5s, and all 3 node process pairs + RPC stayed alive. **Covered by this run:** B-02/B-03/B-05/B-07 with registry-sourced membership growth 3→4 and shrink 4→3 via `requestExit()` / `exitsAtEpoch`, while 3 live validators kept quorum against an offline registered spare. **Still open (M-06 stays PARTIAL):** no `slash()` execution/filtering, no fault/partition of a previously voting online member (all 3 live nodes stayed up), no multi-machine network (H-05), no physical key isolation (H-02), no 64→50,000 epoch on a public network, no production validator count/governance, and no third-party audit. Evidence: [`docs/evidence/2026-12-18-m06-registry-membership-change.md`](../../docs/evidence/2026-12-18-m06-registry-membership-change.md).
>
> **2026-12-19 slash filtering, restart recovery and excluded-node offline (non-production-equivalent):** follow-up run [`50439433958`](https://github.com/Goinbit/Meritium/actions/runs/50439433958) (`23fc22b`, green, 34m26s) extended the same 3-validator loopback devnet. Registry-sourced boundaries: block 319 (epoch 6) installed 4 members; after `requestExit()` (spare `exitsAtEpoch=7`) block 383 (epoch 7) installed 3 members; after `slash(node-3 operator, 1 wei, reason)` from `slashManager` (`stake=4999999999999999999999 < MIN_STAKE`, `exitsAtEpoch=8`, `totalSlashed=1`, tx `0x376bd313…f51ee9`) block 447 (epoch 8) installed a 2-member set (only node-1/node-2; node-3 `02e03610…fd7c0c3e` and spare `03c71816…0ea0cea3` absent from triedb reads on every node; repeated at boundary blocks 511 and 575). Because a set locked at a boundary only becomes consensus-active after `epoch_start_delay = 32` rounds, the verifier waited for activation (block 418 after boundary 383; block 483 after boundary 447) before the stop/offline tests. Emission equality stayed exact: block 431 `1293 = 3 × 431`; block 496 `1488 = 3 × 496`; block 617 `1851 = 3 × 617` (per Agent `0.594 × height`, Fund `0.03 × height`). Stopping active member node-3 in the 3-of-3 set stalled production at block 434 (expected for 15000 > 2/3 threshold requiring all 3 votes); restarting node-3 against the same chain data recovered production 434 → 438. Stopping the now-excluded node-3 while the 2-member set was active did not stall: chain kept producing 558 → 574, and restarting it returned all node process pairs + RPC. **Covered by this run:** `slash()` filtering at epoch boundaries (`exitsAtEpoch` / stake below `MIN_STAKE`), B-04 restart/recovery against existing chain data across epochs, excluded-node offline production, and B-07 invariants across more boundaries. **Still open (M-06 stays PARTIAL):** no fault/partition on an active voter inside a >2/3 quorum where remaining stake still exceeds threshold (the 3-member stop stalled as expected for 3-of-3; the 2-member set needs both members; the offline member of the 4-member set was always an unstarted spare), no Byzantine equivocation detection or governance/multi-sig slash process (direct `slashManager` call only), no multi-machine network (H-05), no physical key isolation (H-02), no 50,000-block public testnet/mainnet epoch, no production validator count/governance, and no third-party audit. Evidence: [`docs/evidence/2026-12-19-m06-registry-slash-restart-recovery.md`](../../docs/evidence/2026-12-19-m06-registry-slash-restart-recovery.md).

> **2026-12-21 4-validator active-voter crash-stop + slash filtering (non-production-equivalent):** run [`50738228491`](https://github.com/Goinbit/Meritium/actions/runs/50738228491) (`77d0f12`, green, 30m03s, `node_count=4`) booted 4 live validators (Anvil keys #1..#4, p2p 8000/9000/10000/11000) plus offline spare operator #5 (p2p 12000), all 5000 MTC. The deploy waited for an early-epoch window (block 258, remainder 2 ≤ 20) so deploy (tx at block 261) and all 5 registrations (blocks 267–290) completed before boundary 319. Registry-sourced boundaries on node-1..3: block 319 (epoch 6) installed 5 members; after spare `requestExit()` (`exitsAtEpoch=7`) block 383 (epoch 7) installed 4 members `02e03610/03910c10/03b7f48b/03c71816`; blocks 447/511 repeated 4 members; after `slash(node-4 operator, 1 wei, reason)` from `slashManager` (tx `0xe049ca9d…a31f6b`, `stake=4999999999999999999999`, `exitsAtEpoch=10`, `totalSlashed=1`) block 575 (epoch 10) installed a 3-member set on node-1..3 only (node-4 `03c71816…` and spare `03b8b0b3…` absent), repeated at blocks 639/703. After `epoch_start_delay=32` activated the 4-member set (block 421), block 435 matched emission `1305 = 3×435`; node-4 `active-voter check: own_log=55 vote(s); peer logs observing author=147/3`; stopping active node-4 left the chain producing `486 → 501` (3/4 = 15000 > 2/3 × 20000); after restart (block 514) block 527 matched `1581 = 3×527`. After the 3-member set became active (block 612), block 625 matched `1875 = 3×625`; stopping excluded node-4 left the 3 active members producing `688 → 703`; after restarting node-4, block 740 matched `2220 = 3×740` and all 4 node process pairs + RPC stayed alive. **Covered by this run:** B-04/B-05/B-07 with registry-sourced 5→4→3 membership changes, crash-stop tolerance of one active voter in a 4-member >2/3 quorum (3/4), slash filtering of a previously voting member, excluded-node offline production. **Still open (M-06 stays PARTIAL):** the node stop was a crash-stop, not a network partition or Byzantine equivocation; loss of more than one active member (2 of 4 = 50% < 2/3) was not tested; restarted node-4 did not catch up across epoch boundaries (its log last committed block 436 while peers reached 740), so automatic cross-epoch rejoin/resync is unproven; no multi-machine topology (H-05), no physical key isolation (H-02), no 50,000-block public-network epoch, no production governance/validator set, no third-party audit. Evidence: [`docs/evidence/2026-12-21-m06-four-validator-active-voter.md`](../../docs/evidence/2026-12-21-m06-four-validator-active-voter.md).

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