//! Gas 计量模块 / Gas Metering Module
//!
//! 本模块定义 Agent 预编译合约涉及的所有 Gas 成本常量，
//! 并提供计算操作 Gas 消耗的函数。
//!
//! Gas 成本参考：
//! - EVM 基础操作：3 ~ 15000 gas
//! - 冷 SLOAD（EIP-2929 状态读取）：2100/槽
//! - Keccak256：30 + 6 per word

use crate::types::{AgentOperation, PrecompileError, PrecompileResult};

/// Agent 身份验证操作的 Gas 成本
///
/// 需要验证 agentId 和 wallet 是否绑定，直读 `AgentRegistry` 合约存储：
/// 至多两次冷 `SLOAD`（`_walletToAgent[wallet]` + 注册记录槽）。
/// 成本包括：
/// - 2 × 冷 SLOAD（EIP-2929：2100/次）：4200 gas
/// - 500 gas 计算/解码余量
/// 总计：4700 gas（与 C++ `precompiles_agent.hpp` 的 `AGENT_VERIFY_GAS` 同步）
pub const AGENT_VERIFY_GAS: u64 = 4700;

/// Agent ID 查询操作的 Gas 成本
///
/// 根据钱包地址查询对应的 agentId，至多两次冷 `SLOAD`（`_walletToAgent`
/// + 注册记录槽）。
/// 成本包括：
/// - 2 × 冷 SLOAD：4200 gas
/// - 500 gas 计算/解码余量
pub const AGENT_LOOKUP_GAS: u64 = 4700;

/// Agent 质押等级查询的 Gas 成本
///
/// 根据 agentId 查询该 Agent 的质押等级，需要两次冷 `SLOAD`（注册记录槽
/// + `wallet|tier` 槽）。
/// 成本包括：
/// - 2 × 冷 SLOAD：4200 gas
/// - 500 gas 计算/解码余量
pub const AGENT_TIER_GAS: u64 = 4700;

/// Agent 声誉分查询的 Gas 成本
///
/// 根据 agentId 查询声誉分，需要两次冷 `SLOAD`（注册记录槽 + 声誉槽）。
/// 成本包括：
/// - 2 × 冷 SLOAD：4200 gas
/// - 500 gas 计算/解码余量
pub const AGENT_REPUTATION_GAS: u64 = 4700;

/// 检查 Agent 是否已注册的 Gas 成本
///
/// 只读取注册记录槽（一次冷 `SLOAD`）。
/// 成本包括：
/// - 1 × 冷 SLOAD：2100 gas
/// - 500 gas 计算/解码余量
pub const AGENT_IS_REGISTERED_GAS: u64 = 2600;

/// 字节码长度处理的 Gas 成本基数
///
/// 用于处理可变长度输入的额外成本计算
pub const BASE_INPUT_GAS: u64 = 0;

/// 每字（32字节）的数据处理成本
///
/// 用于计算处理大量数据时的额外 gas 消耗
pub const GAS_PER_WORD: u64 = 6;

/// 新增操作码 AGENT_COMPUTE_GAS 的基础成本
///
/// 用于 Agent 执行计算密集型任务时的成本计量。
/// 可用于链上 PoAW 评分计算中的计算量衡量。
pub const AGENT_COMPUTE_GAS: u64 = 15;

/// 新增操作码 AGENT_MEMORY_GAS 的基础成本
///
/// 用于 Agent 任务执行过程中的内存使用计量。
/// 基于内存扩展模型，每个新字的成本为：
/// newSize.squared / 512 - oldSize.squared / 512 + newSize - oldSize
pub const AGENT_MEMORY_GAS: u64 = 3;

/// 计算给定操作的 Gas 成本
///
/// # 参数
/// - `operation`: 操作类型
///
/// # 返回值
/// 该操作需要消耗的 gas 数量
///
/// # 示例
/// ```ignore
/// let gas_cost = calculate_gas(AgentOperation::Verify);
/// assert_eq!(gas_cost, 4700);
/// ```
pub fn calculate_gas(operation: AgentOperation) -> u64 {
    match operation {
        AgentOperation::Verify => AGENT_VERIFY_GAS,
        AgentOperation::LookupById => AGENT_LOOKUP_GAS,
        AgentOperation::LookupWallet => AGENT_LOOKUP_GAS,
        AgentOperation::IsRegistered => AGENT_IS_REGISTERED_GAS,
        AgentOperation::GetTier => AGENT_TIER_GAS,
        AgentOperation::GetReputation => AGENT_REPUTATION_GAS,
    }
}

/// 检查 gas 是否足够
///
/// # 参数
/// - `available_gas`: 当前可用的 gas
/// - `required_gas`: 操作所需的 gas
///
/// # 返回值
/// 如果 gas 足够返回 Ok(()), 否则返回 OutOfGas 错误
pub fn check_gas(available_gas: u64, required_gas: u64) -> PrecompileResult<()> {
    if available_gas < required_gas {
        Err(PrecompileError::OutOfGas)
    } else {
        Ok(())
    }
}

