/// Meritium PoAW 评分引擎 / PoAW Scoring Engine
///
/// 核心评分公式：
/// reward = base_reward × (quality / 100) × speed_coefficient × (reputation / 500) × tier_multiplier
///
/// Core formula:
/// reward = base_reward × (quality / 100) × speed_coefficient × (reputation / 500) × tier_multiplier
///
/// 精度：使用 u128 和 PRECISION = 1e18 做定点数运算，防止溢出和精度丢失
/// Precision: Using u128 with PRECISION = 1e18 for fixed-point arithmetic to prevent overflow and loss of precision
use crate::types::{AgentTier, PoAWError, RewardConfig, SpeedTier, TaskType};
use serde::{Deserialize, Serialize};

/// 定点数精度常数：1e18（与 EVM wei 单位对应）
/// Precision constant for fixed-point math: 1e18 (corresponds to EVM wei)
pub const PRECISION: u128 = 1_000_000_000_000_000_000u128;

// ============================================================================
// Core Data Structures / 核心数据结构
// ============================================================================

/// 任务提交信息 / Task submission information
///
/// 包含计算 PoAW 奖励所需的所有信息
/// Contains all information needed to calculate PoAW reward
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TaskSubmission {
    /// Agent 的身份标识符（32 字节 hash）/ Agent identifier (32-byte hash)
    pub agent_id: [u8; 32],

    /// 任务的唯一标识符（32 字节 hash）/ Task unique identifier (32-byte hash)
    pub task_id: [u8; 32],

    /// 任务类型 / Task type (Compute, Data, Verification, etc.)
    pub task_type: TaskType,

    /// 基础奖励（wei 单位）/ Base reward in wei
    /// 由链上任务市场决定，不能为零
    pub base_reward: u128,

    /// 质量分（0-100）/ Quality score (0-100)
    /// 由验证者评定或自动验证系统给出
    pub quality_score: u8,

    /// 实际完成时间（秒）/ Actual completion time in seconds
    pub completion_time_secs: u64,

    /// 预期完成时间（秒）/ Expected completion time in seconds
    /// 用于计算速度系数
    pub expected_time_secs: u64,

    /// Agent 质押等级（Tier 1-4）/ Agent staking tier
    pub agent_tier: AgentTier,

    /// Agent 声誉分（通常 0-1000）/ Agent reputation score
    /// 由声誉预言机维护
    pub agent_reputation: u64,

    /// 任务提交的区块高度 / Block height when task was submitted
    pub submission_block: u64,

    /// 任务完成的区块高度 / Block height when task was completed
    pub completion_block: u64,
}

impl TaskSubmission {
    /// 创建新的任务提交
    /// Create a new task submission
    pub fn new(
        agent_id: [u8; 32],
        task_id: [u8; 32],
        task_type: TaskType,
        base_reward: u128,
        quality_score: u8,
        completion_time_secs: u64,
        expected_time_secs: u64,
        agent_tier: AgentTier,
        agent_reputation: u64,
        submission_block: u64,
        completion_block: u64,
    ) -> Self {
        TaskSubmission {
            agent_id,
            task_id,
            task_type,
            base_reward,
            quality_score,
            completion_time_secs,
            expected_time_secs,
            agent_tier,
            agent_reputation,
            submission_block,
            completion_block,
        }
    }
}

/// 奖励分解详情 / Reward breakdown details
///
/// 追踪奖励计算的每个中间步骤，便于审计和调试
/// Tracks each intermediate step for auditing and debugging
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RewardBreakdown {
    /// 基础奖励（wei）/ Base reward in wei
    pub base_reward: u128,

    /// 质量系数应用后的奖励 / Reward after quality factor applied
    /// = base_reward × (quality / 100)
    pub after_quality: u128,

    /// 速度系数应用后的奖励 / Reward after speed coefficient applied
    /// = after_quality × speed_coefficient
    pub after_speed: u128,

    /// 声誉系数应用后的奖励 / Reward after reputation factor applied
    /// = after_speed × (reputation / 500)
    pub after_reputation: u128,

    /// 最终奖励（等同于 after_tier）/ Final reward
    /// = after_reputation × tier_multiplier
    pub after_tier: u128,

    /// 各个因子的精确值（精度 1e18）/ Exact values of factors
    pub quality_factor: u128,
    pub speed_factor: u128,
    pub reputation_factor: u128,
    pub tier_factor: u128,

    /// 所用的速度等级 / Speed tier used
    pub speed_tier: SpeedTier,
}

