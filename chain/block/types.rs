//! 区块类型定义模块 / Block Type Definitions
//!
//! 本模块定义 AgentBlockHeader 和 Agent 状态分区相关的所有核心类型。
//! 包括：
//! - H256, H64, U256, Address, Bytes 等基础类型别名
//! - SlashLevel 惩罚等级枚举
//! - AgentTier 质押等级（重新导出）

use std::fmt;

// ============================================================================
// 基础类型别名 / Primitive Type Aliases
// ============================================================================

/// 256 位哈希值 / 256-bit Hash
/// 用于表示区块哈希、状态根、交易根等 32 字节的哈希值
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub struct H256([u8; 32]);

impl H256 {
    /// 从字节数组创建 H256
    pub fn new(bytes: [u8; 32]) -> Self {
        H256(bytes)
    }

    /// 获取零哈希值
    pub fn zero() -> Self {
        H256([0u8; 32])
    }

    /// 检查是否为零哈希
    pub fn is_zero(&self) -> bool {
        self.0 == [0u8; 32]
    }

    /// 获取内部字节数组的引用
    pub fn as_bytes(&self) -> &[u8; 32] {
        &self.0
    }

    /// 转换为字节向量
    pub fn to_vec(&self) -> Vec<u8> {
        self.0.to_vec()
    }

    /// 从字节切片创建 H256（长度必须为 32）
    pub fn from_slice(slice: &[u8]) -> Result<Self, BlockError> {
        if slice.len() != 32 {
            return Err(BlockError::InvalidHashLength);
        }
        let mut bytes = [0u8; 32];
        bytes.copy_from_slice(slice);
        Ok(H256(bytes))
    }
}

impl fmt::Display for H256 {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "0x{}", hex::encode(&self.0))
    }
}

impl Default for H256 {
    fn default() -> Self {
        H256::zero()
    }
}

// ============================================================================

/// 64 位哈希值（用于 mix_hash 和 nonce） / 64-bit Hash
/// 用于表示区块的 mix_hash 和 nonce，8 字节
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct H64([u8; 8]);

impl H64 {
    /// 从字节数组创建 H64
    pub fn new(bytes: [u8; 8]) -> Self {
        H64(bytes)
    }

    /// 获取零值
    pub fn zero() -> Self {
        H64([0u8; 8])
    }

    /// 获取内部字节数组的引用
    pub fn as_bytes(&self) -> &[u8; 8] {
        &self.0
    }

    /// 转换为字节向量
    pub fn to_vec(&self) -> Vec<u8> {
        self.0.to_vec()
    }

    /// 从字节切片创建 H64
    pub fn from_slice(slice: &[u8]) -> Result<Self, BlockError> {
        if slice.len() != 8 {
            return Err(BlockError::InvalidHashLength);
        }
        let mut bytes = [0u8; 8];
        bytes.copy_from_slice(slice);
        Ok(H64(bytes))
    }
}

impl fmt::Display for H64 {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "0x{}", hex::encode(&self.0))
    }
}

impl Default for H64 {
    fn default() -> Self {
        H64::zero()
    }
}

// ============================================================================

/// 256 位无符号整数 / 256-bit Unsigned Integer
/// 用于表示 gas 相关的大数值
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct U256(pub(crate) u128, pub(crate) u128); // 高 128 位，低 128 位

impl U256 {
    /// 从 u64 创建 U256
    pub fn from_u64(value: u64) -> Self {
        U256(0, value as u128)
    }

    /// 从 u128 创建 U256
    pub fn from_u128(value: u128) -> Self {
        U256(0, value)
    }

    /// 获取零值
    pub fn zero() -> Self {
        U256(0, 0)
    }

    /// 检查是否为零
    pub fn is_zero(&self) -> bool {
        self.0 == 0 && self.1 == 0
    }

    /// 转换为 u128（如果超出范围返回错误）
    pub fn to_u128(&self) -> Result<u128, BlockError> {
        if self.0 == 0 {
            Ok(self.1)
        } else {
            Err(BlockError::U256Overflow)
        }
    }

