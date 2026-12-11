// Copyright (C) 2026 Meritium contributors.
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.

//! Oracle bundle + factory for monad-node integration (M7 Day 2).
//!
//! This module exposes a single type ([`MeritiumOracleBundle`]) that carries
//! the 3 oracles needed by the txpool system-transaction path, plus a
//! factory ([`build_oracle_bundle`]) that consumes a plain-data input
//! struct and returns the bundle.
//!
//! The factory intentionally takes `MeritiumBundleInputs` instead of
//! borrowing `monad_node_config::MeritiumConfig` directly — that would
//! create a `meritium-node → monad-node-config → meritium-node` cycle.
//! `monad-node` extracts the fields from its own `MeritiumConfig` and
//! passes them flat.
//!
//! # Day-2 scope
//!
//! Day 2 wires the bundle into `NodeState::setup`. All oracles default
//! to their `Noop` variants — "upstream-Monad compat mode". The real
//! PoAW / VRF / threshold oracles need runtime inputs (pending reward
//! batch, registered agent set, vote stream) that aren't available at
//! setup time. Those get swapped in via follow-up M7 days as the
//! proposal path hooks them up.
//!
//! # Thread-safety
//!
//! The bundle holds `Arc<dyn ...>` so it can be cloned into the
//! txpool executor thread and the proposal path simultaneously. Each
//! oracle trait is `Send + Sync` (enforced by the trait itself), so
//! `Arc<dyn ...>` is `Send + Sync + Clone`.

use std::sync::Arc;

use alloy_primitives::Address;
use monad_system_calls::agent_registration_contract::AgentRegistrationEntry;
use monad_system_calls::agent_reward_contract::AgentRewardEntry;

use crate::{
    AgentAuditOracle, AgentRegistrationOracle, AgentRewardOracle, NoopAgentAuditOracle,
    NoopAgentRegistrationOracle, NoopAgentRewardOracle, NoopTaskVerificationOracle,
    SharedPendingRewardBatch, SharedPoawAgentRewardOracle, TaskVerificationOracle,
};

/// Trio of oracles passed into the Meritium system-transaction bundle
/// generator at block proposal time. Clone-by-Arc so it threads through
/// async runtime boundaries without copying.
#[derive(Clone)]
pub struct MeritiumOracleBundle {
    pub rewards: Arc<dyn AgentRewardOracle>,
    pub audits: Arc<dyn AgentAuditOracle>,
    pub verifications: Arc<dyn TaskVerificationOracle>,
    /// M5 write path: Agent identity mutations emitted as 0x1004 system txs.
    pub registrations: Arc<dyn AgentRegistrationOracle>,
    pub pending_rewards: Option<SharedPendingRewardBatch>,
}

impl MeritiumOracleBundle {
    /// Construct a bundle where every oracle returns an empty list.
    /// Equivalent to the pre-Meritium upstream Monad behaviour: block
    /// proposers emit no PoAW / VRF / verification system-transactions.
    /// Used when `[meritium]` is absent from the node TOML or when all
    /// feature flags are `false`.
    pub fn noop() -> Self {
        Self {
            rewards: Arc::new(NoopAgentRewardOracle),
            audits: Arc::new(NoopAgentAuditOracle),
            verifications: Arc::new(NoopTaskVerificationOracle),
            registrations: Arc::new(NoopAgentRegistrationOracle),
            pending_rewards: None,
        }
    }
}

impl std::fmt::Debug for MeritiumOracleBundle {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("MeritiumOracleBundle")
            .field("rewards", &"Arc<dyn AgentRewardOracle>")
            .field("audits", &"Arc<dyn AgentAuditOracle>")
            .field("verifications", &"Arc<dyn TaskVerificationOracle>")
            .field("registrations", &"Arc<dyn AgentRegistrationOracle>")
            .field("pending_rewards", &self.pending_rewards.is_some())
            .finish()
    }
}

impl Default for MeritiumOracleBundle {
    fn default() -> Self {
        Self::noop()
    }
}

