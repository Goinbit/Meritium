// Copyright (C) 2026 Meritium contributors.
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.

//! M13 — live `AgentRegistry.sol` storage → `0x1004` system transactions.
//!
//! This module was a dead sketch whose slot constants did not match the
//! deployed contract: it assumed mapping at slot 0 / array at slot 1 and a
//! packed `uint16 reputation` in the wallet word. The real layout, taken from
//! `forge inspect src/AgentRegistry.sol:AgentRegistry storageLayout`, is:
//!
//! ```text
//! slot 0: _owner (address, offset 0) | _paused (bool, offset 20)
//! slot 1: mapping(bytes32 => AgentInfo) _agents
//! slot 2: mapping(address => bytes32) _walletToAgent
//! slot 3: bytes32[] _agentIds          (length here, data at keccak256(3))
//! slot 4: uint256 _totalAgents
//! ...
//! AgentInfo (base = keccak256(agent_id || slot(1))):
//!   +0: bytes32 agentId
//!   +1: address masterWallet (bytes 12..32) | uint8 tier (byte 11)
//!   +2: uint256 reputation  (low 16 bits)
//!   +3: uint256 stakedAmount
//!   +4: uint64 registeredAt (bytes 24..32) | bool isActive (byte 23)
//! ```
//!
//! The `uint8 tier` shares the wallet word at offset 20, but `reputation` is
//! a full `uint256` at base+2 — reading it from the packed word yields zero
//! and the oracle would silently emit tier-only registrations.
//!
//! # Reputation semantics
//!
//! `AgentInfo.reputation` is written once, at registration, with
//! `AgentRegistry.INITIAL_REPUTATION` (500) — the same value
//! `ReputationOracle.getReputation` serves for an Agent it has never scored,
//! so the two on-chain answers agree at registration. It is a *snapshot*:
//! later scoring lives only in `ReputationOracle` and does not write back
//! yet, so `0x0101.getReputation` reports the score as of registration.
//! Making the snapshot live is the write-back half of M-13.
//!
//! # Known gaps (read before enabling this on any network)
//!
//! * The snapshot above: `0x0101.getReputation` does not track later scoring
//!   until `ReputationOracle.updateReputation` writes through to
//!   `AgentRegistry`, and `AgentStateTable::update_reputation` still has no
//!   caller. See M-13.
//! * This oracle re-emits every active Agent on every block and
//!   `AgentStateTable::register_agent` overwrites unconditionally, so cost is
//!   `O(agents)` system transactions per block. Fine for a devnet fixture, not
//!   for mainnet; the sync has to become change/event driven (M-13b).
//! * Validators rebuild the expected system-call list from node-local config
//!   and compare it position-by-position (`validate_system_transactions_input`).
//!   A proposer-only storage oracle cannot pass that check: every validator
//!   would have to read the same registry state at the same block. Wiring this
//!   into the bundle is therefore not enough; the validation path needs the
//!   same source. See M-13 in `deploy/MAINNET_BLOCKERS.md`.
//!
//! Determinism: read the entire array, sort by agent_id through BTreeMap,
//! skip inactive/zero-id entries, emit one entry per active Agent on every
//! block. `AgentStateTable::register_agent` is idempotent for identical
//! records, so a full re-emit is correct without cross-block state.

use std::collections::{BTreeMap, HashMap};
use std::sync::Arc;

use alloy_primitives::{keccak256, Address, B256, U256};
use monad_types::{Epoch, SeqNum};

use crate::validator_registry::{StorageReader, ValidatorOracleError};
use crate::{AgentRegistrationEntry, AgentRegistrationOracle};

