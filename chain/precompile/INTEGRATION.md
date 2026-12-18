# Agent Precompile 集成指南 / Integration Guide

本文档说明如何将 Agent Precompile `0x10` 集成到 Monad Fork 的执行层。

## 1. 执行层集成点 / Execution Layer Integration Point

Monad 的执行层需要识别并调度对预编译地址的调用。通常在 `chain/execution/executor.rs` 或 `interpreter.rs` 中：

```rust
// 伪代码示例
use meritium_precompile::AgentPrecompile;

fn execute_precompiled(
    address: Address,
    input: &[u8],
    gas_limit: u64,
    state: &mut dyn StateBackend,
) -> Result<(u64, Vec<u8>), ExecutionError> {
    match address {
        // ... 其他预编译地址 ...

        // Agent Precompile at 0x10
        AGENT_PRECOMPILE_ADDRESS => {
            let mut precompile = AgentPrecompile::new();

            // 从链上状态加载所有 Agent 记录
            load_agent_records_from_state(&mut precompile, state)?;

            // 执行预编译调用
            precompile.execute(input, gas_limit)
                .map_err(|e| ExecutionError::PrecompileError(e))
        }

        _ => Err(ExecutionError::UnknownPrecompile(address)),
    }
}
```

### 1.1 地址定义

在 `chain/execution/mod.rs` 或 `chain/precompile/mod.rs` 中定义：

```rust
/// Agent Precompile 预编译合约地址
pub const AGENT_PRECOMPILE_ADDRESS: Address = Address::from_bytes([
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x10,
]);

/// 检查是否为预编译地址
pub fn is_precompiled(address: &Address) -> bool {
    matches!(address, AGENT_PRECOMPILE_ADDRESS)
}
```

## 2. 状态接口 / State Interface

Agent 记录需要存储在链的状态树中。建议使用专用的 Agent State Partition：

### 2.1 存储结构

```
StateRoot
└── AgentStatePartition (地址前缀: 0x01)
    ├── agent_id_index (AgentId → AgentRecord)
    ├── wallet_index (Address → AgentId)
    └── metadata (统计信息)
```

### 2.2 Rust 接口

```rust
// 在 chain/state/mod.rs 中定义
pub trait AgentStateBackend {
    fn get_agent_record(&self, agent_id: &AgentId) -> Option<AgentRecord>;
    fn set_agent_record(&mut self, agent_id: AgentId, record: AgentRecord) -> Result<()>;
    fn get_agent_by_wallet(&self, wallet: &Address) -> Option<AgentId>;
    fn set_wallet_mapping(&mut self, wallet: Address, agent_id: AgentId) -> Result<()>;
}

// 实现加载和卸载
impl AgentPrecompile {
    /// 从状态树加载所有 Agent 记录
    pub fn load_from_state<B: AgentStateBackend>(
        &mut self,
        state: &B,
        agent_ids: Vec<AgentId>,
    ) -> Result<()> {
        for agent_id in agent_ids {
            if let Some(record) = state.get_agent_record(&agent_id) {
                self.register_agent(record)?;
            }
        }
        Ok(())
    }
}
```

## 3. EVM 调用流程 / EVM Call Flow

```
┌─ Solidity 合约调用 ──────┐
│  CALL 0x10, input        │
└──────────┬────────────────┘
           │
           ├─► 执行层识别预编译地址
           │
           ├─► 解析函数选择器和参数
           │
           ├─► AgentPrecompile::execute()
           │   ├─ 验证 gas
           │   ├─ 执行相应函数
           │   └─ 返回 (gas_used, output)
           │
           └─► 写入返回值到内存/栈
```

## 4. Gas 计量集成 / Gas Metering Integration

在 EVM 执行引擎中处理预编译的 gas：

```rust
// 伪代码
fn execute_call(
    address: Address,
    input: &[u8],
    gas_available: u64,
) -> Result<CallResult> {
    if is_precompiled(&address) {
        match address {
            AGENT_PRECOMPILE_ADDRESS => {
                // 预留最小 gas
                let min_gas = gas::AGENT_LOOKUP_GAS;
                if gas_available < min_gas {
                    return Err(OutOfGas);
                }

                let (gas_used, output) = execute_precompiled(...)?;

                return Ok(CallResult {
                    gas_remaining: gas_available - gas_used,
                    output,
                    status: Success,
                });
            }
            _ => { /* ... */ }
        }
    }

    // 普通合约调用...
}
```

## 5. Solidity 接口集成 / Solidity Interface Integration

### 5.1 预编译合约接口定义

**文件：** `contracts/interfaces/IAgentPrecompile.sol`

