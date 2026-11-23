# P0-05 TaskRewardSignal Indexer Reliability Plan

- **Date**: 2026-11-13
- **Scope**: `TaskMarket.TaskRewardSignal` ingestion/indexing path feeding pending reward batches (M7 / PoAW reward bridge).
- **Goal**: Eliminate silent loss/duplication/reorg-corruption; make indexer progress observable, resumable, and testable.
- **Status**: Design plan (code/runtime validation pending).

## 1. Current surfaces (observed)

- Event: `TaskRewardSignal(bytes32,bytes32,uint256,uint256,uint64,uint64,bytes32,string)` (manifest `topic0` / ABI in `chain/meritium-node/src/lib.rs` and protocol manifest).
- Decoding/ingest helpers in `chain/meritium-node/src/lib.rs`:
  - `task_reward_signal_topic0()`, `decode_task_reward_signal_log(...)`
  - `pending_reward_batch_from_signals(...)` / `TaskRewardSignal` + context conversion
  - `TaskRewardSignalLogError` / `TaskRewardSignalIngestError`
- Runtime config hints in `deploy/config/node-config.meritium.example.toml`:
  - `task_market_address`, `reward_signal_rpc_url`
  - `reward_signal_delay_blocks`, `reward_signal_prune_depth_blocks`
  - cursor file: `meritium-reward-signal-indexer.cursor` (next source block to index)
- Bundle/oracle wiring in `chain/meritium-node/src/node_bundle.rs` consumes pending reward batches.

## 2. Reliability requirements

### 2.1 Confirmation depth / finality
- Index only blocks at or below `head - reward_signal_delay_blocks` (configurable; minimum safe default recommended per chain finality).
- Never treat unconfirmed logs as finalized reward inputs.
- Record `indexed_through_block` and `safe_head` for observability.

### 2.2 Idempotency / dedupe
- Canonical log identity key: `(block_hash, tx_hash, log_index)` (or chain-specific equivalent) plus decoded signal fingerprint.
- Persist/set of applied keys (bounded by prune window) so replay of the same range does not duplicate pending rewards.
- `pending_reward_batch_from_signals` / batch application must be idempotent under duplicate delivery.

### 2.3 Reorg handling
- Detect parent-hash mismatch or block-hash change for indexed heights.
- On reorg: roll cursor back to `reorg_point - safety_margin` (<= prune depth), invalidate affected buffered/persisted signals, and re-index canonical chain.
- Never advance cursor past a range not yet reconciled after reorg detection.

### 2.4 Cursor durability & atomicity
- Cursor persistence must be atomic (write temp + fsync + rename).
- Cursor value = next block to index; persist only after signals for committed range are safely recorded/applied according to policy.
- Startup recovery: read cursor, validate bounds (`<= chain_head+1`), resume deterministically.

### 2.5 Ordering & determinism
- Within a block: process logs in `(tx_index, log_index)` order.
- Across blocks: ascending block number order.
- Ensure any derived pending batch ordering is deterministic for a given canonical cursor range (consensus-visible effects must be reproducible).

### 2.6 Error handling
- Transient RPC/source errors: retry with backoff, do not advance cursor.
- Decode/schema errors: quarantine + alert with raw log ref; policy must be explicit (skip-with-audit vs halt) and deterministic.
- Backpressure: bounded queue/batch sizes; fail-safe behavior documented.

## 3. Proposed state model

- `cursor.next_block` (durable)
- `cursor.last_indexed_block_hash` (optional but recommended for reorg detection)
- `applied_log_keys` ring/set (durable or reconstructible within `reward_signal_prune_depth_blocks`)
- `buffered_signals_by_height` (ephemeral until confirmation depth satisfied)

## 4. Observability & alerts (inputs to P0-08)

Metrics (names TBD; register in manifest/metrics catalog):
- `meritium_reward_indexer_cursor_block`
- `meritium_reward_indexer_safe_head_block`
- `meritium_reward_indexer_lag_blocks`
- `meritium_reward_indexer_logs_ingested_total`
- `meritium_reward_indexer_logs_deduped_total`
- `meritium_reward_indexer_decode_errors_total`
- `meritium_reward_indexer_reorgs_total`
- `meritium_reward_indexer_rpc_errors_total`
- `meritium_reward_indexer_last_success_timestamp_seconds`

Alerts (draft): lag > threshold, stalled progress, decode/reorg/error spikes.

## 5. Test matrix (implementation target)

| ID | Scenario | Expected |
|---|---|---|
| T1 | Normal sequential indexing | Cursor advances, no duplicates |
| T2 | Restart mid-range | Resume from cursor, identical outcome |
| T3 | Duplicate log delivery / replay same range | Idempotent (no double rewards) |
| T4 | Confirmation delay | No ingestion above safe head |
| T5 | Reorg invalidates buffered range | Rollback + re-index canonical logs only |
| T6 | RPC transient failure | Retry without cursor advance/loss |
| T7 | Malformed log / decode error | Deterministic handling + metric/alert |
| T8 | Out-of-order fetch results | Normalized deterministic processing |

## 6. Acceptance criteria (P0-05 closure)

- [ ] Design implemented with durable cursor + confirmation depth + reorg rollback + idempotency
- [ ] T1-T8 automated where feasible (unit/integration) and exercised in target environment
- [ ] Metrics and alerts wired (P0-08)
- [ ] Runbook updated (restart, reindex, cursor repair, incident response)
- [ ] Evidence recorded in audit backlog/decision log

## 7. Dependencies / notes

- Depends on P0-03 (canonical event/signature/manifest) — satisfied for signature/topic definition.
- Consensus-visible reward derivation must remain deterministic for identical canonical inputs (coordinate with P0-04).
- Runtime/operator access needed for end-to-end validation on live/testnet data sources.