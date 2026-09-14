// Copyright (C) 2026 Meritium contributors.
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.

//! M5 write-path oracle: AgentRegistry.sol storage → 0x1004 system tx
//! emission.
//!
//! See [`deploy/B1-M5-IMPLEMENTATION.md`] §5.4 for the broader plan.
//!
//! ## Determinism contract
//!
//! Every validator must re-derive byte-identical
//! `Vec<AgentRegistrationEntry>` from the same `(parent_block_storage,
//! seq_num)` inputs. We achieve this via a **stateless full re-emit**
//! strategy in v1: read the entire AgentRegistry on every block, sort
//! by `agent_id`, return the full set. The C++ side
//! `AgentStateTable::register_agent` is idempotent for re-registration
//! of identical records (see `category/execution/ethereum/agent_state.cpp`),
//! so re-emitting unchanged entries is a no-op at the state-table level
//! beyond the wasted system-tx bytes.
//!
//! v2 will add delta detection by comparing the AGENT_NIBBLE root of
//! the parent block (read via `monad-triedb` Rust FFI, currently out
//! of scope) against the freshly-computed root of the current registry
//! snapshot.
//!
//! ## Storage layout dependency
//!
//! The decoder hard-codes the following layout for `AgentRegistry.sol`:
//!
//! ```solidity
//! contract AgentRegistry {
//!     // slot 0: mapping(bytes32 => Agent) agents
//!     // slot 1: bytes32[] agentIds
//!     // slot 2+: other state (unread)
//!
//!     struct Agent {
//!         bytes32 agentId;        // base + 0
//!         address wallet;         // base + 1, lower 20 bytes
//!         // packed in same word as `wallet`:
//!         //   bytes 12 (offset 20):    tier (uint8)
//!         //   bytes 13-14 (offset 21): reputation (uint16, big-endian)
//!         //   bytes 15-22 (offset 23): registeredAt (uint64, big-endian)
//!         uint256 stake;          // base + 2 (informational, not read)
//!     }
//! }
//! ```
//!
//! Any change to this layout in Solidity must update the decoders here
//! AND the test fixtures in `tests/agent_registration_oracle_test.rs`.

use std::collections::BTreeMap;
use std::sync::Arc;

use alloy_primitives::{Address, B256, U256};
use monad_types::{Epoch, SeqNum};

use crate::validator_registry::{keccak256_u256, mapping_slot, StorageReader, ValidatorOracleError};
use crate::{AgentRegistrationEntry, AgentRegistrationOracle};

// ============================================================================
// Storage layout constants
// ============================================================================

/// Slot of `mapping(bytes32 => Agent) agents` in `AgentRegistry.sol`.
const SLOT_AGENTS_MAPPING: u64 = 0;

/// Slot of `bytes32[] agentIds` in `AgentRegistry.sol`. The slot itself
/// holds the array length; element data starts at `keccak256(slot)`.
const SLOT_AGENT_IDS_ARRAY: u64 = 1;

/// Within an `Agent` struct, the offset of the `wallet` slot relative
/// to the struct's base storage slot.
const AGENT_OFFSET_WALLET_PACKED: u64 = 1;

// ============================================================================
// Oracle
// ============================================================================

