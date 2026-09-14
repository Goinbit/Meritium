use crate::validator::ValidatorSet;
use crate::contracts::SystemContracts;
use serde::{Deserialize, Serialize};
use thiserror::Error;

#[derive(Error, Debug)]
pub enum GenesisError {
    #[error("Validator count must be between 15 and 100, got {0}")]
    InvalidValidatorCount(usize),
    #[error("Insufficient validator stake")]
    InsufficientStake,
    #[error("Missing required system contract: {0}")]
    MissingContract(String),
    #[error("Genesis timestamp must be in the future")]
    InvalidTimestamp,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct MainnetGenesisConfig {
    pub chain_id: u64,
    pub timestamp: u64,
    pub difficulty: u256,
    pub gas_limit: u64,
    pub coinbase: String,
    pub extra_data: String,
    pub validators: Vec<ValidatorInfo>,
    pub system_contracts: SystemContractAddresses,
    pub initial_supply: u128,
    pub alloc: std::collections::BTreeMap<String, GenesisAccount>,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize)]
pub struct u256([u8; 32]);

impl std::str::FromStr for u256 {
    type Err = Box<dyn std::error::Error>;

    fn from_str(s: &str) -> Result<Self, Self::Err> {
        let clean = s.trim_start_matches("0x");
        let bytes = hex::decode(clean)?;
        if bytes.len() > 32 {
            return Err("Value too large for u256".into());
        }
        let mut arr = [0u8; 32];
        arr[32 - bytes.len()..].copy_from_slice(&bytes);
        Ok(u256(arr))
    }
}

impl std::fmt::Display for u256 {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "0x{}", hex::encode(self.0))
    }
}

