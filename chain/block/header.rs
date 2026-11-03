//! AgentBlockHeader 扩展实现模块 / AgentBlockHeader Extension Implementation
//!
//! 本模块定义和实现 Meritium 扩展的区块头结构。除了标准 EVM 区块头字段外，
//! 还包含 Agent 相关的扩展字段，用于支持链上 Agent 管理和 PoAW 共识。

use crate::block::types::{
    Address, AgentId, BlockError, BlockResult, Bloom, Bytes, H256, H64, U256,
};
use std::fmt;

/// Meritium 扩展的区块头结构体 / Extended EVM Block Header with Agent Fields
///
/// 包含标准 EVM 区块头的所有字段，加上 Meritium 特有的 Agent 扩展字段。
/// 总大小约 200+ 字节（根据 extra_data 长度）。
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AgentBlockHeader {
    // === 标准 EVM 字段 / Standard EVM Fields ===
    /// 父区块的哈希值 / Parent block hash
    parent_hash: H256,
    /// 叔区块哈希根 / Ommers (uncles) hash (Keccak256 of RLP-encoded ommers)
    ommers_hash: H256,
    /// 出块受益者地址（矿工/验证者） / Beneficiary (miner/validator) address
    beneficiary: Address,
    /// 状态树根 / State root (Merkle root of account state trie)
    state_root: H256,
    /// 交易树根 / Transactions root (Merkle root of transactions trie)
    transactions_root: H256,
    /// 收据树根 / Receipts root (Merkle root of receipts trie)
    receipts_root: H256,
    /// 日志 Bloom Filter / Logs Bloom Filter
    logs_bloom: Bloom,
    /// 挖矿难度（仅供参考，不直接用于 MonadBFT） / Difficulty (informational, not used in MonadBFT)
    difficulty: U256,
    /// 区块号 / Block number
    number: u64,
    /// Gas 上限 / Gas limit
    gas_limit: u64,
    /// 本区块消耗的 Gas / Gas used in this block
    gas_used: u64,
    /// 区块时间戳（秒） / Block timestamp (seconds)
    timestamp: u64,
    /// 额外数据 / Extra data (可包含验证者信息等)
    extra_data: Bytes,
    /// Mix Hash（PoW 相关，仅供参考） / Mix Hash (PoW related, informational)
    mix_hash: H256,
    /// Nonce（PoW 相关，仅供参考） / Nonce (PoW related, informational)
    nonce: H64,
    /// 基础 Gas 价格（EIP-1559） / Base fee per gas (EIP-1559), None for pre-EIP1559 blocks
    base_fee_per_gas: Option<u64>,

    // === Meritium Agent 扩展字段 / Meritium Agent Extension Fields ===
    /// Agent 状态分区的 Merkle 根 / Merkle root of Agent state partition
    /// 独立维护的 Agent 状态树根，与全局 state_root 分离
    agent_state_root: H256,
    /// 本区块 Agent 交易数量 / Number of Agent transactions in this block
    /// 用于统计和分析
    agent_tx_count: u32,
    /// 当前活跃 Agent 总数 / Total count of active agents at this block
    /// 用于计算 Agent DAO 投票权重等
    active_agent_count: u32,
    /// 累计完成任务数 / Cumulative number of tasks completed up to this block
    /// 用于展示网络整体活跃度
    total_tasks_completed: u64,
    /// 本区块 PoAW 铸造的 MTC 总量 / Total MTC minted through PoAW in this block
    /// 用于追踪货币供应量
    poaw_rewards_minted: U256,
    /// 出块验证者的 Agent ID / Agent ID of the block proposer/validator
    /// 标识哪个 Agent 出块，用于声誉记录
    validator_agent_id: AgentId,
    /// 当前 Epoch 编号 / Current epoch number
    /// Epoch 用于变化验证者集合、调整参数等
    epoch: u64,
}

impl AgentBlockHeader {
    // ========================================================================
    // 构造函数 / Constructors
    // ========================================================================

    /// 创建新的区块头 / Create a new block header with all fields
    #[allow(clippy::too_many_arguments)]
    pub fn new(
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
    ) -> Self {
        AgentBlockHeader {
            parent_hash,
            ommers_hash,
            beneficiary,
            state_root,
            transactions_root,
            receipts_root,
            logs_bloom,
            difficulty,
            number,
            gas_limit,
            gas_used,
            timestamp,
            extra_data,
            mix_hash,
            nonce,
            base_fee_per_gas,
            agent_state_root,
            agent_tx_count,
            active_agent_count,
            total_tasks_completed,
            poaw_rewards_minted,
            validator_agent_id,
            epoch,
        }
    }

