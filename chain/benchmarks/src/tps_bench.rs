use crate::results::{BenchmarkResults, PrecisionTimer, WarmupRunner};
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TpsResult {
    pub benchmark_name: String,
    pub target_tps: u64,
    pub achieved_tps: f64,
    pub transaction_count: usize,
    pub duration_ms: u64,
    pub results: BenchmarkResults,
}

/// Simulates transaction processing with realistic load
pub struct TransactionSimulator {
    tx_size_bytes: usize,
}

impl TransactionSimulator {
    pub fn new(tx_size_bytes: usize) -> Self {
        TransactionSimulator { tx_size_bytes }
    }

    /// Simulate processing a single transaction
    pub async fn process_tx(&self) -> anyhow::Result<u64> {
        let timer = PrecisionTimer::start();

        // Simulate transaction validation and execution
        // Including signature verification, state access patterns
        for _ in 0..self.tx_size_bytes / 32 {
            tokio::task::yield_now().await;
        }

        // Simulate memory access (cache effects)
        let mut data = vec![0u8; self.tx_size_bytes];
        for i in 0..self.tx_size_bytes {
            data[i] = data[i].wrapping_add(1);
        }
        drop(data);

        Ok(timer.elapsed_nanos())
    }

    /// Simulate processing a block of transactions
    pub async fn process_block(&self, tx_count: usize) -> anyhow::Result<u64> {
        let timer = PrecisionTimer::start();

        for _ in 0..tx_count {
            self.process_tx().await?;
        }

        Ok(timer.elapsed_nanos())
    }
}

pub async fn run(warmup: usize, iterations: usize) -> anyhow::Result<serde_json::Value> {
    tracing::info!("TPS Benchmark: Measuring throughput (target: 10,000 tx/s)");

    let simulator = TransactionSimulator::new(256); // 256-byte transactions

    // Warmup phase
    let warmup_runner = WarmupRunner::new(warmup);
    warmup_runner
        .run(|| async {
            simulator.process_block(100).await?;
            Ok(())
        })
        .await?;

    tracing::info!("Warmup complete. Running benchmark iterations.");

    // Block processing rate benchmark
    let mut block_times = Vec::with_capacity(iterations);
    for i in 0..iterations {
        let tx_per_block = 100;
        let elapsed = simulator.process_block(tx_per_block).await?;
        block_times.push(elapsed);

        if (i + 1) % (iterations / 10).max(1) == 0 {
            let tps = (tx_per_block as f64 * 1_000_000_000.0) / elapsed as f64;
            tracing::trace!("Iteration {}/{}: {:.0} tx/s", i + 1, iterations, tps);
        }
    }

    // Convert to TPS measurements
    let mut tps_measurements = Vec::with_capacity(iterations);
    for &elapsed_nanos in &block_times {
        let tps = (100.0 * 1_000_000_000.0) / elapsed_nanos as f64;
        tps_measurements.push(tps as u64);
    }

    let results = BenchmarkResults::new(
        "TPS Throughput".to_string(),
        "tx/s".to_string(),
        tps_measurements.clone(),
    );

    // Calculate achieved TPS
    let achieved_tps = results.statistics.mean;

    let tps_result = TpsResult {
        benchmark_name: "Transaction Processing (10K tx/s target)".to_string(),
        target_tps: 10_000,
        achieved_tps,
        transaction_count: iterations * 100,
        duration_ms: block_times.iter().sum::<u64>() / 1_000_000,
        results: results.clone(),
    };

    tracing::info!("TPS Benchmark Results:");
    tracing::info!("  Achieved: {:.0} tx/s (target: 10,000)", achieved_tps);
    tracing::info!("  P95: {:.0} tx/s", results.statistics.p95);
    tracing::info!("  P99: {:.0} tx/s", results.statistics.p99);

    Ok(serde_json::to_value(tps_result)?)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn test_transaction_simulator() {
        let sim = TransactionSimulator::new(256);
        let elapsed = sim.process_tx().await.unwrap();
        assert!(elapsed > 0);
    }

    #[tokio::test]
    async fn test_block_processing() {
        let sim = TransactionSimulator::new(256);
        let elapsed = sim.process_block(100).await.unwrap();
        assert!(elapsed > 0);
    }
}