    /// 转换为 u64（如果超出范围返回错误）
    pub fn to_u64(&self) -> Result<u64, BlockError> {
        if self.0 == 0 && self.1 <= u64::MAX as u128 {
            Ok(self.1 as u64)
        } else {
            Err(BlockError::U256Overflow)
        }
    }

    /// 将自己作为字节向量返回（32 字节，大端法）
    pub fn to_bytes(&self) -> Vec<u8> {
        let mut bytes = Vec::with_capacity(32);
        bytes.extend_from_slice(&self.0.to_be_bytes());
        bytes.extend_from_slice(&self.1.to_be_bytes());
        bytes
    }

    /// 从字节切片创建 U256
    pub fn from_slice(slice: &[u8]) -> Result<Self, BlockError> {
        if slice.len() != 32 {
            return Err(BlockError::InvalidHashLength);
        }
        let high = u128::from_be_bytes([
            slice[0], slice[1], slice[2], slice[3], slice[4], slice[5], slice[6], slice[7],
            slice[8], slice[9], slice[10], slice[11], slice[12], slice[13], slice[14], slice[15],
        ]);
        let low = u128::from_be_bytes([
            slice[16], slice[17], slice[18], slice[19], slice[20], slice[21], slice[22], slice[23],
            slice[24], slice[25], slice[26], slice[27], slice[28], slice[29], slice[30], slice[31],
        ]);
        Ok(U256(high, low))
    }
}

impl fmt::Display for U256 {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "0x{}", hex::encode(self.to_bytes()))
    }
}

impl Default for U256 {
    fn default() -> Self {
        U256::zero()
    }
}

impl From<u64> for U256 {
    fn from(value: u64) -> Self {
        U256::from_u64(value)
    }
}

impl From<u128> for U256 {
    fn from(value: u128) -> Self {
        U256::from_u128(value)
    }
}

// ============================================================================

/// 以太坊账户地址 / Ethereum Account Address
/// 20 字节地址，通常是公钥的 Keccak256 哈希的后 20 字节
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct Address([u8; 20]);

impl Address {
    /// 从字节数组创建地址
    pub fn new(bytes: [u8; 20]) -> Self {
        Address(bytes)
    }

    /// 获取零地址
    pub fn zero() -> Self {
        Address([0u8; 20])
    }

    /// 检查是否为零地址
    pub fn is_zero(&self) -> bool {
        self.0 == [0u8; 20]
    }

    /// 获取内部字节数组的引用
    pub fn as_bytes(&self) -> &[u8; 20] {
        &self.0
    }

    /// 转换为字节向量
    pub fn to_vec(&self) -> Vec<u8> {
        self.0.to_vec()
    }

    /// 从字节切片创建地址
    pub fn from_slice(slice: &[u8]) -> Result<Self, BlockError> {
        if slice.len() != 20 {
            return Err(BlockError::InvalidAddressLength);
        }
        let mut bytes = [0u8; 20];
        bytes.copy_from_slice(slice);
        Ok(Address(bytes))
    }
}

impl fmt::Display for Address {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "0x{}", hex::encode(&self.0))
    }
}

impl Default for Address {
    fn default() -> Self {
        Address::zero()
    }
}

// ============================================================================

/// 灵活长度的二进制数据 / Flexible-length Binary Data
/// 用于表示区块的 extra_data 和其他可变长度的字段
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Bytes(pub Vec<u8>);

impl Bytes {
    /// 创建空的 Bytes
    pub fn new() -> Self {
        Bytes(Vec::new())
    }

    /// 从 Vec<u8> 创建 Bytes
    pub fn from_vec(vec: Vec<u8>) -> Self {
        Bytes(vec)
    }

    /// 获取长度
    pub fn len(&self) -> usize {
        self.0.len()
    }

    /// 检查是否为空
    pub fn is_empty(&self) -> bool {
        self.0.is_empty()
    }

    /// 作为字节切片
    pub fn as_slice(&self) -> &[u8] {
        &self.0
    }
}

impl Default for Bytes {
    fn default() -> Self {
        Bytes::new()
    }
}

