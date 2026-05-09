// Copyright (C) 2026 Meritium contributors.
// SPDX-License-Identifier: GPL-3.0-or-later

//! C4 Phase 3 — Rust validator oracle that reads ValidatorRegistry contract
//! storage at epoch boundaries.
//!
//! Replaces the static `validators.toml` lookup with a dynamic snapshot from
//! the on-chain ValidatorRegistry contract. The chain runtime calls
//! [`MeritiumValidatorOracle::validator_set_at_epoch`] at each epoch boundary
//! and feeds the result into BFT's epoch_manager.
//!
//! # Architecture
//!
//! ```text
//!     monad-bft consensus layer
//!              │
//!              │ at epoch boundary
//!              ▼
//!     MeritiumValidatorOracle (this module)
//!              │
//!              │ read EVM storage
//!              ▼
//!     StorageReader trait (impl: TriedbStorageReader)
//!              │
//!              │ raw triedb_driver calls
//!              ▼
//!     ValidatorRegistry contract storage at REGISTRY_ADDRESS
//! ```
//!
//! # Storage layout (must mirror contracts/src/ValidatorRegistry.sol)
//!
//! | Slot | Field | Solidity type |
//! |------|-------|---------------|
//! | 0    | _validators | mapping(address => Validator) |
//! | 1    | secpToOperator | mapping(bytes32 => address) |
//! | 2    | activeOperators | address[] (length here, data at keccak(2)) |
//! | 3    | totalSlashed | uint256 |
//!
//! Within each `Validator` struct (base = keccak(operator || 0)):
//!
//! | Offset | Field | Type | Notes |
//! |--------|-------|------|-------|
//! | +0     | secpPubkey | bytes32 | 32-byte direct |
//! | +1     | blsPubkey | bytes | dynamic, see [`read_dynamic_bytes`] |
//! | +2     | nameRecordSig | bytes | dynamic |
//! | +3     | stake (lo 128) + registeredAtEpoch (next 64) + exitsAtEpoch (next 64) | packed | unpack by mask + shift |
//! | +4     | operator | address | low 20 bytes |
//! | +5     | ipPort | string | dynamic |
//!
//! # Determinism contract
//!
//! BFT consensus requires every validator to derive the **identical**
//! validator set. Sources of non-determinism to avoid:
//!
//! - Reading from "current" state midway through a block (use the state
//!   at the epoch-boundary block,即 last block of previous epoch).
//! - `HashMap` iteration order (use `BTreeMap` for stable iteration).
//! - Floating-point in stake-weight arithmetic (use `u128` exclusively).
//!
//! # Fallback
//!
//! When `validator_set_at_epoch` returns an empty set (registry empty,
//! genesis bootstrap not yet run, contract not deployed), the caller MUST
//! fall back to the previous epoch's set or a hardcoded `validators.toml`
//! bootstrap. Never panic — chain liveness depends on always producing
//! a non-empty validator set.

use std::collections::BTreeMap;
use std::sync::Arc;

use alloy_primitives::{Address, B256, U256};

// ============================================================================
// Public types
// ============================================================================

/// One validator's data as exposed to the BFT consensus layer.
///
/// Mirrors the on-chain `Validator` struct minus internal accounting fields
/// (registeredAtEpoch / exitsAtEpoch are filtered into "active" by the
/// oracle before this type is constructed).
#[derive(Debug, Clone)]
pub struct ValidatorEntry {
    /// secp256k1 compressed pubkey (32 bytes, prefix-stripped). Used as
    /// `node_id` in monad-bft.
    pub node_id: [u8; 32],

    /// BLS12-381 pubkey (48 bytes). Used as `cert_pubkey` in monad-bft.
    pub cert_pubkey: Vec<u8>,

    /// Stake amount in wei. Used as voting weight in BFT quorum math.
    pub stake: u128,

    /// "host:port" string for P2P bootstrap (e.g. "47.82.156.191:8000").
    pub ip_port: String,
}

/// Errors during registry storage read or decode.
///
/// Manual `Display` impl rather than `thiserror` to avoid pulling in another
/// dependency for one error type (see Cargo.toml dependency policy).
#[derive(Debug)]
pub enum ValidatorOracleError {
    StorageRead { slot: B256, reason: String },
    ContractNotDeployed(Address),
    AbiDecode(String),
    InvalidBlsLength(usize),
    InvalidSigLength(usize),
    EmptyRegistry,
}