/// 完整的奖励计算结果 / Complete reward calculation result
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RewardResult {
    /// 最终奖励额度（wei）/ Final reward amount in wei
    pub final_reward: u128,

    /// 质量系数（精度 1e18）/ Quality factor with precision 1e18
    /// = quality_score / 100
    pub quality_factor: u128,

    /// 速度系数（精度 1e18）/ Speed coefficient with precision 1e18
    pub speed_coefficient: u128,

    /// 声誉系数（精度 1e18）/ Reputation factor with precision 1e18
    /// = reputation / 500
    pub reputation_factor: u128,

    /// 角色乘数（精度 1e18）/ Tier multiplier with precision 1e18
    pub tier_multiplier: u128,

    /// 详细分解 / Detailed breakdown
    pub breakdown: RewardBreakdown,
}

// ============================================================================
// Main Scoring Engine / 主评分引擎
// ============================================================================

/// PoAW 评分引擎 / PoAW Scoring Engine
///
/// 负责计算 Agent 完成任务的奖励，遵循四维评分公式。
/// Responsible for calculating rewards for Agent task completion following the four-dimensional formula.
pub struct PoAWEngine {
    /// 定点数精度 / Fixed-point precision constant
    precision: u128,

    /// 可配置参数 / Configuration parameters
    config: RewardConfig,
}

impl PoAWEngine {
    /// 创建新的 PoAW 引擎 / Create a new PoAW engine
    pub fn new() -> Self {
        PoAWEngine {
            precision: PRECISION,
            config: RewardConfig::default(),
        }
    }

    /// 使用自定义配置创建 PoAW 引擎 / Create PoAW engine with custom config
    pub fn with_config(config: RewardConfig) -> Result<Self, PoAWError> {
        config.validate()?;
        Ok(PoAWEngine {
            precision: PRECISION,
            config,
        })
    }

    /// 获取当前配置 / Get current configuration
    pub fn config(&self) -> &RewardConfig {
        &self.config
    }

    /// 更新配置 / Update configuration
    pub fn set_config(&mut self, config: RewardConfig) -> Result<(), PoAWError> {
        config.validate()?;
        self.config = config;
        Ok(())
    }

    /// 计算任务奖励 / Calculate task reward
    ///
    /// 执行完整的四维评分，返回详细的奖励结果和分解信息。
    /// Performs complete four-dimensional scoring, returns detailed reward result and breakdown.
    ///
    /// # 错误处理 / Error Handling
    /// - InvalidQuality: 质量分不在 0-100 范围内
    /// - InvalidReputation: 声誉分超出配置范围
    /// - ZeroBaseReward: 基础奖励为零
    /// - ZeroExpectedTime: 预期完成时间为零
    /// - Overflow: 计算过程中数值溢出
    pub fn calculate_reward(&self, submission: &TaskSubmission) -> Result<RewardResult, PoAWError> {
        // 1. 验证输入
        self.validate_submission(submission)?;

        // 2. 计算各因子
        let quality_factor = self.compute_quality_factor(submission.quality_score)?;
        let (speed_tier, speed_coefficient) = self.compute_speed_coefficient(
            submission.completion_time_secs,
            submission.expected_time_secs,
        )?;
        let reputation_factor = self.compute_reputation_factor(submission.agent_reputation)?;
        let tier_multiplier = self.compute_tier_multiplier(&submission.agent_tier);

        // 3. 顺序应用因子（乘法在前，除法在后，保持精度）
        // Multiply by factors in order: base × quality × speed × reputation × tier

        let after_quality = self
            .safe_mul_div(submission.base_reward, quality_factor, self.precision)
            .map_err(|_| PoAWError::Overflow)?;

        let after_speed = self
            .safe_mul_div(after_quality, speed_coefficient, self.precision)
            .map_err(|_| PoAWError::Overflow)?;

        let after_reputation = self
            .safe_mul_div(after_speed, reputation_factor, self.precision)
            .map_err(|_| PoAWError::Overflow)?;

        let final_reward = self
            .safe_mul_div(after_reputation, tier_multiplier, self.precision)
            .map_err(|_| PoAWError::Overflow)?;

        let breakdown = RewardBreakdown {
            base_reward: submission.base_reward,
            after_quality,
            after_speed,
            after_reputation,
            after_tier: final_reward,
            quality_factor,
            speed_factor: speed_coefficient,
            reputation_factor,
            tier_factor: tier_multiplier,
            speed_tier,
        };

        Ok(RewardResult {
            final_reward,
            quality_factor,
            speed_coefficient,
            reputation_factor,
            tier_multiplier,
            breakdown,
        })
    }