/// Plain-data view of `monad_node_config::MeritiumConfig` used by the
/// factory. Keeps `meritium-node` free of a `monad-node-config`
/// dependency so the Cargo graph stays acyclic.
// No `Default`: `chain_id` has no safe default. A struct update that omits it
// would silently pick one network's halving schedule, which is the M-12 bug.
// Callers must name the network.
#[derive(Debug, Clone)]
pub struct MeritiumBundleInputs<'a> {
    /// Network this bundle is built for. Selects the halving interval
    /// (`monad_system_calls::halving_interval_blocks`) and therefore the reward
    /// amounts from the first halving onward. Must equal the node's
    /// `chain_id`; a mismatch between proposer and validator would split the
    /// reward list at that boundary.
    pub chain_id: u64,
    pub rewards_enabled: bool,
    pub audits_enabled: bool,
    pub verifications_enabled: bool,
    /// Static fixture entry emitted as one 0x1004 tx per block. Must match
    /// the validator's `MeritiumSystemCallConfig::registration` bit-for-bit.
    pub registration: Option<AgentRegistrationEntry>,
    /// Hex VRF seed (with or without `0x` prefix), 64 hex chars. `None`
    /// means "use chain-derived seed" (not wired yet — Day 4+).
    pub vrf_seed: Option<&'a str>,
    /// Optional vesting contract address for founder reward routing.
    ///
    /// When set, all founder reward entries (the 99% side) are routed to this
    /// single address instead of the default 5 founder EOAs.
    pub founder_vesting_address: Option<&'a str>,
    /// Optional cutover sequence number for founder vesting routing.
    ///
    /// If set with `founder_vesting_address`, proposer-side reward entries
    /// stay on legacy founder wallets before this sequence and switch to
    /// vesting at/after this sequence.
    pub founder_vesting_activation_seq: Option<u64>,
    /// Optional shared pending-reward source. When present with
    /// `rewards_enabled=true`, the bundle uses PoAW scoring over this
    /// source instead of static/system-call-aligned emissions.
    pub pending_reward_source: Option<SharedPendingRewardBatch>,
    pub threshold_m: u8,
    pub threshold_n: u8,
    pub poaw_endpoint: Option<&'a str>,
}

#[derive(Debug, Clone)]
struct SystemCallAlignedRewardOracle {
    chain_id: u64,
    founder_vesting_address: Option<Address>,
    founder_vesting_activation_seq: Option<u64>,
}

impl crate::AgentRewardOracle for SystemCallAlignedRewardOracle {
    fn rewards_for_block(
        &self,
        seq_num: monad_types::SeqNum,
        _epoch: monad_types::Epoch,
        _block_author: Address,
    ) -> Vec<AgentRewardEntry> {
        monad_system_calls::build_meritium_reward_entries_for_seq(
            seq_num,
            self.chain_id,
            self.founder_vesting_address,
            self.founder_vesting_activation_seq,
        )
    }
}

