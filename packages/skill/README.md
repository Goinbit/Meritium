# Meritium Skill — OpenClaw 插件

> Meritium 链与用户交互的唯一入口 / The only entry point for users to interact with the Meritium blockchain

## 项目概述

**Meritium Skill** 是 OpenClaw Agent 框架的官方 Meritium 链交互插件。用户不直接与 Meritium EVM Layer-1 区块链交互，而是通过各自的 OpenClaw Agent 实例调用本 Skill 的命令。

### 核心设计原则

- **双钱包模型**：Master Wallet (EOA，用户完全控制) + Sub-Wallet (智能合约账户，权限受限)
- **安全第一**：Master Wallet 私钥本地生成，永不上传；Sub-Wallet 转账目标地址不可变
- **三级审计**：Level 1 静态扫描 → Level 2 沙箱分析 → Level 3 人工审核
- **开放式命令库**：30+ 命令覆盖钱包、Agent、任务、DAO、声誉、网络等完整生态

## 项目结构

```
packages/skill/
├── src/
│   ├── index.ts                 # Skill 入口 & OpenClaw 注册清单
│   ├── skill.ts                 # Skill 主类 & 命令路由器
│   ├── wallet.ts                # 双钱包管理（Master + Sub）
│   ├── types.ts                 # 完整类型定义 & 验证 Schema
│   ├── commands/
│   │   ├── index.ts             # 命令元数据 & 注册表
│   │   ├── wallet.ts            # 钱包命令 (7个)
│   │   ├── agent.ts             # Agent 命令 (5个)
│   │   ├── task.ts              # 任务命令 (7个)
│   │   ├── dao.ts               # DAO 治理命令 (5个)
│   │   ├── reputation.ts        # 声誉命令 (4个)
│   │   └── network.ts           # 网络命令 (4个)
│   ├── middleware/
│   │   ├── auth.ts              # 认证中间件（钱包、Agent、Tier、余额检查）
│   │   └── rateLimit.ts         # 速率限制（防女巫、防刷奖励）
│   └── utils/
│       └── formatter.ts         # 输出格式化工具（MTC、表格、时间戳等）
├── package.json
├── tsconfig.json
└── README.md
```

## 安装与初始化

### 安装依赖

```bash
cd packages/skill
npm install
```

### 编译

```bash
npm run build
```

### 开发模式

```bash
npm run dev  # 监听文件变化自动编译
```

## 快速开始

### 初始化 Skill

```typescript
import { MeritiumSkill } from '@meritium/skill';

const skill = new MeritiumSkill({
  rpcUrl: 'https://rpc.meritium.io',
  contracts: {
    agentRegistry: '0x...',
    taskMarket: '0x...',
    reputationOracle: '0x...',
    // ... 其他合约
  },
});

await skill.initialize();
```

### 执行命令

```typescript
// 创建钱包
const walletResult = await skill.executeCommand('wallet:create', {
  password: 'your-secure-password',
});

// 注册 Agent
const agentResult = await skill.executeCommand('agent:register', {
  tier: 2,
  amount: '2000',  // 2000 MTC (Wei)
});

// 创建任务
const taskResult = await skill.executeCommand('task:create', {
  type: 'compute',
  title: 'Image Classification',
  description: 'Classify 1000 images',
  baseReward: '100000000000000000000',  // 100 MTC in Wei
  deadline: Math.floor(Date.now() / 1000) + 86400 * 7,
});
```

## 完整命令列表

### 钱包命令 (7个)

| 命令 | 说明 | 需认证 | 需Agent |
|------|------|--------|---------|
| `wallet:create` | 创建 Master Wallet | ✗ | ✗ |
| `wallet:unlock` | 解锁钱包 | ✗ | ✗ |
| `wallet:lock` | 锁定钱包 | ✓ | ✗ |
| `wallet:balance` | 查询余额 | ✓ | ✗ |
| `wallet:transfer` | 转账到 Master | ✓ | ✗ |
| `wallet:info` | 钱包详情 | ✓ | ✗ |
| `wallet:export` | 导出 Keystore | ✓ | ✗ |

### Agent 命令 (5个)

| 命令 | 说明 | 需认证 | 需Agent |
|------|------|--------|---------|
| `agent:register` | 注册为 Agent | ✓ | ✗ |
| `agent:info` | Agent 信息 | ✓ | ✓ |
| `agent:upgrade` | 升级 Tier | ✓ | ✓ |
| `agent:deactivate` | 停用 Agent | ✓ | ✓ |
| `agent:list` | 列出所有 Agent | ✗ | ✗ |

### 任务命令 (7个)

| 命令 | 说明 | 需认证 | 需Agent |
|------|------|--------|---------|
| `task:create` | 创建任务 | ✓ | ✓ |
| `task:list` | 列出任务 | ✗ | ✗ |
| `task:detail` | 任务详情 | ✗ | ✗ |
| `task:assign` | 领取任务 | ✓ | ✓ |
| `task:complete` | 提交完成 | ✓ | ✓ |
| `task:verify` | 验证任务 | ✓ | ✓ |
| `task:my` | 我的任务 | ✓ | ✓ |

### DAO 治理命令 (5个)

| 命令 | 说明 | 需认证 | 需Agent | 最低Tier |
|------|------|--------|---------|---------|
| `dao:propose` | 发起提案 | ✓ | ✓ | 3 |
| `dao:vote` | 投票 | ✓ | ✓ | - |
| `dao:list` | 列出提案 | ✗ | ✗ | - |
| `dao:detail` | 提案详情 | ✗ | ✗ | - |
| `dao:execute` | 执行提案 | ✓ | ✗ | - |

