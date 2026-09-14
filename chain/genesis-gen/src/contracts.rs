use crate::config::SystemContractAddresses;

pub struct SystemContracts;

impl SystemContracts {
    /// Allocate system contract addresses at fixed locations
    /// Following Ethereum convention with low-numbered addresses
    pub fn allocate() -> SystemContractAddresses {
        SystemContractAddresses {
            // Reserved addresses for system contracts
            // 0x1000 - 0x1006: System contracts (Meritium-specific)
            agent_registry: "0x1000000000000000000000000000000000001000".to_string(),
            task_market: "0x1000000000000000000000000000000000001001".to_string(),
            reputation_oracle: "0x1000000000000000000000000000000000001002".to_string(),
            slash_manager: "0x1000000000000000000000000000000000001003".to_string(),
            agent_dao: "0x1000000000000000000000000000000000001004".to_string(),
            mtc_token: "0x1000000000000000000000000000000000001005".to_string(),
            poaw_engine: "0x1000000000000000000000000000000000001006".to_string(),
        }
    }

    /// Validate that all system contracts are properly allocated
    pub fn validate(contracts: &SystemContractAddresses) -> bool {
        // Check all addresses are valid Ethereum format
        for addr in &[
            &contracts.agent_registry,
            &contracts.task_market,
            &contracts.reputation_oracle,
            &contracts.slash_manager,
            &contracts.agent_dao,
            &contracts.mtc_token,
            &contracts.poaw_engine,
        ] {
            if !addr.starts_with("0x") || addr.len() != 42 {
                return false;
            }
        }

        // Check no duplicates
        let mut addrs = vec![
            contracts.agent_registry.clone(),
            contracts.task_market.clone(),
            contracts.reputation_oracle.clone(),
            contracts.slash_manager.clone(),
            contracts.agent_dao.clone(),
            contracts.mtc_token.clone(),
            contracts.poaw_engine.clone(),
        ];

        addrs.sort();
        for i in 0..addrs.len() - 1 {
            if addrs[i] == addrs[i + 1] {
                return false;
            }
        }

        true
    }

    /// Get system contract descriptions for documentation
    pub fn descriptions() -> Vec<(&'static str, &'static str)> {
        vec![
            ("AgentRegistry", "Manages agent registration, identity, and profiles"),
            ("TaskMarket", "Task publishing, matching, and lifecycle management"),
            (
                "ReputationOracle",
                "Stores and updates agent reputation scores",
            ),
            (
                "SlashManager",
                "Handles penalties for byzantine/malicious agents",
            ),
            ("AgentDAO", "Governance contracts for agent community voting"),
            ("MTC Token", "Meritium Coin (MTC) ERC-20 token contract"),
            ("PoAW Engine", "Proof-of-Agent-Work scoring and reward distribution"),
        ]
    }

    /// Initialize system contract storage
    pub fn initial_storage() -> std::collections::BTreeMap<String, String> {
        let mut storage = std::collections::BTreeMap::new();

        // Agent registry: validator count
        storage.insert(
            "0x0".to_string(),
            format!("0x{:064x}", 0), // Version 0
        );

        // Task market: empty state
        storage.insert(
            "0x1".to_string(),
            "0x0".to_string(), // No tasks at genesis
        );

        // Reputation oracle: baseline reputation
        storage.insert(
            "0x2".to_string(),
            format!("0x{:064x}", 500), // Baseline reputation: 500
        );

        // Slash manager: no slashes yet
        storage.insert(
            "0x3".to_string(),
            "0x0".to_string(), // No slash events
        );

        // AgentDAO: no governance yet
        storage.insert(
            "0x4".to_string(),
            "0x0".to_string(), // No active proposals
        );

        // MTC Token: total supply = validator count * stake
        storage.insert(
            "0x5".to_string(),
            format!("0x{:064x}", 1_000_000_000u64), // Total supply cap: 1B MTC
        );

        // PoAW Engine: reward pool
        storage.insert(
            "0x6".to_string(),
            "0x0".to_string(), // Reward pool starts at 0
        );

        storage
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_allocate_contracts() {
        let contracts = SystemContracts::allocate();

        assert!(contracts.agent_registry.starts_with("0x"));
        assert!(contracts.task_market.starts_with("0x"));
        assert!(contracts.reputation_oracle.starts_with("0x"));
        assert!(contracts.slash_manager.starts_with("0x"));
        assert!(contracts.agent_dao.starts_with("0x"));
        assert!(contracts.mtc_token.starts_with("0x"));
        assert!(contracts.poaw_engine.starts_with("0x"));
    }

    #[test]
    fn test_contract_validation() {
        let contracts = SystemContracts::allocate();
        assert!(SystemContracts::validate(&contracts));
    }

    #[test]
    fn test_unique_addresses() {
        let contracts = SystemContracts::allocate();

        let addrs = vec![
            &contracts.agent_registry,
            &contracts.task_market,
            &contracts.reputation_oracle,
            &contracts.slash_manager,
            &contracts.agent_dao,
            &contracts.mtc_token,
            &contracts.poaw_engine,
        ];

        let mut unique = std::collections::HashSet::new();
        for addr in addrs {
            assert!(unique.insert(addr));
        }
    }

    #[test]
    fn test_initial_storage() {
        let storage = SystemContracts::initial_storage();
        assert!(!storage.is_empty());
        assert!(storage.contains_key("0x0"));
        assert!(storage.contains_key("0x5")); // MTC total supply
    }

    #[test]
    fn test_descriptions() {
        let descs = SystemContracts::descriptions();
        assert_eq!(descs.len(), 7);
    }
}
