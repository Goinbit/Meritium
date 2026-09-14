/**
 * Stats Card Component
 * 统计卡片组件
 */

import React from 'react';
import { TrendingUp, Users, Coins, CheckCircle2 } from 'lucide-react';

interface StatsCardProps {
  title: string;
  value: string | number;
  subtitle?: string;
  icon?: 'trending' | 'users' | 'coins' | 'check';
  progress?: number;
  progressLabel?: string;
}

const icons = {
  trending: TrendingUp,
  users: Users,
  coins: Coins,
  check: CheckCircle2,
};

export const StatsCard: React.FC<StatsCardProps> = ({
  title,
  value,
  subtitle,
  icon,
  progress,
  progressLabel,
}) => {
  const Icon = icon ? icons[icon] : null;

  return (
    <div className="bg-slate-800 rounded-lg p-6 border border-slate-700 hover:border-meritium-primary/50 transition-colors">
      <div className="flex items-start justify-between mb-4">
        <h3 className="text-slate-400 text-sm font-medium">{title}</h3>
        {Icon && (
          <Icon className="w-5 h-5 text-meritium-primary" />
        )}
      </div>

      <div className="space-y-2">
        <p className="text-2xl font-bold text-white">
          {typeof value === 'number' ? value.toLocaleString() : value}
        </p>
        {subtitle && (
          <p className="text-xs text-slate-400">{subtitle}</p>
        )}
      </div>

      {progress !== undefined && (
        <div className="mt-4 space-y-2">
          <div className="w-full bg-slate-700 rounded-full h-2">
            <div
              className="bg-meritium-primary h-2 rounded-full transition-all"
              style={{ width: `${Math.min(100, progress)}%` }}
            />
          </div>
          {progressLabel && (
            <p className="text-xs text-slate-400">{progressLabel}</p>
          )}
        </div>
      )}
    </div>
  );
};
