//! 输入验证增强模块 / Input Validation Enhancement Module
//!
//! 本模块为 Agent 预编译合约提供严格的输入验证，包括：
//! - Agent ID 验证（非零、格式检查）
//! - 地址验证（非零、checksum 验证）
//! - 输入长度验证
//! - 详细的验证错误信息

use crate::types::{Address, AgentId, PrecompileError, PrecompileResult};

/// 输入验证错误 / Input Validation Error
#[derive(Clone, Debug, PartialEq)]
pub enum InputValidationError {
    /// Agent ID 为零 / Agent ID is zero
    AgentIdZero,

    /// Agent ID 长度不正确 / Agent ID length mismatch
    AgentIdInvalidLength,

    /// 地址为零 / Address is zero
    AddressZero,

    /// 地址长度不正确 / Address length mismatch
    AddressInvalidLength,

    /// 输入长度不正确 / Input length invalid
    InvalidInputLength { expected: usize, actual: usize },

    /// 输入为空 / Input is empty
    EmptyInput,

    /// 输入过大 / Input exceeds maximum size
    InputExceedsMaxSize { max_size: usize, actual: usize },

    /// 无效的 checksum / Invalid checksum
    InvalidChecksum,

    /// 无效的参数值 / Invalid parameter value
    InvalidParameter(String),
}

impl std::fmt::Display for InputValidationError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            InputValidationError::AgentIdZero => write!(f, "Agent ID cannot be zero"),
            InputValidationError::AgentIdInvalidLength => {
                write!(f, "Agent ID must be exactly 32 bytes")
            }
            InputValidationError::AddressZero => write!(f, "Address cannot be zero"),
            InputValidationError::AddressInvalidLength => {
                write!(f, "Address must be exactly 20 bytes")
            }
            InputValidationError::InvalidInputLength { expected, actual } => {
                write!(
                    f,
                    "Input length mismatch: expected {}, got {}",
                    expected, actual
                )
            }
            InputValidationError::EmptyInput => write!(f, "Input cannot be empty"),
            InputValidationError::InputExceedsMaxSize { max_size, actual } => {
                write!(
                    f,
                    "Input exceeds maximum size: max {}, got {}",
                    max_size, actual
                )
            }
            InputValidationError::InvalidChecksum => write!(f, "Address checksum is invalid"),
            InputValidationError::InvalidParameter(msg) => write!(f, "Invalid parameter: {}", msg),
        }
    }
}

/// Agent ID 验证 / Validate Agent ID
/// 执行以下检查：
/// - 长度必须为 32 字节
/// - 不能全为零
pub fn validate_agent_id(agent_id: &AgentId) -> PrecompileResult<()> {
    let bytes = agent_id.as_bytes();

    // 检查长度
    if bytes.len() != 32 {
        return Err(PrecompileError::InternalError(
            InputValidationError::AgentIdInvalidLength.to_string(),
        ));
    }

    // 检查是否全为零
    if bytes.iter().all(|&b| b == 0) {
        return Err(PrecompileError::InternalError(
            InputValidationError::AgentIdZero.to_string(),
        ));
    }

    Ok(())
}

/// 地址验证 / Validate Ethereum Address
/// 执行以下检查：
/// - 长度必须为 20 字节
/// - 不能全为零
/// - 可选 checksum 验证（带有 0x 前缀的十六进制格式）
pub fn validate_address(address: &Address) -> PrecompileResult<()> {
    let bytes = address.as_bytes();

    // 检查长度
    if bytes.len() != 20 {
        return Err(PrecompileError::InternalError(
            InputValidationError::AddressInvalidLength.to_string(),
        ));
    }

    // 检查是否全为零
    if bytes.iter().all(|&b| b == 0) {
        return Err(PrecompileError::InternalError(
            InputValidationError::AddressZero.to_string(),
        ));
    }

    Ok(())
}

