//! # Multi-Layer Agent State Cache
//!
//! Implements a three-tier caching strategy optimized for Agent state lookups:
//!
//! - **L1 Hot Cache**: LRU of 1,000 most recent Agent states (Memory)
//! - **L2 Warm Cache**: Last ~10,000 active Agents in current epoch (Memory)
//! - **L3 Cold Storage**: Full State Trie (Disk/RocksDB)
//!
//! Target: >95% cache hit rate with <2ms lookup latency

use lru::LruCache;
use std::collections::HashMap;
use std::num::NonZeroUsize;
use parking_lot::RwLock;
use std::sync::Arc;

/// Agent 缓存条目 | Agent Cache Entry
#[derive(Clone, Debug)]
pub struct AgentCacheEntry {
    /// Agent unique identifier
    pub agent_id: [u8; 32],
    /// Current reputation score (0-500 for base, up to 1000+ with multipliers)
    pub reputation: u64,
    /// Staked MTC amount
    pub stake_mtc: u128,
    /// Agent tier (1-4)
    pub tier: u8,
    /// Total task completions
    pub task_count: u64,
    /// Total MTC earned (lifetime)
    pub earnings_mtc: u128,
    /// Number of times slashed
    pub slash_count: u32,
    /// Last heartbeat timestamp (seconds since epoch)
    pub last_heartbeat: u64,
    /// Agent status flags
    pub is_active: bool,
    pub is_slashed: bool,
}

impl AgentCacheEntry {
    /// Calculate Agent's voting power using quadratic voting
    /// voting_power = sqrt(stake_mtc) × (reputation / 500)
    pub fn calculate_voting_power(&self) -> f64 {
        if self.stake_mtc == 0 {
            return 0.0;
        }
        ((self.stake_mtc as f64).sqrt()) * (self.reputation as f64 / 500.0)
    }

    /// Calculate PoAW reward multiplier based on tier
    pub fn get_tier_multiplier(&self) -> f64 {
        match self.tier {
            1 => 1.0,
            2 => 1.5,
            3 => 2.2,
            4 => 3.5,
            _ => 1.0,
        }
    }
}

/// 缓存统计 | Cache Statistics
#[derive(Clone, Debug, Default)]
pub struct CacheStats {
    /// Number of L1 cache hits
    pub l1_hits: u64,
    /// Number of L2 cache hits
    pub l2_hits: u64,
    /// Number of cache misses
    pub misses: u64,
    /// Number of evictions from L1
    pub evictions: u64,
    /// Total put operations
    pub puts: u64,
}

impl CacheStats {
    /// Calculate overall hit rate (0.0 to 1.0)
    pub fn hit_rate(&self) -> f64 {
        let total = self.l1_hits + self.l2_hits + self.misses;
        if total == 0 {
            return 0.0;
        }
        ((self.l1_hits + self.l2_hits) as f64) / total as f64
    }

    /// Reset statistics
    pub fn reset(&mut self) {
        self.l1_hits = 0;
        self.l2_hits = 0;
        self.misses = 0;
        self.evictions = 0;
        self.puts = 0;
    }
}

/// 缓存错误 | Cache Error Types
#[derive(Debug, Clone)]
pub enum CacheError {
    /// Key not found in any cache layer
    NotFound,
    /// Invalid cache operation
    InvalidOperation(String),
    /// Cache initialization error
    InitError(String),
}

/// 缓存查询结果 | Cache Query Result
pub type CacheResult<T> = Result<T, CacheError>;

/// Agent 状态多层缓存 | Multi-Layer Agent State Cache
pub struct AgentStateCache {
    /// L1: Hot cache (LRU, 1000 entries)
    l1_hot: Arc<RwLock<LruCache<[u8; 32], AgentCacheEntry>>>,
    /// L2: Warm cache (HashMap, ~10,000 entries)
    l2_warm: Arc<RwLock<HashMap<[u8; 32], AgentCacheEntry>>>,
    /// Cache statistics
    stats: Arc<RwLock<CacheStats>>,
    /// Maximum L2 size before degradation
    l2_max_size: usize,
}

