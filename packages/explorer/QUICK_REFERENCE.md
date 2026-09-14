# Meritium Explorer - 快速参考指南 / Quick Reference Guide

## 项目位置 / Location
```bash
/sessions/zealous-friendly-fermi/mnt/Meritium/packages/explorer/
```

## 一键启动 / Quick Start (3 Steps)
```bash
# 1. 进入目录
cd packages/explorer

# 2. 安装依赖（仅首次）
npm install

# 3. 启动开发服务器
npm run dev
# 访问 / Visit: http://localhost:5173
```

## NPM 脚本 / Scripts
```bash
npm run dev      # 启动开发服务器 (dev server)
npm run build    # 生产构建 (production build)
npm run preview  # 预览构建结果 (preview build)
```

## 核心文件速查 / File Quick Reference

### 主应用
```
src/App.tsx (320 行)
- 页面路由、状态管理、布局
- 4 个主要页面 (Dashboard/Agents/Tasks/Blocks)
```

### 类型定义
```
src/types.ts (100+ 行)
- AgentInfo, TaskInfo, BlockInfo 等 11 个 interface
```

### 模拟数据
```
src/mockData.ts (200+ 行)
- generateMockAgents() - 生成 20 个 Agent
- generateMockTasks() - 生成 50 个 Task
- generateMockBlocks() - 生成 10 个 Block
- generateMintingHistory() - 生成 30 天 MTC 数据
```

### 组件库
```
src/components/
├── StatsCard.tsx     - 统计卡片
├── SearchBar.tsx     - 搜索栏
├── AgentTable.tsx    - Agent 表格 (可展开)
├── TaskTable.tsx     - Task 表格 (可筛选)
└── Charts.tsx        - 图表 (3 种)
```

## 配色方案 / Color Scheme

| 用途 | 十六进制 | Tailwind 类 |
|------|---------|-----------|
| 背景 | #0f172a | bg-meritium-dark |
| 主色 | #6366f1 | bg-meritium-primary |
| 强调 | #8b5cf6 | bg-meritium-accent |
| 卡片 | #1e293b | bg-slate-800 |
| 边框 | #334155 | border-slate-700 |

## 页面功能对照表 / Pages Reference

### Dashboard
- 4 个统计卡片
- MTC 铸造趋势 (30 天)
- Agent 等级分布饼图
- 任务类型分布条形图
- 最近交易表格

### Agents
- Agent 列表 (20 条)
- Tier 徽章 (4 色)
- 声誉进度条
- 展开详情 (声誉历史 + Slash 记录)

### Tasks
- 任务列表 (50 条)
- 类型筛选 (5 种)
- 状态筛选 (5 种)
- 流转流程可视化

### Blocks
- 区块列表 (10 条)
- 区块详细信息

## 搜索功能 / Search Feature
```
支持搜索 / Supports:
- Agent ID    (例: agent_000001)
- Task ID     (例: task_000025)
- Block 号    (例: 1234567)
- Tx Hash     (例: 0x...)
```

## 数据统计 / Data Statistics

### Agent (20 个)
- Tier 1: 60% (质押 500 MTC)
- Tier 2: 25% (质押 2000 MTC)
- Tier 3: 10% (质押 5000 MTC)
- Tier 4: 5% (质押 15000 MTC)

### Task (50 个)
- Compute (计算)
- Data (数据)
- Verification (验证)
- Creative (创意)
- Coordination (协调)

### 状态分布
- Open (打开)
- Assigned (已分配)
- Completed (已完成)
- Verified (已验证)
- Disputed (有争议)

## 技术栈版本 / Tech Stack Versions

```json
{
  "react": "18.2.0",
  "react-dom": "18.2.0",
  "typescript": "5.2.0",
  "tailwindcss": "3.3.0",
  "recharts": "2.10.0",
  "lucide-react": "0.263.0",
  "ethers": "6.8.0",
  "vite": "4.4.0"
}
```

## 常见操作 / Common Operations

### 修改配色方案
编辑 `tailwind.config.js`:
```javascript
colors: {
  meritium: {
    primary: '#6366f1',    // 改这里
    accent: '#8b5cf6',     // 或这里
  }
}
```

### 添加新组件
1. 创建 `src/components/YourComponent.tsx`
2. 定义 Props interface
3. 在 `App.tsx` 中导入使用

### 修改模拟数据
编辑 `mockData.ts` 中的生成函数，例如:
```typescript
generateMockAgents(30)  // 改为 30 个
generateMockTasks(100)  // 改为 100 个
```

### 集成真实数据 (Phase 2)
1. 替换 `src/mockData.ts` 中的数据源
2. 添加 ethers.js provider 连接
3. 实现合约调用

## 调试技巧 / Debugging Tips

### 查看 TypeScript 错误
```bash
npx tsc --noEmit
```

### 检查构建
```bash
npm run build
```

### 启用 React Devtools
在浏览器中安装 React 浏览器扩展

## 部署选项 / Deployment Options

### Vercel (推荐)
```bash
npm install -g vercel
vercel
```

### Netlify
```bash
npm run build
# 上传 dist/ 文件夹
```

### Docker
```dockerfile
FROM node:18
WORKDIR /app
COPY . .
RUN npm install && npm run build
EXPOSE 3000
CMD ["npm", "run", "preview"]
```

## 文档索引 / Documentation Index

- `README.md` — 项目概览和使用说明
- `PROJECT_STRUCTURE.md` — 详细项目架构
- `COMPLETION_REPORT.md` — 完成度和评分
- `QUICK_REFERENCE.md` — 本文档

## 支持链接 / Useful Links

- Meritium 文档: [CLAUDE.md](../../../CLAUDE.md)
- Tailwind CSS: https://tailwindcss.com
- Recharts: https://recharts.org
- React: https://react.dev
- TypeScript: https://www.typescriptlang.org

## 常见问题 / FAQ

**Q: 如何修改 Agent 数量?**
A: 在 `App.tsx` 中修改 `generateMockAgents(20)` 的数字

**Q: 能否连接真实区块链?**
A: 可以，替换 `mockData.ts` 为 ethers.js 调用 (Phase 2)

**Q: 如何添加新页面?**
A: 在 `App.tsx` 中添加新的 `Page` 类型和条件渲染分支

**Q: 性能如何?**
A: 使用了 useMemo 缓存和组件分离，支持 1000+ 行数据

**Q: 支持移动端吗?**
A: 支持，使用响应式设计 (sm/md/lg 断点)

---

**最后更新 / Last Updated:** 2026-04-01
**项目状态 / Status:** Complete
**版本 / Version:** 0.1.0
