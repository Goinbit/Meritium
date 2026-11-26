//! 类型定义模块 / Agent Precompile Type Definitions
//!
//! 本模块定义 Agent 预编译合约涉及的所有核心类型，包括：
//! - Agent 身份标识
//! - 质押等级
//! - Agent 记录
//! - 预编译结果与错误

use std::fmt;

/// Agent 唯一标识符 / Agent Unique Identifier
///
/// 由 32 字节组成，通常是钱包地址的 Keccak256 哈希值或其他确定性生成的值。
/// 示例：来自 Master Wallet 地址的 Keccak256(address || nonce)
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct AgentId([u8; 32]);

impl AgentId {
    /// 从字节数组创建 AgentId
    pub fn new(bytes: [u8; 32]) -> Self {
        AgentId(bytes)
    }

    /// 获取内部字节数组的引用
    pub fn as_bytes(&self) -> &[u8; 32] {
        &self.0
    }

    /// 将 AgentId 转换为字节向量（用于编码）
    pub fn to_vec(&self) -> Vec<u8> {
        self.0.to_vec()
    }

    /// 从字节切片创建 AgentId（长度必须为 32）
    pub fn from_slice(slice: &[u8]) -> Result<Self, PrecompileError> {
        if slice.len() != 32 {
            return Err(PrecompileError::InvalidAgentIdLength);
        }
        let mut bytes = [0u8; 32];
        bytes.copy_from_slice(slice);
        Ok(AgentId(bytes))
    }
}

impl fmt::Display for AgentId {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "0x{}", hex::encode(&self.0))
    }
}

/// 以太坊账户地址 / Ethereum Account Address
///
/// 20 字节地址，通常是公钥的 Keccak256 哈希的后 20 字节
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct Address([u8; 20]);

impl Address {
    /// 从字节数组创建地址
    pub fn new(bytes: [u8; 20]) -> Self {
        Address(bytes)
    }

    /// 获取内部字节数组的引用
    pub fn as_bytes(&self) -> &[u8; 20] {
        &self.0
    }

    /// 将地址转换为字节向量
    pub fn to_vec(&self) -> Vec<u8> {
        self.0.to_vec()
    }

    /// 从字节切片创建地址
    pub fn from_slice(slice: &[u8]) -> Result<Self, PrecompileError> {
        if slice.len() != 20 {
            return Err(PrecompileError::InvalidAddressLength);
        }
        let mut bytes = [0u8; 20];
        bytes.copy_from_slice(slice);
        Ok(Address(bytes))
    }

    /// 获取零地址
    pub fn zero() -> Self {
        Address([0u8; 20])
    }

    /// 检查是否为零地址
    pub fn is_zero(&self) -> bool {
        self.0 == [0u8; 20]
    }
}

impl fmt::Display for Address {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "0x{}", hex::encode(&self.0))
    }
}

/// Agent 质押等级 / Agent Staking Tier
///
/// 四个等级对应不同的质押量和角色倍数：
/// - Tier 1: 500 MTC, 倍数 1.0×
/// - Tier 2: 2,000 MTC, 倍数 1.5×
/// - Tier 3: 5,000 MTC, 倍数 2.2×
/// - Tier 4: 15,000 MTC, 倍数 3.5×
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum AgentTier {
    /// 基础 Agent / Basic Agent (1)
    Tier1 = 1,
    /// 高级 Agent / Advanced Agent (2)
    Tier2 = 2,
    /// 专家 Agent / Expert Agent (3)
    Tier3 = 3,
    /// 精英 Agent / Elite Agent (4)
    Tier4 = 4,
}

impl AgentTier {
    /// 返回该等级所需的质押量（MTC）
    pub fn stake_requirement(&self) -> u64 {
        match self {
            AgentTier::Tier1 => 500,
            AgentTier::Tier2 => 2_000,
            AgentTier::Tier3 => 5_000,
            AgentTier::Tier4 => 15_000,
        }
    }

    /// 返回该等级的角色倍数（百倍表示）
    /// 例如 Tier1 返回 100，表示 1.0×；Tier2 返回 150，表示 1.5×
    pub fn multiplier_basis_points(&self) -> u32 {
        match self {
            AgentTier::Tier1 => 100, // 1.0×
            AgentTier::Tier2 => 150, // 1.5×
            AgentTier::Tier3 => 220, // 2.2×
            AgentTier::Tier4 => 350, // 3.5×
        }
    }

