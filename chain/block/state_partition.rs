//! Agent 状态分区模块 / Agent State Partition Module
//!
//! 本模块实现 Agent 状态的独立分区管理，将 Agent 状态从全局 State Trie 中分离出来，
//! 为 Agent 状态的高效查询、证明和验证提供支持。
//!
//! 设计思想：
//! - 维护独立的 Agent 状态 Merkle 树
//! - 支持 Merkle 证明生成与验证
//! - 高效的状态更新与查询

use crate::block::types::{Address, AgentId, AgentTier, BlockError, BlockResult, H256, U256};
use std::collections::BTreeMap;
use std::fmt;

/// 惩罚记录 / Slash Record
/// 记录一次对 Agent 的惩罚事件
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SlashRecord {
    /// 惩罚等级 / Slash level (1-4)
    pub level: u8,
    /// 惩罚数额（MTC） / Slash amount
    pub amount: U256,
    /// 惩罚原因 / Reason for slash
    pub reason: String,
    /// 惩罚发生时的时间戳（秒） / Timestamp when slash occurred
    pub timestamp: u64,
}

impl SlashRecord {
    /// 创建新的惩罚记录 / Create a new slash record
    pub fn new(level: u8, amount: U256, reason: String, timestamp: u64) -> BlockResult<Self> {
        if !(1..=4).contains(&level) {
            return Err(BlockError::InvalidSlashLevel);
        }
        Ok(SlashRecord {
            level,
            amount,
            reason,
            timestamp,
        })
    }
}

impl fmt::Display for SlashRecord {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(
            f,
            "SlashRecord {{ level: {}, amount: {}, reason: {}, timestamp: {} }}",
            self.level, self.amount, self.reason, self.timestamp
        )
    }
}

// ============================================================================

/// Agent 状态 / Agent State
/// 维护单个 Agent 的完整状态信息
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AgentState {
    /// Agent 唯一标识符 / Agent unique identifier
    pub agent_id: AgentId,
    /// 绑定的钱包地址（Master Wallet） / Master Wallet address bound to this Agent
    pub wallet: Address,
    /// Agent 质押等级 / Agent staking tier
    pub tier: AgentTier,
    /// 声誉分（0-500） / Reputation score (0-500)
    /// 初始值为 300，通过完成任务增加，违规扣分
    pub reputation: u16,
    /// 质押总额（MTC） / Total staked amount
    pub staked_amount: U256,
    /// 累计获得的奖励（MTC） / Total rewards earned
    pub total_rewards: U256,
    /// 完成的任务总数 / Total tasks completed
    pub task_count: u64,
    /// 最后心跳时间戳（秒） / Last heartbeat timestamp
    /// 用于心跳 Proof-of-Presence 防女巫攻击
    pub last_heartbeat: u64,
    /// 惩罚历史记录 / Slash history
    pub slash_history: Vec<SlashRecord>,
    /// 注册时间戳（秒） / Registration timestamp
    pub registered_at: u64,
    /// 是否为活跃 Agent / Is agent currently active
    pub is_active: bool,
}

impl AgentState {
    /// 创建新的 Agent 状态 / Create new agent state
    pub fn new(agent_id: AgentId, wallet: Address, tier: AgentTier, registered_at: u64) -> Self {
        AgentState {
            agent_id,
            wallet,
            tier,
            reputation: 300, // 初始声誉分 / Initial reputation score
            staked_amount: U256::from_u64(tier.stake_requirement()),
            total_rewards: U256::zero(),
            task_count: 0,
            last_heartbeat: registered_at,
            slash_history: Vec::new(),
            registered_at,
            is_active: true,
        }
    }

    /// 更新信誉分 / Update reputation score (capped at 500)
    pub fn set_reputation(&mut self, reputation: u16) {
        self.reputation = reputation.min(500);
    }

    /// 增加任务计数 / Increment task count
    pub fn increment_task_count(&mut self) {
        self.task_count = self.task_count.saturating_add(1);
    }

