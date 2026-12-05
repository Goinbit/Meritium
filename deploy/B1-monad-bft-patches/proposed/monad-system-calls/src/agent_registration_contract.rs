// Copyright (C) 2026 Meritium contributors.
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.

//! Meritium Agent registration system transactions (M5 write path, B1).
//!
//! Each block where the AgentRegistry.sol contract storage differs from
//! the AGENT_NIBBLE MPT subtree emits one or more system transactions
//! addressed to `AGENT_REGISTRATION_CONTRACT_ADDRESS` (0x1004). The C++
//! side `execute_system_transaction.cpp` consumes these and calls
//! `meritium::AgentStateTable::register_agent(...)`, which is then
//! persisted to the AGENT_NIBBLE MPT partition at block commit via
//! `runloop_monad.cpp`'s `export_to_commit(builder)` call.
//!
//! Together with `precompiles_agent.cpp` (the 0x0101 read precompile)
//! this closes the M5 write path:
//!
//! ```text
//!   AgentRegistry.sol storage (proposer reads)
//!         │
//!         ▼  ContractAgentRegistrationOracle::registrations_for_block
//!   Vec<AgentRegistrationEntry> (this module's `Register` variant payload)
//!         │
//!         ▼  AgentRegistrationCall::into_signed_transaction
//!   Recovered<TxEnvelope> (system tx)
//!         │
//!         ▼  monad-eth-txpool injects into proposed block
//!   Block-level system tx targeting 0x1004
//!         │
//!         ▼  C++ execute_system_transaction.cpp:204-225
//!   AgentStateTable::register_agent → MPT write at commit time
//!         │
//!         ▼  precompiles_agent.cpp:153
//!   0x0101 precompile reads return live data
//! ```
//!
//! Separate from `agent_reward_contract.rs` because:
//!   * different target contract (0x1004 vs 0x1001)
//!   * orthogonal lifecycle (agent registry mutations vs per-block PoAW
//!     reward credits)
//!   * narrower patch surface against upstream Monad code

use alloy_consensus::{Transaction, TxEnvelope, TxLegacy, transaction::Recovered};
use alloy_primitives::{Address, B256, Bytes, FixedBytes, TxKind, U256, hex};
use alloy_sol_types::SolValue;
use monad_eth_types::ValidatedTx;

use crate::{sign_with_system_sender, validator::SystemTransactionError};

/// Parameters for a single AgentRegistry mutation. Mirrors the
/// calldata layout consumed by the C++ 0x1004 handler at
/// `category/execution/monad/execute_system_transaction.cpp:204-225`.
///
/// `tier == 0` is the sentinel for "unregistered" — emit such an entry
/// to remove an agent from the AgentStateTable. Tiers 1..=4 correspond
/// to the staking tiers documented in CLAUDE.md §Tokenomics.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AgentRegistrationEntry {
    /// 32-byte Meritium Agent identifier — the primary key into
    /// AgentStateTable.
    pub agent_id: B256,
    /// EOA wallet that owns this agent (master-wallet binding from
    /// L7 Sub-Wallet design).
    pub wallet: Address,
    /// Staking tier (0=unregistered, 1=Tier1, 2=Tier2, 3=Tier3, 4=Tier4).
    pub tier: u8,
    /// PoAW reputation, 0..=500. Encoded as `uint16` in calldata to
    /// leave headroom for future range expansion.
    pub reputation: u16,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) enum AgentRegistrationCall {
    /// `syscallAgentRegister(bytes32 agentId, address wallet, uint8 tier, uint16 reputation)`
    Register(AgentRegistrationEntry),
}

impl AgentRegistrationCall {
    /// Contract that absorbs Agent registration system transactions.
    /// Slot 0x1004 sits next to 0x1000 (Monad staking) / 0x1001 (Agent
    /// reward) / 0x1002 (audit) / 0x1003 (verification) so the
    /// Meritium system-tx contract space is reserved as a contiguous
    /// block.
    pub const AGENT_REGISTRATION_CONTRACT_ADDRESS: Address =
        Address::new(hex!("0x0000000000000000000000000000000000001004"));