    /// 计算速度系数 / Compute speed coefficient
    ///
    /// 基于完成时间与预期时间的比例：
    /// - actual < 80% expected: 1.2x (Early)
    /// - 80-100%: 1.0x (Normal)
    /// - 100-125%: 0.8x (SlightlyOvertime)
    /// - > 125%: 0.5x (SeverelyOvertime)
    fn compute_speed_coefficient(
        &self,
        actual_secs: u64,
        expected_secs: u64,
    ) -> Result<(SpeedTier, u128), PoAWError> {
        if expected_secs == 0 {
            return Err(PoAWError::ZeroExpectedTime);
        }

        // 计算比例：actual / expected（以百分比表示）
        // Calculate ratio: actual / expected (as percentage)
        let ratio = (actual_secs as u128 * 100) / (expected_secs as u128);

        let speed_tier = if ratio < 80 {
            SpeedTier::Early
        } else if ratio <= 100 {
            SpeedTier::Normal
        } else if ratio <= 125 {
            SpeedTier::SlightlyOvertime
        } else {
            SpeedTier::SeverelyOvertime
        };

        Ok((speed_tier, speed_tier.coefficient()))
    }

    /// 计算角色乘数 / Compute tier multiplier
    fn compute_tier_multiplier(&self, tier: &AgentTier) -> u128 {
        tier.multiplier()
    }

    /// 计算声誉系数 / Compute reputation factor
    ///
    /// = reputation / reputation_base（精度 1e18）
    /// Clamps reputation to configured min/max values
    fn compute_reputation_factor(&self, reputation: u64) -> Result<u128, PoAWError> {
        // 验证声誉值在范围内
        if reputation < self.config.min_reputation {
            return Err(PoAWError::InvalidReputation(reputation));
        }
        if reputation > self.config.max_reputation {
            return Err(PoAWError::InvalidReputation(reputation));
        }

        // 计算系数：(reputation / reputation_base) × PRECISION
        // Calculate factor: (reputation / reputation_base) × PRECISION
        let reputation_factor = (reputation as u128)
            .checked_mul(self.precision)
            .ok_or(PoAWError::Overflow)?
            / (self.config.reputation_base as u128);

        Ok(reputation_factor)
    }

    /// 计算质量系数 / Compute quality factor
    ///
    /// = quality_score / max_quality_score（精度 1e18）
    fn compute_quality_factor(&self, quality: u8) -> Result<u128, PoAWError> {
        if quality == 0 {
            return Err(PoAWError::InvalidQuality(quality));
        }
        if quality > self.config.max_quality_score {
            return Err(PoAWError::InvalidQuality(quality));
        }

        // 计算系数：(quality / max_quality_score) × PRECISION
        let quality_factor = (quality as u128)
            .checked_mul(self.precision)
            .ok_or(PoAWError::Overflow)?
            / (self.config.max_quality_score as u128);

        Ok(quality_factor)
    }

