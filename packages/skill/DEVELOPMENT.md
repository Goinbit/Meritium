# Meritium Skill 开发指南

> 本文档为开发者提供详细的开发、测试、贡献指南

## 开发环境设置

### 前置条件

- Node.js 16+
- npm 8+ 或 yarn 3+
- TypeScript 5.0+
- Git

### 初始化开发环境

```bash
# 克隆仓库（如果还未克隆）
cd packages/skill

# 安装依赖
npm install

# 创建本地环境配置
cp .env.example .env.local

# 编译 TypeScript
npm run build

# 启动开发模式（监听文件变化）
npm run dev
```

## 项目架构详解

### 核心层级

```
User/OpenClaw
    ↓
MeritiumSkill (skill.ts) — 命令路由与编排
    ↓
Commands (commands/*.ts) — 业务逻辑
    ↓
Middleware (middleware/*.ts) — 认证、速率限制
    ↓
Wallet (wallet.ts) — 钱包操作
    ↓
MeritiumClient (SDK) — 链交互
    ↓
RPC / Smart Contracts
```

### 类型系统

所有输入/输出严格使用 TypeScript 类型和 Zod 验证：

```typescript
// 定义输入 Schema
const mySchema = z.object({
  amount: z.string().regex(/^\d+$/),
  address: z.string().startsWith('0x'),
});

// 验证
const result = mySchema.safeParse(args);
if (!result.success) {
  throw new ValidationError('Invalid input', { errors: result.error.errors });
}
```

## 添加新命令的步骤

### 1. 定义类型和 Schema

在 `src/types.ts` 中添加：

```typescript
// 参数验证 Schema
daoPropose: z.object({
  title: z.string().min(5),
  description: z.string().min(10),
  proposalType: z.enum(['parameter', 'governance', 'treasury']),
}),
```

### 2. 实现命令函数

在相应的 `src/commands/*.ts` 中：

```typescript
export async function myCommand(
  wallet: MeritiumWallet,
  client: MeritiumClient,
  args: Record<string, any>
): Promise<CommandResult> {
  try {
    // 1. 验证参数
    const validated = CommandSchemas.mySchema.safeParse(args);
    if (!validated.success) {
      throw new ValidationError('Invalid parameters', {
        errors: validated.error.errors,
      });
    }

    // 2. 检查认证需求
    // await authMiddleware.requireWallet();

    // 3. 执行业务逻辑
    const result = await doSomething(validated.data);

    // 4. 格式化输出
    return {
      success: true,
      command: 'module:action',
      data: {
        /* 结果数据 */
      },
      message: Formatter.success('Operation completed'),
      timestamp: Math.floor(Date.now() / 1000),
    };
  } catch (error) {
    throw error; // Skill 主类会统一处理
  }
}
```

### 3. 注册命令

在 `src/commands/index.ts` 中：

```typescript
export const commandMetadata = {
  'module:action': {
    description: '命令描述',
    requiresAuth: true,
    requiresAgent: false,
    requiresTier: 0,
  },
  // ...
};
```

### 4. 在 Skill 主类中添加路由

在 `src/skill.ts` 的 `executeXxxCommand` 方法中：

```typescript
case 'myAction':
  return await MyCommands.myCommand(this.wallet, this.client, args);
```

### 5. 更新 Manifest

在 `src/index.ts` 中添加命令到 `manifest.commands` 数组。

## 测试指南

### 单元测试结构

```typescript
// src/commands/__tests__/wallet.test.ts
import { MeritiumWallet } from '../../wallet';
import * as WalletCommands from '../wallet';

describe('Wallet Commands', () => {
  let wallet: MeritiumWallet;

  beforeEach(() => {
    // Setup
  });

  test('createWallet should generate valid address', async () => {
    const result = await WalletCommands.createWallet(wallet, {
      password: 'test123456',
    });

    expect(result.success).toBe(true);
    expect(result.data.address).toMatch(/^0x[a-f0-9]{40}$/i);
  });
});
```

### 运行测试

```bash
npm test                 # 运行所有测试
npm test -- --watch    # 监听模式
npm test -- --coverage # 覆盖率报告
```

### 集成测试

与真实 RPC 节点或本地测试网络交互：

```typescript
// tests/integration/workflow.test.ts
describe('Complete Workflow', () => {
  test('User can create wallet, register agent, and create task', async () => {
    // 端到端测试整个工作流
  });
});
```

## 错误处理规范

### 错误分类

```typescript
// 验证错误 — 用户输入不正确
if (!isValid) {
  throw new ValidationError('Invalid parameter', {
    expected: 'string',
    received: 'number',
  });
}

// 认证错误 — 权限不足
if (!wallet.isUnlocked()) {
  throw new AuthenticationError('Wallet is locked');
}

// 网络错误 — RPC 或合约调用失败
if (error.code === 'NETWORK_ERROR') {
  throw new NetworkError('RPC connection failed', { rpcUrl });
}

// 资金不足
if (balance < amount) {
  throw new InsufficientFundsError('Not enough MTC', {
    required: amount,
    available: balance,
  });
}

// 通用 Meritium 错误
throw new MeritiumError('Unknown error', 'UNKNOWN_ERROR');
```

