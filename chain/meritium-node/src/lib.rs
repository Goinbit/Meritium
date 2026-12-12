// Copyright (C) 2026 Meritium contributors.
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.

//! Meritium node integration hooks (M7).
//!
//! This crate is the glue between:
//!
//! * `chain/poaw-engine` — PoAW scoring engine that produces `RewardResult`
//!   values from task submissions
//! * `monad-fork/monad-bft/monad-system-calls` — Monad's consensus
//!   system-transaction generator, extended in M6 with
//!   `generate_system_transactions_with_agent_rewards`
//!
//! At block proposal time, `monad-node` (or any node binary embedding the
//! Meritium hooks) should invoke [`AgentRewardOracle::rewards_for_block`]
//! and pass the returned entries into
//! `SystemTransactionGenerator::generate_system_transactions_with_agent_rewards`.
//!
//! # Integration outline (for monad-node patch)
//!
//! Around `monad-state/src/consensus.rs` proposal generation:
//!
//! ```text
//! // BEFORE (upstream):
//! let txs = SystemTransactionGenerator::generate_system_transactions(
//!     seq_num, epoch, parent_epoch, author, nonce, &chain_config,
//! );
//!
//! // AFTER (Meritium):
//! let rewards = oracle.rewards_for_block(seq_num, epoch, author);
//! let txs = SystemTransactionGenerator::generate_system_transactions_with_agent_rewards(
//!     seq_num, epoch, parent_epoch, author, nonce, &chain_config, rewards,
//! );
//! ```
//!
//! The concrete oracle implementation is chosen at node startup. In
//! production, [`PoawAgentRewardOracle`] reads from the Agent state
//! partition (M5) and scores via PoAWEngine (M6 blueprint §5.1-§5.2).
//! Tests and dry-run binaries can use [`NoopAgentRewardOracle`] or
//! [`StaticAgentRewardOracle`] to bypass scoring.

use std::{
    collections::BTreeMap,
    fs, io,
    path::Path,
    sync::{Arc, RwLock},
};

use alloy_primitives::{Address, B256, U256};
use monad_system_calls::{
    agent_audit_contract::AgentAuditEntry, agent_registration_contract::AgentRegistrationEntry,
    agent_reward_contract::AgentRewardEntry, agent_verification_contract::AgentVerificationEntry,
};
use monad_types::{Epoch, SeqNum};

use meritium_poaw_engine::{
    select_verifiers, AgentTier, PoAWEngine, RewardResult, TaskSubmission, TaskType, VRFEngine,
};

pub mod agent_registration_oracle;
pub mod indexer_runner;
pub mod metrics_exporter;
pub mod node_bundle;
pub mod validator_registry;
pub use node_bundle::{build_oracle_bundle, MeritiumBundleInputs, MeritiumOracleBundle};

// ----------------------------------------------------------------------------
// Oracle trait
// ----------------------------------------------------------------------------

/// Contract between the node consensus layer and the Meritium reward source.
///
/// Every block's proposer calls [`Self::rewards_for_block`] once and feeds
/// the output into `SystemTransactionGenerator::
/// generate_system_transactions_with_agent_rewards` (from M6). Validators
/// must independently re-derive the same list from the same inputs, so
/// implementations MUST be deterministic — given identical block context
/// and chain state, they MUST return identical results.
pub trait AgentRewardOracle: Send + Sync {
    /// Produce the ordered list of PoAW reward credits for the block being
    /// proposed at `seq_num` / `epoch` by `block_author`. Returning an
    /// empty vec is valid — it means "no Agent rewards this block".
    fn rewards_for_block(
        &self,
        seq_num: SeqNum,
        epoch: Epoch,
        block_author: Address,
    ) -> Vec<AgentRewardEntry>;
}

// ----------------------------------------------------------------------------
// Deterministic test/dry-run implementations
// ----------------------------------------------------------------------------

/// Oracle that always returns no rewards. Useful for:
/// * Monad-compat boot mode (chain with Agent features disabled)
/// * Dev-net bring-up before PoAW wiring is complete
/// * Unit tests that want to assert the M6 "no rewards == upstream" path
#[derive(Debug, Clone, Default)]
pub struct NoopAgentRewardOracle;

impl AgentRewardOracle for NoopAgentRewardOracle {
    fn rewards_for_block(
        &self,
        _seq_num: SeqNum,
        _epoch: Epoch,
        _block_author: Address,
    ) -> Vec<AgentRewardEntry> {
        Vec::new()
    }
}

/// Oracle that returns a pre-populated static list regardless of block
/// context. Intended for integration tests where the caller wants to
/// exercise the system-call wiring without running the PoAW engine.
#[derive(Debug, Clone, Default)]
pub struct StaticAgentRewardOracle {
    rewards: Vec<AgentRewardEntry>,
}

impl StaticAgentRewardOracle {
    pub fn new(rewards: Vec<AgentRewardEntry>) -> Self {
        Self { rewards }
    }
}

impl AgentRewardOracle for StaticAgentRewardOracle {
    fn rewards_for_block(
        &self,
        _seq_num: SeqNum,
        _epoch: Epoch,
        _block_author: Address,
    ) -> Vec<AgentRewardEntry> {
        self.rewards.clone()
    }
}

// ----------------------------------------------------------------------------
// B5: HalvingAwareRewardOracle — Static base entries with per-block halving.
// ----------------------------------------------------------------------------

/// Static reward entries (e.g. Phase A 5 Agent + 1% Fund) with halving
/// applied per block via `EmissionSchedule::halve_reward_at_block`.
///
/// Determinism contract: given identical `seq_num`, all validators must
/// derive identical halving factor and identical scaled `reward_amount`.
/// We satisfy this by depending only on `seq_num.0` and the halving interval
/// taken from `meritium_poaw_engine::EmissionSchedule`, which is the **devnet**
/// interval (2,000,000 blocks).
///
/// ⚠️ This oracle therefore encodes the devnet schedule. Do not wire it into a
/// mainnet proposer as-is: mainnet halves every
/// `monad_system_calls::halving_interval_blocks(chain_id)` blocks
/// (63,072,000, see M-12). The live path uses `SystemCallAlignedRewardOracle`,
/// which takes the interval from the chain id.
///
/// # When does an entry get dropped?
///
/// If the per-entry `reward_amount` shifts to zero (block_num is far
/// enough into the future that the smallest tracked unit halves to 0),
/// the entry is omitted from the returned vec rather than emitted as a
/// zero-value system transaction. C++ system-tx validation rejects
/// zero-value reward txs (see validate_system_transaction.cpp).
///
/// # Example
///
/// ```ignore
/// // Doctest is `ignore`d because monad-system-calls is a path dep that
/// // requires monad-bft Meritium fork to be checked out (agent_*_contract
/// // modules). The unit tests in `meritium-node/tests/oracle_test.rs` cover
/// // the same scenarios at compile time when the full source tree is present.
/// use alloy_primitives::{Address, B256, U256};
/// use meritium_node::{AgentRewardOracle, HalvingAwareRewardOracle};
/// use monad_system_calls::agent_reward_contract::AgentRewardEntry;
/// use monad_types::{Epoch, SeqNum};
///
/// let entries = vec![AgentRewardEntry {
///     agent_id: B256::ZERO,
///     poaw_score: 0,
///     reward_amount: U256::from(594_000_000_000_000_000u128),
/// }];
/// let oracle = HalvingAwareRewardOracle::new(entries);
///
/// // Block 0 → no halving
/// assert_eq!(
///     oracle.rewards_for_block(SeqNum(0), Epoch(1), Address::ZERO)[0].reward_amount,
///     U256::from(594_000_000_000_000_000u128)
/// );
/// // Block at first halving boundary → /2
/// assert_eq!(
///     oracle.rewards_for_block(SeqNum(2_000_000), Epoch(1), Address::ZERO)[0].reward_amount,
///     U256::from(297_000_000_000_000_000u128)
/// );
/// ```
#[derive(Debug, Clone, Default)]
pub struct HalvingAwareRewardOracle {
    base_entries: Vec<AgentRewardEntry>,
}

impl HalvingAwareRewardOracle {
    pub fn new(base_entries: Vec<AgentRewardEntry>) -> Self {
        Self { base_entries }
    }

    /// Borrow the unscaled base entries (for test/audit).
    pub fn base_entries(&self) -> &[AgentRewardEntry] {
        &self.base_entries
    }
}

impl AgentRewardOracle for HalvingAwareRewardOracle {
    fn rewards_for_block(
        &self,
        seq_num: SeqNum,
        _epoch: Epoch,
        _block_author: Address,
    ) -> Vec<AgentRewardEntry> {
        use meritium_poaw_engine::EmissionSchedule;

        let halving_count = EmissionSchedule::halving_count_at_block(seq_num.0);
        let shift = halving_count.min(127) as usize;

        self.base_entries
            .iter()
            .filter_map(|entry| {
                // U256 right-shift by usize is safe for shift < 256.
                // We've already capped at 127 above to avoid undefined behaviour.
                let scaled = entry.reward_amount >> shift;
                if scaled.is_zero() {
                    None
                } else {
                    Some(AgentRewardEntry {
                        agent_id: entry.agent_id,
                        poaw_score: entry.poaw_score,
                        reward_amount: scaled,
                    })
                }
            })
            .collect()
    }
}

// ----------------------------------------------------------------------------
// PoAW-driven oracle
// ----------------------------------------------------------------------------

/// Convert a single [`RewardResult`] from `chain/poaw-engine` scoring into
/// the on-chain [`AgentRewardEntry`] carried by the M6 system-transaction.
///
/// * `agent_id`: 32-byte Meritium Agent identifier (key into the Agent
///   state partition, M5)
/// * `poaw_score`: quality score (0..=100) — the same number fed into the
///   scoring pipeline, preserved for validator re-derivation
/// * `reward_amount`: `RewardResult::final_reward` promoted from `u128`
///   to the 256-bit `U256` expected by EVM
pub fn reward_entry_from_result(
    agent_id: B256,
    poaw_score: u64,
    result: &RewardResult,
) -> AgentRewardEntry {
    AgentRewardEntry {
        agent_id,
        poaw_score,
        reward_amount: U256::from(result.final_reward),
    }
}

/// A batch of completed tasks waiting to be rewarded in the next block.
///
/// In production, `monad-node`'s proposal path pulls this from:
/// 1. Agent state partition (M5) — agent identity / tier / reputation
/// 2. TaskMarket contract storage — task submissions finalised in the
///    previous block
///
/// The library caller assembles this struct; we keep the sourcing
/// explicit rather than hiding it inside the oracle to preserve
/// determinism and make the caller responsible for block-version pinning.
#[derive(Debug, Clone, Default)]
pub struct PendingRewardBatch {
    pub entries: Vec<PendingRewardItem>,
}

#[derive(Debug, Clone)]
pub struct PendingRewardItem {
    pub agent_id: B256,
    pub submission: TaskSubmission,
}

#[derive(Debug, Clone, Default)]
pub struct SharedPendingRewardBatch {
    inner: Arc<RwLock<BTreeMap<u64, PendingRewardBatch>>>,
}

impl SharedPendingRewardBatch {
    pub fn new(pending: PendingRewardBatch) -> Self {
        let source = Self::default();
        source.set(pending);
        source
    }

    /// Compatibility helper for tests/tools that do not need block scoping.
    /// Runtime reward production should prefer [`Self::set_for_block`].
    pub fn set(&self, pending: PendingRewardBatch) {
        self.set_for_block(SeqNum(0), pending);
    }

    /// Compatibility helper for tests/tools that do not need block scoping.
    /// Runtime reward production should prefer [`Self::snapshot_for_block`].
    pub fn snapshot(&self) -> PendingRewardBatch {
        self.snapshot_for_block(SeqNum(0))
    }

    pub fn set_for_block(&self, seq_num: SeqNum, pending: PendingRewardBatch) {
        self.inner
            .write()
            .expect("pending reward batch lock poisoned")
            .insert(seq_num.0, pending);
    }

    pub fn snapshot_for_block(&self, seq_num: SeqNum) -> PendingRewardBatch {
        self.inner
            .read()
            .expect("pending reward batch lock poisoned")
            .get(&seq_num.0)
            .cloned()
            .unwrap_or_default()
    }

    pub fn prune_before(&self, seq_num: SeqNum) {
        self.inner
            .write()
            .expect("pending reward batch lock poisoned")
            .retain(|block_num, _| *block_num >= seq_num.0);
    }

    /// Remove pending reward batches at or after `seq_num` (reorg rollback helper).
    pub fn prune_at_or_after(&self, seq_num: SeqNum) {
        self.inner
            .write()
            .expect("pending reward batch lock poisoned")
            .retain(|block_num, _| *block_num < seq_num.0);
    }

    /// Remove a single pending reward batch for a block (if present).
    pub fn remove_block(&self, seq_num: SeqNum) -> Option<PendingRewardBatch> {
        self.inner
            .write()
            .expect("pending reward batch lock poisoned")
            .remove(&seq_num.0)
    }

    /// Clear all pending reward batches (operator/recovery use; destructive).
    pub fn clear(&self) {
        self.inner
            .write()
            .expect("pending reward batch lock poisoned")
            .clear();
    }
}

/// MVP default used when TaskMarket does not emit a task-specific
/// expected-time field. It matches the TaskMarket deadline constant.
pub const TASK_REWARD_SIGNAL_DEFAULT_EXPECTED_TIME_SECS: u64 = 7 * 24 * 60 * 60;

/// Chain event shape emitted by `TaskMarket.TaskRewardSignal`.
///
/// This is intentionally storage/event-shaped, not PoAW-engine-shaped:
/// the bridge converts it into [`TaskSubmission`] only after applying the
/// deterministic context below.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct TaskRewardSignal {
    pub task_id: B256,
    pub agent_id: B256,
    pub base_reward: U256,
    pub quality_score: u64,
    pub created_at_secs: u64,
    pub completed_at_secs: u64,
}

/// Deterministic defaults needed to convert a TaskMarket reward signal
/// into a PoAW [`TaskSubmission`].
///
/// Later event-indexer wiring can fill these from AgentRegistry,
/// ReputationOracle, and the event block number. Keeping them explicit
/// prevents hidden RPC reads inside the consensus reward oracle.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct TaskRewardSignalContext {
    pub task_type: TaskType,
    pub expected_time_secs: u64,
    pub agent_tier: AgentTier,
    pub agent_reputation: u64,
    pub submission_block: u64,
    pub completion_block: u64,
}