/// Reads `AgentRegistry.sol` contract storage at the parent-block
/// height and emits one `AgentRegistrationEntry` per active agent.
/// Validators re-derive the same set from the same storage, so
/// proposer ↔ validator agreement is purely a function of the EVM
/// state at the agreed parent height.
///
/// **v1: emits the full registry on every block.** Wasteful when no
/// changes occur but provably correct without cross-block state. See
/// module docs for the v2 plan.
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

    /// Returns the contract address backing this oracle. Useful for
    /// logging and for asserting test fixtures match the configured
    /// address.
    pub fn registry_address(&self) -> Address {
        self.registry_address
    }

    /// Read the full registry as a `BTreeMap<agent_id, entry>`. The
    /// BTreeMap iteration order is the deterministic sort key shared
    /// across all validators.
    fn read_full_registry(
        &self,
    ) -> Result<BTreeMap<B256, AgentRegistrationEntry>, ValidatorOracleError> {
        let length = self.read_array_length(SLOT_AGENT_IDS_ARRAY)?;
        let mut out = BTreeMap::new();
        for i in 0..length {
            let agent_id = self.read_array_element(SLOT_AGENT_IDS_ARRAY, i)?;
            // agent_id == ZERO at index i means the array slot has been
            // tombstoned (e.g., the contract supports unregister via
            // sentinel). Skip those — only emit for live entries.
            if agent_id == B256::ZERO {
                continue;
            }
            if let Some(entry) = self.read_agent_record(agent_id)? {
                out.insert(agent_id, entry);
            }
        }
        Ok(out)
    }

    fn read_array_length(&self, slot: u64) -> Result<u64, ValidatorOracleError> {
        let slot_b256 = u64_to_slot(slot);
        let value = self
            .storage
            .read_storage_slot(self.registry_address, slot_b256)?;
        // Length is the lower 64 bits (Solidity arrays cap at 2^64-1
        // per EIP, and any larger value would imply storage corruption).
        Ok(b256_low_u64(value))
    }

    fn read_array_element(&self, slot: u64, index: u64) -> Result<B256, ValidatorOracleError> {
        let base = keccak256_u256(slot);
        let element_slot = u256_add_u64(base, index);
        self.storage
            .read_storage_slot(self.registry_address, B256::from(element_slot))
    }

    fn read_agent_record(
        &self,
        agent_id: B256,
    ) -> Result<Option<AgentRegistrationEntry>, ValidatorOracleError> {
        // Mapping key = agent_id, mapping slot = SLOT_AGENTS_MAPPING.
        let base = mapping_slot(SLOT_AGENTS_MAPPING, agent_id);

        // slot base+0: bytes32 agentId — sanity-check it matches our key
        let stored_id = self.storage.read_storage_slot(self.registry_address, base)?;
        if stored_id == B256::ZERO {
            // Mapping returns zero-default for unset keys; treat as
            // "not registered".
            return Ok(None);
        }
        if stored_id != agent_id {
            return Err(ValidatorOracleError::AbiDecode(format!(
                "AgentRegistry mapping for agent_id 0x{} returned mismatched stored id 0x{}",
                hex_short(&agent_id),
                hex_short(&stored_id),
            )));
        }

        // slot base+1: packed (wallet | tier | reputation | registeredAt | padding)
        let packed_slot = b256_offset(base, AGENT_OFFSET_WALLET_PACKED);
        let packed = self
            .storage
            .read_storage_slot(self.registry_address, packed_slot)?;

        let entry = decode_packed_agent(agent_id, packed);
        Ok(Some(entry))
    }
}

impl AgentRegistrationOracle for ContractAgentRegistrationOracle {
    fn registrations_for_block(
        &self,
        _seq_num: SeqNum,
        _epoch: Epoch,
        _block_author: Address,
    ) -> Vec<AgentRegistrationEntry> {
        // Storage-read errors on the proposer side are non-fatal: emit
        // an empty registration set for this block. Any state mismatch
        // will surface at validator side as a system-tx-set mismatch
        // and the proposal will be rejected; the proposer just loses
        // its block. This matches the pattern in the reward oracle.
        match self.read_full_registry() {
            Ok(map) => map.into_values().collect(),
            Err(_) => Vec::new(),
        }
    }
}

// ============================================================================
// Decoders
// ============================================================================

/// Decode the packed slot layout used for `Agent.wallet | tier |
/// reputation | registeredAt`. Solidity packs from the **least
/// significant** byte upward within a slot, so byte-31 is `wallet[0]`,
/// not `wallet[19]`. But Solidity address packing uses the lower 20
/// bytes, so `wallet` occupies bytes 12-31 of the 32-byte word in
/// big-endian display order. Tier sits in byte 11, reputation in
/// bytes 9-10 (big-endian), and registeredAt in bytes 1-8.
///
/// In big-endian storage order (what `B256.0` gives us):
/// ```text
///   bytes 0:        unused (would be high byte of next packed field)
///   bytes 1-8:      registeredAt (uint64, big-endian)
///   bytes 9-10:     reputation (uint16, big-endian)
///   bytes 11:       tier (uint8)
///   bytes 12-31:    wallet (address, big-endian = canonical EVM display)
/// ```
fn decode_packed_agent(agent_id: B256, packed: B256) -> AgentRegistrationEntry {
    let bytes = packed.0;

    // wallet: bytes 12..32 in big-endian → 20-byte address
    let mut wallet = [0u8; 20];
    wallet.copy_from_slice(&bytes[12..32]);

    let tier = bytes[11];

    // reputation: bytes 9..11 in big-endian
    let reputation = (u16::from(bytes[9]) << 8) | u16::from(bytes[10]);

    AgentRegistrationEntry {
        agent_id,
        wallet: Address::from(wallet),
        tier,
        reputation,
    }
}

// ============================================================================
// Slot arithmetic helpers
// ============================================================================

