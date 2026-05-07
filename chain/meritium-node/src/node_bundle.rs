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

use crate::{
    AgentAuditOracle, AgentRewardOracle, NoopAgentAuditOracle, NoopAgentRewardOracle,
    NoopTaskVerificationOracle, TaskVerificationOracle,
};

/// Trio of oracles passed into the Meritium system-transaction bundle
/// generator at block proposal time. Clone-by-Arc so it threads through
/// async runtime boundaries without copying.
#[derive(Clone)]
pub struct MeritiumOracleBundle {
    pub rewards: Arc<dyn AgentRewardOracle>,
    pub audits: Arc<dyn AgentAuditOracle>,
    pub verifications: Arc<dyn TaskVerificationOracle>,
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
        }
    }
}

impl std::fmt::Debug for MeritiumOracleBundle {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("MeritiumOracleBundle")
            .field("rewards", &"Arc<dyn AgentRewardOracle>")
            .field("audits", &"Arc<dyn AgentAuditOracle>")
            .field("verifications", &"Arc<dyn TaskVerificationOracle>")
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
#[derive(Debug, Clone, Default)]
pub struct MeritiumBundleInputs<'a> {
    pub rewards_enabled: bool,
    pub audits_enabled: bool,
    pub verifications_enabled: bool,
    /// Hex VRF seed (with or without `0x` prefix), 64 hex chars. `None`
    /// means "use chain-derived seed" (not wired yet — Day 4+).
    pub vrf_seed: Option<&'a str>,
    pub threshold_m: u8,
    pub threshold_n: u8,
}

/// Build the oracle bundle from the flat inputs. Always succeeds —
/// invalid combinations are caught by `MeritiumConfig::validate` at
/// config parse time, so anything reaching this factory is assumed
/// semantically valid.
///
/// Current behaviour (Day 2 scope):
/// * All three oracles are `Noop` regardless of flags. This gets the
///   bundle plumbing in place and verifiable against the Monad-compat
///   baseline.
/// * Future days swap in real oracles per-flag: `rewards_enabled` →
///   `PoawAgentRewardOracle`, `audits_enabled` →
///   `VrfAgentAuditScheduler`, `verifications_enabled` →
///   `ThresholdTaskVerificationOracle` pre-seeded with `threshold_m`.
pub fn build_oracle_bundle(inputs: MeritiumBundleInputs<'_>) -> MeritiumOracleBundle {
    use alloy_primitives::{hex, B256, U256};
    use monad_system_calls::{
        agent_audit_contract::AgentAuditEntry,
        agent_reward_contract::AgentRewardEntry,
        agent_verification_contract::AgentVerificationEntry,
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
    // 使用 HalvingAwareRewardOracle:静态基线 entries(每 Agent 0.594 MTC + 0.03 MTC Fund)
    // + EmissionSchedule::halve_reward_at_block 按 seq_num 每 HALVING_INTERVAL 块减半。
    // 避免 PoAW 4D 公式里的 tier 乘数与固定排放量冲突
    // (见 poaw-engine/src/scoring.rs:254)。
    //
    // B5(2026-05-08): 接入 EmissionSchedule 减半机制 — 之前 StaticAgentRewardOracle
    // 永远不减半,违反白皮书"每 N 块减半"承诺。HalvingAwareRewardOracle deterministic
    // 依赖 seq_num + 全网 HALVING_INTERVAL 常量,validator 一致性保留。
    let rewards: Arc<dyn AgentRewardOracle> = if inputs.rewards_enabled {
        // 每 Agent 99% 份额 = 0.594 MTC = 594_000_000_000_000_000 wei
        const PER_AGENT_REWARD_WEI: u128 = 594_000_000_000_000_000;
        // 协议基金 1% × 5 Agent × 0.6 MTC = 0.03 MTC = 30_000_000_000_000_000 wei
        const PROTOCOL_FEE_WEI: u128 = 30_000_000_000_000_000;

        // 5 个创始 Agent 钱包(与 deploy/config/founders.json 一致)
        let agent_wallets: [[u8; 20]; 5] = [
            hex!("EF08abD86c983EaD2908663d1115fb8Abe4eF176"),
            hex!("c50DE5Cfda3663BB128c22C5E53242548d8d752D"),
            hex!("A0195DD3335B6DACFdB4f424a5A2D1DB4f6B42E1"),
            hex!("086726F4C695437D9dA5c6B22EddddFfD06Ca004"),
            hex!("B1157CC5c703577d40262370f1FC30C2797f4D58"),
        ];
        // 协议基金地址(与 agent_reward_contract.rs::PROTOCOL_FUND_ADDRESS 一致)
        let protocol_fund: [u8; 20] = hex!("3Ca55197a258FBC3ABFDB3F3d870D7Cca8b52DEC");

        let mut entries: Vec<AgentRewardEntry> = agent_wallets
            .iter()
            .map(|wallet| {
                // C++ 执行层从 agent_id 字段的后 20 字节解码 Agent 钱包地址,
                // 并 add_to_balance(wallet, value)。详见
                // monad-fork/monad/category/execution/monad/execute_system_transaction.cpp
                let mut agent_id = [0u8; 32];
                agent_id[12..].copy_from_slice(wallet);
                AgentRewardEntry {
                    agent_id: B256::from(agent_id),
                    poaw_score: 1_000_000, // 最高分占位(1e6 定点)
                    reward_amount: U256::from(PER_AGENT_REWARD_WEI),
                }
            })
            .collect();

        // 第 6 笔:协议基金 1%
        let mut fund_addr = [0u8; 32];
        fund_addr[12..].copy_from_slice(&protocol_fund);
        entries.push(AgentRewardEntry {
            agent_id: B256::from(fund_addr),
            poaw_score: 0, // 基金不是 Agent,得分字段标记为 0
            reward_amount: U256::from(PROTOCOL_FEE_WEI),
        });

        Arc::new(crate::HalvingAwareRewardOracle::new(entries))
    } else {
        Arc::new(NoopAgentRewardOracle)
    };

    let audits: Arc<dyn AgentAuditOracle> = if inputs.audits_enabled {
        Arc::new(crate::StaticAgentAuditOracle::new(vec![
            AgentAuditEntry {
                agent_id: B256::with_last_byte(0x02),
                vrf_proof: B256::with_last_byte(0xAA),
                audit_epoch: 1,
            },
        ]))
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

    MeritiumOracleBundle {
        rewards,
        audits,
        verifications,
    }
}

#[cfg(test)]
mod tests {
    use alloy_primitives::Address;
    use monad_types::{Epoch, SeqNum};

    use super::*;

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
        let bundle = build_oracle_bundle(MeritiumBundleInputs::default());
        let author = Address::ZERO;
        assert!(bundle
            .rewards
            .rewards_for_block(SeqNum(1), Epoch(0), author)
            .is_empty());
    }

    #[test]
    fn factory_with_all_flags_on_returns_static_entries() {
        // G5: flags enabled → Static oracles return hardcoded entries
        let bundle = build_oracle_bundle(MeritiumBundleInputs {
            rewards_enabled: true,
            audits_enabled: true,
            verifications_enabled: true,
            vrf_seed: Some("0xdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef"),
            threshold_m: 2,
            threshold_n: 3,
        });
        let author = Address::ZERO;
        assert_eq!(bundle.rewards.rewards_for_block(SeqNum(1), Epoch(0), author).len(), 1);
        assert_eq!(bundle.audits.audits_for_block(SeqNum(1), Epoch(0), author).len(), 1);
        assert_eq!(bundle.verifications.verifications_for_block(SeqNum(1), Epoch(0), author).len(), 1);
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