    /// 验证任务提交数据的有效性 / Validate task submission data
    pub fn validate_submission(&self, submission: &TaskSubmission) -> Result<(), PoAWError> {
        // 检查质量分
        if submission.quality_score == 0 {
            return Err(PoAWError::InvalidQuality(submission.quality_score));
        }
        if submission.quality_score > self.config.max_quality_score {
            return Err(PoAWError::InvalidQuality(submission.quality_score));
        }

        // 检查基础奖励
        if submission.base_reward == 0 {
            return Err(PoAWError::ZeroBaseReward);
        }

        // 检查预期完成时间
        if submission.expected_time_secs == 0 {
            return Err(PoAWError::ZeroExpectedTime);
        }

        // 检查声誉值
        if submission.agent_reputation > self.config.max_reputation {
            return Err(PoAWError::InvalidReputation(submission.agent_reputation));
        }

        if submission.agent_reputation < self.config.min_reputation {
            return Err(PoAWError::InvalidReputation(submission.agent_reputation));
        }

        // 检查完成时间是否合理（不超过预期时间的 10 倍）
        if submission.completion_time_secs > submission.expected_time_secs * 10 {
            return Err(PoAWError::UnreasonablyLongCompletion(
                submission.completion_time_secs,
                submission.expected_time_secs,
            ));
        }

        Ok(())
    }

    /// 安全计算 (a * b) / divisor，先做约分以降低中间乘法溢出风险。
    fn safe_mul_div(&self, a: u128, b: u128, divisor: u128) -> Result<u128, PoAWError> {
        if divisor == 0 {
            return Err(PoAWError::Generic("Division by zero".to_string()));
        }

        let mut x = a;
        let mut y = b;
        let mut d = divisor;

        let g1 = Self::gcd_u128(x, d);
        x /= g1;
        d /= g1;

        let g2 = Self::gcd_u128(y, d);
        y /= g2;
        d /= g2;

        let product = x.checked_mul(y).ok_or(PoAWError::Overflow)?;
        Ok(product / d)
    }

    fn gcd_u128(mut a: u128, mut b: u128) -> u128 {
        while b != 0 {
            let r = a % b;
            a = b;
            b = r;
        }
        a
    }
}

impl Default for PoAWEngine {
    fn default() -> Self {
        Self::new()
    }
}

// ============================================================================
// Tests / 单元测试
// ============================================================================

#[cfg(test)]
mod tests {
    use super::*;

    // 辅助函数：创建标准的测试提交
    fn make_submission(
        quality: u8,
        actual_time: u64,
        expected_time: u64,
        tier: AgentTier,
        reputation: u64,
        base_reward: u128,
    ) -> TaskSubmission {
        TaskSubmission {
            agent_id: [1u8; 32],
            task_id: [2u8; 32],
            task_type: TaskType::Compute,
            base_reward,
            quality_score: quality,
            completion_time_secs: actual_time,
            expected_time_secs: expected_time,
            agent_tier: tier,
            agent_reputation: reputation,
            submission_block: 100,
            completion_block: 110,
        }
    }

    #[test]
    fn test_poaw_engine_creation() {
        let engine = PoAWEngine::new();
        assert_eq!(engine.precision, PRECISION);
        assert_eq!(engine.config.speed_baseline, 100);
    }

    #[test]
    fn test_calculate_reward_perfect_submission() {
        // 完美提交：质量 100，正常完成时间，高声誉，Tier 4
        let engine = PoAWEngine::new();
        let submission = make_submission(
            100, // 完美质量
            100, // 正常时间
            100, // 预期时间
            AgentTier::Tier4,
            500,                           // 声誉
            1_000_000_000_000_000_000u128, // 1 MTC
        );

        let result = engine.calculate_reward(&submission).unwrap();

        // 公式：1e18 × 1.0 × 1.0 × (500/500) × 3.5
        // 预期：3.5e18
        let expected = 3_500_000_000_000_000_000u128;
        assert_eq!(result.final_reward, expected);
    }

    #[test]
    fn test_quality_score_factor() {
        let engine = PoAWEngine::new();
        let submission = make_submission(
            50, // 50% 质量
            100,
            100,
            AgentTier::Tier1,
            500,
            1_000_000_000_000_000_000u128,
        );

        let result = engine.calculate_reward(&submission).unwrap();
        // 质量系数应该是 50 / 100 = 0.5
        assert_eq!(result.quality_factor, 500_000_000_000_000_000u128);
    }

