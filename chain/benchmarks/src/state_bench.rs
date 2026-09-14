use crate::results::{BenchmarkResults, PrecisionTimer, WarmupRunner};
use serde::{Deserialize, Serialize};
use std::collections::HashMap;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct StatePartitionResult {
    pub operation: String,
    pub latency_micros: BenchmarkResults,
    pub throughput_ops_per_sec: f64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct StatePartitionResults {
    pub partition_type: String,
    pub operations: Vec<StatePartitionResult>,
}

/// Simulates Agent State Partition (independent State Trie partition)
/// Meritium L2 execution layer modification:
/// - Agent state isolated from general state
/// - Fast path for agent-specific reads/writes
pub struct StatePartitionSimulator {
    // Simulated agent state partition
    agent_states: HashMap<u64, AgentState>,
}

#[derive(Clone, Debug)]
struct AgentState {
    agent_id: u64,
    reputation: u32,
    stake: u64,
    task_count: u64,
    last_updated: u64,
}

impl StatePartitionSimulator {
    pub fn new() -> Self {
        StatePartitionSimulator {
            agent_states: HashMap::new(),
        }
    }

    /// Read agent reputation from partition
    pub fn read_agent_reputation(&self, agent_id: u64) -> anyhow::Result<u32> {
        let timer = PrecisionTimer::start();

        // Simulate trie node traversal (4 levels deep for 64-bit keys)
        let mut hash = agent_id;
        for _ in 0..4 {
            hash = hash.wrapping_mul(0x85ebca6b);
            hash ^= hash >> 32;
        }

        // Simulated value
        let reputation = if let Some(state) = self.agent_states.get(&agent_id) {
            state.reputation
        } else {
            (hash % 500) as u32
        };

        let _elapsed = timer.elapsed_nanos();
        Ok(reputation)
    }

    /// Write agent state (reputation update)
    pub fn write_agent_reputation(&mut self, agent_id: u64, new_reputation: u32) -> anyhow::Result<()> {
        let timer = PrecisionTimer::start();

        // Simulate state update with merkle proof generation
        let state = self
            .agent_states
            .entry(agent_id)
            .or_insert_with(|| AgentState {
                agent_id,
                reputation: 0,
                stake: 0,
                task_count: 0,
                last_updated: 0,
            });

        state.reputation = new_reputation;
        state.last_updated = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_secs();

        let _elapsed = timer.elapsed_nanos();
        Ok(())
    }

    /// Batch read: multiple agent state lookups
    pub fn batch_read_agents(&self, agent_ids: &[u64]) -> anyhow::Result<Vec<u32>> {
        let timer = PrecisionTimer::start();

        let results: Vec<u32> = agent_ids
            .iter()
            .map(|&id| {
                self.agent_states
                    .get(&id)
                    .map(|s| s.reputation)
                    .unwrap_or(((id ^ 0xDEADBEEF) % 500) as u32)
            })
            .collect();

        let _elapsed = timer.elapsed_nanos();
        Ok(results)
    }

    /// Range query on agent state (e.g., all agents in score range)
    pub fn range_query(&self, min_score: u32, max_score: u32) -> anyhow::Result<Vec<u64>> {
        let timer = PrecisionTimer::start();

        let results: Vec<u64> = self
            .agent_states
            .iter()
            .filter(|(_, state)| state.reputation >= min_score && state.reputation <= max_score)
            .map(|(id, _)| *id)
            .collect();

        let _elapsed = timer.elapsed_nanos();
        Ok(results)
    }

    /// Atomic update: reputation + stake
    pub fn atomic_update(&mut self, agent_id: u64, reputation_delta: i32, stake_delta: i64) -> anyhow::Result<()> {
        let timer = PrecisionTimer::start();

        let state = self
            .agent_states
            .entry(agent_id)
            .or_insert_with(|| AgentState {
                agent_id,
                reputation: 500,
                stake: 1000,
                task_count: 0,
                last_updated: 0,
            });

        state.reputation = ((state.reputation as i32 + reputation_delta).max(0)) as u32;
        state.stake = ((state.stake as i64 + stake_delta).max(0)) as u64;
        state.last_updated = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_secs();

        let _elapsed = timer.elapsed_nanos();
        Ok(())
    }

    /// Proof generation: merkle proof for state
    pub fn generate_state_proof(&self, agent_id: u64) -> anyhow::Result<Vec<u8>> {
        let timer = PrecisionTimer::start();

        let mut proof = Vec::with_capacity(32);
        if let Some(state) = self.agent_states.get(&agent_id) {
            proof.extend_from_slice(&state.agent_id.to_le_bytes());
            proof.extend_from_slice(&state.reputation.to_le_bytes());
            proof.extend_from_slice(&state.stake.to_le_bytes());
        }

        let _elapsed = timer.elapsed_nanos();
        Ok(proof)
    }
}

pub async fn run(warmup: usize, iterations: usize) -> anyhow::Result<serde_json::Value> {
    tracing::info!("State Partition Benchmark: Agent state isolation performance");

    let warmup_runner = WarmupRunner::new(warmup);

    let mut simulator = StatePartitionSimulator::new();

    // Warmup
    warmup_runner
        .run(|| {
            let mut sim = StatePartitionSimulator::new();
            async move {
                sim.read_agent_reputation(12345)?;
                sim.write_agent_reputation(12345, 250)?;
                sim.batch_read_agents(&[1, 2, 3, 4, 5])?;
                sim.atomic_update(1, 10, 100)?;
                sim.generate_state_proof(1)?;
                Ok(())
            }
        })
        .await?;

    let mut operations = Vec::new();

    // Benchmark 1: Single read
    {
        tracing::trace!("Benchmarking single agent read");
        let mut timings = Vec::with_capacity(iterations);
        for i in 0..iterations {
            let timer = PrecisionTimer::start();
            simulator.read_agent_reputation(i as u64)?;
            timings.push(timer.elapsed_micros());
        }

        let results = BenchmarkResults::new(
            "read_agent_reputation".to_string(),
            "microseconds".to_string(),
            timings.clone(),
        );

        let throughput = (iterations as f64 * 1_000_000.0) / results.statistics.mean;
        operations.push(StatePartitionResult {
            operation: "single_read".to_string(),
            latency_micros: results,
            throughput_ops_per_sec: throughput,
        });
    }

    // Benchmark 2: Single write
    {
        tracing::trace!("Benchmarking single agent write");
        let mut timings = Vec::with_capacity(iterations);
        for i in 0..iterations {
            let timer = PrecisionTimer::start();
            simulator.write_agent_reputation(i as u64, (i % 500) as u32)?;
            timings.push(timer.elapsed_micros());
        }

        let results = BenchmarkResults::new(
            "write_agent_reputation".to_string(),
            "microseconds".to_string(),
            timings.clone(),
        );

        let throughput = (iterations as f64 * 1_000_000.0) / results.statistics.mean;
        operations.push(StatePartitionResult {
            operation: "single_write".to_string(),
            latency_micros: results,
            throughput_ops_per_sec: throughput,
        });
    }

    // Benchmark 3: Batch read (10 agents)
    {
        tracing::trace!("Benchmarking batch read");
        let mut timings = Vec::with_capacity(iterations);
        for i in 0..iterations {
            let agent_ids: Vec<u64> = (0..10).map(|j| (i as u64 * 10 + j) as u64).collect();
            let timer = PrecisionTimer::start();
            simulator.batch_read_agents(&agent_ids)?;
            timings.push(timer.elapsed_micros());
        }

        let results = BenchmarkResults::new(
            "batch_read_10".to_string(),
            "microseconds".to_string(),
            timings.clone(),
        );

        let throughput = (iterations as f64 * 10.0 * 1_000_000.0) / results.statistics.mean;
        operations.push(StatePartitionResult {
            operation: "batch_read_10_agents".to_string(),
            latency_micros: results,
            throughput_ops_per_sec: throughput,
        });
    }

    // Benchmark 4: Atomic update
    {
        tracing::trace!("Benchmarking atomic update");
        let mut timings = Vec::with_capacity(iterations);
        for i in 0..iterations {
            let timer = PrecisionTimer::start();
            simulator.atomic_update(i as u64, 10, 100)?;
            timings.push(timer.elapsed_micros());
        }

        let results = BenchmarkResults::new(
            "atomic_update".to_string(),
            "microseconds".to_string(),
            timings.clone(),
        );

        let throughput = (iterations as f64 * 1_000_000.0) / results.statistics.mean;
        operations.push(StatePartitionResult {
            operation: "atomic_update".to_string(),
            latency_micros: results,
            throughput_ops_per_sec: throughput,
        });
    }

    // Benchmark 5: Proof generation
    {
        tracing::trace!("Benchmarking proof generation");
        let mut timings = Vec::with_capacity(iterations);
        for i in 0..iterations {
            let timer = PrecisionTimer::start();
            simulator.generate_state_proof(i as u64)?;
            timings.push(timer.elapsed_micros());
        }

        let results = BenchmarkResults::new(
            "generate_state_proof".to_string(),
            "microseconds".to_string(),
            timings.clone(),
        );

        let throughput = (iterations as f64 * 1_000_000.0) / results.statistics.mean;
        operations.push(StatePartitionResult {
            operation: "proof_generation".to_string(),
            latency_micros: results,
            throughput_ops_per_sec: throughput,
        });
    }

    let results = StatePartitionResults {
        partition_type: "Agent State (Independent Trie)".to_string(),
        operations: operations.clone(),
    };

    tracing::info!("State Partition Benchmark Results:");
    for op in &operations {
        tracing::info!(
            "  {}: mean={:.2}us, p99={:.2}us, throughput={:.0} ops/s",
            op.operation,
            op.latency_micros.statistics.mean,
            op.latency_micros.statistics.p99,
            op.throughput_ops_per_sec
        );
    }

    Ok(serde_json::to_value(results)?)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_read_agent() {
        let sim = StatePartitionSimulator::new();
        let rep = sim.read_agent_reputation(123).unwrap();
        assert!(rep <= 500);
    }

    #[test]
    fn test_write_agent() {
        let mut sim = StatePartitionSimulator::new();
        sim.write_agent_reputation(123, 250).unwrap();
    }

    #[test]
    fn test_batch_read() {
        let sim = StatePartitionSimulator::new();
        let results = sim.batch_read_agents(&[1, 2, 3]).unwrap();
        assert_eq!(results.len(), 3);
    }

    #[test]
    fn test_atomic_update() {
        let mut sim = StatePartitionSimulator::new();
        sim.atomic_update(1, 10, 100).unwrap();
    }

    #[test]
    fn test_proof_generation() {
        let sim = StatePartitionSimulator::new();
        let proof = sim.generate_state_proof(1).unwrap();
        assert!(!proof.is_empty());
    }
}
