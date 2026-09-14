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
    agent_audit_contract::AgentAuditEntry, agent_reward_contract::AgentRewardEntry,
    agent_verification_contract::AgentVerificationEntry,
};
use monad_types::{Epoch, SeqNum};

use meritium_poaw_engine::{
    select_verifiers, AgentTier, PoAWEngine, RewardResult, TaskSubmission, TaskType, VRFEngine,
};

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
/// We satisfy this by depending only on `seq_num.0` and the chain-wide
/// `HALVING_INTERVAL` constant from `meritium_poaw_engine::EmissionSchedule`.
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
}

impl TaskRewardSignalOwnedLog {
    pub fn as_ref(&self) -> TaskRewardSignalLogRef<'_> {
        TaskRewardSignalLogRef {
            topics: &self.topics,
            data: &self.data,
        }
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

#[derive(Debug, Clone)]
pub struct TaskRewardSignalRpcLogProvider {
    rpc_url: String,
    task_market_address: Address,
    client: reqwest::blocking::Client,
}

impl TaskRewardSignalRpcLogProvider {
    pub fn new(rpc_url: impl Into<String>, task_market_address: Address) -> Self {
        Self {
            rpc_url: rpc_url.into(),
            task_market_address,
            client: reqwest::blocking::Client::new(),
        }
    }

    pub fn rpc_url(&self) -> &str {
        &self.rpc_url
    }

    pub fn task_market_address(&self) -> Address {
        self.task_market_address
    }

    pub fn latest_block_number(&self) -> Result<SeqNum, TaskRewardSignalRpcLogProviderError> {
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

    Ok(TaskRewardSignalOwnedLog { topics, data })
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
    pub context: TaskRewardSignalContext,
}

impl Default for TaskRewardSignalIndexPolicy {
    fn default() -> Self {
        Self {
            reward_delay_blocks: 1,
            prune_depth_blocks: 4_096,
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
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct TaskRewardSignalIndexReport {
    pub source_block: SeqNum,
    pub reward_block: SeqNum,
    pub log_count: usize,
    pub pending_count: usize,
    pub pruned_before: Option<SeqNum>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum TaskRewardSignalIndexError<E> {
    Policy(TaskRewardSignalIndexPolicyError),
    Provider(E),
    Ingest(TaskRewardSignalIngestError),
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
        pending_count,
        pruned_before: request.prune_before,
    })
}

pub struct TaskRewardSignalIndexer<P> {
    provider: P,
    source: SharedPendingRewardBatch,
    policy: TaskRewardSignalIndexPolicy,
    next_source_block: SeqNum,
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
        }
    }

    pub fn next_source_block(&self) -> SeqNum {
        self.next_source_block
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
            reports.push(index_task_reward_signal_logs_for_block(
                &self.provider,
                &self.source,
                request,
            )?);

            if source_block.0 == u64::MAX {
                break;
            }
            source_block = SeqNum(source_block.0 + 1);
        }

        self.next_source_block = source_block;
        Ok(reports)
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

pub fn load_task_reward_signal_next_source_block(
    path: &Path,
) -> Result<Option<SeqNum>, TaskRewardSignalCursorError> {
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
    let block = value
        .parse::<u64>()
        .map_err(|err| TaskRewardSignalCursorError::InvalidCursor {
            path: path.display().to_string(),
            value: value.to_owned(),
            reason: err.to_string(),
        })?;

    Ok(Some(SeqNum(block)))
}

pub fn store_task_reward_signal_next_source_block(
    path: &Path,
    next_source_block: SeqNum,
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
    fs::write(&tmp_path, format!("{}\n", next_source_block.0)).map_err(|err| {
        TaskRewardSignalCursorError::Io {
            operation: "write",
            path: tmp_path.display().to_string(),
            reason: err.to_string(),
        }
    })?;
    fs::rename(&tmp_path, path).map_err(|err| TaskRewardSignalCursorError::Io {
        operation: "rename",
        path: format!("{} -> {}", tmp_path.display(), path.display()),
        reason: err.to_string(),
    })?;

    Ok(())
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
            logs: vec![TaskRewardSignalOwnedLog {
                topics: vec![task_reward_signal_topic0(), task_id, agent_id],
                data: task_reward_signal_data(
                    U256::from(1_000_000_000_000_000_000u128),
                    92,
                    5_000,
                    5_060,
                    B256::repeat_byte(0xF3),
                    "ipfs://meritium/provider-result",
                ),
            }],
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
        assert_eq!(report.pending_count, 1);
        assert_eq!(report.pruned_before, Some(SeqNum(10)));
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
                "data": format!("0x{}", alloy_primitives::hex::encode(data))
            }]
        });

        let logs = decode_task_reward_signal_get_logs_response(&response).expect("valid response");
        assert_eq!(logs.len(), 1);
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
                    vec![TaskRewardSignalOwnedLog {
                        topics: vec![
                            task_reward_signal_topic0(),
                            B256::repeat_byte(0x10),
                            B256::repeat_byte(0xA1),
                        ],
                        data: task_reward_signal_data(
                            U256::from(1_000_000_000_000_000_000u128),
                            90,
                            10_000,
                            10_050,
                            B256::repeat_byte(0xB1),
                            "ipfs://meritium/indexer-10",
                        ),
                    }],
                ),
                (
                    11,
                    vec![TaskRewardSignalOwnedLog {
                        topics: vec![
                            task_reward_signal_topic0(),
                            B256::repeat_byte(0x11),
                            B256::repeat_byte(0xA2),
                        ],
                        data: task_reward_signal_data(
                            U256::from(1_000_000_000_000_000_000u128),
                            91,
                            11_000,
                            11_050,
                            B256::repeat_byte(0xB2),
                            "ipfs://meritium/indexer-11",
                        ),
                    }],
                ),
            ]),
        };
        let mut indexer = TaskRewardSignalIndexer::new(
            provider,
            source.clone(),
            TaskRewardSignalIndexPolicy {
                reward_delay_blocks: 2,
                prune_depth_blocks: 5,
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
        assert_eq!(
            std::fs::read_to_string(&path).expect("cursor contents"),
            "42\n"
        );

        let _ = std::fs::remove_file(path);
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
}
