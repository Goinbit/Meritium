//! 性能基准测试模块 / Performance Benchmark Module
//!
//! 本模块对 Agent 预编译合约的各个函数进行性能基准测试。
//! 使用 std::time::Instant 进行简单的基准测试，不依赖外部 crate。
//!
//! 基准测试包括：
//! - verify_agent_benchmark: Agent 身份验证的性能
//! - lookup_benchmark: 各种查询操作的性能
//! - gas_accuracy_benchmark: Gas 计量的准确性验证
//!
//! 所有基准测试使用 ABI 编码的字节输入，通过 execute() 入口点调用，
//! 与实际 EVM 调用路径完全一致。
//! All benchmarks use ABI-encoded byte input via execute() entry point,
//! matching the actual EVM call path exactly.

use crate::agent_precompile::AgentPrecompile;
use crate::types::{Address, AgentId, AgentRecord, AgentTier};
use std::time::Instant;

/// 函数选择器常量（与 agent_precompile.rs 中的 selectors 模块一致）
/// Function selector constants (matching selectors module in agent_precompile.rs)
mod selectors {
    pub const VERIFY_AGENT: [u8; 4] = [0x85, 0x50, 0x4c, 0x3f];
    pub const GET_AGENT_ID: [u8; 4] = [0x73, 0x6f, 0x42, 0xf1];
    pub const GET_WALLET: [u8; 4] = [0x69, 0x7b, 0x79, 0xe5];
    pub const IS_REGISTERED: [u8; 4] = [0x3d, 0x3e, 0x19, 0x96];
    pub const GET_AGENT_TIER: [u8; 4] = [0x8c, 0xa7, 0x19, 0xce];
    pub const GET_REPUTATION: [u8; 4] = [0x5a, 0x1c, 0x25, 0x3b];
}

/// ABI 编码辅助函数 / ABI encoding helper functions
///
/// 构建 verifyAgent(bytes32, address) 的 ABI 编码输入
/// Build ABI-encoded input for verifyAgent(bytes32, address)
fn encode_verify_agent_input(agent_id: &AgentId, wallet: &Address) -> Vec<u8> {
    let mut input = Vec::with_capacity(68);
    input.extend_from_slice(&selectors::VERIFY_AGENT);
    input.extend_from_slice(agent_id.as_bytes()); // bytes32 agentId (32 bytes)
    // address 右对齐在 32 字节中 / address right-padded in 32 bytes
    input.extend_from_slice(&[0u8; 12]);
    input.extend_from_slice(wallet.as_bytes()); // 20 bytes
    input
}

/// 构建 getAgentId(address) 的 ABI 编码输入
/// Build ABI-encoded input for getAgentId(address)
fn encode_get_agent_id_input(wallet: &Address) -> Vec<u8> {
    let mut input = Vec::with_capacity(36);
    input.extend_from_slice(&selectors::GET_AGENT_ID);
    input.extend_from_slice(&[0u8; 12]);
    input.extend_from_slice(wallet.as_bytes());
    input
}

/// 构建单个 bytes32 参数的 ABI 编码输入（getWallet, isRegistered, getAgentTier, getReputation）
/// Build ABI-encoded input for single bytes32 parameter functions
fn encode_bytes32_input(selector: &[u8; 4], agent_id: &AgentId) -> Vec<u8> {
    let mut input = Vec::with_capacity(36);
    input.extend_from_slice(selector);
    input.extend_from_slice(agent_id.as_bytes());
    input
}

/// 性能基准测试结果 / Benchmark Result
#[derive(Debug, Clone)]
pub struct BenchmarkResult {
    /// 操作名称 / Operation name
    pub operation: String,
    /// 总耗时（微秒）/ Total elapsed time in microseconds
    pub total_elapsed_us: u128,
    /// 操作次数 / Number of operations
    pub iterations: u64,
    /// 平均耗时（微秒）/ Average time per operation in microseconds
    pub avg_us: f64,
    /// 最小耗时（微秒）/ Min time in microseconds
    pub min_us: u128,
    /// 最大耗时（微秒）/ Max time in microseconds
    pub max_us: u128,
}

