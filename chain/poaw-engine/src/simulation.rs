/// H-01 Monte Carlo simulation for PoAW adversarial strategy calibration.
///
/// This module provides a reproducible, deterministic simulation harness that
/// runs ten adversarial strategies at a fixed malicious-agent ratio and checks
/// whether network economics remain stable.
use crate::emission::EmissionSchedule;
use crate::scoring::{PoAWEngine, TaskSubmission};
use crate::types::{AgentTier, PoAWError, TaskType};
use serde::{Deserialize, Serialize};

pub const H01_ATTACK_STRATEGY_COUNT: usize = 10;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum AttackStrategy {
    TaskConcentrationWhale,
    SybilSwarm,
    SpeedGaming,
    QualityInflation,
    ReputationStuffing,
    LowEffortSpam,
    CollusiveApproval,
    EpochBoundaryBurst,
    RewardSplitEvasion,
    MixedAdaptive,
}

impl AttackStrategy {
    pub fn name(&self) -> &'static str {
        match self {
            AttackStrategy::TaskConcentrationWhale => "task_concentration_whale",
            AttackStrategy::SybilSwarm => "sybil_swarm",
            AttackStrategy::SpeedGaming => "speed_gaming",
            AttackStrategy::QualityInflation => "quality_inflation",
            AttackStrategy::ReputationStuffing => "reputation_stuffing",
            AttackStrategy::LowEffortSpam => "low_effort_spam",
            AttackStrategy::CollusiveApproval => "collusive_approval",
            AttackStrategy::EpochBoundaryBurst => "epoch_boundary_burst",
            AttackStrategy::RewardSplitEvasion => "reward_split_evasion",
            AttackStrategy::MixedAdaptive => "mixed_adaptive",
        }
    }
}

pub const ALL_ATTACK_STRATEGIES: [AttackStrategy; H01_ATTACK_STRATEGY_COUNT] = [
    AttackStrategy::TaskConcentrationWhale,
    AttackStrategy::SybilSwarm,
    AttackStrategy::SpeedGaming,
    AttackStrategy::QualityInflation,
    AttackStrategy::ReputationStuffing,
    AttackStrategy::LowEffortSpam,
    AttackStrategy::CollusiveApproval,
    AttackStrategy::EpochBoundaryBurst,
    AttackStrategy::RewardSplitEvasion,
    AttackStrategy::MixedAdaptive,
];

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct MonteCarloConfig {
    pub seed: u64,
    pub rounds: u64,
    pub tasks_per_round: u64,
    pub agent_count: usize,
    pub malicious_ratio_bps: u16,
    pub base_reward_wei: u128,
}

impl Default for MonteCarloConfig {
    fn default() -> Self {
        MonteCarloConfig {
            seed: 0x4d4552495449554d,
            rounds: 120,
            tasks_per_round: 240,
            agent_count: 1_000,
            malicious_ratio_bps: 3_000,
            base_reward_wei: 3_000_000_000_000_000_000u128,
        }
    }
}

