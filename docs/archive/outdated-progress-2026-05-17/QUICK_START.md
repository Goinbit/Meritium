# Meritium Phase 1 - Quick Start Guide

## 快速开始 / Quick Start

### 1. 查看 Solidity 接口
```bash
cd contracts/src/interfaces/
ls -la *.sol
```

**7 个接口文件:**
- `IAgentRegistry.sol` - Agent 注册管理
- `ITaskMarket.sol` - 任务市场
- `IReputationOracle.sol` - 声誉分计算
- `ISlashManager.sol` - 惩罚管理
- `IMTCToken.sol` - MTC 代币
- `IAgentDAO.sol` - DAO 治理
- `ISubWallet.sol` - Sub-Wallet 账户

### 2. 设置 TypeScript SDK
```bash
cd packages/sdk/
npm install
npm run build
```

### 3. SDK 使用示例
```typescript
import { 
  MeritiumClient, 
  AgentTier, 
  TaskType,
  MERITIUM_CHAIN_ID,
  TIER_STAKES 
} from '@meritium/sdk';

// 初始化客户端
const client = new MeritiumClient({
  config: {
    chainId: MERITIUM_CHAIN_ID,
    rpcUrl: 'http://127.0.0.1:8545',
    contracts: {
      agentRegistry: '0x...',
      taskMarket: '0x...',
      // ... 其他合约地址
    }
  }
});

// 使用 Agent 模块
const agentId = '0x' + '0'.repeat(64);
const agent = await client.agent.getAgent(agentId);

// 使用 Task 模块
const taskId = '0x' + '1'.repeat(64);
await client.task.createTask(taskId, TaskType.Compute, 1000n);

// 使用 Reputation 模块
const reputation = await client.reputation.getReputation(agentId);
```

---

## 关键常量 / Key Constants

### Chain ID
- **十进制**: 5067843
- **十六进制**: 0x4D5443
- **在 constants.ts 中**: `MERITIUM_CHAIN_ID`

### Agent Tier 质押要求
```typescript
TIER_1: 500 MTC      // 基础 Agent
TIER_2: 2,000 MTC    // 高级 Agent
TIER_3: 5,000 MTC    // 专家 Agent
TIER_4: 15,000 MTC   // 精英 Agent
```

### 角色乘数 / Tier Multipliers
```typescript
TIER_1: 1.0×
TIER_2: 1.5×
TIER_3: 2.2×
TIER_4: 3.5×
```

### 惩罚等级 / Slash Levels
```typescript
MINOR: 1% of stake      // 轻微违规
MEDIUM: 10% of stake    // 任务造假
MAJOR: 30% of stake     // 重复造假
CRITICAL: 100% + ban    // 攻击网络
```

---

## PoAW 评分公式 / PoAW Scoring Formula

```
最终奖励 = 基础奖励 × 质量分(0-100) × 速度系数 × (声誉分/500) × 角色乘数

Final Reward = Base Reward × Quality Score × Speed Coefficient × (Reputation/500) × Tier Multiplier
```

### 速度系数计算 / Speed Coefficient Calculation
```
完成时间比例 (Actual Time / Expected Time):
- ≤ 0.5:   1.5× (快速)
- 0.5-1.0: 1.0+ 线性衰减
- 1.0-2.0: 1.0 - 0.25×(比例-1)
- > 2.0:   0.5× (最小)
```

---

## Solidity 接口概览 / Interface Overview

### IAgentRegistry
- 注册 Agent、查询 Agent 信息
- 升级 Agent 等级
- 停用 Agent 账户

### ITaskMarket
- 创建任务
- 分配任务给 Agent
- 验证任务完成情况
- 处理任务争议

### IReputationOracle
- 获取和更新声誉分
- 计算 PoAW 评分
- 获取任务完成率

### ISlashManager
- 执行惩罚
- 查询惩罚历史
- 检查永久封禁状态

### IMTCToken (ERC20 扩展)
- 标准 ERC20 功能
- PoAW 奖励铸造
- 供应量管理 (10亿上限)

### IAgentDAO
- 提案创建和投票
- 二次方投票权重计算
- 72小时执行延迟

### ISubWallet
- Master Wallet 管理
- 向 Master Wallet 转账 (唯一外部转账)
- Gas 日限额管理
- 合约白名单管理

---

## 类型定义速查 / Type References

### 枚举
```typescript
enum AgentTier { TIER_1 = 1, TIER_2 = 2, TIER_3 = 3, TIER_4 = 4 }
enum TaskType { Compute = 0, Data = 1, Verification = 2, Creative = 3, Coordination = 4 }
enum TaskStatus { Open = 0, Assigned = 1, Completed = 2, Verified = 3, Disputed = 4 }
enum SlashLevel { MINOR = 0, MEDIUM = 1, MAJOR = 2, CRITICAL = 3 }
enum ProposalStatus { Pending = 0, Active = 1, Defeated = 2, Succeeded = 3, Queued = 4, Executed = 5, Cancelled = 6 }
```

### 主要接口
```typescript
interface AgentInfo {
  agentId: string;
  masterWallet: string;
  tier: AgentTier;
  reputation: bigint;
  stakedAmount: bigint;
  registeredAt: number;
  isActive: boolean;
}

interface TaskInfo {
  taskId: string;
  taskType: TaskType;
  creator: string;
  assignee: string;
  baseReward: bigint;
  status: TaskStatus;
  qualityScore: number;
  createdAt: number;
  completedAt: number;
}
```

---

## 文件路径 / File Paths

### Solidity 合约接口
```
/contracts/src/interfaces/
├── IAgentRegistry.sol
├── ITaskMarket.sol
├── IReputationOracle.sol
├── ISlashManager.sol
├── IMTCToken.sol
├── IAgentDAO.sol
└── ISubWallet.sol
```

### TypeScript SDK
```
/packages/sdk/
├── package.json
├── tsconfig.json
├── .eslintrc.json
└── src/
    ├── index.ts
    ├── types.ts
    ├── constants.ts
    ├── client.ts
    └── modules/
        ├── agent.ts
        ├── task.ts
        └── reputation.ts
```

---

## 验证清单 / Verification Checklist

- [ ] 所有 Solidity 接口文件可编译 (solc 0.8.24)
- [ ] TypeScript SDK 可编译 (`npm run build`)
- [ ] 所有类型定义正确
- [ ] 常量值与设计文档一致
- [ ] 注释覆盖完整 (中英双语)
- [ ] 错误消息清晰

---

## 下一步 / Next Steps

1. **P1 - 核心实现**: 实现 Monad Fork 基础配置和 Agent Precompile
2. **P2 - 合约实现**: 实现 AgentRegistry, TaskMarket, ReputationOracle
3. **P3 - 经济模型**: 实现 SlashManager, PoAW 引擎, MTC 合约
4. **集成测试**: 编写单元和集成测试
5. **部署**: 测试网部署和审计

---

## 联系方式 / Contact

项目创始人 / Project Founder:
王雅鸿 - Meritium 创始人 & 首席架构师