    /// `keccak256("syscallAgentRegister(bytes32,address,uint8,uint16)")[0..4]`.
    ///
    /// The constant is verified at test time against runtime Keccak in
    /// [`tests::selector_matches_signature`] — any ABI drift between
    /// the declared signature and this selector is caught on first
    /// `cargo test`.
    pub const AGENT_REGISTER_FUNCTION_SELECTOR: FixedBytes<4> =
        FixedBytes::new(hex!("0x6605749e"));

    /// Returns true iff the txn is addressed to the Agent registration
    /// contract and starts with a recognised Meritium system-call
    /// selector. Used by RPC and tx-pool to prevent user-initiated
    /// forgeries.
    pub fn is_restricted_agent_registration_contract_call(
        txn: &Recovered<TxEnvelope>,
    ) -> bool {
        if txn.to() != Some(Self::AGENT_REGISTRATION_CONTRACT_ADDRESS) {
            return false;
        }
        txn.input()
            .starts_with(Self::AGENT_REGISTER_FUNCTION_SELECTOR.as_slice())
    }

    /// Registration is value-less (no MTC moves on register/update/
    /// unregister — the wallet's stake comes from a separate
    /// AgentRegistry.sol stake() call that updates the user's nonce).
    fn get_transaction_value(&self) -> U256 {
        match self {
            Self::Register(_) => U256::ZERO,
        }
    }

    fn get_transaction_input(&self) -> Bytes {
        match self {
            Self::Register(entry) => [
                Self::AGENT_REGISTER_FUNCTION_SELECTOR.as_slice(),
                entry.agent_id.abi_encode().as_slice(),
                entry.wallet.abi_encode().as_slice(),
                // u8 and u16 don't have direct SolValue impls in this
                // alloy version, so promote to U256 (right-aligned in
                // a 32-byte ABI word, identical wire format).
                U256::from(entry.tier as u64).abi_encode().as_slice(),
                U256::from(entry.reputation as u64).abi_encode().as_slice(),
            ]
            .concat()
            .into(),
        }
    }

    pub fn as_legacy_transaction(&self, chain_id: u64, nonce: u64) -> TxLegacy {
        TxLegacy {
            chain_id: Some(chain_id),
            nonce,
            gas_price: 0,
            gas_limit: 0,
            to: TxKind::Call(Self::AGENT_REGISTRATION_CONTRACT_ADDRESS),
            value: self.get_transaction_value(),
            input: self.get_transaction_input(),
        }
    }

    pub fn into_signed_transaction(
        self,
        chain_id: u64,
        nonce: u64,
    ) -> AgentRegistrationTransaction {
        match self {
            Self::Register(_) => AgentRegistrationTransaction::Register(sign_with_system_sender(
                self.as_legacy_transaction(chain_id, nonce),
            )),
        }
    }

    pub fn validate_system_transaction_input(
        &self,
        system_txn: &ValidatedTx,
    ) -> Result<(), SystemTransactionError> {
        let to = system_txn.to();
        if to != Some(Self::AGENT_REGISTRATION_CONTRACT_ADDRESS) {
            return Err(SystemTransactionError::UnexpectedDestAddress {
                expected: Self::AGENT_REGISTRATION_CONTRACT_ADDRESS,
                actual: to,
            });
        }

        let input = system_txn.input();
        let value = system_txn.value();

        match self {
            Self::Register(_) => {
                let expected_input = self.get_transaction_input();
                if input != &expected_input {
                    return Err(SystemTransactionError::UnexpectedInput {
                        expected_input,
                        actual_input: input.clone(),
                    });
                }

                if value != U256::ZERO {
                    return Err(SystemTransactionError::UnexpectedValue {
                        expected_value: U256::ZERO,
                        actual_value: value,
                    });
                }
            }
        }

        Ok(())
    }
}