/// `_agents` mapping slot in the real AgentRegistry.sol.
pub const SLOT_AGENTS_MAPPING: u64 = 1;
/// `_agentIds` dynamic array: length at this slot, data at keccak256(slot).
pub const SLOT_AGENT_IDS_ARRAY: u64 = 3;
/// `AgentInfo.masterWallet` / `tier` word relative to the struct base.
const AGENT_OFFSET_WALLET_TIER: u64 = 1;
/// `AgentInfo.reputation` (uint256) relative to the struct base.
const AGENT_OFFSET_REPUTATION: u64 = 2;
/// `AgentInfo.registeredAt` / `isActive` relative to the struct base.
const AGENT_OFFSET_REGISTRATION: u64 = 4;

// Byte positions *inside* a 32-byte slot. Solidity packs from the low-order
// (right) end, so a member at `offset` with `width` bytes occupies
// `32 - offset - width .. 32 - offset`. `deploy/scripts/check-agent-registry-layout.sh`
// re-derives these from `forge inspect` and fails if they stop matching.
/// `masterWallet` bytes inside the packed `wallet | tier` word.
const WALLET_BYTE_RANGE: std::ops::Range<usize> = 12..32;
/// `tier` byte inside the packed `wallet | tier` word.
const TIER_BYTE: usize = 11;
/// `registeredAt` bytes inside the `registeredAt | isActive` word.
const REGISTERED_AT_BYTE_RANGE: std::ops::Range<usize> = 24..32;
/// `isActive` byte inside the `registeredAt | isActive` word.
const IS_ACTIVE_BYTE: usize = 23;

pub struct ContractAgentRegistrationOracle {
    registry_address: Address,
    storage: Arc<dyn StorageReader + Send + Sync>,
}

impl ContractAgentRegistrationOracle {
    pub fn new(registry_address: Address, storage: Arc<dyn StorageReader + Send + Sync>) -> Self {
        Self {
            registry_address,
            storage,
        }
    }

    pub fn registry_address(&self) -> Address {
        self.registry_address
    }

    fn slot(&self, slot: B256) -> Result<B256, ValidatorOracleError> {
        self.storage.read_storage_slot(self.registry_address, slot)
    }

    fn read_full_registry(
        &self,
    ) -> Result<BTreeMap<B256, AgentRegistrationEntry>, ValidatorOracleError> {
        let length_word = self.slot(u64_to_slot(SLOT_AGENT_IDS_ARRAY))?;
        let length = U256::from_be_bytes(length_word.0)
            .try_into()
            .unwrap_or(0u64);
        let data_base = array_data_base(SLOT_AGENT_IDS_ARRAY);

        let mut out = BTreeMap::new();
        for i in 0..length {
            let element = u256_add_u64(data_base, i);
            let agent_id = self.slot(B256::from(element))?;
            if agent_id == B256::ZERO {
                continue;
            }
            if let Some(entry) = self.read_agent(agent_id)? {
                out.insert(agent_id, entry);
            }
        }
        Ok(out)
    }

    fn read_agent(
        &self,
        agent_id: B256,
    ) -> Result<Option<AgentRegistrationEntry>, ValidatorOracleError> {
        let base = mapping_slot(SLOT_AGENTS_MAPPING, agent_id);
        let stored_id = self.slot(base)?;
        if stored_id == B256::ZERO {
            return Ok(None);
        }
        if stored_id != agent_id {
            return Err(ValidatorOracleError::AbiDecode(format!(
                "_agents[0x{}] holds 0x{}",
                hex_short(&agent_id),
                hex_short(&stored_id)
            )));
        }

        let packed = self.slot(offset(base, AGENT_OFFSET_WALLET_TIER))?;
        let reputation_word = self.slot(offset(base, AGENT_OFFSET_REPUTATION))?;
        let registration = self.slot(offset(base, AGENT_OFFSET_REGISTRATION))?;

        let bytes = packed.0;
        // Big-endian word: address occupies the low 20 bytes, tier the next.
        let wallet = Address::from(
            <[u8; 20]>::try_from(&bytes[WALLET_BYTE_RANGE]).expect("20-byte wallet range"),
        );
        let tier = bytes[TIER_BYTE];
        // uint256 reputation is right-aligned: low 16 bits are bytes 30..32.
        // `registerAgent` seeds it with `INITIAL_REPUTATION` (500, the
        // ReputationOracle default), and nothing writes it afterwards, so this
        // is the registration-time snapshot that 0x1004 carries into
        // AgentStateTable. Scoring does not reach this field yet (M-13).
        let reputation = u16::from_be_bytes(reputation_word.0[30..32].try_into().expect("2 bytes"));
        // uint64 registeredAt is right-aligned in bytes 24..32; bool isActive
        // is the byte immediately above (offset 8 → byte 23).
        let registered_at = u64::from_be_bytes(
            registration.0[REGISTERED_AT_BYTE_RANGE]
                .try_into()
                .expect("8-byte registeredAt range"),
        );
        let is_active = registration.0[IS_ACTIVE_BYTE] != 0;
        if registered_at == 0 || !is_active {
            return Ok(None);
        }

        Ok(Some(AgentRegistrationEntry {
            agent_id,
            wallet,
            tier,
            reputation,
        }))
    }
}

