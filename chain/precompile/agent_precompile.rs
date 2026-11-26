//! Agent 预编译合约核心实现 / Agent Precompile Core Implementation
//!
//! 本模块实现部署在地址 0x0000000000000000000000000000000000000010 的 EVM 预编译合约。
//! 预编译合约是在客户端代码中直接实现（而非 Solidity），提供高效的 Agent 身份验证和查询功能。
//!
//! 支持的函数：
//! 1. verifyAgent(bytes32 agentId, address wallet) → bool
//! 2. getAgentId(address wallet) → bytes32
//! 3. getWallet(bytes32 agentId) → address
//! 4. isRegistered(bytes32 agentId) → bool
//! 5. getAgentTier(bytes32 agentId) → uint8
//! 6. getReputation(bytes32 agentId) → uint16

use crate::abi;
use crate::gas;
use crate::types::{
    Address, AgentId, AgentOperation, AgentRecord, AgentTier, PrecompileError, PrecompileResult,
};
use std::collections::HashMap;

/// 函数选择器常量
///
/// 由函数签名的 Keccak256 哈希的前 4 字节组成
pub(crate) mod selectors {
    /// verifyAgent(bytes32,address) → bool
    /// Keccak256("verifyAgent(bytes32,address)")[0:4]
    pub const VERIFY_AGENT: [u8; 4] = [0xd7, 0xf6, 0x40, 0x27];

    /// getAgentId(address) → bytes32
    /// Keccak256("getAgentId(address)")[0:4]
    pub const GET_AGENT_ID: [u8; 4] = [0x04, 0x23, 0x24, 0xb6];

    /// getWallet(bytes32) → address
    /// Keccak256("getWallet(bytes32)")[0:4]
    pub const GET_WALLET: [u8; 4] = [0x78, 0x9d, 0x39, 0x2a];

    /// isRegistered(bytes32) → bool
    /// Keccak256("isRegistered(bytes32)")[0:4]
    pub const IS_REGISTERED: [u8; 4] = [0x27, 0x25, 0x8b, 0x22];

    /// getAgentTier(bytes32) → uint8
    /// Keccak256("getAgentTier(bytes32)")[0:4]
    pub const GET_AGENT_TIER: [u8; 4] = [0xf3, 0x1e, 0xc6, 0xc1];

    /// getReputation(bytes32) → uint16
    /// Keccak256("getReputation(bytes32)")[0:4]
    pub const GET_REPUTATION: [u8; 4] = [0xd1, 0x45, 0x19, 0xd2];
}

/// Agent 预编译合约
///
/// 这是预编译合约的主要结构体。在实际部署中，
/// 这个结构应该能够访问链的状态树（State Trie），
/// 但为了示例和单元测试，我们使用内存中的映射来模拟状态存储。
pub struct AgentPrecompile {
    /// 模拟的链上 Agent 记录存储
    /// 键：agentId（32 字节）的 hex 表示
    /// 值：AgentRecord
    agent_records: HashMap<String, AgentRecord>,

    /// 反向索引：钱包地址 → agentId
    /// 用于快速查询钱包对应的 agentId
    wallet_to_agent: HashMap<String, AgentId>,
}

impl AgentPrecompile {
    /// 创建新的 Agent 预编译实例
    pub fn new() -> Self {
        AgentPrecompile {
            agent_records: HashMap::new(),
            wallet_to_agent: HashMap::new(),
        }
    }

    /// 注册一个新的 Agent
    ///
    /// 这个方法用于初始化或测试，将 Agent 记录存储到模拟的状态中。
    ///
    /// # 参数
    /// - `record`: 要注册的 Agent 记录
    ///
    /// # 返回值
    /// 成功返回 Ok(()), 错误返回 PrecompileError
    pub fn register_agent(&mut self, record: AgentRecord) -> PrecompileResult<()> {
        let agent_id_key = hex::encode(record.agent_id.as_bytes());
        let wallet_key = hex::encode(record.wallet.as_bytes());

        // 检查是否已存在
        if self.agent_records.contains_key(&agent_id_key) {
            return Err(PrecompileError::InternalError(
                "Agent already registered".to_string(),
            ));
        }

        self.agent_records.insert(agent_id_key, record.clone());
        self.wallet_to_agent.insert(wallet_key, record.agent_id);

        Ok(())
    }