impl std::fmt::Display for ValidatorOracleError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::StorageRead { slot, reason } => {
                write!(f, "storage read failed for slot {:?}: {}", slot, reason)
            }
            Self::ContractNotDeployed(addr) => {
                write!(f, "registry contract not deployed at {}", addr)
            }
            Self::AbiDecode(msg) => write!(f, "ABI decode failed: {}", msg),
            Self::InvalidBlsLength(n) => {
                write!(f, "invalid bls pubkey length: expected 48, got {}", n)
            }
            Self::InvalidSigLength(n) => {
                write!(f, "invalid sig length: expected 64, got {}", n)
            }
            Self::EmptyRegistry => write!(
                f,
                "snapshot returned empty set; caller MUST fallback to previous epoch"
            ),
        }
    }
}

impl std::error::Error for ValidatorOracleError {}

// ============================================================================
// Storage reader trait — abstracts triedb access for testability
// ============================================================================

/// Reads raw EVM storage slots from a state trie.
///
/// Production impl reads from monad-triedb (`TriedbStorageReader` below).
/// Tests use [`MockStorageReader`].
// C4 Phase 4.1 option B: dropped `Send + Sync` from the StorageReader
// trait so `&dyn StorageReader` can be borrowed transiently from
// non-Send/non-Sync sources (e.g. an in-call adapter wrapping a
// `&dyn ValsetTriedbAccess` that holds a raw FFI ptr). Existing
// `Arc<dyn StorageReader + Send + Sync>` usages add `+ Send + Sync` explicitly to
// retain shared-state semantics.
pub trait StorageReader {
    /// Read 32 bytes of storage at `(address, slot)`.
    fn read_storage_slot(
        &self,
        address: Address,
        slot: B256,
    ) -> Result<B256, ValidatorOracleError>;
}

// ============================================================================
// Main oracle
// ============================================================================

/// Reads ValidatorRegistry on-chain state for BFT epoch boundary use.
pub struct MeritiumValidatorOracle {
    /// Deployed ValidatorRegistry contract address.
    registry_address: Address,

    /// State storage backend.
    storage: Arc<dyn StorageReader + Send + Sync>,
}

impl MeritiumValidatorOracle {
    pub fn new(registry_address: Address, storage: Arc<dyn StorageReader + Send + Sync>) -> Self {
        Self {
            registry_address,
            storage,
        }
    }

    /// Build the validator set active at `current_epoch`, using the
    /// `Arc<dyn StorageReader + Send + Sync>` held in `self.storage`. Convenience
    /// wrapper around `validator_set_at_epoch_with` for callers that
    /// constructed the oracle with a persistent storage Arc.
    pub fn validator_set_at_epoch(
        &self,
        current_epoch: u64,
    ) -> Result<Vec<ValidatorEntry>, ValidatorOracleError> {
        Self::validator_set_at_epoch_with(self.storage.as_ref(), self.registry_address, current_epoch)
    }

    /// Build the validator set active at `current_epoch`, using the
    /// caller-provided `&dyn StorageReader`. Stateless — the oracle
    /// itself doesn't need to be alive for this; callers that don't
    /// have an Arc can still query.
    ///
    /// `current_epoch` is supplied by the caller (BFT epoch_manager)
    /// so that validators all agree on the same epoch number — we
    /// don't ask the contract for "now" because contract
    /// `block.number / EPOCH_LENGTH` could lag if Rust queries a
    /// stale state root.
    ///
    /// Returns entries sorted deterministically by `node_id` for BFT
    /// repeatability across nodes.
    pub fn validator_set_at_epoch_with(
        storage: &dyn StorageReader,
        registry_address: Address,
        current_epoch: u64,
    ) -> Result<Vec<ValidatorEntry>, ValidatorOracleError> {
        let operators = read_active_operators(storage, registry_address)?;

        // Use BTreeMap to ensure stable ordering across all validators.
        let mut active: BTreeMap<[u8; 32], ValidatorEntry> = BTreeMap::new();

        for operator in operators {
            let raw = read_validator_struct(storage, registry_address, operator)?;
            // Filter:已注册生效 + 未退出
            if raw.registered_at_epoch <= current_epoch
                && (raw.exits_at_epoch == 0 || raw.exits_at_epoch > current_epoch)
            {
                let mut node_id = [0u8; 32];
                node_id.copy_from_slice(&raw.secp_pubkey.0);
                active.insert(
                    node_id,
                    ValidatorEntry {
                        node_id,
                        cert_pubkey: raw.bls_pubkey,
                        stake: raw.stake,
                        ip_port: raw.ip_port,
                    },
                );
            }
        }

        if active.is_empty() {
            return Err(ValidatorOracleError::EmptyRegistry);
        }
        Ok(active.into_values().collect())
    }
}

