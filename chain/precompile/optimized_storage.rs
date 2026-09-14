//! 存储优化模块 / Storage Optimization Module
//!
//! 本模块为大规模 Agent 场景提供优化的存储实现，包括：
//! - 抽象存储接口定义（AgentStore trait）
//! - 内存存储实现（InMemoryAgentStore）
//! - 带 LRU 缓存层的存储实现（CachedAgentStore）
//! - 批量操作支持
//! - 缓存统计信息

use crate::types::{Address, AgentId, AgentRecord, PrecompileError, PrecompileResult};
use std::collections::{HashMap, VecDeque};

/// Agent 存储抽象接口 / Agent Storage Abstraction Trait
/// 定义所有存储实现必须支持的操作
pub trait AgentStore: Send + Sync {
    /// 获取单个 Agent 记录 / Get a single Agent record
    fn get(&self, agent_id: &AgentId) -> PrecompileResult<Option<AgentRecord>>;

    /// 存储单个 Agent 记录 / Store a single Agent record
    fn put(&mut self, record: AgentRecord) -> PrecompileResult<()>;

    /// 删除 Agent 记录 / Delete an Agent record
    fn delete(&mut self, agent_id: &AgentId) -> PrecompileResult<()>;

    /// 检查 Agent 是否存在 / Check if Agent exists
    fn contains(&self, agent_id: &AgentId) -> PrecompileResult<bool>;

    /// 批量获取 Agent 记录 / Batch get Agent records
    fn batch_get(&self, agent_ids: &[AgentId]) -> PrecompileResult<Vec<Option<AgentRecord>>>;

    /// 批量存储 Agent 记录 / Batch store Agent records
    fn batch_put(&mut self, records: Vec<AgentRecord>) -> PrecompileResult<()>;

    /// 获取存储中的总 Agent 数 / Get total count of Agents in storage
    fn count(&self) -> PrecompileResult<u64>;

    /// 获取存储的统计信息 / Get storage statistics
    fn stats(&self) -> StorageStats;
}

/// 存储统计信息 / Storage Statistics
#[derive(Clone, Debug)]
pub struct StorageStats {
    /// 存储中的 Agent 总数 / Total Agents in storage
    pub total_agents: u64,

    /// 总查询次数（包括缓存命中和未命中）/ Total query count
    pub total_queries: u64,

    /// 缓存命中次数 / Cache hits (for cached implementations)
    pub cache_hits: u64,

    /// 缓存未命中次数 / Cache misses (for cached implementations)
    pub cache_misses: u64,

    /// 缓存命中率 (0.0-1.0) / Cache hit rate (0.0-1.0)
    pub cache_hit_rate: f64,

    /// 存储中的最大 Agent 数 / Max capacity
    pub max_capacity: u64,
}

impl Default for StorageStats {
    fn default() -> Self {
        StorageStats {
            total_agents: 0,
            total_queries: 0,
            cache_hits: 0,
            cache_misses: 0,
            cache_hit_rate: 0.0,
            max_capacity: u64::MAX,
        }
    }
}

/// 内存 Agent 存储实现 / In-Memory Agent Store Implementation
/// 基于 HashMap 的简单存储，适合小规模场景
pub struct InMemoryAgentStore {
    /// 存储映射：AgentId (hex) -> AgentRecord
    data: HashMap<String, AgentRecord>,

    /// 查询统计 / Query statistics
    stats: StorageStats,
}

impl InMemoryAgentStore {
    /// 创建新的内存存储实例 / Create a new in-memory store instance
    pub fn new() -> Self {
        InMemoryAgentStore {
            data: HashMap::new(),
            stats: StorageStats::default(),
        }
    }

    /// 清空所有数据 / Clear all data
    pub fn clear(&mut self) {
        self.data.clear();
        self.stats.total_agents = 0;
        self.stats.total_queries = 0;
    }
}

impl Default for InMemoryAgentStore {
    fn default() -> Self {
        Self::new()
    }
}

impl AgentStore for InMemoryAgentStore {
    fn get(&self, agent_id: &AgentId) -> PrecompileResult<Option<AgentRecord>> {
        let key = hex::encode(agent_id.as_bytes());
        Ok(self.data.get(&key).cloned())
    }

    fn put(&mut self, record: AgentRecord) -> PrecompileResult<()> {
        let key = hex::encode(record.agent_id.as_bytes());
        if !self.data.contains_key(&key) {
            self.stats.total_agents += 1;
        }
        self.data.insert(key, record);
        Ok(())
    }

    fn delete(&mut self, agent_id: &AgentId) -> PrecompileResult<()> {
        let key = hex::encode(agent_id.as_bytes());
        if self.data.remove(&key).is_some() {
            self.stats.total_agents = self.stats.total_agents.saturating_sub(1);
        }
        Ok(())
    }

