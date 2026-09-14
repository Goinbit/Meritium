# Meritium 集成引擎指南 / Integration Engine Guide

## 概述 / Overview

`integration.rs` 是 Meritium PoAW 引擎的核心集成层，将以下模块统一协调：

1. **PoAW 评分引擎** - 计算 Agent 工作奖励
2. **心跳防女巫** - 防止虚假 Agent
3. **VRF 随机审计** - 每周约 3% Agent 被审计
4. **任务验证** - 多 Agent 交叉验证任务结果

`integration.rs` is the core integration layer of the Meritium PoAW engine, coordinating:
1. PoAW Scoring Engine - Calculate agent work rewards
2. Heartbeat Anti-Sybil - Prevent fake agents
3. VRF Random Auditing - ~3% agents audited per week
4. Task Verification - Cross-verify task results

---

## 核心组件 / Core Components

### MeritiumEngine

```rust
pub struct MeritiumEngine {
  config: EngineConfig,
  poaw: PoAWEngine,
  heartbeat: HeartbeatManager,
  vrf: VRFEngine,
  validator: TaskValidator,
  emission: EmissionSchedule,
  current_block: u64,
  current_epoch: u64,
  completed_tasks: BTreeMap<[u8; 32], TaskProcessingResult>,
  agent_heartbeats: BTreeMap<[u8; 32], u64>,
}
```

完整的链层经济引擎，管理：
- Agent 注册、声誉、质押
- 任务分配、执行、验证、奖励
- 心跳挑战、响应、审计
- 代币铸造、销毁、排放控制

---

## 工作流程 / Workflows

### 工作流 1: 任务完成流程 / Task Completion Workflow

```
Agent 完成任务
    │
    ▼
提交任务结果 (TaskSubmission)
    │
    ▼
┌──────────────────────────────────────────┐
│ 1. 多 Agent 交叉验证 (Cross-Verification)│
│    随机选择 3-5 个验证者                  │
│    检查任务结果的有效性                  │
│    记录投票 (approve/reject)             │
└──────────────────────────────────────────┘
    │
    └─→ 共识失败? → [REJECT] 不奖励
    │
    ▼ 共识通过 (≥ 2/3 赞成)
┌──────────────────────────────────────────┐
│ 2. PoAW 评分与奖励计算                   │
│    公式: 基础 × 质量 × 速度 × 声誉 × 角色|
│    输出: 最终奖励金额 (MTC wei)           │
└──────────────────────────────────────────┘
    │
    ▼
┌──────────────────────────────────────────┐
│ 3. 排放检查与记录                        │
│    验证: total_minted + reward ≤ max_supply
│    失败? → [REJECT] 排放已达上限         │
│    成功? → 记录排放, 铸造代币             │
└──────────────────────────────────────────┘
    │
    ▼
[APPROVED] Agent 收到奖励
```

### 使用示例 / Usage Example

```rust
use meritium_poaw_engine::{
    MeritiumEngine, EngineConfig,
    TaskSubmission, TaskType, AgentTier
};
use std::collections::BTreeMap;

// 1. 创建引擎
let mut engine = MeritiumEngine::new(EngineConfig::default())?;

// 2. 创建任务提交
let submission = TaskSubmission::new(
    [1u8; 32],           // agent_id - 执行者
    [2u8; 32],           // task_id - 任务唯一 ID
    TaskType::Compute,   // 任务类型
    1_000_000_000_000_000_000u128, // 基础奖励 (1 MTC)
    90,                  // 质量分 (0-100)
    50,                  // 完成耗时 (秒)
    60,                  // 预期耗时 (秒)
    AgentTier::Tier2,    // Agent 等级
    750,                 // 声誉分
    100,                 // 提交块
    150,                 // 完成块
);

// 3. 收集验证者投票
let mut verifier_votes = BTreeMap::new();
verifier_votes.insert([3u8; 32], true);  // 验证者 1 批准
verifier_votes.insert([4u8; 32], true);  // 验证者 2 批准
verifier_votes.insert([5u8; 32], false); // 验证者 3 拒绝

// 4. 处理任务完成
let result = engine.process_task_completion(submission, verifier_votes)?;

// 5. 检查结果
if result.verified {
    println!("✓ 任务已验证, 奖励: {} MTC wei", result.reward);
} else {
    println!("✗ 任务验证失败");
}
```

---

### 工作流 2: 心跳防女巫流程 / Heartbeat Anti-Sybil Workflow

```
┌──────────────────────────┐
│ 每个 Epoch (100 块)       │
│ 向所有活跃 Agent 发起     │
│ 心跳挑战                 │
└──────────┬───────────────┘
           │
           ▼
┌──────────────────────────────────────────┐
│ 1. 发起挑战 (Challenge)                  │
│    - 生成随机挑战 nonce                  │
│    - 设置响应截止块 (deadline)          │
│    - 如果 Agent 不响应 → 0 奖励          │
└──────────────────────────────────────────┘
    │
    ▼
┌──────────────────────────────────────────┐
│ 2. Agent 响应验证                        │
│    - 检查响应是否在截止前 (timely)      │
│    - 检查响应值是否有效 (correct hash)   │
│    - 完全准时 → 0.01 MTC 奖励            │
└──────────────────────────────────────────┘
    │
    ▼
┌──────────────────────────────────────────┐
│ 3. VRF 审计选择                          │
│    - 3% 概率被选中进行深度审计          │
│    - 审计内容: 历史任务验证、Skill 质量  │
│    - 发现不诚实 → 惩罚 1%-100% 质押     │
└──────────────────────────────────────────┘
    │
    ▼
Agent 被奖励 / 惩罚 / 保持不变
```