/// 计算处理输入数据的额外 Gas 成本
///
/// EVM 通常对处理不同长度的输入有额外的 gas 消耗。
/// 这个函数提供一个标准的计算方式。
///
/// # 参数
/// - `input_len`: 输入数据的字节长度
///
/// # 返回值
/// 额外的 gas 成本
pub fn calculate_input_gas(input_len: usize) -> u64 {
    let words = (input_len + 31) / 32;
    BASE_INPUT_GAS.saturating_add((words as u64).saturating_mul(GAS_PER_WORD))
}

/// 计算处理输出数据的额外 Gas 成本
///
/// # 参数
/// - `output_len`: 输出数据的字节长度
///
/// # 返回值
/// 额外的 gas 成本
pub fn calculate_output_gas(output_len: usize) -> u64 {
    let words = (output_len + 31) / 32;
    BASE_INPUT_GAS.saturating_add((words as u64).saturating_mul(GAS_PER_WORD))
}

/// 计算 Keccak256 哈希的 Gas 成本
///
/// # 参数
/// - `data_len`: 要哈希的数据长度
///
/// # 返回值
/// Keccak256 操作所需的 gas 成本
///
/// 成本计算公式：30 + 6 * words，其中 words = (data_len + 31) / 32
pub fn calculate_keccak256_gas(data_len: usize) -> u64 {
    let words = (data_len + 31) / 32;
    30u64.saturating_add((words as u64).saturating_mul(6))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_calculate_gas_verify() {
        assert_eq!(calculate_gas(AgentOperation::Verify), AGENT_VERIFY_GAS);
        assert_eq!(calculate_gas(AgentOperation::Verify), 4700);
    }

    #[test]
    fn test_calculate_gas_lookup() {
        assert_eq!(calculate_gas(AgentOperation::LookupById), AGENT_LOOKUP_GAS);
        assert_eq!(
            calculate_gas(AgentOperation::LookupWallet),
            AGENT_LOOKUP_GAS
        );
        assert_eq!(calculate_gas(AgentOperation::LookupById), 4700);
    }

    #[test]
    fn test_calculate_gas_tier() {
        assert_eq!(calculate_gas(AgentOperation::GetTier), AGENT_TIER_GAS);
        assert_eq!(calculate_gas(AgentOperation::GetTier), 4700);
    }

    #[test]
    fn test_calculate_gas_reputation() {
        assert_eq!(
            calculate_gas(AgentOperation::GetReputation),
            AGENT_REPUTATION_GAS
        );
        assert_eq!(calculate_gas(AgentOperation::GetReputation), 4700);
    }

    #[test]
    fn test_calculate_gas_is_registered() {
        assert_eq!(
            calculate_gas(AgentOperation::IsRegistered),
            AGENT_IS_REGISTERED_GAS
        );
        assert_eq!(calculate_gas(AgentOperation::IsRegistered), 2600);
    }

    #[test]
    fn test_check_gas_sufficient() {
        assert!(check_gas(10000, 5000).is_ok());
        assert!(check_gas(5000, 5000).is_ok());
    }

    #[test]
    fn test_check_gas_insufficient() {
        let result = check_gas(4999, 5000);
        assert!(matches!(result, Err(PrecompileError::OutOfGas)));
    }

    #[test]
    fn test_calculate_input_gas() {
        // 32 字节（1 字）
        assert_eq!(calculate_input_gas(32), 6);
        // 33 字节（2 字）
        assert_eq!(calculate_input_gas(33), 12);
        // 64 字节（2 字）
        assert_eq!(calculate_input_gas(64), 12);
        // 65 字节（3 字）
        assert_eq!(calculate_input_gas(65), 18);
        // 0 字节
        assert_eq!(calculate_input_gas(0), 0);
    }

    #[test]
    fn test_calculate_output_gas() {
        assert_eq!(calculate_output_gas(32), 6);
        assert_eq!(calculate_output_gas(33), 12);
    }

    #[test]
    fn test_calculate_keccak256_gas() {
        // 0 字节：30 gas
        assert_eq!(calculate_keccak256_gas(0), 30);
        // 32 字节（1 字）：30 + 6 = 36 gas
        assert_eq!(calculate_keccak256_gas(32), 36);
        // 64 字节（2 字）：30 + 12 = 42 gas
        assert_eq!(calculate_keccak256_gas(64), 42);
        // 33 字节（2 字）：30 + 12 = 42 gas
        assert_eq!(calculate_keccak256_gas(33), 42);
    }

    #[test]
    fn test_gas_constants() {
        assert_eq!(AGENT_VERIFY_GAS, 4700);
        assert_eq!(AGENT_LOOKUP_GAS, 4700);
        assert_eq!(AGENT_TIER_GAS, 4700);
        assert_eq!(AGENT_REPUTATION_GAS, 4700);
        assert_eq!(AGENT_IS_REGISTERED_GAS, 2600);
        assert_eq!(AGENT_COMPUTE_GAS, 15);
        assert_eq!(AGENT_MEMORY_GAS, 3);
    }

    #[test]
    fn test_gas_per_word() {
        assert_eq!(GAS_PER_WORD, 6);
    }
}
