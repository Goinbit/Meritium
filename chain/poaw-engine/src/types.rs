/// Meritium PoAW 类型定义 / Type Definitions
///
/// 定义 PoAW 评分引擎的所有核心类型，包括任务类型、Agent 等级、错误处理等。
/// Define all core types for PoAW scoring engine, including task types, agent tiers, error handling.
use serde::{Deserialize, Serialize};
use thiserror::Error;

// ============================================================================
// Task Type / 任务类型
// ============================================================================

/// PoAW 支持的五种任务类型 / Five task types supported by PoAW
///
/// - Compute: 计算密集型任务，奖励基于算力贡献
/// - Data: 数据标注/清洗任务，奖励固定
/// - Verification: 交叉验证其他 Agent 结果，奖励固定
/// - Creative: 创意类任务（生成、翻译等），奖励基于质量评分
/// - Coordination: 多 Agent 任务编排/协调，奖励固定
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Hash)]
pub enum TaskType {
    /// Compute-intensive task, reward based on computational contribution
    Compute,
    /// Data annotation/cleaning, fixed reward
    Data,
    /// Cross-verification of other agents' results, fixed reward
    Verification,
    /// Creative task (generation, translation), quality-driven reward
    Creative,
    /// Multi-agent task orchestration, fixed reward
    Coordination,
}

impl TaskType {
    /// 获取任务类型的人类可读名称 / Get human-readable task type name
    pub fn name(&self) -> &'static str {
        match self {
            TaskType::Compute => "Compute",
            TaskType::Data => "Data",
            TaskType::Verification => "Verification",
            TaskType::Creative => "Creative",
            TaskType::Coordination => "Coordination",
        }
    }
}

// ============================================================================
// Agent Tier / Agent 等级
// ============================================================================

/// Agent 质押等级（1-4 级）/ Agent Staking Tier (Tier 1-4)
///
/// 每个等级对应最低质押要求和对应的乘数。
/// Each tier has corresponding staking requirement and multiplier.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Ord, PartialOrd)]
pub enum AgentTier {
    /// Tier 1: 500 MTC, multiplier 1.0x
    Tier1,
    /// Tier 2: 2,000 MTC, multiplier 1.5x
    Tier2,
    /// Tier 3: 5,000 MTC, multiplier 2.2x
    Tier3,
    /// Tier 4: 15,000 MTC, multiplier 3.5x
    Tier4,
}

impl AgentTier {
    /// 获取该等级的最低质押要求（wei 单位）/ Get minimum staking requirement in wei
    /// 假设 1 MTC = 1e18 wei
    /// Assuming 1 MTC = 1e18 wei
    pub fn staking_requirement(&self) -> u128 {
        match self {
            AgentTier::Tier1 => 500 * 1_000_000_000_000_000_000u128, // 500 MTC
            AgentTier::Tier2 => 2_000 * 1_000_000_000_000_000_000u128, // 2000 MTC
            AgentTier::Tier3 => 5_000 * 1_000_000_000_000_000_000u128, // 5000 MTC
            AgentTier::Tier4 => 15_000 * 1_000_000_000_000_000_000u128, // 15000 MTC
        }
    }

    /// 获取该等级的角色乘数（精度 1e18）/ Get tier multiplier with precision 1e18
    pub fn multiplier(&self) -> u128 {
        match self {
            AgentTier::Tier1 => 1_000_000_000_000_000_000u128, // 1.0x
            AgentTier::Tier2 => 1_500_000_000_000_000_000u128, // 1.5x
            AgentTier::Tier3 => 2_200_000_000_000_000_000u128, // 2.2x
            AgentTier::Tier4 => 3_500_000_000_000_000_000u128, // 3.5x
        }
    }

    /// 从数字（1-4）获取对应的等级 / Get tier from number (1-4)
    pub fn from_number(n: u8) -> Result<Self, PoAWError> {
        match n {
            1 => Ok(AgentTier::Tier1),
            2 => Ok(AgentTier::Tier2),
            3 => Ok(AgentTier::Tier3),
            4 => Ok(AgentTier::Tier4),
            _ => Err(PoAWError::InvalidTier(n)),
        }
    }

    /// 转换为数字表示 / Convert to numeric representation
    pub fn as_number(&self) -> u8 {
        match self {
            AgentTier::Tier1 => 1,
            AgentTier::Tier2 => 2,
            AgentTier::Tier3 => 3,
            AgentTier::Tier4 => 4,
        }
    }
}

// ============================================================================
// Speed Tier / 速度等级
// ============================================================================

/// 任务完成速度等级 / Task completion speed tier
///
/// 根据实际完成时间与预期完成时间的关系判断：
/// - Early: 完成时间 < 预期时间的 80%
/// - Normal: 80% ~ 100%（含）
/// - SlightlyOvertime: > 100% 且 <= 125%
/// - SeverelyOvertime: > 125%
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum SpeedTier {
    /// Early: < 80% of expected time, coefficient 1.2x
    Early,
    /// Normal: 80-100% of expected time, coefficient 1.0x
    Normal,
    /// Slightly overdue: 100-125% of expected time, coefficient 0.8x
    SlightlyOvertime,
    /// Severely overdue: > 125% of expected time, coefficient 0.5x
    SeverelyOvertime,
}