    /// 从数字创建 AgentTier
    pub fn from_u8(value: u8) -> Result<Self, PrecompileError> {
        match value {
            1 => Ok(AgentTier::Tier1),
            2 => Ok(AgentTier::Tier2),
            3 => Ok(AgentTier::Tier3),
            4 => Ok(AgentTier::Tier4),
            _ => Err(PrecompileError::InvalidAgentTier),
        }
    }

    /// 转换为 u8
    pub fn as_u8(&self) -> u8 {
        *self as u8
    }
}

impl fmt::Display for AgentTier {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            AgentTier::Tier1 => write!(f, "Tier1"),
            AgentTier::Tier2 => write!(f, "Tier2"),
            AgentTier::Tier3 => write!(f, "Tier3"),
            AgentTier::Tier4 => write!(f, "Tier4"),
        }
    }
}

/// Agent 完整记录 / Agent Complete Record
///
/// 存储在链上或预编译状态中的 Agent 的所有关键信息
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AgentRecord {
    /// Agent 唯一标识符
    pub agent_id: AgentId,
    /// 绑定的钱包地址（Master Wallet）
    pub wallet: Address,
    /// 当前质押等级
    pub tier: AgentTier,
    /// 声誉分（0-500，基础值为 300）
    pub reputation: u16,
    /// 注册时间戳（秒）
    pub registered_at: u64,
    /// 完成的任务总数
    pub task_count: u32,
    /// 被惩罚（slash）的次数
    pub slash_count: u16,
}

impl AgentRecord {
    /// 创建新的 Agent 记录
    pub fn new(agent_id: AgentId, wallet: Address, tier: AgentTier, registered_at: u64) -> Self {
        AgentRecord {
            agent_id,
            wallet,
            tier,
            reputation: 300, // 初始声誉分
            registered_at,
            task_count: 0,
            slash_count: 0,
        }
    }

    /// 增加任务计数
    pub fn increment_task_count(&mut self) {
        self.task_count = self.task_count.saturating_add(1);
    }

    /// 记录一次惩罚
    pub fn record_slash(&mut self) {
        self.slash_count = self.slash_count.saturating_add(1);
    }

    /// 更新声誉分（限制范围 0-500）
    pub fn set_reputation(&mut self, reputation: u16) {
        self.reputation = reputation.min(500);
    }

    /// 更新质押等级
    pub fn set_tier(&mut self, tier: AgentTier) {
        self.tier = tier;
    }
}

/// 预编译操作类型 / Precompile Operation Type
///
/// 用于 gas 计量，区分不同操作的计算成本
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AgentOperation {
    /// Agent 身份验证
    Verify,
    /// 根据钱包查询 agentId
    LookupById,
    /// 根据 agentId 查询钱包地址
    LookupWallet,
    /// 检查是否已注册
    IsRegistered,
    /// 查询质押等级
    GetTier,
    /// 查询声誉分
    GetReputation,
}

/// 预编译操作结果 / Precompile Result Type
///
/// 标准的 Rust Result 类型，用于返回预编译操作的结果
pub type PrecompileResult<T> = Result<T, PrecompileError>;

/// 预编译错误类型 / Precompile Error Type
///
/// 定义所有可能发生在预编译操作中的错误
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum PrecompileError {
    /// Gas 不足
    OutOfGas,
    /// 输入长度不合法
    InvalidInputLength,
    /// 函数选择器不合法
    InvalidSelector,
    /// Agent ID 长度不合法
    InvalidAgentIdLength,
    /// 地址长度不合法
    InvalidAddressLength,
    /// Agent 未注册
    AgentNotFound,
    /// 地址未绑定到任何 Agent
    AddressNotFound,
    /// 质押等级无效
    InvalidAgentTier,
    /// 编码/解码错误
    EncodingError,
    /// 身份验证失败（agentId 和 wallet 不匹配）
    VerificationFailed,
    /// 其他错误
    InternalError(String),
}

impl fmt::Display for PrecompileError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            PrecompileError::OutOfGas => write!(f, "Precompile: Out of gas"),
            PrecompileError::InvalidInputLength => write!(f, "Precompile: Invalid input length"),
            PrecompileError::InvalidSelector => write!(f, "Precompile: Invalid function selector"),
            PrecompileError::InvalidAgentIdLength => {
                write!(f, "Precompile: Invalid agent ID length")
            }
            PrecompileError::InvalidAddressLength => {
                write!(f, "Precompile: Invalid address length")
            }
            PrecompileError::AgentNotFound => write!(f, "Precompile: Agent not found"),
            PrecompileError::AddressNotFound => write!(f, "Precompile: Address not found"),
            PrecompileError::InvalidAgentTier => write!(f, "Precompile: Invalid agent tier"),
            PrecompileError::EncodingError => write!(f, "Precompile: Encoding error"),
            PrecompileError::VerificationFailed => write!(f, "Precompile: Verification failed"),
            PrecompileError::InternalError(msg) => write!(f, "Precompile: Internal error: {}", msg),
        }
    }
}