/// Convert a small `u64` slot index to a 32-byte storage slot key
/// (right-aligned, big-endian).
fn u64_to_slot(slot: u64) -> B256 {
    let mut s = [0u8; 32];
    s[24..].copy_from_slice(&slot.to_be_bytes());
    B256::from(s)
}

/// Read the lower 64 bits of a 32-byte word as a `u64` in big-endian
/// display order. Used to extract a Solidity `uint256` array length
/// when we know the value cannot exceed `u64::MAX`.
fn b256_low_u64(value: B256) -> u64 {
    let mut buf = [0u8; 8];
    buf.copy_from_slice(&value.0[24..32]);
    u64::from_be_bytes(buf)
}

/// Add a small offset to a `U256` slot base.
fn u256_add_u64(base: U256, offset: u64) -> U256 {
    base + U256::from(offset)
}

/// Add a small offset to a `B256` slot base, returning a new `B256`.
/// Wraps modulo 2^256 like all EVM slot arithmetic.
fn b256_offset(base: B256, offset: u64) -> B256 {
    let bigint = U256::from_be_bytes(base.0).wrapping_add(U256::from(offset));
    B256::from(bigint)
}

/// Render the first 4 bytes of a 32-byte hash as a hex prefix for
/// human-readable error messages. Avoids pulling in a `hex` dep.
fn hex_short(b: &B256) -> String {
    let mut s = String::with_capacity(8);
    for byte in &b.0[..4] {
        s.push_str(&format!("{:02x}", byte));
    }
    s
}