```solidity
// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.0;

/**
 * @title IAgentPrecompile
 * @dev Meritium Agent Precompile Contract at address 0x10
 *
 * Agent 预编译合约接口，提供高效的 Agent 身份验证和查询。
 */
interface IAgentPrecompile {
    /**
     * 验证 Agent 身份绑定
     * @param agentId Agent 唯一标识符（32 字节）
     * @param wallet Master Wallet 地址
     * @return true 如果绑定关系正确
     */
    function verifyAgent(bytes32 agentId, address wallet)
        external view returns (bool);

    /**
     * 根据钱包查询 Agent ID
     * @param wallet 钱包地址
     * @return agentId 对应的 Agent 标识符（32 字节），未注册返回全零值
     */
    function getAgentId(address wallet)
        external view returns (bytes32);

    /**
     * 根据 Agent ID 查询钱包
     * @param agentId Agent 标识符
     * @return wallet 绑定的钱包地址，未注册返回零地址
     */
    function getWallet(bytes32 agentId)
        external view returns (address);

    /**
     * 检查 Agent 是否已注册
     * @param agentId Agent 标识符
     * @return true 如果已注册
     */
    function isRegistered(bytes32 agentId)
        external view returns (bool);

    /**
     * 查询 Agent 质押等级
     * @param agentId Agent 标识符
     * @return tier 等级值 (1-4)，未注册返回 0
     */
    function getAgentTier(bytes32 agentId)
        external view returns (uint8);

    /**
     * 查询 Agent 声誉分
     * @param agentId Agent 标识符
     * @return reputation 声誉分 (0-500)，未注册返回 0
     */
    function getReputation(bytes32 agentId)
        external view returns (uint16);
}
```

### 5.2 在 Agent Registry 中使用

**文件：** `contracts/AgentRegistry.sol`

```solidity
// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.0;

import "./interfaces/IAgentPrecompile.sol";

/**
 * @title AgentRegistry
 * @dev Agent 注册合约，与预编译合约交互
 */
contract AgentRegistry {
    // Agent 预编译合约实例
    IAgentPrecompile private constant AGENT_PRECOMPILE =
        IAgentPrecompile(0x0000000000000000000000000000000000000010);

    event AgentRegistered(bytes32 indexed agentId, address indexed wallet, uint8 tier);
    event TierUpdated(bytes32 indexed agentId, uint8 newTier);

    mapping(bytes32 => uint256) public agentStakeAmount;
    mapping(bytes32 => bool) public isAgentVerified;

    /**
     * 注册新的 Agent（仅限已验证的身份）
     */
    function registerAgent(
        bytes32 agentId,
        uint8 tier
    ) external payable {
        // 验证身份绑定
        require(
            AGENT_PRECOMPILE.verifyAgent(agentId, msg.sender),
            "Agent verification failed"
        );

        // 验证质押金额
        uint256 requiredStake = getTierStakeRequirement(tier);
        require(msg.value >= requiredStake, "Insufficient stake");

        agentStakeAmount[agentId] = msg.value;
        isAgentVerified[agentId] = true;

        emit AgentRegistered(agentId, msg.sender, tier);
    }

    /**
     * 获取 Agent 声誉分（通过预编译）
     */
    function getAgentReputation(bytes32 agentId)
        external view returns (uint16)
    {
        return AGENT_PRECOMPILE.getReputation(agentId);
    }

    /**
     * 验证调用者是否为特定 Agent 的所有者
     */
    modifier onlyAgentOwner(bytes32 agentId) {
        require(
            AGENT_PRECOMPILE.getWallet(agentId) == msg.sender,
            "Not agent owner"
        );
        _;
    }

    /**
     * 获取质押等级要求
     */
    function getTierStakeRequirement(uint8 tier)
        public pure returns (uint256)
    {
        if (tier == 1) return 500 ether;
        if (tier == 2) return 2000 ether;
        if (tier == 3) return 5000 ether;
        if (tier == 4) return 15000 ether;
        revert("Invalid tier");
    }
}
```

### 5.3 在任务市场中使用

**文件：** `contracts/TaskMarket.sol`

```solidity
// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.0;

import "./interfaces/IAgentPrecompile.sol";

contract TaskMarket {
    IAgentPrecompile private constant AGENT_PRECOMPILE =
        IAgentPrecompile(0x0000000000000000000000000000000000000010);

    struct Task {
        uint256 taskId;
        address creator;
        bytes32 assignedAgent;
        uint256 reward;
        TaskStatus status;
    }

    enum TaskStatus { Pending, Assigned, Completed, Cancelled }

    mapping(uint256 => Task) public tasks;
    uint256 public taskCounter;

    /**
     * 分配任务给 Agent，基于质押等级计算奖励倍数
     */
    function assignTask(uint256 taskId, bytes32 agentId, uint256 baseReward)
        external
    {
        require(AGENT_PRECOMPILE.isRegistered(agentId), "Agent not registered");

        // 获取 Agent 信息
        uint8 tier = AGENT_PRECOMPILE.getAgentTier(agentId);
        uint16 reputation = AGENT_PRECOMPILE.getReputation(agentId);

        // 计算最终奖励：baseReward × (reputation/500) × tierMultiplier
        uint256 finalReward = calculateReward(baseReward, tier, reputation);

        Task storage task = tasks[taskId];
        task.assignedAgent = agentId;
        task.reward = finalReward;
        task.status = TaskStatus.Assigned;
    }

    /**
     * 计算 Agent 奖励
     */
    function calculateReward(
        uint256 baseReward,
        uint8 tier,
        uint16 reputation
    ) internal pure returns (uint256) {
        uint256 tierMultiplier = getTierMultiplier(tier);
        uint256 reputationFactor = (reputation + 1) * 100 / 500; // 最少 0.2 倍
        return baseReward * tierMultiplier / 100 * reputationFactor / 100;
    }

    /**
     * 获取质押等级倍数（百倍表示）
     */
    function getTierMultiplier(uint8 tier)
        internal pure returns (uint256)
    {
        if (tier == 1) return 100;   // 1.0×
        if (tier == 2) return 150;   // 1.5×
        if (tier == 3) return 220;   // 2.2×
        if (tier == 4) return 350;   // 3.5×
        return 0;
    }
}
```