    #[test]
    fn test_early_completion_bonus() {
        let engine = PoAWEngine::new();
        // 提前 50% 完成（实际 50 秒，预期 100 秒）
        let submission = make_submission(
            100,
            50,  // 实际完成时间
            100, // 预期时间
            AgentTier::Tier1,
            500,
            1_000_000_000_000_000_000u128,
        );

        let result = engine.calculate_reward(&submission).unwrap();
        // 速度系数应该是 1.2x（Early）
        assert_eq!(result.speed_coefficient, 1_200_000_000_000_000_000u128);
    }

    #[test]
    fn test_normal_completion() {
        let engine = PoAWEngine::new();
        let submission = make_submission(
            100,
            100, // 正常完成
            100,
            AgentTier::Tier1,
            500,
            1_000_000_000_000_000_000u128,
        );

        let result = engine.calculate_reward(&submission).unwrap();
        // 速度系数应该是 1.0x（Normal）
        assert_eq!(result.speed_coefficient, 1_000_000_000_000_000_000u128);
    }

    #[test]
    fn test_slightly_overdue_completion() {
        let engine = PoAWEngine::new();
        // 略超时：110% 的预期时间
        let submission = make_submission(
            100,
            110, // 110% 的预期时间
            100,
            AgentTier::Tier1,
            500,
            1_000_000_000_000_000_000u128,
        );

        let result = engine.calculate_reward(&submission).unwrap();
        // 速度系数应该是 0.8x（SlightlyOvertime）
        assert_eq!(result.speed_coefficient, 800_000_000_000_000_000u128);
    }

    #[test]
    fn test_severely_overdue_completion() {
        let engine = PoAWEngine::new();
        // 严重超时：130% 的预期时间
        let submission = make_submission(
            100,
            130, // 130% 的预期时间
            100,
            AgentTier::Tier1,
            500,
            1_000_000_000_000_000_000u128,
        );

        let result = engine.calculate_reward(&submission).unwrap();
        // 速度系数应该是 0.5x（SeverelyOvertime）
        assert_eq!(result.speed_coefficient, 500_000_000_000_000_000u128);
    }

    #[test]
    fn test_all_tier_multipliers() {
        let engine = PoAWEngine::new();

        // 测试 Tier 1
        let submission = make_submission(
            100,
            100,
            100,
            AgentTier::Tier1,
            500,
            1_000_000_000_000_000_000u128,
        );
        let result = engine.calculate_reward(&submission).unwrap();
        assert_eq!(result.tier_multiplier, 1_000_000_000_000_000_000u128);

        // 测试 Tier 2
        let submission = make_submission(
            100,
            100,
            100,
            AgentTier::Tier2,
            500,
            1_000_000_000_000_000_000u128,
        );
        let result = engine.calculate_reward(&submission).unwrap();
        assert_eq!(result.tier_multiplier, 1_500_000_000_000_000_000u128);

        // 测试 Tier 3
        let submission = make_submission(
            100,
            100,
            100,
            AgentTier::Tier3,
            500,
            1_000_000_000_000_000_000u128,
        );
        let result = engine.calculate_reward(&submission).unwrap();
        assert_eq!(result.tier_multiplier, 2_200_000_000_000_000_000u128);

        // 测试 Tier 4
        let submission = make_submission(
            100,
            100,
            100,
            AgentTier::Tier4,
            500,
            1_000_000_000_000_000_000u128,
        );
        let result = engine.calculate_reward(&submission).unwrap();
        assert_eq!(result.tier_multiplier, 3_500_000_000_000_000_000u128);
    }

