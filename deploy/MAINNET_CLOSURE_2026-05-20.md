# Meritium Mainnet Closure Checklist (Code-Verified)

Date: 2026-05-22
Basis: code scan in this workspace + `CLAUDE.md` + `deploy/MAINNET_BLOCKERS.md`

This file is the short execution list for mainnet go-live closure.

## Critical (Must Close Before Mainnet)

1. M-01: remove hardcoded system sender private key from production code path.
   - Current status: done (production path).
   - Evidence:
     - Updated `monad-system-calls/src/lib.rs` to read `MERITIUM_SYSTEM_SENDER_PRIV_KEY` at runtime.
     - Kept deterministic fallback key only under `#[cfg(test)]`.
     - `cargo check -p monad-system-calls` passed.
     - `cargo test -p monad-system-calls --lib` passed (10/10).

2. Build baseline must be green.
   - Current status: partially blocked by host platform mismatch.
   - Symptom: `cargo check -p monad-node` now proceeds deeply but fails in
     Linux-only dataplane dependencies on this macOS host
     (`monoio::IoUringDriver`, `mpscbuf::memfd/eventfd`, `libc::SOL_TCP`).
   - Remaining: on Linux x86_64 runner run:
     - `cargo check -p monad-node`
     - `cargo test -p monad-system-calls --lib` (expected already green)

3. M-02: VRF placeholder -> schnorrkel migration.
   - Current status: done (code + focused tests).
   - Evidence:
     - `chain/poaw-engine/src/vrf.rs` uses schnorrkel `vrf_sign`/`vrf_verify`.
     - `cargo test vrf::tests --lib` passed (9/9).
   - Note:
     - `chain/poaw-engine` full `cargo test --lib` still has 11 failures in
       emission/heartbeat/scoring modules; these are not VRF correctness failures.

4. M-03: Agent state singleton refactor to block-scoped state object.
   - Current status: done (runtime path).
   - Evidence:
     - `agent_state.cpp` `current()` no longer falls back to singleton when context is missing.
     - `precompiles_agent.cpp` uses `try_current()` and fails closed without scoped context.
     - Execution entry points bind `ScopedAgentStateTableContext` in both regular and system transactions.

5. M-05: enforce protocol-fund ratio in execution layer.
   - Current status: done (execution-layer validation path).
   - Evidence:
     - `validate_monad_block.cpp` now aggregates reward txs and enforces
       `protocol_fund_total * 99 ~= agent_reward_total` with wei tolerance.
     - Missing or underpaid protocol fund share now fails with
       `MonadBlockError::InvalidRewardValue`.
     - Unit tests updated in `validate_monad_block_test.cpp` to cover valid,
       invalid, and missing-protocol-fund cases.

6. C4 validator-set epoch path final cutover validation.
   - Current status: not done / evidence incomplete.
   - Current runtime still loads local `validators.toml` and C++ valset read path
     remains staking-based; needs deterministic proof of on-chain registry path as
     active source in real node flow.

## Important Consistency Fixes

1. M7 txpool path drift:
   - Current status: fixed.
   - Evidence:
     - `monad-eth-txpool/src/pool/mod.rs` now calls
       `generate_system_transactions_with_meritium_bundle(...)`.
     - `monad-eth-txpool` tests passed (44/44 in `tests/pool.rs`).

2. Refresh `deploy/MAINNET_BLOCKERS.md` statuses from code reality.
   - Keep unresolved items as unresolved with concrete line references.

## Acceptance Commands (Linux x86_64 runner)

```bash
cd monad-fork/monad-bft
cargo check -p monad-system-calls
cargo check -p monad-node
cargo test -p monad-system-calls --lib
```

## Notes

- `CLAUDE.md` remains the progress baseline by repository rule, but this file is the
  operational closure checklist for the current code snapshot.