## 6. 测试集成 / Testing Integration

### 6.1 单元测试

Rust 侧测试已包含在 `agent_precompile.rs` 中。运行：

```bash
cargo test --lib agent_precompile
```

### 6.2 集成测试

**文件：** `tests/agent_precompile_integration.rs`

```rust
#[cfg(test)]
mod tests {
    use meritium_precompile::*;
    use crate::chain::execution::execute_precompiled;

    #[test]
    fn test_agent_precompile_integration() {
        // 1. 创建执行环境
        let mut executor = TestExecutor::new();

        // 2. 注册 Agent
        let agent_id = AgentId::new([1u8; 32]);
        let wallet = Address::new([2u8; 20]);
        let record = AgentRecord::new(agent_id, wallet, AgentTier::Tier2, 1000);
        executor.state_mut().register_agent(record).unwrap();

        // 3. 构建 CALL 输入
        let mut input = Vec::new();
        input.extend_from_slice(&[0x73, 0x6f, 0x42, 0xf1]); // getAgentId selector
        input.extend_from_slice(&abi::encode_address(&wallet)[12..]);

        // 4. 执行预编译调用
        let (gas_used, output) = execute_precompiled(
            AGENT_PRECOMPILE_ADDRESS,
            &input,
            100000,
            executor.state(),
        ).unwrap();

        // 5. 验证结果
        assert_eq!(gas_used, 4700);
        assert_eq!(&output[..], agent_id.as_bytes());
    }
}
```

### 6.3 Solidity 测试

**文件：** `test/AgentRegistry.test.sol`

```solidity
// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.0;

import "forge-std/Test.sol";
import "../contracts/AgentRegistry.sol";

contract AgentRegistryTest is Test {
    AgentRegistry registry;
    IAgentPrecompile agentPrecompile;

    function setUp() public {
        registry = new AgentRegistry();
        agentPrecompile = IAgentPrecompile(0x0000000000000000000000000000000000000010);
    }

    function testAgentPrecompileCall() public view {
        bytes32 agentId = keccak256(abi.encodePacked(msg.sender, uint256(0)));

        // 调用预编译
        bool isReg = agentPrecompile.isRegistered(agentId);
        // 注册前应为 false
        assertFalse(isReg);
    }
}
```

## 7. 部署步骤 / Deployment Steps

1. **编译预编译**
   ```bash
   cd chain/precompile
   cargo build --release
   ```

2. **集成到 Monad Fork**
   - 复制模块文件到 `chain/precompile/`
   - 更新 `chain/execution/mod.rs` 的预编译分发

3. **更新创世块**
   - 确保预编译代码在初始化时加载到 `0x10`

4. **测试网部署**
   ```bash
   cargo test --test agent_precompile_integration
   ```

5. **主网前检查清单**
   - [ ] 所有单元测试通过
   - [ ] 集成测试覆盖所有函数
   - [ ] Gas 成本测量准确
   - [ ] 安全审计完成
   - [ ] 性能基准满足需求

## 8. 常见问题 / FAQ

**Q: 预编译合约可以存储状态吗？**
A: 本实现中预编译合约本身无状态，所有状态存储在链的 State Trie 中的专用 Agent Partition。这保证了一致性和可审计性。

**Q: 如何向预编译添加新函数？**
A:
1. 在 `agent_precompile.rs` 中添加新方法
2. 在 `selectors` 模块中计算函数选择器
3. 在 `execute()` 中添加分支
4. 实现 ABI 编解码
5. 添加单元测试

**Q: Gas 成本是如何确定的？**
A: 基于 EVM 预编译标准：
- 冷 SLOAD（每次）：2100 gas
- 哈希计算：~30-40 gas
- 比较操作：~3-10 gas

**Q: 预编译是否支持交易回滚？**
A: 是的。如果交易失败（Gas 不足等），所有预编译调用的效果都将回滚。

## 9. 参考资源 / References

- Ethereum Yellow Paper - Precompiled Contracts
- Solidity ABI Specification
- EVM Gas Schedule
- Monad 执行引擎文档

---

**最后更新：2026年4月** | **集成责任人：Monad Fork 技术负责人**
