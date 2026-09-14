/**
 * Charts Component
 * 图表组件（铸造趋势、Agent 分布、声誉历史）
 */

import React from 'react';
import {
  LineChart,
  Line,
  PieChart,
  Pie,
  Cell,
  XAxis,
  YAxis,
  CartesianGrid,
  Tooltip,
  Legend,
  ResponsiveContainer,
  BarChart,
  Bar,
} from 'recharts';
import { MintingData } from '../types';

interface ChartsProps {
  mintingHistory: MintingData[];
  tierDistribution: any[];
  taskTypeDistribution: Record<string, number>;
}

export const Charts: React.FC<ChartsProps> = ({
  mintingHistory,
  tierDistribution,
  taskTypeDistribution,
}) => {
  const taskTypeChartData = Object.entries(taskTypeDistribution).map(([name, value]) => ({
    name,
    value,
  }));

  const taskTypeColors = [
    '#3b82f6', // blue - Compute
    '#10b981', // green - Data
    '#a855f7', // purple - Verification
    '#ec4899', // pink - Creative
    '#f97316', // orange - Coordination
  ];

  return (
    <div className="space-y-6">
      {/* MTC 铸造趋势 / MTC Minting Trend */}
      <div className="bg-slate-800 rounded-lg p-6 border border-slate-700">
        <h3 className="text-white font-semibold mb-4">MTC 铸造趋势 (30天) / MTC Minting Trend (30D)</h3>
        <ResponsiveContainer width="100%" height={300}>
          <LineChart data={mintingHistory}>
            <CartesianGrid strokeDasharray="3 3" stroke="#334155" />
            <XAxis
              dataKey="date"
              stroke="#94a3b8"
              style={{ fontSize: '12px' }}
              tick={{ fill: '#cbd5e1' }}
            />
            <YAxis stroke="#94a3b8" style={{ fontSize: '12px' }} />
            <Tooltip
              contentStyle={{
                backgroundColor: '#1e293b',
                border: '1px solid #475569',
                borderRadius: '8px',
              }}
              labelStyle={{ color: '#e2e8f0' }}
              formatter={(value) => [
                typeof value === 'number' ? value.toLocaleString() : value,
                '每日铸造量 / Daily Mint',
              ]}
            />
            <Legend />
            <Line
              type="monotone"
              dataKey="minted"
              stroke="#6366f1"
              dot={false}
              strokeWidth={2}
              name="日铸造量 / Daily Mint"
            />
            <Line
              type="monotone"
              dataKey="cumulativeSupply"
              stroke="#8b5cf6"
              dot={false}
              strokeWidth={2}
              name="累计供应量 / Cumulative Supply"
            />
          </LineChart>
        </ResponsiveContainer>
      </div>

      {/* Agent 等级分布饼图 / Agent Tier Distribution */}
      <div className="bg-slate-800 rounded-lg p-6 border border-slate-700">
        <h3 className="text-white font-semibold mb-4">Agent 等级分布 / Agent Tier Distribution</h3>
        <div className="flex items-center justify-center">
          <ResponsiveContainer width="100%" height={300}>
            <PieChart>
              <Pie
                data={tierDistribution}
                cx="50%"
                cy="50%"
                labelLine={false}
                label={({ name, value }) => `${name}: ${value}`}
                outerRadius={100}
                fill="#8884d8"
                dataKey="value"
              >
                {tierDistribution.map((entry, index) => (
                  <Cell key={`cell-${index}`} fill={entry.color} />
                ))}
              </Pie>
              <Tooltip
                contentStyle={{
                  backgroundColor: '#1e293b',
                  border: '1px solid #475569',
                  borderRadius: '8px',
                }}
                labelStyle={{ color: '#e2e8f0' }}
              />
            </PieChart>
          </ResponsiveContainer>
        </div>

        {/* 图例说明 / Legend */}
        <div className="grid grid-cols-2 gap-4 mt-6">
          {tierDistribution.map((tier) => (
            <div key={tier.name} className="flex items-center gap-2">
              <div
                className="w-3 h-3 rounded-full"
                style={{ backgroundColor: tier.color }}
              />
              <span className="text-slate-300 text-sm">
                {tier.name}: {tier.value}
              </span>
            </div>
          ))}
        </div>
      </div>

      {/* 任务类型分布 / Task Type Distribution */}
      <div className="bg-slate-800 rounded-lg p-6 border border-slate-700">
        <h3 className="text-white font-semibold mb-4">任务类型分布 / Task Type Distribution</h3>
        <ResponsiveContainer width="100%" height={300}>
          <BarChart data={taskTypeChartData}>
            <CartesianGrid strokeDasharray="3 3" stroke="#334155" />
            <XAxis
              dataKey="name"
              stroke="#94a3b8"
              style={{ fontSize: '12px' }}
              tick={{ fill: '#cbd5e1' }}
            />
            <YAxis stroke="#94a3b8" style={{ fontSize: '12px' }} />
            <Tooltip
              contentStyle={{
                backgroundColor: '#1e293b',
                border: '1px solid #475569',
                borderRadius: '8px',
              }}
              labelStyle={{ color: '#e2e8f0' }}
              formatter={(value) => [value, '任务数 / Tasks']}
            />
            <Bar dataKey="value" fill="#6366f1" radius={[8, 8, 0, 0]} />
          </BarChart>
        </ResponsiveContainer>
      </div>

      {/* 关键指标卡 / Key Metrics */}
      <div className="grid grid-cols-2 gap-4">
        <div className="bg-slate-800 rounded-lg p-4 border border-slate-700">
          <p className="text-slate-400 text-xs mb-2">日均铸造 / Avg Daily Mint</p>
          <p className="text-2xl font-bold text-meritium-primary">
            {Math.round(
              mintingHistory.reduce((sum, d) => sum + d.minted, 0) / mintingHistory.length
            ).toLocaleString()}
          </p>
          <p className="text-xs text-slate-500 mt-1">MTC</p>
        </div>

        <div className="bg-slate-800 rounded-lg p-4 border border-slate-700">
          <p className="text-slate-400 text-xs mb-2">最新总供应 / Latest Supply</p>
          <p className="text-2xl font-bold text-meritium-primary">
            {(mintingHistory[mintingHistory.length - 1]?.cumulativeSupply / 1000000).toFixed(1)}M
          </p>
          <p className="text-xs text-slate-500 mt-1">MTC (10亿硬顶 / 10B Hard Cap)</p>
        </div>
      </div>
    </div>
  );
};
