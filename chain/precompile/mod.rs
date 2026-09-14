//! Agent Precompile `0x0101` 模块 / Agent Precompile `0x0101` Module
//!
//! 本模块实现 Meritium 区块链的 Agent 预编译合约 (EVM Precompile at address `0x0000...0101`)。
//!
//! 预编译合约是在客户端代码中直接实现的高效合约，用于：
//! - Agent 身份验证与绑定关系查询
//! - Agent 质押等级与声誉分查询
//! - 低级别但频繁的 Agent 操作的高效执行
//!
//! # 模块结构
//!
//! - `types`: 核心类型定义（AgentId, Address, AgentTier, AgentRecord 等）
//! - `gas`: Gas 计量常量与函数
//! - `abi`: Solidity ABI 编解码工具
//! - `agent_precompile`: 预编译合约核心实现
//!
//! # 示例
//!
//! ```ignore
//! use meritium_precompile::{AgentPrecompile, types::*};
//!
//! let mut precompile = AgentPrecompile::new();
//! let agent_id = AgentId::new([1u8; 32]);
//! let wallet = Address::new([2u8; 20]);
//! let record = AgentRecord::new(agent_id, wallet, AgentTier::Tier2, 1000);
//!
//! precompile.register_agent(record)?;
//!
//! // 执行预编译调用
//! let input = vec![/* 选择器 + 参数 */];
//! let (gas_used, output) = precompile.execute(&input, 100000)?;
//! ```

pub mod agent_precompile;
pub mod abi;
pub mod gas;
pub mod types;
pub mod bench;
pub mod optimized_storage;
pub mod validation;

// 导出主要的公共 API
pub use agent_precompile::AgentPrecompile;
pub use types::{
    Address, AgentId, AgentOperation, AgentRecord, AgentTier, PrecompileError, PrecompileResult,
};
pub use bench::{BenchmarkResult, run_all_benchmarks};
pub use optimized_storage::{
    AgentStore, CachedAgentStore, InMemoryAgentStore, StorageStats,
};
pub use validation::{
    validate_agent_id, validate_address, validate_address_checksum,
    validate_input_length, validate_non_empty_input, validate_input_max_size,
    InputValidationError, function_lengths,
};

/// 预编译合约部署地址常量（Meritium 实际部署地址）
pub const AGENT_PRECOMPILE_ADDRESS: u64 = 0x0101;

/// 旧版遗留地址（不再使用，仅用于历史兼容说明）
#[deprecated(
    since = "0.1.0",
    note = "Legacy 0x10 address is deprecated; use AGENT_PRECOMPILE_ADDRESS (0x0101)"
)]
pub const LEGACY_AGENT_PRECOMPILE_ADDRESS: u64 = 0x0010;
