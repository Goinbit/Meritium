# Meritium Protocol Metrics Mapping (P0-08 draft)

- **Date**: 2026-11-13
- **Purpose**: Bridge placeholder alert/dashboard metric names to actual OTLP/Prometheus metrics once the export path is confirmed.
- **Status**: Draft. Do not treat placeholder names as emitted by current binaries.
- **References**: `deploy/OBSERVABILITY_NOTES.md`, `deploy/prometheus-rules/meritium-alerts.yml`, `deploy/prometheus-rules/meritium-protocol-alerts.yml`, P0-05 indexer plan.

## 1. Export path context

- `monad-node` exposes OTLP push (`--otel-endpoint`), not a native Prometheus `/metrics` endpoint (per `OBSERVABILITY_NOTES.md`).
- `deploy/prometheus.yml` currently scrapes node targets that may be non-functional until collector/exporter mapping is chosen (Option A recommended).
- **Action**: on first instrumented boot, capture emitted metric names/labels and update this mapping.

## 2. Alert/dashboard placeholders → target instrumentation

| Placeholder metric | Intended meaning | Likely source | Labels (suggested) | Notes |
|---|---|---|---|---|
| `monad_consensus_last_block_timestamp_seconds` | Last finalized/committed block timestamp | consensus/node | `instance`, `validator` | Used in M7 and protocol stall alerts |
| `meritium_reward_invariant_mismatch_total` | Counter of reward/system-tx invariant violations | execution/indexer/checker | `type`, `block`? | Requires explicit invariant checks/instrumentation |
| `meritium_agent_reward_mtc_total` | Total agent rewards emitted/accrued | reward/system-tx path | `window` via PromQL | May be derived from tx/value sums |
| `meritium_protocol_fee_mtc_total` | Total protocol fees accrued | reward/system-tx path | - | Must align with 1% fee semantics (M-05) |
| `meritium_reward_indexer_cursor_block` | Indexer cursor (next/safe indexed block) | reward signal indexer | `source` | P0-05 instrumentation target |
| `meritium_reward_indexer_continuity_errors_total` | Continuity/hash/sequence check failures | indexer | `reason` (`hash_mismatch`,`missing_hash`,`hash_conflict`,`sequence`) | Maps to `TaskRewardSignalContinuityError` classes in `chain/meritium-node/src/lib.rs` |
| `meritium_reward_indexer_deduped_logs_total` | Logs skipped by in-batch/store dedupe | indexer | `scope` (`batch`,`store`) | Derived from `TaskRewardSignalIndexReport.deduped_count` / store hits |
| `meritium_reward_indexer_cursor_next_source_block` | Current cursor next source block | indexer | - | `TaskRewardSignalCursorState.next_source_block` |
| `meritium_reward_indexer_safe_head_block` | Safe head considered for indexing | reward signal indexer | - | Derived from chain head - confirmation depth |
| `meritium_reward_indexer_lag_blocks` | `safe_head - cursor` (or equivalent) | indexer/gauge | - | Can be derived if both gauges exist |
| `meritium_reward_indexer_logs_ingested_total` | Logs ingested/applied | indexer | `result`? | |
| `meritium_reward_indexer_logs_deduped_total` | Duplicates skipped | indexer | - | Requires dedupe implementation (P0-05) |
| `meritium_reward_indexer_decode_errors_total` | Decode/validation failures | indexer | `reason` | |
| `meritium_reward_indexer_reorgs_total` | Reorgs detected/handled | indexer | - | Requires reorg handling (P0-05) |
| `meritium_reward_indexer_rpc_errors_total` | Provider/RPC failures | indexer | `method`? | |
| `meritium_reward_indexer_last_success_timestamp_seconds` | Last successful indexing progress | indexer | - | Stall detection |
| `meritium_oracle_health_status` | Oracle health (1 healthy / 0 degraded) | oracle wrapper | `oracle` | Placeholder; define per oracle type |

## 3. Confirmation depth vs delay (P0-05)

- **`reward_delay_blocks`** (existing policy): distance between signal source block and reward emission block.
- **Confirmation depth** (P0-05): blocks behind head before treating source as safe/reorg-resistant.
- Helper added: `safe_latest_source_block(head, confirmation_depth_blocks)` in `chain/meritium-node/src/lib.rs` (pure, no I/O). Caller/indexer integration still required.

## 4. Actual metric names (from `TaskRewardSignalIndexMetrics::to_prometheus()`)

These are the **real** metric names emitted by the P0-08 exporter
(`chain/meritium-node/src/metrics_exporter.rs`):

| Metric | Type | Source field | Notes |
|--------|------|-------------|-------|
| `meritium_indexer_blocks_indexed` | counter | `blocks_indexed` | Source blocks indexed |
| `meritium_indexer_logs_seen` | counter | `logs_seen` | Raw log entries fetched |
| `meritium_indexer_logs_deduped` | counter | `logs_deduped` | Duplicates suppressed |
| `meritium_indexer_entries_pending` | gauge | `entries_pending` | Pending reward entries |
| `meritium_indexer_continuity_errors` | counter | `continuity_errors` | Reorg/hash mismatches |
| `meritium_indexer_provider_errors` | counter | `provider_errors` | RPC failures |
| `meritium_indexer_ingest_errors` | counter | `ingest_errors` | Decode/validation failures |
| `meritium_indexer_policy_errors` | counter | `policy_errors` | Policy violations |
| `meritium_indexer_last_source_block` | gauge | `last_source_block` | Last indexed block |
| `meritium_indexer_last_reward_block` | gauge | `last_reward_block` | Last reward block |
| `meritium_indexer_malformed_logs` | counter | `malformed_logs` | Malformed logs quarantined + alerted (P0-05 isolation path) |

### Alert rule migration

Replace placeholder metrics in `meritium-protocol-alerts.yml` with the above:

```yaml
# Before (placeholder):
- alert: MeritiumRewardIndexerStalled
  expr: meritium_reward_indexer_lag_blocks > 100

# After (actual):
- alert: MeritiumRewardIndexerStalled
  expr: (meritium_indexer_last_source_block - meritium_indexer_last_reward_block) > 100
```

## 5. Next steps

1. Confirm OTLP collector/exporter and metric namespace (Day 9+ style validation).
2. Instrument indexer and protocol checks to emit the above metrics (or equivalents).
3. Update `meritium-protocol-alerts.yml` and dashboards with real names/labels/thresholds.
4. Add `promtool check rules` to CI once metrics are stable.
5. Record mapping decisions in manifest/observability catalog if promoted to contract.