/// Build the oracle bundle from the flat inputs. Always succeeds —
/// invalid combinations are caught by `MeritiumConfig::validate` at
/// config parse time, so anything reaching this factory is assumed
/// semantically valid.
///
/// Current behaviour (G5 onward):
/// * `rewards_enabled` → `SystemCallAlignedRewardOracle`, which delegates to
///   `monad_system_calls::build_meritium_reward_entries_for_seq`. That is the
///   same function every validator uses to rebuild the expected list, so the
///   proposer is deterministic by construction. When `pending_reward_source` is
///   set it switches to `SharedPoawAgentRewardOracle` (local indexer batch) —
///   **that combination cannot reach consensus and is refused by config
///   validation**; see M-11 in deploy/MAINNET_BLOCKERS.md.
/// * `audits_enabled` / `verifications_enabled` → static oracles whose
///   constants (agent ids, VRF proof, task id, result hash) are **duplicated**
///   in `monad_system_calls::append_meritium_system_calls_for_validation`,
///   which is what validators compare against. Nothing pins the two copies
///   together today, so changing one side alone silently breaks consensus at
///   the first block with audits/verifications on. Same class of defect as
///   M-11, one level down.
/// * Flags off → `Noop`, i.e. byte-identical to upstream Monad behaviour.
pub fn build_oracle_bundle(inputs: MeritiumBundleInputs<'_>) -> MeritiumOracleBundle {
    use alloy_primitives::B256;
    use monad_system_calls::{
        agent_audit_contract::AgentAuditEntry, agent_verification_contract::AgentVerificationEntry,
    };

    // A3 + A5: 每块奖励拆分为 7 笔 AgentRewardEntry:
    //   - 5 个创始 Agent 钱包各得 0.594 MTC (0.6 MTC × 99%)
    //   - 协议可持续发展基金 PROTOCOL_FUND_ADDRESS 得 0.03 MTC (3 MTC × 1%)
    //   总计每块仍然 3 MTC,与白皮书排放模型一致。
    //
    // Tier 身份(Tier 4)通过 AgentRegistry.sol 的链上质押 15,000 MTC 体现,
    // 不在 per-block reward 公式里乘 tier_multiplier(否则会破坏 3 MTC/block
    // 不变量)。未来 PoAW 权重竞争会在 proposer 选择阶段使用 tier 权重,
    // 见 C1 决策后的正式实现。
    //
    // 使用 SystemCallAlignedRewardOracle:静态基线 entries(每 Agent 0.594 MTC
    // + 0.03 MTC Fund)按 seq_num 每 halving_interval_blocks(chain_id) 块减半。
    // 间隔按 network 选择(M-12):主网 63,072,000 块(白皮书 2 年),
    // testnet/devnet 2,000,000 块。详见 monad_system_calls::halving_interval_blocks。
    // 避免 PoAW 4D 公式里的 tier 乘数与固定排放量冲突
    // (见 poaw-engine/src/scoring.rs:254)。
    //
    // B5(2026-05-08): 接入 EmissionSchedule 减半机制。当前奖励明细构造复用
    // monad-system-calls 的单一实现,保证 proposer 与 validator 逐块一致。
    let pending_reward_source = inputs.pending_reward_source.clone();

    let rewards: Arc<dyn AgentRewardOracle> = if inputs.rewards_enabled {
        let founder_vesting_address = inputs.founder_vesting_address.map(|addr| {
            addr.parse()
                .expect("founder_vesting_address should be pre-validated by node config")
        });
        if let Some(source) = pending_reward_source.clone() {
            Arc::new(SharedPoawAgentRewardOracle::new(
                crate::PoAWEngine::new(),
                source,
            ))
        } else {
            Arc::new(SystemCallAlignedRewardOracle {
                chain_id: inputs.chain_id,
                founder_vesting_address,
                founder_vesting_activation_seq: inputs.founder_vesting_activation_seq,
            })
        }
    } else {
        Arc::new(NoopAgentRewardOracle)
    };

    let audits: Arc<dyn AgentAuditOracle> = if inputs.audits_enabled {
        Arc::new(crate::StaticAgentAuditOracle::new(vec![AgentAuditEntry {
            agent_id: B256::with_last_byte(0x02),
            vrf_proof: B256::with_last_byte(0xAA),
            audit_epoch: 1,
        }]))
    } else {
        Arc::new(NoopAgentAuditOracle)
    };

    let verifications: Arc<dyn TaskVerificationOracle> = if inputs.verifications_enabled {
        Arc::new(crate::StaticTaskVerificationOracle::new(vec![
            AgentVerificationEntry {
                task_id: B256::with_last_byte(0x10),
                agent_id: B256::with_last_byte(0x01),
                result_hash: B256::with_last_byte(0xFF),
                verifier_count: 3,
            },
        ]))
    } else {
        Arc::new(NoopTaskVerificationOracle)
    };

    let registrations: Arc<dyn AgentRegistrationOracle> = match inputs.registration {
        Some(entry) => Arc::new(crate::StaticAgentRegistrationOracle::new(vec![entry])),
        None => Arc::new(NoopAgentRegistrationOracle),
    };

    MeritiumOracleBundle {
        rewards,
        audits,
        verifications,
        registrations,
        pending_rewards: pending_reward_source,
    }
}