impl fmt::Display for Bytes {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "0x{}", hex::encode(&self.0))
    }
}

// ============================================================================

/// 区块 Bloom Filter / Bloom Filter
/// 2048 位（256 字节）的 Bloom Filter，用于快速搜索日志
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Bloom([u8; 256]);

impl Bloom {
    /// 创建空的 Bloom Filter
    pub fn new() -> Self {
        Bloom([0u8; 256])
    }

    /// 从字节数组创建 Bloom
    pub fn from_bytes(bytes: [u8; 256]) -> Self {
        Bloom(bytes)
    }

    /// 获取内部字节数组的引用
    pub fn as_bytes(&self) -> &[u8; 256] {
        &self.0
    }

    /// 转换为字节向量
    pub fn to_vec(&self) -> Vec<u8> {
        self.0.to_vec()
    }
}

impl Default for Bloom {
    fn default() -> Self {
        Bloom::new()
    }
}

impl fmt::Display for Bloom {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "0x{}", hex::encode(&self.0))
    }
}

// ============================================================================
// Agent 相关类型 / Agent-related Types
// ============================================================================

/// Agent 质押等级 / Agent Staking Tier
/// 四个等级对应不同的质押量和角色倍数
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
            AgentTier::Tier1 => 100,   // 1.0×
            AgentTier::Tier2 => 150,   // 1.5×
            AgentTier::Tier3 => 220,   // 2.2×
            AgentTier::Tier4 => 350,   // 3.5×
        }
    }

    /// 从数字创建 AgentTier
    pub fn from_u8(value: u8) -> Result<Self, BlockError> {
        match value {
            1 => Ok(AgentTier::Tier1),
            2 => Ok(AgentTier::Tier2),
            3 => Ok(AgentTier::Tier3),
            4 => Ok(AgentTier::Tier4),
            _ => Err(BlockError::InvalidAgentTier),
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

// ============================================================================

/// Agent 唯一标识符 / Agent Unique Identifier
/// 32 字节的 Agent ID，通常是钱包地址的 Keccak256 哈希
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub struct AgentId(pub H256);

impl AgentId {
    /// 从 H256 创建 AgentId
    pub fn new(hash: H256) -> Self {
        AgentId(hash)
    }

    /// 获取零 ID
    pub fn zero() -> Self {
        AgentId(H256::zero())
    }

    /// 作为字节切片
    pub fn as_bytes(&self) -> &[u8; 32] {
        self.0.as_bytes()
    }
}

impl fmt::Display for AgentId {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}", self.0)
    }
}

// ============================================================================

/// 惩罚等级 / Slash Level
/// 定义四个惩罚等级及其对应的惩罚比例
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SlashLevel {
    /// 轻微违规（延迟等） - 质押 1%
    Minor = 1,
    /// 任务造假 - 质押 10%
    Medium = 2,
    /// 重复造假 - 质押 30%
    Major = 3,
    /// 攻击网络 - 质押 100% + 封禁
    Critical = 4,
}

impl SlashLevel {
    /// 返回惩罚比例（百分比）
    pub fn slash_percentage(&self) -> u32 {
        match self {
            SlashLevel::Minor => 1,
            SlashLevel::Medium => 10,
            SlashLevel::Major => 30,
            SlashLevel::Critical => 100,
        }
    }

    /// 从数字创建 SlashLevel
    pub fn from_u8(value: u8) -> Result<Self, BlockError> {
        match value {
            1 => Ok(SlashLevel::Minor),
            2 => Ok(SlashLevel::Medium),
            3 => Ok(SlashLevel::Major),
            4 => Ok(SlashLevel::Critical),
            _ => Err(BlockError::InvalidSlashLevel),
        }
    }

    /// 转换为 u8
    pub fn as_u8(&self) -> u8 {
        *self as u8
    }
}

impl fmt::Display for SlashLevel {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            SlashLevel::Minor => write!(f, "Minor"),
            SlashLevel::Medium => write!(f, "Medium"),
            SlashLevel::Major => write!(f, "Major"),
            SlashLevel::Critical => write!(f, "Critical"),
        }
    }
}