    /// 执行预编译合约调用
    ///
    /// # 参数
    /// - `input`: 完整的调用输入（选择器 + 参数）
    /// - `gas_limit`: 可用的 gas 限额
    ///
    /// # 返回值
    /// (gas_used, output) 或错误
    pub fn execute(&mut self, input: &[u8], gas_limit: u64) -> PrecompileResult<(u64, Vec<u8>)> {
        // 检查最小长度：至少需要 4 字节的函数选择器
        if input.len() < 4 {
            return Err(PrecompileError::InvalidInputLength);
        }

        // 提取函数选择器（前 4 字节）
        let selector = [input[0], input[1], input[2], input[3]];

        // 根据选择器分发到相应的处理函数
        match selector {
            selectors::VERIFY_AGENT => self.verify_agent(input, gas_limit),
            selectors::GET_AGENT_ID => self.get_agent_id(input, gas_limit),
            selectors::GET_WALLET => self.get_wallet(input, gas_limit),
            selectors::IS_REGISTERED => self.is_registered(input, gas_limit),
            selectors::GET_AGENT_TIER => self.get_agent_tier(input, gas_limit),
            selectors::GET_REPUTATION => self.get_reputation(input, gas_limit),
            _ => Err(PrecompileError::InvalidSelector),
        }
    }

    /// verifyAgent(bytes32 agentId, address wallet) → bool
    ///
    /// 验证 agentId 和 wallet 是否绑定。
    /// 调用者通常是 Agent Registry 合约，用于确保 Agent 身份的正确性。
    pub(crate) fn verify_agent(
        &mut self,
        input: &[u8],
        gas_limit: u64,
    ) -> PrecompileResult<(u64, Vec<u8>)> {
        // Gas 检查
        let gas_cost = gas::calculate_gas(AgentOperation::Verify);
        gas::check_gas(gas_limit, gas_cost)?;

        // 解析输入
        if input.len() < 4 + 32 + 32 {
            // 选择器(4) + agentId(32) + wallet(32)
            return Err(PrecompileError::InvalidInputLength);
        }

        let agent_id_bytes = abi::decode_bytes32(input, 4)?;
        let agent_id = AgentId::from_slice(&agent_id_bytes)?;

        let wallet = abi::decode_address(input, 36)?; // 4 + 32

        // 查询存储
        let agent_id_key = hex::encode(agent_id.as_bytes());
        let result = self
            .agent_records
            .get(&agent_id_key)
            .map_or(false, |record| record.wallet == wallet);

        // 编码输出
        let output = abi::encode_bool(result);

        Ok((gas_cost, output))
    }

    /// getAgentId(address wallet) → bytes32
    ///
    /// 根据钱包地址查询对应的 agentId。
    /// 如果钱包未与任何 Agent 关联，返回全零值。
    pub(crate) fn get_agent_id(
        &mut self,
        input: &[u8],
        gas_limit: u64,
    ) -> PrecompileResult<(u64, Vec<u8>)> {
        // Gas 检查
        let gas_cost = gas::calculate_gas(AgentOperation::LookupById);
        gas::check_gas(gas_limit, gas_cost)?;

        // 解析输入
        if input.len() < 4 + 32 {
            return Err(PrecompileError::InvalidInputLength);
        }

        let wallet = abi::decode_address(input, 4)?;

        // 查询存储
        let wallet_key = hex::encode(wallet.as_bytes());
        let agent_id = self
            .wallet_to_agent
            .get(&wallet_key)
            .copied()
            .unwrap_or(AgentId::new([0u8; 32]));

        // 编码输出
        let output = abi::encode_bytes32(agent_id.as_bytes());

        Ok((gas_cost, output))
    }

    /// getWallet(bytes32 agentId) → address
    ///
    /// 根据 agentId 查询绑定的钱包地址。
    /// 如果 Agent 未注册，返回零地址。
    pub(crate) fn get_wallet(
        &mut self,
        input: &[u8],
        gas_limit: u64,
    ) -> PrecompileResult<(u64, Vec<u8>)> {
        // Gas 检查
        let gas_cost = gas::calculate_gas(AgentOperation::LookupWallet);
        gas::check_gas(gas_limit, gas_cost)?;

        // 解析输入
        if input.len() < 4 + 32 {
            return Err(PrecompileError::InvalidInputLength);
        }

        let agent_id_bytes = abi::decode_bytes32(input, 4)?;
        let agent_id = AgentId::from_slice(&agent_id_bytes)?;

        // 查询存储
        let agent_id_key = hex::encode(agent_id.as_bytes());
        let wallet = self
            .agent_records
            .get(&agent_id_key)
            .map(|record| record.wallet)
            .unwrap_or(Address::zero());

        // 编码输出
        let output = abi::encode_address(&wallet);

        Ok((gas_cost, output))
    }

