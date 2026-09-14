# Meritium VRF 实现文档 / VRF Implementation Guide

## 概述 / Overview

本文档说明了在 Meritium PoAW 引擎中集成的 VRF（Verifiable Random Function，可验证随机函数）实现。VRF 用于：

1. **Agent 随机抽查** - 每周约 3% 的 Agent 被选中进行深度审计
2. **任务验证者选择** - 公平地选择验证者进行交叉验证
3. **防篡改随机性** - 确保抽查过程不可预测、不可篡改

## 文件结构 / File Structure

```
chain/poaw-engine/src/
├── vrf.rs              # VRF 引擎实现 (约 500 行)
├── heartbeat.rs        # 心跳管理器，已集成 VRF
├── lib.rs             # 库导出，包含 VRF API
├── types.rs           # 核心类型定义
├── scoring.rs         # PoAW 评分引擎
├── emission.rs        # 代币排放控制
└── validator.rs       # 任务验证逻辑
```

## VRF 核心组件 / Core Components

### 1. VRFProof 结构

```rust
pub struct VRFProof {
    pub gamma: [u8; 32],      // VRF 输出点（中间结果）
    pub c: [u8; 32],          // Schnorr 挑战值
    pub s: [u8; 32],          // Schnorr 响应值
    pub output: [u8; 32],     // 最终随机输出（gamma 的哈希）
}
```

**关键特性：**
- 完全确定性 - 相同输入总是产生相同输出
- 可验证性 - 任何人都可以用公钥验证证明
- 不可预测性 - 无法提前预测输出值
- 不可篡改性 - 证明一旦生成就无法修改

### 2. VRFEngine 类

```rust
pub struct VRFEngine {
    secret_key: [u8; 32],   // 验证者私钥
    public_key: [u8; 32],   // 验证者公钥
}

impl VRFEngine {
    // 生成 VRF 证明
    pub fn generate(&self, input: &[u8]) -> Result<VRFProof, VRFError>

    // 验证 VRF 证明（静态方法）
    pub fn verify(public_key: [u8; 32], input: &[u8], proof: &VRFProof) -> bool
}
```

### 3. 关键函数

#### should_audit - 判断是否审计

```rust
pub fn should_audit(proof: &VRFProof, threshold: f64) -> bool
```

使用方式：
```rust
let proof = engine.generate(&agent_id)?;
if should_audit(&proof, 0.03) {  // 3% 审计率
    // 该 Agent 需要深度审计
}
```

#### select_verifiers - 选择验证者

```rust
pub fn select_verifiers(
    proof: &VRFProof,
    candidates: &[[u8; 32]],
    count: usize
) -> Vec<[u8; 32]>
```

使用方式：
```rust
let selected = select_verifiers(&proof, &validator_candidates, 3);
// 从候选者中确定性地选出 3 个验证者
```

## HeartbeatManager VRF 集成

### 新增字段

```rust
pub struct HeartbeatManager {
    // ... 现有字段 ...

    /// VRF 引擎
    vrf_engine: Option<VRFEngine>,

    /// VRF 验证者公钥
    vrf_verifier_key: Option<[u8; 32]>,

    /// VRF 证明缓存
    vrf_proofs: BTreeMap<[u8; 32], VRFProof>,
}
```

### 新增方法

#### 初始化 VRF

```rust
pub fn init_vrf(&mut self, secret_key: [u8; 32]) -> Result<(), String>
```

在链启动时调用，为验证者初始化 VRF：
```rust
let mut manager = HeartbeatManager::new(30, 100)?;
let validator_secret_key = [1u8; 32];  // 从配置读取
manager.init_vrf(validator_secret_key)?;
```

#### 生成 VRF 挑战

```rust
pub fn issue_vrf_challenge(&mut self, agent_id: [u8; 32]) -> Result<VRFProof, String>
```

为特定 Agent 生成随机挑战：
```rust
let proof = manager.issue_vrf_challenge(agent_id)?;
// 将 proof 发送给 Agent，Agent 需要在规定时间内响应
```

#### 验证 VRF 响应

```rust
pub fn verify_vrf_response(&self, agent_id: [u8; 32], proof: &VRFProof) -> bool
```

验证 Agent 提交的 VRF 证明：
```rust
if manager.verify_vrf_response(agent_id, &proof) {
    // Agent 响应有效
}
```

#### 获取审计候选者

```rust
pub fn get_audit_candidates(&mut self, all_agents: Vec<[u8; 32]>) -> Vec<[u8; 32]>
```

