/// Meritium PoAW 引擎 / Meritium PoAW Engine
///
/// Meritium 链层的核心经济模块，实现 Proof-of-Agent-Work (PoAW) 共识经济。
/// Core economic module for Meritium blockchain, implementing Proof-of-Agent-Work (PoAW) consensus economics.
///
/// 模块结构 / Module Structure:
/// - types: 核心类型定义 (task types, agent tiers, errors)
/// - scoring: PoAW 评分引擎 (4D scoring formula)
/// - emission: MTC 代币排放控制 (7-phase lifecycle)
/// - validator: 任务结果多 Agent 交叉验证
/// - heartbeat: 防女巫心跳机制 (anti-sybil heartbeat)
///
/// # 使用示例 / Usage Example
///
/// ```no_run
/// use meritium_poaw_engine::scoring::{PoAWEngine, TaskSubmission};
/// use meritium_poaw_engine::types::{TaskType, AgentTier};
///
/// let engine = PoAWEngine::new();
/// let submission = TaskSubmission::new(
///     [1u8; 32],           // agent_id
///     [2u8; 32],           // task_id
///     TaskType::Compute,
///     1_000_000_000_000_000_000u128, // 1 MTC base reward
///     85,                  // 85% quality
///     100,                 // 100 secs completion time
///     100,                 // 100 secs expected time
///     AgentTier::Tier2,
///     500,                 // 500 reputation
///     100,                 // submission block
///     110,                 // completion block
/// );
///
/// match engine.calculate_reward(&submission) {
///     Ok(result) => println!("Reward: {} wei", result.final_reward),
///     Err(e) => eprintln!("Error: {}", e),
/// }
/// ```
// ============================================================================
// Module Declarations / 模块声明
// ============================================================================
pub mod emission;
pub mod heartbeat;
pub mod integration;
pub mod scoring;
pub mod simulation;
pub mod task_values;
pub mod types;
pub mod validator;
pub mod vrf;

pub use task_values::{TaskValueTable, MTC};

// ============================================================================
// Public API Re-exports / 公共 API 重新导出
// ============================================================================

// 类型导出
pub use types::{
    AgentTier, EmissionError, PoAWError, RewardConfig, SpeedTier, TaskType, VerificationStatus,
};

// 评分引擎导出
pub use scoring::{
    PoAWEngine, RewardBreakdown, RewardResult, TaskSubmission, PRECISION as SCORING_PRECISION,
};

// 排放控制导出
pub use emission::{EmissionPhase as Phase, EmissionSchedule};

// 验证器导出
pub use validator::{TaskValidator, TaskVerificationRecord, VerificationStats, VerificationVote};

// 心跳管理导出
pub use heartbeat::{HeartbeatChallenge, HeartbeatManager, HeartbeatStats};

// VRF 导出
pub use vrf::{
    select_verifiers, should_audit, VRFEngine, VRFError, VRFProof, PUBLIC_KEY_SIZE,
    SECRET_KEY_SIZE, VRF_OUTPUT_SIZE,
};

// 集成引擎导出
pub use integration::{
    EngineConfig, EngineStatus, EpochMaintenanceResult, HeartbeatResult, MeritiumEngine,
    TaskProcessingResult,
};

// H-01 Monte Carlo 仿真导出
pub use simulation::{
    run_h01_monte_carlo, AttackStrategy, MonteCarloConfig, MonteCarloReport, StrategyOutcome,
    ALL_ATTACK_STRATEGIES, H01_ATTACK_STRATEGY_COUNT,
};

// ============================================================================
// Library Version / 库版本
// ============================================================================

/// PoAW 引擎库版本 / PoAW Engine Library Version
pub const VERSION: &str = env!("CARGO_PKG_VERSION");

/// 获取库版本信息 / Get library version info
pub fn version() -> &'static str {
    VERSION
}

// ============================================================================
// 预置便利函数 / Convenience Functions
// ============================================================================

