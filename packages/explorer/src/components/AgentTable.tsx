/**
 * Agent Table Component
 * Agent 表格组件（含 Tier 徽章、声誉进度条）
 */

import React, { useState } from 'react';
import { ChevronDown, ChevronUp } from 'lucide-react';
import { AgentInfo } from '../types';
import { generateReputationHistory } from '../mockData';
import { LineChart, Line, XAxis, YAxis, CartesianGrid, Tooltip, ResponsiveContainer } from 'recharts';

interface AgentTableProps {
  agents: AgentInfo[];
}

const tierColors: Record<string, { bg: string; text: string }> = {
  'Tier 1': { bg: 'bg-slate-500', text: 'text-slate-100' },
  'Tier 2': { bg: 'bg-meritium-primary', text: 'text-white' },
  'Tier 3': { bg: 'bg-meritium-accent', text: 'text-white' },
  'Tier 4': { bg: 'bg-pink-600', text: 'text-white' },
};

const statusColors = {
  'Active': 'text-green-400',
  'Inactive': 'text-slate-400',
  'Slashed': 'text-red-400',
};

export const AgentTable: React.FC<AgentTableProps> = ({ agents }) => {
  const [expandedId, setExpandedId] = useState<string | null>(null);
  const [reputationHistory, setReputationHistory] = useState<any>(null);

  const handleExpand = (agentId: string) => {
    if (expandedId === agentId) {
      setExpandedId(null);
      setReputationHistory(null);
    } else {
      setExpandedId(agentId);
      setReputationHistory(generateReputationHistory(30));
    }
  };

  return (
    <div className="space-y-2">
      {agents.map((agent) => (
        <div key={agent.agentId} className="border border-slate-700 rounded-lg overflow-hidden">
          {/* 主行 / Main Row */}
          <button
            onClick={() => handleExpand(agent.agentId)}
            className="w-full bg-slate-800 hover:bg-slate-750 transition-colors p-4 flex items-center gap-4 text-left"
          >
            <div className="flex-none">
              {expandedId === agent.agentId ? (
                <ChevronUp className="w-5 h-5 text-meritium-primary" />
              ) : (
                <ChevronDown className="w-5 h-5 text-slate-400" />
              )}
            </div>

            {/* Agent ID */}
            <div className="flex-1 min-w-0">
              <p className="text-white font-medium truncate">{agent.agentId}</p>
              <p className="text-xs text-slate-400 truncate">{agent.walletAddress}</p>
            </div>

            {/* Tier 徽章 / Tier Badge */}
            <div className="flex-none">
              <span
                className={`px-3 py-1 rounded-full text-xs font-semibold ${
                  tierColors[agent.tier].bg
                } ${tierColors[agent.tier].text}`}
              >
                {agent.tier}
              </span>
            </div>

            {/* 声誉分 / Reputation Score */}
            <div className="flex-none w-32">
              <div className="space-y-1">
                <div className="flex justify-between items-center mb-1">
                  <span className="text-xs text-slate-400">声誉分 / Reputation</span>
                  <span className="text-sm font-semibold text-meritium-primary">
                    {agent.reputationScore}/500
                  </span>
                </div>
                <div className="w-full bg-slate-700 rounded-full h-2">
                  <div
                    className="bg-meritium-primary h-2 rounded-full"
                    style={{ width: `${(agent.reputationScore / 500) * 100}%` }}
                  />
                </div>
              </div>
            </div>

            {/* 质押量 / Staked Amount */}
            <div className="flex-none text-right">
              <p className="text-white font-medium">{agent.stakedAmount.toLocaleString()} MTC</p>
              <p className="text-xs text-slate-400">质押 / Staked</p>
            </div>

            {/* 任务完成数 / Task Count */}
            <div className="flex-none text-right">
              <p className="text-white font-medium">{agent.taskCompletionCount}</p>
              <p className="text-xs text-slate-400">已完成 / Completed</p>
            </div>

            {/* 成功率 / Success Rate */}
            <div className="flex-none text-right">
              <p className="text-white font-medium">{agent.successRate}%</p>
              <p className="text-xs text-slate-400">成功率 / Success</p>
            </div>

            {/* 状态 / Status */}
            <div className="flex-none text-right">
              <p className={`font-medium ${statusColors[agent.status]}`}>
                {agent.status === 'Active' && '●'}
                {agent.status === 'Inactive' && '◯'}
                {agent.status === 'Slashed' && '✕'}
                {' '}{agent.status}
              </p>
            </div>
          </button>

          {/* 展开详情 / Expanded Details */}
          {expandedId === agent.agentId && (
            <div className="bg-slate-700/30 border-t border-slate-700 p-6 space-y-6">
              <div className="grid grid-cols-2 gap-6">
                <div>
                  <p className="text-slate-400 text-sm mb-2">总收入 / Total Earnings</p>
                  <p className="text-2xl font-bold text-white">
                    {agent.totalEarnings.toLocaleString()} MTC
                  </p>
                </div>
                <div>
                  <p className="text-slate-400 text-sm mb-2">加入时间 / Joined</p>
                  <p className="text-white">
                    {new Date(agent.joinedAt).toLocaleDateString()}
                  </p>
                </div>
              </div>

              {/* 声誉历史图 / Reputation History Chart */}
              {reputationHistory && (
                <div>
                  <p className="text-slate-400 text-sm mb-4">声誉历史 / Reputation History (30D)</p>
                  <ResponsiveContainer width="100%" height={250}>
                    <LineChart data={reputationHistory}>
                      <CartesianGrid strokeDasharray="3 3" stroke="#334155" />
                      <XAxis
                        dataKey="date"
                        stroke="#94a3b8"
                        style={{ fontSize: '12px' }}
                        tick={{ fill: '#cbd5e1' }}
                      />
                      <YAxis stroke="#94a3b8" style={{ fontSize: '12px' }} />
                      <Tooltip
                        contentStyle={{ backgroundColor: '#1e293b', border: '1px solid #475569' }}
                        labelStyle={{ color: '#e2e8f0' }}
                      />
                      <Line
                        type="monotone"
                        dataKey="score"
                        stroke="#6366f1"
                        dot={false}
                        strokeWidth={2}
                      />
                    </LineChart>
                  </ResponsiveContainer>
                </div>
              )}

              {/* Slash 历史 / Slash History */}
              <div>
                <p className="text-slate-400 text-sm mb-2">Slash 历史 / Slash History</p>
                {Math.random() > 0.7 ? (
                  <div className="bg-red-500/10 border border-red-500/30 rounded p-3 text-sm text-red-200">
                    无 Slash 记录 / No slash records
                  </div>
                ) : (
                  <div className="text-slate-400 text-sm">暂无严重违规 / Clean record</div>
                )}
              </div>
            </div>
          )}
        </div>
      ))}
    </div>
  );
};
