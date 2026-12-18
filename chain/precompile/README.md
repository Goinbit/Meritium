# Meritium Agent Precompile `0x10`

Agent 预编译合约是 Meritium 区块链的核心基础设施，实现在地址 `0x0000000000000000000000000000000000000010`。

## 概述 / Overview

预编译合约在客户端代码中原生实现（而非 Solidity），提供最高性能的 Agent 身份验证和状态查询功能。每个 Agent 有唯一的 `agentId`（32 字节），绑定到用户的 Master Wallet 账户。

**核心职责：**
- Agent 身份验证：确保 agentId 和 wallet 的绑定关系正确
- 快速查询：支持 O(1) 时间复杂度的身份和状态查询
- Gas 计量：严格的 gas 成本控制，防止滥用

## 模块结构 / Module Structure

```
precompile/
├── mod.rs                  # 模块入口，导出公共 API
├── types.rs                # 核心类型定义
├── gas.rs                  # Gas 计量常量与函数
├── abi.rs                  # ABI 编解码工具
├── agent_precompile.rs     # 预编译合约核心实现
├── Cargo.toml              # 包配置
└── README.md               # 本文件
```

### 1. `types.rs` — 类型定义

定义所有核心类型：

- **`AgentId([u8; 32])`** — Agent 唯一标识符
  - 通常由 `Keccak256(Master Wallet || nonce)` 生成

- **`Address([u8; 20])`** — 以太坊账户地址
  - Master Wallet 或 Sub-Wallet

- **`AgentTier`** — 质押等级枚举
  - Tier1: 500 MTC, 倍数 1.0×
  - Tier2: 2,000 MTC, 倍数 1.5×
  - Tier3: 5,000 MTC, 倍数 2.2×
  - Tier4: 15,000 MTC, 倍数 3.5×

- **`AgentRecord`** — Agent 完整记录
  - agent_id, wallet, tier, reputation, registered_at, task_count, slash_count

- **`PrecompileError`** — 错误类型枚举
  - OutOfGas, InvalidSelector, AgentNotFound, VerificationFailed 等

- **`PrecompileResult<T>`** — 标准 Result 类型

### 2. `gas.rs` — Gas 计量

所有操作的 Gas 成本常量：

```rust
pub const AGENT_VERIFY_GAS: u64 = 4700;      // 验证身份绑定（最多 2 次冷 SLOAD）
pub const AGENT_LOOKUP_GAS: u64 = 4700;      // 查询 agentId 或钱包（最多 2 次冷 SLOAD）
pub const AGENT_TIER_GAS: u64 = 4700;        // 查询质押等级（2 次冷 SLOAD）
pub const AGENT_REPUTATION_GAS: u64 = 4700;  // 查询声誉分（2 次冷 SLOAD）
pub const AGENT_IS_REGISTERED_GAS: u64 = 2600; // 存在性检查（单次冷 SLOAD）
pub const AGENT_COMPUTE_GAS: u64 = 15;       // 计算密集型操作
pub const AGENT_MEMORY_GAS: u64 = 3;         // 内存使用
```

**Gas 计算逻辑：**
- 基础操作：4700 gas（双槽读取）或 2600 gas（`isRegistered` 单槽读取）
- 输入处理：每 32 字节 6 gas
- Keccak256 哈希：30 + 6*words gas

### 3. `abi.rs` — ABI 编解码

标准 Solidity ABI 编码/解码工具：

```rust
// 编码函数
pub fn encode_address(addr: &Address) -> Vec<u8>
pub fn encode_bytes32(data: &[u8; 32]) -> Vec<u8>
pub fn encode_uint256(value: u64) -> Vec<u8>
pub fn encode_bool(value: bool) -> Vec<u8>

// 解码函数
pub fn decode_address(data: &[u8], offset: usize) -> PrecompileResult<Address>
pub fn decode_bytes32(data: &[u8], offset: usize) -> PrecompileResult<[u8; 32]>
pub fn decode_uint256(data: &[u8], offset: usize) -> PrecompileResult<u64>
pub fn decode_bool(data: &[u8], offset: usize) -> PrecompileResult<bool>

// 工具函数
pub fn compute_selector(signature: &str) -> [u8; 4]  // Keccak256 前 4 字节
```