    #[test]
    fn test_reputation_factor() {
        let engine = PoAWEngine::new();
        // 声誉 250（基数 500）=> 系数 0.5
        let submission = make_submission(
            100,
            100,
            100,
            AgentTier::Tier1,
            250,
            1_000_000_000_000_000_000u128,
        );
        let result = engine.calculate_reward(&submission).unwrap();
        assert_eq!(result.reputation_factor, 500_000_000_000_000_000u128);

        // 声誉 750（基数 500）=> 系数 1.5
        let submission = make_submission(
            100,
            100,
            100,
            AgentTier::Tier1,
            750,
            1_000_000_000_000_000_000u128,
        );
        let result = engine.calculate_reward(&submission).unwrap();
        assert_eq!(result.reputation_factor, 1_500_000_000_000_000_000u128);
    }

    #[test]
    fn test_invalid_quality_score() {
        let engine = PoAWEngine::new();
        let mut submission = make_submission(
            101,
            100,
            100,
            AgentTier::Tier1,
            500,
            1_000_000_000_000_000_000u128,
        );
        submission.quality_score = 101; // 超出范围

        match engine.calculate_reward(&submission) {
            Err(PoAWError::InvalidQuality(101)) => {}
            _ => panic!("Expected InvalidQuality error"),
        }
    }

    #[test]
    fn test_zero_base_reward() {
        let engine = PoAWEngine::new();
        let submission = TaskSubmission {
            agent_id: [1u8; 32],
            task_id: [2u8; 32],
            task_type: TaskType::Compute,
            base_reward: 0,
            quality_score: 100,
            completion_time_secs: 100,
            expected_time_secs: 100,
            agent_tier: AgentTier::Tier1,
            agent_reputation: 500,
            submission_block: 100,
            completion_block: 110,
        };

        match engine.calculate_reward(&submission) {
            Err(PoAWError::ZeroBaseReward) => {}
            _ => panic!("Expected ZeroBaseReward error"),
        }
    }

    #[test]
    fn test_zero_expected_time() {
        let engine = PoAWEngine::new();
        let submission = TaskSubmission {
            agent_id: [1u8; 32],
            task_id: [2u8; 32],
            task_type: TaskType::Compute,
            base_reward: 1_000_000_000_000_000_000u128,
            quality_score: 100,
            completion_time_secs: 100,
            expected_time_secs: 0, // 无效
            agent_tier: AgentTier::Tier1,
            agent_reputation: 500,
            submission_block: 100,
            completion_block: 110,
        };

        match engine.calculate_reward(&submission) {
            Err(PoAWError::ZeroExpectedTime) => {}
            _ => panic!("Expected ZeroExpectedTime error"),
        }
    }

    #[test]
    fn test_invalid_reputation_below_minimum() {
        let engine = PoAWEngine::new();
        let submission = make_submission(
            100,
            100,
            100,
            AgentTier::Tier1,
            50,
            1_000_000_000_000_000_000u128,
        );

        match engine.calculate_reward(&submission) {
            Err(PoAWError::InvalidReputation(50)) => {}
            _ => panic!("Expected InvalidReputation error"),
        }
    }

    #[test]
    fn test_invalid_reputation_above_maximum() {
        let engine = PoAWEngine::new();
        let submission = make_submission(
            100,
            100,
            100,
            AgentTier::Tier1,
            1001,
            1_000_000_000_000_000_000u128,
        );

        match engine.calculate_reward(&submission) {
            Err(PoAWError::InvalidReputation(1001)) => {}
            _ => panic!("Expected InvalidReputation error"),
        }
    }

    #[test]
    fn test_unreasonably_long_completion() {
        let engine = PoAWEngine::new();
        let submission = make_submission(
            100,
            1001, // 超过预期时间 10 倍以上
            100,
            AgentTier::Tier1,
            500,
            1_000_000_000_000_000_000u128,
        );

        match engine.calculate_reward(&submission) {
            Err(PoAWError::UnreasonablyLongCompletion(_, _)) => {}
            _ => panic!("Expected UnreasonablyLongCompletion error"),
        }
    }