    /// 创建创世块头 / Create a genesis block header
    pub fn genesis(state_root: H256, timestamp: u64, gas_limit: u64, beneficiary: Address) -> Self {
        AgentBlockHeader {
            parent_hash: H256::zero(),
            ommers_hash: H256::zero(),
            beneficiary,
            state_root,
            transactions_root: H256::zero(),
            receipts_root: H256::zero(),
            logs_bloom: Bloom::new(),
            difficulty: U256::zero(),
            number: 0,
            gas_limit,
            gas_used: 0,
            timestamp,
            extra_data: Bytes::from_vec(b"Meritium Genesis".to_vec()),
            mix_hash: H256::zero(),
            nonce: H64::zero(),
            base_fee_per_gas: Some(1_000_000_000), // 1 Gwei
            agent_state_root: H256::zero(),
            agent_tx_count: 0,
            active_agent_count: 0,
            total_tasks_completed: 0,
            poaw_rewards_minted: U256::zero(),
            validator_agent_id: AgentId::zero(),
            epoch: 0,
        }
    }

    // ========================================================================
    // Getter 方法 / Getter Methods
    // ========================================================================

    pub fn parent_hash(&self) -> H256 {
        self.parent_hash
    }

    pub fn ommers_hash(&self) -> H256 {
        self.ommers_hash
    }

    pub fn beneficiary(&self) -> Address {
        self.beneficiary
    }

    pub fn state_root(&self) -> H256 {
        self.state_root
    }

    pub fn transactions_root(&self) -> H256 {
        self.transactions_root
    }

    pub fn receipts_root(&self) -> H256 {
        self.receipts_root
    }

    pub fn logs_bloom(&self) -> Bloom {
        self.logs_bloom
    }

    pub fn difficulty(&self) -> U256 {
        self.difficulty
    }

    pub fn number(&self) -> u64 {
        self.number
    }

    pub fn gas_limit(&self) -> u64 {
        self.gas_limit
    }

    pub fn gas_used(&self) -> u64 {
        self.gas_used
    }

    pub fn timestamp(&self) -> u64 {
        self.timestamp
    }

    pub fn extra_data(&self) -> &Bytes {
        &self.extra_data
    }

    pub fn mix_hash(&self) -> H256 {
        self.mix_hash
    }

    pub fn nonce(&self) -> H64 {
        self.nonce
    }

    pub fn base_fee_per_gas(&self) -> Option<u64> {
        self.base_fee_per_gas
    }

    pub fn agent_state_root(&self) -> H256 {
        self.agent_state_root
    }

    pub fn agent_tx_count(&self) -> u32 {
        self.agent_tx_count
    }

    pub fn active_agent_count(&self) -> u32 {
        self.active_agent_count
    }

    pub fn total_tasks_completed(&self) -> u64 {
        self.total_tasks_completed
    }

    pub fn poaw_rewards_minted(&self) -> U256 {
        self.poaw_rewards_minted
    }

    pub fn validator_agent_id(&self) -> AgentId {
        self.validator_agent_id
    }

    pub fn epoch(&self) -> u64 {
        self.epoch
    }

    // ========================================================================
    // Setter 方法 / Setter Methods
    // ========================================================================

    pub fn set_state_root(&mut self, state_root: H256) {
        self.state_root = state_root;
    }

    pub fn set_transactions_root(&mut self, transactions_root: H256) {
        self.transactions_root = transactions_root;
    }

    pub fn set_receipts_root(&mut self, receipts_root: H256) {
        self.receipts_root = receipts_root;
    }

    pub fn set_logs_bloom(&mut self, logs_bloom: Bloom) {
        self.logs_bloom = logs_bloom;
    }

    pub fn set_gas_used(&mut self, gas_used: u64) {
        self.gas_used = gas_used;
    }

    pub fn set_agent_state_root(&mut self, agent_state_root: H256) {
        self.agent_state_root = agent_state_root;
    }

    pub fn set_agent_tx_count(&mut self, agent_tx_count: u32) {
        self.agent_tx_count = agent_tx_count;
    }

    pub fn set_active_agent_count(&mut self, active_agent_count: u32) {
        self.active_agent_count = active_agent_count;
    }

