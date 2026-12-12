//! P0-04: Deterministic replay / consistency checks (initial slice).
//!
//! These tests verify properties required for consensus-safe reward derivation:
//! same inputs => same outputs, independent of call order/instance identity.
//!
//! Run (when environment is ready):
//!   cd chain/meritium-node
//!   MERITIUM_SYSTEM_SENDER_PRIV_KEY=0x<test-key> cargo test --test deterministic_replay

use alloy_primitives::{Address, B256, U256};
use meritium_node::{
    decode_task_reward_signal_log, pending_reward_batch_from_signals, reward_entry_from_result,
    task_reward_signal_topic0, AgentRewardOracle, HalvingAwareRewardOracle, PendingRewardBatch,
    PendingRewardItem, SharedPendingRewardBatch, StaticAgentRewardOracle, TaskRewardSignal,
    TaskRewardSignalContext,
};
use meritium_poaw_engine::{
    AgentTier, RewardBreakdown, RewardResult, SpeedTier, TaskSubmission, TaskType,
    SCORING_PRECISION,
};
use monad_system_calls::agent_reward_contract::AgentRewardEntry;
use monad_types::{Epoch, SeqNum};

fn sample_entry(amount_wei: u128, score: u64) -> AgentRewardEntry {
    AgentRewardEntry {
        agent_id: B256::from([score as u8; 32]),
        poaw_score: score,
        reward_amount: U256::from(amount_wei),
    }
}

#[test]
fn halving_oracle_is_deterministic_across_instances_and_calls() {
    let base = vec![
        sample_entry(594_000_000_000_000_000u128, 85),
        sample_entry(30_000_000_000_000_000u128, 0),
    ];
    let a = HalvingAwareRewardOracle::new(base.clone());
    let b = HalvingAwareRewardOracle::new(base);

    let cases = [
        (SeqNum(0), Epoch(1)),
        (SeqNum(1), Epoch(1)),
        (SeqNum(2_000_000), Epoch(40)),
        (SeqNum(4_000_000), Epoch(80)),
        (SeqNum(123_456), Epoch(2)),
    ];

    for (seq, epoch) in cases {
        let r1 = a.rewards_for_block(seq, epoch, Address::ZERO);
        let r2 = a.rewards_for_block(seq, epoch, Address::ZERO);
        let r3 = b.rewards_for_block(seq, epoch, Address::ZERO);
        assert_eq!(
            r1, r2,
            "same oracle instance must be stable for seq={}",
            seq.0
        );
        assert_eq!(
            r1, r3,
            "independent instances with same base must match for seq={}",
            seq.0
        );
    }
}

#[test]
fn halving_oracle_never_emits_zero_value_entries() {
    // Extremely small base amount will halve to zero eventually.
    let base = vec![sample_entry(1, 1)];
    let oracle = HalvingAwareRewardOracle::new(base);
    let out = oracle.rewards_for_block(SeqNum(10_000_000), Epoch(1), Address::ZERO);
    assert!(out.iter().all(|e| !e.reward_amount.is_zero()));
}

#[test]
fn static_oracle_replay_is_identical() {
    let rewards = vec![sample_entry(100, 90), sample_entry(200, 80)];
    let oracle = StaticAgentRewardOracle::new(rewards.clone());
    let ctxs = [
        (SeqNum(5), Epoch(1), Address::repeat_byte(0x11)),
        (SeqNum(6), Epoch(1), Address::repeat_byte(0x22)),
        (SeqNum(5), Epoch(2), Address::repeat_byte(0x33)),
    ];
    for (seq, epoch, author) in ctxs {
        assert_eq!(oracle.rewards_for_block(seq, epoch, author), rewards);
    }
}

#[test]
fn shared_pending_batch_snapshot_is_block_scoped_and_deterministic() {
    let shared = SharedPendingRewardBatch::default();
    let mk = |id: u8| PendingRewardBatch {
        entries: vec![PendingRewardItem {
            agent_id: B256::from([id; 32]),
            submission: TaskSubmission::new(
                [id; 32],
                [0xAA; 32],
                TaskType::Compute,
                1_000_000_000_000_000_000u128,
                90,
                50,
                100,
                AgentTier::Tier1,
                500,
                10,
                11,
            ),
        }],
    };

    shared.set_for_block(SeqNum(100), mk(1));
    shared.set_for_block(SeqNum(101), mk(2));

    let a100 = shared.snapshot_for_block(SeqNum(100));
    let b100 = shared.snapshot_for_block(SeqNum(100));
    let a101 = shared.snapshot_for_block(SeqNum(101));
    let none = shared.snapshot_for_block(SeqNum(99));

    assert_eq!(a100.entries.len(), 1);
    assert_eq!(b100.entries.len(), 1);
    assert_eq!(a100.entries[0].agent_id, b100.entries[0].agent_id);
    assert_eq!(
        a100.entries[0].submission.agent_id,
        b100.entries[0].submission.agent_id
    );
    assert_eq!(a101.entries[0].agent_id, B256::from([2u8; 32]));
    assert!(none.entries.is_empty());

    shared.prune_before(SeqNum(101));
    assert!(shared.snapshot_for_block(SeqNum(100)).entries.is_empty());
    assert_eq!(shared.snapshot_for_block(SeqNum(101)).entries.len(), 1);
}