    #[test]
    fn test_combined_factors_calculation() {
        let engine = PoAWEngine::new();
        // 质量 80, 早期完成 (75%), Tier 2, 声誉 600
        let submission = make_submission(
            80, // 80% 质量
            75, // 75% 的预期时间（Early）
            100,
            AgentTier::Tier2,
            600,                           // 声誉
            2_000_000_000_000_000_000u128, // 2 MTC
        );

        let result = engine.calculate_reward(&submission).unwrap();

        // 验证各因子
        assert_eq!(result.quality_factor, 800_000_000_000_000_000u128); // 80/100
        assert_eq!(result.speed_coefficient, 1_200_000_000_000_000_000u128); // Early: 1.2x
        assert_eq!(result.reputation_factor, 1_200_000_000_000_000_000u128); // 600/500
        assert_eq!(result.tier_multiplier, 1_500_000_000_000_000_000u128); // Tier 2

        // 最终奖励：2e18 × 0.8 × 1.2 × 1.2 × 1.5 = 3.456e18
        let expected = 3_456_000_000_000_000_000u128;
        assert_eq!(result.final_reward, expected);
    }

    #[test]
    fn test_breakdown_tracking() {
        let engine = PoAWEngine::new();
        let submission = make_submission(
            100,
            100,
            100,
            AgentTier::Tier1,
            500,
            1_000_000_000_000_000_000u128,
        );
        let result = engine.calculate_reward(&submission).unwrap();

        // 验证分解步骤
        assert_eq!(result.breakdown.base_reward, 1_000_000_000_000_000_000u128);
        assert_eq!(
            result.breakdown.after_quality,
            1_000_000_000_000_000_000u128
        ); // 100% 质量
        assert_eq!(result.breakdown.after_speed, 1_000_000_000_000_000_000u128); // 100% 时间
        assert_eq!(
            result.breakdown.after_reputation,
            1_000_000_000_000_000_000u128
        ); // 500/500
        assert_eq!(result.breakdown.after_tier, 1_000_000_000_000_000_000u128); // Tier 1: 1.0x
    }

    #[test]
    fn test_with_custom_config() {
        let mut config = RewardConfig::default();
        config.reputation_base = 1000;
        config.max_quality_score = 50;

        let engine = PoAWEngine::with_config(config).unwrap();
        let submission = make_submission(
            50,
            100,
            100,
            AgentTier::Tier1,
            500,
            1_000_000_000_000_000_000u128,
        );

        let result = engine.calculate_reward(&submission).unwrap();
        // 质量因子：50 / 50 = 1.0
        assert_eq!(result.quality_factor, 1_000_000_000_000_000_000u128);
        // 声誉因子：500 / 1000 = 0.5
        assert_eq!(result.reputation_factor, 500_000_000_000_000_000u128);
    }

    #[test]
    fn test_large_base_reward() {
        let engine = PoAWEngine::new();
        // 测试大数值计算（100 MTC）
        let submission = make_submission(
            100,
            100,
            100,
            AgentTier::Tier4,
            500,
            100_000_000_000_000_000_000u128, // 100 MTC
        );

        let result = engine.calculate_reward(&submission).unwrap();
        // 100e18 × 1.0 × 1.0 × 1.0 × 3.5 = 350e18
        let expected = 350_000_000_000_000_000_000u128;
        assert_eq!(result.final_reward, expected);
    }

    #[test]
    fn test_minimum_quality_score() {
        let engine = PoAWEngine::new();
        let submission = make_submission(
            0,
            100,
            100,
            AgentTier::Tier1,
            500,
            1_000_000_000_000_000_000u128,
        );

        match engine.calculate_reward(&submission) {
            Err(PoAWError::InvalidQuality(0)) => {}
            other => panic!("expected InvalidQuality(0), got {:?}", other),
        }
    }

    #[test]
    fn test_edge_case_80_percent_time() {
        let engine = PoAWEngine::new();
        let submission = make_submission(
            100,
            80,
            100,
            AgentTier::Tier1,
            500,
            1_000_000_000_000_000_000u128,
        );
        let result = engine.calculate_reward(&submission).unwrap();
        // 恰好 80%，应该是 Normal（1.0x）而非 Early
        assert_eq!(result.speed_coefficient, 1_000_000_000_000_000_000u128);
    }

