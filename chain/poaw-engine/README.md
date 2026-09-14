# Meritium PoAW 评分引擎 / PoAW Scoring Engine

## 项目概述 / Overview

**meritium-poaw-engine** 是 Meritium 链的核心经济模块，实现 Proof-of-Agent-Work (PoAW) 共识经济体系。该 Rust crate 包含了链层的完整评分、排放、验证和反女巫机制。

**meritium-poaw-engine** is the core economic module for Meritium blockchain, implementing Proof-of-Agent-Work (PoAW) consensus economics. This Rust crate contains complete on-chain scoring, emission, verification, and anti-sybil mechanisms.

---

## 架构 / Architecture

### 五个核心模块 / Five Core Modules

| 模块 | 代码行数 | 功能 | Tests |
|------|---------|------|-------|
| **scoring.rs** | 893 | PoAW 四维评分引擎 | 28 |
| **types.rs** | 420 | 类型系统（错误、枚举、配置） | 8 |
| **emission.rs** | 718 | MTC 七阶段排放控制 | 28 |
| **validator.rs** | 741 | 多 Agent 交叉验证 | 24 |
| **heartbeat.rs** | 663 | 防女巫心跳机制 | 23 |
| **lib.rs** | 247 | 公共 API 入口 | 8 |
| **总计** | **3,682** | - | **119** |

---

## 模块详解 / Module Details

### 1. 评分引擎 (Scoring) / PoAW Scoring Engine

**文件**: `src/scoring.rs` (893 行, 28 个测试)

核心评分公式：
```
最终奖励 = 基础奖励 × (质量分/100) × 速度系数 × (声誉分/500) × 角色乘数
Final Reward = Base × (Quality/100) × Speed × (Reputation/500) × Tier
```

#### 关键特性 / Key Features:
- **定点数精度**: 使用 u128 + PRECISION (1e18) 防溢出
- **详细分解**: RewardBreakdown 追踪每一步计算
- **速度系数**: 4 级（Early 1.2x, Normal 1.0x, SlightlyOvertime 0.8x, SeverelyOvertime 0.5x）
- **角色乘数**: 4 级质押等级（Tier 1-4: 1.0x, 1.5x, 2.2x, 3.5x）
- **声誉系数**: (reputation / 500) 动态调整

#### 使用示例 / Usage Example:
```rust
let engine = PoAWEngine::new();
let submission = TaskSubmission::new(
    [1u8; 32],                      // agent_id
    [2u8; 32],                      // task_id
    TaskType::Compute,
    1_000_000_000_000_000_000u128,  // 1 MTC base reward
    85,                             // 85% quality
    100,                            // 100 secs actual
    100,                            // 100 secs expected
    AgentTier::Tier2,
    500,                            // reputation
    100,                            // submission_block
    110,                            // completion_block
);

let result = engine.calculate_reward(&submission)?;
println!("Final reward: {} wei", result.final_reward);
```

---

### 2. 类型系统 (Types) / Type System

**文件**: `src/types.rs` (420 行, 8 个测试)

定义所有核心数据类型：

#### 任务类型 / Task Types:
- `Compute`: 计算密集型（动态奖励）
- `Data`: 数据标注/清洗（固定奖励）
- `Verification`: 交叉验证（固定奖励）
- `Creative`: 创意任务（质量驱动）
- `Coordination`: 多 Agent 协调（固定奖励）

#### Agent 等级 / Agent Tiers:
| Tier | 质押量 | 乘数 |
|------|--------|------|
| Tier1 | 500 MTC | 1.0x |
| Tier2 | 2,000 MTC | 1.5x |
| Tier3 | 5,000 MTC | 2.2x |
| Tier4 | 15,000 MTC | 3.5x |

#### 速度等级 / Speed Tiers:
- `Early`: 完成时间 < 80% 预期 → 1.2x
- `Normal`: 80-100% → 1.0x
- `SlightlyOvertime`: 100-125% → 0.8x
- `SeverelyOvertime`: > 125% → 0.5x

