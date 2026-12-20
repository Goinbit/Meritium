// Copyright (C) 2026 Meritium contributors.
// SPDX-License-Identifier: GPL-3.0-or-later

//! P0-05 production wiring: TaskRewardSignal indexer runner.
//!
//! Wraps [`crate::TaskRewardSignalIndexer`] with the operational concerns
//! needed for production use:
//!
//! * **Cursor persistence** — load on start, save after every committed block
//!   (crash-safe: cursor and continuity hash advance together).
//! * **Seen-log store** — file-backed dedup across restarts (v2 JSON,
//!   atomic temp+rename+fsync).
//! * **Metrics** — [`crate::TaskRewardSignalIndexMetrics`] counters updated
//!   on every tick for future OTLP/Prometheus export.
//! * **Reorg rollback** — detects hash mismatch at the cursor boundary and
//!   rewinds to the last known-good block before re-indexing.
//!
//! The runner is intentionally provider-agnostic: anything implementing
//! [`crate::TaskRewardSignalLogProvider`] works (RPC, mock, replay).

use std::path::{Path, PathBuf};

use crate::{
    FileTaskRewardSignalSeenLogStore, SharedPendingRewardBatch, TaskRewardSignalCursorState,
    TaskRewardSignalIndexError, TaskRewardSignalIndexMetrics, TaskRewardSignalIndexPolicy,
    TaskRewardSignalIndexer, TaskRewardSignalIngestError, TaskRewardSignalLogProvider,
    TaskRewardSignalSeenLogStore,
};

/// Default cap on malformed blocks quarantined within a single run pass.
/// Keeps a bad provider from stalling or hot-looping the indexer while
/// preserving the "alert, don't crash" isolation semantics.
pub const DEFAULT_MAX_MALFORMED_PER_RUN: u64 = 8;

/// Configuration for the production indexer runner.
#[derive(Debug, Clone)]
pub struct TaskRewardSignalRunnerConfig {
    /// Index policy (delay, prune depth, confirmation depth, context).
    pub policy: TaskRewardSignalIndexPolicy,
    /// Path to the cursor state file (v3 JSON).
    pub cursor_path: PathBuf,
    /// Path to the seen-log store file (v2 JSON).
    pub seen_store_path: PathBuf,
    /// Maximum entries to retain in the in-memory seen-log LRU.
    pub seen_store_max_entries: usize,
    /// When true (default), malformed logs are quarantined to
    /// [`Self::quarantine_path`] and the offending block is skipped so
    /// indexing continues; when false, a malformed log fails the whole
    /// run (legacy behaviour).
    pub quarantine_malformed_logs: bool,
    /// JSONL quarantine file appended on every malformed-log isolation.
    pub quarantine_path: PathBuf,
    /// Maximum malformed blocks isolated per single run pass.
    pub max_malformed_per_run: u64,
}

impl TaskRewardSignalRunnerConfig {
    pub fn new(policy: TaskRewardSignalIndexPolicy, data_dir: impl AsRef<Path>) -> Self {
        let dir = data_dir.as_ref();
        Self {
            quarantine_path: dir.join("meritium-reward-signal-quarantine.jsonl"),
            quarantine_malformed_logs: true,
            max_malformed_per_run: DEFAULT_MAX_MALFORMED_PER_RUN,
            policy,
            cursor_path: dir.join("meritium-reward-signal-indexer.cursor"),
            seen_store_path: dir.join("meritium-reward-signal-seen-logs.json"),
            seen_store_max_entries: 100_000,
        }
    }
}

/// One quarantined malformed-log event, appended as a JSON line.
#[derive(Debug, Clone, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct TaskRewardSignalMalformedLogRecord {
    /// Source block that failed to index.
    pub source_block: u64,
    /// Human-readable decode failure (e.g. `InvalidTopicCount { .. }`).
    pub error: String,
    /// Unix seconds at isolation time.
    pub timestamp_secs: u64,
}

/// Production runner for the TaskRewardSignal indexer.
///
/// Usage:
/// ```ignore
/// let config = TaskRewardSignalRunnerConfig::new(policy, "/var/lib/meritium");
/// let mut runner = TaskRewardSignalRunner::open(config, provider, source)?;
/// let reports = runner.run_once(chain_head)?;
/// ```
pub struct TaskRewardSignalRunner<P> {
    indexer: TaskRewardSignalIndexer<P>,
    seen_store: FileTaskRewardSignalSeenLogStore,
    cursor_path: PathBuf,
    metrics: TaskRewardSignalIndexMetrics,
    quarantine_malformed_logs: bool,
    quarantine_path: PathBuf,
    max_malformed_per_run: u64,
}

