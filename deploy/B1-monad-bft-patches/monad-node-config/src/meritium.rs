// Copyright (C) 2026 Meritium contributors.
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.

//! Meritium-specific section of the node config (M7).
//!
//! The whole `[meritium]` table is optional in the TOML. When absent, the
//! node binary boots with no-op oracles for rewards / audits / verifications
//! and the resulting block stream is byte-identical to upstream Monad.
//!
//! When present, fields are individually optional too — flags govern whether
//! each oracle is wired live or a no-op. Defaults are conservative
//! (everything off, deterministic VRF seed) so a minimally-populated
//! `[meritium]` section produces a node that behaves like upstream until
//! flags are flipped.

use serde::Deserialize;

/// Meritium-specific node configuration (TOML `[meritium]` table).
///
/// All fields are optional. Use [`MeritiumConfig::default()`] to construct
/// the equivalent of an empty `[meritium]` section.
#[derive(Debug, Clone, Default, Deserialize)]
#[serde(deny_unknown_fields, default)]
pub struct MeritiumConfig {
    /// Toggle the PoAW reward oracle. When false, no reward credits are
    /// emitted as system transactions for Agent block rewards.
    pub rewards_enabled: bool,

    /// Toggle the VRF random audit oracle. When false, no audit
    /// system-transactions are emitted at epoch boundaries.
    pub audits_enabled: bool,

    /// Toggle the multi-Agent task verification oracle. When false, no
    /// verification system-transactions are emitted for finalised tasks.
    pub verifications_enabled: bool,

    /// Optional 32-byte hex VRF seed for deterministic audit selection in
    /// devnet / test scenarios. Production deployments should leave this
    /// `None` to derive a non-deterministic seed from chain state.
    ///
    /// Encoded as a hex string in TOML for readability:
    ///   `vrf_seed = "0x000102...1f"`
    pub vrf_seed: Option<String>,

    /// Multi-Agent verification quorum: a task result is finalised when
    /// `threshold_m` out of `threshold_n` selected verifiers submit
    /// matching result hashes. Devnet defaults: 2-of-3.
    pub threshold_m: u8,

    /// See `threshold_m`. `threshold_n >= threshold_m` is enforced at
    /// startup (via `MeritiumConfig::validate`).
    pub threshold_n: u8,

    /// Optional URL for an external PoAW scoring oracle. When `None`, the
    /// node uses the in-process scoring engine from `chain/poaw-engine`.
    pub poaw_endpoint: Option<String>,

    /// B1: toggle the AgentRegistry → AgentStateTable sync oracle. When
    /// true, the proposer reads `agent_registry_address` storage at the
    /// parent block height and emits one `0x1004 AgentRegistrationCall`
    /// per active agent each block. C++ side then persists the data
    /// into the AGENT_NIBBLE MPT partition. False (default) = oracle
    /// stays Noop, no 0x1004 emission.
    pub registrations_enabled: bool,

    /// B1: 20-byte hex address (with or without `0x` prefix) of the
    /// `AgentRegistry.sol` contract on this chain. Required when
    /// `registrations_enabled = true`. Validated at startup by
    /// `MeritiumConfig::validate`.
    pub agent_registry_address: Option<String>,

    /// C4 Phase 4.1 option B: 20-byte hex address of the on-chain
    /// `ValidatorRegistry.sol`. When set, monad-node wires
    /// `TriedbReader::valset_fn` to read the per-epoch validator set
    /// from this contract via `MeritiumValidatorOracle`. When `None`,
    /// BFT falls through to the existing FFI + boot-time
    /// validators.toml fallback. Validated at startup by
    /// `MeritiumConfig::validate`.
    pub validator_registry_address: Option<String>,
}

