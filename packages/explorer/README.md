# Meritium Explorer

一个为 Meritium EVM Layer-1 区块链构建的完整 React 区块浏览器原型，展示 Agent 任务、声誉、PoAW 奖励等核心功能。

**A comprehensive React block explorer prototype for the Meritium EVM Layer-1 blockchain, showcasing Agent tasks, reputation, PoAW rewards, and more.**

## 特性 / Features

- **Dashboard** — 链状态总览、MTC 铸造趋势、Agent 等级分布、最近交易
- **Agents** — Agent 列表、Tier 徽章、声誉分进度条、详情面板、声誉历史图
- **Tasks** — 任务市场、任务类型/状态筛选、任务流转可视化
- **Blocks** — 区块浏览、交易信息、Agent 任务统计

## 技术栈 / Tech Stack

- **React 18** — UI 框架
- **TypeScript** — 类型安全
- **Tailwind CSS** — 样式框架
- **Recharts** — 图表库
- **Lucide React** — 图标库
- **Vite** — 构建工具
- **Ethers.js** — 以太坊库（预留集成）

## 快速开始 / Quick Start

### 安装依赖
```bash
npm install
```

### 开发模式
```bash
npm run dev
```

浏览器自动打开 `http://localhost:5173`

### 生产构建
```bash
npm run build
```

### 预览
```bash
npm run preview
```

## 项目结构 / Project Structure

```
src/
├── App.tsx              # 主应用（300+ 行）
├── types.ts             # 类型定义
├── mockData.ts          # 模拟数据生成器
├── index.tsx            # 入口文件
├── index.css            # 全局样式
└── components/
    ├── StatsCard.tsx    # 统计卡片
    ├── SearchBar.tsx    # 搜索栏
    ├── AgentTable.tsx   # Agent 表格（含展开详情）
    ├── TaskTable.tsx    # 任务表格（含筛选）
    └── Charts.tsx       # 图表组件
```

## 主要组件说明

### Dashboard 页面
- 4 个统计卡片：区块高度、活跃 Agent 数、MTC 供应量（进度条）、24h 完成任务数
- MTC 铸造趋势折线图（30 天数据）
- Agent 等级分布饼图（Tier 1-4）
- 任务类型分布条形图
- 最近交易列表

### Agents 页面
- Agent 列表表格（20 条模拟数据）
- 展开详情面板：
  - Agent 完整信息
  - 声誉历史 30 天折线图
  - Slash 历史
  - 总收入、加入时间

### Tasks 页面
- 任务列表表格（50 条模拟数据）
- 任务类型筛选（Compute / Data / Verification / Creative / Coordination）
- 任务状态筛选（Open / Assigned / Completed / Verified / Disputed）
- 任务流转可视化（流程图）

### Blocks 页面
- 区块列表表格（10 条数据）
- 区块号、哈希、时间戳、交易数、Agent 任务数、区块奖励

## 样式设计 / Styling

- **配色方案**：
  - 主背景：`#0f172a` (meritium-dark)
  - 卡片背景：`#1e293b` (slate-800)
  - 品牌色：`#6366f1` (indigo)
  - 强调色：`#8b5cf6` (violet)

- **响应式**：支持移动端、平板、桌面端
- **深色主题**：符合区块链应用审美

## 模拟数据生成

### 数据特点
- **Agent 分布**：Tier 1 (60%) > Tier 2 (25%) > Tier 3 (10%) > Tier 4 (5%)
- **声誉分**：正态分布，范围 50-500
- **任务类型**：5 种均匀分布
- **任务状态**：5 种状态均有覆盖
- **MTC 铸造**：日均铸造 20-70 万 MTC，30 天累计供应量

## 搜索功能

- 支持搜索 Agent ID、Task ID、区块号、交易哈希
- 搜索结果自动导航到对应页面

## 预留扩展点 / Extension Points

1. **连接真实链数据**
   - 替换 `mockData.ts` 为 ethers.js 调用
   - 集成 Meritium RPC 节点

2. **Agent 详情页**
   - 完整 Agent 信息、声誉历史、任务历史

3. **Task 详情页**
   - Task 完整信息、验证者列表、争议处理

4. **钱包集成**
   - Web3 连接、交易签名

5. **更多图表**
   - Agent 收入排行、Task 完成率趋势

## 注意事项

- 所有数据均为模拟数据，用于原型演示
- 尚未集成真实区块链 RPC
- UI 响应式设计，支持移动端浏览

## 许可证 / License

MIT

---

**Created for Meritium Project**
*Chain ID: 888 | AI Agent as First-Class Citizens*