    fn contains(&self, agent_id: &AgentId) -> PrecompileResult<bool> {
        let key = hex::encode(agent_id.as_bytes());
        Ok(self.data.contains_key(&key))
    }

    fn batch_get(&self, agent_ids: &[AgentId]) -> PrecompileResult<Vec<Option<AgentRecord>>> {
        Ok(agent_ids
            .iter()
            .map(|id| {
                let key = hex::encode(id.as_bytes());
                self.data.get(&key).cloned()
            })
            .collect())
    }

    fn batch_put(&mut self, records: Vec<AgentRecord>) -> PrecompileResult<()> {
        for record in records {
            self.put(record)?;
        }
        Ok(())
    }

    fn count(&self) -> PrecompileResult<u64> {
        Ok(self.data.len() as u64)
    }

    fn stats(&self) -> StorageStats {
        self.stats.clone()
    }
}

/// LRU 缓存项 / LRU Cache Entry
struct CacheEntry {
    record: AgentRecord,
    /// 最后访问时间戳 / Last access timestamp (relative)
    access_time: u64,
}

/// 带 LRU 缓存层的 Agent 存储实现 / Cached Agent Store with LRU
/// 在后端存储上加一层 LRU 缓存，提高频繁访问的性能
pub struct CachedAgentStore {
    /// LRU 缓存 / LRU cache
    cache: HashMap<String, CacheEntry>,

    /// 缓存容量 / Cache capacity
    cache_capacity: usize,

    /// 访问顺序队列（用于 LRU eviction）/ Access order queue for LRU eviction
    access_order: VecDeque<String>,

    /// 后端存储 / Backend storage
    backend: Box<dyn AgentStore>,

    /// 统计信息 / Statistics
    stats: StorageStats,

    /// 访问时钟 / Access clock for timestamp tracking
    access_clock: u64,
}

impl CachedAgentStore {
    /// 创建新的缓存存储，使用内存存储作为后端 / Create cached store with in-memory backend
    pub fn new(cache_capacity: usize) -> Self {
        Self::with_backend(cache_capacity, Box::new(InMemoryAgentStore::new()))
    }

    /// 创建新的缓存存储，使用自定义后端 / Create cached store with custom backend
    pub fn with_backend(cache_capacity: usize, backend: Box<dyn AgentStore>) -> Self {
        let backend_stats = backend.stats();
        let mut stats = StorageStats::default();
        stats.max_capacity = cache_capacity as u64;
        stats.total_agents = backend_stats.total_agents;

        CachedAgentStore {
            cache: HashMap::new(),
            cache_capacity,
            access_order: VecDeque::new(),
            backend,
            stats,
            access_clock: 0,
        }
    }

    /// 获取缓存命中率 / Get cache hit rate
    pub fn cache_hit_rate(&self) -> f64 {
        if self.stats.total_queries == 0 {
            0.0
        } else {
            self.stats.cache_hits as f64 / self.stats.total_queries as f64
        }
    }

    /// 清空缓存（但不清空后端存储）/ Clear cache (but not backend storage)
    pub fn clear_cache(&mut self) {
        self.cache.clear();
        self.access_order.clear();
    }

    /// 获取缓存中的 Agent 数 / Get number of Agents in cache
    pub fn cache_size(&self) -> usize {
        self.cache.len()
    }

    /// 驱逐最少使用的项 / Evict least recently used entry
    fn evict_lru(&mut self) {
        if let Some(key) = self.access_order.pop_front() {
            self.cache.remove(&key);
        }
    }

    /// 更新访问顺序 / Update access order (move to end)
    fn update_access_order(&mut self, key: &str) {
        self.access_order.retain(|k| k != key);
        self.access_order.push_back(key.to_string());
        self.access_clock += 1;
    }
}

impl AgentStore for CachedAgentStore {
    fn get(&self, agent_id: &AgentId) -> PrecompileResult<Option<AgentRecord>> {
        let key = hex::encode(agent_id.as_bytes());

        // 检查缓存
        if let Some(entry) = self.cache.get(&key) {
            return Ok(Some(entry.record.clone()));
        }

        // 从后端存储获取
        self.backend.get(agent_id)
    }

    fn put(&mut self, record: AgentRecord) -> PrecompileResult<()> {
        let key = hex::encode(record.agent_id.as_bytes());

        // 检查是否为新 Agent
        let is_new = !self.cache.contains_key(&key)
            && self.backend.get(&record.agent_id)?.is_none();

        if is_new {
            self.stats.total_agents += 1;
        }

        // 检查缓存是否满了
        if self.cache.len() >= self.cache_capacity {
            self.evict_lru();
        }

        // 添加到缓存和后端
        self.cache.insert(
            key.clone(),
            CacheEntry {
                record: record.clone(),
                access_time: self.access_clock,
            },
        );
        self.update_access_order(&key);
        self.backend.put(record)
    }

