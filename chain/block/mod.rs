//! Meritium 区块模块 / Meritium Block Module
//!
//! M3 模块 - AgentBlockHeader 扩展 + Agent 状态分区
//!
//! 本模块实现：
//! 1. **AgentBlockHeader** - 扩展的 EVM 区块头，包含 Agent 相关字段
//! 2. **AgentStatePartition** - Agent 状态的独立分区管理
//! 3. **支持类型** - H256, H64, U256, Address, Bytes, Bloom 等基础类型
//!
//! 模块结构：
//! ```text
//! block/
//! ├── mod.rs (此文件)
//! ├── types.rs (基础类型定义)
//! ├── header.rs (区块头实现)
//! └── state_partition.rs (Agent 状态分区实现)
//! ```
//!
//! 关键设计原则：
//! - **Agent 状态独立分区**：Agent 状态从全局 State Trie 中分离，独立维护 Merkle 树
//! - **高效查询与证明**：支持快速的状态查询、Merkle 证明生成与验证
//! - **EVM 兼容性**：保持标准 EVM 区块头的所有字段，只做扩展不做修改

pub mod header;
pub mod state_partition;
pub mod types;

// ============================================================================
// 重新导出公共类型 / Re-exports
// ============================================================================

pub use header::AgentBlockHeader;
pub use state_partition::{AgentState, AgentStatePartition, MerkleProof, SlashRecord};
pub use types::{
    Address, AgentId, AgentTier, BlockError, BlockResult, Bloom, Bytes, SlashLevel, H256, H64, U256,
};

// ============================================================================
// 模块公共接口 / Public Module Interface
// ============================================================================

/// 区块模块的核心组件 / Core components of the block module
pub mod prelude {
    pub use super::{
        header::AgentBlockHeader,
        state_partition::{AgentState, AgentStatePartition, MerkleProof, SlashRecord},
        types::*,
    };
}

// ============================================================================
// 构建器模式辅助函数 / Builder Pattern Helpers
// ============================================================================

/// 用于构建 AgentBlockHeader 的构建器 / Builder for AgentBlockHeader
#[derive(Clone, Debug)]
pub struct AgentBlockHeaderBuilder {
    parent_hash: H256,
    ommers_hash: H256,
    beneficiary: Address,
    state_root: H256,
    transactions_root: H256,
    receipts_root: H256,
    logs_bloom: Bloom,
    difficulty: U256,
    number: u64,
    gas_limit: u64,
    gas_used: u64,
    timestamp: u64,
    extra_data: Bytes,
    mix_hash: H256,
    nonce: H64,
    base_fee_per_gas: Option<u64>,
    agent_state_root: H256,
    agent_tx_count: u32,
    active_agent_count: u32,
    total_tasks_completed: u64,
    poaw_rewards_minted: U256,
    validator_agent_id: AgentId,
    epoch: u64,
}

impl AgentBlockHeaderBuilder {
    /// 创建新的构建器 / Create a new builder
    pub fn new() -> Self {
        AgentBlockHeaderBuilder {
            parent_hash: H256::zero(),
            ommers_hash: H256::zero(),
            beneficiary: Address::zero(),
            state_root: H256::zero(),
            transactions_root: H256::zero(),
            receipts_root: H256::zero(),
            logs_bloom: Bloom::new(),
            difficulty: U256::zero(),
            number: 0,
            gas_limit: 30_000_000,
            gas_used: 0,
            timestamp: 0,
            extra_data: Bytes::new(),
            mix_hash: H256::zero(),
            nonce: H64::zero(),
            base_fee_per_gas: Some(1_000_000_000),
            agent_state_root: H256::zero(),
            agent_tx_count: 0,
            active_agent_count: 0,
            total_tasks_completed: 0,
            poaw_rewards_minted: U256::zero(),
            validator_agent_id: AgentId::zero(),
            epoch: 0,
        }
    }

    pub fn parent_hash(mut self, hash: H256) -> Self {
        self.parent_hash = hash;
        self
    }

    pub fn beneficiary(mut self, addr: Address) -> Self {
        self.beneficiary = addr;
        self
    }

    pub fn state_root(mut self, hash: H256) -> Self {
        self.state_root = hash;
        self
    }

    pub fn transactions_root(mut self, hash: H256) -> Self {
        self.transactions_root = hash;
        self
    }

    pub fn receipts_root(mut self, hash: H256) -> Self {
        self.receipts_root = hash;
        self
    }

    pub fn number(mut self, num: u64) -> Self {
        self.number = num;
        self
    }

    pub fn gas_limit(mut self, limit: u64) -> Self {
        self.gas_limit = limit;
        self
    }