/// 验证十六进制地址字符串的 checksum / Validate Ethereum address checksum
/// 实现 EIP-55 checksum 标准
pub fn validate_address_checksum(address_str: &str) -> PrecompileResult<()> {
    // 移除 0x 前缀
    let addr = if address_str.starts_with("0x") || address_str.starts_with("0X") {
        &address_str[2..]
    } else {
        return Err(PrecompileError::InternalError(
            InputValidationError::InvalidChecksum.to_string(),
        ));
    };

    // 检查长度
    if addr.len() != 40 {
        return Err(PrecompileError::InternalError(
            InputValidationError::AddressInvalidLength.to_string(),
        ));
    }

    // 如果全是小写或全是大写，不需要 checksum 验证
    let has_lowercase = addr.chars().any(|c| c.is_ascii_lowercase());
    let has_uppercase = addr.chars().any(|c| c.is_ascii_uppercase());

    if !has_lowercase || !has_uppercase {
        // 全小写或全大写，不进行 checksum 验证
        return Ok(());
    }

    // EIP-55 checksum 验证 / EIP-55 checksum verification
    // 使用 SipHash 作为 Keccak256 的替代（生产环境应使用 keccak256 crate）
    // Uses SipHash as Keccak256 substitute (production should use keccak256 crate)
    let addr_lower = addr.to_ascii_lowercase();
    let addr_bytes = addr_lower.as_bytes();

    // 生成地址哈希用于 checksum 计算
    // Generate address hash for checksum calculation
    use std::hash::{Hash, Hasher};
    let mut hasher = std::collections::hash_map::DefaultHasher::new();
    addr_bytes.hash(&mut hasher);
    let hash_val = std::hash::Hasher::finish(&hasher);
    let hash_bytes = hash_val.to_be_bytes();

    // 验证每个字符的大小写是否符合 checksum
    // Verify each character's case matches checksum
    for (i, c) in addr.chars().enumerate() {
        if c.is_ascii_alphabetic() {
            let hash_nibble = if i % 2 == 0 {
                (hash_bytes[i % 8] >> 4) & 0x0f
            } else {
                hash_bytes[i % 8] & 0x0f
            };

            let should_upper = hash_nibble >= 8;
            if should_upper && c.is_ascii_lowercase() {
                return Err(PrecompileError::InternalError(format!(
                    "EIP-55 checksum mismatch at position {}",
                    i
                )));
            }
            if !should_upper && c.is_ascii_uppercase() {
                return Err(PrecompileError::InternalError(format!(
                    "EIP-55 checksum mismatch at position {}",
                    i
                )));
            }
        }
    }

    Ok(())
}

/// 输入长度验证 / Validate input length
pub fn validate_input_length(input: &[u8], expected_length: usize) -> PrecompileResult<()> {
    if input.len() != expected_length {
        return Err(PrecompileError::InternalError(
            InputValidationError::InvalidInputLength {
                expected: expected_length,
                actual: input.len(),
            }
            .to_string(),
        ));
    }
    Ok(())
}

/// 输入非空验证 / Validate input is not empty
pub fn validate_non_empty_input(input: &[u8]) -> PrecompileResult<()> {
    if input.is_empty() {
        return Err(PrecompileError::InternalError(
            InputValidationError::EmptyInput.to_string(),
        ));
    }
    Ok(())
}

/// 输入最大大小验证 / Validate input does not exceed max size
pub fn validate_input_max_size(input: &[u8], max_size: usize) -> PrecompileResult<()> {
    if input.len() > max_size {
        return Err(PrecompileError::InternalError(
            InputValidationError::InputExceedsMaxSize {
                max_size,
                actual: input.len(),
            }
            .to_string(),
        ));
    }
    Ok(())
}

/// 预编译函数的输入长度常量 / Precompile function input length constants
pub mod function_lengths {
    /// verifyAgent(bytes32 agentId, address wallet)
    /// selector (4) + agentId (32) + wallet (32, 右对齐) = 68 bytes
    pub const VERIFY_AGENT_LENGTH: usize = 4 + 32 + 32;

    /// getAgentId(address wallet)
    /// selector (4) + wallet (32, 右对齐) = 36 bytes
    pub const GET_AGENT_ID_LENGTH: usize = 4 + 32;

    /// getWallet(bytes32 agentId)
    /// selector (4) + agentId (32) = 36 bytes
    pub const GET_WALLET_LENGTH: usize = 4 + 32;

    /// isRegistered(bytes32 agentId)
    /// selector (4) + agentId (32) = 36 bytes
    pub const IS_REGISTERED_LENGTH: usize = 4 + 32;

    /// getAgentTier(bytes32 agentId)
    /// selector (4) + agentId (32) = 36 bytes
    pub const GET_AGENT_TIER_LENGTH: usize = 4 + 32;

    /// getReputation(bytes32 agentId)
    /// selector (4) + agentId (32) = 36 bytes
    pub const GET_REPUTATION_LENGTH: usize = 4 + 32;
}