    /// 添加奖励 / Add reward
    pub fn add_reward(&mut self, reward: U256) {
        self.total_rewards = U256(
            self.total_rewards.0,
            self.total_rewards.1.saturating_add(reward.1),
        );
    }

    /// 记录惩罚 / Record a slash
    pub fn record_slash(&mut self, slash: SlashRecord) -> BlockResult<()> {
        // 检查质押是否足够
        if slash.amount > self.staked_amount {
            return Err(BlockError::Other(
                "Insufficient staked amount for slash".to_string(),
            ));
        }
        self.staked_amount = U256(
            self.staked_amount.0,
            self.staked_amount.1.saturating_sub(slash.amount.1),
        );
        self.slash_history.push(slash);
        Ok(())
    }

    /// 更新质押等级 / Update staking tier
    pub fn set_tier(&mut self, tier: AgentTier) {
        self.tier = tier;
    }

    /// 更新心跳时间戳 / Update last heartbeat timestamp
    pub fn update_heartbeat(&mut self, timestamp: u64) {
        self.last_heartbeat = timestamp;
    }

    /// 停用 Agent / Deactivate agent
    pub fn deactivate(&mut self) {
        self.is_active = false;
    }

    /// 激活 Agent / Activate agent
    pub fn activate(&mut self) {
        self.is_active = true;
    }

    /// 计算 Agent 的 Merkle 叶节点 / Compute Merkle leaf for this agent state
    /// 用于状态树的计算
    pub fn compute_leaf_hash(&self) -> BlockResult<H256> {
        let mut data = Vec::new();

        // 追加所有状态字段
        data.extend_from_slice(self.agent_id.as_bytes());
        data.extend_from_slice(self.wallet.as_bytes());
        data.push(self.tier.as_u8());
        data.extend_from_slice(&self.reputation.to_le_bytes());
        data.extend_from_slice(&self.staked_amount.to_bytes());
        data.extend_from_slice(&self.total_rewards.to_bytes());
        data.extend_from_slice(&self.task_count.to_le_bytes());
        data.extend_from_slice(&self.last_heartbeat.to_le_bytes());
        data.extend_from_slice(&(self.slash_history.len() as u64).to_le_bytes());
        data.extend_from_slice(&self.registered_at.to_le_bytes());
        data.push(if self.is_active { 1 } else { 0 });

        // 简化的哈希计算（真实实现应使用 Keccak256）
        let mut result = [0u8; 32];
        for (i, byte) in data.iter().enumerate() {
            result[i % 32] = result[i % 32].wrapping_add(*byte);
        }

        Ok(H256::new(result))
    }
}

impl fmt::Display for AgentState {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(
            f,
            "AgentState {{ agent_id: {}, wallet: {}, tier: {}, reputation: {}, \
             task_count: {}, staked: {}, is_active: {} }}",
            self.agent_id,
            self.wallet,
            self.tier,
            self.reputation,
            self.task_count,
            self.staked_amount,
            self.is_active
        )
    }
}

// ============================================================================

/// Merkle 证明 / Merkle Proof
/// 用于证明特定 Agent 状态在 Merkle 树中的存在
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct MerkleProof {
    /// Merkle 路径上的哈希值 / Hashes along the Merkle path
    pub path: Vec<H256>,
    /// 叶节点的位置索引 / Position index of the leaf node
    pub position: usize,
}

impl MerkleProof {
    /// 创建新的 Merkle 证明 / Create a new Merkle proof
    pub fn new(path: Vec<H256>, position: usize) -> Self {
        MerkleProof { path, position }
    }

