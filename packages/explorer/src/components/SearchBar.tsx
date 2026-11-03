import type { AgentInfo, TaskInfo } from '../types';
/**
 * Search Bar Component
 * 搜索栏组件
 */

import React, { useState } from 'react';
import { Search } from 'lucide-react';
import { SearchResult } from '../types';

interface SearchBarProps {
  onSearch: (query: string) => SearchResult;
  onResultClick?: (result: SearchResult) => void;
}

export const SearchBar: React.FC<SearchBarProps> = ({ onSearch, onResultClick }) => {
  const [query, setQuery] = useState('');
  const [showResults, setShowResults] = useState(false);
  const [result, setResult] = useState<SearchResult | null>(null);

  const handleSearch = (e: React.FormEvent) => {
    e.preventDefault();
    if (!query.trim()) return;

    const searchResult = onSearch(query);
    setResult(searchResult);
    setShowResults(true);

    if (onResultClick) {
      onResultClick(searchResult);
    }
  };

  return (
    <div className="relative flex-1 max-w-2xl">
      <form onSubmit={handleSearch} className="relative">
        <Search className="absolute left-3 top-1/2 -translate-y-1/2 w-5 h-5 text-slate-400" />
        <input
          type="text"
          placeholder="搜索 Agent ID / Task ID / 交易哈希 / 区块号... Search Agent/Task/Tx/Block"
          value={query}
          onChange={(e) => setQuery(e.target.value)}
          className="w-full bg-slate-800 text-white placeholder-slate-500 rounded-lg pl-10 pr-4 py-2 border border-slate-700 focus:outline-none focus:border-meritium-primary transition-colors"
        />
      </form>

      {showResults && result && result.type !== 'none' && (
        <div className="absolute top-full left-0 right-0 mt-2 bg-slate-800 rounded-lg border border-slate-700 p-4 z-50">
          <p className="text-sm text-slate-400 mb-2">
            搜索结果 / Search Result
          </p>
          <div className="bg-slate-700/50 p-3 rounded text-white text-sm">
            <p className="font-medium mb-1">
              {result.type === 'agent' && `Agent: ${(result.data as AgentInfo | null)?.agentId}`}
              {result.type === 'task' && `Task: ${(result.data as TaskInfo | null)?.taskId}`}
              {result.type === 'block' && `Block: #${(result.data as any)?.blockNumber}`}
              {result.type === 'transaction' && 'Transaction Found'}
            </p>
            <p className="text-xs text-slate-400">点击结果查看详情 / Click to view details</p>
          </div>
        </div>
      )}
    </div>
  );
};