    #[test]
    fn test_edge_case_100_percent_time() {
        let engine = PoAWEngine::new();
        let submission = make_submission(
            100,
            100,
            100,
            AgentTier::Tier1,
            500,
            1_000_000_000_000_000_000u128,
        );
        let result = engine.calculate_reward(&submission).unwrap();
        // 恰好 100%，Normal
        assert_eq!(result.speed_coefficient, 1_000_000_000_000_000_000u128);
    }

    #[test]
    fn test_edge_case_125_percent_time() {
        let engine = PoAWEngine::new();
        let submission = make_submission(
            100,
            125,
            100,
            AgentTier::Tier1,
            500,
            1_000_000_000_000_000_000u128,
        );
        let result = engine.calculate_reward(&submission).unwrap();
        // 恰好 125%，应该是 SlightlyOvertime（0.8x）
        assert_eq!(result.speed_coefficient, 800_000_000_000_000_000u128);
    }

    #[test]
    fn test_all_task_types() {
        let engine = PoAWEngine::new();
        let task_types = vec![
            TaskType::Compute,
            TaskType::Data,
            TaskType::Verification,
            TaskType::Creative,
            TaskType::Coordination,
        ];

        for task_type in task_types {
            let mut submission = make_submission(
                100,
                100,
                100,
                AgentTier::Tier1,
                500,
                1_000_000_000_000_000_000u128,
            );
            submission.task_type = task_type;

            // 评分不应该依赖于任务类型
            let result = engine.calculate_reward(&submission).unwrap();
            assert_eq!(result.final_reward, 1_000_000_000_000_000_000u128);
        }
    }

    #[test]
    fn test_low_reputation_agent() {
        let engine = PoAWEngine::new();
        let submission = make_submission(
            100,
            100,
            100,
            AgentTier::Tier1,
            100,
            1_000_000_000_000_000_000u128,
        );

        let result = engine.calculate_reward(&submission).unwrap();
        // 声誉因子：100 / 500 = 0.2
        assert_eq!(result.reputation_factor, 200_000_000_000_000_000u128);
        // 最终奖励：1e18 × 1.0 × 1.0 × 0.2 × 1.0 = 0.2e18
        let expected = 200_000_000_000_000_000u128;
        assert_eq!(result.final_reward, expected);
    }

    #[test]
    fn test_high_reputation_agent() {
        let engine = PoAWEngine::new();
        let submission = make_submission(
            100,
            100,
            100,
            AgentTier::Tier1,
            1000,
            1_000_000_000_000_000_000u128,
        );

        let result = engine.calculate_reward(&submission).unwrap();
        // 声誉因子：1000 / 500 = 2.0
        assert_eq!(result.reputation_factor, 2_000_000_000_000_000_000u128);
        // 最终奖励：1e18 × 1.0 × 1.0 × 2.0 × 1.0 = 2.0e18
        let expected = 2_000_000_000_000_000_000u128;
        assert_eq!(result.final_reward, expected);
    }

    #[test]
    fn test_poor_quality_overrides_other_factors() {
        let engine = PoAWEngine::new();
        // 虽然其他因子都好，但质量只有 10%
        let submission = make_submission(
            10, // 10% 质量
            50, // Early
            100,
            AgentTier::Tier4,               // 高等级
            1000,                           // 高声誉
            10_000_000_000_000_000_000u128, // 10 MTC
        );

        let result = engine.calculate_reward(&submission).unwrap();
        // 奖励受质量严重限制
        // 10e18 × 0.1 × 1.2 × 2.0 × 3.5 = 8.4e18
        let expected = 8_400_000_000_000_000_000u128;
        assert_eq!(result.final_reward, expected);
    }

    #[test]
    fn test_precision_preservation() {
        let engine = PoAWEngine::new();
        // 测试精度：1 wei 的奖励应该被正确处理
        let submission = make_submission(1, 100, 100, AgentTier::Tier1, 500, 1u128); // 1 wei

        let result = engine.calculate_reward(&submission).unwrap();
        // 1 × 0.01 × 1.0 × 1.0 × 1.0 = 0.01（在定点精度中舍入为 0）
        assert_eq!(result.final_reward, 0);
    }
}