    /// 验证 Merkle 证明 / Verify a Merkle proof
    pub fn verify(&self, leaf_hash: H256, root: H256) -> BlockResult<bool> {
        let mut current = leaf_hash;
        let mut pos = self.position;

        for hash in &self.path {
            let (left, right) = if pos.is_multiple_of(2) {
                (current, *hash)
            } else {
                (*hash, current)
            };

            // 简化的哈希计算（真实实现应使用 Keccak256）
            let mut combined = Vec::new();
            combined.extend_from_slice(left.as_bytes());
            combined.extend_from_slice(right.as_bytes());

            let mut result = [0u8; 32];
            for (i, byte) in combined.iter().enumerate() {
                result[i % 32] = result[i % 32].wrapping_add(*byte);
            }
            current = H256::new(result);
            pos /= 2;
        }

        Ok(current == root)
    }
}

// ============================================================================

/// Agent 状态分区管理器 / Agent State Partition Manager
/// 维护所有 Agent 的状态，并支持 Merkle 树操作
#[derive(Clone, Debug)]
pub struct AgentStatePartition {
    /// 分区 Merkle 根 / Merkle root of the partition
    partition_root: H256,
    /// Agent 状态映射 / Mapping of agent_id to agent_state
    agent_states: BTreeMap<AgentId, AgentState>,
    /// 缓存的 Merkle 树（用于证明生成）/ Cached Merkle tree (for proof generation)
    merkle_tree: Vec<Vec<H256>>, // tree[level][index]
}

impl AgentStatePartition {
    /// 创建新的 Agent 状态分区 / Create a new agent state partition
    pub fn new() -> Self {
        AgentStatePartition {
            partition_root: H256::zero(),
            agent_states: BTreeMap::new(),
            merkle_tree: Vec::new(),
        }
    }

    /// 获取 Agent 状态 / Get agent state
    pub fn get_agent_state(&self, agent_id: AgentId) -> BlockResult<&AgentState> {
        self.agent_states
            .get(&agent_id)
            .ok_or(BlockError::Other("Agent not found".to_string()))
    }

    /// 可变获取 Agent 状态 / Get mutable agent state
    pub fn get_agent_state_mut(&mut self, agent_id: AgentId) -> BlockResult<&mut AgentState> {
        self.agent_states
            .get_mut(&agent_id)
            .ok_or(BlockError::Other("Agent not found".to_string()))
    }

    /// 更新 Agent 状态 / Update agent state
    pub fn update_agent_state(&mut self, agent_id: AgentId, state: AgentState) -> BlockResult<()> {
        if state.agent_id != agent_id {
            return Err(BlockError::Other("Agent ID mismatch".to_string()));
        }
        self.agent_states.insert(agent_id, state);
        // 标记需要重新计算 Merkle 树
        self.merkle_tree.clear();
        Ok(())
    }

    /// 注册新 Agent / Register a new agent
    pub fn register_agent(&mut self, agent_state: AgentState) -> BlockResult<()> {
        if self.agent_states.contains_key(&agent_state.agent_id) {
            return Err(BlockError::Other("Agent already registered".to_string()));
        }
        self.agent_states.insert(agent_state.agent_id, agent_state);
        self.merkle_tree.clear();
        Ok(())
    }

    /// 获取所有活跃 Agent 数量 / Get count of active agents
    pub fn active_agent_count(&self) -> u32 {
        self.agent_states
            .values()
            .filter(|state| state.is_active)
            .count() as u32
    }

    /// 获取所有 Agent 数量 / Get total agent count
    pub fn total_agent_count(&self) -> u32 {
        self.agent_states.len() as u32
    }