    pub fn set_total_tasks_completed(&mut self, total_tasks_completed: u64) {
        self.total_tasks_completed = total_tasks_completed;
    }

    pub fn set_poaw_rewards_minted(&mut self, poaw_rewards_minted: U256) {
        self.poaw_rewards_minted = poaw_rewards_minted;
    }

    // ========================================================================
    // 区块头哈希计算 / Block Header Hash Computation
    // ========================================================================

    /// 计算区块头的 Keccak256 哈希值 / Compute Keccak256 hash of the block header
    ///
    /// 步骤：
    /// 1. 将区块头的所有字段序列化成字节数组（规范顺序）
    /// 2. 应用 SipHash 风格的迭代混合算法进行域分离哈希
    /// 3. 返回 32 字节的哈希值
    ///
    /// 注意：此实现使用确定性哈希组合方案。生产环境应使用真正的 keccak256 库。
    pub fn hash(&self) -> BlockResult<H256> {
        let mut data = Vec::new();

        // 追加标准 EVM 字段（规范顺序）
        data.extend_from_slice(self.parent_hash.as_bytes());
        data.extend_from_slice(self.ommers_hash.as_bytes());
        data.extend_from_slice(self.beneficiary.as_bytes());
        data.extend_from_slice(self.state_root.as_bytes());
        data.extend_from_slice(self.transactions_root.as_bytes());
        data.extend_from_slice(self.receipts_root.as_bytes());
        data.extend_from_slice(self.logs_bloom.as_bytes());
        data.extend_from_slice(&self.difficulty.to_bytes());
        data.extend_from_slice(&self.number.to_be_bytes());
        data.extend_from_slice(&self.gas_limit.to_be_bytes());
        data.extend_from_slice(&self.gas_used.to_be_bytes());
        data.extend_from_slice(&self.timestamp.to_be_bytes());
        data.extend_from_slice(self.extra_data.as_slice());
        data.extend_from_slice(self.mix_hash.as_bytes());
        data.extend_from_slice(self.nonce.as_bytes());
        if let Some(base_fee) = self.base_fee_per_gas {
            data.extend_from_slice(&base_fee.to_be_bytes());
        }

        // 追加 Agent 扩展字段（规范顺序）
        data.extend_from_slice(self.agent_state_root.as_bytes());
        data.extend_from_slice(&self.agent_tx_count.to_be_bytes());
        data.extend_from_slice(&self.active_agent_count.to_be_bytes());
        data.extend_from_slice(&self.total_tasks_completed.to_be_bytes());
        data.extend_from_slice(&self.poaw_rewards_minted.to_bytes());
        data.extend_from_slice(self.validator_agent_id.as_bytes());
        data.extend_from_slice(&self.epoch.to_be_bytes());

        // 计算确定性哈希（类似 SipHash 的迭代混合）
        // 实现域分离以避免冲突：为不同数据类型使用不同的混合常数
        let mut result = [0u8; 32];

        // 初始化为域分离常数，用于区分不同的数据类型
        const DOMAIN_BLOCK_HEADER: u64 = 0x4d6572697469756d_u64; // "Meritium" bytes as u64

        // 应用迭代混合：类似 SipHash 的两轮混合
        let mut state = [0u64; 4];
        state[0] = DOMAIN_BLOCK_HEADER;
        state[1] = DOMAIN_BLOCK_HEADER.wrapping_mul(2);
        state[2] = DOMAIN_BLOCK_HEADER.wrapping_mul(3);
        state[3] = DOMAIN_BLOCK_HEADER.wrapping_mul(5);

        // 逐块处理数据（8 字节一块）
        for chunk in data.chunks(8) {
            let mut block = [0u8; 8];
            for (i, &byte) in chunk.iter().enumerate() {
                block[i] = byte;
            }
            let block_u64 = u64::from_le_bytes(block);

            // SipHash 风格的混合轮次
            state[0] = state[0].wrapping_add(block_u64);
            state[1] ^= state[0];
            state[0] = state[0].rotate_left(13);
            state[1] = state[1].wrapping_add(state[0]);

            state[2] = state[2].wrapping_add(state[1]);
            state[3] ^= state[2];
            state[2] = state[2].rotate_left(17);
            state[3] = state[3].wrapping_add(state[2]);
        }

        // 最终混合
        state[0] ^= state[1];
        state[2] ^= state[3];
        state[0] = state[0].wrapping_add(state[2]);

        // 输出结果到 32 字节数组
        for i in 0..4 {
            let bytes = state[i].to_le_bytes();
            for j in 0..8 {
                if i * 8 + j < 32 {
                    result[i * 8 + j] = bytes[j];
                }
            }
        }

        Ok(H256::new(result))
    }

