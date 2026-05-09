// Copyright (C) 2026 Meritium contributors.
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.

//! Sync `StorageReader` backed by a `monad_triedb::TriedbHandle`.
//!
//! This is Phase 5.4-v2 of [`deploy/B1-M5-IMPLEMENTATION.md`]: bridge
//! the Solidity-storage-decoding oracle to the live triedb so the
//! proposer can read AgentRegistry.sol slots at the parent block
//! height.
//!
//! ## Why a fresh handle, not the shared `TriedbEnv`
//!
//! `monad_triedb_utils::TriedbEnv` wraps the FFI handle in an async
//! request channel + dedicated polling thread. Calling
//! `Triedb::get_storage_at` from the txpool's sync hot path would
//! either:
//!   * deadlock if `block_on` is invoked from inside a tokio runtime
//!     thread (which the proposer is), or
//!   * incur cross-thread mpsc round-trips on every slot read.
//!
//! `TriedbHandle::read` is itself sync (FFI to the C++ triedb). We
//! open our own LRU-cache-backed handle dedicated to the registration
//! oracle, sized small (`64 MiB`) since the working set is just
//! `agentIds[]` + `mapping(bytes32 => Agent)`.
//!
//! ## Determinism
//!
//! Each call to `read_storage_slot` resolves the latest **finalized**
//! block via `latest_finalized_block()` and reads against that
//! `block_id`. All validators converge on the same finalized prefix
//! (BFT guarantees), so the (block_id, slot) → value mapping is
//! identical across nodes. The proposer's parent block (the one being
//! extended) is always finalized at the moment of block production.

use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

use alloy_primitives::{Address, B256};
use monad_triedb::TriedbHandle;
use monad_triedb_utils::decode::rlp_decode_storage_slot;
use monad_triedb_utils::key::{create_triedb_key, KeyInput, Version};
use monad_types::SeqNum;

use crate::validator_registry::{StorageReader, ValidatorOracleError};

/// Default LRU memory budget for the registration oracle's dedicated
/// triedb handle. AgentRegistry storage fits in well under 64 MiB.
const DEFAULT_LRU_MAX_MEM: u64 = 64 * 1024 * 1024;

/// Reads (address, slot) → 32-byte value from a local `triedb` via
/// the synchronous FFI exposed by `monad_triedb`.
///
/// `TriedbHandle` is internally a raw FFI pointer (`!Send`, `!Sync`),
/// so we serialize all access through a `Mutex`. The proposer holds
/// the lock only briefly per-slot — typical block-production needs
/// fewer than ~50 storage reads even at mainnet scale, so the mutex
/// contention is negligible.
///
/// Owns its own `TriedbHandle`; the path matches the `--triedb-path`
/// argument the validator binary was launched with.
pub struct TriedbStorageReader {
    handle: Mutex<TriedbHandle>,
}

impl TriedbStorageReader {
    /// Open a fresh `TriedbHandle` at `triedb_path` with a 64 MiB LRU.
    /// Returns `None` if the path is not a valid triedb directory
    /// (e.g., before genesis init).
    pub fn open(triedb_path: &Path) -> Option<Self> {
        let handle = TriedbHandle::try_new(triedb_path, DEFAULT_LRU_MAX_MEM)?;
        Some(Self {
            handle: Mutex::new(handle),
        })
    }

    /// Open with a caller-provided LRU size. Tests use small values to
    /// keep memory bounded.
    pub fn open_with_lru(triedb_path: &Path, lru_max_mem: u64) -> Option<Self> {
        let handle = TriedbHandle::try_new(triedb_path, lru_max_mem)?;
        Some(Self {
            handle: Mutex::new(handle),
        })
    }

    /// Convenience: open from an owned `PathBuf`. Mirrors how
    /// `node_bundle.rs` will pass the path through.
    pub fn open_owned(triedb_path: PathBuf) -> Option<Arc<dyn StorageReader + Send + Sync>> {
        Self::open(&triedb_path).map(|r| Arc::new(r) as Arc<dyn StorageReader + Send + Sync>)
    }