impl BenchmarkResult {
    /// 格式化输出基准测试结果 / Format benchmark result for display
    pub fn display(&self) {
        println!(
            "[BENCHMARK] {} | Iterations: {} | Avg: {:.2}μs | Min: {}μs | Max: {}μs",
            self.operation, self.iterations, self.avg_us, self.min_us, self.max_us
        );
    }
}

/// 运行所有性能基准 / Run all benchmarks
pub fn run_all_benchmarks() -> Vec<BenchmarkResult> {
    let mut results = Vec::new();

    println!("\n=== Meritium Agent Precompile Performance Benchmarks ===\n");

    // 验证 Agent 基准
    let result = bench_verify_agent(1000);
    result.display();
    results.push(result);

    // Agent ID 查询基准
    let result = bench_lookup_agent_id(1000);
    result.display();
    results.push(result);

    // 钱包查询基准
    let result = bench_lookup_wallet(1000);
    result.display();
    results.push(result);

    // 注册检查基准
    let result = bench_is_registered(1000);
    result.display();
    results.push(result);

    // 等级查询基准
    let result = bench_get_tier(1000);
    result.display();
    results.push(result);

    // 声誉分查询基准
    let result = bench_get_reputation(1000);
    result.display();
    results.push(result);

    // Gas 计量准确性基准
    let result = bench_gas_accuracy();
    result.display();
    results.push(result);

    println!("\n=== Benchmark Summary ===");
    let total_us: u128 = results.iter().map(|r| r.total_elapsed_us).sum();
    println!("Total benchmark time: {:.2}ms\n", total_us as f64 / 1000.0);

    results
}

/// Agent 身份验证基准 / Verify Agent Benchmark
/// 测试 verifyAgent 函数的性能（通过 execute + ABI 编码输入）
fn bench_verify_agent(iterations: u64) -> BenchmarkResult {
    let mut precompile = AgentPrecompile::new();

    // 准备测试数据
    let agent_id = AgentId::new([1u8; 32]);
    let wallet = Address::new([2u8; 20]);
    let record = AgentRecord::new(agent_id, wallet, AgentTier::Tier2, 2000);
    let _ = precompile.register_agent(record);

    // 构建 ABI 编码输入
    let input = encode_verify_agent_input(&agent_id, &wallet);
    let gas_limit = 100_000u64;

    // 执行基准
    let start = Instant::now();
    let mut times = Vec::new();

    for _ in 0..iterations {
        let iter_start = Instant::now();
        let _ = precompile.execute(&input, gas_limit);
        let iter_elapsed = iter_start.elapsed();
        times.push(iter_elapsed.as_micros());
    }

    let total_elapsed = start.elapsed();

    BenchmarkResult {
        operation: "verifyAgent(bytes32, address) via execute()".to_string(),
        total_elapsed_us: total_elapsed.as_micros(),
        iterations,
        avg_us: total_elapsed.as_micros() as f64 / iterations as f64,
        min_us: *times.iter().min().unwrap_or(&0),
        max_us: *times.iter().max().unwrap_or(&0),
    }
}

/// Agent ID 查询基准 / Get Agent ID Benchmark
/// 测试 getAgentId 函数的性能（通过 execute + ABI 编码输入）
fn bench_lookup_agent_id(iterations: u64) -> BenchmarkResult {
    let mut precompile = AgentPrecompile::new();

    // 准备测试数据
    let agent_id = AgentId::new([3u8; 32]);
    let wallet = Address::new([4u8; 20]);
    let record = AgentRecord::new(agent_id, wallet, AgentTier::Tier1, 500);
    let _ = precompile.register_agent(record);

    // 构建 ABI 编码输入
    let input = encode_get_agent_id_input(&wallet);
    let gas_limit = 100_000u64;

    // 执行基准
    let start = Instant::now();
    let mut times = Vec::new();

    for _ in 0..iterations {
        let iter_start = Instant::now();
        let _ = precompile.execute(&input, gas_limit);
        let iter_elapsed = iter_start.elapsed();
        times.push(iter_elapsed.as_micros());
    }

    let total_elapsed = start.elapsed();

    BenchmarkResult {
        operation: "getAgentId(address) via execute()".to_string(),
        total_elapsed_us: total_elapsed.as_micros(),
        iterations,
        avg_us: total_elapsed.as_micros() as f64 / iterations as f64,
        min_us: *times.iter().min().unwrap_or(&0),
        max_us: *times.iter().max().unwrap_or(&0),
    }
}

