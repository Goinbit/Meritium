//! ABI 编解码模块 / ABI Encoding/Decoding Module
//!
//! 本模块提供标准 Solidity ABI 编解码功能，用于与 EVM 交互。
//! 支持的类型：
//! - address（20 字节）
//! - bytes32（32 字节）
//! - uint256（32 字节）
//! - bool（32 字节，值为 0 或 1）
//!
//! 所有值在 ABI 中都填充至 32 字节边界。

use crate::types::{Address, AgentId, PrecompileError, PrecompileResult};

/// 函数选择器长度（4 字节）
pub const SELECTOR_LENGTH: usize = 4;

/// ABI 编码的标准字长度（32 字节）
pub const WORD_LENGTH: usize = 32;

/// 编码地址为 32 字节的 ABI 格式
///
/// 地址（20 字节）左侧填充 12 个零字节。
///
/// # 参数
/// - `addr`: 要编码的地址
///
/// # 返回值
/// 编码后的 32 字节向量
///
/// # 示例
/// ```ignore
/// let addr = Address::new([1u8; 20]);
/// let encoded = encode_address(&addr);
/// assert_eq!(encoded.len(), 32);
/// assert_eq!(encoded[0..12], [0u8; 12]); // 左侧填充
/// ```
pub fn encode_address(addr: &Address) -> Vec<u8> {
    let mut result = vec![0u8; WORD_LENGTH];
    result[12..].copy_from_slice(addr.as_bytes());
    result
}

/// 解码地址从 32 字节的 ABI 格式
///
/// 只取后 20 字节作为地址，忽略前 12 字节的填充。
///
/// # 参数
/// - `data`: 编码后的数据切片
/// - `offset`: 数据在缓冲区中的偏移量（应该对齐到 32 字节）
///
/// # 返回值
/// 解码后的地址，或错误
pub fn decode_address(data: &[u8], offset: usize) -> PrecompileResult<Address> {
    if offset + WORD_LENGTH > data.len() {
        return Err(PrecompileError::InvalidInputLength);
    }
    Address::from_slice(&data[offset + 12..offset + WORD_LENGTH])
}

/// 编码 bytes32（32 字节）为 ABI 格式
///
/// bytes32 直接作为 32 字节输出。
///
/// # 参数
/// - `data`: 32 字节的数据
///
/// # 返回值
/// 编码后的向量（直接返回副本）
pub fn encode_bytes32(data: &[u8; 32]) -> Vec<u8> {
    data.to_vec()
}

/// 解码 bytes32 从 ABI 格式
///
/// # 参数
/// - `data`: 编码后的数据切片
/// - `offset`: 数据在缓冲区中的偏移量
///
/// # 返回值
/// 解码后的 32 字节数组，或错误
pub fn decode_bytes32(data: &[u8], offset: usize) -> PrecompileResult<[u8; 32]> {
    if offset + WORD_LENGTH > data.len() {
        return Err(PrecompileError::InvalidInputLength);
    }
    let mut result = [0u8; 32];
    result.copy_from_slice(&data[offset..offset + WORD_LENGTH]);
    Ok(result)
}

/// 编码 uint256（256 位无符号整数）为 ABI 格式
///
/// 整数以大端序编码，左侧填充至 32 字节。
///
/// # 参数
/// - `value`: 要编码的整数
///
/// # 返回值
/// 编码后的 32 字节向量
pub fn encode_uint256(value: u64) -> Vec<u8> {
    let mut result = vec![0u8; WORD_LENGTH];
    result[24..].copy_from_slice(&value.to_be_bytes());
    result
}

/// 解码 uint256 从 ABI 格式（限制为 u64）
///
/// 仅支持解码不超过 u64 范围的整数。
/// 如果数据的前 24 字节不全为 0，则返回错误。
///
/// # 参数
/// - `data`: 编码后的数据切片
/// - `offset`: 数据在缓冲区中的偏移量
///
/// # 返回值
/// 解码后的 u64，或错误
pub fn decode_uint256(data: &[u8], offset: usize) -> PrecompileResult<u64> {
    if offset + WORD_LENGTH > data.len() {
        return Err(PrecompileError::InvalidInputLength);
    }

    let word = &data[offset..offset + WORD_LENGTH];

    // 检查前 24 字节是否全为 0
    for i in 0..24 {
        if word[i] != 0 {
            return Err(PrecompileError::EncodingError);
        }
    }

    // 后 8 字节作为 u64（大端序）
    let mut bytes = [0u8; 8];
    bytes.copy_from_slice(&word[24..]);
    Ok(u64::from_be_bytes(bytes))
}

