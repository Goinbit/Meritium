# P0-05 Implementation Gap Analysis (TaskRewardSignal Indexer)

- **Date**: 2026-11-13
- **Basis**: code inspection of `chain/meritium-node/src/lib.rs` (cursor/indexer/log ingest), `node_bundle.rs`, and example config; no runtime execution in this pass.
- **Related**: `reports/audit/2026-11-11/P0-05-indexer-reliability-plan.md`

## 1. Observed implementation (current)

| Area | Current behavior | Evidence (approx) |
|---|---|---|
| Index loop | `TaskRewardSignalIndexer::tick_to_latest_source_block` iterates `source_block` from `next_source_block` to `latest_source_block`, calls `index_task_reward_signal_logs_for_block` per block, advances in-memory cursor after each successful index | `lib.rs` ~930-985 |
| Cursor persistence | `load_task_reward_signal_next_source_block` / `store_task_reward_signal_next_source_block` store a single u64 (`next_source_block`) in plain text; store uses write temp + `rename` | `lib.rs` ~998-1055 |
| Log fetch/decode | Provider `task_reward_signal_logs(source_block)` -> decode/ingest into `SharedPendingRewardBatch` for `reward_block = source + delay`; report includes log/pending counts | `lib.rs` ~892-925, decode helpers earlier in file |
| Delay/prune policy | `TaskRewardSignalIndexPolicy` derives `reward_block` and `prune_before = source_block - prune_depth_blocks`; prunes batch after indexing block | `lib.rs` ~814-925 |
| Example config | `reward_signal_delay_blocks`, `reward_signal_prune_depth_blocks`, cursor file path noted | `deploy/config/node-config.meritium.example.toml` |

## 2. Gaps vs P0-05 reliability requirements

| Requirement | Gap | Risk | Priority |
|---|---|---|---|
| Confirmation depth / safe head | Indexer consumes caller-provided `latest_source_block`; no internal `head - confirmation_depth` enforcement or safe-head tracking | Indexing unconfirmed/reorg-prone blocks as reward inputs | P0 |
| Idempotency / dedupe | No persisted/applied log identity keys `(block_hash,tx_hash,log_index)`; replay/reprocessing semantics depend on provider/batch behavior | Duplicate pending rewards on retries/restarts/reorg replay | P0 |
| Reorg handling | No parent/block-hash tracking, no reorg detection, no rollback to reorg point | Canonical divergence, orphaned or missing signals | P0 |
| Cursor durability | Temp+rename present but **no fsync(file/dir)** shown; cursor is only `next_source_block` (no last indexed block hash) | Cursor corruption/ambiguity after crash; weaker reorg recovery | P1 (partially improved) |
| Deterministic ordering guarantees (cross-failure) | Per-block processing order implied, but dedupe/reorg/partial-failure behavior not fully specified | Non-reproducible outcomes under faults | P1 |
| Error policy observability | Structured metrics/counters for lag, decode errors, rpc errors, reorgs, last success not evident in inspected path | Silent degradation, hard incident response | P1 |
| Batch/source identity | Pending batch keyed by reward/source sequencing via shared batch API (needs deeper review) | Potential overwrite/merge ambiguity under retries | P1 |

## 3. Recommended implementation increments (ordered)

1. **Introduce canonical log key & dedupe store** (bounded by prune/confirmation window).
2. **Add safe-head calculation**: `safe_source = chain_head - confirmation_depth`; never index beyond it.
3. **Track block hash per indexed height** (or sufficient reorg sentinel) and implement rollback/reindex on mismatch.
4. **Harden cursor format** (versioned JSON/TOML): `next_source_block`, `last_indexed_block_hash`, optional metadata; fsync durability.
5. **Make ingest/index idempotent** end-to-end (same range => same pending effect).
6. **Emit metrics** aligned with P0-05 plan and P0-08 alert draft; add structured logs.
7. **Add tests T1-T8** (sequential, restart resume, duplicate replay, confirmation delay, reorg, rpc failure, malformed log, ordering).

## 4. Acceptance evidence to collect (when implemented)

- Unit/integration tests for T1-T8 with deterministic fixtures
- Cursor crash/restart simulation (kill between write/rename/advance scenarios)
- Reorg simulation against mock provider (fork at height H with different logs/hashes)
- Metrics/alerts firing in staging (or simulated)
- Audit entry: code refs, test logs, config defaults, runbook updates

## 5. Implementation progress (2026-11-13)