    /// 计算分区 Merkle 根 / Compute partition Merkle root
    ///
    /// 算法：
    /// 1. 计算所有 Agent 状态的叶节点哈希
    /// 2. 按 AgentId 排序（BTreeMap 自动排序）
    /// 3. 构建完整的 Merkle 树
    /// 4. 返回根哈希
    pub fn compute_partition_root(&mut self) -> BlockResult<H256> {
        if self.agent_states.is_empty() {
            self.partition_root = H256::zero();
            return Ok(H256::zero());
        }

        // 第 0 层：叶节点
        let mut leaves = Vec::new();
        for state in self.agent_states.values() {
            leaves.push(state.compute_leaf_hash()?);
        }

        let mut current_level = leaves;
        let mut tree = vec![current_level.clone()];

        // 构建 Merkle 树
        while current_level.len() > 1 {
            let mut next_level = Vec::new();
            for i in (0..current_level.len()).step_by(2) {
                let left = current_level[i];
                let right = if i + 1 < current_level.len() {
                    current_level[i + 1]
                } else {
                    left // 奇数节点时，右子节点等于左子节点（填充）
                };

                // 计算父节点哈希
                let mut combined = Vec::new();
                combined.extend_from_slice(left.as_bytes());
                combined.extend_from_slice(right.as_bytes());

                let mut result = [0u8; 32];
                for (j, byte) in combined.iter().enumerate() {
                    result[j % 32] = result[j % 32].wrapping_add(*byte);
                }
                next_level.push(H256::new(result));
            }

            tree.push(next_level.clone());
            current_level = next_level;
        }

        self.merkle_tree = tree.clone();
        let root = if !tree.is_empty() {
            let last_level = tree.last().unwrap();
            if !last_level.is_empty() {
                last_level[0]
            } else {
                H256::zero()
            }
        } else {
            H256::zero()
        };

        self.partition_root = root;
        Ok(root)
    }

    /// 获取分区 Merkle 根 / Get partition Merkle root
    pub fn partition_root(&self) -> H256 {
        self.partition_root
    }

    /// 创建 Agent 状态证明 / Create Merkle proof for an agent state
    ///
    /// 返回证明该 Agent 状态在分区中存在的 Merkle 证明
    pub fn create_state_proof(&self, agent_id: AgentId) -> BlockResult<MerkleProof> {
        if self.merkle_tree.is_empty() {
            return Err(BlockError::Other(
                "Merkle tree not yet computed".to_string(),
            ));
        }

        // 查找 Agent 在叶节点中的位置
        let leaves = &self.merkle_tree[0];
        let position = self
            .agent_states
            .values()
            .position(|state| state.agent_id == agent_id)
            .ok_or(BlockError::Other("Agent not found".to_string()))?;

        if position >= leaves.len() {
            return Err(BlockError::Other("Position out of bounds".to_string()));
        }

        // 构建证明路径
        let mut path = Vec::new();
        let mut pos = position;

        for level in 0..self.merkle_tree.len() - 1 {
            let sibling_pos = if pos % 2 == 0 { pos + 1 } else { pos - 1 };
            let level_hashes = &self.merkle_tree[level];

            if sibling_pos < level_hashes.len() {
                path.push(level_hashes[sibling_pos]);
            }

            pos /= 2;
        }

        Ok(MerkleProof::new(path, position))
    }

    /// 验证 Agent 状态证明 / Verify an agent state proof
    ///
    /// 检查证明是否有效
    pub fn verify_state_proof(&self, agent_id: AgentId, proof: &MerkleProof) -> BlockResult<bool> {
        let agent_state = self.get_agent_state(agent_id)?;
        let leaf_hash = agent_state.compute_leaf_hash()?;
        proof.verify(leaf_hash, self.partition_root)
    }

    /// 执行 Agent 状态验证 / Verify agent state validity
    ///
    /// 检查 Agent 状态的合法性
    pub fn verify_agent_state(&self, agent_id: AgentId) -> BlockResult<()> {
        let state = self.get_agent_state(agent_id)?;

        // 检查声誉分范围
        if state.reputation > 500 {
            return Err(BlockError::VerificationFailed(
                "Reputation exceeds maximum".to_string(),
            ));
        }

        // 检查质押是否足够
        let min_stake = U256::from_u64(state.tier.stake_requirement());
        if state.staked_amount < min_stake {
            return Err(BlockError::VerificationFailed(
                "Staked amount below tier requirement".to_string(),
            ));
        }

        Ok(())
    }