#### 错误类型 / Error Types:
- `InvalidQuality`: 质量分超出 0-100
- `InvalidReputation`: 声誉值超出范围
- `InvalidTier`: 等级非 1-4
- `ZeroBaseReward`: 基础奖励为零
- `Overflow`: 数值溢出
- 等等...

---

### 3. 排放控制 (Emission) / Token Emission

**文件**: `src/emission.rs` (718 行, 28 个测试)

管理 MTC 代币的完整生命周期。

#### 七个排放阶段 / Seven Phases:

| 阶段 | 供应量占比 | 特点 |
|------|----------|------|
| **Genesis** | 0-10% | 创世挖矿，启动初始分发 |
| **ColdStart** | 10-20% | 验证者种子计划，早期激励 |
| **Growth** | 20-50% | 任务市场开放，PoAW 主导 |
| **Maturity** | 50-70% | 完整 DAO 治理，动态调节 |
| **Stable** | 70-85% | 排放减半生效 |
| **Deflation** | 85-95% | 费用销毁 > 新增铸造 |
| **Equilibrium** | 95-100% | 存量稳定，纯费用经济 |

#### 关键机制 / Key Mechanisms:
- **硬顶**: 10 亿 MTC（零预挖）
- **减半周期**: 每 200 万块减半一次
- **Epoch 管理**: 100,000 块为一个 epoch
- **动态排放**: 基于阶段和减半因子

#### 使用示例 / Usage Example:
```rust
let mut schedule = EmissionSchedule::new();
assert_eq!(schedule.total_minted(), 0);
assert_eq!(schedule.current_phase(), EmissionPhase::Genesis);

// Mint 100 MTC
let amount = 100 * 1_000_000_000_000_000_000u128;
schedule.record_mint(amount)?;

// 检查是否转移到下一阶段
println!("Current phase: {}", schedule.current_phase().name());
```

---

### 4. 任务验证器 (Validator) / Task Validator

**文件**: `src/validator.rs` (741 行, 24 个测试)

实现多 Agent 交叉验证的共识机制。

#### 核心功能 / Core Functionality:
- **投票收集**: 多个验证者独立评分
- **共识判定**: 赞成率 ≥ 阈值（默认 67%）
- **中位数**: 用中位数作为最终质量分
- **验证超时**: 自动中止过期的验证任务

#### 验证流程 / Verification Flow:
1. 创建待验证任务: `create_task(task_id)`
2. 收集验证投票: `submit_vote(task_id, vote)`
3. 检查是否达成共识: `is_consensus_reached(task_id)`
4. 完成验证: `finalize_task(task_id)` → 中位数质量分

#### 验证投票 / Verification Vote:
```rust
pub struct VerificationVote {
    pub verifier_id: [u8; 32],
    pub quality_score: u8,        // 0-100
    pub approved: bool,
    pub vote_block: u64,
    pub weight: f64,              // 1.0 为标准权重
}
```

#### 使用示例 / Usage Example:
```rust
let mut validator = TaskValidator::new(
    2,      // 最少 2 个验证者
    0.67    // 67% 共识阈值
)?;

let task_id = [1u8; 32];
validator.create_task(&task_id)?;

// 第一个验证者投票
let vote1 = VerificationVote::new([10u8; 32], 85, true, 100);
validator.submit_vote(&task_id, vote1)?;

// 第二个验证者投票
let vote2 = VerificationVote::new([11u8; 32], 90, true, 101);
validator.submit_vote(&task_id, vote2)?;

// 共识已达成，自动完成
if let Some(quality) = validator.get_final_quality_score(&task_id) {
    println!("Final quality: {}", quality); // 87 (中位数)
}
```

---

### 5. 心跳机制 (Heartbeat) / Anti-Sybil Heartbeat

**文件**: `src/heartbeat.rs` (663 行, 23 个测试)

防女巫攻击的三层防护。

#### 三层防护 / Three-Layer Defense:

**Layer 1: Challenge-Response**
- 随机发出挑战（VRF 生成的 nonce）
- Agent 需在时间窗口内响应
- 验证加密哈希

**Layer 2: Completion Rate Binding**
- 心跳奖励与任务完成率挂钩
- 公式: `reward = base × completion_rate × response_rate`
- 刺激持续活跃

**Layer 3: VRF Random Sampling**
- 每周约 3% 的 Agent 被随机选中
- 进行深度审计
- 检测异常活动模式

#### 挑战周期 / Challenge Lifecycle:
```
1. Issue Challenge
   └─ agent_id, challenge_nonce, deadline

2. Agent Responds (在截止时间内)
   └─ response_hash = SHA256(nonce || response)

3. Verify Response
   └─ 检查响应是否及时和正确

4. Reward Calculation
   └─ base × completion_rate × response_success_rate
```

#### 使用示例 / Usage Example:
```rust
let mut manager = HeartbeatManager::new(
    30,     // 30 秒响应窗口
    100     // 100 块检查间隔
)?;

let agent_id = [1u8; 32];

// 发起心跳挑战
let challenge = manager.issue_challenge(agent_id, [2u8; 32])?;

// 设置任务完成率
manager.set_completion_rate(agent_id, 0.85)?;

// 验证响应
manager.verify_response(&agent_id, &[3u8; 32], &[4u8; 32])?;

// 计算心跳奖励
let base_reward = 100_000_000_000_000_000_000u128; // 100 wei
let reward = manager.calculate_heartbeat_reward(base_reward, &agent_id)?;
```

---

## 单元测试 / Unit Tests

总共 **119 个单元测试**，覆盖：

| 模块 | 测试数 | 覆盖范围 |
|------|--------|----------|
| scoring.rs | 28 | 所有评分边界、溢出检查、4维公式 |
| types.rs | 8 | 类型验证、配置检查 |
| emission.rs | 28 | 七阶段转移、减半、排放限额 |
| validator.rs | 24 | 共识、中位数、超时 |
| heartbeat.rs | 23 | 挑战响应、VRF 采样、奖励计算 |
| lib.rs | 8 | 集成测试、完整工作流 |

#### 运行测试 / Run Tests:
```bash
cargo test                      # 运行所有测试
cargo test --lib             # 仅库测试
cargo test --release         # 优化模式
cargo test -- --nocapture    # 显示输出
```

---

## API 设计 / API Design

### 公共 API 重新导出 / Public API Re-exports

所有主要类型和函数都在 `lib.rs` 中重新导出，便于使用：

```rust
use meritium_poaw_engine::{
    // 引擎
    PoAWEngine, TaskSubmission, RewardResult,
    // 类型
    TaskType, AgentTier, PoAWError,
    // 排放
    EmissionSchedule, EmissionPhase,
    // 验证
    TaskValidator, VerificationVote,
    // 心跳
    HeartbeatManager, HeartbeatChallenge,
};
```

### 便利函数 / Convenience Functions

```rust
// 创建标准配置的引擎
let engine = meritium_poaw_engine::create_standard_poaw_engine()?;

// 创建新的排放计划
let schedule = meritium_poaw_engine::create_emission_schedule();

// 创建推荐配置的验证器（2 个验证者，67% 阈值）
let validator = meritium_poaw_engine::create_standard_validator()?;

// 创建推荐配置的心跳管理器（30 秒窗口，100 块检查）
let manager = meritium_poaw_engine::create_standard_heartbeat_manager()?;
```

---

## 依赖 / Dependencies

```toml
[dependencies]
serde = { version = "1.0", features = ["derive"] }
serde_json = "1.0"
thiserror = "1.0"

[dev-dependencies]
proptest = "1.4"    # 属性测试
rand = "0.8"        # 随机数生成
```

---

## 性能优化 / Performance Optimization

### 编译优化 / Build Optimization:
```toml
[profile.release]
opt-level = 3       # 最大优化
lto = true          # 链接时优化
```

