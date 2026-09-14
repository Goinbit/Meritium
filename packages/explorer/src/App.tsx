/**
 * Meritium Explorer - Main Application
 * 区块浏览器主应用
 */

import React, { useState, useMemo } from 'react';
import { Menu, X, LogOut } from 'lucide-react';
import { AgentInfo, TaskInfo, SearchResult, ChainStatus, BlockInfo } from './types';
import {
  generateMockAgents,
  generateMockTasks,
  generateMockBlocks,
  generateMintingHistory,
  generateTierDistribution,
  generateTaskTypeDistribution,
  generateRecentTransactions,
} from './mockData';
import { StatsCard } from './components/StatsCard';
import { SearchBar } from './components/SearchBar';
import { AgentTable } from './components/AgentTable';
import { TaskTable } from './components/TaskTable';
import { Charts } from './components/Charts';

type Page = 'dashboard' | 'agents' | 'tasks' | 'blocks';

function App() {
  const [currentPage, setCurrentPage] = useState<Page>('dashboard');
  const [sidebarOpen, setSidebarOpen] = useState(true);
  const [selectedAgent, setSelectedAgent] = useState<AgentInfo | null>(null);

  // 生成模拟数据 / Generate mock data
  const agents = useMemo(() => generateMockAgents(20), []);
  const tasks = useMemo(() => generateMockTasks(50), []);
  const blocks = useMemo(() => generateMockBlocks(10), []);
  const mintingHistory = useMemo(() => generateMintingHistory(30), []);
  const tierDistribution = useMemo(() => generateTierDistribution(agents), [agents]);
  const taskTypeDistribution = useMemo(() => generateTaskTypeDistribution(tasks), [tasks]);
  const recentTransactions = useMemo(() => generateRecentTransactions(10), []);

  // 链状态 / Chain status
  const chainStatus: ChainStatus = {
    blockHeight: 1234567,
    activeAgentCount: 892,
    totalMTCSupply: mintingHistory[mintingHistory.length - 1]?.cumulativeSupply || 50000000,
    taskCompleted24h: 128,
    avgBlockTime: 12,
    networkHealth: 98,
  };

  // 搜索处理 / Search handler
  const handleSearch = (query: string): SearchResult => {
    // 搜索 Agent
    if (query.startsWith('agent_')) {
      const agent = agents.find((a) => a.agentId.includes(query));
      if (agent) {
        setSelectedAgent(agent);
        setCurrentPage('agents');
        return { type: 'agent', data: agent };
      }
    }

    // 搜索 Task
    if (query.startsWith('task_')) {
      const task = tasks.find((t) => t.taskId.includes(query));
      if (task) {
        setCurrentPage('tasks');
        return { type: 'task', data: task };
      }
    }

    // 搜索 Block
    if (/^\d+$/.test(query)) {
      const blockNum = parseInt(query, 10);
      const block = blocks.find((b) => b.blockNumber === blockNum);
      if (block) {
        setCurrentPage('blocks');
        return { type: 'block', data: block };
      }
    }

    // 搜索 Tx Hash
    if (query.startsWith('0x')) {
      return { type: 'transaction' };
    }

    return { type: 'none' };
  };

  return (
    <div className="min-h-screen bg-meritium-dark text-white">
      {/* 导航条 / Navigation Bar */}
      <nav className="sticky top-0 z-40 bg-slate-800/95 backdrop-blur border-b border-slate-700">
        <div className="px-4 py-4 flex items-center justify-between">
          {/* Logo & Title */}
          <div className="flex items-center gap-3">
            <button
              onClick={() => setSidebarOpen(!sidebarOpen)}
              className="lg:hidden p-2 hover:bg-slate-700 rounded transition-colors"
            >
              {sidebarOpen ? <X className="w-5 h-5" /> : <Menu className="w-5 h-5" />}
            </button>
            <div className="flex items-center gap-2">
              <div className="w-8 h-8 bg-meritium-primary rounded-lg flex items-center justify-center font-bold text-sm">
                M
              </div>
              <h1 className="text-xl font-bold hidden sm:inline">Meritium</h1>
            </div>
            <span className="hidden sm:inline text-slate-400">Explorer</span>
          </div>

          {/* 搜索条 / Search Bar */}
          <div className="flex-1 mx-4 max-w-2xl">
            <SearchBar onSearch={handleSearch} />
          </div>

          {/* 网络信息 / Network Info */}
          <div className="hidden md:flex items-center gap-4 text-sm">
            <div className="text-right">
              <p className="text-slate-400">Chain ID</p>
              <p className="font-mono font-semibold">5067843</p>
            </div>
            <div className="w-px h-8 bg-slate-700" />
            <div className="text-right">
              <p className="text-slate-400">区块高度 / Height</p>
              <p className="font-mono font-semibold">{chainStatus.blockHeight.toLocaleString()}</p>
            </div>
          </div>

          {/* 用户菜单 / User Menu */}
          <button className="ml-4 p-2 hover:bg-slate-700 rounded transition-colors">
            <LogOut className="w-5 h-5" />
          </button>
        </div>
      </nav>

      {/* 主体布局 / Main Layout */}
      <div className="flex">
        {/* 侧边栏 / Sidebar */}
        <aside
          className={`${
            sidebarOpen ? 'w-48' : 'w-0'
          } bg-slate-800 border-r border-slate-700 transition-all duration-300 overflow-hidden`}
        >
          <nav className="p-4 space-y-2">
            {[
              { id: 'dashboard', label: 'Dashboard', icon: '📊' },
              { id: 'agents', label: 'Agents', icon: '🤖' },
              { id: 'tasks', label: 'Tasks', icon: '✓' },
              { id: 'blocks', label: 'Blocks', icon: '⛓' },
            ].map((item) => (
              <button
                key={item.id}
                onClick={() => {
                  setCurrentPage(item.id as Page);
                  setSidebarOpen(false);
                }}
                className={`w-full text-left px-4 py-2 rounded transition-colors ${
                  currentPage === item.id
                    ? 'bg-meritium-primary text-white font-semibold'
                    : 'text-slate-300 hover:bg-slate-700/50'
                }`}
              >
                <span className="mr-2">{item.icon}</span>
                {item.label}
              </button>
            ))}
          </nav>
        </aside>

        {/* 内容区 / Content Area */}
        <main className="flex-1 overflow-auto">
          <div className="max-w-7xl mx-auto p-6 space-y-6">
            {/* ========== DASHBOARD PAGE ========== */}
            {currentPage === 'dashboard' && (
              <>
                {/* 页面标题 / Page Title */}
                <div>
                  <h2 className="text-3xl font-bold mb-2">Meritium Explorer</h2>
                  <p className="text-slate-400">
                    AI Agent 驱动的 EVM Layer-1 区块链 | AI-Powered EVM Layer-1 Blockchain
                  </p>
                </div>

                {/* 链状态卡片 / Chain Status Cards */}
                <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-4 gap-4">
                  <StatsCard
                    title="当前区块高度 / Current Block Height"
                    value={chainStatus.blockHeight.toLocaleString()}
                    icon="trending"
                  />
                  <StatsCard
                    title="活跃 Agent 数量 / Active Agents"
                    value={chainStatus.activeAgentCount}
                    icon="users"
                  />
                  <StatsCard
                    title="MTC 总供应量 / Total Supply"
                    value={`${(chainStatus.totalMTCSupply / 1000000).toFixed(1)}M`}
                    subtitle="/ 10亿硬顶 Hard Cap"
                    icon="coins"
                    progress={(chainStatus.totalMTCSupply / 1000000000) * 100}
                    progressLabel={`${((chainStatus.totalMTCSupply / 1000000000) * 100).toFixed(2)}% 铸造 Minted`}
                  />
                  <StatsCard
                    title="24h 完成任务数 / Tasks Completed"
                    value={chainStatus.taskCompleted24h}
                    icon="check"
                  />
                </div>

                {/* 图表 / Charts */}
                <Charts
                  mintingHistory={mintingHistory}
                  tierDistribution={tierDistribution}
                  taskTypeDistribution={taskTypeDistribution}
                />

                {/* 最近交易 / Recent Transactions */}
                <div className="bg-slate-800 rounded-lg p-6 border border-slate-700">
                  <h3 className="text-white font-semibold mb-4">最近交易 / Recent Transactions</h3>
                  <div className="overflow-x-auto">
                    <table className="w-full text-sm">
                      <thead className="bg-slate-700/50 border-b border-slate-700">
                        <tr>
                          <th className="px-6 py-3 text-left text-slate-300 font-semibold">
                            交易哈希 / Hash
                          </th>
                          <th className="px-6 py-3 text-left text-slate-300 font-semibold">
                            类型 / Type
                          </th>
                          <th className="px-6 py-3 text-left text-slate-300 font-semibold">
                            发送方 / From
                          </th>
                          <th className="px-6 py-3 text-left text-slate-300 font-semibold">
                            接收方 / To
                          </th>
                          <th className="px-6 py-3 text-left text-slate-300 font-semibold">
                            金额 / Value
                          </th>
                          <th className="px-6 py-3 text-left text-slate-300 font-semibold">
                            时间 / Time
                          </th>
                        </tr>
                      </thead>
                      <tbody className="divide-y divide-slate-700">
                        {recentTransactions.map((tx, idx) => (
                          <tr
                            key={idx}
                            className="hover:bg-slate-700/30 transition-colors"
                          >
                            <td className="px-6 py-4 text-meritium-primary font-mono text-xs">
                              {tx.hash}
                            </td>
                            <td className="px-6 py-4 text-white text-xs font-medium">
                              {tx.type}
                            </td>
                            <td className="px-6 py-4 text-slate-400 font-mono text-xs">
                              {tx.from}
                            </td>
                            <td className="px-6 py-4 text-slate-400 font-mono text-xs">
                              {tx.to}
                            </td>
                            <td className="px-6 py-4 text-white font-medium">
                              {tx.value} MTC
                            </td>
                            <td className="px-6 py-4 text-slate-400 text-xs">
                              {tx.timestamp}
                            </td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                </div>
              </>
            )}

            {/* ========== AGENTS PAGE ========== */}
            {currentPage === 'agents' && (
              <>
                <div>
                  <h2 className="text-3xl font-bold mb-2">Agents</h2>
                  <p className="text-slate-400">
                    Meritium 网络中的所有 AI Agent | All AI Agents in Meritium Network
                  </p>
                </div>
                <AgentTable agents={agents} />
              </>
            )}

            {/* ========== TASKS PAGE ========== */}
            {currentPage === 'tasks' && (
              <>
                <div>
                  <h2 className="text-3xl font-bold mb-2">Tasks</h2>
                  <p className="text-slate-400">
                    链上任务市场 | On-Chain Task Marketplace
                  </p>
                </div>
                <TaskTable tasks={tasks} />
              </>
            )}

            {/* ========== BLOCKS PAGE ========== */}
            {currentPage === 'blocks' && (
              <>
                <div>
                  <h2 className="text-3xl font-bold mb-2">Blocks</h2>
                  <p className="text-slate-400">
                    区块链上的区块信息 | Block Information
                  </p>
                </div>

                <div className="bg-slate-800 rounded-lg p-6 border border-slate-700">
                  <div className="overflow-x-auto">
                    <table className="w-full text-sm">
                      <thead className="bg-slate-700/50 border-b border-slate-700">
                        <tr>
                          <th className="px-6 py-3 text-left text-slate-300 font-semibold">
                            区块号 / Block #
                          </th>
                          <th className="px-6 py-3 text-left text-slate-300 font-semibold">
                            区块哈希 / Hash
                          </th>
                          <th className="px-6 py-3 text-left text-slate-300 font-semibold">
                            时间戳 / Timestamp
                          </th>
                          <th className="px-6 py-3 text-left text-slate-300 font-semibold">
                            交易数 / Tx Count
                          </th>
                          <th className="px-6 py-3 text-left text-slate-300 font-semibold">
                            Agent 任务数 / Agent Tasks
                          </th>
                          <th className="px-6 py-3 text-left text-slate-300 font-semibold">
                            区块奖励 / Reward
                          </th>
                          <th className="px-6 py-3 text-left text-slate-300 font-semibold">
                            Minter
                          </th>
                        </tr>
                      </thead>
                      <tbody className="divide-y divide-slate-700">
                        {blocks.map((block) => (
                          <tr
                            key={block.blockNumber}
                            className="hover:bg-slate-700/30 transition-colors"
                          >
                            <td className="px-6 py-4 text-meritium-primary font-semibold">
                              #{block.blockNumber.toLocaleString()}
                            </td>
                            <td className="px-6 py-4 text-slate-400 font-mono text-xs truncate">
                              {block.blockHash.slice(0, 12)}...
                            </td>
                            <td className="px-6 py-4 text-white text-xs">
                              {new Date(block.timestamp).toLocaleString()}
                            </td>
                            <td className="px-6 py-4 text-white">
                              {block.transactionCount}
                            </td>
                            <td className="px-6 py-4 text-meritium-primary font-medium">
                              {block.agentTasksCount}
                            </td>
                            <td className="px-6 py-4 text-white font-medium">
                              {block.rewards.toLocaleString()} MTC
                            </td>
                            <td className="px-6 py-4 text-slate-400 text-xs truncate">
                              {block.minter}
                            </td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                </div>
              </>
            )}
          </div>
        </main>
      </div>

      {/* 页脚 / Footer */}
      <footer className="border-t border-slate-700 bg-slate-800/50 py-4 px-6">
        <div className="max-w-7xl mx-auto flex items-center justify-between text-sm text-slate-400">
          <p>Meritium Explorer v0.1.0</p>
          <p>Chain ID: 5067843 | Network Health: {chainStatus.networkHealth}%</p>
        </div>
      </footer>
    </div>
  );
}

export default App;
