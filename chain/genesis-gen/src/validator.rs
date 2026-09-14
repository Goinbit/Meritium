use crate::config::{ValidatorInfo, GenesisError};
use sha2::Sha512;
use hmac::{Hmac, Mac};

pub struct ValidatorSet;

impl ValidatorSet {
    /// Generate deterministic validator set
    /// Using predictable addresses based on index for reproducibility
    pub fn generate(
        count: usize,
        stake_per_validator: u128,
    ) -> Result<Vec<ValidatorInfo>, GenesisError> {
        if count < 15 || count > 100 {
            return Err(GenesisError::InvalidValidatorCount(count));
        }

        let mut validators = Vec::with_capacity(count);

        for i in 0..count {
            // Generate deterministic but unique address per validator
            let address = Self::generate_address(i);
            let pubkey = Self::generate_pubkey(i);

            validators.push(ValidatorInfo {
                address,
                pubkey,
                stake: stake_per_validator.to_string(),
                voting_power: 1, // Equal voting power for all validators
            });
        }

        Ok(validators)
    }

    /// Generate deterministic validator address using HMAC-based key derivation.
    /// Uses cryptographically sound methods instead of simple hashing.
    ///
    /// Format: 0x{20-byte address}
    fn generate_address(index: usize) -> String {
        // Use HMAC-SHA512 for robust address derivation
        type HmacSha512 = Hmac<Sha512>;

        let base_key = b"meritium-validator-address-v1";
        let mut hasher = HmacSha512::new_from_slice(base_key)
            .expect("HMAC can take key of any size");
        hasher.update(&index.to_le_bytes());
        let hash = hasher.finalize();

        // Take first 20 bytes (160 bits) as Ethereum-style address
        // (instead of last 20 bytes from SHA256)
        let address_bytes = &hash.into_bytes()[..20];
        format!("0x{}", hex::encode(address_bytes))
    }

    /// Generate deterministic Ed25519 public key using HMAC-based derivation.
    /// Matches the key generation pattern from validator-tools/src/keygen.rs
    ///
    /// Format: Ed25519 public key representation (32 bytes)
    fn generate_pubkey(index: usize) -> String {
        // Use HMAC-SHA512 for robust public key derivation
        type HmacSha512 = Hmac<Sha512>;

        let base_key = b"meritium-validator-pubkey-v1";
        let mut hasher = HmacSha512::new_from_slice(base_key)
            .expect("HMAC can take key of any size");
        hasher.update(&index.to_le_bytes());
        let hash = hasher.finalize();

        // Extract 32 bytes for Ed25519 public key
        let pubkey_bytes = &hash.into_bytes()[..32];
        format!("0x{}", hex::encode(pubkey_bytes))
    }

    /// Validate validator set
    pub fn validate(validators: &[ValidatorInfo]) -> Result<(), GenesisError> {
        if validators.len() < 15 || validators.len() > 100 {
            return Err(GenesisError::InvalidValidatorCount(validators.len()));
        }

        // Check for duplicate addresses
        let mut addresses = std::collections::HashSet::new();
        for validator in validators {
            if !addresses.insert(&validator.address) {
                return Err(GenesisError::InvalidValidatorCount(0)); // Placeholder error
            }
        }

        // Check all validators have valid stakes
        for validator in validators {
            let stake: u128 = validator.stake.parse()
                .map_err(|_| GenesisError::InsufficientStake)?;
            if stake == 0 {
                return Err(GenesisError::InsufficientStake);
            }
        }

        Ok(())
    }

    /// Get voting power distribution
    pub fn voting_power_distribution(validators: &[ValidatorInfo]) -> Vec<(String, f64)> {
        let total_power: u64 = validators.iter().map(|v| v.voting_power).sum();
        if total_power == 0 {
            return vec![];
        }

        validators
            .iter()
            .map(|v| {
                let power_pct = (v.voting_power as f64 / total_power as f64) * 100.0;
                (v.address.clone(), power_pct)
            })
            .collect()
    }

    /// Calculate consensus threshold (2/3 + 1)
    pub fn consensus_threshold(validator_count: usize) -> usize {
        (validator_count * 2 / 3) + 1
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_generate_validators() {
        let validators = ValidatorSet::generate(30, 500_000_000_000_000_000_000u128).unwrap();
        assert_eq!(validators.len(), 30);

        for validator in &validators {
            assert!(validator.address.starts_with("0x"));
            assert!(validator.pubkey.starts_with("0x"));
            assert_eq!(validator.voting_power, 1);
        }
    }

    #[test]
    fn test_deterministic_generation() {
        let v1 = ValidatorSet::generate(5, 1000u128).unwrap();
        let v2 = ValidatorSet::generate(5, 1000u128).unwrap();

        for (a, b) in v1.iter().zip(v2.iter()) {
            assert_eq!(a.address, b.address);
            assert_eq!(a.pubkey, b.pubkey);
        }
    }

    #[test]
    fn test_unique_addresses() {
        let validators = ValidatorSet::generate(30, 500u128).unwrap();
        let mut addresses = std::collections::HashSet::new();

        for validator in &validators {
            assert!(addresses.insert(&validator.address));
        }
    }

    #[test]
    fn test_consensus_threshold() {
        assert_eq!(ValidatorSet::consensus_threshold(30), 21);
        assert_eq!(ValidatorSet::consensus_threshold(15), 11);
        assert_eq!(ValidatorSet::consensus_threshold(100), 67);
    }

    #[test]
    fn test_voting_power_distribution() {
        let validators = ValidatorSet::generate(30, 500u128).unwrap();
        let distribution = ValidatorSet::voting_power_distribution(&validators);

        assert_eq!(distribution.len(), 30);
        let total_pct: f64 = distribution.iter().map(|(_, p)| p).sum();
        assert!((total_pct - 100.0).abs() < 0.1); // ~100%
    }
}