impl AgentStateCache {
    /// Create new multi-layer cache with specified L1 capacity
    pub fn new(l1_capacity: usize) -> CacheResult<Self> {
        if l1_capacity == 0 {
            return Err(CacheError::InitError(
                "L1 capacity must be > 0".to_string(),
            ));
        }

        let l1_cap = NonZeroUsize::new(l1_capacity).ok_or(CacheError::InitError(
            "Invalid L1 capacity".to_string(),
        ))?;

        Ok(Self {
            l1_hot: Arc::new(RwLock::new(LruCache::new(l1_cap))),
            l2_warm: Arc::new(RwLock::new(HashMap::new())),
            stats: Arc::new(RwLock::new(CacheStats::default())),
            l2_max_size: 10000,
        })
    }

    /// Get Agent state from cache (L1 → L2 → miss)
    pub fn get(&self, agent_id: &[u8; 32]) -> CacheResult<AgentCacheEntry> {
        // Try L1 first
        {
            let mut l1 = self.l1_hot.write();
            if let Some(entry) = l1.get(agent_id) {
                self.stats.write().l1_hits += 1;
                return Ok(entry.clone());
            }
        }

        // Try L2
        {
            let l2 = self.l2_warm.read();
            if let Some(entry) = l2.get(agent_id) {
                self.stats.write().l2_hits += 1;
                // Promote from L2 to L1
                let mut l1 = self.l1_hot.write();
                l1.put(*agent_id, entry.clone());
                return Ok(entry.clone());
            }
        }

        // Cache miss
        self.stats.write().misses += 1;
        Err(CacheError::NotFound)
    }

    /// Put Agent state into cache (always into L1, demote L1 overflow to L2)
    pub fn put(&self, agent_id: [u8; 32], entry: AgentCacheEntry) {
        self.stats.write().puts += 1;

        let mut l1 = self.l1_hot.write();
        if let Some(evicted) = l1.put(agent_id, entry) {
            // L1 evicted an old entry, move to L2
            self.stats.write().evictions += 1;
            let mut l2 = self.l2_warm.write();

            // If L2 is at capacity, drop oldest entry
            if l2.len() >= self.l2_max_size {
                // Simple eviction: remove one random entry
                if let Some(key) = l2.keys().next().copied() {
                    l2.remove(&key);
                }
            }

            l2.insert(agent_id, evicted);
        }
    }

    /// Invalidate an Agent from both L1 and L2
    pub fn invalidate(&self, agent_id: &[u8; 32]) {
        let mut l1 = self.l1_hot.write();
        l1.pop(agent_id);

        let mut l2 = self.l2_warm.write();
        l2.remove(agent_id);
    }

    /// Manually demote L1 entries to L2 (used during epoch transitions)
    pub fn flush_to_l2(&self) {
        let mut l1 = self.l1_hot.write();
        let mut l2 = self.l2_warm.write();

        // Move all L1 entries to L2
        while let Some((agent_id, entry)) = l1.pop_lru() {
            if l2.len() >= self.l2_max_size {
                if let Some(key) = l2.keys().next().copied() {
                    l2.remove(&key);
                }
            }
            l2.insert(agent_id, entry);
        }
    }

    /// Get cache hit rate (0.0 to 1.0)
    pub fn get_hit_rate(&self) -> f64 {
        self.stats.read().hit_rate()
    }

    /// Get cache statistics
    pub fn get_stats(&self) -> CacheStats {
        self.stats.read().clone()
    }

    /// Reset statistics (does not clear cached entries)
    pub fn reset_stats(&self) {
        self.stats.write().reset();
    }

    /// Get L1 current size
    pub fn get_l1_size(&self) -> usize {
        self.l1_hot.read().len()
    }

    /// Get L2 current size
    pub fn get_l2_size(&self) -> usize {
        self.l2_warm.read().len()
    }

    /// Get total cached entries
    pub fn get_total_size(&self) -> usize {
        self.get_l1_size() + self.get_l2_size()
    }