### 使用示例 / Usage Example

```rust
// 1. 处理心跳
let response = Some([42u8; 32]); // Agent 的响应
let hb_result = engine.process_heartbeat([1u8; 32], response)?;

// 2. 检查结果
if hb_result.valid {
    println!("✓ 心跳有效, 奖励: {:?} MTC wei", hb_result.reward);
} else {
    println!("✗ 心跳无效或超时");
}

// 3. 检查是否被审计
if hb_result.selected_for_audit {
    println!("⚠️ 本 Agent 被选中进行深度审计");
    // 链应该触发审计流程
}
```

---

### 工作流 3: Epoch 维护流程 / Epoch Maintenance Workflow

```
┌─────────────────────────┐
│ Epoch 结束 (100+ 块)     │
│ 触发 Epoch 维护程序      │
└──────────┬──────────────┘
           │
           ▼
┌──────────────────────────────────────────┐
│ 1. VRF 随机抽样 (Random Sampling)       │
│    - 使用 VRF 从所有 Agent 中            │
│    - 选择约 3% 进行本轮审计              │
│    - 审计内容:                           │
│      * Skill 质量重审                    │
│      * 已完成任务质量复审                │
│      * 冷启动时的恶意行为检查            │
└──────────────────────────────────────────┘
    │
    ▼
┌──────────────────────────────────────────┐
│ 2. 排放阶段检查                          │
│    - 检查当前排放是否达到阶段门槛        │
│    - 是否需要过渡到下一阶段?             │
│    - 更新排放参数 (如排放减半)           │
└──────────────────────────────────────────┘
    │
    ▼
┌──────────────────────────────────────────┐
│ 3. 统计和记录                            │
│    - Epoch 号递增                        │
│    - 记录审计统计                        │
│    - 返回维护结果                        │
└──────────────────────────────────────────┘
    │
    ▼
链推进到下一个 Epoch
```

### 使用示例 / Usage Example

```rust
// 1. 获取活跃 Agent 列表
let active_agents = vec![
    [1u8; 32], [2u8; 32], [3u8; 32],
    [4u8; 32], [5u8; 32], [6u8; 32],
];

// 2. 执行 Epoch 维护
let maintenance = engine.process_epoch_maintenance(&active_agents, 1000)?;

// 3. 查看结果
println!("Epoch #{} 维护完成", maintenance.epoch_number);
println!("审计数量: {}", maintenance.audit_count);
println!("新排放阶段: {:?}", maintenance.emission_phase);
println!("本次审计对象: {} 个 Agent", maintenance.audited_agents.len());

for audited_agent in &maintenance.audited_agents {
    println!("  - 审计 Agent: {}", hex::encode(audited_agent));
}
```

---

## 配置 / Configuration

### EngineConfig 详解 / EngineConfig Reference

```rust
pub struct EngineConfig {
  // 验证阈值
  pub min_validators: usize,        // 最少验证者数 (default: 2)
  pub consensus_threshold: f64,     // 共识阈值 (default: 0.67 = 2/3)

  // VRF 审计
  pub audit_rate: f64,              // 审计率 (default: 0.03 = 3%)
  pub enable_vrf_audit: bool,       // 是否启用 VRF (default: true)

  // Epoch 和心跳
  pub epoch_length: u64,            // Epoch 块数 (default: 100)
  pub heartbeat_window: u64,        // 心跳响应窗口秒数 (default: 30)

  // 排放控制
  pub max_supply: u128,             // 最大 MTC 供应 (default: 10^9 MTC)
}

impl Default for EngineConfig {
  fn default() -> Self {
    EngineConfig {
      min_validators: 2,
      consensus_threshold: 0.67,
      audit_rate: 0.03,
      epoch_length: 100,
      heartbeat_window: 30,
      max_supply: 1_000_000_000_000_000_000_000_000_000u128,
      enable_vrf_audit: true,
    }
  }
}
```

### 自定义配置 / Custom Configuration

```rust
// 示例：增加验证者数量和更严格的共识
let config = EngineConfig {
    min_validators: 5,              // 需要 5 个验证者
    consensus_threshold: 0.8,       // 需要 4/5 (80%) 赞成
    audit_rate: 0.05,               // 每周审计 5% Agent
    epoch_length: 200,              // Epoch = 200 块
    heartbeat_window: 60,           // 心跳响应时间 60 秒
    max_supply: 500_000_000_000_000_000_000_000_000u128, // 5 亿 MTC
    enable_vrf_audit: true,
};

let mut engine = MeritiumEngine::new(config)?;
```

---

## 集成测试 / Integration Tests