    pub fn gas_used(mut self, used: u64) -> Self {
        self.gas_used = used;
        self
    }

    pub fn timestamp(mut self, ts: u64) -> Self {
        self.timestamp = ts;
        self
    }

    pub fn agent_state_root(mut self, hash: H256) -> Self {
        self.agent_state_root = hash;
        self
    }

    pub fn agent_tx_count(mut self, count: u32) -> Self {
        self.agent_tx_count = count;
        self
    }

    pub fn active_agent_count(mut self, count: u32) -> Self {
        self.active_agent_count = count;
        self
    }

    pub fn total_tasks_completed(mut self, count: u64) -> Self {
        self.total_tasks_completed = count;
        self
    }

    pub fn poaw_rewards_minted(mut self, rewards: U256) -> Self {
        self.poaw_rewards_minted = rewards;
        self
    }

    pub fn validator_agent_id(mut self, agent_id: AgentId) -> Self {
        self.validator_agent_id = agent_id;
        self
    }

    pub fn epoch(mut self, epoch: u64) -> Self {
        self.epoch = epoch;
        self
    }

    /// 构建 AgentBlockHeader / Build the AgentBlockHeader
    pub fn build(self) -> AgentBlockHeader {
        AgentBlockHeader::new(
            self.parent_hash,
            self.ommers_hash,
            self.beneficiary,
            self.state_root,
            self.transactions_root,
            self.receipts_root,
            self.logs_bloom,
            self.difficulty,
            self.number,
            self.gas_limit,
            self.gas_used,
            self.timestamp,
            self.extra_data,
            self.mix_hash,
            self.nonce,
            self.base_fee_per_gas,
            self.agent_state_root,
            self.agent_tx_count,
            self.active_agent_count,
            self.total_tasks_completed,
            self.poaw_rewards_minted,
            self.validator_agent_id,
            self.epoch,
        )
    }
}

impl Default for AgentBlockHeaderBuilder {
    fn default() -> Self {
        Self::new()
    }
}

// ============================================================================
// 集成测试 / Integration Tests
// ============================================================================

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_block_module_integration() {
        // 创建 Agent 状态分区
        let mut partition = AgentStatePartition::new();

        // 创建几个 Agent
        for i in 0..3 {
            let agent_id = AgentId::new(H256::new([i as u8; 32]));
            let wallet = Address::new([(i + 10) as u8; 20]);
            let state = AgentState::new(agent_id, wallet, AgentTier::Tier1, 1000);
            partition.register_agent(state).unwrap();
        }

        // 计算 Merkle 根
        let root = partition.compute_partition_root().unwrap();
        assert!(!root.is_zero());

        // 构建区块头
        let header = AgentBlockHeaderBuilder::new()
            .number(1)
            .timestamp(1000)
            .state_root(H256::new([1u8; 32]))
            .agent_state_root(root)
            .agent_tx_count(5)
            .active_agent_count(partition.active_agent_count())
            .build();

        assert_eq!(header.number(), 1);
        assert_eq!(header.agent_state_root(), root);
        assert_eq!(header.agent_tx_count(), 5);

        // 验证区块头
        assert!(header.verify().is_ok());
    }

    #[test]
    fn test_agent_state_proof_workflow() {
        let mut partition = AgentStatePartition::new();

        // 注册 Agent
        let agent_id = AgentId::new(H256::new([5u8; 32]));
        let wallet = Address::new([15u8; 20]);
        let state = AgentState::new(agent_id, wallet, AgentTier::Tier2, 2000);
        partition.register_agent(state).unwrap();
        // 添加第二个 Agent，确保 Merkle 证明路径至少包含一个兄弟节点
        let second_agent_id = AgentId::new(H256::new([6u8; 32]));
        let second_wallet = Address::new([16u8; 20]);
        let second_state = AgentState::new(second_agent_id, second_wallet, AgentTier::Tier1, 2001);
        partition.register_agent(second_state).unwrap();

        // 计算 Merkle 根
        partition.compute_partition_root().unwrap();

        // 生成证明
        let proof = partition.create_state_proof(agent_id).unwrap();
        assert!(!proof.path.is_empty());

        // 验证证明
        let valid = partition.verify_state_proof(agent_id, &proof).unwrap();
        assert!(valid);
    }

    #[test]
    fn test_builder_pattern() {
        let header = AgentBlockHeaderBuilder::new()
            .number(42)
            .timestamp(1234567890)
            .gas_limit(20_000_000)
            .gas_used(5_000_000)
            .build();

        assert_eq!(header.number(), 42);
        assert_eq!(header.timestamp(), 1234567890);
        assert_eq!(header.gas_limit(), 20_000_000);
        assert_eq!(header.gas_used(), 5_000_000);
    }
}
