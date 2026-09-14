use crate::results::{BenchmarkResults, PrecisionTimer, WarmupRunner};
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ConsensusMetric {
    pub operation: String,
    pub latency_micros: BenchmarkResults,
    pub throughput_ops_per_sec: f64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ConsensusResults {
    pub mechanism: String,
    pub block_finality_ms: f64,
    pub max_validators: usize,
    pub metrics: Vec<ConsensusMetric>,
}

/// Simulates MonadBFT (improved HotStuff BFT) consensus
/// Key metrics:
/// - Block proposal and validation
/// - Consensus round completion
/// - Validator rotation
/// - Finality achievement
pub struct ConsensusSimulator {
    validators: Vec<ValidatorState>,
    current_round: u64,
}

#[derive(Clone, Debug)]
struct ValidatorState {
    id: u64,
    is_active: bool,
    voting_power: u64,
    last_proposal_round: u64,
}

impl ConsensusSimulator {
    pub fn new(validator_count: usize) -> Self {
        let validators = (0..validator_count)
            .map(|i| ValidatorState {
                id: i as u64,
                is_active: true,
                voting_power: 1,
                last_proposal_round: 0,
            })
            .collect();

        ConsensusSimulator {
            validators,
            current_round: 0,
        }
    }

    /// Simulate block proposal
    pub fn propose_block(&mut self, block_size: usize) -> anyhow::Result<u64> {
        let timer = PrecisionTimer::start();

        self.current_round += 1;

        // Simulate block construction
        let mut block_hash = [0u8; 32];
        block_hash[0] = (self.current_round % 256) as u8;

        // Simulate block size validation
        let _block_data = vec![0u8; block_size];

        // Simulate signature
        let mut signature = [0u8; 64];
        signature[0] = (self.current_round >> 8) as u8;

        let _elapsed = timer.elapsed_nanos();
        Ok(self.current_round)
    }

    /// Simulate validator voting on block
    pub fn vote_on_block(&self, block_hash: &[u8; 32], validator_id: usize) -> anyhow::Result<bool> {
        let timer = PrecisionTimer::start();

        // Simulate vote validation and message signing
        if validator_id >= self.validators.len() {
            return Ok(false);
        }

        let validator = &self.validators[validator_id];
        if !validator.is_active {
            return Ok(false);
        }

        // Simulate vote computation
        let mut vote_hash = block_hash.clone();
        for i in 0..32 {
            vote_hash[i] = vote_hash[i].wrapping_add(validator.voting_power as u8);
        }

        let _elapsed = timer.elapsed_nanos();
        Ok(true)
    }

    /// Simulate completing consensus round
    pub fn complete_consensus_round(&self) -> anyhow::Result<u64> {
        let timer = PrecisionTimer::start();

        // Simulate aggregating 2/3+1 votes
        let required_votes = (self.validators.len() * 2 / 3) + 1;

        // Simulate vote aggregation
        let mut aggregated_signature = vec![0u8; 64];
        for _ in 0..required_votes {
            aggregated_signature[0] = aggregated_signature[0].wrapping_add(1);
        }

        // Simulate BFT finality check
        let finality_round = self.current_round;

        let _elapsed = timer.elapsed_nanos();
        Ok(finality_round)
    }

    /// Simulate block finality
    pub fn achieve_block_finality(&self, block_round: u64) -> anyhow::Result<u64> {
        let timer = PrecisionTimer::start();

        // In MonadBFT, finality is achieved after 2 rounds (propose + commit)
        // Simulate commitment phase
        let finality_delay_rounds = 2u64;
        let finality_round = block_round.saturating_add(finality_delay_rounds);

        // Simulate state verification
        let _verification = finality_round > 0;

        let _elapsed = timer.elapsed_nanos();
        Ok(finality_round)
    }

    /// Simulate validator rotation
    pub fn rotate_validators(&mut self) -> anyhow::Result<()> {
        let timer = PrecisionTimer::start();

        // Rotate validator set every N rounds (e.g., 100)
        if self.current_round % 100 == 0 {
            // Cycle through validators as proposer
            let validator_count = self.validators.len() as u64;
            for (i, validator) in self.validators.iter_mut().enumerate() {
                if self.current_round / 100 % validator_count == i as u64 {
                    validator.last_proposal_round = self.current_round;
                }
            }
        }

        let _elapsed = timer.elapsed_nanos();
        Ok(())
    }

    /// Simulate consensus message propagation
    pub fn broadcast_consensus_message(&self, message_size: usize, validator_count: usize) -> anyhow::Result<()> {
        let timer = PrecisionTimer::start();

        // Simulate gossip protocol: each validator sends to sqrt(n) others
        let gossip_targets = (validator_count as f64).sqrt().ceil() as usize;

        for _ in 0..gossip_targets {
            let _message = vec![0u8; message_size];
            // Simulate network delay
        }

        let _elapsed = timer.elapsed_nanos();
        Ok(())
    }

    /// Simulate double-sign detection (byzantine detection)
    pub fn detect_byzantine_behavior(&self, validator_id: usize) -> anyhow::Result<bool> {
        let timer = PrecisionTimer::start();

        if validator_id >= self.validators.len() {
            return Ok(false);
        }

        // Simulate detecting conflicting signatures
        let _detection = (validator_id as u64 * 0xDEADBEEF) % 1000 < 50; // 5% byzantine rate

        let _elapsed = timer.elapsed_nanos();
        Ok(_detection)
    }
}

pub async fn run(warmup: usize, iterations: usize) -> anyhow::Result<serde_json::Value> {
    tracing::info!(
        "Consensus Layer Benchmark: MonadBFT block finality and validator rotation"
    );

    let warmup_runner = WarmupRunner::new(warmup);
    let mut simulator = ConsensusSimulator::new(30); // Start with 30 validators

    // Warmup
    warmup_runner
        .run(|| {
            let mut sim = ConsensusSimulator::new(30);
            async move {
                sim.propose_block(1024)?;
                sim.vote_on_block(&[0; 32], 0)?;
                sim.complete_consensus_round()?;
                sim.achieve_block_finality(1)?;
                Ok(())
            }
        })
        .await?;

    let mut metrics = Vec::new();

    // Benchmark 1: Block proposal latency
    {
        tracing::trace!("Benchmarking block proposal");
        let mut timings = Vec::with_capacity(iterations);
        for i in 0..iterations {
            let block_size = 1024 + (i % 4) * 256; // 1-2 KB blocks
            let timer = PrecisionTimer::start();
            simulator.propose_block(block_size)?;
            timings.push(timer.elapsed_micros());
        }

        let results = BenchmarkResults::new(
            "propose_block".to_string(),
            "microseconds".to_string(),
            timings.clone(),
        );

        let throughput = (iterations as f64 * 1_000_000.0) / results.statistics.mean;
        metrics.push(ConsensusMetric {
            operation: "block_proposal".to_string(),
            latency_micros: results,
            throughput_ops_per_sec: throughput,
        });
    }

    // Benchmark 2: Validator voting latency
    {
        tracing::trace!("Benchmarking validator voting");
        let mut timings = Vec::with_capacity(iterations);
        for i in 0..iterations {
            let timer = PrecisionTimer::start();
            simulator.vote_on_block(&[i as u8; 32], i % 30)?;
            timings.push(timer.elapsed_micros());
        }

        let results = BenchmarkResults::new(
            "vote_on_block".to_string(),
            "microseconds".to_string(),
            timings.clone(),
        );

        let throughput = (iterations as f64 * 1_000_000.0) / results.statistics.mean;
        metrics.push(ConsensusMetric {
            operation: "validator_voting".to_string(),
            latency_micros: results,
            throughput_ops_per_sec: throughput,
        });
    }

    // Benchmark 3: Consensus round completion
    {
        tracing::trace!("Benchmarking consensus round");
        let mut timings = Vec::with_capacity(iterations);
        for _ in 0..iterations {
            let timer = PrecisionTimer::start();
            simulator.complete_consensus_round()?;
            timings.push(timer.elapsed_micros());
        }

        let results = BenchmarkResults::new(
            "complete_consensus_round".to_string(),
            "microseconds".to_string(),
            timings.clone(),
        );

        let throughput = (iterations as f64 * 1_000_000.0) / results.statistics.mean;
        metrics.push(ConsensusMetric {
            operation: "consensus_round_completion".to_string(),
            latency_micros: results,
            throughput_ops_per_sec: throughput,
        });
    }

    // Benchmark 4: Block finality latency
    {
        tracing::trace!("Benchmarking block finality");
        let mut timings = Vec::with_capacity(iterations);
        for i in 0..iterations {
            let timer = PrecisionTimer::start();
            simulator.achieve_block_finality(i as u64)?;
            timings.push(timer.elapsed_micros());
        }

        let results = BenchmarkResults::new(
            "achieve_block_finality".to_string(),
            "microseconds".to_string(),
            timings.clone(),
        );

        let throughput = (iterations as f64 * 1_000_000.0) / results.statistics.mean;
        metrics.push(ConsensusMetric {
            operation: "block_finality".to_string(),
            latency_micros: results,
            throughput_ops_per_sec: throughput,
        });
    }

    // Benchmark 5: Validator rotation
    {
        tracing::trace!("Benchmarking validator rotation");
        let mut timings = Vec::with_capacity(iterations);
        for _ in 0..iterations {
            let timer = PrecisionTimer::start();
            simulator.rotate_validators()?;
            timings.push(timer.elapsed_micros());
        }

        let results = BenchmarkResults::new(
            "rotate_validators".to_string(),
            "microseconds".to_string(),
            timings.clone(),
        );

        let throughput = (iterations as f64 * 1_000_000.0) / results.statistics.mean;
        metrics.push(ConsensusMetric {
            operation: "validator_rotation".to_string(),
            latency_micros: results,
            throughput_ops_per_sec: throughput,
        });
    }

    // Benchmark 6: Consensus message broadcasting
    {
        tracing::trace!("Benchmarking message broadcasting");
        let mut timings = Vec::with_capacity(iterations);
        for i in 0..iterations {
            let message_size = 256 + (i % 768);
            let timer = PrecisionTimer::start();
            simulator.broadcast_consensus_message(message_size, 30)?;
            timings.push(timer.elapsed_micros());
        }

        let results = BenchmarkResults::new(
            "broadcast_consensus_message".to_string(),
            "microseconds".to_string(),
            timings.clone(),
        );

        let throughput = (iterations as f64 * 1_000_000.0) / results.statistics.mean;
        metrics.push(ConsensusMetric {
            operation: "message_broadcasting".to_string(),
            latency_micros: results,
            throughput_ops_per_sec: throughput,
        });
    }

    // Benchmark 7: Byzantine detection
    {
        tracing::trace!("Benchmarking byzantine detection");
        let mut timings = Vec::with_capacity(iterations);
        for i in 0..iterations {
            let timer = PrecisionTimer::start();
            simulator.detect_byzantine_behavior(i % 30)?;
            timings.push(timer.elapsed_micros());
        }

        let results = BenchmarkResults::new(
            "detect_byzantine_behavior".to_string(),
            "microseconds".to_string(),
            timings.clone(),
        );

        let throughput = (iterations as f64 * 1_000_000.0) / results.statistics.mean;
        metrics.push(ConsensusMetric {
            operation: "byzantine_detection".to_string(),
            latency_micros: results,
            throughput_ops_per_sec: throughput,
        });
    }

    // Estimate block finality time: proposal + 2 consensus rounds
    let finality_estimate_ms = (metrics
        .iter()
        .find(|m| m.operation == "block_proposal")
        .map(|m| m.latency_micros.statistics.mean)
        .unwrap_or(100.0)
        + metrics
            .iter()
            .find(|m| m.operation == "consensus_round_completion")
            .map(|m| m.latency_micros.statistics.mean * 2.0)
            .unwrap_or(1000.0))
        / 1000.0; // Convert to ms

    let results = ConsensusResults {
        mechanism: "MonadBFT (HotStuff variant)".to_string(),
        block_finality_ms: finality_estimate_ms,
        max_validators: 100,
        metrics: metrics.clone(),
    };

    tracing::info!("Consensus Layer Benchmark Results:");
    for metric in &metrics {
        tracing::info!(
            "  {}: mean={:.2}us, p99={:.2}us, throughput={:.0} ops/s",
            metric.operation,
            metric.latency_micros.statistics.mean,
            metric.latency_micros.statistics.p99,
            metric.throughput_ops_per_sec
        );
    }
    tracing::info!("  Estimated block finality time: {:.2}ms", finality_estimate_ms);

    Ok(serde_json::to_value(results)?)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_propose_block() {
        let mut sim = ConsensusSimulator::new(30);
        let _round = sim.propose_block(1024).unwrap();
        assert_eq!(sim.current_round, 1);
    }

    #[test]
    fn test_vote_on_block() {
        let sim = ConsensusSimulator::new(30);
        let result = sim.vote_on_block(&[0; 32], 0).unwrap();
        assert!(result);
    }

    #[test]
    fn test_complete_consensus_round() {
        let sim = ConsensusSimulator::new(30);
        let _finality = sim.complete_consensus_round().unwrap();
    }

    #[test]
    fn test_achieve_finality() {
        let sim = ConsensusSimulator::new(30);
        let finality = sim.achieve_block_finality(0).unwrap();
        assert!(finality >= 2);
    }

    #[test]
    fn test_rotate_validators() {
        let mut sim = ConsensusSimulator::new(30);
        sim.rotate_validators().unwrap();
    }

    #[test]
    fn test_detect_byzantine() {
        let sim = ConsensusSimulator::new(30);
        let _result = sim.detect_byzantine_behavior(0).unwrap();
    }
}