impl MeritiumConfig {
    /// Validate semantic constraints not expressible in serde / types.
    /// Returns a human-readable error string when invalid, `Ok(())`
    /// otherwise. Callers should invoke this once at startup.
    pub fn validate(&self) -> Result<(), String> {
        if self.threshold_n != 0 && self.threshold_m > self.threshold_n {
            return Err(format!(
                "meritium.threshold_m ({}) must be <= threshold_n ({})",
                self.threshold_m, self.threshold_n
            ));
        }
        if self.verifications_enabled && self.threshold_n == 0 {
            return Err(
                "meritium.verifications_enabled is true but threshold_n is 0; \
                 set threshold_m and threshold_n (e.g. 2-of-3)"
                    .to_string(),
            );
        }
        if let Some(seed) = &self.vrf_seed {
            let trimmed = seed.strip_prefix("0x").unwrap_or(seed);
            if trimmed.len() != 64 {
                return Err(format!(
                    "meritium.vrf_seed must be a 32-byte hex string \
                     (64 hex chars, optional 0x prefix); got {} chars",
                    trimmed.len()
                ));
            }
            if !trimmed.chars().all(|c| c.is_ascii_hexdigit()) {
                return Err(
                    "meritium.vrf_seed contains non-hex characters".to_string()
                );
            }
        }
        if self.registrations_enabled {
            let Some(addr) = &self.agent_registry_address else {
                return Err(
                    "meritium.registrations_enabled is true but \
                     agent_registry_address is not set"
                        .to_string(),
                );
            };
            let trimmed = addr.strip_prefix("0x").unwrap_or(addr);
            if trimmed.len() != 40 {
                return Err(format!(
                    "meritium.agent_registry_address must be a 20-byte \
                     hex address (40 hex chars, optional 0x prefix); \
                     got {} chars",
                    trimmed.len()
                ));
            }
            if !trimmed.chars().all(|c| c.is_ascii_hexdigit()) {
                return Err(
                    "meritium.agent_registry_address contains non-hex characters"
                        .to_string(),
                );
            }
        }
        // C4 Phase 4.1 option B: validate validator_registry_address
        // format if set. Empty == "use FFI/fallback only" (legacy
        // behaviour, valid). Non-empty must be 40 hex chars.
        if let Some(addr) = &self.validator_registry_address {
            let trimmed = addr.strip_prefix("0x").unwrap_or(addr);
            if trimmed.len() != 40 {
                return Err(format!(
                    "meritium.validator_registry_address must be a 20-byte \
                     hex address (40 hex chars, optional 0x prefix); \
                     got {} chars",
                    trimmed.len()
                ));
            }
            if !trimmed.chars().all(|c| c.is_ascii_hexdigit()) {
                return Err(
                    "meritium.validator_registry_address contains non-hex characters"
                        .to_string(),
                );
            }
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Empty `[meritium]` section parses to defaults.
    #[test]
    fn empty_meritium_section_parses() {
        let toml_text = "[meritium]\n";
        let cfg: TestWrapper = toml::from_str(toml_text).expect("parse");
        assert!(!cfg.meritium.rewards_enabled);
        assert!(!cfg.meritium.audits_enabled);
        assert!(!cfg.meritium.verifications_enabled);
        assert_eq!(cfg.meritium.threshold_m, 0);
        assert_eq!(cfg.meritium.threshold_n, 0);
        assert!(cfg.meritium.vrf_seed.is_none());
        assert!(cfg.meritium.poaw_endpoint.is_none());
        cfg.meritium.validate().expect("default config is valid");
    }

    /// Fully-populated `[meritium]` section round-trips through Deserialize.
    #[test]
    fn populated_meritium_section_parses() {
        let toml_text = r#"
[meritium]
rewards_enabled = true
audits_enabled = true
verifications_enabled = true
vrf_seed = "0x000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f"
threshold_m = 2
threshold_n = 3
poaw_endpoint = "https://poaw.example.io"
"#;
        let cfg: TestWrapper = toml::from_str(toml_text).expect("parse");
        let m = &cfg.meritium;
        assert!(m.rewards_enabled);
        assert!(m.audits_enabled);
        assert!(m.verifications_enabled);
        assert_eq!(m.threshold_m, 2);
        assert_eq!(m.threshold_n, 3);
        assert_eq!(
            m.vrf_seed.as_deref(),
            Some("0x000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f")
        );
        assert_eq!(m.poaw_endpoint.as_deref(), Some("https://poaw.example.io"));
        m.validate().expect("populated config is valid");
    }

    /// Unknown fields under `[meritium]` are rejected — guards against
    /// silent typos like `reward_enabled` (missing 's').
    #[test]
    fn unknown_meritium_field_rejected() {
        let toml_text = r#"
[meritium]
rewards_enabled = true
unknown_typo = "oops"
"#;
        let err = toml::from_str::<TestWrapper>(toml_text).expect_err("should reject");
        let msg = err.to_string();
        assert!(
            msg.contains("unknown") || msg.contains("unknown_typo"),
            "expected unknown-field error, got: {msg}"
        );
    }

    /// Verifications enabled without threshold_n is invalid.
    #[test]
    fn validate_rejects_verifications_without_threshold() {
        let cfg = MeritiumConfig {
            verifications_enabled: true,
            threshold_m: 0,
            threshold_n: 0,
            ..MeritiumConfig::default()
        };
        let err = cfg.validate().expect_err("should fail");
        assert!(err.contains("threshold_n"));
    }

    /// threshold_m > threshold_n is invalid.
    #[test]
    fn validate_rejects_m_greater_than_n() {
        let cfg = MeritiumConfig {
            threshold_m: 5,
            threshold_n: 3,
            ..MeritiumConfig::default()
        };
        let err = cfg.validate().expect_err("should fail");
        assert!(err.contains("threshold_m"));
    }

    /// Bad-length VRF seed is rejected.
    #[test]
    fn validate_rejects_short_vrf_seed() {
        let cfg = MeritiumConfig {
            vrf_seed: Some("0xdeadbeef".to_string()),
            ..MeritiumConfig::default()
        };
        let err = cfg.validate().expect_err("should fail");
        assert!(err.contains("hex"));
    }

    /// Non-hex VRF seed is rejected.
    #[test]
    fn validate_rejects_non_hex_vrf_seed() {
        // 64 chars but with non-hex 'g' inside.
        let cfg = MeritiumConfig {
            vrf_seed: Some(
                "g00000000000000000000000000000000000000000000000000000000000000".to_string(),
            ),
            ..MeritiumConfig::default()
        };
        let err = cfg.validate().expect_err("should fail");
        assert!(err.contains("hex"));
    }

    /// VRF seed with `0x` prefix is accepted as long as the trimmed length
    /// is 64 hex chars.
    #[test]
    fn validate_accepts_vrf_seed_with_or_without_0x_prefix() {
        let with_prefix = MeritiumConfig {
            vrf_seed: Some(format!("0x{}", "a".repeat(64))),
            ..MeritiumConfig::default()
        };
        with_prefix.validate().expect("with 0x prefix");

        let without_prefix = MeritiumConfig {
            vrf_seed: Some("a".repeat(64)),
            ..MeritiumConfig::default()
        };
        without_prefix.validate().expect("without 0x prefix");
    }

    // Internal wrapper that exercises serde on a struct with only the
    // `meritium` field — keeps the tests independent of the full
    // NodeConfig surface (which has many required fields).
    #[derive(Debug, Deserialize)]
    #[serde(deny_unknown_fields)]
    struct TestWrapper {
        meritium: MeritiumConfig,
    }
}