    /// Returns the latest finalized block number observable through
    /// this handle. Used to anchor reads at the same height the
    /// proposer's parent block sits at.
    pub fn latest_finalized_block(&self) -> Option<u64> {
        self.handle.lock().ok()?.latest_finalized_block()
    }
}

impl StorageReader for TriedbStorageReader {
    fn read_storage_slot(
        &self,
        address: Address,
        slot: B256,
    ) -> Result<B256, ValidatorOracleError> {
        let handle = self
            .handle
            .lock()
            .map_err(|_| ValidatorOracleError::StorageRead {
                slot,
                reason: "TriedbStorageReader lock poisoned".to_string(),
            })?;

        let block_id = handle.latest_finalized_block().ok_or_else(|| {
            ValidatorOracleError::StorageRead {
                slot,
                reason: "no finalized block in triedb".to_string(),
            }
        })?;

        // Build the trie key: <FINALIZED><STATE><keccak256(addr)
        // expanded><keccak256(slot) expanded>.
        let addr_bytes: [u8; 20] = address.0.into();
        let slot_bytes: [u8; 32] = slot.0;
        let (key, num_nibbles) = create_triedb_key(
            Version::Finalized,
            KeyInput::Storage(&addr_bytes, &slot_bytes),
        );

        // Sync FFI read. None = not present in trie (empty slot, EVM
        // semantics return 0).
        let raw = handle.read(&key, num_nibbles, block_id);
        drop(handle);
        let Some(rlp) = raw else {
            return Ok(B256::ZERO);
        };

        // Storage values are RLP-encoded: list of [storage_key,
        // storage_value]. Reuse the same decoder monad-rpc uses.
        let decoded = rlp_decode_storage_slot(rlp).ok_or_else(|| {
            ValidatorOracleError::StorageRead {
                slot,
                reason: "rlp_decode_storage_slot failed".to_string(),
            }
        })?;

        Ok(B256::from(decoded))
    }
}

// Mutex<TriedbHandle> is Send + Sync as long as the inner data is
// Send. TriedbHandle is !Send (raw FFI pointer), so we manually
// vouch for Send semantics: the C++ triedb library is internally
// thread-safe for concurrent readers, and the Mutex serializes access
// per-handle anyway.
//
// SAFETY: monad's triedb C++ library uses internal locking for
// reader threads. Sending a `TriedbHandle` (a thin pointer + LRU
// state) across threads is safe as long as we never use it from two
// threads simultaneously — which the Mutex enforces.
unsafe impl Send for TriedbStorageReader {}
unsafe impl Sync for TriedbStorageReader {}

// Compile-time check that the trait-object erasure stays sound.
const _: fn() = || {
    fn assert_send_sync<T: Send + Sync>() {}
    assert_send_sync::<TriedbStorageReader>();
};

/// Probe the latest_finalized_block reported by this reader. Useful
/// for diagnostic logging at proposer boot — proves the handle opened
/// against a populated triedb and not an empty one.
pub fn diagnostic_finalized_block(triedb_path: &Path) -> Option<SeqNum> {
    let reader = TriedbStorageReader::open(triedb_path)?;
    reader.latest_finalized_block().map(SeqNum)
}

#[cfg(test)]
mod tests {
    // Note: actual triedb-backed tests need an on-disk triedb fixture
    // (which lives outside the test sandbox) and are exercised in the
    // testnet E2E flow rather than as unit tests here. The struct's
    // public surface is small enough (open + latest_finalized_block +
    // read_storage_slot) that compile-time checks + the integration
    // smoke test on 43 cover it.
    use super::*;

    #[test]
    fn nonexistent_path_returns_none() {
        let path = Path::new("/nonexistent-meritium-test-triedb-path");
        assert!(TriedbStorageReader::open(path).is_none());
    }
}