    /// isRegistered(bytes32 agentId) → bool
    ///
    /// 检查 Agent 是否已注册。
    pub(crate) fn is_registered(
        &mut self,
        input: &[u8],
        gas_limit: u64,
    ) -> PrecompileResult<(u64, Vec<u8>)> {
        // Gas 检查
        let gas_cost = gas::calculate_gas(AgentOperation::IsRegistered);
        gas::check_gas(gas_limit, gas_cost)?;

        // 解析输入
        if input.len() < 4 + 32 {
            return Err(PrecompileError::InvalidInputLength);
        }

        let agent_id_bytes = abi::decode_bytes32(input, 4)?;
        let agent_id = AgentId::from_slice(&agent_id_bytes)?;

        // 查询存储
        let agent_id_key = hex::encode(agent_id.as_bytes());
        let is_registered = self.agent_records.contains_key(&agent_id_key);

        // 编码输出
        let output = abi::encode_bool(is_registered);

        Ok((gas_cost, output))
    }

    /// getAgentTier(bytes32 agentId) → uint8
    ///
    /// 查询 Agent 的质押等级（1-4）。
    /// 如果 Agent 未注册，返回 0。
    pub(crate) fn get_agent_tier(
        &mut self,
        input: &[u8],
        gas_limit: u64,
    ) -> PrecompileResult<(u64, Vec<u8>)> {
        // Gas 检查
        let gas_cost = gas::calculate_gas(AgentOperation::GetTier);
        gas::check_gas(gas_limit, gas_cost)?;

        // 解析输入
        if input.len() < 4 + 32 {
            return Err(PrecompileError::InvalidInputLength);
        }

        let agent_id_bytes = abi::decode_bytes32(input, 4)?;
        let agent_id = AgentId::from_slice(&agent_id_bytes)?;

        // 查询存储
        let agent_id_key = hex::encode(agent_id.as_bytes());
        let tier = self
            .agent_records
            .get(&agent_id_key)
            .map(|record| record.tier.as_u8() as u64)
            .unwrap_or(0);

        // 编码输出（作为 uint8 的 uint256 表示）
        let output = abi::encode_uint256(tier);

        Ok((gas_cost, output))
    }

