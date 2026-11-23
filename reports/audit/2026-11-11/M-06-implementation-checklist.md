# M-06 Implementation Checklist (Draft, O-007)

- **Date**: 2026-11-13
- **Scope**: Resolve `epoch_length=1_000_000` workaround for Meritium testnet/mainnet configs with explicit, evidence-backed closure.
- **Decision required**: O-007 (A / B / C). **No consensus code changes applied in this draft.**
- **Current reality**:
  - `MERITIUM_TESTNET_CHAIN_CONFIG.epoch_length = SeqNum(1_000_000)` (`monad-fork/monad-bft/monad-chain-config/src/lib.rs`)
  - `MERITIUM_MAINNET_CHAIN_CONFIG.epoch_length = SeqNum(1_000_000)`
  - `MERITIUM_DEVNET_CHAIN_CONFIG.epoch_length = SeqNum(10_000)`
  - `deploy/scripts/check-mainnet-blockers.sh` fails M-06 when workaround present; `deploy/mainnet/waivers/active.md` currently waives M-06 in `protocol-check.sh`.
  - `deploy/MAINNET_BLOCKERS.md` marks M-06 as `🟡 PARTIAL / TRACKED`.

## Option A — Time-bounded waiver governance (short-term, controlled candidate only)

**Use when**: validator-set transition/epoch-boundary mechanism not yet proven, but release-candidate process must proceed with explicit risk acceptance.

### Checklist
- [ ] O-007 decision recorded (owner, rationale, scope: testnet/candidate only or specific windows, expiry/milestone).
- [ ] `deploy/mainnet/waivers/active.md` contains M-06 with **owner + expiry/milestone + exit criteria** (current entry must be tightened if kept).
- [ ] `deploy/MAINNET_BLOCKERS.md` M-06 states waiver status, compensating controls, and non-goals (not mainnet-ready).
- [ ] `reports/audit/2026-11-11/decision_log.md` updated (supersede/add decision referencing D-006).
- [ ] Gates remain explicit: `protocol-check.sh` must WARN on waiver and FAIL without it (no silent pass). CI behavior documented.
- [ ] Monitoring/runbook notes for long epoch and eventual boundary handling added/linked.
- [ ] Exit plan scheduled: validation of ValidatorRegistry/epoch-end snapshot + boundary tests, then move to B/C.

### Acceptance
- Waiver is explicit, reviewable, time-bounded, and removable without code ambiguity.
- Mainnet launch **not** claimed while A is active.

## Option B — Restore target epoch length after validation (preferred end-state)

**Target**: set Meritium mainnet/testnet to intended epoch length (e.g. `SeqNum(50_000)`, pending confirmed design target) after mechanism validation.

### Pre-change validation
- [ ] Confirm intended target value and rationale (historical intent vs current protocol design).
- [ ] Validate validator-set transition path end-to-end (ValidatorRegistry, epoch-end snapshot, triedb/consensus reads) in relevant contexts (incl. H-05 multi-identity as applicable).
- [ ] Epoch-boundary tests: single/multi-validator, restart across boundary, peer recovery, RPC/consensus health, reward/config consistency.
- [ ] Testnet demonstrates safe transitions across multiple epochs (evidence: logs, block/epoch markers).

### Code/config changes (requires explicit authorization to modify `monad-fork`)
- [ ] Update `MERITIUM_TESTNET_CHAIN_CONFIG.epoch_length` in `monad-fork/monad-bft/monad-chain-config/src/lib.rs`.
- [ ] Update `MERITIUM_MAINNET_CHAIN_CONFIG.epoch_length` and adjacent comments (remove/replace workaround note).
- [ ] Review dependent assumptions (staking activation timing, governance/economics cadence docs, monitoring thresholds) and align.

### Gate/doc closure
- [ ] Remove M-06 entry from `deploy/mainnet/waivers/active.md`.
- [ ] Update `deploy/MAINNET_BLOCKERS.md` M-06 to `✅ RESOLVED` with evidence links.
- [ ] `deploy/scripts/check-mainnet-blockers.sh` passes without waiver; `protocol-check.sh` passes without M-06 WARN.
- [ ] Update `reports/audit/2026-11-11/{decision_log.md,execution_backlog.md,index.md,00_synthesis.md}` and release metadata as applicable.

### Acceptance
- Testnet boundary evidence attached; gates green without waiver; configs/docs/code consistent.

## Option C — Phased reduction (risk-managed transition)

**Target**: step down (e.g. `1_000_000 -> 200_000 -> 100_000 -> 50_000`) with validation at each stage.

### Checklist
- [ ] Define stage values, environments, duration/epoch counts, success criteria, rollback/reset policy.
- [ ] For each stage: config change (authorized), deploy/restart plan, boundary-crossing observation, validator-set consistency checks, recovery drill sample.
- [ ] Automate/regression-test checks per stage where possible.
- [ ] Final stage converges to Option B closure criteria.

## Cross-cutting requirements (all options)

- **No silent status drift**: code, blockers doc, waiver/gate, and audit log must agree.
- **Evidence-first**: attach commits/submodule revs, configs, test logs, and chain observations.
- **Security/ops coupling**: coordinate with H-05/H-07 readiness; do not claim boundary safety without recovery evidence.
- **Release metadata**: regenerate `emit-release-metadata.sh` output when manifest/config/submodule state changes.

## Recommended path (audit, 2026-11-13)

- Maintain **Option A (strict waiver governance)** only for controlled candidate/testnet phases while M-08/H-05/H-07 remain open.
- Plan and execute **Option B or C before credible mainnet launch**, with testnet epoch-boundary evidence as a hard gate.
- Immediate action: O-007 owner decision on target epoch value, timeline, and whether testnet may proceed under tightened waiver.