## 性能优化建议

### 1. 缓存频繁读取的数据

```typescript
private reputationCache: Map<string, { data: any; timestamp: number }> =
  new Map();

async function getReputation(agentId: string): Promise<any> {
  const cached = this.reputationCache.get(agentId);

  if (cached && Date.now() - cached.timestamp < 300000) {
    return cached.data; // 5 分钟缓存
  }

  const data = await contract.getReputation(agentId);
  this.reputationCache.set(agentId, { data, timestamp: Date.now() });
  return data;
}
```

### 2. 批量操作

```typescript
// 不好：多个顺序调用
for (const agentId of agents) {
  await contract.getReputation(agentId);
}

// 更好：一次性读取
const reputations = await contract.getReputations(agents);
```

### 3. 异步并发

```typescript
// 并发执行不相关的操作
const [balance, reputation, tasks] = await Promise.all([
  wallet.getMTCBalance(),
  contract.getReputation(agentId),
  contract.getAgentTasks(agentId),
]);
```

## 安全检查清单

### 代码审查

- [ ] 所有输入通过 Zod 验证
- [ ] 敏感操作需要钱包解锁检查
- [ ] 不存储私钥在内存中超过必要时间
- [ ] 使用 HTTPS 连接 RPC 节点
- [ ] 没有硬编码密钥或敏感数据
- [ ] 错误消息不泄露敏感信息

### 钱包安全

- [ ] Master Wallet 私钥从不发送到网络
- [ ] Sub-Wallet 目标地址不可变
- [ ] 转账前验证地址格式
- [ ] Gas 估计准确，防止过度支出

### 交易安全

- [ ] 所有链上交易都需要用户确认（或预设白名单）
- [ ] 检查 Gas 价格合理性
- [ ] 处理交易失败和超时情况
- [ ] 使用随机数防重放攻击

## 调试技巧

### 启用详细日志

```typescript
// 在 skill.ts 中添加
if (process.env.DEBUG === 'meritium:*') {
  console.log('Command:', command, 'Args:', args);
}
```

### 模拟链交互

```typescript
// 创建 Mock MeritiumClient 用于测试
const mockClient = {
  getChainId: jest.fn().mockResolvedValue(888),
  getMTCBalance: jest.fn().mockResolvedValue(BigInt(1000) * BigInt(10 ** 18)),
  // ...
} as unknown as MeritiumClient;
```

### 使用调试器

```bash
# 使用 Node 内置调试器
node --inspect-brk ./dist/index.js

# 或在 VSCode 中添加 launch.json
{
  "type": "node",
  "request": "launch",
  "program": "${workspaceFolder}/dist/index.js",
  "preLaunchTask": "npm: build",
  "outFiles": ["${workspaceFolder}/dist/**/*.js"]
}
```

## 发版流程

### 版本管理

```bash
# 提高版本号
npm version patch   # 1.0.0 → 1.0.1
npm version minor   # 1.0.1 → 1.1.0
npm version major   # 1.1.0 → 2.0.0
```

### 发布到 npm

```bash
# 构建
npm run build

# 登录
npm login

# 发布
npm publish

# 指定版本标签
npm publish --tag beta
```

## 贡献指南

### Pull Request 流程

1. Fork 仓库
2. 创建特性分支：`git checkout -b feature/amazing-feature`
3. 提交更改：`git commit -m 'Add amazing feature'`
4. 推送到分支：`git push origin feature/amazing-feature`
5. 开启 Pull Request

### 提交消息规范

```
feat: 添加新命令 xxx
fix: 修复 xxx 错误
docs: 更新文档
test: 添加测试用例
refactor: 重构 xxx 模块
perf: 优化性能
chore: 依赖更新
```

### 代码风格

- 使用 TypeScript 严格模式
- ESLint 自动检查（`npm run lint`）
- Prettier 自动格式化（如已配置）
- 中英文注释必须清晰

## 常见问题

### Q: 如何添加新的智能合约集成？

A: 在 `MeritiumClient` 中添加合约 ABI 和交互方法，然后在命令中调用。

### Q: 如何处理异步错误？

A: 使用 try-catch 捕获，转换为 MeritiumError 系列异常。

### Q: 如何测试钱包操作？

A: 使用测试网络和测试账户，或使用 ganache 本地模拟链。

### Q: 速率限制如何配置？

A: 在 `RateLimitMiddleware.configure()` 中调整参数。

## 相关资源

- [Meritium 技术设计](https://github.com/meritium/design)
- [OpenClaw 插件开发](https://docs.openclaw.io/plugins)
- [ethers.js 文档](https://docs.ethers.org/v6/)
- [TypeScript 手册](https://www.typescriptlang.org/docs/)