- **Cursor format/durability & continuity state (partial)**: cursor now supports **v3 JSON** (`version`, `next_source_block`, optional `last_indexed_block_hash`) with atomic temp+rename+fsync writes. New APIs: `TaskRewardSignalCursorState`, `load/store_task_reward_signal_cursor_state`; legacy wrappers (`load/store_task_reward_signal_next_source_block`) remain. Loaders accept v1 (plain number), v2, and v3 payloads.
- **Confirmation-depth policy/hooks (partial)**: `TaskRewardSignalIndexPolicy` now includes `confirmation_depth_blocks` (default 0) plus `safe_latest_source_block_for_head`; indexer provides `tick_to_safe_head` and `tick_to_policy_safe_head`. Production call-path/config wiring and reorg-safe behavior still pending.
- **Log metadata + in-pass idempotency groundwork (partial)**: `TaskRewardSignalOwnedLog` carries optional `block_hash`/`transaction_hash`/`log_index`; RPC decode populates when present. `index_task_reward_signal_logs_for_block` dedupes within a fetched/indexed block (metadata key with fallback content hash), reports `deduped_count` and best-effort `source_block_hash`; indexer tracks/restores `last_indexed_block_hash` continuity state.
- **Continuity/reorg hooks (partial)**: added `TaskRewardSignalContinuityError` and `index_task_reward_signal_logs_for_block_checked(...)` to enforce expected source block hash / surface missing or conflicting hash metadata for reorg-aware callers. Rollback/rewind orchestration and boundary verification flow still not implemented.
- **Dedupe store scaffolding & store-aware APIs (partial)**: added `TaskRewardSignalLogDedupKey`, `TaskRewardSignalSeenLogStore` (block-aware insert/prune hooks), `InMemoryTaskRewardSignalSeenLogStore` (`retain_max_entries`), `FileTaskRewardSignalSeenLogStore` (v2 JSON entries with optional source block, v1 read-compat, atomic persist, block-aware insert/prune/retention methods), key helper, store-aware dedupe/index/tick APIs including block-aware store/prune hook invocation. Production wiring, retention policy tuning/compaction, and restart/reorg semantics validation still pending.
- **Not yet addressed**: production-path enforcement of confirmation depth, **durable cross-restart/cross-pass dedupe integration/persistence**, full **reorg rollback/rewind orchestration** (boundary verification flow, empty-block/provider continuity handling, safe restart semantics), metrics instrumentation, and target-environment compile/test/T1-T8 validation.
- **Reorg/rewind scaffolding (partial)**: added `TaskRewardSignalCursorState::rewound_to/new`, `TaskRewardSignalIndexer::{rewind_to,clear_continuity_hash,tick_to_policy_safe_head_with_store}`, `SharedPendingRewardBatch::{prune_at_or_after,remove_block,clear}`, `TaskRewardSignalSeenLogStore::prune_at_or_after_block` + file-store `prune_at_or_after_block_persisted` and unit-test scaffolds. External durable-store/pending-state rollback orchestration and production invocation remain pending.
- **Tests (executed locally 2026-11-26)**: inline unit tests cover in-batch dedupe, store-aware cross-batch dedupe, file seen-log store v2 persist/prune, store-aware indexer replay, rewind/continuity reset, policy-safe-head store behavior, and checked+store hash-mismatch retry. `cargo test --lib --tests` in `chain/meritium-node` passed **91/91** (68 lib + 23 integration) at that checkpoint; the current count is recorded below.
- **T6–T8 local coverage and deterministic ordering (2026-11-29)**: added RPC `transactionIndex` decoding and deterministic normalization by transaction index, log index, transaction hash, topics, data, and block hash before both in-memory and store-aware dedupe. Added tests for provider failure leaving cursor and pending rewards unchanged (T6), malformed-log atomic failure with `ingest_errors` incremented (T7), and shuffled input producing the same pending ordering as canonical input (T8). Re-ran `cargo test --lib --tests` in `chain/meritium-node`: **92/92 passed** (73 lib + 19 integration), plus `cargo check --lib` passed. These are local reliability tests only: T6 does not implement retry/backoff, T7 uses fail-closed behavior rather than quarantine/alert export, and target-environment execution remains pending.
- **Seen-store failure atomicity fix (2026-11-29)**: a regression test reproduced valid logs being persisted as seen before a later malformed log failed the block, causing a corrected retry to skip rewards. Store-aware indexing now filters existing keys without mutation, fully decodes/commits the pending batch, and only then records new seen keys; a crash between pending commit and seen-key persistence safely replays by replacing the same block-scoped batch. Added `TaskRewardSignalSeenLogStore::contains` and built-in store implementations. Focused regression and full **92/92** suite pass; durable cross-file/cursor crash orchestration and production wiring remain pending.
- **Partial-range cursor consistency fix (2026-11-29)**: tick loops previously updated `last_indexed_block_hash` after each successful block but only advanced `next_source_block` after the entire range succeeded. A failure in a later block left the hash ahead of the cursor. All three tick variants now advance the cursor after each committed block; the new regression verifies block 90 commits, block 91 fails, cursor/hash resume at 91/hash-90, and a restored indexer successfully processes block 91. Full **92/92** suite and production-library check pass.
- **Checked+store indexing scaffold (partial)**: added `index_task_reward_signal_logs_for_block_checked_with_store` and `TaskRewardSignalIndexer::tick_to_latest_source_block_with_store_checked(...)`; production continuity hash-source wiring and rollback orchestration still pending.
- **Metrics scaffolding (partial)**: added `TaskRewardSignalIndexMetrics` (counters/gauges derived from reports/errors) for future OTLP/Prometheus wiring; no exporter/runtime wiring yet.
- **Validation status (2026-11-26)**: local Rust compile and tests pass: meritium-node `cargo check --lib`; `cargo test --lib --tests` 91/91; txpool tests 50/50; monad-system-calls 13/13. Target-environment/Linux integrated node build and production wiring remain pending.

## 6. Notes

- Any change affecting reward derivation inputs must preserve consensus determinism (coordinate with P0-04).
- 0x1004/agent registration indexing is separate; this analysis focuses on TaskRewardSignal reward bridge.