#[derive(Debug, Clone)]
pub enum AgentRegistrationTransaction {
    Register(Recovered<TxEnvelope>),
}

impl AgentRegistrationTransaction {
    pub fn into_inner(self) -> Recovered<TxEnvelope> {
        match self {
            Self::Register(txn) => txn,
        }
    }

    pub fn inner(&self) -> &Recovered<TxEnvelope> {
        match self {
            Self::Register(txn) => txn,
        }
    }
}

#[cfg(test)]
mod tests {
    use alloy_primitives::keccak256;

    use super::*;

    /// The `AGENT_REGISTER_FUNCTION_SELECTOR` constant is hand-written;
    /// this test prevents it from silently drifting from the function
    /// signature it purports to represent.
    #[test]
    fn selector_matches_signature() {
        let sig = b"syscallAgentRegister(bytes32,address,uint8,uint16)";
        let digest = keccak256(sig);
        let expected: [u8; 4] = [digest[0], digest[1], digest[2], digest[3]];
        assert_eq!(
            AgentRegistrationCall::AGENT_REGISTER_FUNCTION_SELECTOR.0,
            expected,
            "ABI signature and selector are out of sync — \
             compute keccak256(signature)[..4] and update the constant.",
        );
    }

    fn sample_entry() -> AgentRegistrationEntry {
        AgentRegistrationEntry {
            agent_id: B256::repeat_byte(0xAA),
            wallet: Address::repeat_byte(0xBB),
            tier: 3,
            reputation: 250,
        }
    }

    #[test]
    fn transaction_value_is_always_zero() {
        // Registration carries no MTC — stake transfer happens via a
        // separate user tx to AgentRegistry.sol.
        let call = AgentRegistrationCall::Register(sample_entry());
        assert_eq!(call.get_transaction_value(), U256::ZERO);
    }

    #[test]
    fn transaction_input_layout_matches_cpp_handler_guard() {
        let call = AgentRegistrationCall::Register(sample_entry());
        let input = call.get_transaction_input();
        // Layout: 4 (selector) + 32 (agent_id) + 32 (address ABI-padded)
        //       + 32 (uint8 ABI-padded) + 32 (uint16 ABI-padded) = 132 bytes.
        // C++ handler at execute_system_transaction.cpp:204 requires
        // `tx_.data.size() >= 132` — matches exactly.
        assert_eq!(input.len(), 132);
        assert_eq!(
            &input[..4],
            AgentRegistrationCall::AGENT_REGISTER_FUNCTION_SELECTOR.as_slice()
        );
        assert_eq!(&input[4..36], &[0xAAu8; 32]);
        // Address occupies last 20 bytes of the 32-byte ABI word
        // (left-padded with 12 zero bytes).
        assert_eq!(&input[36..48], &[0u8; 12]);
        assert_eq!(&input[48..68], &[0xBBu8; 20]);
        // tier=3: right-aligned in 32-byte word at offset 68..100
        assert_eq!(&input[68..99], &[0u8; 31]);
        assert_eq!(input[99], 3);
        // reputation=250 (0x00FA): right-aligned big-endian in last 2 bytes
        assert_eq!(&input[100..130], &[0u8; 30]);
        assert_eq!(input[130], 0x00);
        assert_eq!(input[131], 0xFA);
    }

    #[test]
    fn input_layout_with_max_values() {
        // Cover edge cases the C++ handler must accept: tier=4 (Tier4),
        // reputation=500 (the documented max).
        let entry = AgentRegistrationEntry {
            agent_id: B256::repeat_byte(0x77),
            wallet: Address::repeat_byte(0x99),
            tier: 4,
            reputation: 500,
        };
        let call = AgentRegistrationCall::Register(entry);
        let input = call.get_transaction_input();
        assert_eq!(input.len(), 132);
        assert_eq!(input[99], 4);
        // 500 = 0x01F4
        assert_eq!(input[130], 0x01);
        assert_eq!(input[131], 0xF4);
    }