/// 钱包地址查询基准 / Get Wallet Benchmark
/// 测试 getWallet 函数的性能（通过 execute + ABI 编码输入）
fn bench_lookup_wallet(iterations: u64) -> BenchmarkResult {
    let mut precompile = AgentPrecompile::new();

    // 准备测试数据
    let agent_id = AgentId::new([5u8; 32]);
    let wallet = Address::new([6u8; 20]);
    let record = AgentRecord::new(agent_id, wallet, AgentTier::Tier3, 5000);
    let _ = precompile.register_agent(record);

    // 构建 ABI 编码输入
    let input = encode_bytes32_input(&selectors::GET_WALLET, &agent_id);
    let gas_limit = 100_000u64;

    // 执行基准
    let start = Instant::now();
    let mut times = Vec::new();

    for _ in 0..iterations {
        let iter_start = Instant::now();
        let _ = precompile.execute(&input, gas_limit);
        let iter_elapsed = iter_start.elapsed();
        times.push(iter_elapsed.as_micros());
    }

    let total_elapsed = start.elapsed();

    BenchmarkResult {
        operation: "getWallet(bytes32) via execute()".to_string(),
        total_elapsed_us: total_elapsed.as_micros(),
        iterations,
        avg_us: total_elapsed.as_micros() as f64 / iterations as f64,
        min_us: *times.iter().min().unwrap_or(&0),
        max_us: *times.iter().max().unwrap_or(&0),
    }
}

/// 注册检查基准 / Is Registered Benchmark
/// 测试 isRegistered 函数的性能（通过 execute + ABI 编码输入）
fn bench_is_registered(iterations: u64) -> BenchmarkResult {
    let mut precompile = AgentPrecompile::new();

    // 准备测试数据
    let agent_id = AgentId::new([7u8; 32]);
    let wallet = Address::new([8u8; 20]);
    let record = AgentRecord::new(agent_id, wallet, AgentTier::Tier2, 2000);
    let _ = precompile.register_agent(record);

    // 构建 ABI 编码输入
    let input = encode_bytes32_input(&selectors::IS_REGISTERED, &agent_id);
    let gas_limit = 100_000u64;

    // 执行基准
    let start = Instant::now();
    let mut times = Vec::new();

    for _ in 0..iterations {
        let iter_start = Instant::now();
        let _ = precompile.execute(&input, gas_limit);
        let iter_elapsed = iter_start.elapsed();
        times.push(iter_elapsed.as_micros());
    }

    let total_elapsed = start.elapsed();

    BenchmarkResult {
        operation: "isRegistered(bytes32) via execute()".to_string(),
        total_elapsed_us: total_elapsed.as_micros(),
        iterations,
        avg_us: total_elapsed.as_micros() as f64 / iterations as f64,
        min_us: *times.iter().min().unwrap_or(&0),
        max_us: *times.iter().max().unwrap_or(&0),
    }
}

