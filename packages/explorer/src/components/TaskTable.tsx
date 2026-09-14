/**
 * Task Table Component
 * 任务表格组件（含状态标签、类型标签、筛选）
 */

import React, { useState, useMemo } from 'react';
import { TaskInfo, TaskType, TaskStatus } from '../types';
import { Filter } from 'lucide-react';

interface TaskTableProps {
  tasks: TaskInfo[];
}

const taskTypeColors: Record<TaskType, { bg: string; text: string }> = {
  'Compute': { bg: 'bg-blue-500/20', text: 'text-blue-300' },
  'Data': { bg: 'bg-green-500/20', text: 'text-green-300' },
  'Verification': { bg: 'bg-purple-500/20', text: 'text-purple-300' },
  'Creative': { bg: 'bg-pink-500/20', text: 'text-pink-300' },
  'Coordination': { bg: 'bg-orange-500/20', text: 'text-orange-300' },
};

const statusColors: Record<TaskStatus, { bg: string; text: string }> = {
  'Open': { bg: 'bg-slate-500/20', text: 'text-slate-300' },
  'Assigned': { bg: 'bg-yellow-500/20', text: 'text-yellow-300' },
  'Completed': { bg: 'bg-cyan-500/20', text: 'text-cyan-300' },
  'Verified': { bg: 'bg-green-500/20', text: 'text-green-300' },
  'Disputed': { bg: 'bg-red-500/20', text: 'text-red-300' },
};

