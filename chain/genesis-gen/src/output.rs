use serde::{Deserialize, Serialize};
use crate::config::{ValidatorInfo, SystemContractAddresses, GenesisAccount};

/// Genesis JSON output format for Meritium mainnet
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct GenesisJson {
    #[serde(rename = "config")]
    pub chain_config: ChainConfig,
    pub timestamp: String,
    pub gasLimit: String,
    pub difficulty: String,
    pub mixHash: String,
    pub coinbase: String,
    pub extraData: String,
    pub nonce: String,
    pub number: String,
    pub parentHash: String,
    pub transactions: Vec<String>,
    pub alloc: std::collections::BTreeMap<String, AllocAccount>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ChainConfig {
    pub chainId: u64,
    pub homesteadBlock: u64,
    pub eip150Block: u64,
    pub eip155Block: u64,
    pub eip158Block: u64,
    pub byzantiumBlock: u64,
    pub constantinopleBlock: u64,
    pub petersburgBlock: u64,
    pub istanbulBlock: u64,
    pub berlinBlock: u64,
    pub londonBlock: u64,
    #[serde(rename = "meritium")]
    pub meritium_config: MeritiumConfig,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct MeritiumConfig {
    pub validators: Vec<ValidatorAlloc>,
    pub systemContracts: SystemContractAlloc,
    pub poawEnabled: bool,
    pub consensusEngine: String,
    pub maxValidators: u64,
    pub minValidators: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ValidatorAlloc {
    pub address: String,
    pub pubkey: String,
    pub votingPower: u64,
    pub stake: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SystemContractAlloc {
    pub agentRegistry: String,
    pub taskMarket: String,
    pub reputationOracle: String,
    pub slashManager: String,
    pub agentDAO: String,
    pub mtcToken: String,
    pub poawEngine: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AllocAccount {
    pub balance: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub code: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub storage: Option<std::collections::BTreeMap<String, String>>,
}

pub struct GenesisOutputBuilder;

impl GenesisOutputBuilder {
    pub fn build(
        chain_id: u64,
        timestamp: u64,
        validators: Vec<ValidatorInfo>,
        system_contracts: &SystemContractAddresses,
        alloc: std::collections::BTreeMap<String, GenesisAccount>,
    ) -> GenesisJson {
        let validator_allocs: Vec<ValidatorAlloc> = validators
            .iter()
            .map(|v| ValidatorAlloc {
                address: v.address.clone(),
                pubkey: v.pubkey.clone(),
                votingPower: v.voting_power,
                stake: v.stake.clone(),
            })
            .collect();

        let system_contract_alloc = SystemContractAlloc {
            agentRegistry: system_contracts.agent_registry.clone(),
            taskMarket: system_contracts.task_market.clone(),
            reputationOracle: system_contracts.reputation_oracle.clone(),
            slashManager: system_contracts.slash_manager.clone(),
            agentDAO: system_contracts.agent_dao.clone(),
            mtcToken: system_contracts.mtc_token.clone(),
            poawEngine: system_contracts.poaw_engine.clone(),
        };

        let alloc_out = alloc
            .into_iter()
            .map(|(addr, acc)| {
                (
                    addr,
                    AllocAccount {
                        balance: acc.balance,
                        code: acc.code,
                        storage: acc.storage,
                    },
                )
            })
            .collect();

        GenesisJson {
            chain_config: ChainConfig {
                chainId: chain_id,
                homesteadBlock: 0,
                eip150Block: 0,
                eip155Block: 0,
                eip158Block: 0,
                byzantiumBlock: 0,
                constantinopleBlock: 0,
                petersburgBlock: 0,
                istanbulBlock: 0,
                berlinBlock: 0,
                londonBlock: 0,
                meritium_config: MeritiumConfig {
                    validators: validator_allocs,
                    systemContracts: system_contract_alloc,
                    poawEnabled: true,
                    consensusEngine: "MonadBFT".to_string(),
                    maxValidators: 100,
                    minValidators: 15,
                },
            },
            timestamp: timestamp.to_string(),
            gasLimit: "0x1c9c380".to_string(), // 30,000,000
            difficulty: "0x1".to_string(),
            mixHash: "0x0000000000000000000000000000000000000000000000000000000000000000"
                .to_string(),
            coinbase: "0x0000000000000000000000000000000000000000".to_string(),
            extraData: "0x4d657269746975".to_string(), // "Meritium"
            nonce: "0x0".to_string(),
            number: "0x0".to_string(),
            parentHash: "0x0000000000000000000000000000000000000000000000000000000000000000"
                .to_string(),
            transactions: vec![],
            alloc: alloc_out,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_genesis_json_structure() {
        let validators = vec![ValidatorAlloc {
            address: "0x123".to_string(),
            pubkey: "0x456".to_string(),
            votingPower: 1,
            stake: "1000".to_string(),
        }];

        let system_contracts = SystemContractAddresses {
            agent_registry: "0x1000".to_string(),
            task_market: "0x1001".to_string(),
            reputation_oracle: "0x1002".to_string(),
            slash_manager: "0x1003".to_string(),
            agent_dao: "0x1004".to_string(),
            mtc_token: "0x1005".to_string(),
            poaw_engine: "0x1006".to_string(),
        };

        let mut alloc = std::collections::BTreeMap::new();
        alloc.insert(
            "0x123".to_string(),
            GenesisAccount {
                balance: "1000".to_string(),
                code: None,
                storage: None,
            },
        );

        let genesis = GenesisOutputBuilder::build(888, 1234567890, vec![], &system_contracts, alloc);

        assert_eq!(genesis.chain_config.chainId, 888);
        assert_eq!(genesis.chain_config.meritium_config.consensusEngine, "MonadBFT");
        assert!(genesis.chain_config.meritium_config.poawEnabled);
    }
}