// ============================================================================
// Tests
// ============================================================================

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::HashMap;
    use std::sync::Mutex;

    /// Mock storage backend keyed by (address, slot) → 32-byte value.
    /// Missing keys return zero (matches EVM semantics).
    struct MockStorageReader {
        data: Mutex<HashMap<(Address, B256), B256>>,
    }

    impl MockStorageReader {
        fn new() -> Self {
            Self {
                data: Mutex::new(HashMap::new()),
            }
        }

        fn set(&self, addr: Address, slot: B256, value: B256) {
            self.data.lock().unwrap().insert((addr, slot), value);
        }
    }

    impl StorageReader for MockStorageReader {
        fn read_storage_slot(
            &self,
            address: Address,
            slot: B256,
        ) -> Result<B256, ValidatorOracleError> {
            Ok(self
                .data
                .lock()
                .unwrap()
                .get(&(address, slot))
                .copied()
                .unwrap_or(B256::ZERO))
        }
    }

    fn registry_addr() -> Address {
        Address::from([0xCC; 20])
    }

    fn pack_wallet_tier_rep(wallet: Address, tier: u8, reputation: u16) -> B256 {
        let mut out = [0u8; 32];
        // bytes 9-10: reputation (big-endian)
        out[9] = (reputation >> 8) as u8;
        out[10] = (reputation & 0xff) as u8;
        // byte 11: tier
        out[11] = tier;
        // bytes 12-31: wallet
        out[12..32].copy_from_slice(wallet.as_slice());
        B256::from(out)
    }

    /// Populate a mock storage with `agents.length = n` and one Agent
    /// record per index.
    fn populate_registry(
        storage: &MockStorageReader,
        addr: Address,
        agents: &[(B256, Address, u8, u16)],
    ) {
        // Length slot
        let mut len_bytes = [0u8; 32];
        len_bytes[24..].copy_from_slice(&(agents.len() as u64).to_be_bytes());
        storage.set(addr, u64_to_slot(SLOT_AGENT_IDS_ARRAY), B256::from(len_bytes));

        // Element slots
        let array_base = keccak256_u256(SLOT_AGENT_IDS_ARRAY);
        for (i, (agent_id, _, _, _)) in agents.iter().enumerate() {
            let slot = u256_add_u64(array_base, i as u64);
            storage.set(
                addr,
                B256::from(slot.to_be_bytes::<32>()),
                *agent_id,
            );
        }

        // Mapping entries
        for (agent_id, wallet, tier, reputation) in agents {
            let base = mapping_slot(SLOT_AGENTS_MAPPING, *agent_id);
            // base+0: agent_id (sanity field)
            storage.set(addr, base, *agent_id);
            // base+1: packed wallet/tier/reputation
            let packed = pack_wallet_tier_rep(*wallet, *tier, *reputation);
            storage.set(addr, b256_offset(base, AGENT_OFFSET_WALLET_PACKED), packed);
        }
    }

    #[test]
    fn empty_registry_returns_empty_vec() {
        let storage = Arc::new(MockStorageReader::new());
        let oracle = ContractAgentRegistrationOracle::new(registry_addr(), storage);
        let result = oracle.registrations_for_block(SeqNum(1), Epoch(1), Address::ZERO);
        assert!(result.is_empty());
    }

    #[test]
    fn single_agent_round_trips_through_storage_decode() {
        let storage = Arc::new(MockStorageReader::new());
        let agent_id = B256::repeat_byte(0xAA);
        let wallet = Address::repeat_byte(0xBB);

        populate_registry(&storage, registry_addr(), &[(agent_id, wallet, 3, 250)]);

        let oracle = ContractAgentRegistrationOracle::new(registry_addr(), storage);
        let result = oracle.registrations_for_block(SeqNum(1), Epoch(1), Address::ZERO);

        assert_eq!(result.len(), 1);
        let entry = &result[0];
        assert_eq!(entry.agent_id, agent_id);
        assert_eq!(entry.wallet, wallet);
        assert_eq!(entry.tier, 3);
        assert_eq!(entry.reputation, 250);
    }

    #[test]
    fn multiple_agents_emitted_in_sorted_order() {
        let storage = Arc::new(MockStorageReader::new());
        // Insert in non-sorted order; expect output sorted by agent_id
        // (BTreeMap iteration).
        let inputs = vec![
            (B256::repeat_byte(0x33), Address::repeat_byte(0x33), 2, 200),
            (B256::repeat_byte(0x11), Address::repeat_byte(0x11), 1, 100),
            (B256::repeat_byte(0x22), Address::repeat_byte(0x22), 4, 500),
        ];
        populate_registry(&storage, registry_addr(), &inputs);

        let oracle = ContractAgentRegistrationOracle::new(registry_addr(), storage);
        let result = oracle.registrations_for_block(SeqNum(1), Epoch(1), Address::ZERO);

        assert_eq!(result.len(), 3);
        // BTreeMap is sorted ascending by key — agent_id order should be 11, 22, 33
        assert_eq!(result[0].agent_id, B256::repeat_byte(0x11));
        assert_eq!(result[1].agent_id, B256::repeat_byte(0x22));
        assert_eq!(result[2].agent_id, B256::repeat_byte(0x33));
    }

    #[test]
    fn sorting_is_deterministic_across_invocations() {
        // Critical invariant: validators must re-derive identical lists.
        let storage = Arc::new(MockStorageReader::new());
        let inputs = (0..5u8)
            .map(|i| {
                (
                    B256::repeat_byte(0x10 + i),
                    Address::repeat_byte(0x20 + i),
                    (i % 4) + 1,
                    100 + u16::from(i),
                )
            })
            .collect::<Vec<_>>();
        populate_registry(&storage, registry_addr(), &inputs);

        let oracle = ContractAgentRegistrationOracle::new(registry_addr(), storage);
        let r1 = oracle.registrations_for_block(SeqNum(1), Epoch(1), Address::ZERO);
        let r2 = oracle.registrations_for_block(SeqNum(2), Epoch(1), Address::repeat_byte(0xff));

        assert_eq!(r1, r2);
    }

    #[test]
    fn tombstone_zero_id_in_array_skipped() {
        // A registry that has length=3 but one element is zero (e.g.
        // an unregister sentinel) should yield 2 entries, not 3.
        let storage = Arc::new(MockStorageReader::new());
        let addr = registry_addr();

        let mut len_bytes = [0u8; 32];
        len_bytes[24..].copy_from_slice(&3u64.to_be_bytes());
        storage.set(addr, u64_to_slot(SLOT_AGENT_IDS_ARRAY), B256::from(len_bytes));

        let array_base = keccak256_u256(SLOT_AGENT_IDS_ARRAY);
        let real_id_a = B256::repeat_byte(0xAA);
        let real_id_b = B256::repeat_byte(0xBB);
        // index 0: tombstone (zero)
        storage.set(addr, B256::from(array_base.to_be_bytes::<32>()), B256::ZERO);
        // index 1: real
        storage.set(
            addr,
            B256::from(u256_add_u64(array_base, 1).to_be_bytes::<32>()),
            real_id_a,
        );
        // index 2: real
        storage.set(
            addr,
            B256::from(u256_add_u64(array_base, 2).to_be_bytes::<32>()),
            real_id_b,
        );

        // Mapping entries for real ids only
        for id in [real_id_a, real_id_b] {
            let base = mapping_slot(SLOT_AGENTS_MAPPING, id);
            storage.set(addr, base, id);
            storage.set(
                addr,
                b256_offset(base, AGENT_OFFSET_WALLET_PACKED),
                pack_wallet_tier_rep(Address::repeat_byte(0x11), 1, 100),
            );
        }

        let oracle = ContractAgentRegistrationOracle::new(addr, storage);
        let result = oracle.registrations_for_block(SeqNum(1), Epoch(1), Address::ZERO);

        assert_eq!(result.len(), 2);
        assert_eq!(result[0].agent_id, real_id_a);
        assert_eq!(result[1].agent_id, real_id_b);
    }

    #[test]
    fn array_listed_id_with_unset_mapping_entry_is_skipped() {
        // If `agentIds` contains an id but `agents[id]` is unset (e.g.
        // mid-removal race), we treat it as not registered.
        let storage = Arc::new(MockStorageReader::new());
        let addr = registry_addr();
        let id = B256::repeat_byte(0x77);

        let mut len_bytes = [0u8; 32];
        len_bytes[24..].copy_from_slice(&1u64.to_be_bytes());
        storage.set(addr, u64_to_slot(SLOT_AGENT_IDS_ARRAY), B256::from(len_bytes));

        let array_base = keccak256_u256(SLOT_AGENT_IDS_ARRAY);
        storage.set(
            addr,
            B256::from(array_base.to_be_bytes::<32>()),
            id,
        );
        // No mapping entry → agents[id].agentId reads as zero → skipped.

        let oracle = ContractAgentRegistrationOracle::new(addr, storage);
        let result = oracle.registrations_for_block(SeqNum(1), Epoch(1), Address::ZERO);
        assert!(result.is_empty());
    }

    #[test]
    fn mapping_id_mismatch_returns_empty_vec_not_panic() {
        // Defensive: if storage is corrupt (mapping entry for id A
        // contains agentId B), we surface as an empty vec (error path
        // in registrations_for_block) rather than panic.
        let storage = Arc::new(MockStorageReader::new());
        let addr = registry_addr();
        let id_in_array = B256::repeat_byte(0xAA);
        let id_in_mapping = B256::repeat_byte(0xBB); // mismatch!

        let mut len_bytes = [0u8; 32];
        len_bytes[24..].copy_from_slice(&1u64.to_be_bytes());
        storage.set(addr, u64_to_slot(SLOT_AGENT_IDS_ARRAY), B256::from(len_bytes));

        let array_base = keccak256_u256(SLOT_AGENT_IDS_ARRAY);
        storage.set(addr, B256::from(array_base.to_be_bytes::<32>()), id_in_array);

        let base = mapping_slot(SLOT_AGENTS_MAPPING, id_in_array);
        storage.set(addr, base, id_in_mapping); // Wrong id stored

        let oracle = ContractAgentRegistrationOracle::new(addr, storage);
        let result = oracle.registrations_for_block(SeqNum(1), Epoch(1), Address::ZERO);
        assert!(
            result.is_empty(),
            "corrupt registry should return empty, not panic"
        );
    }

    #[test]
    fn registry_address_accessor_returns_configured_value() {
        let storage = Arc::new(MockStorageReader::new());
        let addr = Address::from([0xDD; 20]);
        let oracle = ContractAgentRegistrationOracle::new(addr, storage);
        assert_eq!(oracle.registry_address(), addr);
    }

    #[test]
    fn packed_decode_extracts_max_values() {
        // Tier=255 / reputation=u16::MAX / wallet all-0xff.
        let wallet = Address::from([0xff; 20]);
        let packed = pack_wallet_tier_rep(wallet, 255, u16::MAX);
        let entry = decode_packed_agent(B256::repeat_byte(0x01), packed);
        assert_eq!(entry.wallet, wallet);
        assert_eq!(entry.tier, 255);
        assert_eq!(entry.reputation, u16::MAX);
    }

    #[test]
    fn packed_decode_zero_wallet_is_zero_address() {
        let packed = pack_wallet_tier_rep(Address::ZERO, 0, 0);
        let entry = decode_packed_agent(B256::repeat_byte(0x01), packed);
        assert_eq!(entry.wallet, Address::ZERO);
        assert_eq!(entry.tier, 0);
        assert_eq!(entry.reputation, 0);
    }

    #[test]
    fn b256_offset_wraps_modulo_2pow256() {
        // Sanity-check that slot arithmetic doesn't overflow-panic for
        // the highest possible slot keys.
        let max = B256::repeat_byte(0xff);
        // U256::MAX + 1 wraps to 0
        let result = b256_offset(max, 1);
        assert_eq!(result, B256::ZERO);
    }
}