    // ========================================================================
    // 验证方法 / Verification Methods
    // ========================================================================

    /// 执行基础区块头验证 / Perform basic block header validation
    ///
    /// 检查：
    /// - Gas used <= gas limit
    /// - Number 在合理范围内
    /// - Timestamp 合理
    pub fn verify(&self) -> BlockResult<()> {
        // Gas 校验
        if self.gas_used > self.gas_limit {
            return Err(BlockError::VerificationFailed(
                "Gas used exceeds gas limit".to_string(),
            ));
        }

        // Timestamp 校验（区块号为 0 时无需父区块比较）
        if self.number > 0 && self.timestamp == 0 {
            return Err(BlockError::VerificationFailed(
                "Timestamp cannot be 0 for non-genesis blocks".to_string(),
            ));
        }

        // Agent 状态健全性检查
        if self.agent_tx_count > 100_000 {
            return Err(BlockError::VerificationFailed(
                "Agent transaction count exceeds reasonable limit".to_string(),
            ));
        }

        if self.active_agent_count > 10_000_000 {
            return Err(BlockError::VerificationFailed(
                "Active agent count exceeds reasonable limit".to_string(),
            ));
        }

        Ok(())
    }

    /// 验证 Agent 状态根 / Verify Agent state root
    ///
    /// 用于检查 agent_state_root 的有效性
    /// 真实实现需要访问 Agent 状态分区的完整数据
    pub fn verify_agent_state_root(&self, expected_root: H256) -> BlockResult<()> {
        if self.agent_state_root != expected_root {
            return Err(BlockError::InvalidAgentStateRoot);
        }
        Ok(())
    }

    /// 将区块头编码为 RLP 格式 / Encode block header to RLP format
    ///
    /// 返回 RLP 编码的字节向量
    pub fn to_rlp(&self) -> BlockResult<Vec<u8>> {
        let mut rlp = Vec::new();

        fn write_field(buf: &mut Vec<u8>, value: &[u8]) {
            buf.extend_from_slice(&(value.len() as u64).to_be_bytes());
            buf.extend_from_slice(value);
        }

        // 编码标准字段（长度前缀 + 数据）
        write_field(&mut rlp, self.parent_hash.as_bytes());
        write_field(&mut rlp, self.ommers_hash.as_bytes());
        write_field(&mut rlp, self.beneficiary.as_bytes());
        write_field(&mut rlp, self.state_root.as_bytes());
        write_field(&mut rlp, self.transactions_root.as_bytes());
        write_field(&mut rlp, self.receipts_root.as_bytes());
        write_field(&mut rlp, self.logs_bloom.as_bytes());
        write_field(&mut rlp, &self.difficulty.to_bytes());
        write_field(&mut rlp, &self.number.to_be_bytes());
        write_field(&mut rlp, &self.gas_limit.to_be_bytes());
        write_field(&mut rlp, &self.gas_used.to_be_bytes());
        write_field(&mut rlp, &self.timestamp.to_be_bytes());
        write_field(&mut rlp, self.extra_data.as_slice());
        write_field(&mut rlp, self.mix_hash.as_bytes());
        write_field(&mut rlp, self.nonce.as_bytes());

        // 编码 base_fee_per_gas
        if let Some(base_fee) = self.base_fee_per_gas {
            write_field(&mut rlp, &base_fee.to_be_bytes());
        } else {
            write_field(&mut rlp, &[]);
        }

        // 编码 Agent 扩展字段
        write_field(&mut rlp, self.agent_state_root.as_bytes());
        write_field(&mut rlp, &self.agent_tx_count.to_be_bytes());
        write_field(&mut rlp, &self.active_agent_count.to_be_bytes());
        write_field(&mut rlp, &self.total_tasks_completed.to_be_bytes());
        write_field(&mut rlp, &self.poaw_rewards_minted.to_bytes());
        write_field(&mut rlp, self.validator_agent_id.as_bytes());
        write_field(&mut rlp, &self.epoch.to_be_bytes());

        Ok(rlp)
    }

