//! P0-04 (extended): System-tx encoding replay / determinism checks.
//!
//! Focus: same logical inputs => same encoded system transactions (dest, selector,
//! calldata, value, signer, nonce progression) for Meritium system calls.
//!
//! Run (when environment is ready):
//!   cd chain/meritium-node
//!   cargo test --test system_tx_replay
//!
//! Uses `monad-system-calls` with `test-system-sender-key` (dev-dependency) so
//! signing does not require MERITIUM_SYSTEM_SENDER_PRIV_KEY.

use alloy_consensus::Transaction;
use alloy_primitives::{hex, Address, B256, U256};
use monad_system_calls::{
    agent_audit_contract::{AgentAuditCall, AgentAuditEntry},
    agent_reward_contract::{AgentRewardCall, AgentRewardEntry},
    agent_verification_contract::{AgentVerificationCall, AgentVerificationEntry},
    build_meritium_reward_entries_for_seq, SYSTEM_SENDER_ETH_ADDRESS,
};
use monad_types::SeqNum;

fn sample_reward(agent_byte: u8, amount: u128, score: u64) -> AgentRewardEntry {
    AgentRewardEntry {
        agent_id: B256::from([agent_byte; 32]),
        poaw_score: score,
        reward_amount: U256::from(amount),
    }
}

#[test]
fn reward_system_tx_encoding_is_deterministic_and_replayable() {
    let entry = sample_reward(0x11, 594_000_000_000_000_000u128, 1_000_000);
    let call_a = AgentRewardCall::from_entry(entry);
    let call_b = AgentRewardCall::from_entry(entry);

    let tx_a = call_a.into_signed_transaction(888, 0);
    let tx_b = call_b.into_signed_transaction(888, 0);
    assert_eq!(
        tx_a.inner().input(),
        tx_b.inner().input(),
        "same entry must encode identical calldata"
    );
    assert_eq!(
        AgentRewardCall::AGENT_REWARD_CONTRACT_ADDRESS,
        Address::new(hex!("0x0000000000000000000000000000000000001001"))
    );
    assert_eq!(
        AgentRewardCall::AGENT_REWARD_FUNCTION_SELECTOR.as_slice(),
        &hex!("38195dbc")
    );

    let tx1 = call_a.into_signed_transaction(888, 7).into_inner();
    let tx2 = call_b.into_signed_transaction(888, 7).into_inner();
    assert_eq!(tx1.signer(), SYSTEM_SENDER_ETH_ADDRESS);
    assert_eq!(tx2.signer(), SYSTEM_SENDER_ETH_ADDRESS);
    assert_eq!(
        tx1.to(),
        Some(AgentRewardCall::AGENT_REWARD_CONTRACT_ADDRESS)
    );
    assert_eq!(
        tx2.to(),
        Some(AgentRewardCall::AGENT_REWARD_CONTRACT_ADDRESS)
    );
    assert_eq!(tx1.value(), entry.reward_amount);
    assert_eq!(tx2.value(), entry.reward_amount);
    assert_eq!(tx1.input(), tx2.input());
    assert_eq!(tx1.nonce(), 7);
    assert_eq!(tx2.nonce(), 7);
}

#[test]
fn audit_and_verification_system_tx_encoding_is_deterministic() {
    let audit = AgentAuditEntry {
        agent_id: B256::from([0x02; 32]),
        vrf_proof: B256::from([0xAA; 32]),
        audit_epoch: 42,
    };
    let a1 = AgentAuditCall::from_entry(audit)
        .into_signed_transaction(888, 10)
        .into_inner();
    let a2 = AgentAuditCall::from_entry(audit)
        .into_signed_transaction(888, 10)
        .into_inner();
    assert_eq!(a1.to(), a2.to());
    assert_eq!(a1.value(), U256::ZERO);
    assert_eq!(a2.value(), U256::ZERO);
    assert_eq!(a1.input(), a2.input());
    assert_eq!(a1.nonce(), 10);

    let ver = AgentVerificationEntry {
        task_id: B256::from([0x10; 32]),
        agent_id: B256::from([0x01; 32]),
        result_hash: B256::from([0xFF; 32]),
        verifier_count: 3,
    };
    let v1 = AgentVerificationCall::from_entry(ver)
        .into_signed_transaction(888, 11)
        .into_inner();
    let v2 = AgentVerificationCall::from_entry(ver)
        .into_signed_transaction(888, 11)
        .into_inner();
    assert_eq!(v1.to(), v2.to());
    assert_eq!(v1.value(), U256::ZERO);
    assert_eq!(v2.value(), U256::ZERO);
    assert_eq!(v1.input(), v2.input());
    assert_eq!(v1.nonce(), 11);
}