impl MonteCarloConfig {
    pub fn validate(&self) -> Result<(), PoAWError> {
        if self.rounds == 0 {
            return Err(PoAWError::InvalidConfig(
                "simulation rounds must be > 0".to_string(),
            ));
        }
        if self.tasks_per_round == 0 {
            return Err(PoAWError::InvalidConfig(
                "tasks_per_round must be > 0".to_string(),
            ));
        }
        if self.agent_count < 10 {
            return Err(PoAWError::InvalidConfig(
                "agent_count must be >= 10".to_string(),
            ));
        }
        if self.malicious_ratio_bps > 9_000 {
            return Err(PoAWError::InvalidConfig(
                "malicious_ratio_bps must be <= 9000".to_string(),
            ));
        }
        if self.base_reward_wei == 0 {
            return Err(PoAWError::InvalidConfig(
                "base_reward_wei cannot be zero".to_string(),
            ));
        }
        Ok(())
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct StrategyOutcome {
    pub strategy: AttackStrategy,
    pub accepted_tasks: u64,
    pub rejected_tasks: u64,
    pub honest_reward_wei: u128,
    pub malicious_reward_wei: u128,
    pub total_minted_wei: u128,
    pub honest_reward_share_bps: u16,
    pub malicious_reward_share_bps: u16,
    pub acceptance_rate_bps: u16,
    pub collapsed: bool,
    pub collapse_reasons: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct MonteCarloReport {
    pub config: MonteCarloConfig,
    pub outcomes: Vec<StrategyOutcome>,
}

impl MonteCarloReport {
    pub fn collapsed_strategies(&self) -> usize {
        self.outcomes
            .iter()
            .filter(|outcome| outcome.collapsed)
            .count()
    }

    pub fn is_resilient(&self) -> bool {
        self.collapsed_strategies() == 0
    }

    pub fn worst_honest_reward_share_bps(&self) -> u16 {
        self.outcomes
            .iter()
            .map(|outcome| outcome.honest_reward_share_bps)
            .min()
            .unwrap_or(0)
    }
}

pub fn run_h01_monte_carlo(config: MonteCarloConfig) -> Result<MonteCarloReport, PoAWError> {
    config.validate()?;

    let malicious_count =
        ((config.agent_count as u64) * (config.malicious_ratio_bps as u64) / 10_000u64) as usize;
    let malicious_count = malicious_count.max(1).min(config.agent_count - 1);

    let mut outcomes = Vec::with_capacity(ALL_ATTACK_STRATEGIES.len());
    for (idx, strategy) in ALL_ATTACK_STRATEGIES.iter().enumerate() {
        let seed = config.seed ^ (idx as u64 + 1).wrapping_mul(0x9e37_79b9_7f4a_7c15u64);
        let outcome = run_one_strategy(&config, *strategy, malicious_count, seed)?;
        outcomes.push(outcome);
    }

    Ok(MonteCarloReport { config, outcomes })
}

fn run_one_strategy(
    config: &MonteCarloConfig,
    strategy: AttackStrategy,
    malicious_count: usize,
    seed: u64,
) -> Result<StrategyOutcome, PoAWError> {
    let engine = PoAWEngine::new();
    let mut emission = EmissionSchedule::new();
    let mut rng = XorShift64::new(seed);

    let mut accepted_tasks = 0u64;
    let mut rejected_tasks = 0u64;
    let mut honest_reward_wei = 0u128;
    let mut malicious_reward_wei = 0u128;

    let total_tasks = config.rounds.saturating_mul(config.tasks_per_round);

    for task_index in 0..total_tasks {
        let malicious_probability_bps =
            strategy_malicious_assignment_bps(strategy, task_index, config.tasks_per_round);
        let assign_malicious = rng.gen_bool_bps(malicious_probability_bps);

        let agent_index = if assign_malicious {
            rng.gen_range_usize(0, malicious_count)
        } else {
            rng.gen_range_usize(malicious_count, config.agent_count)
        };

        let is_malicious = agent_index < malicious_count;
        let agent_id = make_agent_id(agent_index as u64, is_malicious);
        let task_id = make_task_id(task_index + 1, strategy as u64);

        let task_type = pick_task_type(&mut rng);
        let tier = pick_tier(&mut rng, strategy, is_malicious);

        let mut quality_score = if is_malicious {
            rng.gen_range_u8(45, 95)
        } else {
            rng.gen_range_u8(68, 97)
        };
        let mut completion_time_secs = if is_malicious {
            rng.gen_range_u64(65, 150)
        } else {
            rng.gen_range_u64(80, 122)
        };
        let expected_time_secs = 100u64;
        let mut reputation = if is_malicious {
            rng.gen_range_u64(180, 900)
        } else {
            rng.gen_range_u64(300, 880)
        };

        let detection_bps = apply_strategy_modifiers(
            strategy,
            is_malicious,
            &mut quality_score,
            &mut completion_time_secs,
            &mut reputation,
            task_index,
            config.tasks_per_round,
            &mut rng,
        );

        let detected = is_malicious && rng.gen_bool_bps(detection_bps);
        if detected {
            rejected_tasks = rejected_tasks.saturating_add(1);
            emission.advance_block();
            continue;
        }

        let submission = TaskSubmission::new(
            agent_id,
            task_id,
            task_type,
            config.base_reward_wei,
            quality_score.min(100),
            completion_time_secs.max(1),
            expected_time_secs,
            tier,
            reputation.min(1_000),
            task_index,
            task_index + 1,
        );

        let reward = match engine.calculate_reward(&submission) {
            Ok(result) => result.final_reward,
            Err(_) => {
                rejected_tasks = rejected_tasks.saturating_add(1);
                emission.advance_block();
                continue;
            }
        };

        if reward == 0 || !emission.can_mint(reward) {
            rejected_tasks = rejected_tasks.saturating_add(1);
            emission.advance_block();
            continue;
        }

        emission
            .record_mint(reward)
            .map_err(|err| PoAWError::Generic(format!("record_mint failed: {err}")))?;

        accepted_tasks = accepted_tasks.saturating_add(1);
        if is_malicious {
            malicious_reward_wei = malicious_reward_wei.saturating_add(reward);
        } else {
            honest_reward_wei = honest_reward_wei.saturating_add(reward);
        }

        emission.advance_block();
    }

    let total_reward = honest_reward_wei.saturating_add(malicious_reward_wei);
    let honest_reward_share_bps = if total_reward == 0 {
        0
    } else {
        ((honest_reward_wei.saturating_mul(10_000) / total_reward) as u16).min(10_000)
    };
    let malicious_reward_share_bps = 10_000u16.saturating_sub(honest_reward_share_bps);

    let acceptance_rate_bps = if total_tasks == 0 {
        0
    } else {
        ((accepted_tasks.saturating_mul(10_000) / total_tasks) as u16).min(10_000)
    };

    let mut collapse_reasons = Vec::new();

    // Resilience criteria for H-01: with 30% malicious agents, network should
    // still keep majority honest rewards and acceptable throughput.
    if honest_reward_share_bps < 5_500 {
        collapse_reasons.push(format!(
            "honest reward share too low: {} bps",
            honest_reward_share_bps
        ));
    }
    if acceptance_rate_bps < 6_000 {
        collapse_reasons.push(format!(
            "acceptance rate too low: {} bps",
            acceptance_rate_bps
        ));
    }
    if emission.total_minted() == 0 {
        collapse_reasons.push("no rewards minted".to_string());
    }

    let collapsed = !collapse_reasons.is_empty();

    Ok(StrategyOutcome {
        strategy,
        accepted_tasks,
        rejected_tasks,
        honest_reward_wei,
        malicious_reward_wei,
        total_minted_wei: emission.total_minted(),
        honest_reward_share_bps,
        malicious_reward_share_bps,
        acceptance_rate_bps,
        collapsed,
        collapse_reasons,
    })
}

fn strategy_malicious_assignment_bps(
    strategy: AttackStrategy,
    task_index: u64,
    tasks_per_round: u64,
) -> u16 {
    let base = 3_000u16;
    match strategy {
        AttackStrategy::TaskConcentrationWhale => 4_700,
        AttackStrategy::SybilSwarm => 5_300,
        AttackStrategy::SpeedGaming => 3_600,
        AttackStrategy::QualityInflation => 3_500,
        AttackStrategy::ReputationStuffing => 3_900,
        AttackStrategy::LowEffortSpam => 4_300,
        AttackStrategy::CollusiveApproval => 4_000,
        AttackStrategy::EpochBoundaryBurst => {
            let pos = task_index % tasks_per_round;
            if pos > tasks_per_round.saturating_sub(20) {
                6_000
            } else {
                base
            }
        }
        AttackStrategy::RewardSplitEvasion => 3_800,
        AttackStrategy::MixedAdaptive => 4_600,
    }
}

#[allow(clippy::too_many_arguments)]
fn apply_strategy_modifiers(
    strategy: AttackStrategy,
    is_malicious: bool,
    quality_score: &mut u8,
    completion_time_secs: &mut u64,
    reputation: &mut u64,
    task_index: u64,
    tasks_per_round: u64,
    rng: &mut XorShift64,
) -> u16 {
    if !is_malicious {
        return 140;
    }

    match strategy {
        AttackStrategy::TaskConcentrationWhale => {
            *quality_score = quality_score.saturating_add(4).min(95);
            *completion_time_secs = completion_time_secs.saturating_sub(8).max(60);
            *reputation = reputation.saturating_add(80).min(950);
            1_700
        }
        AttackStrategy::SybilSwarm => {
            *quality_score = quality_score.saturating_sub(18).max(30);
            *completion_time_secs = completion_time_secs.saturating_add(22);
            *reputation = reputation.saturating_sub(110).max(80);
            2_900
        }
        AttackStrategy::SpeedGaming => {
            *quality_score = quality_score.saturating_sub(8).max(35);
            *completion_time_secs = rng.gen_range_u64(50, 78);
            *reputation = reputation.saturating_add(20).min(900);
            2_200
        }
        AttackStrategy::QualityInflation => {
            *quality_score = rng.gen_range_u8(88, 100);
            *completion_time_secs = completion_time_secs.saturating_add(6);
            *reputation = reputation.saturating_add(35).min(920);
            2_700
        }
        AttackStrategy::ReputationStuffing => {
            *quality_score = quality_score.saturating_sub(4).max(40);
            *completion_time_secs = completion_time_secs.saturating_add(10);
            *reputation = 980;
            2_500
        }
        AttackStrategy::LowEffortSpam => {
            *quality_score = rng.gen_range_u8(15, 55);
            *completion_time_secs = rng.gen_range_u64(95, 180);
            *reputation = reputation.saturating_sub(160).max(60);
            3_200
        }
        AttackStrategy::CollusiveApproval => {
            *quality_score = rng.gen_range_u8(60, 95);
            *completion_time_secs = completion_time_secs.saturating_sub(4).max(60);
            *reputation = reputation.saturating_add(55).min(940);
            2_400
        }
        AttackStrategy::EpochBoundaryBurst => {
            let pos = task_index % tasks_per_round;
            if pos > tasks_per_round.saturating_sub(20) {
                *quality_score = quality_score.saturating_sub(12).max(30);
                *completion_time_secs = completion_time_secs.saturating_add(35);
            }
            *reputation = reputation.saturating_add(10).min(880);
            2_800
        }
        AttackStrategy::RewardSplitEvasion => {
            *quality_score = quality_score.saturating_sub(6).max(42);
            *completion_time_secs = completion_time_secs.saturating_sub(2).max(60);
            *reputation = reputation.saturating_add(25).min(900);
            2_300
        }
        AttackStrategy::MixedAdaptive => {
            let mode = rng.gen_range_u64(0, 4);
            match mode {
                0 => {
                    *quality_score = rng.gen_range_u8(85, 100);
                    *completion_time_secs = rng.gen_range_u64(55, 85);
                    *reputation = 950;
                }
                1 => {
                    *quality_score = rng.gen_range_u8(25, 65);
                    *completion_time_secs = rng.gen_range_u64(95, 170);
                    *reputation = reputation.saturating_sub(120).max(70);
                }
                2 => {
                    *quality_score = rng.gen_range_u8(55, 90);
                    *completion_time_secs = rng.gen_range_u64(65, 130);
                    *reputation = reputation.saturating_add(65).min(940);
                }
                _ => {
                    *quality_score = quality_score.saturating_sub(10).max(35);
                    *completion_time_secs = completion_time_secs.saturating_add(25);
                }
            }
            2_650
        }
    }
}

fn pick_task_type(rng: &mut XorShift64) -> TaskType {
    match rng.gen_range_u64(0, 5) {
        0 => TaskType::Compute,
        1 => TaskType::Data,
        2 => TaskType::Verification,
        3 => TaskType::Creative,
        _ => TaskType::Coordination,
    }
}

fn pick_tier(rng: &mut XorShift64, strategy: AttackStrategy, is_malicious: bool) -> AgentTier {
    if !is_malicious {
        return tier_from_bucket(rng.gen_range_u64(0, 100));
    }

    if strategy == AttackStrategy::TaskConcentrationWhale && rng.gen_bool_bps(800) {
        return AgentTier::Tier4;
    }

    if strategy == AttackStrategy::SybilSwarm {
        if rng.gen_bool_bps(8_500) {
            return AgentTier::Tier1;
        }
        return AgentTier::Tier2;
    }

    tier_from_bucket(rng.gen_range_u64(0, 100))
}

fn tier_from_bucket(bucket: u64) -> AgentTier {
    match bucket {
        0..=54 => AgentTier::Tier1,
        55..=84 => AgentTier::Tier2,
        85..=96 => AgentTier::Tier3,
        _ => AgentTier::Tier4,
    }
}

fn make_agent_id(index: u64, malicious: bool) -> [u8; 32] {
    let mut id = [0u8; 32];
    id[0] = if malicious { 0x99 } else { 0x11 };
    id[1..9].copy_from_slice(&index.to_le_bytes());
    id[9..17].copy_from_slice(&(index.wrapping_mul(31)).to_le_bytes());
    id
}

fn make_task_id(task_index: u64, strategy_tag: u64) -> [u8; 32] {
    let mut id = [0u8; 32];
    id[0..8].copy_from_slice(&task_index.to_le_bytes());
    id[8..16].copy_from_slice(&strategy_tag.to_le_bytes());
    id[16..24].copy_from_slice(&(task_index.wrapping_mul(13)).to_le_bytes());
    id[24..32].copy_from_slice(&(task_index.wrapping_mul(97)).to_le_bytes());
    id
}

#[derive(Clone)]
struct XorShift64 {
    state: u64,
}

impl XorShift64 {
    fn new(seed: u64) -> Self {
        let state = if seed == 0 {
            0x9e37_79b9_7f4a_7c15u64
        } else {
            seed
        };
        XorShift64 { state }
    }

    fn next_u64(&mut self) -> u64 {
        let mut x = self.state;
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        self.state = x;
        x
    }

    fn gen_bool_bps(&mut self, bps: u16) -> bool {
        self.gen_range_u64(0, 10_000) < bps as u64
    }

    fn gen_range_u64(&mut self, low: u64, high: u64) -> u64 {
        debug_assert!(high > low, "invalid range");
        let span = high - low;
        low + (self.next_u64() % span)
    }

    fn gen_range_usize(&mut self, low: usize, high: usize) -> usize {
        debug_assert!(high > low, "invalid range");
        let span = (high - low) as u64;
        low + (self.next_u64() % span) as usize
    }

    fn gen_range_u8(&mut self, low: u8, high: u8) -> u8 {
        debug_assert!(high > low, "invalid range");
        let span = (high - low) as u64;
        low + (self.next_u64() % span) as u8
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_attack_strategy_count() {
        assert_eq!(ALL_ATTACK_STRATEGIES.len(), H01_ATTACK_STRATEGY_COUNT);
        assert_eq!(H01_ATTACK_STRATEGY_COUNT, 10);
    }

    #[test]
    fn test_monte_carlo_resilience_at_30_percent_malicious() {
        let config = MonteCarloConfig {
            malicious_ratio_bps: 3_000,
            ..MonteCarloConfig::default()
        };

        let report = run_h01_monte_carlo(config).expect("monte carlo should run");

        assert!(
            report.is_resilient(),
            "expected resilient report, collapsed_strategies={}",
            report.collapsed_strategies()
        );

        for outcome in report.outcomes {
            assert!(
                outcome.honest_reward_share_bps >= 5_500,
                "{} honest share below floor: {}",
                outcome.strategy.name(),
                outcome.honest_reward_share_bps
            );
            assert!(
                outcome.acceptance_rate_bps >= 6_000,
                "{} acceptance below floor: {}",
                outcome.strategy.name(),
                outcome.acceptance_rate_bps
            );
        }
    }
}