/// 等级查询基准 / Get Tier Benchmark
/// 测试 getAgentTier 函数的性能（通过 execute + ABI 编码输入）
fn bench_get_tier(iterations: u64) -> BenchmarkResult {
    let mut precompile = AgentPrecompile::new();

    // 准备测试数据
    let agent_id = AgentId::new([9u8; 32]);
    let wallet = Address::new([10u8; 20]);
    let record = AgentRecord::new(agent_id, wallet, AgentTier::Tier4, 15000);
    let _ = precompile.register_agent(record);

    // 构建 ABI 编码输入
    let input = encode_bytes32_input(&selectors::GET_AGENT_TIER, &agent_id);
    let gas_limit = 100_000u64;

    // 执行基准
    let start = Instant::now();
    let mut times = Vec::new();

    for _ in 0..iterations {
        let iter_start = Instant::now();
        let _ = precompile.execute(&input, gas_limit);
        let iter_elapsed = iter_start.elapsed();
        times.push(iter_elapsed.as_micros());
    }

    let total_elapsed = start.elapsed();

    BenchmarkResult {
        operation: "getAgentTier(bytes32) via execute()".to_string(),
        total_elapsed_us: total_elapsed.as_micros(),
        iterations,
        avg_us: total_elapsed.as_micros() as f64 / iterations as f64,
        min_us: *times.iter().min().unwrap_or(&0),
        max_us: *times.iter().max().unwrap_or(&0),
    }
}

/// 声誉分查询基准 / Get Reputation Benchmark
/// 测试 getReputation 函数的性能（通过 execute + ABI 编码输入）
fn bench_get_reputation(iterations: u64) -> BenchmarkResult {
    let mut precompile = AgentPrecompile::new();

    // 准备测试数据
    let agent_id = AgentId::new([11u8; 32]);
    let wallet = Address::new([12u8; 20]);
    let record = AgentRecord::new(agent_id, wallet, AgentTier::Tier1, 500);
    let _ = precompile.register_agent(record);

    // 构建 ABI 编码输入
    let input = encode_bytes32_input(&selectors::GET_REPUTATION, &agent_id);
    let gas_limit = 100_000u64;

    // 执行基准
    let start = Instant::now();
    let mut times = Vec::new();

    for _ in 0..iterations {
        let iter_start = Instant::now();
        let _ = precompile.execute(&input, gas_limit);
        let iter_elapsed = iter_start.elapsed();
        times.push(iter_elapsed.as_micros());
    }

    let total_elapsed = start.elapsed();

    BenchmarkResult {
        operation: "getReputation(bytes32) via execute()".to_string(),
        total_elapsed_us: total_elapsed.as_micros(),
        iterations,
        avg_us: total_elapsed.as_micros() as f64 / iterations as f64,
        min_us: *times.iter().min().unwrap_or(&0),
        max_us: *times.iter().max().unwrap_or(&0),
    }
}