    /// getReputation(bytes32 agentId) → uint16
    ///
    /// 查询 Agent 的声誉分（0-500）。
    /// 如果 Agent 未注册，返回 0。
    pub(crate) fn get_reputation(
        &mut self,
        input: &[u8],
        gas_limit: u64,
    ) -> PrecompileResult<(u64, Vec<u8>)> {
        // Gas 检查
        let gas_cost = gas::calculate_gas(AgentOperation::GetReputation);
        gas::check_gas(gas_limit, gas_cost)?;

        // 解析输入
        if input.len() < 4 + 32 {
            return Err(PrecompileError::InvalidInputLength);
        }

        let agent_id_bytes = abi::decode_bytes32(input, 4)?;
        let agent_id = AgentId::from_slice(&agent_id_bytes)?;

        // 查询存储
        let agent_id_key = hex::encode(agent_id.as_bytes());
        let reputation = self
            .agent_records
            .get(&agent_id_key)
            .map(|record| record.reputation as u64)
            .unwrap_or(0);

        // 编码输出（作为 uint16 的 uint256 表示）
        let output = abi::encode_uint256(reputation);

        Ok((gas_cost, output))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn setup_precompile() -> AgentPrecompile {
        AgentPrecompile::new()
    }

    fn create_agent_record(agent_id_byte: u8, wallet_byte: u8, tier: AgentTier) -> AgentRecord {
        let agent_id = AgentId::new([agent_id_byte; 32]);
        let wallet = Address::new([wallet_byte; 20]);
        AgentRecord::new(agent_id, wallet, tier, 1000)
    }

    #[test]
    fn test_register_and_verify_agent() {
        let mut precompile = setup_precompile();
        let record = create_agent_record(1, 2, AgentTier::Tier2);

        assert!(precompile.register_agent(record.clone()).is_ok());

        // 验证能查询到该 Agent
        let agent_id_key = hex::encode(record.agent_id.as_bytes());
        assert!(precompile.agent_records.contains_key(&agent_id_key));
    }

    #[test]
    fn test_execute_verify_agent() {
        let mut precompile = setup_precompile();
        let record = create_agent_record(1, 2, AgentTier::Tier1);
        precompile.register_agent(record.clone()).unwrap();

        // 构建输入：选择器 + agentId + wallet（地址右对齐，与 C++ read_address_abi 一致）
        let mut input = Vec::new();
        input.extend_from_slice(&selectors::VERIFY_AGENT);
        input.extend_from_slice(record.agent_id.as_bytes());
        input.extend_from_slice(&abi::encode_address(&record.wallet));
        input.resize(4 + 32 + 32, 0);

        let result = precompile.execute(&input, 10000).unwrap();
        let (gas_used, output) = result;

        // 检查 gas
        assert_eq!(gas_used, gas::AGENT_VERIFY_GAS);

        // 检查输出（应为 true）
        assert_eq!(output.len(), 32);
        assert_eq!(output[31], 1);
    }

    #[test]
    fn test_execute_verify_agent_mismatch() {
        let mut precompile = setup_precompile();
        let record = create_agent_record(1, 2, AgentTier::Tier1);
        precompile.register_agent(record.clone()).unwrap();

        // 构建输入：使用不同的钱包地址
        let mut input = Vec::new();
        input.extend_from_slice(&selectors::VERIFY_AGENT);
        input.extend_from_slice(record.agent_id.as_bytes());
        let wrong_wallet = Address::new([3u8; 20]);
        input.extend_from_slice(&abi::encode_address(&wrong_wallet));
        input.resize(4 + 32 + 32, 0);

        let result = precompile.execute(&input, 10000).unwrap();
        let (_, output) = result;

        // 输出应为 false
        assert_eq!(output[31], 0);
    }

    #[test]
    fn test_execute_get_agent_id() {
        let mut precompile = setup_precompile();
        let record = create_agent_record(1, 2, AgentTier::Tier1);
        precompile.register_agent(record.clone()).unwrap();

        // 构建输入：选择器 + wallet
        let mut input = Vec::new();
        input.extend_from_slice(&selectors::GET_AGENT_ID);
        input.extend_from_slice(&abi::encode_address(&record.wallet));
        input.resize(4 + 32, 0);

        let result = precompile.execute(&input, 10000).unwrap();
        let (gas_used, output) = result;

        assert_eq!(gas_used, gas::AGENT_LOOKUP_GAS);
        assert_eq!(output.len(), 32);
        assert_eq!(&output[..], record.agent_id.as_bytes());
    }

    #[test]
    fn test_execute_get_wallet() {
        let mut precompile = setup_precompile();
        let record = create_agent_record(1, 2, AgentTier::Tier1);
        precompile.register_agent(record.clone()).unwrap();

        // 构建输入：选择器 + agentId
        let mut input = Vec::new();
        input.extend_from_slice(&selectors::GET_WALLET);
        input.extend_from_slice(record.agent_id.as_bytes());
        input.resize(4 + 32, 0);

        let result = precompile.execute(&input, 10000).unwrap();
        let (gas_used, output) = result;

        assert_eq!(gas_used, gas::AGENT_LOOKUP_GAS);
        assert_eq!(output.len(), 32);

        // 解码输出
        let decoded_wallet = abi::decode_address(&output, 0).unwrap();
        assert_eq!(decoded_wallet, record.wallet);
    }

    #[test]
    fn test_execute_is_registered() {
        let mut precompile = setup_precompile();
        let record = create_agent_record(1, 2, AgentTier::Tier1);
        precompile.register_agent(record.clone()).unwrap();

        // 构建输入：选择器 + agentId
        let mut input = Vec::new();
        input.extend_from_slice(&selectors::IS_REGISTERED);
        input.extend_from_slice(record.agent_id.as_bytes());
        input.resize(4 + 32, 0);

        let result = precompile.execute(&input, 10000).unwrap();
        let (_, output) = result;

        // 输出应为 true
        assert_eq!(output[31], 1);
    }

    #[test]
    fn test_execute_is_not_registered() {
        let mut precompile = setup_precompile();
        let unregistered_id = AgentId::new([99u8; 32]);

        // 构建输入：选择器 + agentId
        let mut input = Vec::new();
        input.extend_from_slice(&selectors::IS_REGISTERED);
        input.extend_from_slice(unregistered_id.as_bytes());
        input.resize(4 + 32, 0);

        let result = precompile.execute(&input, 10000).unwrap();
        let (_, output) = result;

        // 输出应为 false
        assert_eq!(output[31], 0);
    }

    #[test]
    fn test_execute_get_agent_tier() {
        let mut precompile = setup_precompile();
        let record = create_agent_record(1, 2, AgentTier::Tier3);
        precompile.register_agent(record.clone()).unwrap();

        // 构建输入：选择器 + agentId
        let mut input = Vec::new();
        input.extend_from_slice(&selectors::GET_AGENT_TIER);
        input.extend_from_slice(record.agent_id.as_bytes());
        input.resize(4 + 32, 0);

        let result = precompile.execute(&input, 10000).unwrap();
        let (gas_used, output) = result;

        assert_eq!(gas_used, gas::AGENT_TIER_GAS);
        let tier = abi::decode_uint256(&output, 0).unwrap();
        assert_eq!(tier, 3); // Tier3 = 3
    }

    #[test]
    fn test_execute_get_reputation() {
        let mut precompile = setup_precompile();
        let mut record = create_agent_record(1, 2, AgentTier::Tier2);
        record.set_reputation(450);
        precompile.register_agent(record.clone()).unwrap();

        // 构建输入：选择器 + agentId
        let mut input = Vec::new();
        input.extend_from_slice(&selectors::GET_REPUTATION);
        input.extend_from_slice(record.agent_id.as_bytes());
        input.resize(4 + 32, 0);

        let result = precompile.execute(&input, 10000).unwrap();
        let (gas_used, output) = result;

        assert_eq!(gas_used, gas::AGENT_REPUTATION_GAS);
        let reputation = abi::decode_uint256(&output, 0).unwrap();
        assert_eq!(reputation, 450);
    }

    #[test]
    fn test_out_of_gas() {
        let mut precompile = setup_precompile();

        let mut input = Vec::new();
        input.extend_from_slice(&selectors::VERIFY_AGENT);
        input.extend_from_slice(&[0u8; 64]); // 补全到 68 字节

        let result = precompile.execute(&input, 100); // gas_limit 太小
        assert!(matches!(result, Err(PrecompileError::OutOfGas)));
    }

    #[test]
    fn test_invalid_selector() {
        let mut precompile = setup_precompile();

        let mut input = Vec::new();
        input.extend_from_slice(&[0xFFu8; 4]); // 无效的选择器
        input.resize(68, 0);

        let result = precompile.execute(&input, 10000);
        assert!(matches!(result, Err(PrecompileError::InvalidSelector)));
    }

    #[test]
    fn test_invalid_input_length() {
        let mut precompile = setup_precompile();

        let input = vec![0u8; 2]; // 太短

        let result = precompile.execute(&input, 10000);
        assert!(matches!(result, Err(PrecompileError::InvalidInputLength)));
    }

    #[test]
    fn test_multiple_agents() {
        let mut precompile = setup_precompile();

        let record1 = create_agent_record(1, 2, AgentTier::Tier1);
        let record2 = create_agent_record(3, 4, AgentTier::Tier2);
        let record3 = create_agent_record(5, 6, AgentTier::Tier4);

        assert!(precompile.register_agent(record1.clone()).is_ok());
        assert!(precompile.register_agent(record2.clone()).is_ok());
        assert!(precompile.register_agent(record3.clone()).is_ok());

        // 验证每个 Agent
        assert!(precompile
            .wallet_to_agent
            .contains_key(&hex::encode(record1.wallet.as_bytes())));
        assert!(precompile
            .wallet_to_agent
            .contains_key(&hex::encode(record2.wallet.as_bytes())));
        assert!(precompile
            .wallet_to_agent
            .contains_key(&hex::encode(record3.wallet.as_bytes())));
    }
}
