// Copyright (C) 2025 Category Labs, Inc.
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program.  If not, see <http://www.gnu.org/licenses/>.

//! This library is used to generate and validate expected system calls
//! for a block and generate transactions for them from the system sender.
//! To generate system calls for a block, `generate_system_calls()` should
//! be used which can then be converted into SystemTransaction(s) and
//! added to the block.

use alloy_consensus::{
    SignableTransaction, Transaction, TxEnvelope, TxLegacy, transaction::Recovered,
};
use alloy_primitives::{Address, B256, U256, hex};
use alloy_rlp::Encodable;
use alloy_signer::SignerSync;
use alloy_signer_local::PrivateKeySigner;
use monad_chain_config::{ChainConfig, revision::ChainRevision};
use monad_eth_types::ValidatedTx;
use monad_types::{Epoch, GENESIS_SEQ_NUM, SeqNum};
use agent_audit_contract::{AgentAuditCall, AgentAuditTransaction};
use agent_registration_contract::{AgentRegistrationCall, AgentRegistrationTransaction};
use agent_reward_contract::{AgentRewardCall, AgentRewardTransaction};
use agent_verification_contract::{AgentVerificationCall, AgentVerificationTransaction};
use staking_contract::{StakingContractCall, StakingContractTransaction};
use validator::SystemTransactionError;

pub mod agent_audit_contract;
pub mod agent_registration_contract;
pub mod agent_reward_contract;
pub mod agent_verification_contract;
pub mod staking_contract;
pub mod validator;

// Private key used to sign system transactions.
//
// SECURITY NOTE: Hardcoding the private key in the client is an intentional design decision. All
// nodes independently generate the set of system transactions per block signed by this key. Any
// block with transactions signed by the system key not in the expected set will be rejected.
const SYSTEM_SENDER_PRIV_KEY: B256 = B256::new(hex!(
    "0000000000000000000000000000000000000000000000000000000000000000"
));
pub const SYSTEM_SENDER_ETH_ADDRESS: Address =
    Address::new(hex!("0x6f49a8F621353f12378d0046E7d7e4b9B249DC9e"));

fn sign_with_system_sender(transaction: TxLegacy) -> Recovered<TxEnvelope> {
    let signer = PrivateKeySigner::from_bytes(&SYSTEM_SENDER_PRIV_KEY).unwrap();
    let signature = signer
        .sign_hash_sync(&transaction.signature_hash())
        .unwrap();
    let signed = transaction.into_signed(signature);

    Recovered::new_unchecked(TxEnvelope::Legacy(signed), SYSTEM_SENDER_ETH_ADDRESS)
}

#[derive(Debug)]
enum SystemCall {
    StakingContractCall(StakingContractCall),
    // Meritium (M6): PoAW Agent reward credit.
    AgentRewardCall(AgentRewardCall),
    // Meritium (L4): VRF-selected Agent audit scheduled for an epoch.
    AgentAuditCall(AgentAuditCall),
    // Meritium (L4): Multi-Agent verified task result finalisation.
    AgentVerificationCall(AgentVerificationCall),
    // Meritium (M5, B1): AgentRegistry.sol storage → AgentStateTable
    // sync via 0x1004 system tx.
    AgentRegistrationCall(AgentRegistrationCall),
}

impl SystemCall {
    // Used to validate inputs of user transactions in RPC and TxPool
    pub fn is_restricted_system_call(txn: &Recovered<TxEnvelope>) -> bool {
        StakingContractCall::is_restricted_staking_contract_call(txn)
            || AgentRewardCall::is_restricted_agent_reward_contract_call(txn)
            || AgentAuditCall::is_restricted_agent_audit_contract_call(txn)
            || AgentVerificationCall::is_restricted_agent_verification_contract_call(txn)
            || AgentRegistrationCall::is_restricted_agent_registration_contract_call(txn)
    }