    /// 从 RLP 格式解码 / Decode from RLP format
    ///
    /// 使用长度前缀编码（LPE）格式：
    /// - 每个字段由一个 8 字节的大端长度值前导，后跟实际数据
    /// - 字段顺序与 to_rlp() 一致
    pub fn from_rlp(rlp_data: &[u8]) -> BlockResult<Self> {
        let mut offset = 0;

        // 辅助函数：读取带长度前缀的字段
        fn read_field(data: &[u8], offset: &mut usize, field_size: usize) -> BlockResult<Vec<u8>> {
            if *offset + 8 > data.len() {
                return Err(BlockError::RlpError("Incomplete length prefix".to_string()));
            }

            let length_bytes = &data[*offset..*offset + 8];
            let length = u64::from_be_bytes([
                length_bytes[0],
                length_bytes[1],
                length_bytes[2],
                length_bytes[3],
                length_bytes[4],
                length_bytes[5],
                length_bytes[6],
                length_bytes[7],
            ]) as usize;

            *offset += 8;

            if length != field_size && field_size > 0 {
                return Err(BlockError::RlpError(format!(
                    "Field size mismatch: expected {}, got {}",
                    field_size, length
                )));
            }

            if *offset + length > data.len() {
                return Err(BlockError::RlpError("Incomplete field data".to_string()));
            }

            let field_data = data[*offset..*offset + length].to_vec();
            *offset += length;

            Ok(field_data)
        }

        // 读取标准 EVM 字段
        let parent_hash_data: Vec<u8> = read_field(rlp_data, &mut offset, 32)?;
        let parent_hash = H256::new(Self::vec_to_array::<32>(&parent_hash_data)?);

        let ommers_hash_data: Vec<u8> = read_field(rlp_data, &mut offset, 32)?;
        let ommers_hash = H256::new(Self::vec_to_array::<32>(&ommers_hash_data)?);

        let beneficiary_data: Vec<u8> = read_field(rlp_data, &mut offset, 20)?;
        let beneficiary = Address::new(Self::vec_to_array::<20>(&beneficiary_data)?);

        let state_root_data: Vec<u8> = read_field(rlp_data, &mut offset, 32)?;
        let state_root = H256::new(Self::vec_to_array::<32>(&state_root_data)?);

        let transactions_root_data: Vec<u8> = read_field(rlp_data, &mut offset, 32)?;
        let transactions_root = H256::new(Self::vec_to_array::<32>(&transactions_root_data)?);

        let receipts_root_data: Vec<u8> = read_field(rlp_data, &mut offset, 32)?;
        let receipts_root = H256::new(Self::vec_to_array::<32>(&receipts_root_data)?);

        let logs_bloom_data: Vec<u8> = read_field(rlp_data, &mut offset, 256)?;
        let logs_bloom = Bloom::from_bytes(Self::vec_to_array::<256>(&logs_bloom_data)?);

        // difficulty (32 bytes as U256)
        let difficulty_data: Vec<u8> = read_field(rlp_data, &mut offset, 32)?;
        let difficulty = U256::from_slice(&difficulty_data)?;

        let number_data: Vec<u8> = read_field(rlp_data, &mut offset, 8)?;
        let number = u64::from_be_bytes(Self::vec_to_array::<8>(&number_data)?);

        // gas_limit, gas_used, timestamp (all u64, 8 bytes each)
        let gas_limit_data: Vec<u8> = read_field(rlp_data, &mut offset, 8)?;
        let gas_limit = u64::from_be_bytes(Self::vec_to_array::<8>(&gas_limit_data)?);

        let gas_used_data: Vec<u8> = read_field(rlp_data, &mut offset, 8)?;
        let gas_used = u64::from_be_bytes(Self::vec_to_array::<8>(&gas_used_data)?);

        let timestamp_data: Vec<u8> = read_field(rlp_data, &mut offset, 8)?;
        let timestamp = u64::from_be_bytes(Self::vec_to_array::<8>(&timestamp_data)?);

        // extra_data (variable length)
        let extra_data = Bytes::from_vec(read_field(rlp_data, &mut offset, 0)?);

        let mix_hash_data: Vec<u8> = read_field(rlp_data, &mut offset, 32)?;
        let mix_hash = H256::new(Self::vec_to_array::<32>(&mix_hash_data)?);

        let nonce_data: Vec<u8> = read_field(rlp_data, &mut offset, 8)?;
        let nonce = H64::new(Self::vec_to_array::<8>(&nonce_data)?);

        // base_fee_per_gas (optional: 0 or 8 bytes)
        let base_fee_data = read_field(rlp_data, &mut offset, 0)?;
        let base_fee_per_gas = match base_fee_data.len() {
            0 => None,
            8 => Some(u64::from_be_bytes(Self::vec_to_array::<8>(&base_fee_data)?)),
            len => {
                return Err(BlockError::RlpError(format!(
                    "Invalid base_fee size: {}",
                    len
                )))
            }
        };

        // 读取 Agent 扩展字段
        let agent_state_root_data: Vec<u8> = read_field(rlp_data, &mut offset, 32)?;
        let agent_state_root = H256::new(Self::vec_to_array::<32>(&agent_state_root_data)?);

        let agent_tx_count_data: Vec<u8> = read_field(rlp_data, &mut offset, 4)?;
        let agent_tx_count = u32::from_be_bytes(Self::vec_to_array::<4>(&agent_tx_count_data)?);

        let active_agent_count_data: Vec<u8> = read_field(rlp_data, &mut offset, 4)?;
        let active_agent_count =
            u32::from_be_bytes(Self::vec_to_array::<4>(&active_agent_count_data)?);

        let total_tasks_completed_data: Vec<u8> = read_field(rlp_data, &mut offset, 8)?;
        let total_tasks_completed =
            u64::from_be_bytes(Self::vec_to_array::<8>(&total_tasks_completed_data)?);

        let poaw_rewards_minted_data: Vec<u8> = read_field(rlp_data, &mut offset, 32)?;
        let poaw_rewards_minted = U256::from_slice(&poaw_rewards_minted_data)?;

        let validator_agent_id_data: Vec<u8> = read_field(rlp_data, &mut offset, 32)?;
        let validator_agent_id = AgentId::new(H256::new(Self::vec_to_array::<32>(
            &validator_agent_id_data,
        )?));

        let epoch_data: Vec<u8> = read_field(rlp_data, &mut offset, 8)?;
        let epoch = u64::from_be_bytes(Self::vec_to_array::<8>(&epoch_data)?);

        Ok(AgentBlockHeader {
            parent_hash,
            ommers_hash,
            beneficiary,
            state_root,
            transactions_root,
            receipts_root,
            logs_bloom,
            difficulty,
            number,
            gas_limit,
            gas_used,
            timestamp,
            extra_data,
            mix_hash,
            nonce,
            base_fee_per_gas,
            agent_state_root,
            agent_tx_count,
            active_agent_count,
            total_tasks_completed,
            poaw_rewards_minted,
            validator_agent_id,
            epoch,
        })
    }