**编码规则：**
- 所有值填充至 32 字节对齐边界
- address: 左侧填充 12 个零字节
- uint256: 左侧填充至 32 字节
- bytes32: 直接 32 字节
- bool: 32 字节，值为 0 或 1

### 4. `agent_precompile.rs` — 核心实现

六个预编译函数的实现：

#### 4.1 verifyAgent(bytes32 agentId, address wallet) → bool
验证 agentId 和 wallet 是否绑定。

**选择器：** `0x85504c3f`

**参数：**
- agentId: 32 字节的 Agent 标识符
- wallet: 20 字节的钱包地址

**返回值：** true 如果绑定关系正确，否则 false

**Gas 成本：** 4700 gas

**用例：** Agent Registry 合约调用此函数确认身份

```solidity
bool result = IAgentPrecompile(0x10).verifyAgent(agentId, msg.sender);
require(result, "Agent verification failed");
```

#### 4.2 getAgentId(address wallet) → bytes32
根据钱包地址查询对应的 agentId。

**选择器：** `0x736f42f1`

**参数：**
- wallet: 20 字节的钱包地址

**返回值：** 对应的 agentId（32 字节）；如未注册返回全零值

**Gas 成本：** 4700 gas

**用例：** 快速查询钱包关联的 Agent

```solidity
bytes32 agentId = IAgentPrecompile(0x10).getAgentId(msg.sender);
```

#### 4.3 getWallet(bytes32 agentId) → address
根据 agentId 查询绑定的钱包地址。

**选择器：** `0x697b79e5`

**参数：**
- agentId: 32 字节的 Agent 标识符

**返回值：** 绑定的钱包地址（20 字节）；如未注册返回零地址

**Gas 成本：** 4700 gas

**用例：** 逆向查询 Agent 所有者钱包

```solidity
address wallet = IAgentPrecompile(0x10).getWallet(agentId);
```

#### 4.4 isRegistered(bytes32 agentId) → bool
检查 Agent 是否已注册。

**选择器：** `0x3d3e1996`

**参数：**
- agentId: 32 字节的 Agent 标识符

**返回值：** true 如果已注册，否则 false

**Gas 成本：** 2600 gas

**用例：** 条件检查，在分配任务前验证 Agent 存在

```solidity
require(IAgentPrecompile(0x10).isRegistered(agentId), "Agent not registered");
```

#### 4.5 getAgentTier(bytes32 agentId) → uint8
查询 Agent 的质押等级（1-4）。

**选择器：** `0x8ca719ce`

**参数：**
- agentId: 32 字节的 Agent 标识符

**返回值：** 质押等级（1-4）；如未注册返回 0

**Gas 成本：** 4700 gas

**用例：** 任务分配时根据等级确定奖励倍数

```solidity
uint8 tier = IAgentPrecompile(0x10).getAgentTier(agentId);
uint256 multiplier = getTierMultiplier(tier);
```

#### 4.6 getReputation(bytes32 agentId) → uint16
查询 Agent 的声誉分（0-500）。

**选择器：** `0x5a1c253b`

**参数：**
- agentId: 32 字节的 Agent 标识符

**返回值：** 声誉分（0-500）；如未注册返回 0

**Gas 成本：** 4700 gas

**用例：** PoAW 评分计算中作为系数

```solidity
uint16 reputation = IAgentPrecompile(0x10).getReputation(agentId);
uint256 reward = baseReward * (reputation + 1) / 500;
```

## 集成指南 / Integration Guide

### 在 Monad Fork 中集成

1. **客户端代码修改** (`chain/execution/precompiles.rs` 或类似位置)

```rust
use meritium_precompile::AgentPrecompile;

pub fn apply_precompile(
    address: &Address,
    input: &[u8],
    gas_limit: u64,
) -> PrecompileResult<(u64, Vec<u8>)> {
    match address {
        0x0000000000000000000000000000000000000010 => {
            let mut precompile = AgentPrecompile::new();
            // 从链上状态加载 Agent 记录...
            precompile.execute(input, gas_limit)
        }
        _ => Err(PrecompileError::InvalidSelector),
    }
}
```

2. **Solidity 接口** (contracts/interfaces/IAgentPrecompile.sol)

