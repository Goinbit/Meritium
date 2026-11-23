# M-06 Strategy Options: `epoch_length=1_000_000` Workaround (Meritium mainnet/testnet)

- **Date**: 2026-11-11
- **Status**: Decision required (D-006 recorded drift; P0-10 open)
- **Current code reality**:
  - `MERITIUM_MAINNET_CHAIN_CONFIG.epoch_length = SeqNum(1_000_000)` (`monad-fork/monad-bft/monad-chain-config/src/lib.rs`)
  - `MERITIUM_TESTNET_CHAIN_CONFIG.epoch_length = SeqNum(1_000_000)`
  - `MERITIUM_DEVNET_CHAIN_CONFIG.epoch_length = SeqNum(10_000)`
- **Current gate reality**: `deploy/scripts/check-mainnet-blockers.sh` check #2 fails while Meritium mainnet/testnet keep 1,000,000 (intentional precision after 2026-11-11 correction).
- **Why it matters**: epoch length affects validator-set transition cadence, staking/governance timing assumptions, operational expectations, and risk exposure at epoch boundaries.

## Option A — Keep workaround, formalize as explicit temporary waiver (short-term)

**Description**: Retain `1_000_000` for Meritium mainnet/testnet until validator-set transition mechanism is proven; update docs/gates to reflect an approved, time-bounded waiver.

**Pros**
- Avoids introducing epoch-boundary behavior changes before H-05/validator-set path is ready.
- Low immediate code risk in consensus parameters.

**Cons / Risks**
- Delays normal epoch semantics; can mask issues until boundary is reached.
- Public/testnet operational assumptions may diverge from intended economics/governance cadence.
- Requires disciplined expiry/exit criteria to avoid permanent debt.

**Required actions**
- Update `deploy/MAINNET_BLOCKERS.md` M-06 with waiver rationale, scope (networks), owner, expiry/milestone, and compensating controls.
- Adjust blocker gate to: fail unless (a) fixed OR (b) explicit waiver artifact approved (e.g. `deploy/mainnet/waivers/M-06.md` or status tag) — avoid “silent pass”.
- Ensure monitoring/runbooks account for long epoch and eventual boundary handling.

**Exit criteria**
- ValidatorRegistry + epoch-end snapshot/validator-set transition validated on testnet; code restored to target epoch length; waiver removed.

## Option B — Restore target epoch length (e.g. 50,000) after mechanism validation (preferred end-state)

**Description**: Complete and validate epoch-boundary validator-set transition path, then set Meritium mainnet/testnet to target epoch length.

**Pros**
- Aligns with intended chain operation and prior resolution intent.
- Removes workaround-class risk and documentation ambiguity.

**Cons / Risks**
- Requires confidence in validator-set snapshot/update correctness under epoch transitions (code, triedb reads, config coherence).
- Must be tested on devnet/testnet with restart/recovery scenarios before mainnet.

**Required actions**
- Verify `ValidatorRegistry`/epoch-end snapshot/triedb validator-set read path end-to-end (including H-05 multi-validator context as applicable).
- Run targeted epoch-boundary tests (single/multi-validator, restart across boundary, config consistency).
- Change `MERITIUM_MAINNET_CHAIN_CONFIG` and `MERITIUM_TESTNET_CHAIN_CONFIG` epoch lengths; update comments.
- Update M-06 to RESOLVED with evidence (tests, testnet boundary observation).

**Exit criteria**
- Testnet demonstrates safe epoch transitions over multiple epochs; blockers/gates pass without waiver.

## Option C — Phased reduction (risk-managed transition)

**Description**: Reduce from `1_000_000` to intermediate values (e.g. 200k -> 100k -> 50k) across testnet releases before mainnet.

**Pros**
- Exposes boundary behavior earlier with controlled blast radius.
- Generates operational evidence incrementally.

**Cons / Risks**
- More release/config churn; requires careful coordination and state/reset planning per environment.
- Still needs full mechanism correctness.

**Required actions**
- Define staged values, test plan per stage, and rollback/reset criteria.
- Automate validation at each stage (boundary crossing, validator set consistency, RPC/consensus health).

## Recommendation (audit)

- **Do not leave as ambiguous “resolved”**. Either fix (B/C) with evidence or formalize a time-bounded waiver (A) — **but make the waiver explicit and gate-enforced**.
- Given H-05/H-07/M-08 are also open, **Option A with strict waiver governance** may be acceptable for controlled testnet/candidate phases; **Option B/C required before credible mainnet launch**.
- Immediate next step: product/tech owner decision on target epoch policy and milestone date, then execute corresponding gate/doc/code changes.

## Evidence to collect for closure (any option)

- Configuration diff (commit/submodule revisions)
- Epoch-boundary test/devnet/testnet logs and block/epoch markers
- Validator-set consistency checks across boundary and restart
- Updated `deploy/MAINNET_BLOCKERS.md`, `check-mainnet-blockers.sh`, and audit `decision_log.md`