    // Used to validate inputs of the expected system transactions
    pub fn validate_system_transaction_input(
        &self,
        sys_txn: &ValidatedTx,
    ) -> Result<(), SystemTransactionError> {
        match self {
            Self::StakingContractCall(staking_sys_call) => {
                staking_sys_call.validate_system_transaction_input(sys_txn)
            }
            Self::AgentRewardCall(agent_sys_call) => {
                agent_sys_call.validate_system_transaction_input(sys_txn)
            }
            Self::AgentAuditCall(audit_sys_call) => {
                audit_sys_call.validate_system_transaction_input(sys_txn)
            }
            Self::AgentVerificationCall(verification_sys_call) => {
                verification_sys_call.validate_system_transaction_input(sys_txn)
            }
            Self::AgentRegistrationCall(registration_sys_call) => {
                registration_sys_call.validate_system_transaction_input(sys_txn)
            }
        }
    }

    fn into_signed_transaction(self, chain_id: u64, nonce: u64) -> SystemTransaction {
        match self {
            Self::StakingContractCall(staking_sys_call) => {
                SystemTransaction::StakingContractTransaction(
                    staking_sys_call.into_signed_transaction(chain_id, nonce),
                )
            }
            Self::AgentRewardCall(agent_sys_call) => SystemTransaction::AgentRewardTransaction(
                agent_sys_call.into_signed_transaction(chain_id, nonce),
            ),
            Self::AgentAuditCall(audit_sys_call) => SystemTransaction::AgentAuditTransaction(
                audit_sys_call.into_signed_transaction(chain_id, nonce),
            ),
            Self::AgentVerificationCall(verification_sys_call) => {
                SystemTransaction::AgentVerificationTransaction(
                    verification_sys_call.into_signed_transaction(chain_id, nonce),
                )
            }
            Self::AgentRegistrationCall(registration_sys_call) => {
                SystemTransaction::AgentRegistrationTransaction(
                    registration_sys_call.into_signed_transaction(chain_id, nonce),
                )
            }
        }
    }
}

#[derive(Debug, Clone)]
pub enum SystemTransaction {
    StakingContractTransaction(StakingContractTransaction),
    // Meritium (M6): Agent reward credit issued from PoAW scoring.
    AgentRewardTransaction(AgentRewardTransaction),
    // Meritium (L4): VRF-selected Agent audit scheduled on-chain.
    AgentAuditTransaction(AgentAuditTransaction),
    // Meritium (L4): Multi-Agent verified task result finalisation.
    AgentVerificationTransaction(AgentVerificationTransaction),
    // Meritium (M5, B1): AgentRegistry.sol → AgentStateTable sync.
    AgentRegistrationTransaction(AgentRegistrationTransaction),
}

impl SystemTransaction {
    pub fn signer(&self) -> Address {
        let signer = match &self {
            Self::StakingContractTransaction(staking_transaction) => {
                staking_transaction.inner().signer()
            }
            Self::AgentRewardTransaction(agent_transaction) => {
                agent_transaction.inner().signer()
            }
            Self::AgentAuditTransaction(audit_transaction) => {
                audit_transaction.inner().signer()
            }
            Self::AgentVerificationTransaction(verification_transaction) => {
                verification_transaction.inner().signer()
            }
            Self::AgentRegistrationTransaction(registration_transaction) => {
                registration_transaction.inner().signer()
            }
        };
        assert_eq!(signer, SYSTEM_SENDER_ETH_ADDRESS);

        signer
    }
    pub fn nonce(&self) -> u64 {
        match &self {
            Self::StakingContractTransaction(staking_transaction) => {
                staking_transaction.inner().nonce()
            }
            Self::AgentRewardTransaction(agent_transaction) => {
                agent_transaction.inner().nonce()
            }
            Self::AgentAuditTransaction(audit_transaction) => {
                audit_transaction.inner().nonce()
            }
            Self::AgentVerificationTransaction(verification_transaction) => {
                verification_transaction.inner().nonce()
            }
            Self::AgentRegistrationTransaction(registration_transaction) => {
                registration_transaction.inner().nonce()
            }
        }
    }

    pub fn length(&self) -> usize {
        match &self {
            Self::StakingContractTransaction(staking_transaction) => {
                staking_transaction.inner().length()
            }
            Self::AgentRewardTransaction(agent_transaction) => {
                agent_transaction.inner().length()
            }
            Self::AgentAuditTransaction(audit_transaction) => {
                audit_transaction.inner().length()
            }
            Self::AgentVerificationTransaction(verification_transaction) => {
                verification_transaction.inner().length()
            }
            Self::AgentRegistrationTransaction(registration_transaction) => {
                registration_transaction.inner().length()
            }
        }
    }
}