为所有 Agent 进行 VRF 采样，确定本周审计候选者：
```rust
let mut all_agents = vec![...];
let audit_candidates = manager.get_audit_candidates(all_agents);
// audit_candidates 包含约 3% 的 Agent
```

#### 选择任务验证者

```rust
pub fn select_task_verifiers(
    &mut self,
    task_id: [u8; 32],
    validator_candidates: &[[u8; 32]],
    verifier_count: usize
) -> Result<Vec<[u8; 32]>, String>
```

为特定任务确定性地选择验证者：
```rust
let selected = manager.select_task_verifiers(task_id, &validators, 3)?;
// 返回 3 个被选中的验证者
```

#### 执行 VRF 采样

```rust
pub fn perform_vrf_sampling(&mut self, all_agents: Vec<[u8; 32]>)
```

每个 epoch 执行一次，确定本周审计的 Agent：
```rust
manager.perform_vrf_sampling(all_agents);
let stats = manager.get_stats();
println!("Agents under audit this week: {}", stats.agents_under_audit);
```

## 使用工作流程 / Usage Workflow

### 1. 链启动（Genesis）

```rust
// 在链配置中初始化
let mut heartbeat_manager = HeartbeatManager::new(30, 100)?;

// 读取验证者配置中的私钥
let validator_secret = load_validator_secret_key();
heartbeat_manager.init_vrf(validator_secret)?;
```

### 2. 每个 Epoch（周）

```rust
// 获取所有活跃的 Agent
let all_agents = blockchain.get_all_agents();

// 执行 VRF 采样
heartbeat_manager.perform_vrf_sampling(all_agents);

// 记录本周审计的 Agent
let stats = heartbeat_manager.get_stats();
emit_event(AuditEpochStarted {
    agents_under_audit: stats.agents_under_audit,
    timestamp: block.timestamp,
});
```

### 3. 每个块（Block）

```rust
// 检查是否需要发起新的心跳挑战
heartbeat_manager.advance_block();

// 为待审计的 Agent 发起 VRF 挑战
for agent_id in heartbeat_manager.get_under_audit() {
    let proof = heartbeat_manager.issue_vrf_challenge(agent_id)?;

    emit_event(HeartbeatChallengeIssued {
        agent_id,
        proof,
        deadline: block.number + 30,
    });
}
```

### 4. Agent 响应

```rust
// Agent 收到挑战后，需要在规定时间内响应
// 响应内容可以是签名或其他证明形式

heartbeat_challenge.record_response(agent_response, current_block)?;

// 验证响应
if heartbeat_manager.verify_vrf_response(agent_id, &response_proof) {
    // 响应有效，更新 Agent 状态
    agent.last_heartbeat = current_block;
} else {
    // 响应无效，记录为失败
    heartbeat_manager.record_missed_heartbeat(agent_id);
}
```

### 5. 任务验证

```rust
// 当提交一个任务需要验证时
let task = blockchain.get_task(task_id);
let validator_candidates = blockchain.get_active_validators();

// 使用 VRF 选择验证者
let selected_verifiers = heartbeat_manager.select_task_verifiers(
    task_id,
    &validator_candidates,
    3  // 选择 3 个验证者
)?;

// 发送验证请求到选中的验证者
for verifier in selected_verifiers {
    send_verification_request(verifier, task_id);
}
```

## VRF 实现细节 / Implementation Details

### 算法概述

当前实现使用简化的伪 VRF（基于 Keccak256 风格的哈希），以便于理解和测试。生产环境应替换为标准的 VRF（如 RFC 9381）。

### Gamma 计算

```
gamma = H(secret_key || input)
```

其中 H 是哈希函数，使用轻量级的字节异或组合。

### Schnorr 证明

```
1. 生成随机 nonce: r = secret_key XOR gamma
2. 计算挑战: c = H(gamma || input || r)
3. 计算响应: s = r + c * secret_key (mod order)
4. 证明 = (gamma, c, s)
```

### 验证流程

```
1. 重新计算挑战: c' = H(gamma || input || public_key)
2. 检查: c == c'
3. 验证输出: output == H(gamma)
```

## 安全考量 / Security Considerations

### 1. 私钥管理

- 验证者私钥必须安全存储
- 私钥泄露意味着 VRF 完全失效
- 建议使用硬件钱包或 HSM 存储

### 2. 时间戳安全

- VRF 证明的真实性取决于块高度的可靠性
- 必须防止块头被篡改

### 3. 前沿问题（Front-running）

- VRF 输出在链上确认前保持秘密
- Agent 无法提前知道自己是否被选中
- 防止 Agent 在被选中时立即离线

### 4. 概率安全性

