// Integration test for MeritiumValidatorOracle.
// Compiled separately from lib tests to bypass pre-existing lib.rs test
// compile errors (unrelated monad-system-calls module deps).
//
// Run: cd chain/meritium-node && cargo test --test validator_registry_test

use std::collections::HashMap;
use std::sync::{Arc, Mutex};

use alloy_primitives::{Address, B256, U256};
use meritium_node::validator_registry::{
    MeritiumValidatorOracle, StorageReader, ValidatorOracleError,
};

// ============================================================================
// Mock storage backend
// ============================================================================

struct MockStorageReader {
    data: Mutex<HashMap<(Address, B256), B256>>,
}

impl MockStorageReader {
    fn new() -> Self {
        Self {
            data: Mutex::new(HashMap::new()),
        }
    }

    #[allow(dead_code)]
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
    Address::from([0xAA; 20])
}

// ============================================================================
// Tests using public API only
// ============================================================================

#[test]
fn empty_registry_returns_empty_error() {
    // activeOperators length defaults to 0 → snapshot returns EmptyRegistry
    let storage = Arc::new(MockStorageReader::new());
    let oracle = MeritiumValidatorOracle::new(registry_addr(), storage);

    let result = oracle.validator_set_at_epoch(1);
    assert!(matches!(result, Err(ValidatorOracleError::EmptyRegistry)));
}

#[test]
fn empty_registry_errors_consistent_across_epochs() {
    // Calling validator_set_at_epoch with different epochs all return EmptyRegistry
    // (no random / time-dependent behaviour for empty case).
    let storage = Arc::new(MockStorageReader::new());
    let oracle = MeritiumValidatorOracle::new(registry_addr(), storage);

    for epoch in [0u64, 1, 100, 1_000_000] {
        let result = oracle.validator_set_at_epoch(epoch);
        assert!(matches!(result, Err(ValidatorOracleError::EmptyRegistry)));
    }
}

#[test]
fn validator_oracle_construction_does_not_panic_with_zero_address() {
    // Constructor accepts any address; empty registry detection is at
    // validator_set_at_epoch time.
    let storage = Arc::new(MockStorageReader::new());
    let _oracle = MeritiumValidatorOracle::new(Address::ZERO, storage);
    // No panic = pass.
}

#[test]
fn error_display_includes_useful_context() {
    // Each error variant should have a non-empty Display string.
    let errs = [
        ValidatorOracleError::StorageRead {
            slot: B256::ZERO,
            reason: "test".into(),
        },
        ValidatorOracleError::ContractNotDeployed(Address::ZERO),
        ValidatorOracleError::AbiDecode("bad".into()),
        ValidatorOracleError::InvalidBlsLength(0),
        ValidatorOracleError::InvalidSigLength(0),
        ValidatorOracleError::EmptyRegistry,
    ];
    for err in &errs {
        let s = err.to_string();
        assert!(!s.is_empty(), "error variant has empty Display: {:?}", err);
    }
}

// ============================================================================
// Note: more complex tests (full storage layout decode, multi-validator
// snapshot, exit-epoch filtering) require either the private helpers from
// validator_registry.rs OR a fully-instantiated `Validator` struct in mock
// storage. Those are covered in the in-file unit tests at
// chain/meritium-node/src/validator_registry.rs::tests, which run via
// `cargo test --lib validator_registry::tests::*` once the unrelated
// monad-system-calls lib test errors are resolved (post-C4 Phase 4).
// ============================================================================