#[test]
fn reward_sequence_replay_is_deterministic_across_rebuilds() {
    let founder = Address::new(hex!("0x111122223333444455556666777788889999aaaa"));
    let cases = [
        (SeqNum(0), None, None),
        (SeqNum(999), Some(founder), Some(1000u64)),
        (SeqNum(1000), Some(founder), Some(1000u64)),
        (SeqNum(1001), Some(founder), Some(1000u64)),
        (SeqNum(2_000_000), None, None),
        (SeqNum(4_000_000), None, None),
    ];

    for (seq, vesting, activation) in cases {
        // Emissions use the devnet interval so the 2M/4M cases below actually
        // cross halving boundaries; the signing chain id is independent.
        let entries_a = build_meritium_reward_entries_for_seq(
            seq,
            monad_chain_config::MERITIUM_DEVNET_CHAIN_ID,
            vesting,
            activation,
        );
        let entries_b = build_meritium_reward_entries_for_seq(
            seq,
            monad_chain_config::MERITIUM_DEVNET_CHAIN_ID,
            vesting,
            activation,
        );
        assert_eq!(entries_a, entries_b, "entry list mismatch at seq={}", seq.0);

        // Encode as a deterministic nonce-ordered system-tx batch (replay/index stability).
        let chain_id = 888u64;
        let base_nonce = 100u64;
        let batch_a: Vec<_> = entries_a
            .iter()
            .enumerate()
            .map(|(i, e)| {
                AgentRewardCall::from_entry(*e)
                    .into_signed_transaction(chain_id, base_nonce + i as u64)
                    .into_inner()
            })
            .collect();
        let batch_b: Vec<_> = entries_b
            .iter()
            .enumerate()
            .map(|(i, e)| {
                AgentRewardCall::from_entry(*e)
                    .into_signed_transaction(chain_id, base_nonce + i as u64)
                    .into_inner()
            })
            .collect();

        assert_eq!(batch_a.len(), batch_b.len());
        for (i, (ta, tb)) in batch_a.iter().zip(batch_b.iter()).enumerate() {
            assert_eq!(ta.to(), tb.to(), "dest mismatch seq={} idx={}", seq.0, i);
            assert_eq!(
                ta.value(),
                tb.value(),
                "value mismatch seq={} idx={}",
                seq.0,
                i
            );
            assert_eq!(
                ta.input(),
                tb.input(),
                "input mismatch seq={} idx={}",
                seq.0,
                i
            );
            assert_eq!(
                ta.nonce(),
                tb.nonce(),
                "nonce mismatch seq={} idx={}",
                seq.0,
                i
            );
            assert_eq!(ta.signer(), SYSTEM_SENDER_ETH_ADDRESS);
        }

        // Canonical Meritium reward shape: 5 agent entries + 1 protocol fund entry (when non-zero).
        if !entries_a.is_empty() {
            assert_eq!(entries_a.len(), 6, "expected 5+1 entries at seq={}", seq.0);
        }
    }
}

#[test]
fn different_reward_inputs_produce_different_encodings() {
    let e1 = sample_reward(0x01, 100, 1);
    let e2 = sample_reward(0x02, 100, 1);
    let e3 = sample_reward(0x01, 101, 1);
    let c1 = AgentRewardCall::from_entry(e1)
        .into_signed_transaction(888, 0)
        .into_inner();
    let c2 = AgentRewardCall::from_entry(e2)
        .into_signed_transaction(888, 0)
        .into_inner();
    let c3 = AgentRewardCall::from_entry(e3)
        .into_signed_transaction(888, 0)
        .into_inner();
    assert_ne!(c1.input(), c2.input());
    assert_ne!(c1.input(), c3.input());
}