### 完整工作流测试

```rust
#[test]
fn test_full_workflow() {
    let mut engine = MeritiumEngine::new(EngineConfig::default()).unwrap();

    // 模拟 Epoch 流程
    for epoch in 0..5 {
        // 处理任务
        let submission = TaskSubmission::new(
            [1u8; 32],
            [epoch as u8; 32],
            TaskType::Compute,
            1_000_000_000_000_000_000u128,
            85,
            100, 100,
            AgentTier::Tier2,
            500,
            100 + epoch * 100,
            110 + epoch * 100,
        );

        let mut votes = BTreeMap::new();
        votes.insert([3u8; 32], true);
        votes.insert([4u8; 32], true);

        let task_result = engine.process_task_completion(submission, votes);
        assert!(task_result.is_ok());

        // 处理心跳
        let hb = engine.process_heartbeat([1u8; 32], Some([2u8; 32]));
        assert!(hb.is_ok());

        // Epoch 维护
        let agents = vec![[1u8; 32], [2u8; 32], [3u8; 32]];
        let maintenance = engine.process_epoch_maintenance(
            &agents,
            100 + (epoch + 1) * 100
        );
        assert_eq!(maintenance.epoch_number, epoch as u64 + 1);

        engine.advance_block();
    }
}
```

---

## 性能考虑 / Performance Considerations

### 时间复杂度 / Time Complexity

| 操作 | 复杂度 | 典型时间 |
|------|--------|---------|
| `process_task_completion` | O(V) | ~10ms (V=3 validators) |
| `process_heartbeat` | O(1) | ~1ms |
| `process_epoch_maintenance` | O(A log A) | ~100ms (A=1000 agents) |
| `get_status` | O(1) | <1ms |

### 空间复杂度 / Space Complexity

| 数据结构 | 空间 | 注释 |
|----------|------|------|
| `completed_tasks` | O(T) | T = 已完成任务数 |
| `agent_heartbeats` | O(A) | A = 活跃 Agent 数 |
| `emission` | O(1) | 仅存储总量 |

### 优化建议 / Optimization Tips

1. **批量处理** - 在 Epoch 内批量收集投票而不是逐个处理
2. **状态快照** - 定期保存 `EngineStatus` 快照用于快速查询
3. **异步验证** - 验证可以与其他操作并行进行
4. **缓存** - 缓存 Agent 声誉分以避免重复计算

---

## 错误处理 / Error Handling

### PoAWError 类型

```rust
pub enum PoAWError {
    InvalidInput,
    ValidationFailed(String),
    EmissionExceeded,
    InternalError(String),
    // ...
}
```

### 最佳实践 / Best Practices

```rust
// 总是检查返回值
match engine.process_task_completion(submission, votes) {
    Ok(result) => {
        println!("✓ 任务处理成功");
        println!("  奖励: {} MTC wei", result.reward);
    }
    Err(PoAWError::ValidationFailed(reason)) => {
        eprintln!("✗ 验证失败: {}", reason);
        // 通知 Agent 和验证者
    }
    Err(PoAWError::EmissionExceeded) => {
        eprintln!("⚠️  排放已达上限");
        // 等待下一个 Epoch
    }
    Err(e) => {
        eprintln!("❌ 其他错误: {}", e);
    }
}
```

---

## 与区块链集成 / Blockchain Integration

### 在 Monad Fork 中的集成点

```
BlockHeader
    │
    ├─→ agent_block_number: u64 (L3 层扩展)
    │
    └─→ epoch_transition: bool
        │
        ▼
    if epoch_transition {
        // 调用 integration 层
        let maintenance = engine.process_epoch_maintenance(
            &active_agents,
            block_number
        );

        // 记录审计结果、阶段转换等
        emit!(EpochMaintenance {
            epoch: maintenance.epoch_number,
            audit_count: maintenance.audit_count,
            new_phase: maintenance.emission_phase,
        });
    }
```

---

## 常见问题 / FAQ

### Q: 如何处理网络延迟导致的心跳超时?

A: 增加 `heartbeat_window` 配置，并在链上记录网络延迟指标。

```rust
let config = EngineConfig {
    heartbeat_window: 60,  // 增加到 60 秒
    ..Default::default()
};
```

### Q: VRF 审计结果如何持久化?

A: 在链上存储审计结果作为链状态的一部分。

```rust
let maintenance = engine.process_epoch_maintenance(&agents, block);
// 在链状态中存储 maintenance.audited_agents
store_audit_results(maintenance.audited_agents)?;
```

### Q: 如何防止审计本身被攻击?

A: 使用 VRF 的不可预测性 + 随机延迟 + 审计者轮换。

---

## 相关文档 / Related Documentation

- [CLAUDE.md](../../CLAUDE.md) - Meritium 整体架构
- [vrf.rs](./src/vrf.rs) - VRF 实现细节
- [heartbeat.rs](./src/heartbeat.rs) - 心跳机制详解
- [scoring.rs](./src/scoring.rs) - PoAW 评分公式

---

**最后更新 / Last Updated:** 2026-04-01
**维护者 / Maintainer:** Meritium Rust Squad
