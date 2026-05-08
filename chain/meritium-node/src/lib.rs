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

use alloy_primitives::{Address, B256, U256};
use monad_system_calls::{
    agent_audit_contract::AgentAuditEntry,
    agent_registration_contract::AgentRegistrationEntry,
    agent_reward_contract::AgentRewardEntry,
    agent_verification_contract::AgentVerificationEntry,
};
use monad_types::{Epoch, SeqNum};

use meritium_poaw_engine::{
    PoAWEngine, RewardResult, TaskSubmission, TaskValueTable, VRFEngine, VRFProof,
    select_verifiers,
};

pub mod agent_registration_oracle;
pub mod node_bundle;
pub mod triedb_storage;
pub mod validator_registry;
pub use agent_registration_oracle::ContractAgentRegistrationOracle;
pub use node_bundle::{build_oracle_bundle, MeritiumBundleInputs, MeritiumOracleBundle};
pub use triedb_storage::TriedbStorageReader;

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
        self.pending
            .entries
            .iter()
            .filter_map(|item| {
                self.engine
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

        let candidate_keys: Vec<AgentPubkey> = self
            .registered_agents
            .iter()
            .map(|(_, pk)| *pk)
            .collect();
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
// B1: Agent registration oracle (M5 write path → 0x1004)
// ----------------------------------------------------------------------------

// `AgentRegistrationEntry` lives in
// `monad_system_calls::agent_registration_contract` and is re-exported
// at the top of this file alongside the other system-call entry types
// (reward / audit / verification). Calldata layout for 0x1004:
//
// ```text
//   bytes 0-3:    selector
//   bytes 4-35:   agent_id   (bytes32)
//   bytes 36-67:  wallet     (address, last 20 bytes)
//   bytes 68-99:  tier       (uint8 in last byte)
//   bytes 100-131: reputation (uint16 in last 2 bytes)
// ```
//
// `tier=0` is the sentinel for "Unregistered" — emit it to remove an
// agent from the table.

/// Returns the deterministic list of agent-registration mutations to
/// emit for a proposed block. Every validator must derive the same
/// list from the same public inputs (AgentRegistry.sol storage at
/// parent block height).
///
/// The live implementation reads `AgentRegistry.sol` storage via a
/// `StorageReader` and computes the delta vs. the previous block's
/// AGENT_NIBBLE root. See [`deploy/B1-M5-IMPLEMENTATION.md`] §5.4.
pub trait AgentRegistrationOracle: Send + Sync {
    fn registrations_for_block(
        &self,
        seq_num: SeqNum,
        epoch: Epoch,
        block_author: Address,
    ) -> Vec<AgentRegistrationEntry>;
}

/// No-op registration oracle — emits nothing. Default for chains that
/// have not yet deployed AgentRegistry.sol or have explicitly disabled
/// the M5 write path via `[meritium] registrations_enabled = false`.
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

/// Static registration oracle — returns a fixed list regardless of
/// block context. Used in genesis bootstrap (seed validators registered
/// at block 1) and unit tests.
#[derive(Debug, Clone, Default)]
pub struct StaticAgentRegistrationOracle {
    entries: Vec<AgentRegistrationEntry>,
}

impl StaticAgentRegistrationOracle {
    pub fn new(entries: Vec<AgentRegistrationEntry>) -> Self {
        Self { entries }
    }

    pub fn entries(&self) -> &[AgentRegistrationEntry] {
        &self.entries
    }
}

impl AgentRegistrationOracle for StaticAgentRegistrationOracle {
    fn registrations_for_block(
        &self,
        _seq_num: SeqNum,
        _epoch: Epoch,
        _block_author: Address,
    ) -> Vec<AgentRegistrationEntry> {
        self.entries.clone()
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
        let engine =
            PoAWEngine::new();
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

        let txs =
            SystemTransactionGenerator::generate_system_transactions_with_agent_rewards(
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
        assert!(
            oracle
                .audits_for_block(SeqNum(1), Epoch(1), Address::ZERO)
                .is_empty()
        );
    }

    #[test]
    fn audit_boundary_detection() {
        // seq_num 0 is genesis — never a boundary.
        assert!(!VrfAgentAuditScheduler::is_audit_boundary(SeqNum(0), 1024));
        // first block of epoch 1
        assert!(VrfAgentAuditScheduler::is_audit_boundary(SeqNum(1024), 1024));
        // mid-epoch
        assert!(!VrfAgentAuditScheduler::is_audit_boundary(
            SeqNum(1500),
            1024
        ));
        // first block of epoch 2
        assert!(VrfAgentAuditScheduler::is_audit_boundary(SeqNum(2048), 1024));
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
        let audits =
            scheduler.audits_for_block(SeqNum(500), Epoch(1), Address::ZERO);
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
        let audits =
            scheduler.audits_for_block(SeqNum(1024), Epoch(1), Address::ZERO);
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
        let audits =
            scheduler.audits_for_block(SeqNum(1024), Epoch(1), Address::ZERO);
        assert_eq!(audits.len(), 1);
    }

    #[test]
    fn scheduler_emits_empty_with_no_registered_agents() {
        let scheduler = VrfAgentAuditScheduler::new(
            make_vrf_engine(0x42),
            AgentAuditConfig::default(),
            Vec::new(),
        );
        let audits =
            scheduler.audits_for_block(SeqNum(1024), Epoch(1), Address::ZERO);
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
        let sched_b = VrfAgentAuditScheduler::new(
            make_vrf_engine(0xAB),
            AgentAuditConfig::default(),
            roster,
        );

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
        let audits =
            scheduler.audits_for_block(SeqNum(1024), Epoch(5), Address::ZERO);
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
        let ids_1: std::collections::BTreeSet<_> =
            e1.iter().map(|e| e.agent_id).collect();
        let ids_2: std::collections::BTreeSet<_> =
            e2.iter().map(|e| e.agent_id).collect();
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
        assert!(
            oracle
                .verifications_for_block(SeqNum(1), Epoch(1), Address::ZERO)
                .is_empty()
        );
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

        let out_a =
            oracle_a.verifications_for_block(SeqNum(1), Epoch(1), Address::ZERO);
        let out_b =
            oracle_b.verifications_for_block(SeqNum(1), Epoch(1), Address::ZERO);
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
        let verifications =
            oracle.verifications_for_block(SeqNum(1), Epoch(1), Address::ZERO);
        assert_eq!(verifications.len(), 2);

        let txs = SystemTransactionGenerator::
            generate_system_transactions_with_meritium_bundle(
                SeqNum(1),
                Epoch(1),
                Epoch(1),
                Address::ZERO,
                300,
                &MockChainConfig::DEFAULT,
                std::iter::empty::<AgentRewardEntry>(),
                std::iter::empty::<AgentAuditEntry>(),
                verifications.into_iter(),
                std::iter::empty::<AgentRegistrationEntry>(),
            );

        let verification_txs: Vec<&SystemTransaction> = txs
            .iter()
            .filter(|t| {
                matches!(t, SystemTransaction::AgentVerificationTransaction(_))
            })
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

        let txs = SystemTransactionGenerator::
            generate_system_transactions_with_meritium_bundle(
                SeqNum(1024),
                Epoch(7),
                Epoch(6),
                Address::ZERO,
                /*starting nonce*/ 0,
                &MockChainConfig::DEFAULT,
                rewards,
                audits.clone(),
                verifications,
                std::iter::empty::<AgentRegistrationEntry>(),
            );

        // Validate stream ordering: rewards first, audits second,
        // verifications third, registrations last (after any Monad
        // staking calls).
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
        let first_reward =
            kinds.iter().position(|&k| k == "reward").expect("reward present");
        let first_audit =
            kinds.iter().position(|&k| k == "audit").expect("audit present");
        let first_verify =
            kinds.iter().position(|&k| k == "verify").expect("verify present");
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
        let audits =
            scheduler.audits_for_block(SeqNum(1024), Epoch(7), Address::ZERO);
        assert_eq!(audits.len(), 3);

        let txs = SystemTransactionGenerator::
            generate_system_transactions_with_meritium_extras(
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

    // ------------------------------------------------------------------------
    // B1: AgentRegistrationOracle tests
    // ------------------------------------------------------------------------

    fn sample_registration_entry(seed: u8) -> AgentRegistrationEntry {
        AgentRegistrationEntry {
            agent_id: B256::repeat_byte(seed),
            wallet: Address::repeat_byte(seed),
            tier: (seed % 4) + 1,
            reputation: 100 + u16::from(seed),
        }
    }

    #[test]
    fn noop_registration_oracle_returns_empty() {
        let oracle = NoopAgentRegistrationOracle;
        let result = oracle.registrations_for_block(SeqNum(1), Epoch(1), Address::ZERO);
        assert!(result.is_empty());
    }

    #[test]
    fn static_registration_oracle_returns_provided_entries() {
        let entries = vec![sample_registration_entry(1), sample_registration_entry(2)];
        let oracle = StaticAgentRegistrationOracle::new(entries.clone());
        let result = oracle.registrations_for_block(SeqNum(1), Epoch(1), Address::ZERO);
        assert_eq!(result, entries);
    }

    #[test]
    fn static_registration_oracle_block_context_independent() {
        // Static oracle ignores block context — same entries every time.
        let entries = vec![sample_registration_entry(7)];
        let oracle = StaticAgentRegistrationOracle::new(entries.clone());

        let r1 = oracle.registrations_for_block(SeqNum(1), Epoch(1), Address::ZERO);
        let r2 = oracle.registrations_for_block(SeqNum(999), Epoch(42), Address::repeat_byte(0xff));
        assert_eq!(r1, r2);
        assert_eq!(r1, entries);
    }

    #[test]
    fn registration_entry_tier_zero_means_unregister() {
        // tier=0 sentinel: emit this to remove an agent from AgentStateTable.
        let entry = AgentRegistrationEntry {
            agent_id: B256::repeat_byte(0xab),
            wallet: Address::repeat_byte(0xcd),
            tier: 0,
            reputation: 0,
        };
        let oracle = StaticAgentRegistrationOracle::new(vec![entry.clone()]);
        let result = oracle.registrations_for_block(SeqNum(0), Epoch(0), Address::ZERO);
        assert_eq!(result.len(), 1);
        assert_eq!(result[0].tier, 0);
        assert_eq!(result[0].agent_id, entry.agent_id);
    }
}