// ============================================================================
// 错误类型 / Error Types
// ============================================================================

/// 区块相关的错误 / Block-related Errors
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum BlockError {
    /// 哈希长度不合法
    InvalidHashLength,
    /// 地址长度不合法
    InvalidAddressLength,
    /// 无效的 Agent 等级
    InvalidAgentTier,
    /// 无效的惩罚等级
    InvalidSlashLevel,
    /// U256 数值溢出
    U256Overflow,
    /// RLP 编码/解码错误
    RlpError(String),
    /// 序列化/反序列化错误
    SerializationError(String),
    /// 区块验证失败
    VerificationFailed(String),
    /// 状态根验证失败
    InvalidStateRoot,
    /// Agent 状态分区验证失败
    InvalidAgentStateRoot,
    /// 其他错误
    Other(String),
}

impl fmt::Display for BlockError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            BlockError::InvalidHashLength => write!(f, "Block: Invalid hash length"),
            BlockError::InvalidAddressLength => write!(f, "Block: Invalid address length"),
            BlockError::InvalidAgentTier => write!(f, "Block: Invalid agent tier"),
            BlockError::InvalidSlashLevel => write!(f, "Block: Invalid slash level"),
            BlockError::U256Overflow => write!(f, "Block: U256 overflow"),
            BlockError::RlpError(msg) => write!(f, "Block: RLP error: {}", msg),
            BlockError::SerializationError(msg) => write!(f, "Block: Serialization error: {}", msg),
            BlockError::VerificationFailed(msg) => write!(f, "Block: Verification failed: {}", msg),
            BlockError::InvalidStateRoot => write!(f, "Block: Invalid state root"),
            BlockError::InvalidAgentStateRoot => write!(f, "Block: Invalid agent state root"),
            BlockError::Other(msg) => write!(f, "Block: {}", msg),
        }
    }
}

impl std::error::Error for BlockError {}

/// Block 操作结果 / Block Result Type
pub type BlockResult<T> = Result<T, BlockError>;

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_h256_creation() {
        let bytes = [1u8; 32];
        let h256 = H256::new(bytes);
        assert_eq!(h256.as_bytes(), &bytes);
    }

    #[test]
    fn test_h256_zero() {
        let h256 = H256::zero();
        assert!(h256.is_zero());
    }

    #[test]
    fn test_h256_from_slice() {
        let bytes = [2u8; 32];
        let h256 = H256::from_slice(&bytes).unwrap();
        assert_eq!(h256.as_bytes(), &bytes);
    }

    #[test]
    fn test_h256_invalid_length() {
        let bytes = [2u8; 20];
        let result = H256::from_slice(&bytes);
        assert!(matches!(result, Err(BlockError::InvalidHashLength)));
    }

    #[test]
    fn test_h64_creation() {
        let bytes = [3u8; 8];
        let h64 = H64::new(bytes);
        assert_eq!(h64.as_bytes(), &bytes);
    }

    #[test]
    fn test_u256_from_u64() {
        let u256 = U256::from_u64(1000);
        assert_eq!(u256.to_u64().unwrap(), 1000);
    }

    #[test]
    fn test_u256_zero() {
        let u256 = U256::zero();
        assert!(u256.is_zero());
    }

    #[test]
    fn test_address_creation() {
        let bytes = [4u8; 20];
        let addr = Address::new(bytes);
        assert_eq!(addr.as_bytes(), &bytes);
    }

    #[test]
    fn test_address_zero() {
        let addr = Address::zero();
        assert!(addr.is_zero());
    }

    #[test]
    fn test_bloom_creation() {
        let bloom = Bloom::new();
        assert_eq!(bloom.as_bytes(), &[0u8; 256]);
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
    fn test_slash_level_percentage() {
        assert_eq!(SlashLevel::Minor.slash_percentage(), 1);
        assert_eq!(SlashLevel::Medium.slash_percentage(), 10);
        assert_eq!(SlashLevel::Major.slash_percentage(), 30);
        assert_eq!(SlashLevel::Critical.slash_percentage(), 100);
    }
}