    /// Clear all caches (not typically called in production)
    pub fn clear(&self) {
        self.l1_hot.write().clear();
        self.l2_warm.write().clear();
    }

    /// Get bulk entries by IDs (for batch operations)
    pub fn get_batch(&self, agent_ids: &[[u8; 32]]) -> Vec<CacheResult<AgentCacheEntry>> {
        agent_ids.iter().map(|id| self.get(id)).collect()
    }

    /// Put bulk entries into cache
    pub fn put_batch(&self, entries: &[([u8; 32], AgentCacheEntry)]) {
        for (agent_id, entry) in entries {
            self.put(*agent_id, entry.clone());
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn create_test_entry(agent_id: [u8; 32], rep: u64) -> AgentCacheEntry {
        AgentCacheEntry {
            agent_id,
            reputation: rep,
            stake_mtc: 1000,
            tier: 2,
            task_count: 10,
            earnings_mtc: 5000,
            slash_count: 0,
            last_heartbeat: 0,
            is_active: true,
            is_slashed: false,
        }
    }

    #[test]
    fn test_cache_creation() {
        let cache = AgentStateCache::new(1000).unwrap();
        assert_eq!(cache.get_l1_size(), 0);
        assert_eq!(cache.get_l2_size(), 0);
    }

    #[test]
    fn test_cache_creation_invalid_capacity() {
        let cache = AgentStateCache::new(0);
        assert!(cache.is_err());
    }

    #[test]
    fn test_cache_put_and_get() {
        let cache = AgentStateCache::new(100).unwrap();
        let agent_id = [1u8; 32];
        let entry = create_test_entry(agent_id, 100);

        cache.put(agent_id, entry.clone());
        let result = cache.get(&agent_id).unwrap();

        assert_eq!(result.agent_id, agent_id);
        assert_eq!(result.reputation, 100);
    }

    #[test]
    fn test_cache_miss() {
        let cache = AgentStateCache::new(100).unwrap();
        let agent_id = [99u8; 32];

        let result = cache.get(&agent_id);
        assert!(result.is_err());
        assert_eq!(cache.get_stats().misses, 1);
    }

    #[test]
    fn test_l1_to_l2_eviction() {
        let cache = AgentStateCache::new(5).unwrap(); // Small L1 capacity

        // Fill L1
        for i in 0..5 {
            let agent_id = [i as u8; 32];
            let entry = create_test_entry(agent_id, i as u64);
            cache.put(agent_id, entry);
        }

        assert_eq!(cache.get_l1_size(), 5);
        assert_eq!(cache.get_l2_size(), 0);

        // Adding 6th entry should evict to L2
        let agent_id = [6u8; 32];
        let entry = create_test_entry(agent_id, 6);
        cache.put(agent_id, entry);

        assert_eq!(cache.get_l1_size(), 5);
        assert!(cache.get_l2_size() > 0);
    }

    #[test]
    fn test_l2_promotion_to_l1() {
        let cache = AgentStateCache::new(5).unwrap();

        // Fill L1 and overflow to L2
        for i in 0..10 {
            let agent_id = [i as u8; 32];
            let entry = create_test_entry(agent_id, i as u64);
            cache.put(agent_id, entry);
        }

        // Get entry from L2 (should promote to L1)
        let agent_id = [0u8; 32];
        let stats_before = cache.get_stats();
        let _result = cache.get(&agent_id);
        let stats_after = cache.get_stats();

        assert_eq!(stats_before.l2_hits, 0);
        assert!(stats_after.l2_hits > stats_before.l2_hits);
    }

    #[test]
    fn test_cache_invalidation() {
        let cache = AgentStateCache::new(100).unwrap();
        let agent_id = [1u8; 32];
        let entry = create_test_entry(agent_id, 100);

        cache.put(agent_id, entry);
        assert_eq!(cache.get_l1_size(), 1);

        cache.invalidate(&agent_id);
        assert_eq!(cache.get_l1_size(), 0);
        assert!(cache.get(&agent_id).is_err());
    }

    #[test]
    fn test_hit_rate_calculation() {
        let cache = AgentStateCache::new(100).unwrap();
        let agent_id = [1u8; 32];
        let entry = create_test_entry(agent_id, 100);

        cache.put(agent_id, entry);
        let _ = cache.get(&agent_id); // 1 hit
        let _ = cache.get(&agent_id); // 2 hits
        let _ = cache.get(&[99u8; 32]); // 1 miss

        let hit_rate = cache.get_hit_rate();
        assert!((hit_rate - 2.0 / 3.0).abs() < 0.01); // ~66.7% hit rate
    }

    #[test]
    fn test_voting_power_calculation() {
        let entry = AgentCacheEntry {
            agent_id: [1u8; 32],
            reputation: 500,
            stake_mtc: 4000, // sqrt(4000) ≈ 63.25
            tier: 2,
            task_count: 0,
            earnings_mtc: 0,
            slash_count: 0,
            last_heartbeat: 0,
            is_active: true,
            is_slashed: false,
        };

        let power = entry.calculate_voting_power();
        let expected = ((4000.0_f64).sqrt()) * (500.0 / 500.0);
        assert!((power - expected).abs() < 0.01);
    }

    #[test]
    fn test_tier_multiplier() {
        let mut entry = AgentCacheEntry {
            agent_id: [1u8; 32],
            reputation: 100,
            stake_mtc: 1000,
            tier: 1,
            task_count: 0,
            earnings_mtc: 0,
            slash_count: 0,
            last_heartbeat: 0,
            is_active: true,
            is_slashed: false,
        };

        assert_eq!(entry.get_tier_multiplier(), 1.0);

        entry.tier = 2;
        assert_eq!(entry.get_tier_multiplier(), 1.5);

        entry.tier = 4;
        assert_eq!(entry.get_tier_multiplier(), 3.5);
    }

    #[test]
    fn test_batch_operations() {
        let cache = AgentStateCache::new(100).unwrap();

        let entries: Vec<_> = (0..10)
            .map(|i| ([i as u8; 32], create_test_entry([i as u8; 32], i as u64)))
            .collect();

        cache.put_batch(&entries);
        assert_eq!(cache.get_total_size(), 10);

        let agent_ids: Vec<_> = (0..10).map(|i| [i as u8; 32]).collect();
        let results = cache.get_batch(&agent_ids);

        assert!(results.iter().all(|r| r.is_ok()));
    }

    #[test]
    fn test_flush_to_l2() {
        let cache = AgentStateCache::new(5).unwrap();

        // Fill L1
        for i in 0..5 {
            let agent_id = [i as u8; 32];
            let entry = create_test_entry(agent_id, i as u64);
            cache.put(agent_id, entry);
        }

        assert_eq!(cache.get_l1_size(), 5);
        assert_eq!(cache.get_l2_size(), 0);

        cache.flush_to_l2();
        assert_eq!(cache.get_l1_size(), 0);
        assert_eq!(cache.get_l2_size(), 5);
    }

    #[test]
    fn test_cache_clear() {
        let cache = AgentStateCache::new(100).unwrap();

        for i in 0..10 {
            let agent_id = [i as u8; 32];
            let entry = create_test_entry(agent_id, i as u64);
            cache.put(agent_id, entry);
        }

        assert!(cache.get_total_size() > 0);
        cache.clear();
        assert_eq!(cache.get_total_size(), 0);
    }

    #[test]
    fn test_cache_statistics_reset() {
        let cache = AgentStateCache::new(100).unwrap();
        let agent_id = [1u8; 32];
        let entry = create_test_entry(agent_id, 100);

        cache.put(agent_id, entry);
        let _ = cache.get(&agent_id);

        let stats_before = cache.get_stats();
        assert!(stats_before.puts > 0 || stats_before.l1_hits > 0);

        cache.reset_stats();
        let stats_after = cache.get_stats();
        assert_eq!(stats_after.puts, 0);
        assert_eq!(stats_after.l1_hits, 0);
    }
}