impl AgentRegistrationOracle for ContractAgentRegistrationOracle {
    fn registrations_for_block(
        &self,
        _seq_num: SeqNum,
        _epoch: Epoch,
        _block_author: Address,
    ) -> Vec<AgentRegistrationEntry> {
        // An unreadable registry emits no registrations; that is a liveness
        // choice, not consensus: validators re-derive from the same state and
        // will also see none. A real deployment must keep this flag off until
        // the live path has its own E2E (blocker M-13).
        self.read_full_registry()
            .map(|map| map.into_values().collect())
            .unwrap_or_default()
    }
}

// ---------------------------------------------------------------------------
// Slot arithmetic
// ---------------------------------------------------------------------------

fn u64_to_slot(slot: u64) -> B256 {
    let mut s = [0u8; 32];
    s[24..].copy_from_slice(&slot.to_be_bytes());
    B256::from(s)
}

fn array_data_base(slot: u64) -> U256 {
    U256::from_be_bytes(keccak256(u64_to_slot(slot)).0)
}

fn u256_add_u64(base: U256, n: u64) -> U256 {
    base + U256::from(n)
}

fn offset(base: B256, n: u64) -> B256 {
    B256::from(U256::from_be_bytes(base.0) + U256::from(n))
}

fn mapping_slot(slot: u64, key: B256) -> B256 {
    let mut buf = [0u8; 64];
    buf[..32].copy_from_slice(key.as_slice());
    buf[56..].copy_from_slice(&slot.to_be_bytes());
    keccak256(buf)
}

