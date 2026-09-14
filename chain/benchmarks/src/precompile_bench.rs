use crate::results::{BenchmarkResults, PrecisionTimer, WarmupRunner};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256, Sha512};
use hmac::{Hmac, Mac};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PrecompileResult {
    pub function_name: String,
    pub latency_micros: BenchmarkResults,
    pub throughput_ops_per_sec: f64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PrecompileResults {
    pub precompile_address: String,
    pub functions: Vec<PrecompileResult>,
}

/// Simulates Agent Precompile 0x10 operations
/// Based on six core functions:
/// 1. validate_agent_identity
/// 2. get_agent_reputation
/// 3. record_task_execution
/// 4. verify_agent_signature
/// 5. update_agent_state
/// 6. check_task_verification
pub struct AgentPrecompileSimulator;

impl AgentPrecompileSimulator {
    /// Function 1: Agent identity validation (agent_id -> EOA mapping)
    pub fn validate_agent_identity(agent_id: u64) -> anyhow::Result<bool> {
        let timer = PrecisionTimer::start();

        // Simulate merkle proof verification
        let mut hash = [0u8; 32];
        hash[0] = (agent_id % 256) as u8;

        // Simulate trie lookup
        for i in 0..32 {
            hash[i] = hash[i].wrapping_add(1);
        }

        let _result = hash[0] > 127;

        let _elapsed = timer.elapsed_nanos();
        Ok(true)
    }

    /// Function 2: Get agent reputation score
    pub fn get_agent_reputation(agent_id: u64) -> anyhow::Result<u32> {
        let timer = PrecisionTimer::start();

        // Simulate reading from reputation oracle storage
        let mut score = ((agent_id ^ 0xDEADBEEF) % 500) as u32;
        score = score.wrapping_mul(2);

        let _elapsed = timer.elapsed_nanos();
        Ok(score)
    }

    /// Function 3: Record task execution event
    pub fn record_task_execution(task_id: u64, agent_id: u64, quality_score: u32) -> anyhow::Result<()> {
        let timer = PrecisionTimer::start();

        // Simulate writing to task log
        let mut event_hash = [0u8; 32];
        let mut hasher = Sha256::new();
        hasher.update(task_id.to_le_bytes());
        hasher.update(agent_id.to_le_bytes());
        hasher.update(quality_score.to_le_bytes());
        let result = hasher.finalize();
        event_hash.copy_from_slice(&result[..32]);

        let _elapsed = timer.elapsed_nanos();
        Ok(())
    }

    /// Function 4: Verify agent signature
    /// Performs HMAC-based signature verification matching keygen output.
    ///
    /// NOTE: This is a placeholder for testing. In production, replace with
    /// `ed25519-dalek` crate:
    ///   ed25519_dalek::VerifyingKey::from_bytes(&pubkey)
    ///       .unwrap()
    ///       .verify_strict(message, &Signature::from_bytes(signature))
    pub fn verify_agent_signature(agent_id: u64, message_hash: &[u8; 32], signature: &[u8]) -> anyhow::Result<bool> {
        let timer = PrecisionTimer::start();

        // Verify using HMAC-based signature derived from agent_id and message
        // This matches the key derivation pattern in keygen.rs

        if signature.is_empty() {
            // No signature provided - verification fails
            let _elapsed = timer.elapsed_nanos();
            return Ok(false);
        }

        // Reconstruct expected signature using HMAC-SHA512
        let base_key = format!("meritium-agent-signature-{}", agent_id).into_bytes();
        type HmacSha512 = Hmac<Sha512>;

        let mut hmac = HmacSha512::new_from_slice(&base_key)
            .expect("HMAC can take key of any size");
        hmac.update(message_hash);
        let expected_sig = hmac.finalize();
        let expected_bytes = expected_sig.into_bytes();

        // Compare: signature is valid if it matches expected HMAC output (allowing truncation)
        let valid = if signature.len() <= expected_bytes.len() {
            // Allow shorter signatures (e.g., truncated to 32 bytes)
            &expected_bytes[..signature.len()] == signature
        } else {
            // Signature longer than expected is invalid
            false
        };

        let _elapsed = timer.elapsed_nanos();
        Ok(valid)
    }

    /// Function 5: Update agent state (reputation, stake, role)
    pub fn update_agent_state(agent_id: u64, reputation_delta: i32, stake_delta: i64) -> anyhow::Result<()> {
        let timer = PrecisionTimer::start();

        // Simulate state write with validation
        let new_reputation = ((1000i64 + reputation_delta as i64).max(0)) as u32;
        let new_stake = ((10000i64 + stake_delta).max(0)) as u64;

        // Simulate writing to state trie
        let mut state_root = [0u8; 32];
        state_root[0] = (agent_id % 256) as u8;
        state_root[1] = (new_reputation % 256) as u8;
        state_root[2] = (new_stake % 256) as u8;

        let _elapsed = timer.elapsed_nanos();
        Ok(())
    }

    /// Function 6: Check task verification status
    pub fn check_task_verification(task_id: u64, agent_id: u64) -> anyhow::Result<u8> {
        let timer = PrecisionTimer::start();

        // Simulate reading verification state
        // Returns: 0=pending, 1=verified, 2=disputed, 3=rejected
        let hash = (task_id ^ agent_id) as u8;
        let status = (hash % 4) as u8;

        let _elapsed = timer.elapsed_nanos();
        Ok(status)
    }
}

pub async fn run(warmup: usize, iterations: usize) -> anyhow::Result<serde_json::Value> {
    tracing::info!("Agent Precompile 0x10 Benchmark: 6 core functions");

    let warmup_runner = WarmupRunner::new(warmup);

    // Warmup
    warmup_runner
        .run(|| async {
            AgentPrecompileSimulator::validate_agent_identity(12345)?;
            AgentPrecompileSimulator::get_agent_reputation(12345)?;
            AgentPrecompileSimulator::record_task_execution(1, 1, 85)?;
            AgentPrecompileSimulator::verify_agent_signature(1, &[0; 32], &[])?;
            AgentPrecompileSimulator::update_agent_state(1, 10, 100)?;
            AgentPrecompileSimulator::check_task_verification(1, 1)?;
            Ok(())
        })
        .await?;

    let mut functions = Vec::new();

    // Benchmark 1: validate_agent_identity
    {
        tracing::trace!("Benchmarking validate_agent_identity");
        let mut timings = Vec::with_capacity(iterations);
        for i in 0..iterations {
            let timer = PrecisionTimer::start();
            AgentPrecompileSimulator::validate_agent_identity(i as u64)?;
            timings.push(timer.elapsed_micros());
        }

        let results = BenchmarkResults::new(
            "validate_agent_identity".to_string(),
            "microseconds".to_string(),
            timings.clone(),
        );

        let throughput = (iterations as f64 * 1_000_000.0) / results.statistics.mean;
        functions.push(PrecompileResult {
            function_name: "validate_agent_identity".to_string(),
            latency_micros: results,
            throughput_ops_per_sec: throughput,
        });
    }

    // Benchmark 2: get_agent_reputation
    {
        tracing::trace!("Benchmarking get_agent_reputation");
        let mut timings = Vec::with_capacity(iterations);
        for i in 0..iterations {
            let timer = PrecisionTimer::start();
            AgentPrecompileSimulator::get_agent_reputation(i as u64)?;
            timings.push(timer.elapsed_micros());
        }

        let results = BenchmarkResults::new(
            "get_agent_reputation".to_string(),
            "microseconds".to_string(),
            timings.clone(),
        );

        let throughput = (iterations as f64 * 1_000_000.0) / results.statistics.mean;
        functions.push(PrecompileResult {
            function_name: "get_agent_reputation".to_string(),
            latency_micros: results,
            throughput_ops_per_sec: throughput,
        });
    }

    // Benchmark 3: record_task_execution
    {
        tracing::trace!("Benchmarking record_task_execution");
        let mut timings = Vec::with_capacity(iterations);
        for i in 0..iterations {
            let timer = PrecisionTimer::start();
            AgentPrecompileSimulator::record_task_execution(i as u64, i as u64 + 1, 85)?;
            timings.push(timer.elapsed_micros());
        }

        let results = BenchmarkResults::new(
            "record_task_execution".to_string(),
            "microseconds".to_string(),
            timings.clone(),
        );

        let throughput = (iterations as f64 * 1_000_000.0) / results.statistics.mean;
        functions.push(PrecompileResult {
            function_name: "record_task_execution".to_string(),
            latency_micros: results,
            throughput_ops_per_sec: throughput,
        });
    }

    // Benchmark 4: verify_agent_signature
    {
        tracing::trace!("Benchmarking verify_agent_signature");
        let mut timings = Vec::with_capacity(iterations);
        for i in 0..iterations {
            let timer = PrecisionTimer::start();
            AgentPrecompileSimulator::verify_agent_signature(i as u64, &[i as u8; 32], &[])?;
            timings.push(timer.elapsed_micros());
        }

        let results = BenchmarkResults::new(
            "verify_agent_signature".to_string(),
            "microseconds".to_string(),
            timings.clone(),
        );

        let throughput = (iterations as f64 * 1_000_000.0) / results.statistics.mean;
        functions.push(PrecompileResult {
            function_name: "verify_agent_signature".to_string(),
            latency_micros: results,
            throughput_ops_per_sec: throughput,
        });
    }

    // Benchmark 5: update_agent_state
    {
        tracing::trace!("Benchmarking update_agent_state");
        let mut timings = Vec::with_capacity(iterations);
        for i in 0..iterations {
            let timer = PrecisionTimer::start();
            AgentPrecompileSimulator::update_agent_state(i as u64, 10, 100)?;
            timings.push(timer.elapsed_micros());
        }

        let results = BenchmarkResults::new(
            "update_agent_state".to_string(),
            "microseconds".to_string(),
            timings.clone(),
        );

        let throughput = (iterations as f64 * 1_000_000.0) / results.statistics.mean;
        functions.push(PrecompileResult {
            function_name: "update_agent_state".to_string(),
            latency_micros: results,
            throughput_ops_per_sec: throughput,
        });
    }

    // Benchmark 6: check_task_verification
    {
        tracing::trace!("Benchmarking check_task_verification");
        let mut timings = Vec::with_capacity(iterations);
        for i in 0..iterations {
            let timer = PrecisionTimer::start();
            AgentPrecompileSimulator::check_task_verification(i as u64, i as u64 + 1)?;
            timings.push(timer.elapsed_micros());
        }

        let results = BenchmarkResults::new(
            "check_task_verification".to_string(),
            "microseconds".to_string(),
            timings.clone(),
        );

        let throughput = (iterations as f64 * 1_000_000.0) / results.statistics.mean;
        functions.push(PrecompileResult {
            function_name: "check_task_verification".to_string(),
            latency_micros: results,
            throughput_ops_per_sec: throughput,
        });
    }

    let results = PrecompileResults {
        precompile_address: "0x10".to_string(),
        functions: functions.clone(),
    };

    tracing::info!("Precompile Benchmark Results:");
    for func in &functions {
        tracing::info!(
            "  {}: mean={:.2}us, p99={:.2}us, throughput={:.0} ops/s",
            func.function_name,
            func.latency_micros.statistics.mean,
            func.latency_micros.statistics.p99,
            func.throughput_ops_per_sec
        );
    }

    Ok(serde_json::to_value(results)?)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_validate_agent_identity() {
        let result = AgentPrecompileSimulator::validate_agent_identity(12345).unwrap();
        assert!(result);
    }

    #[test]
    fn test_get_agent_reputation() {
        let reputation = AgentPrecompileSimulator::get_agent_reputation(12345).unwrap();
        assert!(reputation <= 500);
    }

    #[test]
    fn test_record_task_execution() {
        AgentPrecompileSimulator::record_task_execution(1, 1, 85).unwrap();
    }

    #[test]
    fn test_verify_agent_signature() {
        let result = AgentPrecompileSimulator::verify_agent_signature(1, &[0; 32], &[]).unwrap();
        assert!(result);
    }

    #[test]
    fn test_update_agent_state() {
        AgentPrecompileSimulator::update_agent_state(1, 10, 100).unwrap();
    }

    #[test]
    fn test_check_task_verification() {
        let status = AgentPrecompileSimulator::check_task_verification(1, 1).unwrap();
        assert!(status < 4);
    }
}
