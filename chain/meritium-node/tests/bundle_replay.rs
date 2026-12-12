//! P0-04 (extended): Bundle-level deterministic replay tests.
//!
//! Verifies that `build_oracle_bundle` + oracle invocation is deterministic for
//! identical inputs, including founder-vesting cutover and halving boundaries.
//!
//! Run (when environment is ready):
//!   cd chain/meritium-node
//!   MERITIUM_SYSTEM_SENDER_PRIV_KEY=0x<test-key> cargo test --test bundle_replay

use alloy_primitives::Address;
use meritium_node::{
    build_oracle_bundle, AgentAuditOracle, AgentRewardOracle, MeritiumBundleInputs,
    TaskVerificationOracle,
};
use monad_types::{Epoch, SeqNum};

fn author() -> Address {
    Address::repeat_byte(0x42)
}

fn base_inputs<'a>() -> MeritiumBundleInputs<'a> {
    MeritiumBundleInputs {
        chain_id: monad_chain_config::MERITIUM_DEVNET_CHAIN_ID,
        rewards_enabled: true,
        audits_enabled: false,
        verifications_enabled: false,
        registration: None,
        vrf_seed: None,
        founder_vesting_address: None,
        founder_vesting_activation_seq: None,
        pending_reward_source: None,
        threshold_m: 2,
        threshold_n: 3,
        poaw_endpoint: None,
    }
}

#[test]
fn bundle_rewards_are_deterministic_across_instances() {
    let a = build_oracle_bundle(base_inputs());
    let b = build_oracle_bundle(base_inputs());
    let ctxs = [
        (SeqNum(0), Epoch(1)),
        (SeqNum(1), Epoch(1)),
        (SeqNum(123_456), Epoch(2)),
        (SeqNum(2_000_000), Epoch(40)),
        (SeqNum(4_000_000), Epoch(80)),
    ];
    for (seq, epoch) in ctxs {
        let ra = a.rewards.rewards_for_block(seq, epoch, author());
        let rb = b.rewards.rewards_for_block(seq, epoch, author());
        assert_eq!(ra, rb, "bundle reward mismatch at seq={}", seq.0);
    }
}

#[test]
fn bundle_noop_mode_is_deterministic_and_empty() {
    let mut inputs = base_inputs();
    inputs.rewards_enabled = false;
    let bundle = build_oracle_bundle(inputs);
    for seq in [SeqNum(0), SeqNum(1), SeqNum(999_999)] {
        assert!(bundle
            .rewards
            .rewards_for_block(seq, Epoch(1), author())
            .is_empty());
    }
}

#[test]
fn bundle_founder_vesting_cutover_is_deterministic_at_boundary() {
    const VESTING: &str = "0x111122223333444455556666777788889999aaaa";
    const ACTIVATION: u64 = 1_000;

    let mut inputs = base_inputs();
    inputs.founder_vesting_address = Some(VESTING);
    inputs.founder_vesting_activation_seq = Some(ACTIVATION);

    // Build twice to prove instance-independence
    let a = build_oracle_bundle(inputs.clone());
    let b = build_oracle_bundle(inputs);

    for seq in [
        SeqNum(ACTIVATION - 1),
        SeqNum(ACTIVATION),
        SeqNum(ACTIVATION + 1),
    ] {
        let ra = a.rewards.rewards_for_block(seq, Epoch(1), author());
        let rb = b.rewards.rewards_for_block(seq, Epoch(1), author());
        assert_eq!(ra, rb, "cutover reward mismatch at seq={}", seq.0);
        assert_eq!(ra.len(), 6, "expected 5 agent + 1 fund entries");
    }
}

#[test]
fn bundle_reward_halving_follows_the_inputs_chain_id() {
    // M-12: the interval is selected by chain id, and the bundle must read it
    // from its inputs — not from a crate-level constant.
    let mut mainnet = base_inputs();
    mainnet.chain_id = monad_chain_config::MERITIUM_MAINNET_CHAIN_ID;
    let mut devnet = base_inputs();
    devnet.chain_id = monad_chain_config::MERITIUM_DEVNET_CHAIN_ID;

    let at_devnet_boundary = SeqNum(2_000_000);
    let mainnet_rewards = build_oracle_bundle(mainnet).rewards.rewards_for_block(
        at_devnet_boundary,
        Epoch(1),
        author(),
    );
    let devnet_rewards = build_oracle_bundle(devnet).rewards.rewards_for_block(
        at_devnet_boundary,
        Epoch(1),
        author(),
    );

    assert_eq!(mainnet_rewards.len(), devnet_rewards.len());
    assert_eq!(
        mainnet_rewards[0].reward_amount,
        devnet_rewards[0].reward_amount * alloy_primitives::U256::from(2u8),
        "mainnet must still pay the un-halved amount at the devnet boundary"
    );
}

#[test]
fn bundle_audit_and_verification_oracles_are_deterministic_when_enabled() {
    let mut inputs = base_inputs();
    inputs.audits_enabled = true;
    inputs.verifications_enabled = true;
    let a = build_oracle_bundle(inputs.clone());
    let b = build_oracle_bundle(inputs);
    for seq in [SeqNum(0), SeqNum(1), SeqNum(50_000)] {
        assert_eq!(
            a.audits.audits_for_block(seq, Epoch(1), author()),
            b.audits.audits_for_block(seq, Epoch(1), author())
        );
        assert_eq!(
            a.verifications
                .verifications_for_block(seq, Epoch(1), author()),
            b.verifications
                .verifications_for_block(seq, Epoch(1), author())
        );
    }
}