impl From<SystemTransaction> for Recovered<TxEnvelope> {
    fn from(sys_txn: SystemTransaction) -> Self {
        match sys_txn {
            SystemTransaction::StakingContractTransaction(staking_txn) => staking_txn.into_inner(),
            SystemTransaction::AgentRewardTransaction(agent_txn) => agent_txn.into_inner(),
            SystemTransaction::AgentAuditTransaction(audit_txn) => audit_txn.into_inner(),
            SystemTransaction::AgentVerificationTransaction(verification_txn) => {
                verification_txn.into_inner()
            }
            SystemTransaction::AgentRegistrationTransaction(registration_txn) => {
                registration_txn.into_inner()
            }
        }
    }
}

fn generate_system_calls<CCT, CRT>(
    proposed_seq_num: SeqNum,
    proposed_epoch: Epoch,
    parent_block_epoch: Epoch,
    block_author_address: Address,
    chain_config: &CCT,
) -> Vec<SystemCall>
where
    CCT: ChainConfig<CRT>,
    CRT: ChainRevision,
{
    let epoch_length = chain_config.get_epoch_length();
    let staking_activation = chain_config.get_staking_activation();

    let mut system_calls = Vec::new();

    // If staking activates in Epoch N, generate snapshot transactions
    // starting at the boundary of Epoch N-1
    let generate_snapshot_txn = proposed_seq_num.is_boundary_block(epoch_length)
        && proposed_seq_num.get_locked_epoch(epoch_length) >= staking_activation;
    if generate_snapshot_txn {
        system_calls.push(SystemCall::StakingContractCall(
            StakingContractCall::Snapshot,
        ));
    }

    // If staking activates in Epoch N, generate epoch change transactions
    // starting at Epoch N-1
    // Special case: If staking starts at Epoch 2, generate epoch change
    // as the first transaction in Epoch 1
    let is_first_epoch_block =
        parent_block_epoch != proposed_epoch && proposed_epoch >= staking_activation - Epoch(1);
    let is_genesis_block =
        proposed_seq_num == GENESIS_SEQ_NUM + SeqNum(1) && staking_activation == Epoch(2);
    let generate_epoch_change_txn = is_first_epoch_block || is_genesis_block;
    if generate_epoch_change_txn {
        system_calls.push(SystemCall::StakingContractCall(
            StakingContractCall::EpochChange {
                new_epoch: proposed_epoch,
            },
        ));
    }

    // If staking activates in Epoch N, generate reward transactions
    // starting at the first block in Epoch N
    let generate_reward_txn = proposed_epoch >= staking_activation;
    if generate_reward_txn {
        let block_reward_mon = chain_config.get_block_reward_mon(proposed_epoch);
        let block_reward = U256::from(StakingContractCall::MON) * U256::from(block_reward_mon);

        system_calls.push(SystemCall::StakingContractCall(
            StakingContractCall::Reward {
                block_author_address,
                block_reward,
            },
        ));
    }

    // Meritium (M6): PoAW Agent rewards are orthogonal to Monad staking.
    // The proposal generator (monad-state / consensus hook) is responsible
    // for supplying a pre-computed reward list via
    // `SystemTransactionGenerator::generate_system_transactions_with_agent_rewards`.
    // `generate_system_calls` intentionally does NOT query the PoAW engine
    // here — that would couple the system-calls crate to a chain-level
    // dependency. Agent rewards are appended by the caller.

    system_calls
}

/// Meritium (M6): convert a pre-scored batch of PoAW reward entries into
/// `SystemCall`s. Decoupled from [`generate_system_calls`] so the scoring
/// logic (`chain/poaw-engine`) stays out of this crate.
///
/// Callers (monad-state consensus proposal path) invoke this after
/// computing rewards from the Agent state partition snapshot for the
/// proposed block.
fn generate_meritium_agent_rewards(
    rewards: impl IntoIterator<Item = agent_reward_contract::AgentRewardEntry>,
) -> Vec<SystemCall> {
    rewards
        .into_iter()
        .map(|entry| SystemCall::AgentRewardCall(AgentRewardCall::Reward(entry)))
        .collect()
}