/// 编码 bool 为 ABI 格式
///
/// Bool 值编码为 32 字节，值为 1（true）或 0（false）。
///
/// # 参数
/// - `value`: 要编码的布尔值
///
/// # 返回值
/// 编码后的 32 字节向量
pub fn encode_bool(value: bool) -> Vec<u8> {
    let mut result = vec![0u8; WORD_LENGTH];
    result[31] = if value { 1 } else { 0 };
    result
}

/// 解码 bool 从 ABI 格式
///
/// 任何非零值都视为 true，0 视为 false。
///
/// # 参数
/// - `data`: 编码后的数据切片
/// - `offset`: 数据在缓冲区中的偏移量
///
/// # 返回值
/// 解码后的布尔值，或错误
pub fn decode_bool(data: &[u8], offset: usize) -> PrecompileResult<bool> {
    if offset + WORD_LENGTH > data.len() {
        return Err(PrecompileError::InvalidInputLength);
    }

    // 任何非零值都是 true
    Ok(data[offset..offset + WORD_LENGTH].iter().any(|&b| b != 0))
}

/// 计算函数选择器（Keccak256 哈希的前 4 字节）
///
/// # 参数
/// - `signature`: 函数签名，例如 "verifyAgent(bytes32,address)"
///
/// # 返回值
/// 4 字节的函数选择器
///
/// # 示例
/// ```ignore
/// let selector = compute_selector("verifyAgent(bytes32,address)");
/// assert_eq!(selector.len(), 4);
/// ```
pub fn compute_selector(signature: &str) -> [u8; 4] {
    let hash = keccak256(signature.as_bytes());
    let mut result = [0u8; 4];
    result.copy_from_slice(&hash[0..4]);
    result
}

/// Keccak256 哈希函数
///
/// 使用 tiny-keccak 库实现 Keccak256 哈希。
///
/// # 参数
/// - `data`: 要哈希的数据
///
/// # 返回值
/// 32 字节的哈希值
#[cfg(feature = "keccak")]
fn keccak256(data: &[u8]) -> [u8; 32] {
    use tiny_keccak::{Hasher, Keccak};
    let mut keccak = Keccak::v256();
    keccak.update(data);
    let mut result = [0u8; 32];
    keccak.finalize(&mut result);
    result
}