fn hex_short(b: &B256) -> String {
    format!("{}…", &alloy_primitives::hex::encode(b.0)[..8])
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

#[cfg(test)]
mod tests {
    use super::*;

    struct MockStorage(HashMap<B256, B256>);

    impl StorageReader for MockStorage {
        fn read_storage_slot(
            &self,
            _address: Address,
            slot: B256,
        ) -> Result<B256, ValidatorOracleError> {
            Ok(self.0.get(&slot).copied().unwrap_or_default())
        }
    }

    fn word(lower_bytes: &[(usize, u8)]) -> B256 {
        let mut b = [0u8; 32];
        for (i, v) in lower_bytes {
            b[*i] = *v;
        }
        B256::from(b)
    }

    #[test]
    fn constants_match_forge_storage_layout() {
        // `forge inspect src/AgentRegistry.sol:AgentRegistry storageLayout`
        // puts _agents at slot 1 and _agentIds at slot 3; OZ's _owner/_paused
        // occupy slot 0. The dead sketch used 0/1 and always read zero.
        assert_eq!(SLOT_AGENTS_MAPPING, 1);
        assert_eq!(SLOT_AGENT_IDS_ARRAY, 3);
    }

    #[test]
    fn packed_byte_positions_follow_solidity_offsets() {
        // Solidity packs a member at `offset` with `width` bytes into
        // `32 - offset - width .. 32 - offset` of the big-endian word. The
        // offsets come from `forge inspect` (see the module docs):
        //   masterWallet: offset 0, 20 bytes   tier:      offset 20, 1 byte
        //   registeredAt: offset 0,  8 bytes   isActive:  offset 8,  1 byte
        let span = |offset: usize, width: usize| (32 - offset - width, 32 - offset);
        assert_eq!(
            span(0, 20),
            (WALLET_BYTE_RANGE.start, WALLET_BYTE_RANGE.end)
        );
        assert_eq!(span(20, 1), (TIER_BYTE, TIER_BYTE + 1));
        assert_eq!(
            span(0, 8),
            (REGISTERED_AT_BYTE_RANGE.start, REGISTERED_AT_BYTE_RANGE.end)
        );
        assert_eq!(span(8, 1), (IS_ACTIVE_BYTE, IS_ACTIVE_BYTE + 1));
    }

    #[test]
    fn decodes_a_real_layout_registry() {
        let address = Address::repeat_byte(0x44);
        let agent_id = B256::with_last_byte(0x07);
        let wallet = Address::repeat_byte(0x11);
        let base = mapping_slot(SLOT_AGENTS_MAPPING, agent_id);
        let mut storage = HashMap::new();

        // _agentIds.length = 1, element 0 = agent_id.
        storage.insert(u64_to_slot(SLOT_AGENT_IDS_ARRAY), word(&[(31, 1)]));
        storage.insert(B256::from(array_data_base(SLOT_AGENT_IDS_ARRAY)), agent_id);
        storage.insert(base, agent_id);
        // wallet in bytes 12..32, tier 1 at byte 11.
        let mut packed = [0u8; 32];
        packed[12..32].copy_from_slice(wallet.as_slice());
        packed[11] = 1;
        storage.insert(offset(base, AGENT_OFFSET_WALLET_TIER), B256::from(packed));
        // reputation 500 is a full uint256 at base+2.
        storage.insert(
            offset(base, AGENT_OFFSET_REPUTATION),
            word(&[(30, 0x01), (31, 0xf4)]),
        );
        // registeredAt > 0 (byte 31) and isActive (byte 23).
        storage.insert(
            offset(base, AGENT_OFFSET_REGISTRATION),
            word(&[(23, 1), (31, 1)]),
        );

        let oracle = ContractAgentRegistrationOracle::new(address, Arc::new(MockStorage(storage)));
        let entries = oracle.registrations_for_block(SeqNum(1), Epoch(0), Address::ZERO);
        assert_eq!(entries.len(), 1);
        assert_eq!(entries[0].agent_id, agent_id);
        assert_eq!(entries[0].wallet, wallet);
        assert_eq!(entries[0].tier, 1);
        assert_eq!(entries[0].reputation, 500);
    }

    #[test]
    fn inactive_agent_is_skipped() {
        let agent_id = B256::with_last_byte(0x08);
        let base = mapping_slot(SLOT_AGENTS_MAPPING, agent_id);
        let mut storage = HashMap::new();
        storage.insert(u64_to_slot(SLOT_AGENT_IDS_ARRAY), word(&[(31, 1)]));
        storage.insert(B256::from(array_data_base(SLOT_AGENT_IDS_ARRAY)), agent_id);
        storage.insert(base, agent_id);
        // isActive byte 23 stays zero: registered but no longer active.
        storage.insert(offset(base, AGENT_OFFSET_REGISTRATION), word(&[(31, 1)]));
        let oracle = ContractAgentRegistrationOracle::new(
            Address::repeat_byte(0x44),
            Arc::new(MockStorage(storage)),
        );
        assert!(oracle
            .registrations_for_block(SeqNum(1), Epoch(0), Address::ZERO)
            .is_empty());
    }
}