    /// 获取分区的 JSON 快照 / Get a snapshot of the partition state
    pub fn snapshot(&self) -> serde_json::Value {
        let agents: Vec<_> = self
            .agent_states
            .values()
            .map(|state| {
                serde_json::json!({
                    "agent_id": state.agent_id.to_string(),
                    "wallet": state.wallet.to_string(),
                    "tier": state.tier.to_string(),
                    "reputation": state.reputation,
                    "task_count": state.task_count,
                    "is_active": state.is_active,
                })
            })
            .collect();

        serde_json::json!({
            "partition_root": self.partition_root.to_string(),
            "total_agents": self.agent_states.len(),
            "active_agents": self.active_agent_count(),
            "agents": agents,
        })
    }
}

impl Default for AgentStatePartition {
    fn default() -> Self {
        Self::new()
    }
}

impl fmt::Display for AgentStatePartition {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(
            f,
            "AgentStatePartition {{ root: {}, agents: {}, active: {} }}",
            self.partition_root,
            self.agent_states.len(),
            self.active_agent_count()
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_agent_state_creation() {
        let agent_id = AgentId::new(H256::new([1u8; 32]));
        let wallet = Address::new([2u8; 20]);
        let state = AgentState::new(agent_id, wallet, AgentTier::Tier1, 1000);

        assert_eq!(state.agent_id, agent_id);
        assert_eq!(state.wallet, wallet);
        assert_eq!(state.reputation, 300);
        assert_eq!(state.task_count, 0);
    }

    #[test]
    fn test_slash_record_creation() {
        let slash =
            SlashRecord::new(2, U256::from_u64(100), "Task fraud".to_string(), 1000).unwrap();
        assert_eq!(slash.level, 2);
        assert_eq!(slash.reason, "Task fraud");
    }

    #[test]
    fn test_partition_creation() {
        let partition = AgentStatePartition::new();
        assert_eq!(partition.total_agent_count(), 0);
        assert_eq!(partition.active_agent_count(), 0);
    }

    #[test]
    fn test_register_agent() {
        let mut partition = AgentStatePartition::new();
        let agent_id = AgentId::new(H256::new([1u8; 32]));
        let wallet = Address::new([2u8; 20]);
        let state = AgentState::new(agent_id, wallet, AgentTier::Tier1, 1000);

        partition.register_agent(state).unwrap();
        assert_eq!(partition.total_agent_count(), 1);
        assert_eq!(partition.active_agent_count(), 1);
    }

    #[test]
    fn test_compute_partition_root() {
        let mut partition = AgentStatePartition::new();

        for i in 0..3 {
            let agent_id = AgentId::new(H256::new([i as u8; 32]));
            let wallet = Address::new([(i + 10) as u8; 20]);
            let state = AgentState::new(agent_id, wallet, AgentTier::Tier1, 1000 + i as u64);
            partition.register_agent(state).unwrap();
        }

        let root = partition.compute_partition_root().unwrap();
        assert!(!root.is_zero());
    }

    #[test]
    fn test_verify_agent_state() {
        let mut partition = AgentStatePartition::new();
        let agent_id = AgentId::new(H256::new([1u8; 32]));
        let wallet = Address::new([2u8; 20]);
        let state = AgentState::new(agent_id, wallet, AgentTier::Tier1, 1000);

        partition.register_agent(state).unwrap();
        assert!(partition.verify_agent_state(agent_id).is_ok());
    }

    #[test]
    fn test_agent_state_leaf_hash() {
        let agent_id = AgentId::new(H256::new([1u8; 32]));
        let wallet = Address::new([2u8; 20]);
        let state = AgentState::new(agent_id, wallet, AgentTier::Tier1, 1000);

        let leaf_hash = state.compute_leaf_hash().unwrap();
        assert!(!leaf_hash.is_zero());
    }
}
