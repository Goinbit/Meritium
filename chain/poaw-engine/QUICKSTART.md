# Meritium PoAW 引擎 - 快速开始指南

## 项目地址

```
/sessions/zealous-friendly-fermi/mnt/Meritium/chain/poaw-engine/
```

## 核心文件映射

| 文件 | 行数 | 用途 |
|------|------|------|
| `src/scoring.rs` | 893 | 四维 PoAW 评分引擎 |
| `src/types.rs` | 420 | 类型、枚举、错误处理 |
| `src/emission.rs` | 718 | 七阶段代币排放 |
| `src/validator.rs` | 741 | 多 Agent 交叉验证 |
| `src/heartbeat.rs` | 663 | 防女巫心跳机制 |
| `src/lib.rs` | 247 | 公共 API 入口 |
| `README.md` | 14K | 完整文档 |

**总计**: 3,682 行代码 + 119 个单元测试

## 核心概念速查表

### 1. 评分公式 (Scoring)

```
最终奖励 = 基础奖励 × (质量/100) × 速度系数 × (声誉/500) × 角色乘数

Final Reward = Base × (Quality/100) × Speed × (Reputation/500) × Tier
```

### 2. 质押等级 (Tiers)

| Tier | 质押量 | 乘数 |
|------|--------|------|
| 1 | 500 MTC | 1.0x |
| 2 | 2,000 MTC | 1.5x |
| 3 | 5,000 MTC | 2.2x |
| 4 | 15,000 MTC | 3.5x |

### 3. 速度等级 (Speed Tiers)

| 等级 | 条件 | 系数 |
|------|------|------|
| Early | < 80% 预期时间 | 1.2x |
| Normal | 80-100% | 1.0x |
| SlightlyOvertime | 100-125% | 0.8x |
| SeverelyOvertime | > 125% | 0.5x |

### 4. 排放阶段 (Phases)

| 阶段 | 供应占比 | 特点 |
|------|----------|------|
| Genesis | 0-10% | 创世挖矿 |
| ColdStart | 10-20% | 验证者种子 |
| Growth | 20-50% | 任务市场 |
| Maturity | 50-70% | DAO 治理 |
| Stable | 70-85% | 减半生效 |
| Deflation | 85-95% | 费用销毁 |
| Equilibrium | 95-100% | 纯费用经济 |

## 使用指南

### 创建评分引擎

```rust
use meritium_poaw_engine::*;

// 方式 1: 标准配置
let engine = create_standard_poaw_engine()?;

// 方式 2: 自定义配置
let config = RewardConfig {
    speed_baseline: 100,
    reputation_base: 500,
    max_quality_score: 100,
    max_reputation: 1000,
    min_reputation: 100,
};
let engine = PoAWEngine::with_config(config)?;
```

### 计算奖励

```rust
let submission = TaskSubmission::new(
    [1u8; 32],                          // agent_id
    [2u8; 32],                          // task_id
    TaskType::Compute,                  // 任务类型
    1_000_000_000_000_000_000u128,      // 1 MTC 基础奖励
    85,                                 // 85% 质量分
    90,                                 // 90 秒实际时间
    100,                                // 100 秒预期时间
    AgentTier::Tier2,                   // Tier 2 Agent
    500,                                // 500 声誉分
    1000,                               // 提交块高
    1010,                               // 完成块高
);

match engine.calculate_reward(&submission) {
    Ok(result) => {
        println!("Final reward: {}", result.final_reward);
        println!("Breakdown:");
        println!("  Quality: {}", result.breakdown.after_quality);
        println!("  Speed: {}", result.breakdown.after_speed);
        println!("  Reputation: {}", result.breakdown.after_reputation);
        println!("  Tier: {}", result.breakdown.after_tier);
    }
    Err(e) => eprintln!("Error: {}", e),
}
```

### 排放控制

```rust
let mut schedule = create_emission_schedule();

// 检查当前状态
println!("Current phase: {}", schedule.current_phase().name());
println!("Minted: {}/{}",
    schedule.total_minted(),
    schedule.max_supply()
);

// 铸造代币
if schedule.can_mint(amount) {
    schedule.record_mint(amount)?;
}

// 推进到下一个块
schedule.advance_block();
```

### 任务验证

```rust
let mut validator = create_standard_validator()?;  // 2 个验证者，67% 阈值

// 创建任务
validator.create_task(&task_id)?;

// 添加验证投票
validator.submit_vote(
    &task_id,
    VerificationVote::new([10u8; 32], 90, true, 100)
)?;

validator.submit_vote(
    &task_id,
    VerificationVote::new([11u8; 32], 85, true, 101)
)?;

// 检查共识
if validator.is_consensus_reached(&task_id) {
    // 自动完成或手动完成
    validator.finalize_task(&task_id)?;

    if let Some(quality) = validator.get_final_quality_score(&task_id) {
        println!("Final quality: {}", quality);  // 87 (中位数)
    }
}
```