    fn delete(&mut self, agent_id: &AgentId) -> PrecompileResult<()> {
        let key = hex::encode(agent_id.as_bytes());

        // 从缓存删除
        if self.cache.remove(&key).is_some() {
            self.access_order.retain(|k| k != &key);
        }

        // 从后端删除
        self.backend.delete(agent_id)?;
        self.stats.total_agents = self.stats.total_agents.saturating_sub(1);
        Ok(())
    }

    fn contains(&self, agent_id: &AgentId) -> PrecompileResult<bool> {
        let key = hex::encode(agent_id.as_bytes());

        if self.cache.contains_key(&key) {
            return Ok(true);
        }

        self.backend.contains(agent_id)
    }

    fn batch_get(&self, agent_ids: &[AgentId]) -> PrecompileResult<Vec<Option<AgentRecord>>> {
        let mut results = Vec::new();

        for agent_id in agent_ids {
            results.push(self.get(agent_id)?);
        }

        Ok(results)
    }

    fn batch_put(&mut self, records: Vec<AgentRecord>) -> PrecompileResult<()> {
        for record in records {
            self.put(record)?;
        }
        Ok(())
    }

    fn count(&self) -> PrecompileResult<u64> {
        self.backend.count()
    }

    fn stats(&self) -> StorageStats {
        let total_queries = self.stats.cache_hits + self.stats.cache_misses;
        let cache_hit_rate = if total_queries == 0 {
            0.0
        } else {
            self.stats.cache_hits as f64 / total_queries as f64
        };

        StorageStats {
            total_agents: self.stats.total_agents,
            total_queries,
            cache_hits: self.stats.cache_hits,
            cache_misses: self.stats.cache_misses,
            cache_hit_rate,
            max_capacity: self.cache_capacity as u64,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::types::AgentTier;

    #[test]
    fn test_in_memory_store() -> PrecompileResult<()> {
        let mut store = InMemoryAgentStore::new();
        let agent_id = AgentId::new([1u8; 32]);
        let wallet = Address::new([2u8; 20]);
        let record = AgentRecord::new(agent_id, wallet, AgentTier::Tier1, 500);

        // 测试 put 和 get
        store.put(record.clone())?;
        let retrieved = store.get(&agent_id)?;
        assert!(retrieved.is_some());
        assert_eq!(retrieved.unwrap().agent_id, agent_id);

        // 测试 contains
        assert!(store.contains(&agent_id)?);

        // 测试 delete
        store.delete(&agent_id)?;
        assert!(!store.contains(&agent_id)?);

        Ok(())
    }

    #[test]
    fn test_cached_store() -> PrecompileResult<()> {
        let mut store = CachedAgentStore::new(2);
        let agent_id1 = AgentId::new([1u8; 32]);
        let agent_id2 = AgentId::new([2u8; 32]);
        let wallet1 = Address::new([3u8; 20]);
        let wallet2 = Address::new([4u8; 20]);

        let record1 = AgentRecord::new(agent_id1, wallet1, AgentTier::Tier1, 500);
        let record2 = AgentRecord::new(agent_id2, wallet2, AgentTier::Tier2, 2000);

        // 添加记录
        store.put(record1)?;
        store.put(record2)?;

        // 验证缓存大小
        assert_eq!(store.cache_size(), 2);

        // 验证检索
        let retrieved = store.get(&agent_id1)?;
        assert!(retrieved.is_some());

        Ok(())
    }

    #[test]
    fn test_batch_operations() -> PrecompileResult<()> {
        let mut store = InMemoryAgentStore::new();
        let mut records = Vec::new();

        for i in 0..5 {
            let mut id_bytes = [0u8; 32];
            id_bytes[0] = i as u8;
            let agent_id = AgentId::new(id_bytes);

            let mut wallet_bytes = [0u8; 20];
            wallet_bytes[0] = (i + 10) as u8;
            let wallet = Address::new(wallet_bytes);

            records.push(AgentRecord::new(agent_id, wallet, AgentTier::Tier1, 500));
        }

        // 批量写入
        store.batch_put(records.clone())?;

        // 批量读取
        let agent_ids: Vec<_> = records.iter().map(|r| r.agent_id).collect();
        let results = store.batch_get(&agent_ids)?;

        assert_eq!(results.len(), 5);
        assert!(results.iter().all(|r| r.is_some()));

        Ok(())
    }
}