/// Meritium (L4): convert a VRF-selected batch of audit targets into
/// `SystemCall`s. Empty vec outside audit-boundary blocks.
///
/// The caller (monad-state consensus proposal path) is responsible for
/// running the VRF over the public epoch seed and filtering candidate
/// agents to the ~3% audit ratio. This function only packages the result.
fn generate_meritium_agent_audits(
    audits: impl IntoIterator<Item = agent_audit_contract::AgentAuditEntry>,
) -> Vec<SystemCall> {
    audits
        .into_iter()
        .map(|entry| SystemCall::AgentAuditCall(AgentAuditCall::Scheduled(entry)))
        .collect()
}

/// Meritium (L4): convert a list of M-of-N verified task results into
/// `SystemCall`s. Caller owns the off-chain signature aggregation;
/// validators re-derive the same list from the verifier signatures
/// stored on TaskMarket / AgentRegistry contracts.
fn generate_meritium_agent_verifications(
    verifications: impl IntoIterator<
        Item = agent_verification_contract::AgentVerificationEntry,
    >,
) -> Vec<SystemCall> {
    verifications
        .into_iter()
        .map(|entry| {
            SystemCall::AgentVerificationCall(AgentVerificationCall::Verified(entry))
        })
        .collect()
}

/// Meritium (M5, B1): convert AgentRegistry.sol storage deltas into
/// `SystemCall`s. The caller (proposer) reads the registry at parent
/// block height and emits one entry per active agent. Validators
/// re-derive the same list from the same storage and refuse blocks
/// whose 0x1004 set doesn't match.
fn generate_meritium_agent_registrations(
    registrations: impl IntoIterator<
        Item = agent_registration_contract::AgentRegistrationEntry,
    >,
) -> Vec<SystemCall> {
    registrations
        .into_iter()
        .map(|entry| {
            SystemCall::AgentRegistrationCall(AgentRegistrationCall::Register(entry))
        })
        .collect()
}

#[derive(Clone, Debug)]
pub struct SystemTransactionGenerator;

impl SystemTransactionGenerator {
    // Used by a round leader to generate system calls for the proposing block
    pub fn generate_system_transactions<CCT, CRT>(
        proposed_seq_num: SeqNum,
        proposed_epoch: Epoch,
        parent_block_epoch: Epoch,
        block_author: Address,
        next_system_txn_nonce: u64,
        chain_config: &CCT,
    ) -> Vec<SystemTransaction>
    where
        CCT: ChainConfig<CRT>,
        CRT: ChainRevision,
    {
        // Delegate to the Meritium-aware variant with an empty reward list.
        // Existing Monad call sites pass through unchanged.
        Self::generate_system_transactions_with_agent_rewards::<CCT, CRT, _>(
            proposed_seq_num,
            proposed_epoch,
            parent_block_epoch,
            block_author,
            next_system_txn_nonce,
            chain_config,
            std::iter::empty(),
        )
    }

    /// Meritium (M6): generate the full ordered list of system transactions
    /// for a proposed block, including any PoAW Agent reward credits.
    ///
    /// Ordering is: Monad staking system calls first (snapshot / epoch
    /// change / block reward), then Meritium Agent rewards. Nonces are
    /// assigned sequentially starting from `next_system_txn_nonce`.
    pub fn generate_system_transactions_with_agent_rewards<CCT, CRT, I>(
        proposed_seq_num: SeqNum,
        proposed_epoch: Epoch,
        parent_block_epoch: Epoch,
        block_author: Address,
        next_system_txn_nonce: u64,
        chain_config: &CCT,
        agent_rewards: I,
    ) -> Vec<SystemTransaction>
    where
        CCT: ChainConfig<CRT>,
        CRT: ChainRevision,
        I: IntoIterator<Item = agent_reward_contract::AgentRewardEntry>,
    {
        Self::generate_system_transactions_with_meritium_extras::<CCT, CRT, _, _>(
            proposed_seq_num,
            proposed_epoch,
            parent_block_epoch,
            block_author,
            next_system_txn_nonce,
            chain_config,
            agent_rewards,
            std::iter::empty(),
        )
    }