### 心跳防女巫

```rust
let mut manager = create_standard_heartbeat_manager()?;
let agent_id = [1u8; 32];

// 发起挑战
let challenge = manager.issue_challenge(agent_id, [20u8; 32])?;
println!("Challenge deadline: block {}", challenge.deadline);

// 设置任务完成率
manager.set_completion_rate(agent_id, 0.85)?;

// Agent 响应
manager.verify_response(&agent_id, &[21u8; 32], &[22u8; 32])?;

// 计算心跳奖励
let base_reward = 100_000_000_000_000_000_000u128;  // 100 wei
let reward = manager.calculate_heartbeat_reward(base_reward, &agent_id)?;
println!("Heartbeat reward: {}", reward);

// 推进区块（自动检查超时）
manager.advance_block();
```

## 测试命令

```bash
# 运行所有测试
cargo test

# 运行特定模块的测试
cargo test scoring    # 评分引擎
cargo test emission   # 排放控制
cargo test validator  # 验证器
cargo test heartbeat  # 心跳机制

# 显示详细输出
cargo test -- --nocapture

# 优化模式下测试
cargo test --release

# 运行集成测试
cargo test --lib integration
```

## 关键数据结构

### TaskSubmission (任务提交)
```rust
pub struct TaskSubmission {
    pub agent_id: [u8; 32],
    pub task_id: [u8; 32],
    pub task_type: TaskType,
    pub base_reward: u128,              // wei 单位
    pub quality_score: u8,              // 0-100
    pub completion_time_secs: u64,
    pub expected_time_secs: u64,
    pub agent_tier: AgentTier,          // Tier1-4
    pub agent_reputation: u64,          // 0-1000
    pub submission_block: u64,
    pub completion_block: u64,
}
```

### RewardResult (奖励结果)
```rust
pub struct RewardResult {
    pub final_reward: u128,             // 最终奖励（wei）
    pub quality_factor: u128,           // 精度 1e18
    pub speed_coefficient: u128,        // 精度 1e18
    pub reputation_factor: u128,        // 精度 1e18
    pub tier_multiplier: u128,          // 精度 1e18
    pub breakdown: RewardBreakdown,     // 详细分解
}
```

### VerificationVote (验证投票)
```rust
pub struct VerificationVote {
    pub verifier_id: [u8; 32],
    pub quality_score: u8,              // 0-100
    pub approved: bool,
    pub vote_block: u64,
    pub weight: f64,                    // 1.0 为标准
}
```

### HeartbeatChallenge (心跳挑战)
```rust
pub struct HeartbeatChallenge {
    pub agent_id: [u8; 32],
    pub challenge_nonce: [u8; 32],      // VRF 生成
    pub issued_at: u64,
    pub deadline: u64,                  // 必须在此前响应
    pub responded: bool,
    pub response: Option<[u8; 32]>,
    pub verified: bool,
}
```

## 精度与单位

- **基础奖励**: wei 单位（1 MTC = 1e18 wei）
- **定点数精度**: PRECISION = 1e18
- **声誉分**: 整数（0-1000）
- **质量分**: u8（0-100）
- **时间**: 秒（u64）
- **块高**: u64

## 错误处理

所有主要函数都返回 `Result` 类型：

```rust
pub enum PoAWError {
    InvalidQuality(u8),
    InvalidReputation(u64),
    InvalidTier(u8),
    ZeroBaseReward,
    ZeroExpectedTime,
    Overflow,
    UnreasonablyLongCompletion(u64, u64),
    // ... 更多错误类型
}

pub enum EmissionError {
    ExceedsMaxSupply(u128, u128),
    ExceedsEpochLimit(u128, u128),
    ZeroAmount,
    InvalidPhaseTransition,
}
```

## 常见问题

**Q: 如何处理 u128 溢出?**
A: 引擎内部使用 `safe_multiply` 和 `safe_divide`，自动检查并返回 `Overflow` 错误。

**Q: 质量分如何验证?**
A: 通过多 Agent 投票，使用中位数作为最终分数，自动抗异常值。

**Q: 心跳奖励如何计算?**
A: `reward = base × completion_rate × response_rate`，与任务完成率和响应成功率挂钩。

**Q: 排放超时怎么办?**
A: 验证器自动中止超时任务，返回 `VerificationStatus::Aborted`。

## 下一步

1. 阅读完整 `README.md` 了解详细设计
2. 查看源代码注释（中英双语）
3. 运行单元测试学习使用方式
4. 与智能合约层集成

---

**Last Updated**: 2026-04-01
**Version**: 0.1.0