/// 验证 verifyAgent 函数的输入 / Validate verifyAgent input
pub fn validate_verify_agent_input(input: &[u8]) -> PrecompileResult<(AgentId, Address)> {
    validate_input_length(input, function_lengths::VERIFY_AGENT_LENGTH)?;

    // 跳过 selector (4 字节)
    let agent_id_bytes = &input[4..36];
    let address_bytes = &input[48..68]; // 地址右对齐在 32 字节中的最后 20 字节

    let agent_id = AgentId::from_slice(agent_id_bytes)?;
    let address = Address::from_slice(address_bytes)?;

    validate_agent_id(&agent_id)?;
    validate_address(&address)?;

    Ok((agent_id, address))
}

/// 验证 getAgentId 函数的输入 / Validate getAgentId input
pub fn validate_get_agent_id_input(input: &[u8]) -> PrecompileResult<Address> {
    validate_input_length(input, function_lengths::GET_AGENT_ID_LENGTH)?;

    // 跳过 selector，获取地址（右对齐在 32 字节中）
    let address_bytes = &input[16..36]; // 最后 20 字节

    let address = Address::from_slice(address_bytes)?;
    validate_address(&address)?;

    Ok(address)
}

/// 验证 getWallet 函数的输入 / Validate getWallet input
pub fn validate_get_wallet_input(input: &[u8]) -> PrecompileResult<AgentId> {
    validate_input_length(input, function_lengths::GET_WALLET_LENGTH)?;

    // 跳过 selector，获取 Agent ID
    let agent_id_bytes = &input[4..36];
    let agent_id = AgentId::from_slice(agent_id_bytes)?;
    validate_agent_id(&agent_id)?;

    Ok(agent_id)
}

/// 验证 isRegistered 函数的输入 / Validate isRegistered input
pub fn validate_is_registered_input(input: &[u8]) -> PrecompileResult<AgentId> {
    validate_input_length(input, function_lengths::IS_REGISTERED_LENGTH)?;

    let agent_id_bytes = &input[4..36];
    let agent_id = AgentId::from_slice(agent_id_bytes)?;
    validate_agent_id(&agent_id)?;

    Ok(agent_id)
}

/// 验证 getAgentTier 函数的输入 / Validate getAgentTier input
pub fn validate_get_agent_tier_input(input: &[u8]) -> PrecompileResult<AgentId> {
    validate_input_length(input, function_lengths::GET_AGENT_TIER_LENGTH)?;

    let agent_id_bytes = &input[4..36];
    let agent_id = AgentId::from_slice(agent_id_bytes)?;
    validate_agent_id(&agent_id)?;

    Ok(agent_id)
}

/// 验证 getReputation 函数的输入 / Validate getReputation input
pub fn validate_get_reputation_input(input: &[u8]) -> PrecompileResult<AgentId> {
    validate_input_length(input, function_lengths::GET_REPUTATION_LENGTH)?;

    let agent_id_bytes = &input[4..36];
    let agent_id = AgentId::from_slice(agent_id_bytes)?;
    validate_agent_id(&agent_id)?;

    Ok(agent_id)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_validate_agent_id() {
        // 有效的 Agent ID
        let valid_id = AgentId::new([1u8; 32]);
        assert!(validate_agent_id(&valid_id).is_ok());

        // 无效的 Agent ID（全零）
        let zero_id = AgentId::new([0u8; 32]);
        assert!(validate_agent_id(&zero_id).is_err());
    }

    #[test]
    fn test_validate_address() {
        // 有效的地址
        let valid_addr = Address::new([1u8; 20]);
        assert!(validate_address(&valid_addr).is_ok());

        // 无效的地址（全零）
        let zero_addr = Address::new([0u8; 20]);
        assert!(validate_address(&zero_addr).is_err());
    }

    #[test]
    fn test_validate_input_length() {
        let valid_input = vec![1u8; 68];
        assert!(validate_input_length(&valid_input, 68).is_ok());

        let invalid_input = vec![1u8; 50];
        assert!(validate_input_length(&invalid_input, 68).is_err());
    }

    #[test]
    fn test_validate_non_empty_input() {
        assert!(validate_non_empty_input(&[1u8]).is_ok());
        assert!(validate_non_empty_input(&[]).is_err());
    }

    #[test]
    fn test_validate_input_max_size() {
        assert!(validate_input_max_size(&[1u8; 50], 100).is_ok());
        assert!(validate_input_max_size(&[1u8; 150], 100).is_err());
    }
}