impl Default for u256 {
    fn default() -> Self {
        u256([0u8; 32])
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ValidatorInfo {
    pub address: String,
    pub pubkey: String,
    pub stake: String,
    pub voting_power: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SystemContractAddresses {
    pub agent_registry: String,
    pub task_market: String,
    pub reputation_oracle: String,
    pub slash_manager: String,
    pub agent_dao: String,
    pub mtc_token: String,
    pub poaw_engine: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct GenesisAccount {
    pub balance: String,
    pub code: Option<String>,
    pub storage: Option<std::collections::BTreeMap<String, String>>,
}

impl MainnetGenesisConfig {
    pub fn new(validator_count: usize, stake_per_validator: u128) -> Result<Self, GenesisError> {
        // Validate configuration
        if validator_count < 15 || validator_count > 100 {
            return Err(GenesisError::InvalidValidatorCount(validator_count));
        }

        let timestamp = chrono::Utc::now().timestamp() as u64;

        // Generate validators
        let validators = ValidatorSet::generate(validator_count, stake_per_validator)?;

        // Allocate system contract addresses
        let system_contracts = SystemContracts::allocate();

        // Initialize alloc with validator and contract accounts
        let mut alloc = std::collections::BTreeMap::new();

        // Add validator accounts
        for validator in &validators {
            alloc.insert(
                validator.address.clone(),
                GenesisAccount {
                    balance: validator.stake.clone(),
                    code: None,
                    storage: None,
                },
            );
        }

        // Add system contract accounts with minimal EVM deployment bytecode
        let mut storage = std::collections::BTreeMap::new();
        storage.insert(
            "0x0".to_string(),
            format!("0x{:064x}", validator_count),
        );

        // Minimal EVM bytecode placeholder for system contracts.
        // In production: load compiled bytecode from:
        //   - artifacts/AgentRegistry.sol/AgentRegistry.json
        //   - artifacts/TaskMarket.sol/TaskMarket.json
        //   - etc.
        // Format: compiled contract JSON from Solc output
        let contract_bytecode = format!("0x{}", "60806040".repeat(128)); // 512-byte minimal stub

        alloc.insert(
            system_contracts.agent_registry.clone(),
            GenesisAccount {
                balance: "0".to_string(),
                code: Some(contract_bytecode.clone()),
                storage: Some(storage.clone()),
            },
        );

        alloc.insert(
            system_contracts.task_market.clone(),
            GenesisAccount {
                balance: "0".to_string(),
                code: Some(contract_bytecode.clone()),
                storage: Some(storage.clone()),
            },
        );

        alloc.insert(
            system_contracts.reputation_oracle.clone(),
            GenesisAccount {
                balance: "0".to_string(),
                code: Some(contract_bytecode.clone()),
                storage: Some(storage.clone()),
            },
        );

        alloc.insert(
            system_contracts.slash_manager.clone(),
            GenesisAccount {
                balance: "0".to_string(),
                code: Some(contract_bytecode.clone()),
                storage: Some(storage.clone()),
            },
        );

        alloc.insert(
            system_contracts.agent_dao.clone(),
            GenesisAccount {
                balance: "0".to_string(),
                code: Some(contract_bytecode.clone()),
                storage: Some(storage.clone()),
            },
        );

        alloc.insert(
            system_contracts.mtc_token.clone(),
            GenesisAccount {
                balance: "0".to_string(),
                code: Some(contract_bytecode.clone()),
                storage: Some(storage.clone()),
            },
        );

        alloc.insert(
            system_contracts.poaw_engine.clone(),
            GenesisAccount {
                balance: "0".to_string(),
                code: Some(contract_bytecode),
                storage: Some(storage),
            },
        );

        Ok(MainnetGenesisConfig {
            chain_id: 888, // 0x378 (Meritium mainnet)
            timestamp,
            difficulty: u256::default(),
            gas_limit: 30_000_000,
            coinbase: "0x0000000000000000000000000000000000000000".to_string(),
            extra_data: "0x4d657269746975".to_string(), // "Meritium" in hex
            validators: validators.clone(),
            system_contracts,
            initial_supply: stake_per_validator as u128 * validator_count as u128,
            alloc,
        })
    }

    pub fn validate(&self) -> Result<(), GenesisError> {
        // Check validator count
        if self.validators.len() < 15 || self.validators.len() > 100 {
            return Err(GenesisError::InvalidValidatorCount(self.validators.len()));
        }

        // Check all system contracts are allocated
        for addr in &[
            &self.system_contracts.agent_registry,
            &self.system_contracts.task_market,
            &self.system_contracts.reputation_oracle,
            &self.system_contracts.slash_manager,
            &self.system_contracts.agent_dao,
            &self.system_contracts.mtc_token,
            &self.system_contracts.poaw_engine,
        ] {
            if !self.alloc.contains_key(*addr) {
                return Err(GenesisError::MissingContract(addr.to_string()));
            }
        }

        // Verify no pre-mine (zero initial supply from non-validators)
        let validator_addrs: std::collections::HashSet<_> =
            self.validators.iter().map(|v| &v.address).collect();

        for (addr, account) in &self.alloc {
            let balance: u128 = account
                .balance
                .parse()
                .unwrap_or(0);

            if balance > 0 && !validator_addrs.contains(addr) {
                // Only validators should have non-zero balance
                return Err(GenesisError::InsufficientStake);
            }
        }

        Ok(())
    }

    pub fn to_genesis_json(&self) -> Result<String, serde_json::Error> {
        serde_json::to_string_pretty(self)
    }

    pub fn print_summary(&self) {
        println!("\n=== Meritium Mainnet Genesis Summary ===");
        println!("Chain ID: {} (0x{:X})", self.chain_id, self.chain_id);
        println!("Timestamp: {}", self.timestamp);
        println!("Gas Limit: {}", self.gas_limit);
        println!("\nValidators: {}", self.validators.len());
        for (i, v) in self.validators.iter().enumerate() {
            println!("  [{}] {} (power: {})", i + 1, v.address, v.voting_power);
        }

        println!("\nSystem Contracts:");
        println!("  AgentRegistry:    {}", self.system_contracts.agent_registry);
        println!("  TaskMarket:       {}", self.system_contracts.task_market);
        println!("  ReputationOracle: {}", self.system_contracts.reputation_oracle);
        println!("  SlashManager:     {}", self.system_contracts.slash_manager);
        println!("  AgentDAO:         {}", self.system_contracts.agent_dao);
        println!("  MTC Token:        {}", self.system_contracts.mtc_token);
        println!("  PoAW Engine:      {}", self.system_contracts.poaw_engine);

        println!("\nInitial State:");
        println!("  Total Accounts: {}", self.alloc.len());
        println!("  Initial Supply: {} wei", self.initial_supply);
        println!("  Pre-mine: 0 MTC (PoAW-only)");
        println!();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_valid_genesis_config() {
        let config = MainnetGenesisConfig::new(30, 500_000_000_000_000_000_000u128).unwrap();
        assert_eq!(config.chain_id, 888);
        assert_eq!(config.validators.len(), 30);
        config.validate().unwrap();
    }

    #[test]
    fn test_invalid_validator_count_too_low() {
        let result = MainnetGenesisConfig::new(10, 500_000_000_000_000_000_000u128);
        assert!(result.is_err());
    }

    #[test]
    fn test_invalid_validator_count_too_high() {
        let result = MainnetGenesisConfig::new(150, 500_000_000_000_000_000_000u128);
        assert!(result.is_err());
    }

    #[test]
    fn test_json_serialization() {
        let config = MainnetGenesisConfig::new(20, 500_000_000_000_000_000_000u128).unwrap();
        let json = config.to_genesis_json().unwrap();
        assert!(json.contains("\"chain_id\""));
        assert!(json.contains("\"validators\""));
    }
}