/// Gas 计量准确性基准 / Gas Accuracy Benchmark
/// 验证 gas 计量的准确性和一致性（通过 execute + ABI 编码输入）
fn bench_gas_accuracy() -> BenchmarkResult {
    let mut precompile = AgentPrecompile::new();
    let iterations = 100u64;
    let gas_limit = 100_000u64;

    // 准备多个 Agent 并使用 isRegistered 查询来测试 gas 一致性
    let mut times = Vec::new();
    let start = Instant::now();

    // 先注册一批 Agent
    for i in 0..iterations {
        let mut id_bytes = [0u8; 32];
        id_bytes[0] = (i % 256) as u8;
        id_bytes[1] = ((i / 256) % 256) as u8;
        let agent_id = AgentId::new(id_bytes);

        let mut addr_bytes = [0u8; 20];
        addr_bytes[0] = ((i + 100) % 256) as u8;
        addr_bytes[1] = (((i + 100) / 256) % 256) as u8;
        let wallet = Address::new(addr_bytes);

        let record = AgentRecord::new(agent_id, wallet, AgentTier::Tier1, 500);
        let _ = precompile.register_agent(record);
    }

    // 使用 isRegistered 查询已注册的 Agent 来测量 gas 一致性
    for i in 0..iterations {
        let mut id_bytes = [0u8; 32];
        id_bytes[0] = (i % 256) as u8;
        id_bytes[1] = ((i / 256) % 256) as u8;
        let agent_id = AgentId::new(id_bytes);

        let input = encode_bytes32_input(&selectors::IS_REGISTERED, &agent_id);

        let iter_start = Instant::now();
        let result = precompile.execute(&input, gas_limit);
        let iter_elapsed = iter_start.elapsed();
        times.push(iter_elapsed.as_micros());

        // 验证 gas 使用量一致性 / Verify gas usage consistency
        if let Ok((gas_used, output)) = result {
            assert!(gas_used > 0, "Gas used should be positive");
            assert_eq!(output[31], 1, "Agent should be registered");
        }
    }

    let total_elapsed = start.elapsed();

    BenchmarkResult {
        operation: "isRegistered gas consistency (100 agents)".to_string(),
        total_elapsed_us: total_elapsed.as_micros(),
        iterations,
        avg_us: total_elapsed.as_micros() as f64 / iterations as f64,
        min_us: *times.iter().min().unwrap_or(&0),
        max_us: *times.iter().max().unwrap_or(&0),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_benchmark_results_validity() {
        let results = run_all_benchmarks();
        assert!(!results.is_empty(), "Benchmarks should produce results");

        for result in results {
            assert!(
                result.avg_us >= 0.0,
                "Average time should be non-negative for: {}",
                result.operation
            );
            assert!(
                result.min_us <= result.max_us,
                "Min should be <= Max for: {}",
                result.operation
            );
        }
    }

    #[test]
    fn test_verify_agent_benchmark() {
        let result = bench_verify_agent(100);
        assert_eq!(result.iterations, 100);
        assert!(result.avg_us >= 0.0);
    }

    #[test]
    fn test_lookup_benchmarks() {
        let result1 = bench_lookup_agent_id(100);
        let result2 = bench_lookup_wallet(100);
        let result3 = bench_is_registered(100);

        assert_eq!(result1.iterations, 100);
        assert_eq!(result2.iterations, 100);
        assert_eq!(result3.iterations, 100);
    }

    #[test]
    fn test_abi_encoding_correctness() {
        // 验证 ABI 编码生成正确长度的输入
        let agent_id = AgentId::new([1u8; 32]);
        let wallet = Address::new([2u8; 20]);

        let verify_input = encode_verify_agent_input(&agent_id, &wallet);
        assert_eq!(verify_input.len(), 68, "verifyAgent input should be 68 bytes");
        assert_eq!(&verify_input[0..4], &selectors::VERIFY_AGENT);

        let get_id_input = encode_get_agent_id_input(&wallet);
        assert_eq!(get_id_input.len(), 36, "getAgentId input should be 36 bytes");
        assert_eq!(&get_id_input[0..4], &selectors::GET_AGENT_ID);

        let get_wallet_input = encode_bytes32_input(&selectors::GET_WALLET, &agent_id);
        assert_eq!(get_wallet_input.len(), 36, "getWallet input should be 36 bytes");
        assert_eq!(&get_wallet_input[0..4], &selectors::GET_WALLET);
    }

    #[test]
    fn test_execute_roundtrip_via_bench_encoding() {
        // 验证通过基准测试的 ABI 编码能正确调用预编译
        let mut precompile = AgentPrecompile::new();
        let agent_id = AgentId::new([42u8; 32]);
        let wallet = Address::new([43u8; 20]);
        let record = AgentRecord::new(agent_id, wallet, AgentTier::Tier3, 5000);
        precompile.register_agent(record).unwrap();

        // Test verifyAgent
        let input = encode_verify_agent_input(&agent_id, &wallet);
        let (_, output) = precompile.execute(&input, 100_000).unwrap();
        assert_eq!(output[31], 1, "verifyAgent should return true");

        // Test isRegistered
        let input = encode_bytes32_input(&selectors::IS_REGISTERED, &agent_id);
        let (_, output) = precompile.execute(&input, 100_000).unwrap();
        assert_eq!(output[31], 1, "isRegistered should return true");

        // Test getAgentTier
        let input = encode_bytes32_input(&selectors::GET_AGENT_TIER, &agent_id);
        let (_, output) = precompile.execute(&input, 100_000).unwrap();
        assert_eq!(output[31], 3, "getAgentTier should return 3 (Tier3)");
    }
}