impl SpeedTier {
    /// 获取速度等级对应的系数（精度 1e18）/ Get speed coefficient with precision 1e18
    pub fn coefficient(&self) -> u128 {
        match self {
            SpeedTier::Early => 1_200_000_000_000_000_000u128, // 1.2x
            SpeedTier::Normal => 1_000_000_000_000_000_000u128, // 1.0x
            SpeedTier::SlightlyOvertime => 800_000_000_000_000_000u128, // 0.8x
            SpeedTier::SeverelyOvertime => 500_000_000_000_000_000u128, // 0.5x
        }
    }
}

// ============================================================================
// Verification Status / 验证状态
// ============================================================================

/// 任务验证状态 / Task verification status
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum VerificationStatus {
    /// 等待验证 / Awaiting verification
    Pending,
    /// 验证通过 / Verification passed
    Approved,
    /// 验证未通过 / Verification failed
    Rejected,
    /// 验证流程中止（如验证者不足）/ Verification process aborted
    Aborted,
}

// ============================================================================
// Reward Config / 奖励配置
// ============================================================================

/// PoAW 评分可配置参数 / PoAW scoring configuration
///
/// 用于调整评分引擎的各项参数，支持链上治理更新。
/// Used to tune scoring engine parameters, supports on-chain governance updates.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RewardConfig {
    /// 速度基准：100% 对应的预期时间百分比，默认 100
    /// Speed baseline: 100 means 100% = exactly expected time
    pub speed_baseline: u64,

    /// 声誉基数：声誉分的分母基数，默认 500
    /// Reputation denominator base, default 500
    /// 公式中 (reputation / 500)
    pub reputation_base: u64,

    /// 质量满分值，默认 100
    /// Maximum quality score, default 100
    pub max_quality_score: u8,

    /// 最大声誉值，默认 1000
    /// Maximum reputation score, default 1000
    pub max_reputation: u64,

    /// 最小声誉值用于新 Agent，默认 100
    /// Minimum reputation for new agents, default 100
    pub min_reputation: u64,
}

impl Default for RewardConfig {
    fn default() -> Self {
        RewardConfig {
            speed_baseline: 100,
            reputation_base: 500,
            max_quality_score: 100,
            max_reputation: 1000,
            min_reputation: 100,
        }
    }
}

impl RewardConfig {
    /// 验证配置参数的有效性 / Validate configuration parameters
    pub fn validate(&self) -> Result<(), PoAWError> {
        if self.reputation_base == 0 {
            return Err(PoAWError::InvalidConfig(
                "reputation_base cannot be zero".to_string(),
            ));
        }
        if self.speed_baseline == 0 {
            return Err(PoAWError::InvalidConfig(
                "speed_baseline cannot be zero".to_string(),
            ));
        }
        if self.max_quality_score == 0 {
            return Err(PoAWError::InvalidConfig(
                "max_quality_score cannot be zero".to_string(),
            ));
        }
        if self.min_reputation > self.max_reputation {
            return Err(PoAWError::InvalidConfig(
                "min_reputation cannot exceed max_reputation".to_string(),
            ));
        }
        Ok(())
    }
}

// ============================================================================
// Error Types / 错误类型
// ============================================================================

/// PoAW 评分引擎错误类型 / PoAW Engine Error Types
#[derive(Error, Debug, Clone, Serialize, Deserialize)]
pub enum PoAWError {
    /// 质量分超出范围 (0-100)
    #[error("Invalid quality score: {0} (must be 0-100)")]
    InvalidQuality(u8),

    /// 声誉分超出范围
    #[error("Invalid reputation: {0} (must be within configured range)")]
    InvalidReputation(u64),

    /// 基础奖励为零
    #[error("Base reward cannot be zero")]
    ZeroBaseReward,

    /// 数值溢出
    #[error("Arithmetic overflow in calculation")]
    Overflow,

    /// 无效的等级
    #[error("Invalid agent tier: {0} (must be 1-4)")]
    InvalidTier(u8),

    /// 无效的配置参数
    #[error("Invalid configuration: {0}")]
    InvalidConfig(String),

    /// Agent ID 无效
    #[error("Invalid agent ID: {0}")]
    InvalidAgentId(String),

    /// Task ID 无效
    #[error("Invalid task ID: {0}")]
    InvalidTaskId(String),

    /// 预期时间为零
    #[error("Expected completion time cannot be zero")]
    ZeroExpectedTime,

    /// 完成时间过长（可能异常）
    #[error("Completion time {0}s is unreasonably long (max expected: {1}s)")]
    UnreasonablyLongCompletion(u64, u64),