/// Keccak256 哈希函数（无 keccak 特性时的 fallback）
///
/// 这是一个占位符实现，用于测试。实际部署应使用真实的 Keccak256 实现。
#[cfg(not(feature = "keccak"))]
fn keccak256(data: &[u8]) -> [u8; 32] {
    // 占位符：使用 SHA-256 替代（仅用于测试）
    use sha2::{Digest, Sha256};
    let mut hasher = Sha256::new();
    hasher.update(data);
    let result = hasher.finalize();
    let mut output = [0u8; 32];
    output.copy_from_slice(&result);
    output
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_encode_address() {
        let addr = Address::new([1u8; 20]);
        let encoded = encode_address(&addr);

        assert_eq!(encoded.len(), 32);
        assert_eq!(&encoded[0..12], &[0u8; 12]); // 左侧填充
        assert_eq!(&encoded[12..], addr.as_bytes());
    }

    #[test]
    fn test_decode_address() {
        let addr = Address::new([2u8; 20]);
        let encoded = encode_address(&addr);
        let decoded = decode_address(&encoded, 0).unwrap();

        assert_eq!(decoded, addr);
    }

    #[test]
    fn test_encode_bytes32() {
        let data = [3u8; 32];
        let encoded = encode_bytes32(&data);

        assert_eq!(encoded.len(), 32);
        assert_eq!(encoded, data.to_vec());
    }

    #[test]
    fn test_decode_bytes32() {
        let data = [4u8; 32];
        let encoded = encode_bytes32(&data);
        let decoded = decode_bytes32(&encoded, 0).unwrap();

        assert_eq!(decoded, data);
    }

    #[test]
    fn test_encode_uint256() {
        let value = 12345u64;
        let encoded = encode_uint256(value);

        assert_eq!(encoded.len(), 32);
        assert_eq!(&encoded[0..24], &[0u8; 24]); // 左侧填充

        let mut expected_bytes = [0u8; 8];
        expected_bytes.copy_from_slice(&value.to_be_bytes());
        assert_eq!(&encoded[24..], &expected_bytes);
    }

    #[test]
    fn test_decode_uint256() {
        let value = 54321u64;
        let encoded = encode_uint256(value);
        let decoded = decode_uint256(&encoded, 0).unwrap();

        assert_eq!(decoded, value);
    }

    #[test]
    fn test_decode_uint256_invalid() {
        let mut data = vec![0u8; 32];
        data[10] = 1; // 非零值在前 24 字节

        let result = decode_uint256(&data, 0);
        assert!(matches!(result, Err(PrecompileError::EncodingError)));
    }

    #[test]
    fn test_encode_bool_true() {
        let encoded = encode_bool(true);

        assert_eq!(encoded.len(), 32);
        assert_eq!(&encoded[0..31], &[0u8; 31]);
        assert_eq!(encoded[31], 1);
    }

    #[test]
    fn test_encode_bool_false() {
        let encoded = encode_bool(false);

        assert_eq!(encoded.len(), 32);
        assert_eq!(&encoded[0..31], &[0u8; 31]);
        assert_eq!(encoded[31], 0);
    }

    #[test]
    fn test_decode_bool_true() {
        let encoded = encode_bool(true);
        let decoded = decode_bool(&encoded, 0).unwrap();

        assert!(decoded);
    }

    #[test]
    fn test_decode_bool_false() {
        let encoded = encode_bool(false);
        let decoded = decode_bool(&encoded, 0).unwrap();

        assert!(!decoded);
    }

    #[test]
    fn test_compute_selector() {
        let selector = compute_selector("verifyAgent(bytes32,address)");
        assert_eq!(selector.len(), 4);

        // 选择器应该是确定的
        let selector2 = compute_selector("verifyAgent(bytes32,address)");
        assert_eq!(selector, selector2);
    }

    #[test]
    fn test_compute_selector_different() {
        let selector1 = compute_selector("verifyAgent(bytes32,address)");
        let selector2 = compute_selector("getAgentId(address)");

        // 不同的签名应该产生不同的选择器
        assert_ne!(selector1, selector2);
    }

    // Independent Keccak-256 vectors (cross-checked with ethers v6 and
    // pycryptodome). Without value assertions the selector table can be any
    // four hex bytes and still "pass".
    #[test]
    fn test_compute_selector_known_vectors() {
        assert_eq!(
            compute_selector("verifyAgent(bytes32,address)"),
            [0xd7, 0xf6, 0x40, 0x27]
        );
        assert_eq!(
            compute_selector("getAgentId(address)"),
            [0x04, 0x23, 0x24, 0xb6]
        );
        assert_eq!(
            compute_selector("getWallet(bytes32)"),
            [0x78, 0x9d, 0x39, 0x2a]
        );
        assert_eq!(
            compute_selector("isRegistered(bytes32)"),
            [0x27, 0x25, 0x8b, 0x22]
        );
        assert_eq!(
            compute_selector("getAgentTier(bytes32)"),
            [0xf3, 0x1e, 0xc6, 0xc1]
        );
        assert_eq!(
            compute_selector("getReputation(bytes32)"),
            [0xd1, 0x45, 0x19, 0xd2]
        );
    }

    // The dispatch table must be the derivation, not a hand-typed copy.
    #[test]
    fn test_module_selectors_match_derivation() {
        use crate::agent_precompile::selectors as s;
        assert_eq!(
            s::VERIFY_AGENT,
            compute_selector("verifyAgent(bytes32,address)")
        );
        assert_eq!(s::GET_AGENT_ID, compute_selector("getAgentId(address)"));
        assert_eq!(s::GET_WALLET, compute_selector("getWallet(bytes32)"));
        assert_eq!(s::IS_REGISTERED, compute_selector("isRegistered(bytes32)"));
        assert_eq!(s::GET_AGENT_TIER, compute_selector("getAgentTier(bytes32)"));
        assert_eq!(
            s::GET_REPUTATION,
            compute_selector("getReputation(bytes32)")
        );
    }

    #[test]
    fn test_multiple_values_encoding() {
        // 测试多个值的编码
        let addr = Address::new([1u8; 20]);
        let agent_id_bytes = [2u8; 32];

        let encoded_addr = encode_address(&addr);
        let encoded_id = encode_bytes32(&agent_id_bytes);

        let mut combined = Vec::new();
        combined.extend_from_slice(&encoded_addr);
        combined.extend_from_slice(&encoded_id);

        assert_eq!(combined.len(), 64);

        let decoded_addr = decode_address(&combined, 0).unwrap();
        let decoded_id = decode_bytes32(&combined, 32).unwrap();

        assert_eq!(decoded_addr, addr);
        assert_eq!(decoded_id, agent_id_bytes);
    }

    #[test]
    fn test_decode_out_of_bounds() {
        let data = vec![1u8; 32];

        let result = decode_address(&data, 16);
        assert!(matches!(result, Err(PrecompileError::InvalidInputLength)));
    }

    #[test]
    fn test_encode_decode_roundtrip_uint256() {
        let test_values = vec![0u64, 1, 255, 256, 65535, u64::MAX];

        for value in test_values {
            let encoded = encode_uint256(value);
            let decoded = decode_uint256(&encoded, 0).unwrap();
            assert_eq!(decoded, value);
        }
    }
}