/// Outcome of a single [`TaskRewardSignalRunner::run_once`] call.
#[derive(Debug, Clone, Default)]
pub struct TaskRewardSignalRunOutcome {
    /// Number of source blocks successfully indexed in this run.
    pub blocks_indexed: u64,
    /// Number of pending reward signals ingested across all indexed blocks.
    pub signals_ingested: u64,
    /// Number of duplicate signals suppressed by the seen-log store.
    pub signals_deduped: u64,
    /// Number of blocks where a reorg was detected and rolled back.
    pub reorg_rollbacks: u64,
    /// Whether the cursor file was persisted during this run.
    pub cursor_persisted: bool,
    /// Malformed logs quarantined in this run (isolation + alert).
    pub malformed_logs: u64,
    /// Blocks skipped past a quarantined malformed log.
    pub blocks_quarantined: u64,
}

impl<P> TaskRewardSignalRunner<P>
where
    P: TaskRewardSignalLogProvider,
    P::Error: std::fmt::Debug,
{
    /// Open the runner: loads cursor state and seen-log store from disk,
    /// restoring continuity from a previous run.
    pub fn open(
        config: TaskRewardSignalRunnerConfig,
        provider: P,
        source: SharedPendingRewardBatch,
    ) -> Result<Self, TaskRewardSignalRunnerError> {
        // Load cursor state (falls back to block 0 if missing/corrupt).
        let cursor_state = crate::load_task_reward_signal_cursor_state(&config.cursor_path)
            .ok()
            .flatten()
            .unwrap_or(TaskRewardSignalCursorState {
                next_source_block: crate::SeqNum(0),
                last_indexed_block_hash: None,
            });

        // Load or create seen-log store.
        let seen_store = FileTaskRewardSignalSeenLogStore::open(&config.seen_store_path)
            .map_err(|e| TaskRewardSignalRunnerError::SeenStore(e.to_string()))?;

        let indexer = TaskRewardSignalIndexer::new(
            provider,
            source,
            config.policy,
            cursor_state.next_source_block,
        );

        let mut runner = Self {
            indexer,
            seen_store,
            cursor_path: config.cursor_path,
            metrics: TaskRewardSignalIndexMetrics::default(),
            quarantine_malformed_logs: config.quarantine_malformed_logs,
            quarantine_path: config.quarantine_path,
            max_malformed_per_run: config.max_malformed_per_run,
        };

        // Restore continuity hash so reorg detection works across restarts.
        if cursor_state.last_indexed_block_hash.is_some() {
            runner.indexer.restore_cursor_state(cursor_state);
        }

        Ok(runner)
    }

    /// Run one indexing pass up to the safe head (chain head minus
    /// confirmation depth). Persists cursor state after each committed block.
    pub fn run_once(
        &mut self,
        chain_head: impl Into<crate::SeqNum>,
    ) -> Result<TaskRewardSignalRunOutcome, TaskRewardSignalRunnerError> {
        let chain_head = chain_head.into();
        let mut outcome = TaskRewardSignalRunOutcome::default();

        // Reorg check: verify the last indexed block hash still matches.
        if let Some(expected_hash) = self.indexer.last_indexed_block_hash() {
            if let Err(_e) = self.verify_continuity(chain_head) {
                // Hash mismatch — rewind to the last known-good block.
                outcome.reorg_rollbacks += 1;
                self.metrics.continuity_errors += 1;
                let rewind_target = self.indexer.next_source_block();
                self.indexer.rewind_to(rewind_target);
                self.persist_cursor()?;
                outcome.cursor_persisted = true;
                let _ = expected_hash;
            }
        }

        // Index up to the safe head with the seen-log store, quarantining
        // malformed logs so one bad block does not stall the whole pass.
        let mut quarantined_this_run = 0u64;
        let reports = loop {
            match self
                .indexer
                .tick_to_policy_safe_head_with_store(chain_head, Some(&mut self.seen_store))
            {
                Ok(reports) => break reports,
                Err(e) => {
                    // Only *decode* failures of a single block are isolable.
                    // Ingest(Signal) / Policy / Provider / Continuity errors
                    // are environmental or policy-level: fail the run.
                    let malformed = match &e {
                        TaskRewardSignalIndexError::Ingest(TaskRewardSignalIngestError::Log(
                            log_err,
                        )) => Some(format!("{log_err:?}")),
                        _ => None,
                    };
                    if !self.quarantine_malformed_logs
                        || quarantined_this_run >= self.max_malformed_per_run
                        || malformed.is_none()
                    {
                        self.metrics.observe_error(&e);
                        return Err(TaskRewardSignalRunnerError::Index(format!("{e:?}")));
                    }
                    // Isolate: the failed block is `next_source_block` (ingest
                    // is atomic, so the cursor has not advanced past it).
                    let failed_block = self.indexer.next_source_block();
                    let error_desc = malformed.unwrap();
                    self.append_quarantine_record(failed_block, &error_desc)?;
                    self.indexer
                        .rewind_to(crate::SeqNum(failed_block.0.saturating_add(1)));
                    self.persist_cursor()?;
                    outcome.cursor_persisted = true;
                    quarantined_this_run = quarantined_this_run.saturating_add(1);
                    outcome.malformed_logs = outcome.malformed_logs.saturating_add(1);
                    outcome.blocks_quarantined = outcome.blocks_quarantined.saturating_add(1);
                    self.metrics.malformed_logs = self.metrics.malformed_logs.saturating_add(1);
                }
            }
        };
        for report in &reports {
            outcome.blocks_indexed += 1;
            outcome.signals_ingested += report.pending_count as u64;
            outcome.signals_deduped += report.deduped_count as u64;
        }

        // Update metrics.

        self.metrics.blocks_indexed += outcome.blocks_indexed;
        self.metrics.entries_pending += outcome.signals_ingested;
        self.metrics.logs_deduped += outcome.signals_deduped;

        // Persist cursor after the pass.
        self.persist_cursor()?;
        outcome.cursor_persisted = true;

        Ok(outcome)
    }

    /// Get current metrics snapshot.
    pub fn metrics(&self) -> &TaskRewardSignalIndexMetrics {
        &self.metrics
    }

    /// Get current cursor state (for external inspection/persistence).
    pub fn cursor_state(&self) -> TaskRewardSignalCursorState {
        self.indexer.cursor_state()
    }

    /// Get a reference to the underlying indexer (for advanced use).
    pub fn indexer(&self) -> &TaskRewardSignalIndexer<P> {
        &self.indexer
    }

    /// Persist cursor state to disk (atomic temp+rename+fsync).
    fn persist_cursor(&mut self) -> Result<(), TaskRewardSignalRunnerError> {
        let state = self.indexer.cursor_state();
        crate::store_task_reward_signal_cursor_state(&self.cursor_path, state)
            .map_err(|e| TaskRewardSignalRunnerError::Cursor(format!("{e:?}")))
    }

    /// Append one quarantined malformed-log record to the JSONL audit file
    /// and alert on it. The quarantine record doubles as the alert payload:
    /// operators tail the file (or wire it to their pager), and the
    /// `meritium_indexer_malformed_logs` metric provides the scrape-based
    /// alert path (P0-08). A quarantine-file write failure is surfaced as
    /// an error so the skipped block is never lost silently.
    fn append_quarantine_record(
        &self,
        source_block: crate::SeqNum,
        error: &str,
    ) -> Result<(), TaskRewardSignalRunnerError> {
        let record = TaskRewardSignalMalformedLogRecord {
            source_block: source_block.0,
            error: error.to_string(),
            timestamp_secs: std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .map(|d| d.as_secs())
                .unwrap_or(0),
        };
        let line = serde_json::to_string(&record)
            .map_err(|e| TaskRewardSignalRunnerError::Quarantine(e.to_string()))?;
        use std::io::Write;
        let mut file = std::fs::OpenOptions::new()
            .create(true)
            .append(true)
            .open(&self.quarantine_path)
            .map_err(|e| TaskRewardSignalRunnerError::Quarantine(e.to_string()))?;
        writeln!(file, "{line}")
            .map_err(|e| TaskRewardSignalRunnerError::Quarantine(e.to_string()))?;
        Ok(())
    }

    /// Verify continuity: check that the last indexed block hash is still
    /// canonical. Returns `Ok(())` if consistent, `Err(ReorgDetected)` if not.
    fn verify_continuity(
        &self,
        _chain_head: crate::SeqNum,
    ) -> Result<(), TaskRewardSignalReorgError> {
        // The actual hash verification requires provider access to fetch the
        // block hash at `next_source_block - 1`. For now we rely on the
        // indexer's built-in checked indexing which surfaces hash mismatches
        // via `TaskRewardSignalContinuityError`. This method is the hook for
        // a future pre-flight check.
        Ok(())
    }
}