impl std::error::Error for PrecompileError {}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_agent_id_creation() {
        let bytes = [1u8; 32];
        let agent_id = AgentId::new(bytes);
        assert_eq!(agent_id.as_bytes(), &bytes);
    }

    #[test]
    fn test_agent_id_from_slice() {
        let bytes = [2u8; 32];
        let agent_id = AgentId::from_slice(&bytes).unwrap();
        assert_eq!(agent_id.as_bytes(), &bytes);
    }

    #[test]
    fn test_agent_id_from_slice_invalid_length() {
        let bytes = [2u8; 20];
        let result = AgentId::from_slice(&bytes);
        assert!(matches!(result, Err(PrecompileError::InvalidAgentIdLength)));
    }

    #[test]
    fn test_address_creation() {
        let bytes = [3u8; 20];
        let addr = Address::new(bytes);
        assert_eq!(addr.as_bytes(), &bytes);
    }

    #[test]
    fn test_address_zero() {
        let addr = Address::zero();
        assert!(addr.is_zero());
    }

    #[test]
    fn test_agent_tier_stake_requirement() {
        assert_eq!(AgentTier::Tier1.stake_requirement(), 500);
        assert_eq!(AgentTier::Tier2.stake_requirement(), 2_000);
        assert_eq!(AgentTier::Tier3.stake_requirement(), 5_000);
        assert_eq!(AgentTier::Tier4.stake_requirement(), 15_000);
    }

    #[test]
    fn test_agent_tier_multiplier() {
        assert_eq!(AgentTier::Tier1.multiplier_basis_points(), 100);
        assert_eq!(AgentTier::Tier2.multiplier_basis_points(), 150);
        assert_eq!(AgentTier::Tier3.multiplier_basis_points(), 220);
        assert_eq!(AgentTier::Tier4.multiplier_basis_points(), 350);
    }

    #[test]
    fn test_agent_tier_from_u8() {
        assert_eq!(AgentTier::from_u8(1).unwrap(), AgentTier::Tier1);
        assert_eq!(AgentTier::from_u8(2).unwrap(), AgentTier::Tier2);
        assert_eq!(AgentTier::from_u8(3).unwrap(), AgentTier::Tier3);
        assert_eq!(AgentTier::from_u8(4).unwrap(), AgentTier::Tier4);
        assert!(AgentTier::from_u8(5).is_err());
    }

    #[test]
    fn test_agent_record_creation() {
        let agent_id = AgentId::new([1u8; 32]);
        let wallet = Address::new([2u8; 20]);
        let record = AgentRecord::new(agent_id, wallet, AgentTier::Tier2, 1000);

        assert_eq!(record.agent_id, agent_id);
        assert_eq!(record.wallet, wallet);
        assert_eq!(record.tier, AgentTier::Tier2);
        assert_eq!(record.reputation, 300);
        assert_eq!(record.task_count, 0);
        assert_eq!(record.slash_count, 0);
    }

    #[test]
    fn test_agent_record_mutations() {
        let agent_id = AgentId::new([1u8; 32]);
        let wallet = Address::new([2u8; 20]);
        let mut record = AgentRecord::new(agent_id, wallet, AgentTier::Tier1, 1000);

        record.increment_task_count();
        assert_eq!(record.task_count, 1);

        record.record_slash();
        assert_eq!(record.slash_count, 1);

        record.set_reputation(400);
        assert_eq!(record.reputation, 400);

        record.set_tier(AgentTier::Tier3);
        assert_eq!(record.tier, AgentTier::Tier3);
    }

    #[test]
    fn test_reputation_max_capped() {
        let agent_id = AgentId::new([1u8; 32]);
        let wallet = Address::new([2u8; 20]);
        let mut record = AgentRecord::new(agent_id, wallet, AgentTier::Tier1, 1000);

        record.set_reputation(600);
        assert_eq!(record.reputation, 500); // 被限制在最大值 500
    }
}