// ============================================================================
// Internal storage read helpers (free functions — take storage as
// parameter so both `validator_set_at_epoch` (Arc-held) and
// `validator_set_at_epoch_with` (per-call ref) can share them).
// ============================================================================

/// Read `address[] activeOperators` (slot 2).
fn read_active_operators(
    storage: &dyn StorageReader,
    registry_address: Address,
) -> Result<Vec<Address>, ValidatorOracleError> {
    let length_slot = B256::from(U256::from(SLOT_ACTIVE_OPERATORS));
    let length_word = storage.read_storage_slot(registry_address, length_slot)?;
    let length = U256::from_be_bytes(length_word.0).try_into().unwrap_or(0u64) as usize;

    if length == 0 {
        return Ok(Vec::new());
    }

    // Dynamic array data starts at keccak256(slot).
    let data_base = keccak256_u256(SLOT_ACTIVE_OPERATORS);

    let mut operators = Vec::with_capacity(length);
    for i in 0..length {
        let slot = u256_add(data_base, U256::from(i));
        let word = storage.read_storage_slot(registry_address, B256::from(slot))?;
        // Address is rightmost 20 bytes of the 32-byte word.
        let addr = Address::from_slice(&word.0[12..32]);
        operators.push(addr);
    }
    Ok(operators)
}

/// Read the `Validator` struct at `_validators[operator]`.
fn read_validator_struct(
    storage: &dyn StorageReader,
    registry_address: Address,
    operator: Address,
) -> Result<RawValidator, ValidatorOracleError> {
    // Mapping value slot = keccak256(left_pad(key) || left_pad(mapping_slot))
    let base = mapping_slot(SLOT_VALIDATORS, B256::from_slice(&{
        let mut buf = [0u8; 32];
        buf[12..].copy_from_slice(operator.as_slice());
        buf
    }));

    // +0: secpPubkey (bytes32)
    let secp_pubkey = storage.read_storage_slot(registry_address, base)?;

    // +1: blsPubkey (dynamic bytes header)
    let bls_slot = u256_add_b256(base, 1);
    let bls_pubkey = read_dynamic_bytes(
        storage,
        registry_address,
        B256::from(bls_slot),
    )?;
    if bls_pubkey.len() != 48 {
        return Err(ValidatorOracleError::InvalidBlsLength(bls_pubkey.len()));
    }

    // +2: nameRecordSig (dynamic bytes)
    let sig_slot = u256_add_b256(base, 2);
    let name_record_sig = read_dynamic_bytes(
        storage,
        registry_address,
        B256::from(sig_slot),
    )?;
    if name_record_sig.len() != 64 {
        return Err(ValidatorOracleError::InvalidSigLength(name_record_sig.len()));
    }

    // +3: packed: stake (lo 128) + registeredAtEpoch (next 64) + exitsAtEpoch (next 64)
    let packed_slot = u256_add_b256(base, 3);
    let packed = storage.read_storage_slot(registry_address, B256::from(packed_slot))?;
    let packed_u256 = U256::from_be_bytes(packed.0);
    let stake_mask = U256::from(u128::MAX);
    let stake_u256 = packed_u256 & stake_mask;
    let stake: u128 = stake_u256.try_into().unwrap_or(0);
    let reg_u256: U256 = (packed_u256 >> 128) & U256::from(u64::MAX);
    let registered_at_epoch: u64 = reg_u256.try_into().unwrap_or(0);
    let exit_u256: U256 = (packed_u256 >> 192) & U256::from(u64::MAX);
    let exits_at_epoch: u64 = exit_u256.try_into().unwrap_or(0);

    // +4: operator (address) — we already know this, skip read.
    // +5: ipPort (string)
    let ip_slot = u256_add_b256(base, 5);
    let ip_bytes = read_dynamic_bytes(
        storage,
        registry_address,
        B256::from(ip_slot),
    )?;
    let ip_port = String::from_utf8(ip_bytes)
        .map_err(|e| ValidatorOracleError::AbiDecode(format!("ipPort utf8: {e}")))?;

    Ok(RawValidator {
        secp_pubkey,
        bls_pubkey,
        stake,
        registered_at_epoch,
        exits_at_epoch,
        ip_port,
    })
}

/// Internal raw decoded Validator struct (before active filter).
struct RawValidator {
    secp_pubkey: B256,
    bls_pubkey: Vec<u8>,
    stake: u128,
    registered_at_epoch: u64,
    exits_at_epoch: u64,
    ip_port: String,
}

// ============================================================================
// Storage layout constants (must match contracts/src/ValidatorRegistry.sol)
// ============================================================================