impl Default for TaskRewardSignalContext {
    fn default() -> Self {
        Self {
            task_type: TaskType::Compute,
            expected_time_secs: TASK_REWARD_SIGNAL_DEFAULT_EXPECTED_TIME_SECS,
            agent_tier: AgentTier::Tier1,
            agent_reputation: 500,
            submission_block: 0,
            completion_block: 0,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TaskRewardSignalError {
    InvalidQualityScore(u64),
    ZeroBaseReward,
    BaseRewardTooLarge(U256),
    CompletedBeforeCreated {
        created_at_secs: u64,
        completed_at_secs: u64,
    },
    ZeroExpectedTime,
}

pub fn pending_reward_item_from_signal(
    signal: &TaskRewardSignal,
    context: TaskRewardSignalContext,
) -> Result<PendingRewardItem, TaskRewardSignalError> {
    if signal.quality_score > 100 {
        return Err(TaskRewardSignalError::InvalidQualityScore(
            signal.quality_score,
        ));
    }

    if signal.completed_at_secs < signal.created_at_secs {
        return Err(TaskRewardSignalError::CompletedBeforeCreated {
            created_at_secs: signal.created_at_secs,
            completed_at_secs: signal.completed_at_secs,
        });
    }

    if context.expected_time_secs == 0 {
        return Err(TaskRewardSignalError::ZeroExpectedTime);
    }

    let base_reward = signal
        .base_reward
        .try_into()
        .map_err(|_| TaskRewardSignalError::BaseRewardTooLarge(signal.base_reward))?;
    if base_reward == 0 {
        return Err(TaskRewardSignalError::ZeroBaseReward);
    }

    let completion_time_secs = signal.completed_at_secs - signal.created_at_secs;

    Ok(PendingRewardItem {
        agent_id: signal.agent_id,
        submission: TaskSubmission::new(
            signal.agent_id.0,
            signal.task_id.0,
            context.task_type,
            base_reward,
            signal.quality_score as u8,
            completion_time_secs,
            context.expected_time_secs,
            context.agent_tier,
            context.agent_reputation,
            context.submission_block,
            context.completion_block,
        ),
    })
}

pub fn pending_reward_batch_from_signals<'a>(
    signals: impl IntoIterator<Item = &'a TaskRewardSignal>,
    context: TaskRewardSignalContext,
) -> Result<PendingRewardBatch, TaskRewardSignalError> {
    let entries = signals
        .into_iter()
        .map(|signal| pending_reward_item_from_signal(signal, context))
        .collect::<Result<Vec<_>, _>>()?;
    Ok(PendingRewardBatch { entries })
}

pub const TASK_REWARD_SIGNAL_EVENT_SIGNATURE: &str =
    "TaskRewardSignal(bytes32,bytes32,uint256,uint256,uint64,uint64,bytes32,string)";

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TaskRewardSignalLogError {
    InvalidTopicCount { expected: usize, actual: usize },
    WrongTopic0,
    DataTooShort { min_len: usize, actual_len: usize },
    IntegerTooLarge { field: &'static str, value: U256 },
}

pub fn task_reward_signal_topic0() -> B256 {
    B256::from(alloy_primitives::keccak256(
        TASK_REWARD_SIGNAL_EVENT_SIGNATURE.as_bytes(),
    ))
}

pub fn decode_task_reward_signal_log(
    topics: &[B256],
    data: &[u8],
) -> Result<TaskRewardSignal, TaskRewardSignalLogError> {
    if topics.len() != 3 {
        return Err(TaskRewardSignalLogError::InvalidTopicCount {
            expected: 3,
            actual: topics.len(),
        });
    }
    if topics[0] != task_reward_signal_topic0() {
        return Err(TaskRewardSignalLogError::WrongTopic0);
    }

    // Non-indexed event data head:
    // baseReward, qualityScore, createdAt, completedAt, resultHash, resultURI offset.
    const HEAD_WORDS: usize = 6;
    const WORD_BYTES: usize = 32;
    let min_len = HEAD_WORDS * WORD_BYTES;
    if data.len() < min_len {
        return Err(TaskRewardSignalLogError::DataTooShort {
            min_len,
            actual_len: data.len(),
        });
    }

    let base_reward = abi_word_u256(data, 0)?;
    let quality_score = abi_word_u64(data, 1, "quality_score")?;
    let created_at_secs = abi_word_u64(data, 2, "created_at_secs")?;
    let completed_at_secs = abi_word_u64(data, 3, "completed_at_secs")?;

    Ok(TaskRewardSignal {
        task_id: topics[1],
        agent_id: topics[2],
        base_reward,
        quality_score,
        created_at_secs,
        completed_at_secs,
    })
}

#[derive(Debug, Clone, Copy)]
pub struct TaskRewardSignalLogRef<'a> {
    pub topics: &'a [B256],
    pub data: &'a [u8],
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TaskRewardSignalOwnedLog {
    pub topics: Vec<B256>,
    pub data: Vec<u8>,
    /// Optional block hash from RPC log metadata (for reorg detection/cursor binding).
    pub block_hash: Option<B256>,
    /// Optional transaction hash from RPC log metadata (for idempotency keys).
    pub transaction_hash: Option<B256>,
    /// Optional transaction index from RPC log metadata (for deterministic ordering).
    pub transaction_index: Option<u64>,
    /// Optional log index from RPC log metadata (for idempotency keys).
    pub log_index: Option<u64>,
}

impl TaskRewardSignalOwnedLog {
    pub fn new(topics: Vec<B256>, data: Vec<u8>) -> Self {
        Self {
            topics,
            data,
            block_hash: None,
            transaction_hash: None,
            transaction_index: None,
            log_index: None,
        }
    }

    pub fn as_ref(&self) -> TaskRewardSignalLogRef<'_> {
        TaskRewardSignalLogRef {
            topics: &self.topics,
            data: &self.data,
        }
    }

    pub fn with_block_hash(mut self, block_hash: B256) -> Self {
        self.block_hash = Some(block_hash);
        self
    }

    pub fn with_transaction_hash(mut self, transaction_hash: B256) -> Self {
        self.transaction_hash = Some(transaction_hash);
        self
    }

    pub fn with_transaction_index(mut self, transaction_index: u64) -> Self {
        self.transaction_index = Some(transaction_index);
        self
    }

    pub fn with_log_index(mut self, log_index: u64) -> Self {
        self.log_index = Some(log_index);
        self
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TaskRewardSignalIngestError {
    Log(TaskRewardSignalLogError),
    Signal(TaskRewardSignalError),
}

pub fn ingest_task_reward_signal_logs_for_block<'a>(
    source: &SharedPendingRewardBatch,
    seq_num: SeqNum,
    logs: impl IntoIterator<Item = TaskRewardSignalLogRef<'a>>,
    context: TaskRewardSignalContext,
) -> Result<usize, TaskRewardSignalIngestError> {
    let signals = logs
        .into_iter()
        .map(|log| decode_task_reward_signal_log(log.topics, log.data))
        .collect::<Result<Vec<_>, _>>()
        .map_err(TaskRewardSignalIngestError::Log)?;

    let batch = pending_reward_batch_from_signals(signals.iter(), context)
        .map_err(TaskRewardSignalIngestError::Signal)?;
    let count = batch.entries.len();
    source.set_for_block(seq_num, batch);
    Ok(count)
}

pub trait TaskRewardSignalLogProvider {
    type Error;

    fn task_reward_signal_logs(
        &self,
        source_block: SeqNum,
    ) -> Result<Vec<TaskRewardSignalOwnedLog>, Self::Error>;
}

/// Retry configuration for RPC calls (P0-05: resilient indexing).
#[derive(Debug, Clone)]
pub struct RetryConfig {
    /// Maximum number of retry attempts (0 = no retry).
    pub max_retries: u32,
    /// Initial backoff duration in milliseconds.
    pub initial_backoff_ms: u64,
    /// Maximum backoff duration in milliseconds (exponential cap).
    pub max_backoff_ms: u64,
    /// Multiplier for exponential backoff.
    pub backoff_multiplier: f64,
}

impl Default for RetryConfig {
    fn default() -> Self {
        Self {
            max_retries: 3,
            initial_backoff_ms: 100,
            max_backoff_ms: 5_000,
            backoff_multiplier: 2.0,
        }
    }
}

/// Retry a fallible operation with exponential backoff (P0-05).
///
/// Retries on any error up to `max_retries` times. Sleeps between attempts
/// with exponential backoff capped at `max_backoff_ms`.
pub fn retry_with_backoff<T, E, F>(config: &RetryConfig, mut op: F) -> Result<T, E>
where
    F: FnMut() -> Result<T, E>,
{
    let mut backoff_ms = config.initial_backoff_ms;
    let mut attempt = 0;

    loop {
        match op() {
            Ok(val) => return Ok(val),
            Err(err) => {
                if attempt >= config.max_retries {
                    return Err(err);
                }
                std::thread::sleep(std::time::Duration::from_millis(backoff_ms));
                backoff_ms = ((backoff_ms as f64) * config.backoff_multiplier) as u64;
                backoff_ms = backoff_ms.min(config.max_backoff_ms);
                attempt += 1;
            }
        }
    }
}

#[derive(Debug, Clone)]
pub struct TaskRewardSignalRpcLogProvider {
    rpc_url: String,
    task_market_address: Address,
    client: reqwest::blocking::Client,
    retry_config: RetryConfig,
}

impl TaskRewardSignalRpcLogProvider {
    pub fn new(rpc_url: impl Into<String>, task_market_address: Address) -> Self {
        Self {
            rpc_url: rpc_url.into(),
            task_market_address,
            client: reqwest::blocking::Client::new(),
            retry_config: RetryConfig::default(),
        }
    }

    /// Create with custom retry configuration.
    pub fn with_retry_config(
        rpc_url: impl Into<String>,
        task_market_address: Address,
        retry_config: RetryConfig,
    ) -> Self {
        Self {
            rpc_url: rpc_url.into(),
            task_market_address,
            client: reqwest::blocking::Client::new(),
            retry_config,
        }
    }

    pub fn rpc_url(&self) -> &str {
        &self.rpc_url
    }

    pub fn task_market_address(&self) -> Address {
        self.task_market_address
    }

    pub fn latest_block_number(&self) -> Result<SeqNum, TaskRewardSignalRpcLogProviderError> {
        retry_with_backoff(&self.retry_config, || {
            let response = self
                .client
                .post(&self.rpc_url)
                .json(&build_eth_block_number_request())
                .send()
                .map_err(|err| TaskRewardSignalRpcLogProviderError::Http(err.to_string()))?
                .error_for_status()
                .map_err(|err| TaskRewardSignalRpcLogProviderError::Http(err.to_string()))?
                .json::<serde_json::Value>()
                .map_err(|err| TaskRewardSignalRpcLogProviderError::Http(err.to_string()))?;

            decode_eth_block_number_response(&response)
        })
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum TaskRewardSignalRpcLogProviderError {
    Http(String),
    JsonRpc(String),
    InvalidResponse(&'static str),
    InvalidHex {
        field: &'static str,
        value: String,
        reason: String,
    },
    InvalidFixedBytesLength {
        field: &'static str,
        expected: usize,
        actual: usize,
    },
}

impl TaskRewardSignalLogProvider for TaskRewardSignalRpcLogProvider {
    type Error = TaskRewardSignalRpcLogProviderError;

    fn task_reward_signal_logs(
        &self,
        source_block: SeqNum,
    ) -> Result<Vec<TaskRewardSignalOwnedLog>, Self::Error> {
        retry_with_backoff(&self.retry_config, || {
            let request =
                build_task_reward_signal_get_logs_request(self.task_market_address, source_block);
            let response = self
                .client
                .post(&self.rpc_url)
                .json(&request)
                .send()
                .map_err(|err| TaskRewardSignalRpcLogProviderError::Http(err.to_string()))?
                .error_for_status()
                .map_err(|err| TaskRewardSignalRpcLogProviderError::Http(err.to_string()))?
                .json::<serde_json::Value>()
                .map_err(|err| TaskRewardSignalRpcLogProviderError::Http(err.to_string()))?;

            decode_task_reward_signal_get_logs_response(&response)
        })
    }
}

pub fn build_task_reward_signal_get_logs_request(
    task_market_address: Address,
    source_block: SeqNum,
) -> serde_json::Value {
    serde_json::json!({
        "jsonrpc": "2.0",
        "method": "eth_getLogs",
        "params": [{
            "fromBlock": rpc_quantity(source_block.0),
            "toBlock": rpc_quantity(source_block.0),
            "address": rpc_fixed_hex(task_market_address),
            "topics": [rpc_fixed_hex(task_reward_signal_topic0())],
        }],
        "id": 1,
    })
}

pub fn build_eth_block_number_request() -> serde_json::Value {
    serde_json::json!({
        "jsonrpc": "2.0",
        "method": "eth_blockNumber",
        "params": [],
        "id": 1,
    })
}

pub fn decode_eth_block_number_response(
    response: &serde_json::Value,
) -> Result<SeqNum, TaskRewardSignalRpcLogProviderError> {
    if let Some(error) = response.get("error") {
        return Err(TaskRewardSignalRpcLogProviderError::JsonRpc(
            error.to_string(),
        ));
    }

    let raw = response
        .get("result")
        .and_then(serde_json::Value::as_str)
        .ok_or(TaskRewardSignalRpcLogProviderError::InvalidResponse(
            "missing block number result",
        ))?;
    let raw = raw
        .strip_prefix("0x")
        .or_else(|| raw.strip_prefix("0X"))
        .unwrap_or(raw);
    u64::from_str_radix(raw, 16).map(SeqNum).map_err(|err| {
        TaskRewardSignalRpcLogProviderError::InvalidHex {
            field: "blockNumber",
            value: raw.to_owned(),
            reason: err.to_string(),
        }
    })
}

pub fn decode_task_reward_signal_get_logs_response(
    response: &serde_json::Value,
) -> Result<Vec<TaskRewardSignalOwnedLog>, TaskRewardSignalRpcLogProviderError> {
    if let Some(error) = response.get("error") {
        return Err(TaskRewardSignalRpcLogProviderError::JsonRpc(
            error.to_string(),
        ));
    }

    let result = response
        .get("result")
        .and_then(serde_json::Value::as_array)
        .ok_or(TaskRewardSignalRpcLogProviderError::InvalidResponse(
            "missing result array",
        ))?;

    result
        .iter()
        .map(decode_task_reward_signal_rpc_log)
        .collect()
}

fn decode_task_reward_signal_rpc_log(
    value: &serde_json::Value,
) -> Result<TaskRewardSignalOwnedLog, TaskRewardSignalRpcLogProviderError> {
    let topics = value
        .get("topics")
        .and_then(serde_json::Value::as_array)
        .ok_or(TaskRewardSignalRpcLogProviderError::InvalidResponse(
            "missing log topics",
        ))?
        .iter()
        .map(|topic| {
            let topic =
                topic
                    .as_str()
                    .ok_or(TaskRewardSignalRpcLogProviderError::InvalidResponse(
                        "log topic is not a string",
                    ))?;
            decode_rpc_b256(topic, "topic")
        })
        .collect::<Result<Vec<_>, _>>()?;

    let data = value
        .get("data")
        .and_then(serde_json::Value::as_str)
        .ok_or(TaskRewardSignalRpcLogProviderError::InvalidResponse(
            "missing log data",
        ))
        .and_then(|data| decode_rpc_hex_bytes(data, "data"))?;

    let block_hash = value
        .get("blockHash")
        .and_then(serde_json::Value::as_str)
        .map(|v| decode_rpc_b256(v, "blockHash"))
        .transpose()?;
    let transaction_hash = value
        .get("transactionHash")
        .and_then(serde_json::Value::as_str)
        .map(|v| decode_rpc_b256(v, "transactionHash"))
        .transpose()?;
    let transaction_index = value
        .get("transactionIndex")
        .and_then(serde_json::Value::as_str)
        .map(|v| decode_rpc_quantity_u64(v, "transactionIndex"))
        .transpose()?;
    let log_index = value
        .get("logIndex")
        .and_then(serde_json::Value::as_str)
        .map(|v| decode_rpc_quantity_u64(v, "logIndex"))
        .transpose()?;

    Ok(TaskRewardSignalOwnedLog {
        topics,
        data,
        block_hash,
        transaction_hash,
        transaction_index,
        log_index,
    })
}

fn rpc_quantity(value: u64) -> String {
    format!("0x{value:x}")
}

fn rpc_fixed_hex(bytes: impl AsRef<[u8]>) -> String {
    format!("0x{}", alloy_primitives::hex::encode(bytes))
}

fn decode_rpc_b256(
    value: &str,
    field: &'static str,
) -> Result<B256, TaskRewardSignalRpcLogProviderError> {
    let bytes = decode_rpc_hex_bytes(value, field)?;
    let actual = bytes.len();
    let bytes: [u8; 32] = bytes.try_into().map_err(|_| {
        TaskRewardSignalRpcLogProviderError::InvalidFixedBytesLength {
            field,
            expected: 32,
            actual,
        }
    })?;
    Ok(B256::from(bytes))
}

fn decode_rpc_quantity_u64(
    value: &str,
    field: &'static str,
) -> Result<u64, TaskRewardSignalRpcLogProviderError> {
    let raw = value
        .strip_prefix("0x")
        .or_else(|| value.strip_prefix("0X"))
        .unwrap_or(value);
    u64::from_str_radix(raw, 16).map_err(|err| TaskRewardSignalRpcLogProviderError::InvalidHex {
        field,
        value: value.to_owned(),
        reason: err.to_string(),
    })
}

fn decode_rpc_hex_bytes(
    value: &str,
    field: &'static str,
) -> Result<Vec<u8>, TaskRewardSignalRpcLogProviderError> {
    let raw = value
        .strip_prefix("0x")
        .or_else(|| value.strip_prefix("0X"))
        .unwrap_or(value);
    alloy_primitives::hex::decode(raw).map_err(|err| {
        TaskRewardSignalRpcLogProviderError::InvalidHex {
            field,
            value: value.to_owned(),
            reason: err.to_string(),
        }
    })
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct TaskRewardSignalIndexRequest {
    pub source_block: SeqNum,
    pub reward_block: SeqNum,
    pub prune_before: Option<SeqNum>,
    pub context: TaskRewardSignalContext,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TaskRewardSignalIndexPolicyError {
    ZeroRewardDelay,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct TaskRewardSignalIndexPolicy {
    /// Number of blocks between observing a TaskMarket signal and emitting
    /// the corresponding system reward. Must be non-zero to avoid same-block
    /// self-reference in proposal construction.
    pub reward_delay_blocks: u64,
    /// Retain indexed pending batches at or after `source_block - depth`.
    pub prune_depth_blocks: u64,
    /// Blocks behind chain head before a source block is considered safe to index
    /// (reorg resistance). `0` preserves legacy behavior (head is safe).
    pub confirmation_depth_blocks: u64,
    pub context: TaskRewardSignalContext,
}

/// Compute the highest source block considered safe to index given a chain head
/// and confirmation depth (blocks behind head). `confirmation_depth_blocks=0`
/// means the head itself is considered safe.
/// Returns `None` if `head < confirmation_depth_blocks`.
pub fn safe_latest_source_block(head: SeqNum, confirmation_depth_blocks: u64) -> Option<SeqNum> {
    head.0.checked_sub(confirmation_depth_blocks).map(SeqNum)
}

impl Default for TaskRewardSignalIndexPolicy {
    fn default() -> Self {
        Self {
            reward_delay_blocks: 1,
            prune_depth_blocks: 4_096,
            confirmation_depth_blocks: 0,
            context: TaskRewardSignalContext::default(),
        }
    }
}

impl TaskRewardSignalIndexPolicy {
    pub fn request_for_source_block(
        &self,
        source_block: SeqNum,
    ) -> Result<TaskRewardSignalIndexRequest, TaskRewardSignalIndexPolicyError> {
        if self.reward_delay_blocks == 0 {
            return Err(TaskRewardSignalIndexPolicyError::ZeroRewardDelay);
        }

        let reward_block = SeqNum(source_block.0.saturating_add(self.reward_delay_blocks));
        let prune_before = Some(SeqNum(
            source_block.0.saturating_sub(self.prune_depth_blocks),
        ));

        Ok(TaskRewardSignalIndexRequest {
            source_block,
            reward_block,
            prune_before,
            context: self.context,
        })
    }

    pub fn request_for_reward_block(
        &self,
        reward_block: SeqNum,
    ) -> Result<Option<TaskRewardSignalIndexRequest>, TaskRewardSignalIndexPolicyError> {
        if self.reward_delay_blocks == 0 {
            return Err(TaskRewardSignalIndexPolicyError::ZeroRewardDelay);
        }

        if reward_block.0 < self.reward_delay_blocks {
            return Ok(None);
        }

        let source_block = SeqNum(reward_block.0 - self.reward_delay_blocks);
        let prune_before = Some(SeqNum(
            source_block.0.saturating_sub(self.prune_depth_blocks),
        ));

        Ok(Some(TaskRewardSignalIndexRequest {
            source_block,
            reward_block,
            prune_before,
            context: self.context,
        }))
    }

    /// Highest source block considered safe to index for `chain_head` under this
    /// policy's confirmation depth.
    pub fn safe_latest_source_block_for_head(&self, chain_head: SeqNum) -> Option<SeqNum> {
        safe_latest_source_block(chain_head, self.confirmation_depth_blocks)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct TaskRewardSignalIndexReport {
    pub source_block: SeqNum,
    pub reward_block: SeqNum,
    /// Raw logs returned by provider for the source block.
    pub log_count: usize,
    /// Duplicate logs skipped by idempotency key (same fetch/index pass).
    pub deduped_count: usize,
    /// Entries ingested into pending reward batch.
    pub pending_count: usize,
    pub pruned_before: Option<SeqNum>,
    /// Best-effort source block hash observed from log metadata (if consistent).
    pub source_block_hash: Option<B256>,
}

/// Lightweight in-process metrics snapshot for P0-05 indexer instrumentation.
/// Intended as a bridge until OTLP/Prometheus wiring is finalized.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct TaskRewardSignalIndexMetrics {
    pub blocks_indexed: u64,
    pub logs_seen: u64,
    pub logs_deduped: u64,
    pub entries_pending: u64,
    pub continuity_errors: u64,
    pub provider_errors: u64,
    pub ingest_errors: u64,
    pub policy_errors: u64,
    pub last_source_block: Option<u64>,
    pub last_reward_block: Option<u64>,
}

impl TaskRewardSignalIndexMetrics {
    pub fn observe_report(&mut self, report: &TaskRewardSignalIndexReport) {
        self.blocks_indexed = self.blocks_indexed.saturating_add(1);
        self.logs_seen = self.logs_seen.saturating_add(report.log_count as u64);
        self.logs_deduped = self
            .logs_deduped
            .saturating_add(report.deduped_count as u64);
        self.entries_pending = self
            .entries_pending
            .saturating_add(report.pending_count as u64);
        self.last_source_block = Some(report.source_block.0);
        self.last_reward_block = Some(report.reward_block.0);
    }

    pub fn observe_reports(&mut self, reports: &[TaskRewardSignalIndexReport]) {
        for r in reports {
            self.observe_report(r);
        }
    }

    pub fn observe_error<E>(&mut self, err: &TaskRewardSignalIndexError<E>) {
        match err {
            TaskRewardSignalIndexError::Policy(_) => {
                self.policy_errors = self.policy_errors.saturating_add(1)
            }
            TaskRewardSignalIndexError::Provider(_) => {
                self.provider_errors = self.provider_errors.saturating_add(1)
            }
            TaskRewardSignalIndexError::Ingest(_) => {
                self.ingest_errors = self.ingest_errors.saturating_add(1)
            }
            TaskRewardSignalIndexError::Continuity(_) => {
                self.continuity_errors = self.continuity_errors.saturating_add(1)
            }
        }
    }

    pub fn observe_result<E>(
        &mut self,
        res: &Result<Vec<TaskRewardSignalIndexReport>, TaskRewardSignalIndexError<E>>,
    ) {
        match res {
            Ok(reports) => self.observe_reports(reports),
            Err(err) => self.observe_error(err),
        }
    }

    /// Serialize metrics in Prometheus text exposition format (P0-08).
    ///
    /// Suitable for direct scraping or OTLP collector `prometheus` receiver.
    pub fn to_prometheus(&self) -> String {
        let mut out = String::with_capacity(1024);
        out.push_str("# HELP meritium_indexer_blocks_indexed Total source blocks indexed.\n");
        out.push_str("# TYPE meritium_indexer_blocks_indexed counter\n");
        out.push_str(&format!(
            "meritium_indexer_blocks_indexed {}\n",
            self.blocks_indexed
        ));
        out.push_str("# HELP meritium_indexer_logs_seen Raw log entries fetched from provider.\n");
        out.push_str("# TYPE meritium_indexer_logs_seen counter\n");
        out.push_str(&format!("meritium_indexer_logs_seen {}\n", self.logs_seen));
        out.push_str("# HELP meritium_indexer_logs_deduped Duplicate log entries suppressed.\n");
        out.push_str("# TYPE meritium_indexer_logs_deduped counter\n");
        out.push_str(&format!(
            "meritium_indexer_logs_deduped {}\n",
            self.logs_deduped
        ));
        out.push_str("# HELP meritium_indexer_entries_pending Reward entries pending batch.\n");
        out.push_str("# TYPE meritium_indexer_entries_pending gauge\n");
        out.push_str(&format!(
            "meritium_indexer_entries_pending {}\n",
            self.entries_pending
        ));
        out.push_str("# HELP meritium_indexer_continuity_errors Continuity/reorg errors.\n");
        out.push_str("# TYPE meritium_indexer_continuity_errors counter\n");
        out.push_str(&format!(
            "meritium_indexer_continuity_errors {}\n",
            self.continuity_errors
        ));
        out.push_str("# HELP meritium_indexer_provider_errors Provider/RPC errors.\n");
        out.push_str("# TYPE meritium_indexer_provider_errors counter\n");
        out.push_str(&format!(
            "meritium_indexer_provider_errors {}\n",
            self.provider_errors
        ));
        out.push_str("# HELP meritium_indexer_ingest_errors Log ingest/decode errors.\n");
        out.push_str("# TYPE meritium_indexer_ingest_errors counter\n");
        out.push_str(&format!(
            "meritium_indexer_ingest_errors {}\n",
            self.ingest_errors
        ));
        out.push_str("# HELP meritium_indexer_policy_errors Policy/validation errors.\n");
        out.push_str("# TYPE meritium_indexer_policy_errors counter\n");
        out.push_str(&format!(
            "meritium_indexer_policy_errors {}\n",
            self.policy_errors
        ));
        if let Some(block) = self.last_source_block {
            out.push_str("# HELP meritium_indexer_last_source_block Last indexed source block.\n");
            out.push_str("# TYPE meritium_indexer_last_source_block gauge\n");
            out.push_str(&format!("meritium_indexer_last_source_block {}\n", block));
        }
        if let Some(block) = self.last_reward_block {
            out.push_str("# HELP meritium_indexer_last_reward_block Last reward block produced.\n");
            out.push_str("# TYPE meritium_indexer_last_reward_block gauge\n");
            out.push_str(&format!("meritium_indexer_last_reward_block {}\n", block));
        }
        out
    }

    /// Serialize metrics as OTLP JSON gauge/counter data points (P0-08).
    ///
    /// Returns a minimal OTLP/JSON `resourceMetrics` payload compatible with
    /// the OTLP HTTP protobuf/JSON endpoint.
    pub fn to_otlp_json(&self) -> serde_json::Value {
        let gauges = [
            (
                "meritium_indexer_blocks_indexed",
                self.blocks_indexed as i64,
            ),
            ("meritium_indexer_logs_seen", self.logs_seen as i64),
            ("meritium_indexer_logs_deduped", self.logs_deduped as i64),
            (
                "meritium_indexer_entries_pending",
                self.entries_pending as i64,
            ),
            (
                "meritium_indexer_continuity_errors",
                self.continuity_errors as i64,
            ),
            (
                "meritium_indexer_provider_errors",
                self.provider_errors as i64,
            ),
            ("meritium_indexer_ingest_errors", self.ingest_errors as i64),
            ("meritium_indexer_policy_errors", self.policy_errors as i64),
        ];

        let mut data_points = Vec::with_capacity(gauges.len() + 2);
        for (name, value) in &gauges {
            data_points.push(serde_json::json!({
                "name": name,
                "gauge": {
                    "dataPoints": [{
                        "asInt": value.to_string(),
                        "timeUnixNano": std::time::SystemTime::now()
                            .duration_since(std::time::UNIX_EPOCH)
                            .map(|d| d.as_nanos().to_string())
                            .unwrap_or_else(|_| "0".to_string()),
                    }]
                }
            }));
        }
        if let Some(block) = self.last_source_block {
            data_points.push(serde_json::json!({
                "name": "meritium_indexer_last_source_block",
                "gauge": {
                    "dataPoints": [{
                        "asInt": block.to_string(),
                        "timeUnixNano": std::time::SystemTime::now()
                            .duration_since(std::time::UNIX_EPOCH)
                            .map(|d| d.as_nanos().to_string())
                            .unwrap_or_else(|_| "0".to_string()),
                    }]
                }
            }));
        }

        serde_json::json!({
            "resourceMetrics": [{
                "resource": {
                    "attributes": [
                        { "key": "service.name", "value": { "stringValue": "meritium-indexer" } }
                    ]
                },
                "scopeMetrics": [{
                    "scope": { "name": "meritium.task_reward_signal.indexer" },
                    "metrics": data_points,
                }]
            }]
        })
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TaskRewardSignalContinuityError {
    /// Source block hash observed from logs conflicts with expected hash.
    SourceBlockHashMismatch { expected: B256, observed: B256 },
    /// Provider/log metadata did not expose a usable source block hash.
    MissingSourceBlockHash,
    /// Conflicting block hashes observed within a single source block response.
    ConflictingSourceBlockHashes,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum TaskRewardSignalIndexError<E> {
    Policy(TaskRewardSignalIndexPolicyError),
    Provider(E),
    Ingest(TaskRewardSignalIngestError),
    Continuity(TaskRewardSignalContinuityError),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum TaskRewardSignalLogDedupKey {
    Metadata {
        block_hash: B256,
        tx_hash: B256,
        log_index: u64,
    },
    /// Deterministic content hash fallback when full log metadata is unavailable.
    Fallback(B256),
}

fn task_reward_signal_log_dedup_key(log: &TaskRewardSignalOwnedLog) -> TaskRewardSignalLogDedupKey {
    match (log.block_hash, log.transaction_hash, log.log_index) {
        (Some(block_hash), Some(tx_hash), Some(log_index)) => {
            TaskRewardSignalLogDedupKey::Metadata {
                block_hash,
                tx_hash,
                log_index,
            }
        }
        _ => {
            // Fallback: deterministic content hash (topics + data) for providers
            // that do not expose full log metadata. This is best-effort and does
            // not replace block-hash-aware reorg handling.
            use alloy_primitives::keccak256;
            let mut buf = Vec::with_capacity(log.topics.len() * 32 + log.data.len() + 8);
            buf.extend_from_slice(&(log.topics.len() as u64).to_be_bytes());
            for t in &log.topics {
                buf.extend_from_slice(t.as_slice());
            }
            buf.extend_from_slice(&(log.data.len() as u64).to_be_bytes());
            buf.extend_from_slice(&log.data);
            TaskRewardSignalLogDedupKey::Fallback(keccak256(buf))
        }
    }
}

fn compare_task_reward_signal_logs(
    a: &TaskRewardSignalOwnedLog,
    b: &TaskRewardSignalOwnedLog,
) -> std::cmp::Ordering {
    use std::cmp::Ordering;
    a.transaction_index
        .cmp(&b.transaction_index)
        .then_with(|| a.log_index.cmp(&b.log_index))
        .then_with(|| a.transaction_hash.cmp(&b.transaction_hash))
        .then_with(|| a.topics.cmp(&b.topics))
        .then_with(|| a.data.cmp(&b.data))
        .then_with(|| match (a.block_hash, b.block_hash) {
            (Some(a), Some(b)) => a.cmp(&b),
            (Some(_), None) => Ordering::Less,
            (None, Some(_)) => Ordering::Greater,
            (None, None) => Ordering::Equal,
        })
}

fn dedupe_task_reward_signal_logs(
    mut logs: Vec<TaskRewardSignalOwnedLog>,
) -> (Vec<TaskRewardSignalOwnedLog>, usize, Option<B256>) {
    use std::collections::BTreeSet;
    logs.sort_by(compare_task_reward_signal_logs);
    let mut seen = BTreeSet::new();
    let mut unique = Vec::with_capacity(logs.len());
    let mut deduped_count = 0usize;
    let mut source_block_hash: Option<B256> = None;
    let mut hash_conflict = false;

    for log in logs {
        if let Some(h) = log.block_hash {
            match source_block_hash {
                None => source_block_hash = Some(h),
                Some(prev) if prev != h => hash_conflict = true,
                _ => {}
            }
        }
        let key = task_reward_signal_log_dedup_key(&log);
        if seen.insert(key) {
            unique.push(log);
        } else {
            deduped_count += 1;
        }
    }

    if hash_conflict {
        // Conflicting block hashes in one source-block response: treat as unsafe
        // for continuity tracking; caller/reorg logic must handle.
        source_block_hash = None;
    }

    (unique, deduped_count, source_block_hash)
}

/// Durable/retained idempotency store for TaskRewardSignal log keys (P0-05).
/// Implementations are responsible for persistence semantics as needed.
pub trait TaskRewardSignalSeenLogStore: Send {
    /// Returns true if the key was newly inserted (not seen before).
    fn insert_if_new(&mut self, key: TaskRewardSignalLogDedupKey) -> bool;

    /// Returns true if the key is already retained without mutating the store.
    fn contains(&self, key: TaskRewardSignalLogDedupKey) -> bool;

    /// Block-aware insert hook for stores that track retention by source block.
    /// Default delegates to [`Self::insert_if_new`].
    fn insert_if_new_for_block(
        &mut self,
        key: TaskRewardSignalLogDedupKey,
        _source_block: SeqNum,
    ) -> bool {
        self.insert_if_new(key)
    }

    /// Optional pruning hook (e.g. by source block/window) for bounded retention.
    fn prune(&mut self) {}

    /// Optional block-window pruning hook. Default is no-op.
    fn prune_before_block(&mut self, _source_block: SeqNum) {}

    /// Optional reorg-rollback pruning hook: remove keys at/after `source_block`.
    /// Default is no-op. Stores that track block association should override.
    fn prune_at_or_after_block(&mut self, _source_block: SeqNum) {}
}

/// In-memory seen-log store (non-durable). Useful for tests and single-process
/// best-effort dedupe; does not survive restarts.
#[derive(Debug, Default)]
pub struct InMemoryTaskRewardSignalSeenLogStore {
    seen: std::collections::BTreeSet<TaskRewardSignalLogDedupKey>,
}

impl TaskRewardSignalSeenLogStore for InMemoryTaskRewardSignalSeenLogStore {
    fn insert_if_new(&mut self, key: TaskRewardSignalLogDedupKey) -> bool {
        self.seen.insert(key)
    }

    fn contains(&self, key: TaskRewardSignalLogDedupKey) -> bool {
        self.seen.contains(&key)
    }

    // Block-aware prune hooks are no-ops because this store does not track
    // source block association. For reorg rollback, clear/rebuild is safer.
}

impl InMemoryTaskRewardSignalSeenLogStore {
    pub fn len(&self) -> usize {
        self.seen.len()
    }
    pub fn is_empty(&self) -> bool {
        self.seen.is_empty()
    }

    /// Best-effort bounded retention: drops entries in key order when over limit.
    /// Not recency-aware (scaffold); prefer block-window pruning in production.
    pub fn retain_max_entries(&mut self, max_entries: usize) {
        while self.seen.len() > max_entries {
            if let Some(first) = self.seen.iter().next().copied() {
                self.seen.remove(&first);
            } else {
                break;
            }
        }
    }
}

/// File-backed seen-log store (best-effort durability scaffold, P0-05).
///
/// Persists entries as JSON:
/// - v2 (current): `{"version":2,"entries":[{"k":<key>,"b":<source_block_or_null>},...]}`
/// - v1 (read-compat): `{"version":1,"keys":[<key>,...]}` (block unknown)
///
/// Key objects: `{"t":"m","b":"0x..","x":"0x..","i":123}` (metadata) or
/// `{"t":"f","h":"0x.."}` (fallback). Writes are atomic (temp+rename+fsync).
/// Block-aware pruning removes only entries with known source block < prune boundary.
/// Entries with unknown block are retained unless `retain_max_entries_persisted` is used.
#[derive(Debug)]
pub struct FileTaskRewardSignalSeenLogStore {
    path: std::path::PathBuf,
    /// key -> optional source block (for block-window pruning)
    seen: std::collections::BTreeMap<TaskRewardSignalLogDedupKey, Option<u64>>,
}

impl FileTaskRewardSignalSeenLogStore {
    /// Insert and persist, returning an error if durability write fails.
    pub fn insert_if_new_persisted(
        &mut self,
        key: TaskRewardSignalLogDedupKey,
    ) -> io::Result<bool> {
        self.insert_if_new_persisted_for_block(key, None)
    }

    /// Insert with optional source block and persist on new insertion.
    pub fn insert_if_new_persisted_for_block(
        &mut self,
        key: TaskRewardSignalLogDedupKey,
        source_block: Option<SeqNum>,
    ) -> io::Result<bool> {
        let block_u64 = source_block.map(|s| s.0);
        use std::collections::btree_map::Entry;
        match self.seen.entry(key) {
            Entry::Occupied(mut e) => {
                // If block becomes known later, record it (helps pruning).
                if e.get().is_none() && block_u64.is_some() {
                    e.insert(block_u64);
                    self.persist()?;
                }
                Ok(false)
            }
            Entry::Vacant(e) => {
                e.insert(block_u64);
                self.persist()?;
                Ok(true)
            }
        }
    }

    pub fn open(path: impl Into<std::path::PathBuf>) -> io::Result<Self> {
        let path = path.into();
        let seen = match fs::read_to_string(&path) {
            Ok(contents) => Self::decode_entries(&contents).unwrap_or_default(),
            Err(err) if err.kind() == io::ErrorKind::NotFound => Default::default(),
            Err(err) => return Err(err),
        };
        Ok(Self { path, seen })
    }

    pub fn path(&self) -> &Path {
        &self.path
    }
    pub fn len(&self) -> usize {
        self.seen.len()
    }
    pub fn is_empty(&self) -> bool {
        self.seen.is_empty()
    }

    /// Best-effort bounded retention + persist. Drops entries in key order when
    /// over limit (not recency/block-aware beyond stored metadata). Prefer
    /// block-window pruning when source blocks are known.
    pub fn retain_max_entries_persisted(&mut self, max_entries: usize) -> io::Result<()> {
        let mut changed = false;
        while self.seen.len() > max_entries {
            if let Some(first) = self.seen.keys().next().copied() {
                self.seen.remove(&first);
                changed = true;
            } else {
                break;
            }
        }
        if changed {
            self.persist()?;
        }
        Ok(())
    }

    /// Prune entries whose known source block is `< prune_before`. Entries with
    /// unknown block are retained. Persists only if changes were made.
    pub fn prune_before_block_persisted(&mut self, prune_before: SeqNum) -> io::Result<()> {
        let before = self.seen.len();
        self.seen.retain(|_, b| match b {
            Some(bb) => *bb >= prune_before.0,
            None => true,
        });
        if self.seen.len() != before {
            self.persist()?;
        }
        Ok(())
    }

    /// Reorg-rollback helper: remove entries whose known source block is
    /// `>= rollback_from`. Entries with unknown block are retained (conservative;
    /// caller may choose full clear when continuity cannot be proven).
    pub fn prune_at_or_after_block_persisted(&mut self, rollback_from: SeqNum) -> io::Result<()> {
        let before = self.seen.len();
        self.seen.retain(|_, b| match b {
            Some(bb) => *bb < rollback_from.0,
            None => true,
        });
        if self.seen.len() != before {
            self.persist()?;
        }
        Ok(())
    }

    fn b256_hex(b: &B256) -> String {
        format!("0x{}", alloy_primitives::hex::encode(b))
    }

    fn parse_b256(s: &str) -> Option<B256> {
        let raw = s
            .strip_prefix("0x")
            .or_else(|| s.strip_prefix("0X"))
            .unwrap_or(s);
        let bytes = alloy_primitives::hex::decode(raw).ok()?;
        if bytes.len() != 32 {
            return None;
        }
        let mut arr = [0u8; 32];
        arr.copy_from_slice(&bytes);
        Some(B256::from(arr))
    }

    fn encode_key_obj(k: &TaskRewardSignalLogDedupKey) -> serde_json::Value {
        match *k {
            TaskRewardSignalLogDedupKey::Metadata {
                block_hash,
                tx_hash,
                log_index,
            } => serde_json::json!({
                "t":"m","b":Self::b256_hex(&block_hash),"x":Self::b256_hex(&tx_hash),"i":log_index
            }),
            TaskRewardSignalLogDedupKey::Fallback(h) => {
                serde_json::json!({"t":"f","h":Self::b256_hex(&h)})
            }
        }
    }

    fn decode_key_obj(item: &serde_json::Value) -> Option<TaskRewardSignalLogDedupKey> {
        let t = item.get("t")?.as_str()?;
        match t {
            "m" => {
                let b = Self::parse_b256(item.get("b")?.as_str()?)?;
                let x = Self::parse_b256(item.get("x")?.as_str()?)?;
                let i = item.get("i")?.as_u64()?;
                Some(TaskRewardSignalLogDedupKey::Metadata {
                    block_hash: b,
                    tx_hash: x,
                    log_index: i,
                })
            }
            "f" => Some(TaskRewardSignalLogDedupKey::Fallback(Self::parse_b256(
                item.get("h")?.as_str()?,
            )?)),
            _ => None,
        }
    }

    fn encode_entries(&self) -> String {
        let entries: Vec<serde_json::Value> = self
            .seen
            .iter()
            .map(|(k, b)| {
                serde_json::json!({
                    "k": Self::encode_key_obj(k),
                    "b": b,
                })
            })
            .collect();
        let payload = serde_json::json!({"version":2,"entries":entries});
        let mut body = serde_json::to_string(&payload)
            .unwrap_or_else(|_| "{\"version\":2,\"entries\":[]}".to_owned());
        body.push('\n');
        body
    }

    fn decode_entries(
        contents: &str,
    ) -> Option<std::collections::BTreeMap<TaskRewardSignalLogDedupKey, Option<u64>>> {
        let v: serde_json::Value = serde_json::from_str(contents.trim()).ok()?;
        let mut out = std::collections::BTreeMap::new();
        if let Some(arr) = v.get("entries").and_then(|x| x.as_array()) {
            // v2
            for item in arr {
                let k = Self::decode_key_obj(item.get("k")?)?;
                let b = item.get("b").and_then(|x| {
                    x.as_u64()
                        .or_else(|| x.as_str().and_then(|s| s.parse().ok()))
                });
                out.insert(k, b);
            }
            return Some(out);
        }
        if let Some(arr) = v.get("keys").and_then(|x| x.as_array()) {
            // v1 compat
            for item in arr {
                let k = Self::decode_key_obj(item)?;
                out.insert(k, None);
            }
            return Some(out);
        }
        None
    }

    fn persist(&self) -> io::Result<()> {
        if let Some(parent) = self.path.parent() {
            if !parent.as_os_str().is_empty() {
                fs::create_dir_all(parent)?;
            }
        }
        let tmp = self.path.with_extension("tmp");
        {
            use std::io::Write;
            let mut f = fs::File::create(&tmp)?;
            f.write_all(self.encode_entries().as_bytes())?;
            f.sync_all()?;
        }
        fs::rename(&tmp, &self.path)?;
        if let Some(parent) = self.path.parent() {
            if let Ok(dir) = fs::File::open(parent) {
                let _ = dir.sync_all();
            }
        }
        Ok(())
    }
}

impl TaskRewardSignalSeenLogStore for FileTaskRewardSignalSeenLogStore {
    fn insert_if_new(&mut self, key: TaskRewardSignalLogDedupKey) -> bool {
        self.insert_if_new_persisted(key)
            .unwrap_or_else(|_| self.seen.contains_key(&key))
    }

    fn contains(&self, key: TaskRewardSignalLogDedupKey) -> bool {
        self.seen.contains_key(&key)
    }

    fn insert_if_new_for_block(
        &mut self,
        key: TaskRewardSignalLogDedupKey,
        source_block: SeqNum,
    ) -> bool {
        self.insert_if_new_persisted_for_block(key, Some(source_block))
            .unwrap_or_else(|_| self.seen.contains_key(&key))
    }

    fn prune(&mut self) {}

    fn prune_before_block(&mut self, source_block: SeqNum) {
        let _ = self.prune_before_block_persisted(source_block);
    }

    fn prune_at_or_after_block(&mut self, source_block: SeqNum) {
        let _ = self.prune_at_or_after_block_persisted(source_block);
    }
}

/// Compute dedupe key for an owned log (public helper for store integration).
pub fn task_reward_signal_log_dedup_key_for_log(
    log: &TaskRewardSignalOwnedLog,
) -> TaskRewardSignalLogDedupKey {
    task_reward_signal_log_dedup_key(log)
}

/// Dedupe logs within a batch and against an optional retained seen-log store.
/// Returns (unique_logs_to_ingest, deduped_count, source_block_hash).
/// `deduped_count` includes both in-batch duplicates and store hits.
/// When `source_block` is provided, block-aware store hooks are used.
pub fn dedupe_task_reward_signal_logs_with_store<S: TaskRewardSignalSeenLogStore + ?Sized>(
    logs: Vec<TaskRewardSignalOwnedLog>,
    store: Option<&mut S>,
) -> (Vec<TaskRewardSignalOwnedLog>, usize, Option<B256>) {
    dedupe_task_reward_signal_logs_with_store_for_block(logs, store, None)
}

/// Block-aware variant of [`dedupe_task_reward_signal_logs_with_store`].
pub fn dedupe_task_reward_signal_logs_with_store_for_block<
    S: TaskRewardSignalSeenLogStore + ?Sized,
>(
    logs: Vec<TaskRewardSignalOwnedLog>,
    mut store: Option<&mut S>,
    source_block: Option<SeqNum>,
) -> (Vec<TaskRewardSignalOwnedLog>, usize, Option<B256>) {
    use std::collections::BTreeSet;
    let mut logs = logs;
    logs.sort_by(compare_task_reward_signal_logs);
    let mut seen_in_batch = BTreeSet::new();
    let mut unique = Vec::with_capacity(logs.len());
    let mut deduped_count = 0usize;
    let mut source_block_hash: Option<B256> = None;
    let mut hash_conflict = false;

    for log in logs {
        if let Some(h) = log.block_hash {
            match source_block_hash {
                None => source_block_hash = Some(h),
                Some(prev) if prev != h => hash_conflict = true,
                _ => {}
            }
        }
        let key = task_reward_signal_log_dedup_key(&log);
        if !seen_in_batch.insert(key) {
            deduped_count += 1;
            continue;
        }
        if let Some(ref mut st) = store {
            let is_new = match source_block {
                Some(b) => st.insert_if_new_for_block(key, b),
                None => st.insert_if_new(key),
            };
            if !is_new {
                deduped_count += 1;
                continue;
            }
        }
        unique.push(log);
    }

    if hash_conflict {
        source_block_hash = None;
    }

    (unique, deduped_count, source_block_hash)
}

/// Store-aware variant of [`index_task_reward_signal_logs_for_block`].
/// When `seen_store` is provided, log keys are checked/recorded for
/// cross-pass/cross-restart idempotency (subject to store durability).
/// Block-aware store hooks are invoked with `request.source_block`.
pub fn index_task_reward_signal_logs_for_block_with_store<P, S>(
    provider: &P,
    source: &SharedPendingRewardBatch,
    request: TaskRewardSignalIndexRequest,
    mut seen_store: Option<&mut S>,
) -> Result<TaskRewardSignalIndexReport, TaskRewardSignalIndexError<P::Error>>
where
    P: TaskRewardSignalLogProvider,
    S: TaskRewardSignalSeenLogStore + ?Sized,
{
    let logs = provider
        .task_reward_signal_logs(request.source_block)
        .map_err(TaskRewardSignalIndexError::Provider)?;
    let log_count = logs.len();
    let (mut logs, mut deduped_count, source_block_hash) = dedupe_task_reward_signal_logs(logs);
    if let Some(st) = seen_store.as_deref() {
        let before_store = logs.len();
        logs.retain(|log| !st.contains(task_reward_signal_log_dedup_key(log)));
        deduped_count += before_store - logs.len();
    }

    let refs = logs.iter().map(TaskRewardSignalOwnedLog::as_ref);
    let pending_count = ingest_task_reward_signal_logs_for_block(
        source,
        request.reward_block,
        refs,
        request.context,
    )
    .map_err(TaskRewardSignalIndexError::Ingest)?;

    // Commit seen keys only after the pending batch; replay safely replaces the same block batch.
    if let Some(st) = seen_store.as_deref_mut() {
        for log in &logs {
            st.insert_if_new_for_block(task_reward_signal_log_dedup_key(log), request.source_block);
        }
    }

    if let Some(prune_before) = request.prune_before {
        source.prune_before(prune_before);
        if let Some(ref mut st) = seen_store {
            st.prune_before_block(prune_before);
        }
    }

    Ok(TaskRewardSignalIndexReport {
        source_block: request.source_block,
        reward_block: request.reward_block,
        log_count,
        deduped_count,
        pending_count,
        pruned_before: request.prune_before,
        source_block_hash,
    })
}

pub fn index_task_reward_signal_logs_for_block<P>(
    provider: &P,
    source: &SharedPendingRewardBatch,
    request: TaskRewardSignalIndexRequest,
) -> Result<TaskRewardSignalIndexReport, TaskRewardSignalIndexError<P::Error>>
where
    P: TaskRewardSignalLogProvider,
{
    let logs = provider
        .task_reward_signal_logs(request.source_block)
        .map_err(TaskRewardSignalIndexError::Provider)?;
    let log_count = logs.len();
    let (logs, deduped_count, source_block_hash) = dedupe_task_reward_signal_logs(logs);
    let refs = logs.iter().map(TaskRewardSignalOwnedLog::as_ref);
    let pending_count = ingest_task_reward_signal_logs_for_block(
        source,
        request.reward_block,
        refs,
        request.context,
    )
    .map_err(TaskRewardSignalIndexError::Ingest)?;

    if let Some(prune_before) = request.prune_before {
        source.prune_before(prune_before);
    }

    Ok(TaskRewardSignalIndexReport {
        source_block: request.source_block,
        reward_block: request.reward_block,
        log_count,
        deduped_count,
        pending_count,
        pruned_before: request.prune_before,
        source_block_hash,
    })
}

/// Like [`index_task_reward_signal_logs_for_block`] but enforces optional
/// source-block hash continuity checks for reorg-aware callers.
///
/// - If `expected_source_block_hash` is provided, the observed
///   `report.source_block_hash` must match it.
/// - If logs report conflicting hashes for the same source block, continuity fails.
/// - If an expected hash is provided but none can be observed, continuity fails.
///
/// Callers are responsible for rollback/rewind strategy when continuity fails.
pub fn index_task_reward_signal_logs_for_block_checked<P>(
    provider: &P,
    source: &SharedPendingRewardBatch,
    request: TaskRewardSignalIndexRequest,
    expected_source_block_hash: Option<B256>,
) -> Result<TaskRewardSignalIndexReport, TaskRewardSignalIndexError<P::Error>>
where
    P: TaskRewardSignalLogProvider,
{
    // Preserve the underlying behavior, but detect conflicting-hash responses
    // explicitly when caller requests continuity checking.
    let logs = provider
        .task_reward_signal_logs(request.source_block)
        .map_err(TaskRewardSignalIndexError::Provider)?;
    let log_count = logs.len();
    let (logs, deduped_count, source_block_hash) = dedupe_task_reward_signal_logs(logs);

    // If caller asked for hash continuity, conflicting hashes in the response
    // (which dedupe maps to None) must be surfaced.
    if expected_source_block_hash.is_some() && source_block_hash.is_none() {
        // Distinguish missing metadata from explicit conflict: recompute quickly.
        let mut seen_hash: Option<B256> = None;
        let mut conflict = false;
        let mut any_hash = false;
        for l in &logs {
            if let Some(h) = l.block_hash {
                any_hash = true;
                match seen_hash {
                    None => seen_hash = Some(h),
                    Some(prev) if prev != h => {
                        conflict = true;
                        break;
                    }
                    _ => {}
                }
            }
        }
        if conflict || (any_hash && seen_hash.is_none()) {
            return Err(TaskRewardSignalIndexError::Continuity(
                TaskRewardSignalContinuityError::ConflictingSourceBlockHashes,
            ));
        }
        if !any_hash {
            return Err(TaskRewardSignalIndexError::Continuity(
                TaskRewardSignalContinuityError::MissingSourceBlockHash,
            ));
        }
    }

    if let (Some(expected), Some(observed)) = (expected_source_block_hash, source_block_hash) {
        if expected != observed {
            return Err(TaskRewardSignalIndexError::Continuity(
                TaskRewardSignalContinuityError::SourceBlockHashMismatch { expected, observed },
            ));
        }
    } else if let (Some(expected), None) = (expected_source_block_hash, source_block_hash) {
        // handled above for missing/conflict; keep defensive fallback
        return Err(TaskRewardSignalIndexError::Continuity(
            TaskRewardSignalContinuityError::MissingSourceBlockHash,
        ));
    }

    let refs = logs.iter().map(TaskRewardSignalOwnedLog::as_ref);
    let pending_count = ingest_task_reward_signal_logs_for_block(
        source,
        request.reward_block,
        refs,
        request.context,
    )
    .map_err(TaskRewardSignalIndexError::Ingest)?;

    if let Some(prune_before) = request.prune_before {
        source.prune_before(prune_before);
    }

    Ok(TaskRewardSignalIndexReport {
        source_block: request.source_block,
        reward_block: request.reward_block,
        log_count,
        deduped_count,
        pending_count,
        pruned_before: request.prune_before,
        source_block_hash,
    })
}

/// Store-aware + continuity-checked variant of block indexing (P0-05).
///
/// Combines [`index_task_reward_signal_logs_for_block_with_store`] semantics
/// with continuity checks from [`index_task_reward_signal_logs_for_block_checked`].
pub fn index_task_reward_signal_logs_for_block_checked_with_store<P, S>(
    provider: &P,
    source: &SharedPendingRewardBatch,
    request: TaskRewardSignalIndexRequest,
    expected_source_block_hash: Option<B256>,
    mut seen_store: Option<&mut S>,
) -> Result<TaskRewardSignalIndexReport, TaskRewardSignalIndexError<P::Error>>
where
    P: TaskRewardSignalLogProvider,
    S: TaskRewardSignalSeenLogStore + ?Sized,
{
    let logs = provider
        .task_reward_signal_logs(request.source_block)
        .map_err(TaskRewardSignalIndexError::Provider)?;
    let log_count = logs.len();
    let (mut logs, mut deduped_count, source_block_hash) = dedupe_task_reward_signal_logs(logs);

    if expected_source_block_hash.is_some() && source_block_hash.is_none() {
        let mut seen_hash: Option<B256> = None;
        let mut conflict = false;
        let mut any_hash = false;
        for l in &logs {
            if let Some(h) = l.block_hash {
                any_hash = true;
                match seen_hash {
                    None => seen_hash = Some(h),
                    Some(prev) if prev != h => {
                        conflict = true;
                        break;
                    }
                    _ => {}
                }
            }
        }
        if conflict || (any_hash && seen_hash.is_none()) {
            return Err(TaskRewardSignalIndexError::Continuity(
                TaskRewardSignalContinuityError::ConflictingSourceBlockHashes,
            ));
        }
        if !any_hash {
            return Err(TaskRewardSignalIndexError::Continuity(
                TaskRewardSignalContinuityError::MissingSourceBlockHash,
            ));
        }
    }

    if let (Some(expected), Some(observed)) = (expected_source_block_hash, source_block_hash) {
        if expected != observed {
            return Err(TaskRewardSignalIndexError::Continuity(
                TaskRewardSignalContinuityError::SourceBlockHashMismatch { expected, observed },
            ));
        }
    } else if let (Some(_), None) = (expected_source_block_hash, source_block_hash) {
        return Err(TaskRewardSignalIndexError::Continuity(
            TaskRewardSignalContinuityError::MissingSourceBlockHash,
        ));
    }

    if let Some(st) = seen_store.as_deref() {
        let before_store = logs.len();
        logs.retain(|log| !st.contains(task_reward_signal_log_dedup_key(log)));
        deduped_count += before_store - logs.len();
    }

    let refs = logs.iter().map(TaskRewardSignalOwnedLog::as_ref);
    let pending_count = ingest_task_reward_signal_logs_for_block(
        source,
        request.reward_block,
        refs,
        request.context,
    )
    .map_err(TaskRewardSignalIndexError::Ingest)?;

    // Commit seen keys only after the pending batch; replay safely replaces the same block batch.
    if let Some(st) = seen_store.as_deref_mut() {
        for log in &logs {
            st.insert_if_new_for_block(task_reward_signal_log_dedup_key(log), request.source_block);
        }
    }

    if let Some(prune_before) = request.prune_before {
        source.prune_before(prune_before);
        if let Some(ref mut st) = seen_store {
            st.prune_before_block(prune_before);
        }
    }

    Ok(TaskRewardSignalIndexReport {
        source_block: request.source_block,
        reward_block: request.reward_block,
        log_count,
        deduped_count,
        pending_count,
        pruned_before: request.prune_before,
        source_block_hash,
    })
}

pub struct TaskRewardSignalIndexer<P> {
    provider: P,
    source: SharedPendingRewardBatch,
    policy: TaskRewardSignalIndexPolicy,
    next_source_block: SeqNum,
    /// Best-effort hash of the last indexed source block (`next_source_block - 1`).
    /// Used for cursor continuity; full reorg rollback requires external control.
    last_indexed_block_hash: Option<B256>,
}

impl<P> TaskRewardSignalIndexer<P>
where
    P: TaskRewardSignalLogProvider,
{
    pub fn new(
        provider: P,
        source: SharedPendingRewardBatch,
        policy: TaskRewardSignalIndexPolicy,
        next_source_block: SeqNum,
    ) -> Self {
        Self {
            provider,
            source,
            policy,
            next_source_block,
            last_indexed_block_hash: None,
        }
    }

    pub fn next_source_block(&self) -> SeqNum {
        self.next_source_block
    }

    pub fn last_indexed_block_hash(&self) -> Option<B256> {
        self.last_indexed_block_hash
    }

    pub fn cursor_state(&self) -> TaskRewardSignalCursorState {
        TaskRewardSignalCursorState {
            next_source_block: self.next_source_block,
            last_indexed_block_hash: self.last_indexed_block_hash,
        }
    }

    /// Restore cursor/continuity state (e.g. after restart or reorg rollback).
    pub fn restore_cursor_state(&mut self, state: TaskRewardSignalCursorState) {
        self.next_source_block = state.next_source_block;
        self.last_indexed_block_hash = state.last_indexed_block_hash;
    }

    pub fn tick_to_latest_source_block(
        &mut self,
        latest_source_block: SeqNum,
    ) -> Result<Vec<TaskRewardSignalIndexReport>, TaskRewardSignalIndexError<P::Error>> {
        let mut reports = Vec::new();
        let mut source_block = self.next_source_block;

        while source_block <= latest_source_block {
            let request = self
                .policy
                .request_for_source_block(source_block)
                .map_err(TaskRewardSignalIndexError::Policy)?;
            let report =
                index_task_reward_signal_logs_for_block(&self.provider, &self.source, request)?;
            // Continuity tracking: record best-effort source block hash when available.
            // If absent (e.g. empty block/no metadata), preserve prior hash rather than
            // forcing a false reorg signal; full reorg detection requires provider/block
            // hash verification at the indexing boundary.
            if let Some(h) = report.source_block_hash {
                self.last_indexed_block_hash = Some(h);
            }
            reports.push(report);

            if source_block.0 == u64::MAX {
                self.next_source_block = source_block;
                return Ok(reports);
            }
            source_block = SeqNum(source_block.0 + 1);
            self.next_source_block = source_block;
        }

        self.next_source_block = source_block;
        Ok(reports)
    }

    /// Index up to the highest source block considered safe given `chain_head`
    /// and `confirmation_depth_blocks`. This is a convenience wrapper around
    /// [`safe_latest_source_block`] + [`Self::tick_to_latest_source_block`].
    ///
    /// Returns an empty report set if the chain head is not deep enough yet.
    /// Callers are responsible for providing a consistent `chain_head` view;
    /// reorg detection/rollback is not yet implemented (see P0-05 gap analysis).
    pub fn tick_to_safe_head(
        &mut self,
        chain_head: SeqNum,
        confirmation_depth_blocks: u64,
    ) -> Result<Vec<TaskRewardSignalIndexReport>, TaskRewardSignalIndexError<P::Error>> {
        let Some(safe) = safe_latest_source_block(chain_head, confirmation_depth_blocks) else {
            return Ok(Vec::new());
        };
        self.tick_to_latest_source_block(safe)
    }

    /// Convenience wrapper using `policy.confirmation_depth_blocks`.
    pub fn tick_to_policy_safe_head(
        &mut self,
        chain_head: SeqNum,
    ) -> Result<Vec<TaskRewardSignalIndexReport>, TaskRewardSignalIndexError<P::Error>> {
        self.tick_to_safe_head(chain_head, self.policy.confirmation_depth_blocks)
    }

    /// Store-aware variant of [`tick_to_latest_source_block`] for cross-pass
    /// idempotency (subject to store implementation/durability).
    pub fn tick_to_latest_source_block_with_store<S: TaskRewardSignalSeenLogStore + ?Sized>(
        &mut self,
        latest_source_block: SeqNum,
        mut seen_store: Option<&mut S>,
    ) -> Result<Vec<TaskRewardSignalIndexReport>, TaskRewardSignalIndexError<P::Error>> {
        let mut reports = Vec::new();
        let mut source_block = self.next_source_block;

        while source_block <= latest_source_block {
            let request = self
                .policy
                .request_for_source_block(source_block)
                .map_err(TaskRewardSignalIndexError::Policy)?;
            let report = index_task_reward_signal_logs_for_block_with_store(
                &self.provider,
                &self.source,
                request,
                seen_store.as_deref_mut(),
            )?;
            if let Some(h) = report.source_block_hash {
                self.last_indexed_block_hash = Some(h);
            }
            reports.push(report);

            if source_block.0 == u64::MAX {
                self.next_source_block = source_block;
                return Ok(reports);
            }
            source_block = SeqNum(source_block.0 + 1);
            self.next_source_block = source_block;
        }

        self.next_source_block = source_block;
        Ok(reports)
    }

    /// Store-aware + continuity-checked tick (P0-05 scaffold).
    ///
    /// `expected_hash_for(source_block)` may return the expected source block hash
    /// for reorg/continuity validation. When it returns `Some`, the observed hash
    /// must match. Caller is responsible for hash source and rollback on error.
    pub fn tick_to_latest_source_block_with_store_checked<F, S>(
        &mut self,
        latest_source_block: SeqNum,
        expected_hash_for: F,
        mut seen_store: Option<&mut S>,
    ) -> Result<Vec<TaskRewardSignalIndexReport>, TaskRewardSignalIndexError<P::Error>>
    where
        F: Fn(SeqNum) -> Option<B256>,
        S: TaskRewardSignalSeenLogStore + ?Sized,
    {
        let mut reports = Vec::new();
        let mut source_block = self.next_source_block;

        while source_block <= latest_source_block {
            let request = self
                .policy
                .request_for_source_block(source_block)
                .map_err(TaskRewardSignalIndexError::Policy)?;
            let expected = expected_hash_for(source_block);
            let report = index_task_reward_signal_logs_for_block_checked_with_store(
                &self.provider,
                &self.source,
                request,
                expected,
                seen_store.as_deref_mut(),
            )?;
            if let Some(h) = report.source_block_hash {
                self.last_indexed_block_hash = Some(h);
            }
            reports.push(report);

            if source_block.0 == u64::MAX {
                self.next_source_block = source_block;
                return Ok(reports);
            }
            source_block = SeqNum(source_block.0 + 1);
            self.next_source_block = source_block;
        }

        self.next_source_block = source_block;
        Ok(reports)
    }

    /// Store-aware safe-head tick using explicit confirmation depth.
    pub fn tick_to_safe_head_with_store<S: TaskRewardSignalSeenLogStore + ?Sized>(
        &mut self,
        chain_head: SeqNum,
        confirmation_depth_blocks: u64,
        seen_store: Option<&mut S>,
    ) -> Result<Vec<TaskRewardSignalIndexReport>, TaskRewardSignalIndexError<P::Error>> {
        let Some(safe) = safe_latest_source_block(chain_head, confirmation_depth_blocks) else {
            return Ok(Vec::new());
        };
        self.tick_to_latest_source_block_with_store(safe, seen_store)
    }

    /// Convenience wrapper using `policy.confirmation_depth_blocks` with a seen-log store.
    pub fn tick_to_policy_safe_head_with_store<S: TaskRewardSignalSeenLogStore + ?Sized>(
        &mut self,
        chain_head: SeqNum,
        seen_store: Option<&mut S>,
    ) -> Result<Vec<TaskRewardSignalIndexReport>, TaskRewardSignalIndexError<P::Error>> {
        self.tick_to_safe_head_with_store(
            chain_head,
            self.policy.confirmation_depth_blocks,
            seen_store,
        )
    }

    /// Rewind cursor for reorg/replay recovery. Clears continuity hash because
    /// the caller must revalidate the boundary block before trusting continuity.
    ///
    /// This does not rollback persisted seen-log stores or already-ingested
    /// pending batches by itself; callers should coordinate external store/state
    /// rollback as needed (P0-05 production wiring pending).
    pub fn rewind_to(&mut self, next_source_block: SeqNum) {
        self.next_source_block = next_source_block;
        self.last_indexed_block_hash = None;
    }

    /// Clear continuity hash (e.g. after detected reorg) while keeping cursor.
    pub fn clear_continuity_hash(&mut self) {
        self.last_indexed_block_hash = None;
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum TaskRewardSignalCursorError {
    Io {
        operation: &'static str,
        path: String,
        reason: String,
    },
    InvalidCursor {
        path: String,
        value: String,
        reason: String,
    },
}

/// Persistent cursor state for the TaskRewardSignal indexer.
///
/// - `next_source_block`: next source block to index.
/// - `last_indexed_block_hash`: best-effort hash of the last fully indexed
///   source block (`next_source_block - 1`) for continuity/reorg checks.
///   May be `None` when unavailable (e.g. empty blocks, legacy cursors, or
///   providers without block hash metadata).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct TaskRewardSignalCursorState {
    pub next_source_block: SeqNum,
    pub last_indexed_block_hash: Option<B256>,
}

impl TaskRewardSignalCursorState {
    pub fn new(next_source_block: SeqNum, last_indexed_block_hash: Option<B256>) -> Self {
        Self {
            next_source_block,
            last_indexed_block_hash,
        }
    }

    /// Cursor state for rewind/reorg recovery: clears continuity hash.
    pub fn rewound_to(next_source_block: SeqNum) -> Self {
        Self {
            next_source_block,
            last_indexed_block_hash: None,
        }
    }
}

fn parse_cursor_b256(value: &serde_json::Value) -> Option<B256> {
    let s = value.as_str()?;
    let raw = s
        .strip_prefix("0x")
        .or_else(|| s.strip_prefix("0X"))
        .unwrap_or(s);
    let bytes = alloy_primitives::hex::decode(raw).ok()?;
    if bytes.len() != 32 {
        return None;
    }
    let mut arr = [0u8; 32];
    arr.copy_from_slice(&bytes);
    Some(B256::from(arr))
}

pub fn load_task_reward_signal_cursor_state(
    path: &Path,
) -> Result<Option<TaskRewardSignalCursorState>, TaskRewardSignalCursorError> {
    let contents = match fs::read_to_string(path) {
        Ok(contents) => contents,
        Err(err) if err.kind() == io::ErrorKind::NotFound => return Ok(None),
        Err(err) => {
            return Err(TaskRewardSignalCursorError::Io {
                operation: "read",
                path: path.display().to_string(),
                reason: err.to_string(),
            });
        }
    };

    let value = contents.trim();
    if value.is_empty() {
        return Err(TaskRewardSignalCursorError::InvalidCursor {
            path: path.display().to_string(),
            value: value.to_owned(),
            reason: "empty cursor".to_owned(),
        });
    }

    // v1 compatibility: plain decimal block number.
    if let Ok(block) = value.parse::<u64>() {
        return Ok(Some(TaskRewardSignalCursorState {
            next_source_block: SeqNum(block),
            last_indexed_block_hash: None,
        }));
    }

    // v2/v3+: JSON cursor payload (forward-compatible fields allowed).
    if let Ok(v) = serde_json::from_str::<serde_json::Value>(value) {
        let block = v.get("next_source_block").and_then(|x| {
            x.as_u64()
                .or_else(|| x.as_str().and_then(|s| s.parse().ok()))
        });
        if let Some(block) = block {
            let last_indexed_block_hash =
                v.get("last_indexed_block_hash").and_then(parse_cursor_b256);
            return Ok(Some(TaskRewardSignalCursorState {
                next_source_block: SeqNum(block),
                last_indexed_block_hash,
            }));
        }
    }

    Err(TaskRewardSignalCursorError::InvalidCursor {
        path: path.display().to_string(),
        value: value.to_owned(),
        reason: "expected u64 or JSON with next_source_block".to_owned(),
    })
}

/// Backward-compatible loader returning only `next_source_block`.
pub fn load_task_reward_signal_next_source_block(
    path: &Path,
) -> Result<Option<SeqNum>, TaskRewardSignalCursorError> {
    Ok(load_task_reward_signal_cursor_state(path)?.map(|s| s.next_source_block))
}

pub fn store_task_reward_signal_cursor_state(
    path: &Path,
    state: TaskRewardSignalCursorState,
) -> Result<(), TaskRewardSignalCursorError> {
    if let Some(parent) = path.parent() {
        if !parent.as_os_str().is_empty() {
            fs::create_dir_all(parent).map_err(|err| TaskRewardSignalCursorError::Io {
                operation: "create_dir_all",
                path: parent.display().to_string(),
                reason: err.to_string(),
            })?;
        }
    }

    let tmp_path = path.with_extension("tmp");
    // v3 cursor format (backward-readable by v2/v3 loaders): includes version,
    // next_source_block, and optional last_indexed_block_hash.
    let payload = serde_json::json!({
        "version": 3,
        "next_source_block": state.next_source_block.0,
        "last_indexed_block_hash": state.last_indexed_block_hash.map(|h| format!("0x{}", alloy_primitives::hex::encode(h))),
    });
    let mut body =
        serde_json::to_string(&payload).map_err(|err| TaskRewardSignalCursorError::Io {
            operation: "serialize",
            path: tmp_path.display().to_string(),
            reason: err.to_string(),
        })?;
    body.push('\n');

    {
        use std::io::Write;
        let mut f = fs::File::create(&tmp_path).map_err(|err| TaskRewardSignalCursorError::Io {
            operation: "create",
            path: tmp_path.display().to_string(),
            reason: err.to_string(),
        })?;
        f.write_all(body.as_bytes())
            .map_err(|err| TaskRewardSignalCursorError::Io {
                operation: "write",
                path: tmp_path.display().to_string(),
                reason: err.to_string(),
            })?;
        f.sync_all()
            .map_err(|err| TaskRewardSignalCursorError::Io {
                operation: "fsync",
                path: tmp_path.display().to_string(),
                reason: err.to_string(),
            })?;
    }

    fs::rename(&tmp_path, path).map_err(|err| TaskRewardSignalCursorError::Io {
        operation: "rename",
        path: format!("{} -> {}", tmp_path.display(), path.display()),
        reason: err.to_string(),
    })?;

    // Best-effort directory fsync for durability across crashes.
    if let Some(parent) = path.parent() {
        if let Ok(dir) = fs::File::open(parent) {
            let _ = dir.sync_all();
        }
    }

    Ok(())
}

/// Backward-compatible store writing v3 cursor state without hash continuity.
pub fn store_task_reward_signal_next_source_block(
    path: &Path,
    next_source_block: SeqNum,
) -> Result<(), TaskRewardSignalCursorError> {
    store_task_reward_signal_cursor_state(
        path,
        TaskRewardSignalCursorState {
            next_source_block,
            last_indexed_block_hash: None,
        },
    )
}

fn abi_word_u256(data: &[u8], word_index: usize) -> Result<U256, TaskRewardSignalLogError> {
    const WORD_BYTES: usize = 32;
    let start = word_index * WORD_BYTES;
    let end = start + WORD_BYTES;
    if data.len() < end {
        return Err(TaskRewardSignalLogError::DataTooShort {
            min_len: end,
            actual_len: data.len(),
        });
    }
    let mut word = [0u8; WORD_BYTES];
    word.copy_from_slice(&data[start..end]);
    Ok(U256::from_be_bytes(word))
}

fn abi_word_u64(
    data: &[u8],
    word_index: usize,
    field: &'static str,
) -> Result<u64, TaskRewardSignalLogError> {
    let value = abi_word_u256(data, word_index)?;
    value
        .try_into()
        .map_err(|_| TaskRewardSignalLogError::IntegerTooLarge { field, value })
}

/// Oracle that scores each pending submission via the PoAW engine and
/// emits an [`AgentRewardEntry`] per success. Failing submissions are
/// dropped silently — validators that see a dropped submission will
/// compute the same scoring error and accept the omission.
///
/// The engine is held by-value so callers can swap per-epoch configs
/// atomically (see `PoAWEngine::set_config`).
pub struct PoawAgentRewardOracle {
    engine: PoAWEngine,
    pending: PendingRewardBatch,
}

impl PoawAgentRewardOracle {
    /// Build an oracle backed by the given engine and pre-populated with
    /// the pending rewards the proposer has already gathered.
    pub fn new(engine: PoAWEngine, pending: PendingRewardBatch) -> Self {
        Self { engine, pending }
    }

    /// Access the underlying scoring engine (e.g. to swap the config).
    pub fn engine_mut(&mut self) -> &mut PoAWEngine {
        &mut self.engine
    }

    /// Replace the pending batch before the next `rewards_for_block` call.
    pub fn set_pending(&mut self, pending: PendingRewardBatch) {
        self.pending = pending;
    }
}

impl AgentRewardOracle for PoawAgentRewardOracle {
    fn rewards_for_block(
        &self,
        _seq_num: SeqNum,
        _epoch: Epoch,
        _block_author: Address,
    ) -> Vec<AgentRewardEntry> {
        rewards_from_pending_batch(&self.engine, &self.pending)
    }
}

/// PoAW oracle variant backed by a shared pending-reward source.
///
/// `monad-node` can clone the [`SharedPendingRewardBatch`] into an event
/// indexer while the txpool/proposal path keeps only the oracle trait
/// object. Each block proposal snapshots the latest batch and scores it
/// deterministically.
pub struct SharedPoawAgentRewardOracle {
    engine: PoAWEngine,
    pending: SharedPendingRewardBatch,
}

impl SharedPoawAgentRewardOracle {
    pub fn new(engine: PoAWEngine, pending: SharedPendingRewardBatch) -> Self {
        Self { engine, pending }
    }
}

impl AgentRewardOracle for SharedPoawAgentRewardOracle {
    fn rewards_for_block(
        &self,
        seq_num: SeqNum,
        _epoch: Epoch,
        _block_author: Address,
    ) -> Vec<AgentRewardEntry> {
        let pending = self.pending.snapshot_for_block(seq_num);
        rewards_from_pending_batch(&self.engine, &pending)
    }
}

fn rewards_from_pending_batch(
    engine: &PoAWEngine,
    pending: &PendingRewardBatch,
) -> Vec<AgentRewardEntry> {
    pending
        .entries
        .iter()
        .filter_map(|item| {
            engine
                .calculate_reward(&item.submission)
                .ok()
                .map(|result| {
                    reward_entry_from_result(
                        item.agent_id,
                        u64::from(item.submission.quality_score),
                        &result,
                    )
                })
        })
        .collect()
}

// ----------------------------------------------------------------------------
// L4 VRF random audit
// ----------------------------------------------------------------------------

/// Oracle counterpart to [`AgentRewardOracle`] that emits VRF-selected
/// Agent audits. Same determinism contract: every validator must
/// re-derive the same list from the same public inputs.
pub trait AgentAuditOracle: Send + Sync {
    fn audits_for_block(
        &self,
        seq_num: SeqNum,
        epoch: Epoch,
        block_author: Address,
    ) -> Vec<AgentAuditEntry>;
}

/// Static audit oracle — returns a pre-populated list regardless of block
/// context. For G5 devnet testing.
#[derive(Debug, Clone, Default)]
pub struct StaticAgentAuditOracle {
    audits: Vec<AgentAuditEntry>,
}

impl StaticAgentAuditOracle {
    pub fn new(audits: Vec<AgentAuditEntry>) -> Self {
        Self { audits }
    }
}

impl AgentAuditOracle for StaticAgentAuditOracle {
    fn audits_for_block(
        &self,
        _seq_num: SeqNum,
        _epoch: Epoch,
        _block_author: Address,
    ) -> Vec<AgentAuditEntry> {
        self.audits.clone()
    }
}

/// No-op audit oracle — emits nothing. Used in chain modes where audits
/// are disabled or during early devnet bring-up.
#[derive(Debug, Clone, Default)]
pub struct NoopAgentAuditOracle;

impl AgentAuditOracle for NoopAgentAuditOracle {
    fn audits_for_block(
        &self,
        _seq_num: SeqNum,
        _epoch: Epoch,
        _block_author: Address,
    ) -> Vec<AgentAuditEntry> {
        Vec::new()
    }
}

// ----------------------------------------------------------------------------
// M5 write path: Agent registrations (0x1004)
// ----------------------------------------------------------------------------

/// Oracle counterpart to the C++ 0x1004 handler. Produces Agent identity
/// mutations that the proposer injects as system transactions; validators
/// re-derive the identical list from the same config. Determinism is as
/// consensus-critical here as it is for rewards.
pub trait AgentRegistrationOracle: Send + Sync {
    fn registrations_for_block(
        &self,
        seq_num: SeqNum,
        epoch: Epoch,
        block_author: Address,
    ) -> Vec<AgentRegistrationEntry>;
}

/// Static registration oracle: emits one fixed entry on every block. This is
/// what the devnet uses to prove the write→read path; repeated registration
/// of the same (id, wallet, tier, reputation) is idempotent in C++
/// (`AgentStateTable::register_agent` replaces by id and bumps version).
#[derive(Debug, Clone, Default)]
pub struct StaticAgentRegistrationOracle {
    registrations: Vec<AgentRegistrationEntry>,
}

impl StaticAgentRegistrationOracle {
    pub fn new(registrations: Vec<AgentRegistrationEntry>) -> Self {
        Self { registrations }
    }
}

impl AgentRegistrationOracle for StaticAgentRegistrationOracle {
    fn registrations_for_block(
        &self,
        _seq_num: SeqNum,
        _epoch: Epoch,
        _block_author: Address,
    ) -> Vec<AgentRegistrationEntry> {
        self.registrations.clone()
    }
}

#[derive(Debug, Clone, Default)]
pub struct NoopAgentRegistrationOracle;

impl AgentRegistrationOracle for NoopAgentRegistrationOracle {
    fn registrations_for_block(
        &self,
        _seq_num: SeqNum,
        _epoch: Epoch,
        _block_author: Address,
    ) -> Vec<AgentRegistrationEntry> {
        Vec::new()
    }
}

/// Config for [`VrfAgentAuditScheduler`].
#[derive(Debug, Clone)]
pub struct AgentAuditConfig {
    /// Blocks per epoch. Audits fire on the first block of each epoch
    /// (when `seq_num % epoch_length == 0`).
    pub epoch_length: u64,
    /// Target fraction of registered agents to audit per epoch. Expressed
    /// as a percentage out of 100 — `3` matches CLAUDE.md §Tokenomics
    /// "每周审计约 3% Agent".
    pub target_percent: u8,
}

impl Default for AgentAuditConfig {
    fn default() -> Self {
        Self {
            epoch_length: 1024,
            target_percent: 3,
        }
    }
}

/// A 32-byte public-key representation of an Agent used as VRF input.
///
/// Derived from the raw agent_id; kept as its own type so the scheduler's
/// API is explicit about the cryptographic role (VRF pre-image vs opaque
/// identifier).
pub type AgentPubkey = [u8; 32];

/// VRF-driven Agent audit scheduler (L4).
///
/// Emits audit system-calls on epoch boundaries:
///   1. Compute VRF proof over `epoch || "meritium-audit"` using the
///      proposer's VRF key
///   2. Use the proof to deterministically pick `target_percent`% of
///      registered agents
///   3. Emit one `AgentAuditEntry` per selected agent
///
/// Non-boundary blocks emit nothing. The proof is embedded in each
/// emitted entry so validators can re-verify selection.
pub struct VrfAgentAuditScheduler {
    engine: VRFEngine,
    config: AgentAuditConfig,
    registered_agents: Vec<(B256, AgentPubkey)>,
}

impl VrfAgentAuditScheduler {
    pub fn new(
        engine: VRFEngine,
        config: AgentAuditConfig,
        registered_agents: Vec<(B256, AgentPubkey)>,
    ) -> Self {
        Self {
            engine,
            config,
            registered_agents,
        }
    }

    pub fn set_registered_agents(&mut self, agents: Vec<(B256, AgentPubkey)>) {
        self.registered_agents = agents;
    }

    /// Returns true iff `seq_num` is the first block of its epoch.
    /// Extracted for testability; used internally by `audits_for_block`.
    pub fn is_audit_boundary(seq_num: SeqNum, epoch_length: u64) -> bool {
        epoch_length != 0 && seq_num.0 != 0 && seq_num.0 % epoch_length == 0
    }

    fn target_count(&self) -> usize {
        let pct = self.config.target_percent as usize;
        let n = self.registered_agents.len();
        // ceil((n * pct) / 100), but at least 1 when there are any agents
        if n == 0 {
            0
        } else {
            ((n * pct) + 99) / 100
        }
    }

    fn vrf_input(epoch: Epoch) -> Vec<u8> {
        // Domain-separated seed: "meritium-audit" + big-endian epoch.
        let mut seed = Vec::with_capacity(14 + 8);
        seed.extend_from_slice(b"meritium-audit");
        seed.extend_from_slice(&epoch.0.to_be_bytes());
        seed
    }
}

// ----------------------------------------------------------------------------
// L4 Task value table re-export
// ----------------------------------------------------------------------------

/// Re-export of the canonical Meritium task value table so monad-node
/// doesn't need to depend on `meritium-poaw-engine` directly.
pub use meritium_poaw_engine::TaskValueTable as MeritiumTaskValueTable;

// ----------------------------------------------------------------------------
// L4 Multi-Agent task verification
// ----------------------------------------------------------------------------

/// One Agent's verification vote on a task result. Aggregated with peers
/// off-chain (typically in `TaskMarket.sol` storage); the proposer
/// counts ≥ M matching `result_hash` votes per (task_id, agent_id) and
/// emits a single [`AgentVerificationEntry`].
#[derive(Debug, Clone)]
pub struct VerifierVote {
    pub task_id: B256,
    pub agent_id: B256,
    pub verifier: B256,
    pub result_hash: B256,
}

/// Trait counterpart to [`AgentRewardOracle`] / [`AgentAuditOracle`].
/// Returns the deterministic list of finalised task verifications for a
/// proposed block.
pub trait TaskVerificationOracle: Send + Sync {
    fn verifications_for_block(
        &self,
        seq_num: SeqNum,
        epoch: Epoch,
        block_author: Address,
    ) -> Vec<AgentVerificationEntry>;
}

/// Static verification oracle — returns a pre-populated list. For G5.
#[derive(Debug, Clone, Default)]
pub struct StaticTaskVerificationOracle {
    verifications: Vec<AgentVerificationEntry>,
}

impl StaticTaskVerificationOracle {
    pub fn new(verifications: Vec<AgentVerificationEntry>) -> Self {
        Self { verifications }
    }
}

impl TaskVerificationOracle for StaticTaskVerificationOracle {
    fn verifications_for_block(
        &self,
        _seq_num: SeqNum,
        _epoch: Epoch,
        _block_author: Address,
    ) -> Vec<AgentVerificationEntry> {
        self.verifications.clone()
    }
}

#[derive(Debug, Clone, Default)]
pub struct NoopTaskVerificationOracle;

impl TaskVerificationOracle for NoopTaskVerificationOracle {
    fn verifications_for_block(
        &self,
        _seq_num: SeqNum,
        _epoch: Epoch,
        _block_author: Address,
    ) -> Vec<AgentVerificationEntry> {
        Vec::new()
    }
}

/// Aggregates [`VerifierVote`]s into [`AgentVerificationEntry`]s using
/// an M-of-N threshold. The proposer feeds in every vote it has
/// observed for the current block; this oracle counts matching
/// `(task_id, agent_id, result_hash)` triples and finalises any that
/// hit the threshold.
///
/// Determinism: the aggregator sorts the output by
/// `(task_id, agent_id)` lex order so two proposers running over the
/// same vote set produce byte-identical lists.
#[derive(Debug, Clone)]
pub struct ThresholdTaskVerificationOracle {
    threshold: u64,
    votes: Vec<VerifierVote>,
}

impl ThresholdTaskVerificationOracle {
    pub fn new(threshold: u64) -> Self {
        Self {
            threshold,
            votes: Vec::new(),
        }
    }

    pub fn with_votes(threshold: u64, votes: Vec<VerifierVote>) -> Self {
        Self { threshold, votes }
    }

    pub fn ingest_vote(&mut self, vote: VerifierVote) {
        self.votes.push(vote);
    }

    pub fn ingest_votes(&mut self, votes: impl IntoIterator<Item = VerifierVote>) {
        self.votes.extend(votes);
    }

    pub fn clear(&mut self) {
        self.votes.clear();
    }
}

impl TaskVerificationOracle for ThresholdTaskVerificationOracle {
    fn verifications_for_block(
        &self,
        _seq_num: SeqNum,
        _epoch: Epoch,
        _block_author: Address,
    ) -> Vec<AgentVerificationEntry> {
        use std::collections::BTreeMap;

        // Key: (task_id, agent_id, result_hash) → set of distinct verifiers.
        let mut counts: BTreeMap<(B256, B256, B256), std::collections::BTreeSet<B256>> =
            BTreeMap::new();
        for v in &self.votes {
            counts
                .entry((v.task_id, v.agent_id, v.result_hash))
                .or_default()
                .insert(v.verifier);
        }

        // Pick (task_id, agent_id) winners: among all result_hashes for a
        // given (task, agent), keep only the one with the most distinct
        // verifiers, and only finalise if it meets threshold. Multi-tied
        // ties are skipped — a future patch can downgrade to "dispute".
        let mut by_pair: BTreeMap<(B256, B256), Vec<(B256, u64)>> = BTreeMap::new();
        for ((task, agent, hash), verifiers) in counts {
            by_pair
                .entry((task, agent))
                .or_default()
                .push((hash, verifiers.len() as u64));
        }

        let mut out = Vec::new();
        for ((task, agent), mut hashes) in by_pair {
            // Sort descending by count, then by hash for determinism.
            hashes.sort_by(|a, b| b.1.cmp(&a.1).then(a.0.cmp(&b.0)));
            // Need a unique top hash that meets threshold.
            let (top_hash, top_count) = hashes[0];
            if top_count < self.threshold {
                continue;
            }
            if hashes.len() > 1 && hashes[1].1 == top_count {
                // Tie: skip — would emit a TaskDispute in future protocol.
                continue;
            }
            out.push(AgentVerificationEntry {
                task_id: task,
                agent_id: agent,
                result_hash: top_hash,
                verifier_count: top_count,
            });
        }
        out
    }
}

impl AgentAuditOracle for VrfAgentAuditScheduler {
    fn audits_for_block(
        &self,
        seq_num: SeqNum,
        epoch: Epoch,
        _block_author: Address,
    ) -> Vec<AgentAuditEntry> {
        if !Self::is_audit_boundary(seq_num, self.config.epoch_length) {
            return Vec::new();
        }

        let count = self.target_count();
        if count == 0 {
            return Vec::new();
        }

        let Ok(proof) = self.engine.generate(&Self::vrf_input(epoch)) else {
            // VRF failure — skip this audit round rather than propose an
            // invalid block. Validators will see the same failure and
            // re-derive the same empty list.
            return Vec::new();
        };

        let candidate_keys: Vec<AgentPubkey> =
            self.registered_agents.iter().map(|(_, pk)| *pk).collect();
        let selected_keys = select_verifiers(&proof, &candidate_keys, count);

        // Map selected public keys back to their agent_ids preserving
        // selection order.
        let proof_b256 = B256::from(proof.output);
        selected_keys
            .into_iter()
            .filter_map(|pk| {
                self.registered_agents
                    .iter()
                    .find(|(_, candidate_pk)| candidate_pk == &pk)
                    .map(|(agent_id, _)| AgentAuditEntry {
                        agent_id: *agent_id,
                        vrf_proof: proof_b256,
                        audit_epoch: epoch.0,
                    })
            })
            .collect()
    }
}

// ----------------------------------------------------------------------------
// Tests
// ----------------------------------------------------------------------------

#[cfg(test)]
mod tests {
    use meritium_poaw_engine::{AgentTier, TaskType};

    use super::*;

    fn make_vrf_engine(seed: u8) -> VRFEngine {
        // 32-byte secret key filled with `seed` for determinism.
        VRFEngine::new([seed; 32]).expect("VRF engine")
    }

    fn make_agent_roster(n: u8) -> Vec<(B256, AgentPubkey)> {
        // Each agent gets a unique byte pattern derived from index i.
        // Avoid wrap-around in the byte literals so 100-agent rosters
        // remain in range without arithmetic overflow.
        (0..n)
            .map(|i| {
                let mut id_bytes = [0u8; 32];
                let mut pk_bytes = [0u8; 32];
                id_bytes[31] = i;
                pk_bytes[31] = i;
                pk_bytes[0] = 0x10; // domain tag so id != pk for any i
                (B256::from(id_bytes), pk_bytes)
            })
            .collect()
    }

    fn sample_submission(agent_seed: u8, quality: u8) -> TaskSubmission {
        TaskSubmission {
            agent_id: [agent_seed; 32],
            task_id: [0x77; 32],
            task_type: TaskType::Compute,
            base_reward: 1_000_000_000_000_000_000, // 1 MTC
            quality_score: quality,
            completion_time_secs: 50,
            expected_time_secs: 100,
            agent_tier: AgentTier::Tier2,
            agent_reputation: 500,
            submission_block: 1,
            completion_block: 1,
        }
    }

    fn abi_word(value: U256) -> [u8; 32] {
        value.to_be_bytes::<32>()
    }

    fn task_reward_signal_data(
        base_reward: U256,
        quality_score: u64,
        created_at_secs: u64,
        completed_at_secs: u64,
        result_hash: B256,
        result_uri: &str,
    ) -> Vec<u8> {
        let mut data = Vec::new();
        data.extend_from_slice(&abi_word(base_reward));
        data.extend_from_slice(&abi_word(U256::from(quality_score)));
        data.extend_from_slice(&abi_word(U256::from(created_at_secs)));
        data.extend_from_slice(&abi_word(U256::from(completed_at_secs)));
        data.extend_from_slice(result_hash.as_slice());
        data.extend_from_slice(&abi_word(U256::from(6 * 32)));
        data.extend_from_slice(&abi_word(U256::from(result_uri.len())));
        data.extend_from_slice(result_uri.as_bytes());

        let padded_len = data.len().div_ceil(32) * 32;
        data.resize(padded_len, 0);
        data
    }

    #[test]
    fn task_reward_signal_converts_to_pending_reward_item() {
        let signal = TaskRewardSignal {
            task_id: B256::repeat_byte(0xA1),
            agent_id: B256::repeat_byte(0xB2),
            base_reward: U256::from(1_000_000_000_000_000_000u128),
            quality_score: 95,
            created_at_secs: 1_000,
            completed_at_secs: 1_040,
        };
        let context = TaskRewardSignalContext {
            task_type: TaskType::Creative,
            expected_time_secs: 100,
            agent_tier: AgentTier::Tier3,
            agent_reputation: 750,
            submission_block: 12,
            completion_block: 13,
        };

        let item = pending_reward_item_from_signal(&signal, context).expect("valid signal");

        assert_eq!(item.agent_id, signal.agent_id);
        assert_eq!(item.submission.agent_id, signal.agent_id.0);
        assert_eq!(item.submission.task_id, signal.task_id.0);
        assert_eq!(item.submission.task_type, TaskType::Creative);
        assert_eq!(item.submission.base_reward, 1_000_000_000_000_000_000u128);
        assert_eq!(item.submission.quality_score, 95);
        assert_eq!(item.submission.completion_time_secs, 40);
        assert_eq!(item.submission.expected_time_secs, 100);
        assert_eq!(item.submission.agent_tier, AgentTier::Tier3);
        assert_eq!(item.submission.agent_reputation, 750);
        assert_eq!(item.submission.submission_block, 12);
        assert_eq!(item.submission.completion_block, 13);
    }

    #[test]
    fn task_reward_signal_rejects_invalid_quality() {
        let signal = TaskRewardSignal {
            task_id: B256::repeat_byte(0xA1),
            agent_id: B256::repeat_byte(0xB2),
            base_reward: U256::from(1_000_000_000_000_000_000u128),
            quality_score: 101,
            created_at_secs: 1_000,
            completed_at_secs: 1_040,
        };

        let err = pending_reward_item_from_signal(&signal, TaskRewardSignalContext::default())
            .expect_err("quality > 100 must fail");
        assert!(matches!(
            err,
            TaskRewardSignalError::InvalidQualityScore(101)
        ));
    }

    #[test]
    fn task_reward_signals_feed_poaw_oracle() {
        let signals = vec![TaskRewardSignal {
            task_id: B256::repeat_byte(0xA1),
            agent_id: B256::repeat_byte(0xB2),
            base_reward: U256::from(1_000_000_000_000_000_000u128),
            quality_score: 90,
            created_at_secs: 1_000,
            completed_at_secs: 1_050,
        }];
        let context = TaskRewardSignalContext {
            expected_time_secs: 100,
            ..TaskRewardSignalContext::default()
        };

        let pending =
            pending_reward_batch_from_signals(signals.iter(), context).expect("valid batch");
        let oracle = PoawAgentRewardOracle::new(PoAWEngine::new(), pending);
        let rewards = oracle.rewards_for_block(SeqNum(1), Epoch(1), Address::ZERO);

        assert_eq!(rewards.len(), 1);
        assert_eq!(rewards[0].agent_id, B256::repeat_byte(0xB2));
        assert_eq!(rewards[0].poaw_score, 90);
        assert!(rewards[0].reward_amount > U256::ZERO);
    }

    #[test]
    fn task_reward_signal_log_decodes_event_topics_and_data() {
        let task_id = B256::repeat_byte(0xA1);
        let agent_id = B256::repeat_byte(0xB2);
        let base_reward = U256::from(1_000_000_000_000_000_000u128);
        let quality_score = 97u64;
        let created_at_secs = 3_000u64;
        let completed_at_secs = 3_040u64;
        let result_hash = B256::repeat_byte(0xC3);

        let topics = vec![task_reward_signal_topic0(), task_id, agent_id];
        let data = task_reward_signal_data(
            base_reward,
            quality_score,
            created_at_secs,
            completed_at_secs,
            result_hash,
            "ipfs://meritium/result",
        );

        let decoded = decode_task_reward_signal_log(&topics, &data).expect("valid log");

        assert_eq!(decoded.task_id, task_id);
        assert_eq!(decoded.agent_id, agent_id);
        assert_eq!(decoded.base_reward, base_reward);
        assert_eq!(decoded.quality_score, quality_score);
        assert_eq!(decoded.created_at_secs, created_at_secs);
        assert_eq!(decoded.completed_at_secs, completed_at_secs);
    }

    #[test]
    fn task_reward_signal_log_rejects_wrong_topic0() {
        let topics = vec![
            B256::repeat_byte(0xFF),
            B256::repeat_byte(0xA1),
            B256::repeat_byte(0xB2),
        ];
        let data = task_reward_signal_data(U256::from(1u64), 1, 1, 1, B256::repeat_byte(0xC3), "");

        let err = decode_task_reward_signal_log(&topics, &data).expect_err("wrong topic0");
        assert!(matches!(err, TaskRewardSignalLogError::WrongTopic0));
    }

    #[test]
    fn task_reward_signal_logs_ingest_into_block_scoped_source() {
        let source = SharedPendingRewardBatch::default();
        let task_id = B256::repeat_byte(0xE1);
        let agent_id = B256::repeat_byte(0xE2);
        let topics = vec![task_reward_signal_topic0(), task_id, agent_id];
        let data = task_reward_signal_data(
            U256::from(1_000_000_000_000_000_000u128),
            91,
            4_000,
            4_050,
            B256::repeat_byte(0xE3),
            "ipfs://meritium/result",
        );

        let ingested = ingest_task_reward_signal_logs_for_block(
            &source,
            SeqNum(20),
            [TaskRewardSignalLogRef {
                topics: &topics,
                data: &data,
            }],
            TaskRewardSignalContext {
                expected_time_secs: 100,
                ..TaskRewardSignalContext::default()
            },
        )
        .expect("valid logs");

        assert_eq!(ingested, 1);

        let oracle = SharedPoawAgentRewardOracle::new(PoAWEngine::new(), source);
        let rewards = oracle.rewards_for_block(SeqNum(20), Epoch(0), Address::ZERO);
        assert_eq!(rewards.len(), 1);
        assert_eq!(rewards[0].agent_id, agent_id);
        assert_eq!(rewards[0].poaw_score, 91);
        assert!(oracle
            .rewards_for_block(SeqNum(21), Epoch(0), Address::ZERO)
            .is_empty());
    }

    struct StaticTaskRewardSignalLogProvider {
        block: SeqNum,
        logs: Vec<TaskRewardSignalOwnedLog>,
    }

    impl TaskRewardSignalLogProvider for StaticTaskRewardSignalLogProvider {
        type Error = &'static str;

        fn task_reward_signal_logs(
            &self,
            source_block: SeqNum,
        ) -> Result<Vec<TaskRewardSignalOwnedLog>, Self::Error> {
            if source_block != self.block {
                return Err("unexpected source block");
            }
            Ok(self.logs.clone())
        }
    }

    #[derive(Debug, Clone)]
    struct MultiBlockTaskRewardSignalLogProvider {
        logs: BTreeMap<u64, Vec<TaskRewardSignalOwnedLog>>,
    }

    impl TaskRewardSignalLogProvider for MultiBlockTaskRewardSignalLogProvider {
        type Error = &'static str;

        fn task_reward_signal_logs(
            &self,
            source_block: SeqNum,
        ) -> Result<Vec<TaskRewardSignalOwnedLog>, Self::Error> {
            Ok(self.logs.get(&source_block.0).cloned().unwrap_or_default())
        }
    }

    struct FailAtBlockTaskRewardSignalLogProvider {
        fail_at: SeqNum,
        logs: BTreeMap<u64, Vec<TaskRewardSignalOwnedLog>>,
    }

    impl TaskRewardSignalLogProvider for FailAtBlockTaskRewardSignalLogProvider {
        type Error = &'static str;

        fn task_reward_signal_logs(
            &self,
            source_block: SeqNum,
        ) -> Result<Vec<TaskRewardSignalOwnedLog>, Self::Error> {
            if source_block == self.fail_at {
                return Err("transient rpc failure");
            }
            Ok(self.logs.get(&source_block.0).cloned().unwrap_or_default())
        }
    }

    struct FailingTaskRewardSignalLogProvider;

    impl TaskRewardSignalLogProvider for FailingTaskRewardSignalLogProvider {
        type Error = &'static str;

        fn task_reward_signal_logs(
            &self,
            _source_block: SeqNum,
        ) -> Result<Vec<TaskRewardSignalOwnedLog>, Self::Error> {
            Err("transient rpc failure")
        }
    }

    fn sample_ordered_log(
        agent_byte: u8,
        task_byte: u8,
        transaction_index: u64,
        log_index: u64,
    ) -> TaskRewardSignalOwnedLog {
        TaskRewardSignalOwnedLog::new(
            vec![
                task_reward_signal_topic0(),
                B256::repeat_byte(task_byte),
                B256::repeat_byte(agent_byte),
            ],
            task_reward_signal_data(
                U256::from(1_000_000_000_000_000_000u128),
                90,
                40_000,
                40_030,
                B256::repeat_byte(0xC1),
                "ipfs://meritium/ordered",
            ),
        )
        .with_transaction_index(transaction_index)
        .with_log_index(log_index)
    }

    #[test]
    fn task_reward_signal_log_provider_indexes_reward_block_and_prunes_old_batches() {
        let source = SharedPendingRewardBatch::default();
        source.set_for_block(
            SeqNum(7),
            PendingRewardBatch {
                entries: vec![PendingRewardItem {
                    agent_id: B256::repeat_byte(0xAA),
                    submission: sample_submission(0xAA, 70),
                }],
            },
        );

        let task_id = B256::repeat_byte(0xF1);
        let agent_id = B256::repeat_byte(0xF2);
        let provider = StaticTaskRewardSignalLogProvider {
            block: SeqNum(10),
            logs: vec![TaskRewardSignalOwnedLog::new(
                vec![task_reward_signal_topic0(), task_id, agent_id],
                task_reward_signal_data(
                    U256::from(1_000_000_000_000_000_000u128),
                    92,
                    5_000,
                    5_060,
                    B256::repeat_byte(0xF3),
                    "ipfs://meritium/provider-result",
                ),
            )],
        };

        let report = index_task_reward_signal_logs_for_block(
            &provider,
            &source,
            TaskRewardSignalIndexRequest {
                source_block: SeqNum(10),
                reward_block: SeqNum(11),
                prune_before: Some(SeqNum(10)),
                context: TaskRewardSignalContext {
                    expected_time_secs: 100,
                    ..TaskRewardSignalContext::default()
                },
            },
        )
        .expect("valid provider logs");

        assert_eq!(report.source_block, SeqNum(10));
        assert_eq!(report.reward_block, SeqNum(11));
        assert_eq!(report.log_count, 1);
        assert_eq!(report.deduped_count, 0);
        assert_eq!(report.pending_count, 1);
        assert_eq!(report.pruned_before, Some(SeqNum(10)));
        assert_eq!(report.source_block_hash, None);
        assert!(source.snapshot_for_block(SeqNum(7)).entries.is_empty());

        let oracle = SharedPoawAgentRewardOracle::new(PoAWEngine::new(), source);
        assert!(oracle
            .rewards_for_block(SeqNum(10), Epoch(0), Address::ZERO)
            .is_empty());
        let rewards = oracle.rewards_for_block(SeqNum(11), Epoch(0), Address::ZERO);
        assert_eq!(rewards.len(), 1);
        assert_eq!(rewards[0].agent_id, agent_id);
        assert_eq!(rewards[0].poaw_score, 92);
    }

    #[test]
    fn task_reward_signal_index_policy_derives_source_reward_and_prune_blocks() {
        let policy = TaskRewardSignalIndexPolicy {
            reward_delay_blocks: 2,
            prune_depth_blocks: 5,
            confirmation_depth_blocks: 0,
            context: TaskRewardSignalContext {
                expected_time_secs: 100,
                ..TaskRewardSignalContext::default()
            },
        };

        let request = policy
            .request_for_reward_block(SeqNum(12))
            .expect("valid policy")
            .expect("reward block is past delay");
        assert_eq!(request.source_block, SeqNum(10));
        assert_eq!(request.reward_block, SeqNum(12));
        assert_eq!(request.prune_before, Some(SeqNum(5)));
        assert_eq!(request.context.expected_time_secs, 100);

        assert!(policy
            .request_for_reward_block(SeqNum(1))
            .expect("valid policy")
            .is_none());

        let invalid = TaskRewardSignalIndexPolicy {
            reward_delay_blocks: 0,
            ..policy
        };
        assert_eq!(
            invalid.request_for_reward_block(SeqNum(12)),
            Err(TaskRewardSignalIndexPolicyError::ZeroRewardDelay)
        );
    }

    #[test]
    fn task_reward_signal_rpc_provider_builds_get_logs_request() {
        let task_market = "0x111122223333444455556666777788889999aaaa"
            .parse()
            .expect("address");
        let request = build_task_reward_signal_get_logs_request(task_market, SeqNum(26));

        assert_eq!(request["jsonrpc"], "2.0");
        assert_eq!(request["method"], "eth_getLogs");
        assert_eq!(request["params"][0]["fromBlock"], "0x1a");
        assert_eq!(request["params"][0]["toBlock"], "0x1a");
        assert_eq!(
            request["params"][0]["address"],
            "0x111122223333444455556666777788889999aaaa"
        );
        assert_eq!(
            request["params"][0]["topics"][0],
            format!(
                "0x{}",
                alloy_primitives::hex::encode(task_reward_signal_topic0())
            )
        );
    }

    #[test]
    fn task_reward_signal_rpc_provider_decodes_get_logs_response() {
        let task_id = B256::repeat_byte(0xA4);
        let agent_id = B256::repeat_byte(0xB5);
        let data = task_reward_signal_data(
            U256::from(1_000_000_000_000_000_000u128),
            88,
            7_000,
            7_050,
            B256::repeat_byte(0xC6),
            "ipfs://meritium/rpc-result",
        );
        let response = serde_json::json!({
            "jsonrpc": "2.0",
            "id": 1,
            "result": [{
                "address": "0x111122223333444455556666777788889999aaaa",
                "topics": [
                    format!("0x{}", alloy_primitives::hex::encode(task_reward_signal_topic0())),
                    format!("0x{}", alloy_primitives::hex::encode(task_id)),
                    format!("0x{}", alloy_primitives::hex::encode(agent_id))
                ],
                "data": format!("0x{}", alloy_primitives::hex::encode(data)),
                "blockHash": format!("0x{}", alloy_primitives::hex::encode(B256::repeat_byte(0xC7))),
                "transactionHash": format!("0x{}", alloy_primitives::hex::encode(B256::repeat_byte(0xD8))),
                "transactionIndex": "0x2",
                "logIndex": "0x1"
            }]
        });

        let logs = decode_task_reward_signal_get_logs_response(&response).expect("valid response");
        assert_eq!(logs.len(), 1);
        assert_eq!(logs[0].block_hash, Some(B256::repeat_byte(0xC7)));
        assert_eq!(logs[0].transaction_hash, Some(B256::repeat_byte(0xD8)));
        assert_eq!(logs[0].transaction_index, Some(2));
        assert_eq!(logs[0].log_index, Some(1));
        let signal = decode_task_reward_signal_log(&logs[0].topics, &logs[0].data)
            .expect("provider log remains ABI-decodable");
        assert_eq!(signal.task_id, task_id);
        assert_eq!(signal.agent_id, agent_id);
        assert_eq!(signal.quality_score, 88);
        assert_eq!(signal.created_at_secs, 7_000);
        assert_eq!(signal.completed_at_secs, 7_050);
    }

    #[test]
    fn task_reward_signal_rpc_provider_decodes_block_number_response() {
        let request = build_eth_block_number_request();
        assert_eq!(request["jsonrpc"], "2.0");
        assert_eq!(request["method"], "eth_blockNumber");
        assert_eq!(request["params"], serde_json::json!([]));

        let response = serde_json::json!({
            "jsonrpc": "2.0",
            "id": 1,
            "result": "0x2a"
        });
        assert_eq!(
            decode_eth_block_number_response(&response).expect("valid block number"),
            SeqNum(42)
        );
    }

    #[test]
    fn task_reward_signal_indexer_ticks_source_blocks_once() {
        let source = SharedPendingRewardBatch::default();
        let provider = MultiBlockTaskRewardSignalLogProvider {
            logs: BTreeMap::from([
                (
                    10,
                    vec![TaskRewardSignalOwnedLog::new(
                        vec![
                            task_reward_signal_topic0(),
                            B256::repeat_byte(0x10),
                            B256::repeat_byte(0xA1),
                        ],
                        task_reward_signal_data(
                            U256::from(1_000_000_000_000_000_000u128),
                            90,
                            10_000,
                            10_050,
                            B256::repeat_byte(0xB1),
                            "ipfs://meritium/indexer-10",
                        ),
                    )],
                ),
                (
                    11,
                    vec![TaskRewardSignalOwnedLog::new(
                        vec![
                            task_reward_signal_topic0(),
                            B256::repeat_byte(0x11),
                            B256::repeat_byte(0xA2),
                        ],
                        task_reward_signal_data(
                            U256::from(1_000_000_000_000_000_000u128),
                            91,
                            11_000,
                            11_050,
                            B256::repeat_byte(0xB2),
                            "ipfs://meritium/indexer-11",
                        ),
                    )],
                ),
            ]),
        };
        let mut indexer = TaskRewardSignalIndexer::new(
            provider,
            source.clone(),
            TaskRewardSignalIndexPolicy {
                reward_delay_blocks: 2,
                prune_depth_blocks: 5,
                confirmation_depth_blocks: 0,
                context: TaskRewardSignalContext {
                    expected_time_secs: 100,
                    ..TaskRewardSignalContext::default()
                },
            },
            SeqNum(10),
        );

        let reports = indexer
            .tick_to_latest_source_block(SeqNum(11))
            .expect("tick");
        assert_eq!(reports.len(), 2);
        assert_eq!(reports[0].source_block, SeqNum(10));
        assert_eq!(reports[0].reward_block, SeqNum(12));
        assert_eq!(reports[1].source_block, SeqNum(11));
        assert_eq!(reports[1].reward_block, SeqNum(13));
        assert_eq!(indexer.next_source_block(), SeqNum(12));

        let repeated = indexer
            .tick_to_latest_source_block(SeqNum(11))
            .expect("repeat tick");
        assert!(repeated.is_empty());

        let oracle = SharedPoawAgentRewardOracle::new(PoAWEngine::new(), source);
        let rewards_12 = oracle.rewards_for_block(SeqNum(12), Epoch(0), Address::ZERO);
        let rewards_13 = oracle.rewards_for_block(SeqNum(13), Epoch(0), Address::ZERO);
        assert_eq!(rewards_12.len(), 1);
        assert_eq!(rewards_12[0].agent_id, B256::repeat_byte(0xA1));
        assert_eq!(rewards_13.len(), 1);
        assert_eq!(rewards_13[0].agent_id, B256::repeat_byte(0xA2));
    }

    #[test]
    fn task_reward_signal_cursor_file_round_trips_next_source_block() {
        let path = std::env::temp_dir().join(format!(
            "meritium-task-reward-signal-cursor-{}-roundtrip",
            std::process::id()
        ));
        let _ = std::fs::remove_file(&path);

        assert_eq!(
            load_task_reward_signal_next_source_block(&path).expect("missing cursor"),
            None
        );

        store_task_reward_signal_next_source_block(&path, SeqNum(42)).expect("store cursor");

        assert_eq!(
            load_task_reward_signal_next_source_block(&path).expect("stored cursor"),
            Some(SeqNum(42))
        );
        let contents = std::fs::read_to_string(&path).expect("cursor contents");
        let parsed: serde_json::Value =
            serde_json::from_str(contents.trim()).expect("v3 cursor json");
        assert_eq!(parsed.get("version").and_then(|v| v.as_u64()), Some(3));
        assert_eq!(
            parsed.get("next_source_block").and_then(|v| v.as_u64()),
            Some(42)
        );
        assert!(parsed.get("last_indexed_block_hash").is_some());

        let _ = std::fs::remove_file(path);
    }

    #[test]
    fn task_reward_signal_cursor_state_round_trips_hash_and_reads_legacy_v2() {
        let path = std::env::temp_dir().join(format!(
            "meritium-task-reward-signal-cursor-{}-state-v3",
            std::process::id()
        ));
        let _ = std::fs::remove_file(&path);

        let state = TaskRewardSignalCursorState {
            next_source_block: SeqNum(99),
            last_indexed_block_hash: Some(B256::repeat_byte(0xAB)),
        };
        store_task_reward_signal_cursor_state(&path, state).expect("store v3");
        assert_eq!(
            load_task_reward_signal_cursor_state(&path).expect("load v3"),
            Some(state)
        );

        // Legacy v2 payload (no hash) remains readable.
        let v2 = serde_json::json!({"version": 2, "next_source_block": 77});
        std::fs::write(
            &path,
            format!(
                "{}
",
                v2
            ),
        )
        .expect("write v2");
        assert_eq!(
            load_task_reward_signal_cursor_state(&path).expect("load v2"),
            Some(TaskRewardSignalCursorState {
                next_source_block: SeqNum(77),
                last_indexed_block_hash: None,
            })
        );

        let _ = std::fs::remove_file(path);
    }

    #[test]
    fn safe_latest_source_block_respects_confirmation_depth() {
        assert_eq!(safe_latest_source_block(SeqNum(10), 0), Some(SeqNum(10)));
        assert_eq!(safe_latest_source_block(SeqNum(10), 2), Some(SeqNum(8)));
        assert_eq!(safe_latest_source_block(SeqNum(10), 10), Some(SeqNum(0)));
        assert_eq!(safe_latest_source_block(SeqNum(10), 11), None);
    }

    #[test]
    fn task_reward_signal_cursor_file_rejects_invalid_contents() {
        let path = std::env::temp_dir().join(format!(
            "meritium-task-reward-signal-cursor-{}-invalid",
            std::process::id()
        ));
        std::fs::write(&path, "not-a-number\n").expect("write invalid cursor");

        let err =
            load_task_reward_signal_next_source_block(&path).expect_err("invalid cursor must fail");
        assert!(matches!(
            err,
            TaskRewardSignalCursorError::InvalidCursor { .. }
        ));

        // Backward compatibility: legacy plain cursor still readable.
        std::fs::write(&path, "77\n").expect("write legacy cursor");
        assert_eq!(
            load_task_reward_signal_next_source_block(&path).expect("legacy cursor"),
            Some(SeqNum(77))
        );

        let _ = std::fs::remove_file(path);
    }

    #[test]
    fn noop_oracle_returns_empty() {
        let oracle = NoopAgentRewardOracle;
        let out = oracle.rewards_for_block(SeqNum(1), Epoch(1), Address::ZERO);
        assert!(out.is_empty());
    }

    #[test]
    fn static_oracle_returns_configured_entries() {
        let entries = vec![AgentRewardEntry {
            agent_id: B256::repeat_byte(0xAA),
            poaw_score: 90,
            reward_amount: U256::from(42u64),
        }];
        let oracle = StaticAgentRewardOracle::new(entries.clone());
        let out = oracle.rewards_for_block(SeqNum(1), Epoch(1), Address::ZERO);
        assert_eq!(out, entries);
    }

    #[test]
    fn poaw_oracle_scores_each_pending_entry() {
        let engine = PoAWEngine::new();
        let pending = PendingRewardBatch {
            entries: vec![
                PendingRewardItem {
                    agent_id: B256::repeat_byte(0x01),
                    submission: sample_submission(0x01, 80),
                },
                PendingRewardItem {
                    agent_id: B256::repeat_byte(0x02),
                    submission: sample_submission(0x02, 95),
                },
            ],
        };
        let oracle = PoawAgentRewardOracle::new(engine, pending);

        let rewards = oracle.rewards_for_block(SeqNum(1), Epoch(1), Address::ZERO);
        assert_eq!(rewards.len(), 2);

        // Higher quality score → strictly higher final reward (monotone).
        assert!(rewards[1].reward_amount > rewards[0].reward_amount);

        // poaw_score propagates from submission.quality_score.
        assert_eq!(rewards[0].poaw_score, 80);
        assert_eq!(rewards[1].poaw_score, 95);

        // agent_id propagates from the pending item, not from submission.
        assert_eq!(rewards[0].agent_id, B256::repeat_byte(0x01));
        assert_eq!(rewards[1].agent_id, B256::repeat_byte(0x02));
    }

    #[test]
    fn poaw_oracle_drops_invalid_submissions_silently() {
        // Quality score > 100 is invalid — engine returns Err.
        let engine = PoAWEngine::new();
        let pending = PendingRewardBatch {
            entries: vec![
                PendingRewardItem {
                    agent_id: B256::repeat_byte(0x01),
                    submission: sample_submission(0x01, 80),
                },
                PendingRewardItem {
                    agent_id: B256::repeat_byte(0x02),
                    submission: sample_submission(0x02, 200), // invalid
                },
            ],
        };
        let oracle = PoawAgentRewardOracle::new(engine, pending);
        let rewards = oracle.rewards_for_block(SeqNum(1), Epoch(1), Address::ZERO);

        // Only the valid one survives.
        assert_eq!(rewards.len(), 1);
        assert_eq!(rewards[0].agent_id, B256::repeat_byte(0x01));
    }

    /// End-to-end path integration test (the whole point of M7):
    ///
    ///   PoAW engine --(RewardResult)--> Oracle
    ///                --(AgentRewardEntry)--> M6 SystemTransactionGenerator
    ///                --(signed TxEnvelope)--> block proposal
    #[test]
    fn end_to_end_oracle_feeds_system_transaction_generator() {
        use monad_chain_config::MockChainConfig;
        use monad_system_calls::{SystemTransaction, SystemTransactionGenerator};

        // Arrange: PoAW oracle with two pending submissions.
        let pending = PendingRewardBatch {
            entries: vec![
                PendingRewardItem {
                    agent_id: B256::repeat_byte(0x11),
                    submission: sample_submission(0x11, 70),
                },
                PendingRewardItem {
                    agent_id: B256::repeat_byte(0x22),
                    submission: sample_submission(0x22, 90),
                },
            ],
        };
        let oracle = PoawAgentRewardOracle::new(PoAWEngine::new(), pending);

        // Act: oracle.rewards_for_block → feed into M6 generator.
        let rewards = oracle.rewards_for_block(SeqNum(1), Epoch(1), Address::ZERO);
        assert_eq!(rewards.len(), 2);

        let txs = SystemTransactionGenerator::generate_system_transactions_with_agent_rewards(
            SeqNum(1),
            Epoch(1),
            Epoch(1),
            Address::ZERO,
            /*starting nonce*/ 500,
            &MockChainConfig::DEFAULT,
            rewards.into_iter(),
        );

        // Assert: the tail two transactions are Agent rewards with
        // sequential nonces.
        let agent_txs: Vec<&SystemTransaction> = txs
            .iter()
            .filter(|t| matches!(t, SystemTransaction::AgentRewardTransaction(_)))
            .collect();
        assert_eq!(agent_txs.len(), 2, "expected two Agent reward txs");

        // Every Agent reward tx has a monotonic nonce starting from the
        // supplied base + the count of preceding staking-call txs.
        let nonces: Vec<u64> = agent_txs.iter().map(|t| t.nonce()).collect();
        for pair in nonces.windows(2) {
            assert_eq!(pair[1], pair[0] + 1);
        }

        // Every Agent reward tx is signed by the system sender (asserted
        // inside SystemTransaction::signer).
        for tx in &agent_txs {
            let _ = tx.signer();
        }
    }

    // ------------------------------------------------------------------
    // L4 audit scheduler tests
    // ------------------------------------------------------------------

    #[test]
    fn noop_audit_oracle_returns_empty() {
        let oracle = NoopAgentAuditOracle;
        assert!(oracle
            .audits_for_block(SeqNum(1), Epoch(1), Address::ZERO)
            .is_empty());
    }

    #[test]
    fn audit_boundary_detection() {
        // seq_num 0 is genesis — never a boundary.
        assert!(!VrfAgentAuditScheduler::is_audit_boundary(SeqNum(0), 1024));
        // first block of epoch 1
        assert!(VrfAgentAuditScheduler::is_audit_boundary(
            SeqNum(1024),
            1024
        ));
        // mid-epoch
        assert!(!VrfAgentAuditScheduler::is_audit_boundary(
            SeqNum(1500),
            1024
        ));
        // first block of epoch 2
        assert!(VrfAgentAuditScheduler::is_audit_boundary(
            SeqNum(2048),
            1024
        ));
        // defensive: zero epoch length is never a boundary
        assert!(!VrfAgentAuditScheduler::is_audit_boundary(SeqNum(100), 0));
    }

    #[test]
    fn scheduler_emits_nothing_outside_boundary() {
        let scheduler = VrfAgentAuditScheduler::new(
            make_vrf_engine(0x42),
            AgentAuditConfig::default(),
            make_agent_roster(100),
        );
        // Mid-epoch block: no audits.
        let audits = scheduler.audits_for_block(SeqNum(500), Epoch(1), Address::ZERO);
        assert!(audits.is_empty());
    }

    #[test]
    fn scheduler_emits_audits_at_boundary_approx_target_percent() {
        let scheduler = VrfAgentAuditScheduler::new(
            make_vrf_engine(0x42),
            AgentAuditConfig {
                epoch_length: 1024,
                target_percent: 3,
            },
            make_agent_roster(100),
        );
        let audits = scheduler.audits_for_block(SeqNum(1024), Epoch(1), Address::ZERO);
        // With 100 agents and 3% → ceil(300/100) = 3.
        assert_eq!(audits.len(), 3);
    }

    #[test]
    fn scheduler_emits_at_least_one_audit_when_agents_registered() {
        // 10 agents * 3% = 0.3 — ceil to 1.
        let scheduler = VrfAgentAuditScheduler::new(
            make_vrf_engine(0x42),
            AgentAuditConfig {
                epoch_length: 1024,
                target_percent: 3,
            },
            make_agent_roster(10),
        );
        let audits = scheduler.audits_for_block(SeqNum(1024), Epoch(1), Address::ZERO);
        assert_eq!(audits.len(), 1);
    }

    #[test]
    fn scheduler_emits_empty_with_no_registered_agents() {
        let scheduler = VrfAgentAuditScheduler::new(
            make_vrf_engine(0x42),
            AgentAuditConfig::default(),
            Vec::new(),
        );
        let audits = scheduler.audits_for_block(SeqNum(1024), Epoch(1), Address::ZERO);
        assert!(audits.is_empty());
    }

    #[test]
    fn scheduler_selection_is_deterministic_across_instances() {
        // Critical consensus invariant: two validators running the same
        // VRF secret key + same registered agent list at the same epoch
        // must select the identical audit set.
        let roster = make_agent_roster(50);

        let sched_a = VrfAgentAuditScheduler::new(
            make_vrf_engine(0xAB),
            AgentAuditConfig::default(),
            roster.clone(),
        );
        let sched_b =
            VrfAgentAuditScheduler::new(make_vrf_engine(0xAB), AgentAuditConfig::default(), roster);

        let a = sched_a.audits_for_block(SeqNum(1024), Epoch(1), Address::ZERO);
        let b = sched_b.audits_for_block(SeqNum(1024), Epoch(1), Address::ZERO);
        assert_eq!(a, b);
    }

    #[test]
    fn audit_entries_embed_the_vrf_proof_output() {
        let scheduler = VrfAgentAuditScheduler::new(
            make_vrf_engine(0x42),
            AgentAuditConfig::default(),
            make_agent_roster(100),
        );
        let audits = scheduler.audits_for_block(SeqNum(1024), Epoch(5), Address::ZERO);
        assert!(!audits.is_empty());
        let first_proof = audits[0].vrf_proof;
        // All entries in a single audit round share the same proof.
        for entry in &audits {
            assert_eq!(entry.vrf_proof, first_proof);
            assert_eq!(entry.audit_epoch, 5);
        }
    }

    #[test]
    fn different_epochs_select_different_audit_sets() {
        let scheduler = VrfAgentAuditScheduler::new(
            make_vrf_engine(0x42),
            AgentAuditConfig::default(),
            make_agent_roster(100),
        );
        let e1 = scheduler.audits_for_block(SeqNum(1024), Epoch(1), Address::ZERO);
        let e2 = scheduler.audits_for_block(SeqNum(2048), Epoch(2), Address::ZERO);

        // At least one agent should differ — VRF output depends on epoch
        // input so identical sets would signal a determinism bug.
        let ids_1: std::collections::BTreeSet<_> = e1.iter().map(|e| e.agent_id).collect();
        let ids_2: std::collections::BTreeSet<_> = e2.iter().map(|e| e.agent_id).collect();
        assert_ne!(
            ids_1, ids_2,
            "epoch-keyed VRF must produce different selections per epoch"
        );
    }

    // ------------------------------------------------------------------
    // L4 task-value-table re-export
    // ------------------------------------------------------------------

    #[test]
    fn task_value_table_re_export_matches_mainnet() {
        // The re-export must point at the canonical mainnet table.
        let from_re_export = MeritiumTaskValueTable::default();
        let from_engine_crate = meritium_poaw_engine::TaskValueTable::default();
        assert_eq!(from_re_export, from_engine_crate);
    }

    // ------------------------------------------------------------------
    // L4 task verification oracle
    // ------------------------------------------------------------------

    fn vote(task: u8, agent: u8, verifier: u8, hash: u8) -> VerifierVote {
        VerifierVote {
            task_id: B256::repeat_byte(task),
            agent_id: B256::repeat_byte(agent),
            verifier: B256::repeat_byte(verifier),
            result_hash: B256::repeat_byte(hash),
        }
    }

    #[test]
    fn noop_verification_oracle_returns_empty() {
        let oracle = NoopTaskVerificationOracle;
        assert!(oracle
            .verifications_for_block(SeqNum(1), Epoch(1), Address::ZERO)
            .is_empty());
    }

    #[test]
    fn threshold_oracle_finalises_when_threshold_met() {
        // 3 verifiers vote for the same (task=1, agent=1, hash=0xAA).
        let oracle = ThresholdTaskVerificationOracle::with_votes(
            3,
            vec![
                vote(1, 1, 10, 0xAA),
                vote(1, 1, 11, 0xAA),
                vote(1, 1, 12, 0xAA),
            ],
        );
        let out = oracle.verifications_for_block(SeqNum(1), Epoch(1), Address::ZERO);
        assert_eq!(out.len(), 1);
        assert_eq!(out[0].task_id, B256::repeat_byte(1));
        assert_eq!(out[0].agent_id, B256::repeat_byte(1));
        assert_eq!(out[0].result_hash, B256::repeat_byte(0xAA));
        assert_eq!(out[0].verifier_count, 3);
    }

    #[test]
    fn threshold_oracle_below_threshold_is_dropped() {
        let oracle = ThresholdTaskVerificationOracle::with_votes(
            3,
            vec![vote(1, 1, 10, 0xAA), vote(1, 1, 11, 0xAA)], // only 2
        );
        let out = oracle.verifications_for_block(SeqNum(1), Epoch(1), Address::ZERO);
        assert!(out.is_empty());
    }

    #[test]
    fn threshold_oracle_dedups_same_verifier_voting_twice() {
        // Verifier 10 votes twice — should count as one.
        let oracle = ThresholdTaskVerificationOracle::with_votes(
            3,
            vec![
                vote(1, 1, 10, 0xAA),
                vote(1, 1, 10, 0xAA), // duplicate
                vote(1, 1, 11, 0xAA),
            ],
        );
        let out = oracle.verifications_for_block(SeqNum(1), Epoch(1), Address::ZERO);
        // Only 2 distinct verifiers — below threshold of 3.
        assert!(out.is_empty());
    }

    #[test]
    fn threshold_oracle_skips_ties() {
        // Two distinct hashes each get 3 verifiers — ambiguous, skip.
        let oracle = ThresholdTaskVerificationOracle::with_votes(
            3,
            vec![
                vote(1, 1, 10, 0xAA),
                vote(1, 1, 11, 0xAA),
                vote(1, 1, 12, 0xAA),
                vote(1, 1, 20, 0xBB),
                vote(1, 1, 21, 0xBB),
                vote(1, 1, 22, 0xBB),
            ],
        );
        let out = oracle.verifications_for_block(SeqNum(1), Epoch(1), Address::ZERO);
        assert!(out.is_empty(), "tied hashes must NOT auto-finalise");
    }

    #[test]
    fn threshold_oracle_finalises_each_distinct_pair_independently() {
        let oracle = ThresholdTaskVerificationOracle::with_votes(
            2,
            vec![
                // (task=1, agent=1, hash=0xAA): 2 verifiers
                vote(1, 1, 10, 0xAA),
                vote(1, 1, 11, 0xAA),
                // (task=2, agent=1, hash=0xBB): 2 verifiers
                vote(2, 1, 20, 0xBB),
                vote(2, 1, 21, 0xBB),
                // (task=2, agent=2, hash=0xCC): 1 verifier — below threshold
                vote(2, 2, 30, 0xCC),
            ],
        );
        let out = oracle.verifications_for_block(SeqNum(1), Epoch(1), Address::ZERO);
        assert_eq!(out.len(), 2);
        // Result is sorted by (task_id, agent_id) — BTreeMap iteration order.
        assert_eq!(out[0].task_id, B256::repeat_byte(1));
        assert_eq!(out[1].task_id, B256::repeat_byte(2));
    }

    #[test]
    fn threshold_oracle_is_deterministic() {
        let votes = vec![
            vote(5, 1, 10, 0xAA),
            vote(5, 1, 11, 0xAA),
            vote(5, 1, 12, 0xAA),
            vote(3, 7, 20, 0xBB),
            vote(3, 7, 21, 0xBB),
            vote(3, 7, 22, 0xBB),
        ];
        let oracle_a = ThresholdTaskVerificationOracle::with_votes(3, votes.clone());
        let oracle_b = ThresholdTaskVerificationOracle::with_votes(3, votes);

        let out_a = oracle_a.verifications_for_block(SeqNum(1), Epoch(1), Address::ZERO);
        let out_b = oracle_b.verifications_for_block(SeqNum(1), Epoch(1), Address::ZERO);
        assert_eq!(out_a, out_b);
    }

    /// End-to-end L4 verification path: votes → oracle → M6 generator
    /// (full bundle including verifications) → signed system tx.
    #[test]
    fn end_to_end_verification_oracle_feeds_full_bundle_generator() {
        use monad_chain_config::MockChainConfig;
        use monad_system_calls::{SystemTransaction, SystemTransactionGenerator};

        let oracle = ThresholdTaskVerificationOracle::with_votes(
            2,
            vec![
                vote(1, 1, 10, 0xAA),
                vote(1, 1, 11, 0xAA),
                vote(2, 1, 20, 0xBB),
                vote(2, 1, 21, 0xBB),
            ],
        );
        let verifications = oracle.verifications_for_block(SeqNum(1), Epoch(1), Address::ZERO);
        assert_eq!(verifications.len(), 2);

        let txs = SystemTransactionGenerator::generate_system_transactions_with_meritium_bundle(
            SeqNum(1),
            Epoch(1),
            Epoch(1),
            Address::ZERO,
            300,
            &MockChainConfig::DEFAULT,
            std::iter::empty::<AgentRewardEntry>(),
            std::iter::empty::<AgentAuditEntry>(),
            verifications.into_iter(),
            std::iter::empty(),
        );

        let verification_txs: Vec<&SystemTransaction> = txs
            .iter()
            .filter(|t| matches!(t, SystemTransaction::AgentVerificationTransaction(_)))
            .collect();
        assert_eq!(verification_txs.len(), 2);

        // Sequential nonces.
        let nonces: Vec<u64> = verification_txs.iter().map(|t| t.nonce()).collect();
        for pair in nonces.windows(2) {
            assert_eq!(pair[1], pair[0] + 1);
        }
        // Signed by system sender.
        for tx in &verification_txs {
            let _ = tx.signer();
        }
    }

    /// Full-stack L4 + M6 mega-bundle: rewards + audits + verifications
    /// in a single block proposal.
    #[test]
    fn end_to_end_full_bundle_orders_streams_correctly() {
        use monad_chain_config::MockChainConfig;
        use monad_system_calls::{SystemTransaction, SystemTransactionGenerator};

        // Pre-build inputs.
        let rewards = vec![AgentRewardEntry {
            agent_id: B256::repeat_byte(0xA0),
            poaw_score: 80,
            reward_amount: U256::from(1_000_000_000_000_000_000u128),
        }];

        let audits = {
            let scheduler = VrfAgentAuditScheduler::new(
                make_vrf_engine(0xCC),
                AgentAuditConfig::default(),
                make_agent_roster(100),
            );
            scheduler.audits_for_block(SeqNum(1024), Epoch(7), Address::ZERO)
        };
        assert!(!audits.is_empty());

        let verifications = ThresholdTaskVerificationOracle::with_votes(
            2,
            vec![vote(1, 1, 10, 0xAA), vote(1, 1, 11, 0xAA)],
        )
        .verifications_for_block(SeqNum(1024), Epoch(7), Address::ZERO);
        assert_eq!(verifications.len(), 1);

        let txs = SystemTransactionGenerator::generate_system_transactions_with_meritium_bundle(
            SeqNum(1024),
            Epoch(7),
            Epoch(6),
            Address::ZERO,
            /*starting nonce*/ 0,
            &MockChainConfig::DEFAULT,
            rewards,
            audits.clone(),
            verifications,
            std::iter::empty(),
        );

        // Validate stream ordering: rewards first, audits second,
        // verifications last (after any Monad staking calls).
        let kinds: Vec<&str> = txs
            .iter()
            .map(|t| match t {
                SystemTransaction::StakingContractTransaction(_) => "staking",
                SystemTransaction::AgentRewardTransaction(_) => "reward",
                SystemTransaction::AgentAuditTransaction(_) => "audit",
                SystemTransaction::AgentVerificationTransaction(_) => "verify",
                SystemTransaction::AgentRegistrationTransaction(_) => "register",
            })
            .collect();

        // Find first occurrence of each kind.
        let first_reward = kinds
            .iter()
            .position(|&k| k == "reward")
            .expect("reward present");
        let first_audit = kinds
            .iter()
            .position(|&k| k == "audit")
            .expect("audit present");
        let first_verify = kinds
            .iter()
            .position(|&k| k == "verify")
            .expect("verify present");
        assert!(
            first_reward < first_audit,
            "rewards must come before audits (got kinds={:?})",
            kinds
        );
        assert!(
            first_audit < first_verify,
            "audits must come before verifications (got kinds={:?})",
            kinds
        );
    }

    /// End-to-end L4 path: scheduler → audit oracle → M6 generator API →
    /// signed system transactions.
    #[test]
    fn end_to_end_audit_oracle_feeds_system_transaction_generator() {
        use monad_chain_config::MockChainConfig;
        use monad_system_calls::{SystemTransaction, SystemTransactionGenerator};

        let scheduler = VrfAgentAuditScheduler::new(
            make_vrf_engine(0x9F),
            AgentAuditConfig::default(),
            make_agent_roster(100),
        );
        let audits = scheduler.audits_for_block(SeqNum(1024), Epoch(7), Address::ZERO);
        assert_eq!(audits.len(), 3);

        let txs = SystemTransactionGenerator::generate_system_transactions_with_meritium_extras(
            SeqNum(1024),
            Epoch(7),
            Epoch(6),
            Address::ZERO,
            /*starting nonce*/ 200,
            &MockChainConfig::DEFAULT,
            std::iter::empty::<AgentRewardEntry>(),
            audits.into_iter(),
        );

        let audit_txs: Vec<&SystemTransaction> = txs
            .iter()
            .filter(|t| matches!(t, SystemTransaction::AgentAuditTransaction(_)))
            .collect();
        assert_eq!(audit_txs.len(), 3);

        // Nonces monotonic.
        let nonces: Vec<u64> = audit_txs.iter().map(|t| t.nonce()).collect();
        for pair in nonces.windows(2) {
            assert_eq!(pair[1], pair[0] + 1);
        }

        // Every audit tx is signed by the system sender.
        for tx in &audit_txs {
            let _ = tx.signer();
        }
    }

    #[test]
    fn poaw_oracle_is_deterministic() {
        // Critical invariant: validators must re-derive identical output.
        let pending = PendingRewardBatch {
            entries: (0..3)
                .map(|i| PendingRewardItem {
                    agent_id: B256::repeat_byte(i),
                    submission: sample_submission(i, 50 + i * 10),
                })
                .collect(),
        };

        let oracle_a = PoawAgentRewardOracle::new(PoAWEngine::new(), pending.clone());
        let oracle_b = PoawAgentRewardOracle::new(PoAWEngine::new(), pending);

        let out_a = oracle_a.rewards_for_block(SeqNum(1), Epoch(1), Address::ZERO);
        let out_b = oracle_b.rewards_for_block(SeqNum(1), Epoch(1), Address::ZERO);
        assert_eq!(out_a, out_b);
    }

    #[test]
    fn task_reward_signal_dedupe_removes_duplicate_logs_in_batch() {
        let log = TaskRewardSignalOwnedLog::new(
            vec![
                task_reward_signal_topic0(),
                B256::repeat_byte(0x10),
                B256::repeat_byte(0xA1),
            ],
            task_reward_signal_data(
                U256::from(1_000_000_000_000_000_000u128),
                90,
                10_000,
                10_050,
                B256::repeat_byte(0xB1),
                "ipfs://meritium/dedupe",
            ),
        );
        let (unique, deduped, hash) = dedupe_task_reward_signal_logs(vec![log.clone(), log]);
        assert_eq!(unique.len(), 1);
        assert_eq!(deduped, 1);
        assert_eq!(hash, None);
    }

    #[test]
    fn task_reward_signal_seen_store_dedupes_across_batches() {
        let log = TaskRewardSignalOwnedLog::new(
            vec![
                task_reward_signal_topic0(),
                B256::repeat_byte(0x20),
                B256::repeat_byte(0xA2),
            ],
            task_reward_signal_data(
                U256::from(1_000_000_000_000_000_000u128),
                91,
                11_000,
                11_040,
                B256::repeat_byte(0xB2),
                "ipfs://meritium/dedupe-store",
            ),
        );
        let mut store = InMemoryTaskRewardSignalSeenLogStore::default();
        let (u1, d1, _) =
            dedupe_task_reward_signal_logs_with_store(vec![log.clone()], Some(&mut store));
        assert_eq!(u1.len(), 1);
        assert_eq!(d1, 0);
        let (u2, d2, _) = dedupe_task_reward_signal_logs_with_store(vec![log], Some(&mut store));
        assert_eq!(u2.len(), 0);
        assert_eq!(d2, 1);
    }

    #[test]
    fn file_seen_log_store_v2_persists_and_prunes_by_known_block() {
        let path =
            std::env::temp_dir().join(format!("meritium-seen-log-store-{}-v2", std::process::id()));
        let _ = std::fs::remove_file(&path);

        let log = TaskRewardSignalOwnedLog::new(
            vec![
                task_reward_signal_topic0(),
                B256::repeat_byte(0x30),
                B256::repeat_byte(0xA3),
            ],
            task_reward_signal_data(
                U256::from(1_000_000_000_000_000_000u128),
                92,
                12_000,
                12_030,
                B256::repeat_byte(0xB3),
                "ipfs://meritium/file-store",
            ),
        );
        let key = task_reward_signal_log_dedup_key_for_log(&log);

        {
            let mut store = FileTaskRewardSignalSeenLogStore::open(&path).expect("open store");
            assert!(store
                .insert_if_new_persisted_for_block(key, Some(SeqNum(10)))
                .expect("insert"));
            assert!(!store
                .insert_if_new_persisted_for_block(key, Some(SeqNum(10)))
                .expect("dup"));
            assert_eq!(store.len(), 1);
        }

        {
            let mut store = FileTaskRewardSignalSeenLogStore::open(&path).expect("reopen store");
            assert_eq!(store.len(), 1);
            store
                .prune_before_block_persisted(SeqNum(11))
                .expect("prune");
            assert_eq!(store.len(), 0);
        }

        let contents = std::fs::read_to_string(&path).expect("store contents");
        let parsed: serde_json::Value = serde_json::from_str(contents.trim()).expect("v2 json");
        assert_eq!(parsed.get("version").and_then(|v| v.as_u64()), Some(2));
        assert!(parsed.get("entries").is_some());

        let _ = std::fs::remove_file(&path);
    }

    #[test]
    fn retry_with_backoff_succeeds_on_first_try() {
        let config = RetryConfig::default();
        let result = retry_with_backoff(&config, || Ok::<_, String>(42));
        assert_eq!(result, Ok(42));
    }

    #[test]
    fn retry_with_backoff_retries_then_succeeds() {
        let config = RetryConfig {
            max_retries: 3,
            initial_backoff_ms: 1,
            max_backoff_ms: 10,
            backoff_multiplier: 2.0,
        };
        let attempts = std::cell::Cell::new(0);
        let result = retry_with_backoff(&config, || {
            let n = attempts.get();
            attempts.set(n + 1);
            if n < 2 {
                Err("transient")
            } else {
                Ok(42)
            }
        });
        assert_eq!(result, Ok(42));
        assert_eq!(attempts.get(), 3);
    }

    #[test]
    fn retry_with_backoff_exhausts_retries() {
        let config = RetryConfig {
            max_retries: 2,
            initial_backoff_ms: 1,
            max_backoff_ms: 10,
            backoff_multiplier: 2.0,
        };
        let attempts = std::cell::Cell::new(0);
        let result: Result<i32, &str> = retry_with_backoff(&config, || {
            attempts.set(attempts.get() + 1);
            Err("permanent")
        });
        assert_eq!(result, Err("permanent"));
        assert_eq!(attempts.get(), 3); // 1 initial + 2 retries
    }

    #[test]
    fn metrics_to_prometheus_contains_all_series() {
        let mut m = TaskRewardSignalIndexMetrics::default();
        m.blocks_indexed = 10;
        m.logs_seen = 50;
        m.logs_deduped = 5;
        m.entries_pending = 100;
        m.continuity_errors = 1;
        m.provider_errors = 2;
        m.ingest_errors = 3;
        m.policy_errors = 4;
        m.last_source_block = Some(42);

        let prom = m.to_prometheus();
        assert!(prom.contains("meritium_indexer_blocks_indexed 10"));
        assert!(prom.contains("meritium_indexer_logs_seen 50"));
        assert!(prom.contains("meritium_indexer_logs_deduped 5"));
        assert!(prom.contains("meritium_indexer_entries_pending 100"));
        assert!(prom.contains("meritium_indexer_continuity_errors 1"));
        assert!(prom.contains("meritium_indexer_provider_errors 2"));
        assert!(prom.contains("meritium_indexer_ingest_errors 3"));
        assert!(prom.contains("meritium_indexer_policy_errors 4"));
        assert!(prom.contains("meritium_indexer_last_source_block 42"));
        assert!(prom.contains("# TYPE meritium_indexer_blocks_indexed counter"));
        assert!(prom.contains("# TYPE meritium_indexer_entries_pending gauge"));
    }

    #[test]
    fn metrics_to_otlp_json_valid_structure() {
        let mut m = TaskRewardSignalIndexMetrics::default();
        m.blocks_indexed = 10;
        m.last_source_block = Some(42);

        let json = m.to_otlp_json();
        assert!(json.get("resourceMetrics").is_some());
        let metrics = &json["resourceMetrics"][0]["scopeMetrics"][0]["metrics"];
        assert!(metrics.as_array().unwrap().len() >= 8); // 8 gauges + optional last_source_block

        // Check service.name attribute
        let attrs = &json["resourceMetrics"][0]["resource"]["attributes"];
        assert_eq!(attrs[0]["key"], "service.name");
        assert_eq!(attrs[0]["value"]["stringValue"], "meritium-indexer");
    }

    #[test]
    fn file_seen_log_store_v2_prunes_at_or_after_block_for_reorg() {
        let path = std::env::temp_dir().join(format!(
            "meritium-seen-log-store-{}-reorg",
            std::process::id()
        ));
        let _ = std::fs::remove_file(&path);
        let mut store = FileTaskRewardSignalSeenLogStore::open(&path).expect("open store");
        let k1 = TaskRewardSignalLogDedupKey::Metadata {
            block_hash: B256::repeat_byte(1),
            tx_hash: B256::repeat_byte(2),
            log_index: 1,
        };
        let k2 = TaskRewardSignalLogDedupKey::Metadata {
            block_hash: B256::repeat_byte(3),
            tx_hash: B256::repeat_byte(4),
            log_index: 2,
        };
        let k3 = TaskRewardSignalLogDedupKey::Metadata {
            block_hash: B256::repeat_byte(5),
            tx_hash: B256::repeat_byte(6),
            log_index: 3,
        };
        assert!(store
            .insert_if_new_persisted_for_block(k1, Some(SeqNum(10)))
            .expect("k1"));
        assert!(store
            .insert_if_new_persisted_for_block(k2, Some(SeqNum(11)))
            .expect("k2"));
        assert!(store
            .insert_if_new_persisted_for_block(k3, Some(SeqNum(12)))
            .expect("k3"));
        store
            .prune_at_or_after_block_persisted(SeqNum(11))
            .expect("reorg prune");
        assert_eq!(store.len(), 1);
        let _ = std::fs::remove_file(&path);
    }

    #[test]
    fn task_reward_signal_indexer_with_store_skips_duplicates_across_ticks() {
        let source = SharedPendingRewardBatch::default();
        let provider = MultiBlockTaskRewardSignalLogProvider {
            logs: BTreeMap::from([(
                10,
                vec![TaskRewardSignalOwnedLog::new(
                    vec![
                        task_reward_signal_topic0(),
                        B256::repeat_byte(0x40),
                        B256::repeat_byte(0xA4),
                    ],
                    task_reward_signal_data(
                        U256::from(1_000_000_000_000_000_000u128),
                        93,
                        13_000,
                        13_020,
                        B256::repeat_byte(0xB4),
                        "ipfs://meritium/store-tick",
                    ),
                )],
            )]),
        };
        let policy = TaskRewardSignalIndexPolicy {
            reward_delay_blocks: 2,
            prune_depth_blocks: 5,
            confirmation_depth_blocks: 0,
            context: TaskRewardSignalContext {
                expected_time_secs: 100,
                ..TaskRewardSignalContext::default()
            },
        };
        let mut store = InMemoryTaskRewardSignalSeenLogStore::default();

        let mut indexer =
            TaskRewardSignalIndexer::new(provider.clone(), source.clone(), policy, SeqNum(10));
        let reports = indexer
            .tick_to_latest_source_block_with_store(SeqNum(10), Some(&mut store))
            .expect("first tick");
        assert_eq!(reports.len(), 1);
        assert_eq!(reports[0].pending_count, 1);
        assert_eq!(reports[0].deduped_count, 0);

        // Simulate restart/replay of same source block with fresh indexer but durable store.
        let mut indexer2 =
            TaskRewardSignalIndexer::new(provider, source.clone(), policy, SeqNum(10));
        let reports2 = indexer2
            .tick_to_latest_source_block_with_store(SeqNum(10), Some(&mut store))
            .expect("second tick");
        assert_eq!(reports2.len(), 1);
        assert_eq!(reports2[0].pending_count, 0);
        assert_eq!(reports2[0].deduped_count, 1);
    }

    #[test]
    fn task_reward_signal_indexer_rewind_clears_continuity_hash() {
        let source = SharedPendingRewardBatch::default();
        let provider = MultiBlockTaskRewardSignalLogProvider {
            logs: BTreeMap::new(),
        };
        let policy = TaskRewardSignalIndexPolicy::default();
        let mut indexer = TaskRewardSignalIndexer::new(provider, source, policy, SeqNum(10));
        indexer.restore_cursor_state(TaskRewardSignalCursorState::new(
            SeqNum(12),
            Some(B256::repeat_byte(0xAB)),
        ));
        assert_eq!(
            indexer.last_indexed_block_hash(),
            Some(B256::repeat_byte(0xAB))
        );
        indexer.rewind_to(SeqNum(9));
        assert_eq!(indexer.next_source_block(), SeqNum(9));
        assert_eq!(indexer.last_indexed_block_hash(), None);
        let st = TaskRewardSignalCursorState::rewound_to(SeqNum(8));
        assert_eq!(st.next_source_block, SeqNum(8));
        assert_eq!(st.last_indexed_block_hash, None);
    }

    #[test]
    fn task_reward_signal_policy_safe_head_with_store_uses_policy_depth() {
        let source = SharedPendingRewardBatch::default();
        let provider = MultiBlockTaskRewardSignalLogProvider {
            logs: BTreeMap::new(),
        };
        let mut policy = TaskRewardSignalIndexPolicy::default();
        policy.confirmation_depth_blocks = 3;
        let mut indexer = TaskRewardSignalIndexer::new(provider, source, policy, SeqNum(10));
        let mut store = InMemoryTaskRewardSignalSeenLogStore::default();
        let reports = indexer
            .tick_to_policy_safe_head_with_store(SeqNum(12), Some(&mut store))
            .expect("not deep enough");
        assert!(reports.is_empty());
        assert_eq!(indexer.next_source_block(), SeqNum(10));
    }

    #[test]
    fn shared_pending_reward_batch_reorg_helpers_remove_future_blocks() {
        let batch = SharedPendingRewardBatch::default();
        let p = PendingRewardBatch { entries: vec![] };
        batch.set_for_block(SeqNum(10), p.clone());
        batch.set_for_block(SeqNum(11), p.clone());
        batch.set_for_block(SeqNum(12), p.clone());
        batch.prune_at_or_after(SeqNum(11));
        assert!(batch.snapshot_for_block(SeqNum(10)).entries.is_empty());
        assert!(batch.snapshot_for_block(SeqNum(11)).entries.is_empty());
        assert!(batch.snapshot_for_block(SeqNum(12)).entries.is_empty());
        batch.set_for_block(SeqNum(13), p);
        let removed = batch.remove_block(SeqNum(13));
        assert!(removed.is_some());
        assert!(batch.remove_block(SeqNum(13)).is_none());
    }

    #[test]
    fn task_reward_signal_index_metrics_accumulates_reports_and_errors() {
        let mut m = TaskRewardSignalIndexMetrics::default();
        m.observe_report(&TaskRewardSignalIndexReport {
            source_block: SeqNum(5),
            reward_block: SeqNum(10),
            log_count: 3,
            deduped_count: 1,
            pending_count: 2,
            pruned_before: None,
            source_block_hash: None,
        });
        assert_eq!(m.blocks_indexed, 1);
        assert_eq!(m.logs_seen, 3);
        assert_eq!(m.logs_deduped, 1);
        assert_eq!(m.entries_pending, 2);
        assert_eq!(m.last_source_block, Some(5));
        assert_eq!(m.last_reward_block, Some(10));
        let err: TaskRewardSignalIndexError<std::io::Error> =
            TaskRewardSignalIndexError::Continuity(
                TaskRewardSignalContinuityError::MissingSourceBlockHash,
            );
        m.observe_error(&err);
        assert_eq!(m.continuity_errors, 1);
    }

    #[test]
    fn task_reward_signal_checked_with_store_detects_hash_mismatch_and_dedupes() {
        let source = SharedPendingRewardBatch::default();
        let log = TaskRewardSignalOwnedLog::new(
            vec![
                task_reward_signal_topic0(),
                B256::repeat_byte(0x50),
                B256::repeat_byte(0xA5),
            ],
            task_reward_signal_data(
                U256::from(1_000_000_000_000_000_000u128),
                90,
                20_000,
                20_030,
                B256::repeat_byte(0xB5),
                "ipfs://meritium/checked-store",
            ),
        )
        .with_block_hash(B256::repeat_byte(0xCC));
        let provider = MultiBlockTaskRewardSignalLogProvider {
            logs: BTreeMap::from([(20, vec![log])]),
        };
        let mut store = InMemoryTaskRewardSignalSeenLogStore::default();
        let request = TaskRewardSignalIndexRequest {
            source_block: SeqNum(20),
            reward_block: SeqNum(22),
            prune_before: None,
            context: TaskRewardSignalContext {
                expected_time_secs: 100,
                ..TaskRewardSignalContext::default()
            },
        };
        let err = index_task_reward_signal_logs_for_block_checked_with_store(
            &provider,
            &source,
            request,
            Some(B256::repeat_byte(0xDD)),
            Some(&mut store),
        )
        .expect_err("hash mismatch should fail");
        match err {
            TaskRewardSignalIndexError::Continuity(
                TaskRewardSignalContinuityError::SourceBlockHashMismatch { expected, observed },
            ) => {
                assert_eq!(expected, B256::repeat_byte(0xDD));
                assert_eq!(observed, B256::repeat_byte(0xCC));
            }
            other => panic!("unexpected error: {other:?}"),
        }

        let ok = index_task_reward_signal_logs_for_block_checked_with_store(
            &provider,
            &source,
            request,
            Some(B256::repeat_byte(0xCC)),
            Some(&mut store),
        )
        .expect("matching hash should pass");
        assert_eq!(ok.pending_count, 1);
        assert_eq!(ok.deduped_count, 0);
    }

    #[test]
    fn task_reward_signal_indexer_checked_store_tick_validates_expected_hash() {
        let source = SharedPendingRewardBatch::default();
        let log = TaskRewardSignalOwnedLog::new(
            vec![
                task_reward_signal_topic0(),
                B256::repeat_byte(0x60),
                B256::repeat_byte(0xA6),
            ],
            task_reward_signal_data(
                U256::from(1_000_000_000_000_000_000u128),
                88,
                30_000,
                30_020,
                B256::repeat_byte(0xB6),
                "ipfs://meritium/checked-tick",
            ),
        )
        .with_block_hash(B256::repeat_byte(0xEE));
        let provider = MultiBlockTaskRewardSignalLogProvider {
            logs: BTreeMap::from([(30, vec![log])]),
        };
        let mut policy = TaskRewardSignalIndexPolicy::default();
        policy.confirmation_depth_blocks = 0;
        let mut indexer = TaskRewardSignalIndexer::new(provider, source, policy, SeqNum(30));
        let mut store = InMemoryTaskRewardSignalSeenLogStore::default();
        let err = indexer
            .tick_to_latest_source_block_with_store_checked(
                SeqNum(30),
                |_b| Some(B256::repeat_byte(0xFF)),
                Some(&mut store),
            )
            .expect_err("expected mismatch");
        match err {
            TaskRewardSignalIndexError::Continuity(
                TaskRewardSignalContinuityError::SourceBlockHashMismatch { .. },
            ) => {}
            other => panic!("unexpected error: {other:?}"),
        }
        // Cursor should not advance on error
        assert_eq!(indexer.next_source_block(), SeqNum(30));
    }

    #[test]
    fn task_reward_signal_store_failure_does_not_mark_valid_logs_seen() {
        let source = SharedPendingRewardBatch::default();
        let valid = sample_ordered_log(0xA6, 0x16, 0, 0);
        let malformed = TaskRewardSignalOwnedLog::new(vec![task_reward_signal_topic0()], vec![])
            .with_transaction_index(1)
            .with_log_index(0);
        let provider = MultiBlockTaskRewardSignalLogProvider {
            logs: BTreeMap::from([(80, vec![valid.clone(), malformed])]),
        };
        let policy = TaskRewardSignalIndexPolicy::default();
        let request = policy
            .request_for_source_block(SeqNum(80))
            .expect("valid policy");
        let path = std::env::temp_dir().join(format!(
            "meritium-seen-log-atomicity-{}",
            std::process::id()
        ));
        let _ = std::fs::remove_file(&path);

        {
            let mut store = FileTaskRewardSignalSeenLogStore::open(&path).expect("open store");
            let err = index_task_reward_signal_logs_for_block_with_store(
                &provider,
                &source,
                request,
                Some(&mut store),
            )
            .expect_err("malformed log must fail the block");
            assert!(matches!(
                err,
                TaskRewardSignalIndexError::Ingest(TaskRewardSignalIngestError::Log(_))
            ));
            assert!(source.snapshot_for_block(SeqNum(81)).entries.is_empty());
        }

        {
            let mut store = FileTaskRewardSignalSeenLogStore::open(&path).expect("reopen store");
            assert_eq!(store.len(), 0, "failed block must not persist seen keys");
            let corrected_provider = MultiBlockTaskRewardSignalLogProvider {
                logs: BTreeMap::from([(80, vec![valid])]),
            };
            let report = index_task_reward_signal_logs_for_block_with_store(
                &corrected_provider,
                &source,
                request,
                Some(&mut store),
            )
            .expect("corrected retry");
            assert_eq!(report.pending_count, 1);
            assert_eq!(report.deduped_count, 0);
            assert_eq!(source.snapshot_for_block(SeqNum(81)).entries.len(), 1);
        }

        let _ = std::fs::remove_file(&path);
    }

    #[test]
    fn task_reward_signal_indexer_partial_failure_keeps_cursor_hash_consistent() {
        let source = SharedPendingRewardBatch::default();
        let first = sample_ordered_log(0xA7, 0x17, 0, 0).with_block_hash(B256::repeat_byte(0x90));
        let second = sample_ordered_log(0xA8, 0x18, 0, 0).with_block_hash(B256::repeat_byte(0x91));
        let provider = FailAtBlockTaskRewardSignalLogProvider {
            fail_at: SeqNum(91),
            logs: BTreeMap::from([(90, vec![first]), (91, vec![second.clone()])]),
        };
        let policy = TaskRewardSignalIndexPolicy::default();
        let mut indexer =
            TaskRewardSignalIndexer::new(provider, source.clone(), policy, SeqNum(90));

        let err = indexer
            .tick_to_latest_source_block(SeqNum(91))
            .expect_err("second block must fail");
        assert!(matches!(
            err,
            TaskRewardSignalIndexError::Provider("transient rpc failure")
        ));
        assert_eq!(indexer.next_source_block(), SeqNum(91));
        assert_eq!(
            indexer.last_indexed_block_hash(),
            Some(B256::repeat_byte(0x90))
        );
        assert_eq!(source.snapshot_for_block(SeqNum(91)).entries.len(), 1);
        assert!(source.snapshot_for_block(SeqNum(92)).entries.is_empty());

        let recovered_provider = MultiBlockTaskRewardSignalLogProvider {
            logs: BTreeMap::from([(91, vec![second])]),
        };
        let mut recovered = TaskRewardSignalIndexer::new(
            recovered_provider,
            source.clone(),
            policy,
            indexer.next_source_block(),
        );
        recovered.restore_cursor_state(indexer.cursor_state());
        let reports = recovered
            .tick_to_latest_source_block(SeqNum(91))
            .expect("resume at failed block");
        assert_eq!(reports.len(), 1);
        assert_eq!(reports[0].pending_count, 1);
        assert_eq!(recovered.next_source_block(), SeqNum(92));
        assert_eq!(
            recovered.last_indexed_block_hash(),
            Some(B256::repeat_byte(0x91))
        );
        assert_eq!(source.snapshot_for_block(SeqNum(92)).entries.len(), 1);
    }

    #[test]
    fn task_reward_signal_indexer_t6_provider_failure_does_not_advance_cursor() {
        let source = SharedPendingRewardBatch::default();
        let policy = TaskRewardSignalIndexPolicy::default();
        let mut indexer = TaskRewardSignalIndexer::new(
            FailingTaskRewardSignalLogProvider,
            source.clone(),
            policy,
            SeqNum(50),
        );
        let mut metrics = TaskRewardSignalIndexMetrics::default();

        let result = indexer.tick_to_latest_source_block(SeqNum(50));
        metrics.observe_result(&result);
        assert!(matches!(
            result,
            Err(TaskRewardSignalIndexError::Provider(
                "transient rpc failure"
            ))
        ));
        assert_eq!(indexer.next_source_block(), SeqNum(50));
        assert!(source.snapshot_for_block(SeqNum(51)).entries.is_empty());
        assert_eq!(metrics.provider_errors, 1);
        assert_eq!(metrics.blocks_indexed, 0);
    }

    #[test]
    fn task_reward_signal_indexer_t7_malformed_log_is_atomic_and_counted() {
        let source = SharedPendingRewardBatch::default();
        let provider = MultiBlockTaskRewardSignalLogProvider {
            logs: BTreeMap::from([(
                60,
                vec![TaskRewardSignalOwnedLog::new(
                    vec![task_reward_signal_topic0()],
                    vec![],
                )],
            )]),
        };
        let policy = TaskRewardSignalIndexPolicy::default();
        let mut indexer =
            TaskRewardSignalIndexer::new(provider, source.clone(), policy, SeqNum(60));
        let mut metrics = TaskRewardSignalIndexMetrics::default();

        let result = indexer.tick_to_latest_source_block(SeqNum(60));
        metrics.observe_result(&result);
        assert!(matches!(
            result,
            Err(TaskRewardSignalIndexError::Ingest(
                TaskRewardSignalIngestError::Log(TaskRewardSignalLogError::InvalidTopicCount {
                    expected: 3,
                    actual: 1,
                })
            ))
        ));
        assert_eq!(indexer.next_source_block(), SeqNum(60));
        assert!(source.snapshot_for_block(SeqNum(61)).entries.is_empty());
        assert_eq!(metrics.ingest_errors, 1);
        assert_eq!(metrics.blocks_indexed, 0);
    }

    #[test]
    fn task_reward_signal_indexer_t8_normalizes_out_of_order_logs() {
        let policy = TaskRewardSignalIndexPolicy::default();
        let request = policy
            .request_for_source_block(SeqNum(70))
            .expect("valid policy");

        let evaluate = |logs: Vec<TaskRewardSignalOwnedLog>| {
            let source = SharedPendingRewardBatch::default();
            let provider = MultiBlockTaskRewardSignalLogProvider {
                logs: BTreeMap::from([(70, logs)]),
            };
            let report = index_task_reward_signal_logs_for_block(&provider, &source, request)
                .expect("valid logs");
            let entries = source.snapshot_for_block(SeqNum(71)).entries;
            (report, entries)
        };

        let ordered = vec![
            sample_ordered_log(0xA0, 0x10, 0, 0),
            sample_ordered_log(0xA1, 0x11, 1, 0),
            sample_ordered_log(0xA2, 0x12, 2, 0),
        ];
        let shuffled = vec![
            sample_ordered_log(0xA2, 0x12, 2, 0),
            sample_ordered_log(0xA0, 0x10, 0, 0),
            sample_ordered_log(0xA1, 0x11, 1, 0),
        ];

        let (ordered_report, ordered_entries) = evaluate(ordered);
        let (shuffled_report, shuffled_entries) = evaluate(shuffled);
        assert_eq!(ordered_report.pending_count, 3);
        assert_eq!(shuffled_report.pending_count, 3);
        assert_eq!(
            ordered_entries
                .iter()
                .map(|entry| entry.agent_id)
                .collect::<Vec<_>>(),
            vec![
                B256::repeat_byte(0xA0),
                B256::repeat_byte(0xA1),
                B256::repeat_byte(0xA2),
            ]
        );
        assert_eq!(
            ordered_entries
                .iter()
                .map(|entry| entry.agent_id)
                .collect::<Vec<_>>(),
            shuffled_entries
                .iter()
                .map(|entry| entry.agent_id)
                .collect::<Vec<_>>()
        );
    }
}