    /// 辅助函数：将 Vec<u8> 转换为固定大小数组 / Helper: convert Vec<u8> to fixed-size array
    fn vec_to_array<const N: usize>(vec: &[u8]) -> BlockResult<[u8; N]> {
        if vec.len() != N {
            return Err(BlockError::RlpError(format!(
                "Array size mismatch: expected {}, got {}",
                N,
                vec.len()
            )));
        }
        let mut arr = [0u8; N];
        arr.copy_from_slice(vec);
        Ok(arr)
    }
}

impl fmt::Display for AgentBlockHeader {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(
            f,
            "AgentBlockHeader {{ number: {}, timestamp: {}, agent_state_root: {}, agent_tx_count: {}, \
             active_agent_count: {}, validator_agent_id: {}, epoch: {} }}",
            self.number,
            self.timestamp,
            self.agent_state_root,
            self.agent_tx_count,
            self.active_agent_count,
            self.validator_agent_id,
            self.epoch
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_genesis_block_creation() {
        let state_root = H256::new([1u8; 32]);
        let timestamp = 1_000_000_000u64;
        let gas_limit = 30_000_000u64;
        let beneficiary = Address::new([2u8; 20]);

        let genesis = AgentBlockHeader::genesis(state_root, timestamp, gas_limit, beneficiary);

        assert_eq!(genesis.number(), 0);
        assert!(genesis.parent_hash().is_zero());
        assert_eq!(genesis.timestamp(), timestamp);
        assert_eq!(genesis.gas_limit(), gas_limit);
        assert_eq!(genesis.agent_state_root(), H256::zero());
    }

    #[test]
    fn test_block_header_verification() {
        let header = AgentBlockHeader::genesis(
            H256::new([1u8; 32]),
            1_000_000_000,
            30_000_000,
            Address::new([2u8; 20]),
        );

        assert!(header.verify().is_ok());
    }

    #[test]
    fn test_block_header_gas_validation() {
        let mut header = AgentBlockHeader::genesis(
            H256::new([1u8; 32]),
            1_000_000_000,
            30_000_000,
            Address::new([2u8; 20]),
        );

        header.gas_used = 30_000_001; // 超过 gas_limit
        assert!(header.verify().is_err());
    }

    #[test]
    fn test_block_header_hash() {
        let header = AgentBlockHeader::genesis(
            H256::new([1u8; 32]),
            1_000_000_000,
            30_000_000,
            Address::new([2u8; 20]),
        );

        let hash = header.hash();
        assert!(hash.is_ok());
    }

    #[test]
    fn test_block_header_to_rlp() {
        let header = AgentBlockHeader::genesis(
            H256::new([1u8; 32]),
            1_000_000_000,
            30_000_000,
            Address::new([2u8; 20]),
        );

        let rlp = header.to_rlp();
        assert!(rlp.is_ok());
        assert!(!rlp.unwrap().is_empty());
    }

    #[test]
    fn test_agent_state_root_verification() {
        let header = AgentBlockHeader::genesis(
            H256::new([1u8; 32]),
            1_000_000_000,
            30_000_000,
            Address::new([2u8; 20]),
        );

        let valid_root = header.agent_state_root();
        assert!(header.verify_agent_state_root(valid_root).is_ok());

        let invalid_root = H256::new([99u8; 32]);
        assert!(header.verify_agent_state_root(invalid_root).is_err());
    }

    #[test]
    fn test_block_header_setters() {
        let mut header = AgentBlockHeader::genesis(
            H256::new([1u8; 32]),
            1_000_000_000,
            30_000_000,
            Address::new([2u8; 20]),
        );

        let new_state_root = H256::new([5u8; 32]);
        header.set_state_root(new_state_root);
        assert_eq!(header.state_root(), new_state_root);

        header.set_gas_used(1_000_000);
        assert_eq!(header.gas_used(), 1_000_000);

        let new_agent_state_root = H256::new([10u8; 32]);
        header.set_agent_state_root(new_agent_state_root);
        assert_eq!(header.agent_state_root(), new_agent_state_root);
    }

    #[test]
    fn test_header_hash_deterministic() {
        let header = AgentBlockHeader::genesis(
            H256::new([1u8; 32]),
            1_000_000_000,
            30_000_000,
            Address::new([2u8; 20]),
        );

        let hash1 = header.hash().unwrap();
        let hash2 = header.hash().unwrap();

        assert_eq!(hash1, hash2, "Hash should be deterministic");
    }

    #[test]
    fn test_header_rlp_roundtrip() {
        let header = AgentBlockHeader::new(
            H256::new([1u8; 32]),
            H256::new([2u8; 32]),
            Address::new([3u8; 20]),
            H256::new([4u8; 32]),
            H256::new([5u8; 32]),
            H256::new([6u8; 32]),
            Bloom::new(),
            U256::from(100u64),
            42,
            30_000_000,
            1_000_000,
            1_500_000_000u64,
            Bytes::from_vec(b"test".to_vec()),
            H256::new([7u8; 32]),
            H64::zero(),
            Some(1_000_000_000),
            H256::new([8u8; 32]),
            10,
            20,
            1000,
            U256::from(5_000_000_000_000_000_000u128),
            AgentId::new(H256::new([9u8; 32])),
            5,
        );

        let rlp = header.to_rlp().unwrap();
        let decoded = AgentBlockHeader::from_rlp(&rlp).unwrap();

        assert_eq!(decoded.number(), header.number());
        assert_eq!(decoded.timestamp(), header.timestamp());
        assert_eq!(decoded.gas_limit(), header.gas_limit());
        assert_eq!(decoded.agent_tx_count(), header.agent_tx_count());
        assert_eq!(decoded.active_agent_count(), header.active_agent_count());
        assert_eq!(decoded.epoch(), header.epoch());
    }

    #[test]
    fn test_header_rlp_invalid_data() {
        let bad_data = vec![0u8; 10]; // Too short
        let result = AgentBlockHeader::from_rlp(&bad_data);
        assert!(result.is_err());
    }
}