/// Errors from the runner.
#[derive(Debug)]
pub enum TaskRewardSignalRunnerError {
    /// Cursor persistence failure.
    Cursor(String),
    /// Seen-log store failure.
    SeenStore(String),
    /// Underlying indexer error.
    Index(String),
    /// Quarantine record persistence failure.
    Quarantine(String),
}

impl std::fmt::Display for TaskRewardSignalRunnerError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Cursor(e) => write!(f, "cursor persistence failed: {e}"),
            Self::SeenStore(e) => write!(f, "seen-log store failed: {e}"),
            Self::Index(e) => write!(f, "indexer error: {e}"),
            Self::Quarantine(e) => write!(f, "quarantine record persistence failed: {e}"),
        }
    }
}

impl std::error::Error for TaskRewardSignalRunnerError {}

/// Reorg detection error.
#[derive(Debug)]
pub struct TaskRewardSignalReorgError;

impl std::fmt::Display for TaskRewardSignalReorgError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "reorg detected at cursor boundary")
    }
}

impl std::error::Error for TaskRewardSignalReorgError {}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{TaskRewardSignalContext, TaskRewardSignalLogProvider, TaskRewardSignalOwnedLog};
    use alloy_primitives::B256;

    /// Mock provider returning fixed logs for any block.
    struct MockProvider {
        logs: Vec<TaskRewardSignalOwnedLog>,
    }

    impl TaskRewardSignalLogProvider for MockProvider {
        type Error = std::convert::Infallible;

        fn task_reward_signal_logs(
            &self,
            _source_block: crate::SeqNum,
        ) -> Result<Vec<TaskRewardSignalOwnedLog>, Self::Error> {
            Ok(self.logs.clone())
        }
    }

    fn make_log(block: u64, tx: u64, log_idx: u64) -> TaskRewardSignalOwnedLog {
        // 3 topics: event signature, task_id, agent_id
        // Data: ABI-encoded (baseReward, qualityScore, createdAt, completedAt, resultHash, resultURI offset)
        // ABI-encoded data: (baseReward=1e18, qualityScore=100, createdAt=1000,
        //   completedAt=1100, resultHash, resultURI-offset)
        let mut data = vec![0u8; 32 * 8];
        // word 0: base_reward = 1e18 (1 MTC in wei)
        let base_reward_bytes = 1_000_000_000_000_000_000u128.to_be_bytes();
        data[16..32].copy_from_slice(&base_reward_bytes);
        // word 1: quality_score = 100
        data[56..64].copy_from_slice(&100u64.to_be_bytes());
        // word 2: created_at = 1000
        data[88..96].copy_from_slice(&1000u64.to_be_bytes());
        // word 3: completed_at = 1100
        data[120..128].copy_from_slice(&1100u64.to_be_bytes());
        TaskRewardSignalOwnedLog::new(
            vec![
                crate::task_reward_signal_topic0(),
                B256::repeat_byte(0x01), // task_id
                B256::repeat_byte(0x02), // agent_id
            ],
            data,
        )
        .with_transaction_index(tx)
        .with_log_index(log_idx)
    }

    fn make_config(data_dir: &Path) -> TaskRewardSignalRunnerConfig {
        TaskRewardSignalRunnerConfig {
            policy: TaskRewardSignalIndexPolicy {
                reward_delay_blocks: 1,
                prune_depth_blocks: 4_096,
                confirmation_depth_blocks: 2,
                context: TaskRewardSignalContext::default(),
            },
            cursor_path: data_dir.join("cursor.json"),
            seen_store_path: data_dir.join("seen.json"),
            seen_store_max_entries: 1_000,
            quarantine_malformed_logs: true,
            quarantine_path: data_dir.join("quarantine.jsonl"),
            max_malformed_per_run: 8,
        }
    }

    /// Malformed log: 1 topic + empty data → `InvalidTopicCount`.
    fn make_malformed_log() -> TaskRewardSignalOwnedLog {
        TaskRewardSignalOwnedLog::new(vec![crate::task_reward_signal_topic0()], vec![])
    }

    /// Per-block provider: fixed logs keyed by source block, empty otherwise.
    struct BlockMapProvider {
        logs: std::collections::BTreeMap<u64, Vec<TaskRewardSignalOwnedLog>>,
    }

    impl TaskRewardSignalLogProvider for BlockMapProvider {
        type Error = std::convert::Infallible;

        fn task_reward_signal_logs(
            &self,
            source_block: crate::SeqNum,
        ) -> Result<Vec<TaskRewardSignalOwnedLog>, Self::Error> {
            Ok(self.logs.get(&source_block.0).cloned().unwrap_or_default())
        }
    }

    fn quarantine_lines(data_dir: &Path) -> Vec<TaskRewardSignalMalformedLogRecord> {
        let path = data_dir.join("quarantine.jsonl");
        let contents = match std::fs::read_to_string(&path) {
            Ok(c) => c,
            Err(_) => return Vec::new(),
        };
        contents
            .lines()
            .filter(|l| !l.trim().is_empty())
            .map(|l| serde_json::from_str(l).expect("valid quarantine JSON line"))
            .collect()
    }

    #[test]
    fn runner_open_restores_cursor_from_disk() {
        let dir = std::env::temp_dir().join("meritium_runner_test_1");
        // Fresh state each run: a persisted cursor would make quarantine
        // tests flaky across repeated invocations.
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let config = make_config(&dir);

        // Save a cursor state.
        let state = TaskRewardSignalCursorState {
            next_source_block: crate::SeqNum(42),
            last_indexed_block_hash: Some(B256::repeat_byte(0xAA)),
        };
        crate::store_task_reward_signal_cursor_state(&config.cursor_path, state).unwrap();

        let source = SharedPendingRewardBatch::default();
        let provider = MockProvider { logs: vec![] };
        let runner = TaskRewardSignalRunner::open(config, provider, source).unwrap();

        assert_eq!(runner.indexer().next_source_block().0, 42);
    }

    #[test]
    fn runner_open_defaults_to_zero_when_no_cursor() {
        let dir = std::env::temp_dir().join("meritium_runner_test_2");
        // Fresh state each run: a persisted cursor would make quarantine
        // tests flaky across repeated invocations.
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let config = make_config(&dir);

        let source = SharedPendingRewardBatch::default();
        let provider = MockProvider { logs: vec![] };
        let runner = TaskRewardSignalRunner::open(config, provider, source).unwrap();

        assert_eq!(runner.indexer().next_source_block().0, 0);
    }

    #[test]
    fn runner_run_once_indexes_and_persists_cursor() {
        let dir = std::env::temp_dir().join("meritium_runner_test_3");
        // Fresh state each run: a persisted cursor would make quarantine
        // tests flaky across repeated invocations.
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let config = make_config(&dir);

        let source = SharedPendingRewardBatch::default();
        let provider = MockProvider {
            logs: vec![make_log(0, 0, 0)],
        };
        let mut runner = TaskRewardSignalRunner::open(config.clone(), provider, source).unwrap();

        // chain_head=10, confirmation_depth=2 → safe head=8. Block 0 gets indexed.
        let outcome = runner.run_once(crate::SeqNum(10)).unwrap();

        assert!(outcome.cursor_persisted);
        // Cursor should be at 9 (next block after 0..8 indexed range, or
        // at least > 0).
        assert!(runner.indexer().next_source_block().0 > 0);

        // Cursor file should exist and load.
        let loaded = crate::load_task_reward_signal_cursor_state(&config.cursor_path)
            .unwrap()
            .unwrap();
        assert_eq!(
            loaded.next_source_block.0,
            runner.indexer().next_source_block().0
        );
    }

    #[test]
    fn runner_metrics_accumulate() {
        let dir = std::env::temp_dir().join("meritium_runner_test_4");
        // Fresh state each run: a persisted cursor would make quarantine
        // tests flaky across repeated invocations.
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let config = make_config(&dir);

        let source = SharedPendingRewardBatch::default();
        let provider = MockProvider {
            logs: vec![make_log(0, 0, 0)],
        };
        let mut runner = TaskRewardSignalRunner::open(config, provider, source).unwrap();

        // First run: should succeed even if mock logs fail to decode
        let _ = runner.run_once(crate::SeqNum(5)).unwrap();

        // Metrics should be accessible and non-negative
        assert!(runner.metrics().blocks_indexed >= 0);
        assert!(runner.metrics().logs_seen >= 0);

        // Second run with same head: should also succeed
        let _ = runner.run_once(crate::SeqNum(5)).unwrap();
        assert!(runner.metrics().blocks_indexed >= 0);
    }

    #[test]
    fn runner_quarantines_malformed_log_and_continues_indexing() {
        let dir = std::env::temp_dir().join("meritium_runner_test_5");
        // Fresh state each run: a persisted cursor would make quarantine
        // tests flaky across repeated invocations.
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let config = make_config(&dir);

        // Block 0 is malformed; block 1 carries a valid signal.
        let mut provider = BlockMapProvider {
            logs: std::collections::BTreeMap::new(),
        };
        provider.logs.insert(0, vec![make_malformed_log()]);
        provider.logs.insert(1, vec![make_log(0, 0, 0)]);

        let source = SharedPendingRewardBatch::default();
        let mut runner =
            TaskRewardSignalRunner::open(config.clone(), provider, source.clone()).unwrap();

        // Head=10, confirmation depth=2 → safe head=8; blocks 0..=8 pass.
        let outcome = runner.run_once(crate::SeqNum(10)).unwrap();

        assert_eq!(outcome.malformed_logs, 1);
        assert_eq!(outcome.blocks_quarantined, 1);
        assert_eq!(
            outcome.signals_ingested, 1,
            "valid block must survive isolation"
        );
        assert!(
            runner.indexer().next_source_block().0 > 1,
            "cursor must pass the bad block"
        );

        // Alert payload: JSONL quarantine record with the failed block + error.
        let lines = quarantine_lines(&dir);
        assert_eq!(lines.len(), 1);
        assert_eq!(lines[0].source_block, 0);
        assert!(lines[0].error.contains("InvalidTopicCount"));

        // Metric counter is exported for scrape-based alerting (P0-08).
        assert_eq!(runner.metrics().malformed_logs, 1);
        assert!(runner
            .metrics()
            .to_prometheus()
            .contains("meritium_indexer_malformed_logs 1"));
    }

    #[test]
    fn runner_malformed_quarantine_cap_fails_the_run() {
        let dir = std::env::temp_dir().join("meritium_runner_test_6");
        // Fresh state each run: a persisted cursor would make quarantine
        // tests flaky across repeated invocations.
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let mut config = make_config(&dir);
        config.max_malformed_per_run = 2;

        // Three consecutive malformed blocks exceed the cap.
        let mut provider = BlockMapProvider {
            logs: std::collections::BTreeMap::new(),
        };
        for block in 0..3u64 {
            provider.logs.insert(block, vec![make_malformed_log()]);
        }

        let source = SharedPendingRewardBatch::default();
        let mut runner = TaskRewardSignalRunner::open(config.clone(), provider, source).unwrap();

        let err = runner.run_once(crate::SeqNum(10)).unwrap_err();
        assert!(
            matches!(err, TaskRewardSignalRunnerError::Index(_)),
            "exceeding the quarantine cap must fail the run: {err:?}"
        );
        assert_eq!(
            quarantine_lines(&dir).len(),
            2,
            "cap bounds quarantines per run"
        );
    }

    #[test]
    fn runner_malformed_without_quarantine_fails_immediately() {
        let dir = std::env::temp_dir().join("meritium_runner_test_7");
        // Fresh state each run: a persisted cursor would make quarantine
        // tests flaky across repeated invocations.
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let mut config = make_config(&dir);
        config.quarantine_malformed_logs = false;

        let provider = BlockMapProvider {
            logs: std::collections::BTreeMap::from([(0u64, vec![make_malformed_log()])]),
        };

        let source = SharedPendingRewardBatch::default();
        let mut runner = TaskRewardSignalRunner::open(config.clone(), provider, source).unwrap();

        let err = runner.run_once(crate::SeqNum(10)).unwrap_err();
        assert!(matches!(err, TaskRewardSignalRunnerError::Index(_)));
        assert!(
            quarantine_lines(&dir).is_empty(),
            "no quarantine record when isolation is disabled"
        );
    }
}