/// 创建一个标准配置的 PoAW 引擎 / Create a PoAW engine with standard configuration
pub fn create_standard_poaw_engine() -> Result<PoAWEngine, PoAWError> {
    PoAWEngine::with_config(RewardConfig::default())
}

/// 创建一个新的排放计划 / Create a new emission schedule
pub fn create_emission_schedule() -> EmissionSchedule {
    EmissionSchedule::default()
}

/// 创建一个任务验证器（推荐配置）/ Create a task validator with recommended settings
pub fn create_standard_validator() -> Result<TaskValidator, String> {
    // 推荐配置：至少 2 个验证者，共识阈值 0.67（2/3）
    TaskValidator::new(2, 0.67)
}

/// 创建心跳管理器（推荐配置）/ Create heartbeat manager with recommended settings
pub fn create_standard_heartbeat_manager() -> Result<HeartbeatManager, String> {
    // 推荐配置：30 秒响应窗口，100 块检查间隔
    HeartbeatManager::new(30, 100)
}

/// 创建 VRF 引擎（推荐配置）/ Create VRF engine with recommended settings
pub fn create_vrf_engine(secret_key: [u8; SECRET_KEY_SIZE]) -> Result<VRFEngine, String> {
    VRFEngine::new(secret_key).map_err(|e| e.to_string())
}

#[cfg(test)]
mod integration_tests {
    use super::*;

    #[test]
    fn test_library_version() {
        let ver = version();
        assert!(!ver.is_empty());
    }

    #[test]
    fn test_create_standard_poaw_engine() {
        let engine = create_standard_poaw_engine();
        assert!(engine.is_ok());
    }

    #[test]
    fn test_create_emission_schedule() {
        let schedule = create_emission_schedule();
        assert_eq!(schedule.total_minted(), 0);
    }

    #[test]
    fn test_create_standard_validator() {
        let validator = create_standard_validator();
        assert!(validator.is_ok());
    }

    #[test]
    fn test_create_standard_heartbeat_manager() {
        let manager = create_standard_heartbeat_manager();
        assert!(manager.is_ok());
    }

    #[test]
    fn test_full_workflow() {
        // 1. 创建 PoAW 引擎
        let engine = create_standard_poaw_engine().expect("Failed to create engine");

        // 2. 创建排放计划
        let mut schedule = create_emission_schedule();

        // 3. 创建验证器
        let mut _validator = create_standard_validator().expect("Failed to create validator");

        // 4. 创建任务提交
        let submission = TaskSubmission::new(
            [1u8; 32],
            [2u8; 32],
            TaskType::Compute,
            1_000_000_000_000_000_000u128,
            90,
            100,
            100,
            AgentTier::Tier2,
            500,
            100,
            110,
        );

        // 5. 计算奖励
        let result = engine
            .calculate_reward(&submission)
            .expect("Failed to calculate reward");
        assert!(result.final_reward > 0);

        // 6. 记录排放
        assert!(schedule.record_mint(result.final_reward).is_ok());
    }

    #[test]
    fn test_all_tier_rewards() {
        let engine = create_standard_poaw_engine().expect("Failed to create engine");

        let tiers = vec![
            AgentTier::Tier1,
            AgentTier::Tier2,
            AgentTier::Tier3,
            AgentTier::Tier4,
        ];

        for tier in tiers {
            let submission = TaskSubmission::new(
                [1u8; 32],
                [2u8; 32],
                TaskType::Data,
                1_000_000_000_000_000_000u128,
                100,
                100,
                100,
                tier,
                500,
                100,
                110,
            );

            let result = engine
                .calculate_reward(&submission)
                .expect("Failed to calculate reward");
            assert!(result.final_reward > 0);
            assert!(result.final_reward < 5_000_000_000_000_000_000u128); // Max 3.5x
        }
    }