export const TaskTable: React.FC<TaskTableProps> = ({ tasks }) => {
  const [filterType, setFilterType] = useState<TaskType | 'All'>('All');
  const [filterStatus, setFilterStatus] = useState<TaskStatus | 'All'>('All');

  const types: (TaskType | 'All')[] = ['All', 'Compute', 'Data', 'Verification', 'Creative', 'Coordination'];
  const statuses: (TaskStatus | 'All')[] = ['All', 'Open', 'Assigned', 'Completed', 'Verified', 'Disputed'];

  const filteredTasks = useMemo(() => {
    return tasks.filter((task) => {
      const typeMatch = filterType === 'All' || task.type === filterType;
      const statusMatch = filterStatus === 'All' || task.status === filterStatus;
      return typeMatch && statusMatch;
    });
  }, [tasks, filterType, filterStatus]);

  return (
    <div className="space-y-4">
      {/* 筛选条 / Filter Bar */}
      <div className="bg-slate-800 rounded-lg p-4 border border-slate-700 space-y-3">
        <div className="flex items-center gap-2 mb-3">
          <Filter className="w-4 h-4 text-meritium-primary" />
          <p className="text-slate-300 font-medium">筛选 / Filter</p>
        </div>

        <div className="grid grid-cols-2 gap-4">
          {/* 任务类型 / Task Type */}
          <div>
            <p className="text-xs text-slate-400 mb-2">任务类型 / Task Type</p>
            <div className="flex flex-wrap gap-2">
              {types.map((type) => (
                <button
                  key={type}
                  onClick={() => setFilterType(type)}
                  className={`px-3 py-1 rounded text-xs font-medium transition-colors ${
                    filterType === type
                      ? 'bg-meritium-primary text-white'
                      : 'bg-slate-700 text-slate-300 hover:bg-slate-600'
                  }`}
                >
                  {type}
                </button>
              ))}
            </div>
          </div>

          {/* 任务状态 / Task Status */}
          <div>
            <p className="text-xs text-slate-400 mb-2">任务状态 / Status</p>
            <div className="flex flex-wrap gap-2">
              {statuses.map((status) => (
                <button
                  key={status}
                  onClick={() => setFilterStatus(status)}
                  className={`px-3 py-1 rounded text-xs font-medium transition-colors ${
                    filterStatus === status
                      ? 'bg-meritium-primary text-white'
                      : 'bg-slate-700 text-slate-300 hover:bg-slate-600'
                  }`}
                >
                  {status}
                </button>
              ))}
            </div>
          </div>
        </div>

        <p className="text-xs text-slate-400">
          显示 {filteredTasks.length} / {tasks.length} 任务 | Showing {filteredTasks.length} / {tasks.length} tasks
        </p>
      </div>

      {/* 任务列表 / Task List */}
      <div className="bg-slate-800 rounded-lg border border-slate-700 overflow-hidden">
        <div className="overflow-x-auto">
          <table className="w-full text-sm">
            <thead className="bg-slate-700/50 border-b border-slate-700">
              <tr>
                <th className="px-6 py-3 text-left text-slate-300 font-semibold">
                  Task ID
                </th>
                <th className="px-6 py-3 text-left text-slate-300 font-semibold">
                  类型 / Type
                </th>
                <th className="px-6 py-3 text-left text-slate-300 font-semibold">
                  状态 / Status
                </th>
                <th className="px-6 py-3 text-left text-slate-300 font-semibold">
                  基础奖励 / Base Reward
                </th>
                <th className="px-6 py-3 text-left text-slate-300 font-semibold">
                  预计奖励 / Est. Reward
                </th>
                <th className="px-6 py-3 text-left text-slate-300 font-semibold">
                  质量分 / Quality
                </th>
                <th className="px-6 py-3 text-left text-slate-300 font-semibold">
                  创建人 / Creator
                </th>
                <th className="px-6 py-3 text-left text-slate-300 font-semibold">
                  分配给 / Assigned To
                </th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-700">
              {filteredTasks.map((task) => (
                <tr
                  key={task.taskId}
                  className="hover:bg-slate-700/30 transition-colors"
                >
                  <td className="px-6 py-4 text-white font-medium">
                    <span className="text-meritium-primary">{task.taskId.slice(0, 12)}...</span>
                  </td>
                  <td className="px-6 py-4">
                    <span
                      className={`inline-block px-3 py-1 rounded text-xs font-semibold ${
                        taskTypeColors[task.type].bg
                      } ${taskTypeColors[task.type].text}`}
                    >
                      {task.type}
                    </span>
                  </td>
                  <td className="px-6 py-4">
                    <span
                      className={`inline-block px-3 py-1 rounded text-xs font-semibold ${
                        statusColors[task.status].bg
                      } ${statusColors[task.status].text}`}
                    >
                      {task.status}
                    </span>
                  </td>
                  <td className="px-6 py-4 text-white">
                    {task.baseReward.toLocaleString()} MTC
                  </td>
                  <td className="px-6 py-4 text-meritium-primary font-medium">
                    {task.estimatedReward.toLocaleString()} MTC
                  </td>
                  <td className="px-6 py-4">
                    <div className="flex items-center gap-2">
                      <div className="w-20 bg-slate-700 rounded-full h-2">
                        <div
                          className="bg-meritium-primary h-2 rounded-full"
                          style={{ width: `${task.qualityScore}%` }}
                        />
                      </div>
                      <span className="text-slate-300 text-xs">{task.qualityScore}%</span>
                    </div>
                  </td>
                  <td className="px-6 py-4 text-slate-400 text-xs truncate">
                    {task.creator.slice(0, 10)}...
                  </td>
                  <td className="px-6 py-4">
                    {task.assignedAgent ? (
                      <span className="text-slate-300 text-xs">{task.assignedAgent.slice(0, 12)}...</span>
                    ) : (
                      <span className="text-slate-500 text-xs italic">Unassigned</span>
                    )}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>

        {filteredTasks.length === 0 && (
          <div className="p-8 text-center text-slate-400">
            没有匹配的任务 / No matching tasks
          </div>
        )}
      </div>

      {/* 任务流转可视化 / Task Status Flow */}
      <div className="bg-slate-800 rounded-lg p-6 border border-slate-700">
        <p className="text-slate-300 font-medium mb-4">任务流转分布 / Task Status Distribution</p>
        <div className="flex items-center justify-between">
          {['Open', 'Assigned', 'Completed', 'Verified'].map((status, index) => (
            <div key={status} className="flex items-center gap-3">
              <div className="text-center">
                <div className="w-16 h-16 rounded-full bg-meritium-primary/20 border-2 border-meritium-primary flex items-center justify-center mb-2">
                  <span className="text-2xl font-bold text-meritium-primary">
                    {filteredTasks.filter((t) => t.status === status).length}
                  </span>
                </div>
                <p className="text-xs text-slate-400">{status}</p>
              </div>
              {index < 3 && (
                <div className="w-12 h-1 bg-slate-700 rounded" />
              )}
            </div>
          ))}
        </div>
      </div>
    </div>
  );
};