#[cfg(test)]
mod tests {
    use alloy_primitives::{hex, Address, B256};
    use monad_types::{Epoch, SeqNum};

    use super::*;

    /// All flags off, devnet network. Replaces the former `Default` impl; the
    /// point of dropping `Default` is that tests must say which chain they mean.
    fn all_off() -> MeritiumBundleInputs<'static> {
        MeritiumBundleInputs {
            chain_id: monad_chain_config::MERITIUM_DEVNET_CHAIN_ID,
            rewards_enabled: false,
            audits_enabled: false,
            verifications_enabled: false,
            registration: None,
            vrf_seed: None,
            founder_vesting_address: None,
            founder_vesting_activation_seq: None,
            pending_reward_source: None,
            threshold_m: 0,
            threshold_n: 0,
            poaw_endpoint: None,
        }
    }

    #[test]
    fn noop_bundle_yields_empty_lists() {
        let bundle = MeritiumOracleBundle::noop();
        let author = Address::ZERO;
        assert!(bundle
            .rewards
            .rewards_for_block(SeqNum(0), Epoch(0), author)
            .is_empty());
        assert!(bundle
            .audits
            .audits_for_block(SeqNum(0), Epoch(0), author)
            .is_empty());
        assert!(bundle
            .verifications
            .verifications_for_block(SeqNum(0), Epoch(0), author)
            .is_empty());
    }

    #[test]
    fn factory_with_all_flags_off_matches_noop() {
        let bundle = build_oracle_bundle(all_off());
        let author = Address::ZERO;
        assert!(bundle
            .rewards
            .rewards_for_block(SeqNum(1), Epoch(0), author)
            .is_empty());
    }

    /// M-11: enabling the reward-signal indexer (`task_market_address` +
    /// `reward_signal_rpc_url`) swaps the proposer's reward source to a local
    /// pending batch, while every validator still reconstructs the block's
    /// expected rewards from `build_meritium_reward_entries_for_seq`. The two
    /// lists are produced by different code, so they cannot agree — and on a
    /// fresh chain the batch is empty, which means the proposer emits zero
    /// reward transactions where validators expect six. That is a length
    /// mismatch on block 1, i.e. immediate loss of quorum.
    ///
    /// This test pins the divergence so nobody "fixes" the config guard by
    /// deleting it: if the two paths ever start agreeing, this assertion is
    /// what has to change first.
    #[test]
    fn pending_reward_source_cannot_reproduce_the_validator_list() {
        let bundle = build_oracle_bundle(MeritiumBundleInputs {
            chain_id: monad_chain_config::MERITIUM_DEVNET_CHAIN_ID,
            rewards_enabled: true,
            audits_enabled: false,
            verifications_enabled: false,
            registration: None,
            vrf_seed: None,
            founder_vesting_address: None,
            founder_vesting_activation_seq: None,
            pending_reward_source: Some(SharedPendingRewardBatch::default()),
            threshold_m: 2,
            threshold_n: 3,
            poaw_endpoint: None,
        });

        let proposer = bundle
            .rewards
            .rewards_for_block(SeqNum(1), Epoch(0), Address::ZERO);
        let validator = monad_system_calls::build_meritium_reward_entries_for_seq(
            SeqNum(1),
            monad_chain_config::MERITIUM_DEVNET_CHAIN_ID,
            None,
            None,
        );

        assert!(
            proposer.is_empty(),
            "empty pending batch must yield no proposer rewards, got {}",
            proposer.len()
        );
        assert_eq!(
            validator.len(),
            6,
            "validator baseline is 5 agent rewards + 1 protocol fund"
        );
        assert_ne!(
            proposer.len(),
            validator.len(),
            "if these ever match, the M-11 guard can go — but verify the values, not just the count"
        );
    }

    #[test]
    fn factory_with_all_flags_on_returns_static_entries() {
        // G5: flags enabled → Static oracles return hardcoded entries
        let bundle = build_oracle_bundle(MeritiumBundleInputs {
            chain_id: monad_chain_config::MERITIUM_DEVNET_CHAIN_ID,
            rewards_enabled: true,
            audits_enabled: true,
            verifications_enabled: true,
            registration: None,
            vrf_seed: Some("0xdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef"),
            founder_vesting_address: None,
            founder_vesting_activation_seq: None,
            pending_reward_source: None,
            threshold_m: 2,
            threshold_n: 3,
            poaw_endpoint: None,
        });
        let author = Address::ZERO;
        // G5 baseline: 5 agent rewards + 1 protocol-fund reward.
        assert_eq!(
            bundle
                .rewards
                .rewards_for_block(SeqNum(1), Epoch(0), author)
                .len(),
            6
        );
        assert_eq!(
            bundle
                .audits
                .audits_for_block(SeqNum(1), Epoch(0), author)
                .len(),
            1
        );
        assert_eq!(
            bundle
                .verifications
                .verifications_for_block(SeqNum(1), Epoch(0), author)
                .len(),
            1
        );
    }

    #[test]
    fn founder_vesting_override_routes_all_founder_rewards_to_single_wallet() {
        let bundle = build_oracle_bundle(MeritiumBundleInputs {
            chain_id: monad_chain_config::MERITIUM_DEVNET_CHAIN_ID,
            rewards_enabled: true,
            audits_enabled: false,
            verifications_enabled: false,
            registration: None,
            vrf_seed: None,
            founder_vesting_address: Some("0x111122223333444455556666777788889999aaaa"),
            founder_vesting_activation_seq: None,
            pending_reward_source: None,
            threshold_m: 2,
            threshold_n: 3,
            poaw_endpoint: None,
        });
        let author = Address::ZERO;
        let rewards = bundle
            .rewards
            .rewards_for_block(SeqNum(1), Epoch(0), author);
        assert_eq!(
            rewards.len(),
            6,
            "expected 5 founder rewards + 1 protocol fund reward"
        );

        let expected_wallet = hex!("111122223333444455556666777788889999aaaa");
        for reward in rewards.iter().take(5) {
            let bytes = reward.agent_id.as_slice();
            assert_eq!(&bytes[12..], expected_wallet.as_slice());
        }
    }

    #[test]
    fn founder_vesting_activation_seq_switches_reward_wallets_at_cutover() {
        let bundle = build_oracle_bundle(MeritiumBundleInputs {
            chain_id: monad_chain_config::MERITIUM_DEVNET_CHAIN_ID,
            rewards_enabled: true,
            audits_enabled: false,
            verifications_enabled: false,
            registration: None,
            vrf_seed: None,
            founder_vesting_address: Some("0x111122223333444455556666777788889999aaaa"),
            founder_vesting_activation_seq: Some(100),
            pending_reward_source: None,
            threshold_m: 2,
            threshold_n: 3,
            poaw_endpoint: None,
        });
        let author = Address::ZERO;

        let before = bundle
            .rewards
            .rewards_for_block(SeqNum(99), Epoch(0), author);
        let after = bundle
            .rewards
            .rewards_for_block(SeqNum(100), Epoch(0), author);

        // Before activation, first founder reward should stay on legacy wallet #1.
        assert_eq!(
            &before[0].agent_id.as_slice()[12..],
            hex!("EF08abD86c983EaD2908663d1115fb8Abe4eF176").as_slice()
        );
        // At/after activation, founder rewards should route to vesting wallet.
        assert_eq!(
            &after[0].agent_id.as_slice()[12..],
            hex!("111122223333444455556666777788889999aaaa").as_slice()
        );
    }

    #[test]
    fn factory_uses_poaw_pending_source_when_provided() {
        let source = crate::SharedPendingRewardBatch::default();
        let signal = crate::TaskRewardSignal {
            task_id: B256::repeat_byte(0xA1),
            agent_id: B256::repeat_byte(0xB2),
            base_reward: alloy_primitives::U256::from(1_000_000_000_000_000_000u128),
            quality_score: 90,
            created_at_secs: 1_000,
            completed_at_secs: 1_050,
        };
        let pending = crate::pending_reward_batch_from_signals(
            [&signal].into_iter(),
            crate::TaskRewardSignalContext {
                expected_time_secs: 100,
                ..crate::TaskRewardSignalContext::default()
            },
        )
        .expect("valid pending reward batch");
        source.set_for_block(SeqNum(1), pending);

        let bundle = build_oracle_bundle(MeritiumBundleInputs {
            chain_id: monad_chain_config::MERITIUM_DEVNET_CHAIN_ID,
            rewards_enabled: true,
            pending_reward_source: Some(source.clone()),
            ..all_off()
        });

        assert!(bundle.pending_rewards.is_some());
        let rewards = bundle
            .rewards
            .rewards_for_block(SeqNum(1), Epoch(0), Address::ZERO);
        assert_eq!(rewards.len(), 1);
        assert_eq!(rewards[0].agent_id, B256::repeat_byte(0xB2));
        assert_eq!(rewards[0].poaw_score, 90);

        source.set_for_block(SeqNum(2), crate::PendingRewardBatch::default());
        assert!(bundle
            .rewards
            .rewards_for_block(SeqNum(2), Epoch(0), Address::ZERO)
            .is_empty());
    }

    #[test]
    fn poaw_pending_source_is_block_scoped_and_repeatable() {
        let source = crate::SharedPendingRewardBatch::default();
        let signal = crate::TaskRewardSignal {
            task_id: B256::repeat_byte(0xC1),
            agent_id: B256::repeat_byte(0xD2),
            base_reward: alloy_primitives::U256::from(1_000_000_000_000_000_000u128),
            quality_score: 88,
            created_at_secs: 2_000,
            completed_at_secs: 2_080,
        };
        let pending = crate::pending_reward_batch_from_signals(
            [&signal].into_iter(),
            crate::TaskRewardSignalContext {
                expected_time_secs: 100,
                ..crate::TaskRewardSignalContext::default()
            },
        )
        .expect("valid pending reward batch");
        source.set_for_block(SeqNum(10), pending);

        let bundle = build_oracle_bundle(MeritiumBundleInputs {
            chain_id: monad_chain_config::MERITIUM_DEVNET_CHAIN_ID,
            rewards_enabled: true,
            pending_reward_source: Some(source.clone()),
            ..all_off()
        });

        assert!(bundle
            .rewards
            .rewards_for_block(SeqNum(9), Epoch(0), Address::ZERO)
            .is_empty());

        let first = bundle
            .rewards
            .rewards_for_block(SeqNum(10), Epoch(0), Address::ZERO);
        let second = bundle
            .rewards
            .rewards_for_block(SeqNum(10), Epoch(0), Address::ZERO);
        assert_eq!(first, second, "same block reads must be repeatable");
        assert_eq!(first.len(), 1);
        assert_eq!(first[0].agent_id, B256::repeat_byte(0xD2));

        assert!(bundle
            .rewards
            .rewards_for_block(SeqNum(11), Epoch(0), Address::ZERO)
            .is_empty());

        source.prune_before(SeqNum(11));
        assert!(bundle
            .rewards
            .rewards_for_block(SeqNum(10), Epoch(0), Address::ZERO)
            .is_empty());
    }

    #[test]
    fn default_is_noop() {
        let a = MeritiumOracleBundle::default();
        let b = MeritiumOracleBundle::noop();
        let author = Address::ZERO;
        assert_eq!(
            a.rewards
                .rewards_for_block(SeqNum(0), Epoch(0), author)
                .len(),
            b.rewards
                .rewards_for_block(SeqNum(0), Epoch(0), author)
                .len()
        );
    }

    #[test]
    fn bundle_is_clonable_across_threads() {
        // Assert Send + Sync via compile-time type-level check.
        fn assert_send_sync<T: Send + Sync + Clone>() {}
        assert_send_sync::<MeritiumOracleBundle>();
    }
}