    #[test]
    fn test_all_task_types() {
        let engine = create_standard_poaw_engine().expect("Failed to create engine");

        let task_types = vec![
            TaskType::Compute,
            TaskType::Data,
            TaskType::Verification,
            TaskType::Creative,
            TaskType::Coordination,
        ];

        for task_type in task_types {
            let submission = TaskSubmission::new(
                [1u8; 32],
                [2u8; 32],
                task_type,
                1_000_000_000_000_000_000u128,
                85,
                100,
                100,
                AgentTier::Tier2,
                500,
                100,
                110,
            );

            let result = engine
                .calculate_reward(&submission)
                .expect("Failed to calculate reward");
            assert!(result.final_reward > 0);
        }
    }

    #[test]
    fn test_vrf_engine_creation() {
        let secret_key = [1u8; SECRET_KEY_SIZE];
        let vrf_engine = create_vrf_engine(secret_key).expect("Failed to create VRF engine");
        let public_key = vrf_engine.public_key();
        assert_eq!(public_key.len(), PUBLIC_KEY_SIZE);
    }

    #[test]
    fn test_vrf_proof_generation() {
        let secret_key = [1u8; SECRET_KEY_SIZE];
        let vrf_engine = create_vrf_engine(secret_key).expect("Failed to create VRF engine");

        let agent_id = [1u8; 32];
        let proof = vrf_engine
            .generate(&agent_id)
            .expect("Failed to generate VRF proof");

        // Verify proof
        let public_key = vrf_engine.public_key();
        assert!(VRFEngine::verify(public_key, &agent_id, &proof));
    }

    #[test]
    fn test_heartbeat_manager_with_vrf() {
        let mut manager = create_standard_heartbeat_manager().expect("Failed to create manager");

        // Initialize VRF
        let secret_key = [1u8; SECRET_KEY_SIZE];
        assert!(manager.init_vrf(secret_key).is_ok());

        // Generate VRF challenge
        let agent_id = [1u8; 32];
        let proof = manager
            .issue_vrf_challenge(agent_id)
            .expect("Failed to issue VRF challenge");

        // Verify VRF response
        assert!(manager.verify_vrf_response(agent_id, &proof));
    }

    #[test]
    fn test_audit_candidates_vrf() {
        let mut manager = create_standard_heartbeat_manager().expect("Failed to create manager");

        // Initialize VRF
        let secret_key = [1u8; SECRET_KEY_SIZE];
        assert!(manager.init_vrf(secret_key).is_ok());

        // Get audit candidates
        let mut agents = Vec::new();
        for i in 0..100u8 {
            agents.push([i; 32]);
        }

        let candidates = manager.get_audit_candidates(agents);

        // With 3% audit rate, expect around 3 candidates out of 100
        assert!(candidates.len() > 0);
        assert!(candidates.len() < 20); // Allow variance
    }

    #[test]
    fn test_select_task_verifiers() {
        let mut manager = create_standard_heartbeat_manager().expect("Failed to create manager");

        // Initialize VRF
        let secret_key = [1u8; SECRET_KEY_SIZE];
        assert!(manager.init_vrf(secret_key).is_ok());

        // Create candidate validators
        let mut validators = Vec::new();
        for i in 0..10u8 {
            validators.push([i; PUBLIC_KEY_SIZE]);
        }

        // Select verifiers for a task
        let task_id = [1u8; 32];
        let selected = manager
            .select_task_verifiers(task_id, &validators, 3)
            .expect("Failed to select verifiers");

        assert_eq!(selected.len(), 3);
    }

    #[test]
    fn test_vrf_sampling_integration() {
        let mut manager = create_standard_heartbeat_manager().expect("Failed to create manager");

        // Initialize VRF
        let secret_key = [1u8; SECRET_KEY_SIZE];
        assert!(manager.init_vrf(secret_key).is_ok());

        // Create agents
        let mut agents = Vec::new();
        for i in 0..50u8 {
            agents.push([i; 32]);
        }

        // Perform VRF sampling
        manager.perform_vrf_sampling(agents);

        let stats = manager.get_stats();
        assert!(stats.agents_under_audit > 0);
        assert!(stats.agents_under_audit <= 10); // Roughly 3% of 50
    }
}