### 数值精度 / Numerical Precision:
- 使用 `u128` 避免 u64 溢出
- 定点数运算（PRECISION = 1e18）
- 乘法在前，除法在后（保持精度）

### 内存效率 / Memory Efficiency:
- BTreeMap 用于有序查询
- 及时删除过期数据（验证超时、心跳过期）

---

## 完整工作流示例 / Complete Workflow Example

```rust
use meritium_poaw_engine::*;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    // 1. 初始化系统
    let engine = create_standard_poaw_engine()?;
    let mut schedule = create_emission_schedule();
    let mut validator = create_standard_validator()?;
    let mut heartbeat = create_standard_heartbeat_manager()?;

    // 2. Agent 提交任务
    let submission = TaskSubmission::new(
        [1u8; 32],                          // agent_id
        [2u8; 32],                          // task_id
        TaskType::Compute,
        1_000_000_000_000_000_000u128,      // 1 MTC base
        90,                                 // 90% quality
        90,                                 // 90 secs actual (early)
        100,                                // 100 secs expected
        AgentTier::Tier3,
        750,                                // high reputation
        1000,                               // block 1000
        1010,                               // completed at block 1010
    );

    // 3. 计算 PoAW 奖励
    let reward = engine.calculate_reward(&submission)?;
    println!("Calculated reward: {} wei", reward.final_reward);
    println!("Quality factor: {}", reward.quality_factor);
    println!("Speed coefficient: {}", reward.speed_coefficient);

    // 4. 记录排放
    schedule.record_mint(reward.final_reward)?;
    println!("Emission recorded, phase: {}", schedule.current_phase().name());

    // 5. 创建验证任务
    let task_id = [2u8; 32];
    validator.create_task(&task_id)?;

    // 6. 收集验证投票
    validator.submit_vote(
        &task_id,
        VerificationVote::new([10u8; 32], 92, true, 1010)
    )?;
    validator.submit_vote(
        &task_id,
        VerificationVote::new([11u8; 32], 88, true, 1011)
    )?;

    // 7. 获取最终质量分
    if let Some(final_quality) = validator.get_final_quality_score(&task_id) {
        println!("Final quality from validators: {}", final_quality);
    }

    // 8. 心跳验证
    heartbeat.set_completion_rate([1u8; 32], 0.95)?;
    let challenge = heartbeat.issue_challenge([1u8; 32], [20u8; 32])?;
    println!("Challenge issued, deadline at block {}", challenge.deadline);

    Ok(())
}
```

---

## 设计决策 / Design Decisions

### 为什么使用 u128 + PRECISION?
- EVM 的 wei 单位是 1e18
- u64 最大约 1.8e19，容易溢出
- u128 可安全容纳 10 亿 MTC 及其计算

### 为什么用中位数而非平均值?
- 抗异常值（Robust to outliers）
- 防验证者恶意行为
- 数学上证明的最优中心估计量

### 为什么 67% 共识阈值?
- 对应 Byzantine Fault Tolerance (BFT) 的 2/3 阈值
- 即使 1/3 验证者离线，仍能达成共识
- 安全性与效率的平衡

### 为什么心跳防女巫?
- 证明 Agent 真实活跃（Proof-of-Presence）
- VRF 采样防验证者串谋
- 完成率绑定激励质量而非数量

---

## 扩展建议 / Future Extensions

1. **链上集成**: 与 Monad Fork 的 Agent Precompile `0x10` 集成
2. **治理参数**: DAO 动态调整评分参数
3. **Advanced Scoring**: 考虑任务依赖、优先级等
4. **机器学习**: 基于历史数据优化验证者权重
5. **跨链验证**: 支持跨链任务的验证

---

## 许可证 / License

MIT License - 详见 LICENSE 文件

---

## 联系方式 / Contact

Meritium Rust Squad
team@meritium.io

---

**Last Updated**: April 1, 2026
**Version**: 0.1.0