    #[test]
    fn input_layout_with_unregister_sentinel() {
        // tier=0 + zero values: removes from AgentStateTable.
        let entry = AgentRegistrationEntry {
            agent_id: B256::repeat_byte(0x42),
            wallet: Address::ZERO,
            tier: 0,
            reputation: 0,
        };
        let call = AgentRegistrationCall::Register(entry);
        let input = call.get_transaction_input();
        assert_eq!(input.len(), 132);
        assert_eq!(input[99], 0);
        assert_eq!(input[130], 0);
        assert_eq!(input[131], 0);
    }

    #[test]
    fn as_legacy_transaction_sets_expected_fields() {
        let call = AgentRegistrationCall::Register(sample_entry());
        let txn = call.as_legacy_transaction(/*chain_id*/ 5_067_845, /*nonce*/ 7);

        assert_eq!(txn.chain_id, Some(5_067_845));
        assert_eq!(txn.nonce, 7);
        assert_eq!(txn.gas_price, 0);
        assert_eq!(txn.gas_limit, 0);
        assert_eq!(
            txn.to,
            TxKind::Call(AgentRegistrationCall::AGENT_REGISTRATION_CONTRACT_ADDRESS)
        );
        assert_eq!(txn.value, U256::ZERO);
    }

    #[test]
    fn into_signed_transaction_produces_register_variant() {
        let call = AgentRegistrationCall::Register(sample_entry());
        let signed = call.into_signed_transaction(5_067_845, 1);
        assert!(matches!(signed, AgentRegistrationTransaction::Register(_)));

        let inner = signed.inner();
        assert_eq!(inner.chain_id(), Some(5_067_845));
        assert_eq!(inner.nonce(), 1);
        assert_eq!(
            inner.to(),
            Some(AgentRegistrationCall::AGENT_REGISTRATION_CONTRACT_ADDRESS)
        );
        assert_eq!(inner.value(), U256::ZERO);
    }

    #[test]
    fn is_restricted_rejects_other_destinations() {
        let call = AgentRegistrationCall::Register(sample_entry());
        let mut txn = call.as_legacy_transaction(5_067_845, 0);
        txn.to = TxKind::Call(Address::ZERO);
        let signed = sign_with_system_sender(txn);
        assert!(
            !AgentRegistrationCall::is_restricted_agent_registration_contract_call(&signed)
        );
    }

    #[test]
    fn is_restricted_accepts_agent_registration_selector() {
        let call = AgentRegistrationCall::Register(sample_entry());
        let txn = call.as_legacy_transaction(5_067_845, 0);
        let signed = sign_with_system_sender(txn);
        assert!(
            AgentRegistrationCall::is_restricted_agent_registration_contract_call(&signed)
        );
    }

    #[test]
    fn is_restricted_rejects_unknown_selector() {
        // Correct address, wrong selector.
        let mut input = vec![0xde, 0xad, 0xbe, 0xef];
        input.extend_from_slice(&[0u8; 128]);
        let txn = TxLegacy {
            chain_id: Some(5_067_845),
            nonce: 0,
            gas_price: 0,
            gas_limit: 0,
            to: TxKind::Call(AgentRegistrationCall::AGENT_REGISTRATION_CONTRACT_ADDRESS),
            value: U256::ZERO,
            input: input.into(),
        };
        let signed = sign_with_system_sender(txn);
        assert!(
            !AgentRegistrationCall::is_restricted_agent_registration_contract_call(&signed)
        );
    }

    // Note: `validate_system_transaction_input` exercises a private
    // `ValidatedTx` constructor that is only reachable through the
    // upstream txpool path. End-to-end validation is covered by the
    // `meritium_integration_tests` module in `lib.rs`, which builds
    // a full bundle and replays it through the validator. The
    // structural unit tests above cover the calldata layout, value
    // semantics, and selector wiring — i.e. the entire surface of
    // `validate_system_transaction_input` apart from the
    // `ValidatedTx` adapter itself.
}