- 3% 审计率确保大多数恶意 Agent 最终被发现
- 周期性抽查防止长期规律性作弊

## 性能特性 / Performance Characteristics

### 计算复杂度

| 操作 | 时间复杂度 | 备注 |
|------|---------|------|
| 生成 VRF 证明 | O(1) | 常数时间 |
| 验证证明 | O(1) | 常数时间 |
| 选择 N 个验证者 | O(N) | 线性遍历 |
| 采样 M 个 Agent | O(M) | 遍历所有候选者 |

### 存储需求

| 项目 | 大小 | 备注 |
|------|------|------|
| VRF 证明 | 96 字节 | gamma(32) + c(32) + s(32) |
| 私钥 | 32 字节 | 验证者配置 |
| 公钥 | 32 字节 | 链上公开 |

## 测试 / Testing

### 单元测试

所有核心函数都有完整的单元测试：

```bash
# 运行 VRF 单元测试
cargo test vrf:: --lib

# 运行整合测试
cargo test heartbeat_manager_with_vrf --lib

# 运行所有 PoAW 测试
cargo test --lib
```

### 测试覆盖

- ✓ VRF 证明生成和验证
- ✓ 确定性和不可预测性
- ✓ Agent 采样（~3% 比率）
- ✓ 验证者选择
- ✓ 与 HeartbeatManager 集成
- ✓ 边界情况和错误处理

## API 参考 / API Reference

### VRFEngine

```rust
impl VRFEngine {
    pub fn new(secret_key: [u8; 32]) -> Result<Self, VRFError>
    pub fn public_key(&self) -> [u8; 32]
    pub fn generate(&self, input: &[u8]) -> Result<VRFProof, VRFError>
    pub fn verify(public_key: [u8; 32], input: &[u8], proof: &VRFProof) -> bool
}
```

### HeartbeatManager VRF 方法

```rust
impl HeartbeatManager {
    pub fn init_vrf(&mut self, secret_key: [u8; 32]) -> Result<(), String>
    pub fn vrf_verifier_key(&self) -> Option<[u8; 32]>
    pub fn issue_vrf_challenge(&mut self, agent_id: [u8; 32]) -> Result<VRFProof, String>
    pub fn verify_vrf_response(&self, agent_id: [u8; 32], proof: &VRFProof) -> bool
    pub fn get_audit_candidates(&mut self, all_agents: Vec<[u8; 32]>) -> Vec<[u8; 32]>
    pub fn select_task_verifiers(
        &mut self,
        task_id: [u8; 32],
        validator_candidates: &[[u8; 32]],
        verifier_count: usize
    ) -> Result<Vec<[u8; 32]>, String>
    pub fn perform_vrf_sampling(&mut self, all_agents: Vec<[u8; 32]>)
}
```

### 独立函数

```rust
pub fn should_audit(proof: &VRFProof, threshold: f64) -> bool
pub fn select_verifiers(
    proof: &VRFProof,
    candidates: &[[u8; 32]],
    count: usize
) -> Vec<[u8; 32]>
```

## 升级路径 / Upgrade Path

### Phase 1（当前）- 简化实现
- 基于哈希的伪 VRF
- 完整的集成和测试框架
- 生产级别的接口

### Phase 2（即将推出）- RFC 9381 合规
- 标准 VRF 实现
- ECDSA/EdDSA 支持
- 与以太坊兼容

### Phase 3（未来）- zkSNARK 增强
- 零知识证明集成
- 隐私保护的 VRF
- 侧链支持

## 故障排除 / Troubleshooting

### VRF 引擎初始化失败

```
Error: Failed to initialize VRF: Invalid key size
```

**解决方案：** 确保私钥正好是 32 字节

```rust
let secret_key: [u8; 32] = [...];  // 必须是 [u8; 32]
manager.init_vrf(secret_key)?;
```

### VRF 证明验证失败

```
verify_vrf_response returned false
```

**可能原因：**
1. 使用了不同的公钥验证
2. 输入数据被修改
3. 证明被篡改

**调试：**
```rust
let is_valid = VRFEngine::verify(public_key, &agent_id, &proof);
println!("Proof valid: {}", is_valid);

// 检查证明内容
println!("Gamma: {:?}", proof.gamma);
println!("Output: {:?}", proof.output);
```

## 参考资源 / References

- RFC 9381 - Verifiable Random Functions (VRF)
- Meritium CLAUDE.md - 项目总体架构
- PoAW 引擎文档 - 核心经济模型

## 许可证 / License

MIT License - 与 Meritium 项目一致

---

**文档版本：** 1.0.0
**最后更新：** 2026-04-01
**维护者：** Meritium Rust Squad