    /// Meritium (L4 + M6) two-arg variant — kept for convenience and
    /// historical callers. New code should use [`Self::generate_system_transactions_with_meritium_bundle`]
    /// to also include task verifications and agent registrations.
    pub fn generate_system_transactions_with_meritium_extras<CCT, CRT, IR, IA>(
        proposed_seq_num: SeqNum,
        proposed_epoch: Epoch,
        parent_block_epoch: Epoch,
        block_author: Address,
        next_system_txn_nonce: u64,
        chain_config: &CCT,
        agent_rewards: IR,
        agent_audits: IA,
    ) -> Vec<SystemTransaction>
    where
        CCT: ChainConfig<CRT>,
        CRT: ChainRevision,
        IR: IntoIterator<Item = agent_reward_contract::AgentRewardEntry>,
        IA: IntoIterator<Item = agent_audit_contract::AgentAuditEntry>,
    {
        Self::generate_system_transactions_with_meritium_bundle::<CCT, CRT, _, _, _, _>(
            proposed_seq_num,
            proposed_epoch,
            parent_block_epoch,
            block_author,
            next_system_txn_nonce,
            chain_config,
            agent_rewards,
            agent_audits,
            std::iter::empty(),
            std::iter::empty::<agent_registration_contract::AgentRegistrationEntry>(),
        )
    }

    /// Meritium full bundle (L4 + M5 + M6): generates every system
    /// transaction type in deterministic order:
    ///   1. Monad staking calls (snapshot / epoch change / staking reward)
    ///   2. Meritium PoAW Agent rewards (M6)
    ///   3. Meritium VRF Agent audits (L4)
    ///   4. Meritium multi-Agent task verifications (L4)
    ///   5. Meritium AgentRegistry sync (M5, B1) — emits 0x1004 system
    ///      txs that update AgentStateTable (read by 0x0101 precompile)
    ///
    /// Nonces sequential from `next_system_txn_nonce`. Every input
    /// stream MUST be deterministic per block context — proposers and
    /// validators run identical inputs and reach byte-identical outputs.
    pub fn generate_system_transactions_with_meritium_bundle<
        CCT,
        CRT,
        IR,
        IA,
        IV,
        IReg,
    >(
        proposed_seq_num: SeqNum,
        proposed_epoch: Epoch,
        parent_block_epoch: Epoch,
        block_author: Address,
        mut next_system_txn_nonce: u64,
        chain_config: &CCT,
        agent_rewards: IR,
        agent_audits: IA,
        agent_verifications: IV,
        agent_registrations: IReg,
    ) -> Vec<SystemTransaction>
    where
        CCT: ChainConfig<CRT>,
        CRT: ChainRevision,
        IR: IntoIterator<Item = agent_reward_contract::AgentRewardEntry>,
        IA: IntoIterator<Item = agent_audit_contract::AgentAuditEntry>,
        IV: IntoIterator<
            Item = agent_verification_contract::AgentVerificationEntry,
        >,
        IReg: IntoIterator<
            Item = agent_registration_contract::AgentRegistrationEntry,
        >,
    {
        let mut system_calls = generate_system_calls(
            proposed_seq_num,
            proposed_epoch,
            parent_block_epoch,
            block_author,
            chain_config,
        );
        system_calls.extend(generate_meritium_agent_rewards(agent_rewards));
        system_calls.extend(generate_meritium_agent_audits(agent_audits));
        system_calls.extend(generate_meritium_agent_verifications(agent_verifications));
        system_calls.extend(generate_meritium_agent_registrations(agent_registrations));

        system_calls
            .into_iter()
            .map(|sys_call| {
                let system_txn = sys_call
                    .into_signed_transaction(chain_config.chain_id(), next_system_txn_nonce);
                next_system_txn_nonce += 1;

                system_txn
            })
            .collect()
    }
}

#[cfg(test)]
mod meritium_integration_tests {
    use alloy_primitives::{Address, B256, U256};
    use monad_chain_config::MockChainConfig;
    use monad_types::{Epoch, SeqNum};

    use crate::{
        SystemTransaction, SystemTransactionGenerator,
        agent_reward_contract::AgentRewardEntry,
    };

    fn sample_rewards(n: usize) -> Vec<AgentRewardEntry> {
        (0..n)
            .map(|i| AgentRewardEntry {
                agent_id: B256::repeat_byte(0xA0 + i as u8),
                poaw_score: 500_000 + i as u64,
                reward_amount: U256::from(1_000_000_000_000_000_000u128)
                    * U256::from((i + 1) as u64),
            })
            .collect()
    }