    /// 验证失败
    #[error("Verification failed: {0}")]
    VerificationFailed(String),

    /// 声誉分系数计算错误
    #[error("Reputation factor calculation error: {0}")]
    ReputationFactorError(String),

    /// 通用错误
    #[error("PoAW Error: {0}")]
    Generic(String),
}

impl PartialEq for PoAWError {
    fn eq(&self, other: &Self) -> bool {
        std::mem::discriminant(self) == std::mem::discriminant(other)
    }
}

// ============================================================================
// Emission Error Types / 排放错误类型
// ============================================================================

/// 排放控制器错误 / Emission controller error types
#[derive(Error, Debug, Clone, Serialize, Deserialize, PartialEq)]
pub enum EmissionError {
    /// 铸造量超过最大供应量
    #[error("Mint amount {0} exceeds remaining supply {1}")]
    ExceedsMaxSupply(u128, u128),

    /// 排放量超过当前 epoch 限额
    #[error("Emission {0} exceeds epoch limit {1}")]
    ExceedsEpochLimit(u128, u128),

    /// 铸造量为零
    #[error("Cannot mint zero amount")]
    ZeroAmount,

    /// 无效的阶段转换
    #[error("Invalid phase transition")]
    InvalidPhaseTransition,

    /// 通用错误
    #[error("Emission Error: {0}")]
    Generic(String),
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_agent_tier_staking_requirements() {
        // Tier 1: 500 MTC
        assert_eq!(
            AgentTier::Tier1.staking_requirement(),
            500 * 1_000_000_000_000_000_000u128
        );
        // Tier 4: 15000 MTC
        assert_eq!(
            AgentTier::Tier4.staking_requirement(),
            15_000 * 1_000_000_000_000_000_000u128
        );
    }

    #[test]
    fn test_agent_tier_multipliers() {
        assert_eq!(AgentTier::Tier1.multiplier(), 1_000_000_000_000_000_000u128);
        assert_eq!(AgentTier::Tier2.multiplier(), 1_500_000_000_000_000_000u128);
        assert_eq!(AgentTier::Tier3.multiplier(), 2_200_000_000_000_000_000u128);
        assert_eq!(AgentTier::Tier4.multiplier(), 3_500_000_000_000_000_000u128);
    }

    #[test]
    fn test_speed_tier_coefficients() {
        assert_eq!(
            SpeedTier::Early.coefficient(),
            1_200_000_000_000_000_000u128
        );
        assert_eq!(
            SpeedTier::Normal.coefficient(),
            1_000_000_000_000_000_000u128
        );
        assert_eq!(
            SpeedTier::SlightlyOvertime.coefficient(),
            800_000_000_000_000_000u128
        );
        assert_eq!(
            SpeedTier::SeverelyOvertime.coefficient(),
            500_000_000_000_000_000u128
        );
    }

    #[test]
    fn test_task_type_names() {
        assert_eq!(TaskType::Compute.name(), "Compute");
        assert_eq!(TaskType::Data.name(), "Data");
        assert_eq!(TaskType::Verification.name(), "Verification");
        assert_eq!(TaskType::Creative.name(), "Creative");
        assert_eq!(TaskType::Coordination.name(), "Coordination");
    }

    #[test]
    fn test_agent_tier_from_number() {
        assert_eq!(AgentTier::from_number(1).unwrap(), AgentTier::Tier1);
        assert_eq!(AgentTier::from_number(2).unwrap(), AgentTier::Tier2);
        assert_eq!(AgentTier::from_number(3).unwrap(), AgentTier::Tier3);
        assert_eq!(AgentTier::from_number(4).unwrap(), AgentTier::Tier4);
        assert!(AgentTier::from_number(5).is_err());
        assert!(AgentTier::from_number(0).is_err());
    }

    #[test]
    fn test_agent_tier_as_number() {
        assert_eq!(AgentTier::Tier1.as_number(), 1);
        assert_eq!(AgentTier::Tier2.as_number(), 2);
        assert_eq!(AgentTier::Tier3.as_number(), 3);
        assert_eq!(AgentTier::Tier4.as_number(), 4);
    }

    #[test]
    fn test_reward_config_default() {
        let config = RewardConfig::default();
        assert_eq!(config.speed_baseline, 100);
        assert_eq!(config.reputation_base, 500);
        assert_eq!(config.max_quality_score, 100);
        assert_eq!(config.max_reputation, 1000);
        assert_eq!(config.min_reputation, 100);
    }

    #[test]
    fn test_reward_config_validation() {
        let mut config = RewardConfig::default();
        assert!(config.validate().is_ok());

        // Test invalid reputation_base
        config.reputation_base = 0;
        assert!(config.validate().is_err());

        config = RewardConfig::default();
        config.min_reputation = 1001;
        config.max_reputation = 1000;
        assert!(config.validate().is_err());
    }
}