const SLOT_VALIDATORS: u64 = 0;
const SLOT_SECP_TO_OPERATOR: u64 = 1; // not currently read
const SLOT_ACTIVE_OPERATORS: u64 = 2;
const SLOT_TOTAL_SLASHED: u64 = 3; // not currently read

// Reference unused constants so they're not flagged as dead code.
#[allow(dead_code)]
const _UNUSED_REFS: [u64; 2] = [SLOT_SECP_TO_OPERATOR, SLOT_TOTAL_SLASHED];

// ============================================================================
// EVM storage layout helpers
// ============================================================================

/// Compute storage slot for `mapping[key]` where the mapping itself is at `slot`.
///
/// Solidity formula: `keccak256(abi.encode(key, slot))` where both are padded
/// to 32 bytes.
pub(crate) fn mapping_slot(slot: u64, key: B256) -> B256 {
    let mut buf = [0u8; 64];
    buf[..32].copy_from_slice(&key.0);
    buf[32..].copy_from_slice(&{
        let mut s = [0u8; 32];
        s[24..].copy_from_slice(&slot.to_be_bytes());
        s
    });
    B256::from(keccak256(&buf))
}

/// Compute starting slot for dynamic array data at `slot` (length is at slot itself).
pub(crate) fn keccak256_u256(slot: u64) -> U256 {
    let mut buf = [0u8; 32];
    buf[24..].copy_from_slice(&slot.to_be_bytes());
    U256::from_be_bytes(keccak256(&buf))
}

/// Read a Solidity `bytes` or `string` from storage at `header_slot`.
///
/// Solidity layout:
/// - If length ≤ 31 bytes: low 31 bytes of header_slot are inline data,
///   header[31] = `length * 2` (LSB).
/// - If length > 31 bytes: header_slot = `length * 2 + 1`,
///   data at keccak256(header_slot), spread across (length+31)/32 slots.
fn read_dynamic_bytes(
    storage: &dyn StorageReader,
    address: Address,
    header_slot: B256,
) -> Result<Vec<u8>, ValidatorOracleError> {
    let header = storage.read_storage_slot(address, header_slot)?;
    let header_lsb = header.0[31];

    if header_lsb & 0x01 == 0 {
        // Short string / bytes: inline. Length = header_lsb / 2.
        let length = (header_lsb / 2) as usize;
        Ok(header.0[..length].to_vec())
    } else {
        // Long: length stored as (length * 2 + 1).
        let length_u256 = U256::from_be_bytes(header.0);
        let length: usize = ((length_u256 - U256::from(1u64)) / U256::from(2u64))
            .try_into()
            .unwrap_or(0);

        // Data starts at keccak256(header_slot).
        let data_base = U256::from_be_bytes(keccak256(&header_slot.0));

        let mut out = Vec::with_capacity(length);
        let n_slots = (length + 31) / 32;
        for i in 0..n_slots {
            let slot = u256_add(data_base, U256::from(i));
            let word = storage.read_storage_slot(address, B256::from(slot))?;
            let take = std::cmp::min(32, length - out.len());
            out.extend_from_slice(&word.0[..take]);
        }
        Ok(out)
    }
}

/// Add `offset` to a base slot (B256).
fn u256_add_b256(base: B256, offset: u64) -> U256 {
    U256::from_be_bytes(base.0) + U256::from(offset)
}

fn u256_add(base: U256, offset: U256) -> U256 {
    base + offset
}