    #[test]
    fn empty_agent_rewards_match_upstream_generator_output() {
        let cfg = MockChainConfig::DEFAULT;
        let via_upstream = SystemTransactionGenerator::generate_system_transactions(
            SeqNum(1),
            Epoch(1),
            Epoch(1),
            Address::ZERO,
            0,
            &cfg,
        );
        let via_meritium =
            SystemTransactionGenerator::generate_system_transactions_with_agent_rewards(
                SeqNum(1),
                Epoch(1),
                Epoch(1),
                Address::ZERO,
                0,
                &cfg,
                std::iter::empty(),
            );

        // Both flows produce the same count and kinds — Meritium with empty
        // rewards must be a strict no-op relative to upstream Monad.
        assert_eq!(via_upstream.len(), via_meritium.len());
        for (a, b) in via_upstream.iter().zip(via_meritium.iter()) {
            assert_eq!(
                std::mem::discriminant(a),
                std::mem::discriminant(b),
                "variant mismatch between upstream and Meritium no-reward paths"
            );
        }
    }

    #[test]
    fn agent_rewards_append_after_staking_calls_with_sequential_nonces() {
        let cfg = MockChainConfig::DEFAULT;
        let rewards = sample_rewards(3);

        let txs =
            SystemTransactionGenerator::generate_system_transactions_with_agent_rewards(
                SeqNum(1),
                Epoch(1),
                Epoch(1),
                Address::ZERO,
                100, // starting nonce
                &cfg,
                rewards.clone(),
            );

        // The tail three transactions must be Agent rewards, in order.
        let tail = &txs[txs.len() - 3..];
        for (i, tx) in tail.iter().enumerate() {
            assert!(
                matches!(tx, SystemTransaction::AgentRewardTransaction(_)),
                "expected Agent reward at tail position {}",
                i
            );
        }

        // Nonces are sequential and in order.
        let nonces: Vec<u64> = txs.iter().map(SystemTransaction::nonce).collect();
        for pair in nonces.windows(2) {
            assert_eq!(
                pair[1],
                pair[0] + 1,
                "nonces must be sequential; got {:?}",
                nonces
            );
        }
        assert_eq!(nonces[0], 100);
    }

    #[test]
    fn agent_reward_transaction_signer_is_system_sender() {
        let cfg = MockChainConfig::DEFAULT;
        let txs =
            SystemTransactionGenerator::generate_system_transactions_with_agent_rewards(
                SeqNum(1),
                Epoch(1),
                Epoch(1),
                Address::ZERO,
                0,
                &cfg,
                sample_rewards(1),
            );

        let agent_tx = txs
            .iter()
            .find(|t| matches!(t, SystemTransaction::AgentRewardTransaction(_)))
            .expect("expected at least one Agent reward");
        // signer() internally asserts == SYSTEM_SENDER_ETH_ADDRESS.
        let _ = agent_tx.signer();
    }
}

#[cfg(test)]
mod test_utils {
    use alloy_consensus::{SignableTransaction, TxEnvelope, TxLegacy, transaction::Recovered};
    use alloy_primitives::{Address, Bytes, TxKind};
    use alloy_signer::SignerSync;
    use alloy_signer_local::LocalSigner;

    use crate::{SYSTEM_SENDER_ETH_ADDRESS, SYSTEM_SENDER_PRIV_KEY};

    pub fn get_valid_system_transaction() -> TxLegacy {
        TxLegacy {
            chain_id: Some(1337),
            nonce: 0,
            gas_price: 0,
            gas_limit: 0,
            to: TxKind::Call(Address::new([0_u8; 20])),
            value: Default::default(),
            input: Bytes::new(),
        }
    }

    pub fn sign_with_system_sender(transaction: TxLegacy) -> Recovered<TxEnvelope> {
        let signature_hash = transaction.signature_hash();
        let local_signer = LocalSigner::from_bytes(&SYSTEM_SENDER_PRIV_KEY).unwrap();
        let signature = local_signer.sign_hash_sync(&signature_hash).unwrap();

        Recovered::new_unchecked(
            TxEnvelope::Legacy(transaction.into_signed(signature)),
            SYSTEM_SENDER_ETH_ADDRESS,
        )
    }
}
