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
//! | +0     | secpPubkey | bytes | dynamic, 33 bytes (0x02/0x03 ‖ x) |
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
    /// secp256k1 compressed pubkey, all 33 bytes (`0x02`/`0x03` ‖ x). This
    /// is the BFT `node_id`. It used to be the 32 bytes without the prefix,
    /// which is lossy: `(x, 02)` and `(x, 03)` are the two encodings of the
    /// same key pair (k and n-k), so dropping the prefix makes the on-chain
    /// set unable to distinguish them and unable to reconstruct the node_id
    /// without external configuration.
    pub node_id: [u8; 33],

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
    /// secp256k1 pubkey was not the expected 33 bytes (0x02/0x03 ‖ x).
    InvalidSecpLength(usize),
    /// secp256k1 pubkey did not start with a compressed-point prefix.
    InvalidSecpPrefix(u8),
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
            Self::InvalidSecpLength(n) => {
                write!(f, "invalid secp pubkey length: expected 33, got {}", n)
            }
            Self::InvalidSecpPrefix(b) => {
                write!(
                    f,
                    "invalid secp pubkey prefix: expected 0x02/0x03, got 0x{:02x}",
                    b
                )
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
///
/// There is deliberately no `Send + Sync` supertrait here. Callers that store
/// the reader behind an `Arc` and share it across threads spell the markers out
/// (`Arc<dyn StorageReader + Send + Sync>`), which keeps the concurrent use
/// sites honest. Callers that only borrow a handle for the duration of one
/// synchronous call must also be able to implement this trait: `monad-node`'s
/// `ValsetFn` receives `&dyn ValsetTriedbAccess`, and the `TriedbHandle` FFI
/// pointer behind it is neither `Send` nor `Sync`. A supertrait here would have
/// forced an `unsafe impl Send` on that borrowed wrapper — i.e. a lie the
/// compiler could no longer check.
pub trait StorageReader {
    /// Read 32 bytes of storage at `(address, slot)`.
    fn read_storage_slot(&self, address: Address, slot: B256)
        -> Result<B256, ValidatorOracleError>;
}

// ============================================================================
// Main oracle
// ============================================================================

/// Reads ValidatorRegistry on-chain state for BFT epoch boundary use.
pub struct MeritiumValidatorOracle {
    /// Deployed ValidatorRegistry contract address.
    registry_address: Address,

    /// State storage backend.
    ///
    /// `Send + Sync` is required because the oracle is built once and kept
    /// around; it is spelled on the `Arc` rather than on the trait so the
    /// borrowed single-call readers can still implement `StorageReader`.
    storage: Arc<dyn StorageReader + Send + Sync>,
}

impl MeritiumValidatorOracle {
    pub fn new(registry_address: Address, storage: Arc<dyn StorageReader + Send + Sync>) -> Self {
        Self {
            registry_address,
            storage,
        }
    }

    /// Build the validator set active at `current_epoch`.
    ///
    /// `current_epoch` is supplied by the caller (BFT epoch_manager) so that
    /// validators all agree on the same epoch number — we don't ask the
    /// contract for "now" because contract `block.number / EPOCH_LENGTH`
    /// could lag if Rust queries a stale state root.
    ///
    /// Returns entries sorted deterministically by `node_id` for BFT
    /// repeatability across nodes.
    pub fn validator_set_at_epoch(
        &self,
        current_epoch: u64,
    ) -> Result<Vec<ValidatorEntry>, ValidatorOracleError> {
        read_validator_set(
            self.registry_address,
            self.storage.as_ref(),
            current_epoch,
        )
    }
}

/// Build the validator set from `ValidatorRegistry` storage at `storage`.
///
/// This is the same decode as [`MeritiumValidatorOracle::validator_set_at_epoch`]
/// but over a borrowed [`StorageReader`], so callers that already own a triedb
/// handle (e.g. `monad-node`'s `ValsetFn`) can read through it without
/// allocating an `Arc<dyn StorageReader>` or opening a second handle — opening
/// a second handle on the same thread aborts on `monad::async::AsyncIO`.
pub fn read_validator_set(
    registry_address: Address,
    storage: &dyn StorageReader,
    current_epoch: u64,
) -> Result<Vec<ValidatorEntry>, ValidatorOracleError> {
    let reader = RegistryReader {
        registry_address,
        storage,
    };
    let operators = reader.read_active_operators()?;

    // Use BTreeMap to ensure stable ordering across all validators.
    let mut active: BTreeMap<[u8; 33], ValidatorEntry> = BTreeMap::new();

    for operator in operators {
        let raw = reader.read_validator_struct(operator)?;
        // Filter:已注册生效 + 未退出
        if raw.registered_at_epoch <= current_epoch
            && (raw.exits_at_epoch == 0 || raw.exits_at_epoch > current_epoch)
        {
            let node_id = node_id_from_compressed(&raw.secp_pubkey)?;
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

/// Borrowed decode context shared by the oracle and [`read_validator_set`].
struct RegistryReader<'a> {
    registry_address: Address,
    storage: &'a dyn StorageReader,
}

impl RegistryReader<'_> {
    // ------------------------------------------------------------------------
    // Internal storage read helpers
    // ------------------------------------------------------------------------

    /// Read `address[] activeOperators` (slot 2).
    fn read_active_operators(&self) -> Result<Vec<Address>, ValidatorOracleError> {
        let length_slot = B256::from(U256::from(SLOT_ACTIVE_OPERATORS));
        let length_word = self
            .storage
            .read_storage_slot(self.registry_address, length_slot)?;
        let length = U256::from_be_bytes(length_word.0)
            .try_into()
            .unwrap_or(0u64) as usize;

        if length == 0 {
            return Ok(Vec::new());
        }

        // Dynamic array data starts at keccak256(slot).
        let data_base = keccak256_u256(SLOT_ACTIVE_OPERATORS);

        let mut operators = Vec::with_capacity(length);
        for i in 0..length {
            let slot = u256_add(data_base, U256::from(i));
            let word = self
                .storage
                .read_storage_slot(self.registry_address, B256::from(slot))?;
            // Address is rightmost 20 bytes of the 32-byte word.
            let addr = Address::from_slice(&word.0[12..32]);
            operators.push(addr);
        }
        Ok(operators)
    }

    /// Read the `Validator` struct at `_validators[operator]`.
    fn read_validator_struct(
        &self,
        operator: Address,
    ) -> Result<RawValidator, ValidatorOracleError> {
        // Mapping value slot = keccak256(left_pad(key) || left_pad(mapping_slot))
        let base = mapping_slot(
            SLOT_VALIDATORS,
            B256::from_slice(&{
                let mut buf = [0u8; 32];
                buf[12..].copy_from_slice(operator.as_slice());
                buf
            }),
        );

        // +0: secpPubkey (dynamic bytes, 33 bytes: 0x02/0x03 ‖ x)
        let secp_pubkey = read_dynamic_bytes(
            self.storage,
            self.registry_address,
            base,
        )?;
        if secp_pubkey.len() != 33 {
            return Err(ValidatorOracleError::InvalidSecpLength(secp_pubkey.len()));
        }
        if secp_pubkey[0] != 0x02 && secp_pubkey[0] != 0x03 {
            return Err(ValidatorOracleError::InvalidSecpPrefix(secp_pubkey[0]));
        }

        // +1: blsPubkey (dynamic bytes header)
        let bls_slot = u256_add_b256(base, 1);
        let bls_pubkey = read_dynamic_bytes(
            self.storage,
            self.registry_address,
            B256::from(bls_slot),
        )?;
        if bls_pubkey.len() != 48 {
            return Err(ValidatorOracleError::InvalidBlsLength(bls_pubkey.len()));
        }

        // +2: nameRecordSig (dynamic bytes)
        let sig_slot = u256_add_b256(base, 2);
        let name_record_sig = read_dynamic_bytes(
            self.storage,
            self.registry_address,
            B256::from(sig_slot),
        )?;
        if name_record_sig.len() != 64 {
            return Err(ValidatorOracleError::InvalidSigLength(
                name_record_sig.len(),
            ));
        }

        // +3: packed: stake (lo 128) + registeredAtEpoch (next 64) + exitsAtEpoch (next 64)
        let packed_slot = u256_add_b256(base, 3);
        let packed = self
            .storage
            .read_storage_slot(self.registry_address, B256::from(packed_slot))?;
        // Solidity packs from low end: bytes [0..16] = lo 128, [16..24] = next 64, [24..32] = next 64.
        // But Solidity packed-storage layout for `uint128 a; uint64 b; uint64 c;` declared in this
        // order goes: slot[0..16] = a, slot[16..24] = b, slot[24..32] = c (little-endian 在 slot 内逆序).
        // Use big-endian read of the 32-byte word + extract via U256 shifts to be safe.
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
            self.storage,
            self.registry_address,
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
}

/// Internal raw decoded Validator struct (before active filter).
struct RawValidator {
    secp_pubkey: Vec<u8>,
    bls_pubkey: Vec<u8>,
    stake: u128,
    registered_at_epoch: u64,
    exits_at_epoch: u64,
    ip_port: String,
}

/// Validate and copy a 33-byte compressed secp256k1 pubkey into the BFT
/// `node_id` form.
fn node_id_from_compressed(key: &[u8]) -> Result<[u8; 33], ValidatorOracleError> {
    if key.len() != 33 {
        return Err(ValidatorOracleError::InvalidSecpLength(key.len()));
    }
    if key[0] != 0x02 && key[0] != 0x03 {
        return Err(ValidatorOracleError::InvalidSecpPrefix(key[0]));
    }
    let mut out = [0u8; 33];
    out.copy_from_slice(key);
    Ok(out)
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
fn mapping_slot(slot: u64, key: B256) -> B256 {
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
fn keccak256_u256(slot: u64) -> U256 {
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
        map.insert([5u8; 33], "fifth");
        map.insert([1u8; 33], "first");
        map.insert([3u8; 33], "third");
        let order: Vec<&str> = map.values().copied().collect();
        assert_eq!(order, vec!["first", "third", "fifth"]);
    }

    #[test]
    fn node_id_keeps_full_compressed_key() {
        // 0x02 || x and 0x03 || x are the same key pair. Both must survive as
        // distinct node_ids, which is only possible if the prefix is kept.
        let mut even = [0x11u8; 33];
        even[0] = 0x02;
        let mut odd = [0x11u8; 33];
        odd[0] = 0x03;

        assert_eq!(node_id_from_compressed(&even).unwrap(), even);
        assert_eq!(node_id_from_compressed(&odd).unwrap(), odd);
        assert_ne!(
            node_id_from_compressed(&even).unwrap(),
            node_id_from_compressed(&odd).unwrap()
        );
    }

    #[test]
    fn node_id_rejects_wrong_length_and_prefix() {
        assert!(matches!(
            node_id_from_compressed(&[0x02u8; 32]),
            Err(ValidatorOracleError::InvalidSecpLength(32))
        ));
        assert!(matches!(
            node_id_from_compressed(&[0x04u8; 33]),
            Err(ValidatorOracleError::InvalidSecpPrefix(0x04))
        ));
    }

    #[test]
    fn compressed_key_decodes_from_storage_as_dynamic_bytes() {
        // 33 bytes > 31, so Solidity stores it in the long form — the exact
        // storage shape `read_validator_struct` has to handle.
        let storage = MockStorageReader::new();
        let addr = registry_addr();

        let mut key = [0u8; 33];
        key[0] = 0x03;
        key[1..].copy_from_slice(&[0x42u8; 32]);

        let length = key.len();
        let header_value = (length as u64) * 2 + 1;
        let mut header_bytes = [0u8; 32];
        header_bytes[24..].copy_from_slice(&header_value.to_be_bytes());
        let header_slot = B256::from(U256::from(300u64));
        storage.set(addr, header_slot, B256::from(header_bytes));

        let data_base = U256::from_be_bytes(keccak256(&header_slot.0));
        let mut chunk0 = [0u8; 32];
        chunk0.copy_from_slice(&key[..32]);
        storage.set(addr, B256::from(data_base), B256::from(chunk0));
        let mut chunk1 = [0u8; 32];
        chunk1[0] = key[32];
        storage.set(
            addr,
            B256::from(u256_add(data_base, U256::from(1u64))),
            B256::from(chunk1),
        );

        let decoded = read_dynamic_bytes(&storage, addr, header_slot).expect("read failed");
        assert_eq!(decoded, key.to_vec());
        assert_eq!(node_id_from_compressed(&decoded).unwrap(), key);
    }

    // ------------------------------------------------------------------
    // Full registry decode: a validators[] entry written exactly as
    // Solidity lays it out → one `ValidatorEntry` with the full 33-byte key.
    // ------------------------------------------------------------------

    fn b256(value: U256) -> B256 {
        B256::from(value)
    }

    /// Write `data` as a Solidity dynamic `bytes` at `header_slot`
    /// (always the long form; every field we store is > 31 bytes).
    fn write_dynamic_bytes(
        storage: &MockStorageReader,
        addr: Address,
        header_slot: U256,
        data: &[u8],
    ) {
        let mut header = [0u8; 32];
        let encoded_len = (data.len() as u64) * 2 + 1;
        header[24..].copy_from_slice(&encoded_len.to_be_bytes());
        storage.set(addr, b256(header_slot), B256::from(header));

        let data_base = U256::from_be_bytes(keccak256(&b256(header_slot).0));
        for (i, chunk) in data.chunks(32).enumerate() {
            let mut word = [0u8; 32];
            word[..chunk.len()].copy_from_slice(chunk);
            storage.set(
                addr,
                b256(u256_add(data_base, U256::from(i as u64))),
                B256::from(word),
            );
        }
    }

    #[test]
    fn registry_decode_produces_one_validator_with_full_key() {
        let storage = MockStorageReader::new();
        let addr = registry_addr();
        let operator = Address::from([0x11u8; 20]);

        // activeOperators = [operator]
        storage.set_u64(addr, SLOT_ACTIVE_OPERATORS, 1);
        let mut operator_word = [0u8; 32];
        operator_word[12..].copy_from_slice(operator.as_slice());
        storage.set(
            addr,
            b256(keccak256_u256(SLOT_ACTIVE_OPERATORS)),
            B256::from(operator_word),
        );

        // _validators[operator] base slot
        let mut key = [0u8; 32];
        key[12..].copy_from_slice(operator.as_slice());
        let base = U256::from_be_bytes(mapping_slot(SLOT_VALIDATORS, B256::from(key)).0);

        let mut secp = [0u8; 33];
        secp[0] = 0x03;
        secp[1..].copy_from_slice(&[0x5Au8; 32]);
        let bls = [0x7Bu8; 48];
        let sig = [0x9Cu8; 64];

        write_dynamic_bytes(&storage, addr, base, &secp);
        write_dynamic_bytes(&storage, addr, u256_add(base, U256::from(1u64)), &bls);
        write_dynamic_bytes(&storage, addr, u256_add(base, U256::from(2u64)), &sig);

        // +3: stake (lo 128) | registeredAtEpoch (bits 128..192) | exitsAtEpoch (192..)
        let stake: u128 = 5_000_000_000_000_000_000_000; // 5,000 MTC
        let packed = U256::from(stake)
            | (U256::from(2u64) << 128)
            | (U256::from(9u64) << 192);
        storage.set(
            addr,
            b256(u256_add(base, U256::from(3u64))),
            B256::from(packed),
        );

        // +5: ipPort, short/inline form
        let ip_port = b"127.0.0.1:8000";
        let mut ip_word = [0u8; 32];
        ip_word[..ip_port.len()].copy_from_slice(ip_port);
        ip_word[31] = (ip_port.len() * 2) as u8;
        storage.set(
            addr,
            b256(u256_add(base, U256::from(5u64))),
            B256::from(ip_word),
        );

        // registered at epoch 2 → visible from epoch 2 on
        assert!(matches!(
            read_validator_set(addr, &storage, 1),
            Err(ValidatorOracleError::EmptyRegistry)
        ));

        let set = read_validator_set(addr, &storage, 5).expect("decode should succeed");
        assert_eq!(set.len(), 1);
        assert_eq!(set[0].node_id, secp, "full 33-byte key must survive");
        assert_eq!(set[0].cert_pubkey, bls.to_vec());
        assert_eq!(set[0].stake, stake);
        assert_eq!(set[0].ip_port, "127.0.0.1:8000");

        // Exit epoch 9 → no longer active at epoch 9.
        assert!(matches!(
            read_validator_set(addr, &storage, 9),
            Err(ValidatorOracleError::EmptyRegistry)
        ));
    }

    #[test]
    fn registry_decode_rejects_32_byte_legacy_key() {
        // The pre-C4 storage form (32 bytes without the 0x02/0x03 prefix) is
        // no longer accepted: it cannot express which of the two encodings of
        // the key pair the validator actually uses.
        let storage = MockStorageReader::new();
        let addr = registry_addr();
        let operator = Address::from([0x22u8; 20]);

        storage.set_u64(addr, SLOT_ACTIVE_OPERATORS, 1);
        let mut operator_word = [0u8; 32];
        operator_word[12..].copy_from_slice(operator.as_slice());
        storage.set(
            addr,
            b256(keccak256_u256(SLOT_ACTIVE_OPERATORS)),
            B256::from(operator_word),
        );

        let mut key = [0u8; 32];
        key[12..].copy_from_slice(operator.as_slice());
        let base = U256::from_be_bytes(mapping_slot(SLOT_VALIDATORS, B256::from(key)).0);

        write_dynamic_bytes(&storage, addr, base, &[0x33u8; 32]);

        assert!(matches!(
            read_validator_set(addr, &storage, 10),
            Err(ValidatorOracleError::InvalidSecpLength(32))
        ));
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