```solidity
pragma solidity ^0.8.0;

interface IAgentPrecompile {
    function verifyAgent(bytes32 agentId, address wallet) external view returns (bool);
    function getAgentId(address wallet) external view returns (bytes32);
    function getWallet(bytes32 agentId) external view returns (address);
    function isRegistered(bytes32 agentId) external view returns (bool);
    function getAgentTier(bytes32 agentId) external view returns (uint8);
    function getReputation(bytes32 agentId) external view returns (uint16);
}
```

3. **合约调用** (contracts/AgentRegistry.sol)

```solidity
import "./interfaces/IAgentPrecompile.sol";

contract AgentRegistry {
    IAgentPrecompile private constant AGENT_PRECOMPILE =
        IAgentPrecompile(0x0000000000000000000000000000000000000010);

    function registerAgent(bytes32 agentId) external {
        require(
            AGENT_PRECOMPILE.verifyAgent(agentId, msg.sender),
            "Agent verification failed"
        );
        // 注册逻辑...
    }
}
```

## 单元测试 / Unit Tests

每个模块都包含完整的单元测试。运行测试：

```bash
cargo test
```

**测试覆盖：**
- types.rs: AgentId 创建、AgentTier 属性、AgentRecord 变更
- gas.rs: Gas 成本计算、Gas 检查
- abi.rs: 编码/解码往返、多值编码
- agent_precompile.rs: 所有六个函数的执行、错误处理、多 Agent 场景

## Gas 成本分析 / Gas Cost Analysis

| 操作 | Gas 成本 | 说明 |
|------|---------|------|
| verifyAgent | 4700 | 2 次冷 SLOAD（4200）+ 500 计算余量 |
| getAgentId | 4700 | 2 次冷 SLOAD（4200）+ 500 计算余量 |
| getWallet | 4700 | 2 次冷 SLOAD（4200）+ 500 计算余量 |
| isRegistered | 2600 | 1 次冷 SLOAD（2100）+ 500 计算余量 |
| getAgentTier | 4700 | 2 次冷 SLOAD（4200）+ 500 计算余量 |
| getReputation | 4700 | 2 次冷 SLOAD（4200）+ 500 计算余量 |

**参考：**
- 冷 SLOAD（EIP-2929，状态读取）：2100 gas
- Keccak256 哈希：30 + 6*words gas
- KECCAK256(32 字节）：36 gas

## 安全考虑 / Security Considerations

1. **Gas DoS 防护**
   - 每个操作有明确的 gas 成本上限
   - VRF 随机抽查防止大规模刷奖励

2. **身份验证**
   - verifyAgent 确保 agentId 和 wallet 绑定的一对一关系
   - 防止 Agent ID 冒充

3. **状态一致性**
   - Agent 记录不可直接修改（仅通过上层 Registry 合约）
   - 删除操作需多签或时间锁

4. **输入验证**
   - 严格检查输入长度和格式
   - 无效选择器返回明确错误

## 新增操作码 / New Opcodes

支持两个新增的虚拟操作码用于 PoAW 计量：

```rust
pub const AGENT_COMPUTE_GAS: u64 = 15;   // 计算密集型任务
pub const AGENT_MEMORY_GAS: u64 = 3;     // 内存扩展
```

这些可在合约中通过汇编调用或在 EVM 执行层实现。

## 依赖 / Dependencies

- `hex`: 十六进制编码/解码
- `sha2`: SHA-256 哈希（fallback）
- `tiny-keccak`（可选）：Keccak-256 哈希

## Cargo 特性 / Cargo Features

- `keccak` (默认): 使用 tiny-keccak 库实现 Keccak256

```toml
# 使用 SHA-256 fallback 构建（仅测试用）
cargo build --no-default-features
```

## 性能 / Performance

- **时间复杂度：** O(1) 对所有操作
- **空间复杂度：** O(n)，n = 注册的 Agent 数量
- **典型 Gas 消耗：** 2600-4700 gas/调用

## 扩展性 / Extensibility

未来的扩展点：
1. 增加 `claimReward(bytes32 agentId, uint256 amount)` 函数
2. 支持 Agent 元数据查询（类型、技能、地区等）
3. 与 ReputationOracle 直接集成以实时更新声誉分

## 贡献 / Contributing

请参照项目主 README.md 的贡献指南。提交 PR 时：
- 包含单元测试
- 更新文档和注释
- 运行 `cargo test` 确保所有测试通过
- 遵守中英双语注释规范

## 许可证 / License

Apache License 2.0

---

**最后更新：2026年4月** | **作者：Meritium Rust Squad Agent**
