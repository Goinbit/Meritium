use crate::results::{BenchmarkResults, PrecisionTimer, WarmupRunner};
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PoAWResult {
    pub metric_name: String,
    pub throughput: BenchmarkResults,
    pub ops_per_second: f64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PoAWResults {
    pub engine_name: String,
    pub total_agents_per_second: f64,
    pub metrics: Vec<PoAWResult>,
}

/// Simulates PoAW (Proof-of-Agent-Work) Scoring Engine
/// Formula: Reward = BaseReward × Quality(0-100) × SpeedCoeff × (Reputation/500) × RoleMultiplier
pub struct PoAWScoringEngine;

impl PoAWScoringEngine {
    /// Calculate PoAW score for a single agent
    pub fn calculate_poaw_score(
        agent_id: u64,
        quality_score: u32,
        completion_time_ms: u64,
        reputation: u32,
        role_tier: u8,
    ) -> anyhow::Result<u64> {
        let timer = PrecisionTimer::start();

        // Base reward (1000 points)
        let base_reward = 1000u64;

        // Quality factor (0-100, normalized to 0-1)
        let quality_factor = (quality_score as f64 / 100.0).min(1.0).max(0.0);

        // Speed coefficient (faster = better)
        // Target: 1000ms for 1.0x multiplier
        let speed_coeff = (1000.0 / completion_time_ms as f64).min(2.0).max(0.1);

        // Reputation factor (0-500, normalized)
        let reputation_factor = (reputation as f64 / 500.0).max(0.1);

        // Role multiplier (Tier 1-4)
        let role_multiplier = match role_tier {
            1 => 1.0,   // Basic
            2 => 1.5,   // Advanced
            3 => 2.2,   // Expert
            4 => 3.5,   // Elite
            _ => 1.0,
        };

        // Final score
        let score = (base_reward as f64
            * quality_factor
            * speed_coeff
            * reputation_factor
            * role_multiplier)
            .max(0.0) as u64;

        let _elapsed = timer.elapsed_nanos();
        Ok(score)
    }

    /// Batch score calculation for multiple agents
    pub fn batch_calculate_scores(agents: &[(u64, u32, u64, u32, u8)]) -> anyhow::Result<Vec<u64>> {
        let timer = PrecisionTimer::start();

        let mut scores = Vec::with_capacity(agents.len());
        for &(id, quality, time, rep, tier) in agents {
            let score = Self::calculate_poaw_score(id, quality, time, rep, tier)?;
            scores.push(score);
        }

        let _elapsed = timer.elapsed_nanos();
        Ok(scores)
    }

    /// Leaderboard update: sort and rank agents by score
    pub fn update_leaderboard(scores: &[(u64, u64)]) -> anyhow::Result<Vec<(u64, u64, u32)>> {
        let timer = PrecisionTimer::start();

        let mut sorted: Vec<(u64, u64, u32)> = scores
            .iter()
            .enumerate()
            .map(|(rank, &(agent_id, score))| (agent_id, score, (rank + 1) as u32))
            .collect();

        sorted.sort_by(|a, b| b.1.cmp(&a.1));

        for (rank, item) in sorted.iter_mut().enumerate() {
            item.2 = (rank + 1) as u32;
        }

        let _elapsed = timer.elapsed_nanos();
        Ok(sorted)
    }

    /// Reward distribution calculation
    pub fn distribute_rewards(
        agent_scores: &[(u64, u64)],
        total_reward_pool: u64,
    ) -> anyhow::Result<Vec<(u64, u64)>> {
        let timer = PrecisionTimer::start();

        let total_score: u64 = agent_scores.iter().map(|(_, s)| s).sum();
        if total_score == 0 {
            return Ok(vec![]);
        }

        let distributions: Vec<(u64, u64)> = agent_scores
            .iter()
            .map(|&(agent_id, score)| {
                let reward = (total_reward_pool as f64 * (score as f64 / total_score as f64)) as u64;
                (agent_id, reward)
            })
            .collect();

        let _elapsed = timer.elapsed_nanos();
        Ok(distributions)
    }

    /// Reputation decay: aging reputation scores
    pub fn apply_reputation_decay(current_reputation: u32, days_inactive: u64) -> anyhow::Result<u32> {
        let timer = PrecisionTimer::start();

        // Decay formula: rep * (0.98)^days
        let decay_factor = 0.98_f64.powi(days_inactive as i32);
        let new_reputation = (current_reputation as f64 * decay_factor) as u32;

        let _elapsed = timer.elapsed_nanos();
        Ok(new_reputation)
    }

    /// Penalty application: slash calculation
    pub fn calculate_slash_penalty(
        current_stake: u64,
        penalty_tier: u8,
    ) -> anyhow::Result<u64> {
        let timer = PrecisionTimer::start();

        let penalty_amount = match penalty_tier {
            1 => (current_stake as f64 * 0.01) as u64,  // MINOR: 1%
            2 => (current_stake as f64 * 0.10) as u64,  // MEDIUM: 10%
            3 => (current_stake as f64 * 0.30) as u64,  // MAJOR: 30%
            4 => current_stake,                          // CRITICAL: 100%
            _ => 0,
        };

        let _elapsed = timer.elapsed_nanos();
        Ok(penalty_amount)
    }
}

pub async fn run(warmup: usize, iterations: usize) -> anyhow::Result<serde_json::Value> {
    tracing::info!("PoAW Scoring Engine Benchmark: Agent reward calculation throughput");

    let warmup_runner = WarmupRunner::new(warmup);

    // Warmup
    warmup_runner
        .run(|| async {
            PoAWScoringEngine::calculate_poaw_score(1, 85, 500, 250, 2)?;
            let agents = vec![(1u64, 85u32, 500u64, 250u32, 2u8), (2, 90, 400, 300, 3)];
            PoAWScoringEngine::batch_calculate_scores(&agents)?;
            Ok(())
        })
        .await?;

    let mut metrics = Vec::new();

    // Benchmark 1: Single score calculation
    {
        tracing::trace!("Benchmarking single score calculation");
        let mut timings = Vec::with_capacity(iterations);
        for i in 0..iterations {
            let timer = PrecisionTimer::start();
            PoAWScoringEngine::calculate_poaw_score(
                i as u64,
                (80 + (i % 20)) as u32,
                300 + (i % 700) as u64,
                (100 + (i % 400)) as u32,
                ((i % 4) + 1) as u8,
            )?;
            timings.push(timer.elapsed_micros());
        }

        let results = BenchmarkResults::new(
            "calculate_poaw_score".to_string(),
            "microseconds".to_string(),
            timings.clone(),
        );

        let throughput = (iterations as f64 * 1_000_000.0) / results.statistics.mean;
        metrics.push(PoAWResult {
            metric_name: "single_score_calculation".to_string(),
            throughput: results,
            ops_per_second: throughput,
        });
    }

    // Benchmark 2: Batch score calculation (100 agents)
    {
        tracing::trace!("Benchmarking batch score calculation");
        let mut timings = Vec::with_capacity(iterations);
        for i in 0..iterations {
            let agents: Vec<(u64, u32, u64, u32, u8)> = (0..100)
                .map(|j| {
                    let i_u64 = i as u64;
                    (
                        i_u64 * 100 + j,
                        (80 + ((i_u64 + j) % 20)) as u32,
                        300 + ((i_u64 + j) % 700),
                        (100 + ((i_u64 + j) % 400)) as u32,
                        (((i_u64 + j) % 4) + 1) as u8,
                    )
                })
                .collect();

            let timer = PrecisionTimer::start();
            PoAWScoringEngine::batch_calculate_scores(&agents)?;
            timings.push(timer.elapsed_micros());
        }

        let results = BenchmarkResults::new(
            "batch_calculate_scores_100".to_string(),
            "microseconds".to_string(),
            timings.clone(),
        );

        let throughput = (iterations as f64 * 100.0 * 1_000_000.0) / results.statistics.mean;
        metrics.push(PoAWResult {
            metric_name: "batch_score_100_agents".to_string(),
            throughput: results,
            ops_per_second: throughput,
        });
    }

    // Benchmark 3: Leaderboard update
    {
        tracing::trace!("Benchmarking leaderboard update");
        let mut timings = Vec::with_capacity(iterations);
        for i in 0..iterations {
            let scores: Vec<(u64, u64)> = (0..100)
                .map(|j| {
                    let i_u64 = i as u64;
                    (i_u64 * 100 + j, ((i_u64 + j) % 10000) + 1000)
                })
                .collect();

            let timer = PrecisionTimer::start();
            PoAWScoringEngine::update_leaderboard(&scores)?;
            timings.push(timer.elapsed_micros());
        }

        let results = BenchmarkResults::new(
            "update_leaderboard".to_string(),
            "microseconds".to_string(),
            timings.clone(),
        );

        let throughput = (iterations as f64 * 1_000_000.0) / results.statistics.mean;
        metrics.push(PoAWResult {
            metric_name: "leaderboard_update".to_string(),
            throughput: results,
            ops_per_second: throughput,
        });
    }

    // Benchmark 4: Reward distribution
    {
        tracing::trace!("Benchmarking reward distribution");
        let mut timings = Vec::with_capacity(iterations);
        for i in 0..iterations {
            let scores: Vec<(u64, u64)> = (0..100)
                .map(|j| {
                    let i_u64 = i as u64;
                    (i_u64 * 100 + j, ((i_u64 + j) % 10000) + 1000)
                })
                .collect();

            let timer = PrecisionTimer::start();
            PoAWScoringEngine::distribute_rewards(&scores, 1_000_000)?;
            timings.push(timer.elapsed_micros());
        }

        let results = BenchmarkResults::new(
            "distribute_rewards".to_string(),
            "microseconds".to_string(),
            timings.clone(),
        );

        let throughput = (iterations as f64 * 1_000_000.0) / results.statistics.mean;
        metrics.push(PoAWResult {
            metric_name: "reward_distribution".to_string(),
            throughput: results,
            ops_per_second: throughput,
        });
    }

    // Benchmark 5: Reputation decay
    {
        tracing::trace!("Benchmarking reputation decay");
        let mut timings = Vec::with_capacity(iterations);
        for i in 0..iterations {
            let timer = PrecisionTimer::start();
            PoAWScoringEngine::apply_reputation_decay(500, (i % 365) as u64)?;
            timings.push(timer.elapsed_micros());
        }

        let results = BenchmarkResults::new(
            "apply_reputation_decay".to_string(),
            "microseconds".to_string(),
            timings.clone(),
        );

        let throughput = (iterations as f64 * 1_000_000.0) / results.statistics.mean;
        metrics.push(PoAWResult {
            metric_name: "reputation_decay".to_string(),
            throughput: results,
            ops_per_second: throughput,
        });
    }

    // Benchmark 6: Penalty calculation
    {
        tracing::trace!("Benchmarking penalty calculation");
        let mut timings = Vec::with_capacity(iterations);
        for i in 0..iterations {
            let timer = PrecisionTimer::start();
            PoAWScoringEngine::calculate_slash_penalty(10000, ((i % 4) + 1) as u8)?;
            timings.push(timer.elapsed_micros());
        }

        let results = BenchmarkResults::new(
            "calculate_slash_penalty".to_string(),
            "microseconds".to_string(),
            timings.clone(),
        );

        let throughput = (iterations as f64 * 1_000_000.0) / results.statistics.mean;
        metrics.push(PoAWResult {
            metric_name: "penalty_calculation".to_string(),
            throughput: results,
            ops_per_second: throughput,
        });
    }

    let total_throughput = metrics
        .iter()
        .map(|m| m.ops_per_second)
        .sum::<f64>()
        / metrics.len() as f64;

    let results = PoAWResults {
        engine_name: "PoAW Scoring Engine (Multi-dimensional)".to_string(),
        total_agents_per_second: total_throughput,
        metrics: metrics.clone(),
    };

    tracing::info!("PoAW Scoring Engine Results:");
    for metric in &metrics {
        tracing::info!(
            "  {}: mean={:.2}us, p99={:.2}us, throughput={:.0} ops/s",
            metric.metric_name,
            metric.throughput.statistics.mean,
            metric.throughput.statistics.p99,
            metric.ops_per_second
        );
    }
    tracing::info!("  Average throughput: {:.0} operations/s", total_throughput);

    Ok(serde_json::to_value(results)?)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_calculate_poaw_score() {
        let score = PoAWScoringEngine::calculate_poaw_score(1, 85, 500, 250, 2).unwrap();
        assert!(score > 0);
    }

    #[test]
    fn test_batch_scores() {
        let agents = vec![(1u64, 85u32, 500u64, 250u32, 2u8), (2, 90, 400, 300, 3)];
        let scores = PoAWScoringEngine::batch_calculate_scores(&agents).unwrap();
        assert_eq!(scores.len(), 2);
    }

    #[test]
    fn test_leaderboard_update() {
        let scores = vec![(1u64, 1000u64), (2, 2000), (3, 1500)];
        let leaderboard = PoAWScoringEngine::update_leaderboard(&scores).unwrap();
        assert_eq!(leaderboard[0].2, 1); // Best rank
        assert_eq!(leaderboard[0].0, 2); // Agent 2 has highest score
    }

    #[test]
    fn test_reward_distribution() {
        let scores = vec![(1u64, 1000u64), (2, 2000), (3, 1000)];
        let rewards = PoAWScoringEngine::distribute_rewards(&scores, 10000).unwrap();
        let total: u64 = rewards.iter().map(|(_, r)| r).sum();
        assert_eq!(total, 10000);
    }

    #[test]
    fn test_reputation_decay() {
        let decayed = PoAWScoringEngine::apply_reputation_decay(500, 30).unwrap();
        assert!(decayed < 500);
    }

    #[test]
    fn test_slash_penalty() {
        let penalty = PoAWScoringEngine::calculate_slash_penalty(1000, 2).unwrap();
        assert_eq!(penalty, 100); // 10% of 1000
    }
}