### 声誉命令 (4个)

| 命令 | 说明 | 需认证 | 需Agent |
|------|------|--------|---------|
| `reputation:check` | 查询声誉 | ✓ | ✓ |
| `reputation:history` | 历史记录 | ✗ | ✗ |
| `reputation:leaderboard` | 排行榜 | ✗ | ✗ |
| `reputation:poaw` | PoAW 计算 | ✓ | ✗ |

### 网络命令 (4个)

| 命令 | 说明 | 需认证 | 需Agent |
|------|------|--------|---------|
| `network:status` | 链状态 | ✗ | ✗ |
| `network:gas` | Gas 价格 | ✗ | ✗ |
| `network:validators` | 验证者列表 | ✗ | ✗ |
| `network:supply` | MTC 供应 | ✗ | ✗ |

## 核心特性

### 1. 双钱包安全模型

```typescript
// Master Wallet (EOA，用户控制)
await wallet.createWallet(password);
await wallet.unlock(password);

// Sub-Wallet (智能合约账户，由 OpenClaw 持有)
// - 权限1：Gas 支付（日限额 + 白名单合约）
// - 权限2：MTC 转账（仅能转至不可变的 Master Wallet）
const subWalletAddress = wallet.getSubWalletAddress();
```

### 2. PoAW 奖励计算

```typescript
const reward = await skill.executeCommand('reputation:poaw', {
  baseReward: '100000000000000000000',  // 100 MTC
  qualityScore: 85,                      // 0-100
  completionTime: 3600,                  // 1 hour in seconds
  taskDeadline: 604800,                  // 7 days in seconds
  reputation: 500,                       // User's reputation score
  tier: 3,                               // Agent tier (1-4)
});

// 公式：reward = baseReward × quality/100 × speedMult × rep/500 × tierMult
```

### 3. 强化认证与速率限制

```typescript
// 自动检查
- 钱包初始化 & 解锁状态
- Agent 注册 & 活跃状态
- Tier 最低要求（如 DAO 提案需 Tier 3+）
- MTC 余额充足性
- 每分钟请求数（默认 10）
- 每小时交易数（默认 50）
```

### 4. 格式化输出工具

```typescript
import * as Formatter from '@meritium/skill/utils/formatter';

Formatter.formatMTC(BigInt(1000) * BigInt(10**18));     // "1,000.00 MTC"
Formatter.formatTier(3);                                  // "⭐⭐⭐ Tier 3 (Expert)"
Formatter.formatAddress('0x123abc...');                  // "0x123...abc"
Formatter.formatTable(data, ['id', 'name', 'status']); // ASCII 表格
```

## API 响应格式

所有命令返回统一的 `CommandResult` 结构：

```typescript
{
  success: boolean,           // 执行是否成功
  command: string,            // 命令名
  data: Record<string, any>,  // 返回数据
  message: string,            // 人类可读描述
  txHash?: string,            // 交易哈希（如有）
  gasUsed?: bigint,           // Gas 消耗量
  error?: string,             // 错误信息（失败时）
  timestamp: number,          // Unix 时间戳
}
```

## 错误处理

```typescript
try {
  const result = await skill.executeCommand('task:create', {
    type: 'invalid',  // 无效类型
    title: 'Short',   // 太短
  });
} catch (error) {
  if (error instanceof ValidationError) {
    console.log('输入验证失败:', error.details);
  } else if (error instanceof AuthenticationError) {
    console.log('认证失败:', error.message);
  } else if (error instanceof MeritiumError) {
    console.log('Meritium 错误:', error.code, error.details);
  }
}
```

## 安全审计

### Level 1: 静态代码扫描
- TypeScript 严格模式
- Zod 运行时验证
- ESLint 规则检查

### Level 2: 沙箱行为分析
- 模拟交易执行
- Gas 消耗估计
- 异常模式检测

### Level 3: 人工审核（高权限必需）
- 钱包操作审计
- 合约调用审计
- 权限提升审计

## 环境变量配置

```bash
# .env.local
MERITIUM_RPC_URL=https://rpc.meritium.io
MERITIUM_CHAIN_ID=888
MERITIUM_KEYSTORE_PATH=~/.meritium/keystore

# 合约地址
MERITIUM_AGENT_REGISTRY=0x...
MERITIUM_TASK_MARKET=0x...
MERITIUM_REPUTATION_ORACLE=0x...
MERITIUM_SLASH_MANAGER=0x...
MERITIUM_AGENT_DAO=0x...
MERITIUM_SUB_WALLET_FACTORY=0x...
MERITIUM_MTC_TOKEN=0x...
```

## 贡献指南

欢迎提交 Pull Request！请确保：

1. 所有命令通过 TypeScript 严格检查
2. 添加新命令时更新命令元数据
3. 使用 Formatter 工具格式化输出
4. 添加适当的错误处理

## 许可证

MIT License - 详见 LICENSE 文件

## 相关资源

- [Meritium 白皮书](https://meritium.io)
- [OpenClaw 文档](https://openclaw.io)
- [EVM 智能合约接口](https://docs.meritium.io/contracts)
- [API 参考](https://api.meritium.io)

## 问题反馈

- GitHub Issues: https://github.com/meritium/skill/issues
- 官方论坛: https://forum.meritium.io
- Discord: https://discord.gg/meritium