#[test]
fn reward_entry_mapping_is_pure_and_stable() {
    let result = RewardResult {
        final_reward: 1_234_567_890_123_456_789u128,
        quality_factor: SCORING_PRECISION,
        speed_coefficient: SCORING_PRECISION,
        reputation_factor: SCORING_PRECISION,
        tier_multiplier: SCORING_PRECISION,
        breakdown: RewardBreakdown {
            base_reward: 1_000,
            after_quality: 1_000,
            after_speed: 1_000,
            after_reputation: 1_000,
            after_tier: 1_234_567_890_123_456_789u128,
            quality_factor: SCORING_PRECISION,
            speed_factor: SCORING_PRECISION,
            reputation_factor: SCORING_PRECISION,
            tier_factor: SCORING_PRECISION,
            speed_tier: SpeedTier::Normal,
        },
    };
    let agent_id = B256::from([0x42; 32]);
    let a = reward_entry_from_result(agent_id, 95, &result);
    let b = reward_entry_from_result(agent_id, 95, &result);
    assert_eq!(a.agent_id, b.agent_id);
    assert_eq!(a.poaw_score, b.poaw_score);
    assert_eq!(a.reward_amount, b.reward_amount);
    assert_eq!(a.reward_amount, U256::from(result.final_reward));
}

#[test]
fn task_reward_signal_log_decode_is_deterministic() {
    let topic0 = task_reward_signal_topic0();
    let task_id = B256::from([0x11; 32]);
    let agent_id = B256::from([0x22; 32]);
    let topics = vec![topic0, task_id, agent_id];

    // Non-indexed head words:
    // baseReward, qualityScore, createdAt, completedAt, resultHash, resultURI offset
    let mut data = Vec::with_capacity(32 * 6);
    let push_word = |data: &mut Vec<u8>, v: U256| data.extend_from_slice(&v.to_be_bytes::<32>());
    push_word(&mut data, U256::from(1_000_000_000_000_000_000u128)); // baseReward
    push_word(&mut data, U256::from(88u64)); // qualityScore
    push_word(&mut data, U256::from(1_700_000_000u64)); // createdAt
    push_word(&mut data, U256::from(1_700_000_600u64)); // completedAt
    push_word(&mut data, U256::from_be_bytes(B256::from([0x33; 32]).0)); // resultHash
    push_word(&mut data, U256::from(192u64)); // offset placeholder

    let a = decode_task_reward_signal_log(&topics, &data).expect("decode");
    let b = decode_task_reward_signal_log(&topics, &data).expect("decode");
    assert_eq!(a, b);
    assert_eq!(a.task_id, task_id);
    assert_eq!(a.agent_id, agent_id);
    assert_eq!(a.quality_score, 88);
    assert_eq!(a.created_at_secs, 1_700_000_000);
    assert_eq!(a.completed_at_secs, 1_700_000_600);
}

#[test]
fn pending_reward_batch_from_signals_is_deterministic_for_same_input() {
    let signals = vec![
        TaskRewardSignal {
            task_id: B256::from([0x01; 32]),
            agent_id: B256::from([0xAA; 32]),
            base_reward: U256::from(1_000_000_000_000_000_000u128),
            quality_score: 90,
            created_at_secs: 1_700_000_000,
            completed_at_secs: 1_700_000_100,
        },
        TaskRewardSignal {
            task_id: B256::from([0x02; 32]),
            agent_id: B256::from([0xBB; 32]),
            base_reward: U256::from(2_000_000_000_000_000_000u128),
            quality_score: 80,
            created_at_secs: 1_700_000_000,
            completed_at_secs: 1_700_000_200,
        },
    ];
    let ctx = TaskRewardSignalContext::default();

    let a = pending_reward_batch_from_signals(signals.iter(), ctx).expect("batch a");
    let b = pending_reward_batch_from_signals(signals.iter(), ctx).expect("batch b");
    assert_eq!(a.entries.len(), b.entries.len());
    assert_eq!(a.entries.len(), 2);
    for (ea, eb) in a.entries.iter().zip(b.entries.iter()) {
        assert_eq!(ea.agent_id, eb.agent_id);
        assert_eq!(ea.submission.agent_id, eb.submission.agent_id);
        assert_eq!(ea.submission.task_id, eb.submission.task_id);
        assert_eq!(ea.submission.base_reward, eb.submission.base_reward);
        assert_eq!(ea.submission.quality_score, eb.submission.quality_score);
        assert_eq!(
            ea.submission.completion_time_secs,
            eb.submission.completion_time_secs
        );
        assert_eq!(
            ea.submission.expected_time_secs,
            eb.submission.expected_time_secs
        );
    }
}