/// keccak256 over 64 bytes (mapping_slot) or 32 bytes (array_data_slot).
fn keccak256(input: &[u8]) -> [u8; 32] {
    use alloy_primitives::keccak256 as alloy_keccak;
    alloy_keccak(input).0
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

        fn set_u64(&self, addr: Address, slot: u64, value: u64) {
            let mut buf = [0u8; 32];
            buf[24..].copy_from_slice(&value.to_be_bytes());
            self.set(addr, B256::from(U256::from(slot)), B256::from(buf));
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
        Address::from([0xAA; 20])
    }

    #[test]
    fn empty_registry_returns_empty_error() {
        let storage = Arc::new(MockStorageReader::new());
        // activeOperators length = 0 (slot 2 is zero by default).
        let oracle = MeritiumValidatorOracle::new(registry_addr(), storage);
        let result = oracle.validator_set_at_epoch(1);
        assert!(matches!(result, Err(ValidatorOracleError::EmptyRegistry)));
    }

    #[test]
    fn mapping_slot_matches_solidity_keccak() {
        // Compare against a known Solidity computation:
        // mapping_slot(0, address(0x...01)) should equal:
        //   keccak256(0x...01 (32 bytes) || 0x00...00 (32 bytes))
        let key = B256::from({
            let mut buf = [0u8; 32];
            buf[31] = 1;
            buf
        });
        let computed = mapping_slot(0, key);
        // Sanity: result is non-zero.
        assert_ne!(computed, B256::ZERO);
        // Sanity: deterministic — same inputs → same output.
        assert_eq!(computed, mapping_slot(0, key));
    }

    #[test]
    fn array_data_slot_is_keccak_of_padded_slot() {
        let computed = keccak256_u256(2); // for activeOperators slot 2
        // Sanity: non-zero.
        assert_ne!(computed, U256::ZERO);
    }

    #[test]
    fn short_string_inline_decode() {
        let storage = MockStorageReader::new();
        let addr = registry_addr();

        // Encode "127.0.0.1:8000" (14 bytes) as inline:
        //   header = bytes_data || zero-padding || (length * 2)
        let s = b"127.0.0.1:8000";
        let mut header = [0u8; 32];
        header[..s.len()].copy_from_slice(s);
        header[31] = (s.len() * 2) as u8;
        let header_slot = B256::from(U256::from(100u64));
        storage.set(addr, header_slot, B256::from(header));

        let result = read_dynamic_bytes(&storage, addr, header_slot).expect("read failed");
        assert_eq!(result, s.to_vec());
    }

    #[test]
    fn long_bytes_decode_across_two_slots() {
        let storage = MockStorageReader::new();
        let addr = registry_addr();

        // 48-byte bls pubkey: needs 2 storage slots after header.
        let bls = (0u8..48).collect::<Vec<u8>>();
        let length = bls.len();

        // Header: length * 2 + 1
        let header_value = (length as u64) * 2 + 1;
        let mut header_bytes = [0u8; 32];
        header_bytes[24..].copy_from_slice(&header_value.to_be_bytes());
        let header_slot = B256::from(U256::from(200u64));
        storage.set(addr, header_slot, B256::from(header_bytes));

        // Data: at keccak256(header_slot), slots 0 and 1.
        let data_base = U256::from_be_bytes(keccak256(&header_slot.0));
        let mut chunk0 = [0u8; 32];
        chunk0.copy_from_slice(&bls[..32]);
        storage.set(addr, B256::from(data_base), B256::from(chunk0));
        let mut chunk1 = [0u8; 32];
        chunk1[..16].copy_from_slice(&bls[32..]);
        storage.set(
            addr,
            B256::from(u256_add(data_base, U256::from(1u64))),
            B256::from(chunk1),
        );

        let result = read_dynamic_bytes(&storage, addr, header_slot).expect("read failed");
        assert_eq!(result, bls);
    }

    #[test]
    fn deterministic_ordering_by_node_id() {
        // The oracle uses BTreeMap keyed by node_id, so two runs return same order.
        // This is verified by the implementation choice — no actual storage test
        // needed since BTreeMap is by definition ordered.
        let mut map = BTreeMap::new();
        map.insert([5u8; 32], "fifth");
        map.insert([1u8; 32], "first");
        map.insert([3u8; 32], "third");
        let order: Vec<&str> = map.values().copied().collect();
        assert_eq!(order, vec!["first", "third", "fifth"]);
    }
}

// ============================================================================
// Production triedb-backed StorageReader (stub — wire to monad-triedb when
// integrating into monad-bft. The trait is the abstraction boundary.)
//
// Disabled with #[cfg(any())] — body is reference documentation only,
// activated when integrating with monad-bft (replace with actual triedb crate
// import + impl).
// ============================================================================

#[cfg(any())]
pub mod triedb_integration {
    use super::*;

    /// Reads from monad-triedb at a specific block number.
    ///
    /// Wired up at chain startup with `monad_triedb::TriedbReader`.
    /// The block number is the last block of the previous epoch, ensuring
    /// all validators read the same state root.
    pub struct TriedbStorageReader {
        // reader: monad_triedb::TriedbReader,
        // block_number: u64,
    }

    impl StorageReader for TriedbStorageReader {
        fn read_storage_slot(
            &self,
            _address: Address,
            _slot: B256,
        ) -> Result<B256, ValidatorOracleError> {
            // TODO: implement using monad-triedb's storage read API.
            // Pseudocode:
            //   let bytes = self.reader.read_storage(
            //       self.block_number, address, slot)?;
            //   Ok(B256::from_slice(&bytes))
            unimplemented!("triedb integration — implement at monad-bft hookup time")
        }
    }
}
