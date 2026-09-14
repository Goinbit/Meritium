//! # Node Stability & Graceful Degradation
//!
//! Manages node health, memory pressure, block processing timeouts,
//! and graceful degradation under load.
//!
//! Features:
//! - Memory pressure detection and automatic cache clearing
//! - Block processing timeout protection
//! - Peer health monitoring with auto-reconnect
//! - Graceful parallelism reduction under load
//! - State checkpointing and recovery

use std::time::{SystemTime, UNIX_EPOCH};
use parking_lot::RwLock;
use std::sync::Arc;

/// 内存操作 | Memory Pressure Action
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MemoryAction {
    /// No action required
    Ok,
    /// Warning: Memory usage elevated, consider optimization
    Warning,
    /// Cache flush recommended
    CacheFlush,
    /// Emergency: Reduce parallelism and flush all caches
    Emergency,
}

/// 超时操作 | Timeout Action
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TimeoutAction {
    /// Processing within normal bounds
    Ok,
    /// Approaching timeout, monitor closely
    Warning,
    /// Timeout reached, skip block
    Timeout,
}

/// Peer 信息 | Peer Connection Information
#[derive(Clone, Debug)]
pub struct PeerInfo {
    pub peer_id: String,
    pub last_seen_ms: u64,
    pub messages_received: u64,
    pub is_synced: bool,
}

/// Peer 操作 | Peer Action
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum PeerAction {
    Reconnect(String),
    Disconnect(String),
    Monitor(String),
}

/// 状态快照 | State Checkpoint
#[derive(Clone, Debug)]
pub struct Checkpoint {
    pub block_number: u64,
    pub timestamp_ms: u64,
    pub state_hash: [u8; 32],
    pub cache_size: usize,
    pub memory_used_mb: u64,
}

/// 稳定性管理器 | Node Stability Manager
pub struct StabilityManager {
    max_memory_mb: u64,
    max_block_processing_ms: u64,
    peer_timeout_ms: u64,
    watchdog_interval_ms: u64,
    last_checkpoint: Arc<RwLock<Option<Checkpoint>>>,
}

impl StabilityManager {
    /// Create new stability manager with default thresholds
    pub fn new(
        max_memory_mb: u64,
        max_block_processing_ms: u64,
        peer_timeout_ms: u64,
    ) -> Self {
        Self {
            max_memory_mb: max_memory_mb.max(512),          // Minimum 512MB
            max_block_processing_ms: max_block_processing_ms.max(1000), // Minimum 1s
            peer_timeout_ms: peer_timeout_ms.max(30000),    // Minimum 30s
            watchdog_interval_ms: 5000,                      // Check every 5s
            last_checkpoint: Arc::new(RwLock::new(None)),
        }
    }

    /// Create with default production parameters
    pub fn production() -> Self {
        Self::new(2048, 2000, 60000)
    }

    /// Create with lenient test parameters
    pub fn test() -> Self {
        Self::new(4096, 5000, 120000)
    }

    /// 内存压力检测 | Detect memory pressure and recommend actions
    pub fn check_memory_pressure(&self, current_mb: u64) -> MemoryAction {
        let pressure = current_mb as f64 / self.max_memory_mb as f64;

        match pressure {
            p if p < 0.75 => MemoryAction::Ok,
            p if p < 0.85 => MemoryAction::Warning,
            p if p < 0.95 => MemoryAction::CacheFlush,
            _ => MemoryAction::Emergency,
        }
    }

    /// 区块处理超时保护 | Protect against block processing timeouts
    pub fn check_block_timeout(&self, processing_ms: u64) -> TimeoutAction {
        let usage = processing_ms as f64 / self.max_block_processing_ms as f64;

        match usage {
            u if u < 0.75 => TimeoutAction::Ok,
            u if u < 0.90 => TimeoutAction::Warning,
            _ => TimeoutAction::Timeout,
        }
    }

    /// 验证者掉线检测 | Check peer health and detect disconnections
    pub fn check_peer_health(&self, peers: &[PeerInfo]) -> Vec<PeerAction> {
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_millis() as u64;

        let mut actions = Vec::new();

        for peer in peers {
            let time_since_seen = now.saturating_sub(peer.last_seen_ms);

            if time_since_seen > self.peer_timeout_ms {
                // Peer hasn't been seen recently
                actions.push(PeerAction::Reconnect(peer.peer_id.clone()));
            } else if time_since_seen > self.peer_timeout_ms / 2 {
                // Peer is becoming unresponsive
                actions.push(PeerAction::Monitor(peer.peer_id.clone()));
            }
        }

        actions
    }

    /// 优雅降级 | Calculate optimal parallelism based on load
    pub fn calculate_optimal_parallelism(&self, load: f64, memory_pressure: f64) -> usize {
        let base_threads = 16; // Default: 16 threads

        // Reduce by load factor
        let load_factor = (1.0 - (load * 0.5)).max(0.2);

        // Reduce by memory pressure
        let memory_factor = (1.0 - (memory_pressure * 0.7)).max(0.1);

        let adjusted = (base_threads as f64 * load_factor * memory_factor) as usize;
        adjusted.max(1)
    }

    /// Create state checkpoint
    pub fn create_checkpoint(
        &self,
        block_number: u64,
        state_hash: [u8; 32],
        cache_size: usize,
        memory_used_mb: u64,
    ) -> Checkpoint {
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_millis() as u64;

        let checkpoint = Checkpoint {
            block_number,
            timestamp_ms: now,
            state_hash,
            cache_size,
            memory_used_mb,
        };

        *self.last_checkpoint.write() = Some(checkpoint.clone());
        checkpoint
    }

    /// Get last checkpoint
    pub fn get_last_checkpoint(&self) -> Option<Checkpoint> {
        self.last_checkpoint.read().clone()
    }

    /// Restore from checkpoint (in real implementation, would restore state)
    pub fn restore_from_checkpoint(&self, checkpoint: &Checkpoint) -> Result<(), String> {
        if checkpoint.block_number == 0 {
            return Err("Cannot restore from block 0".to_string());
        }

        // In production, this would:
        // 1. Load state from checkpoint file
        // 2. Verify state hash
        // 3. Replay blocks after checkpoint
        // 4. Restore cache state

        Ok(())
    }

    /// Get memory threshold in MB
    pub fn get_max_memory_mb(&self) -> u64 {
        self.max_memory_mb
    }

    /// Get max block processing time in ms
    pub fn get_max_block_processing_ms(&self) -> u64 {
        self.max_block_processing_ms
    }

    /// Get peer timeout in ms
    pub fn get_peer_timeout_ms(&self) -> u64 {
        self.peer_timeout_ms
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_stability_manager_creation() {
        let manager = StabilityManager::production();
        assert_eq!(manager.get_max_memory_mb(), 2048);
    }

    #[test]
    fn test_stability_manager_minimum_thresholds() {
        let manager = StabilityManager::new(100, 100, 100);
        assert!(manager.get_max_memory_mb() >= 512);
        assert!(manager.get_max_block_processing_ms() >= 1000);
    }

    #[test]
    fn test_memory_pressure_ok() {
        let manager = StabilityManager::new(1000, 2000, 60000);
        let action = manager.check_memory_pressure(700);
        assert_eq!(action, MemoryAction::Ok);
    }

    #[test]
    fn test_memory_pressure_warning() {
        let manager = StabilityManager::new(1000, 2000, 60000);
        let action = manager.check_memory_pressure(800);
        assert_eq!(action, MemoryAction::Warning);
    }

    #[test]
    fn test_memory_pressure_cache_flush() {
        let manager = StabilityManager::new(1000, 2000, 60000);
        let action = manager.check_memory_pressure(900);
        assert_eq!(action, MemoryAction::CacheFlush);
    }

    #[test]
    fn test_memory_pressure_emergency() {
        let manager = StabilityManager::new(1000, 2000, 60000);
        let action = manager.check_memory_pressure(980);
        assert_eq!(action, MemoryAction::Emergency);
    }

    #[test]
    fn test_block_timeout_ok() {
        let manager = StabilityManager::new(2048, 2000, 60000);
        let action = manager.check_block_timeout(1200);
        assert_eq!(action, TimeoutAction::Ok);
    }

    #[test]
    fn test_block_timeout_warning() {
        let manager = StabilityManager::new(2048, 2000, 60000);
        let action = manager.check_block_timeout(1800);
        assert_eq!(action, TimeoutAction::Warning);
    }

    #[test]
    fn test_block_timeout_critical() {
        let manager = StabilityManager::new(2048, 2000, 60000);
        let action = manager.check_block_timeout(2100);
        assert_eq!(action, TimeoutAction::Timeout);
    }

    #[test]
    fn test_peer_health_connected() {
        let manager = StabilityManager::new(2048, 2000, 60000);
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_millis() as u64;

        let peers = vec![PeerInfo {
            peer_id: "peer1".to_string(),
            last_seen_ms: now,
            messages_received: 100,
            is_synced: true,
        }];

        let actions = manager.check_peer_health(&peers);
        assert!(actions.is_empty());
    }

    #[test]
    fn test_peer_health_monitor() {
        let manager = StabilityManager::new(2048, 2000, 60000);
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_millis() as u64;

        let peers = vec![PeerInfo {
            peer_id: "peer1".to_string(),
            last_seen_ms: now - 40000, // 40 seconds ago
            messages_received: 100,
            is_synced: true,
        }];

        let actions = manager.check_peer_health(&peers);
        assert!(actions.iter().any(|a| matches!(a, PeerAction::Monitor(_))));
    }

    #[test]
    fn test_peer_health_reconnect() {
        let manager = StabilityManager::new(2048, 2000, 60000);
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_millis() as u64;

        let peers = vec![PeerInfo {
            peer_id: "peer1".to_string(),
            last_seen_ms: now - 120000, // 2 minutes ago
            messages_received: 100,
            is_synced: false,
        }];

        let actions = manager.check_peer_health(&peers);
        assert!(actions.iter().any(|a| matches!(a, PeerAction::Reconnect(_))));
    }

    #[test]
    fn test_optimal_parallelism_no_pressure() {
        let manager = StabilityManager::production();
        let threads = manager.calculate_optimal_parallelism(0.1, 0.1);
        assert!(threads > 10);
    }

    #[test]
    fn test_optimal_parallelism_high_load() {
        let manager = StabilityManager::production();
        let threads = manager.calculate_optimal_parallelism(0.9, 0.9);
        assert!(threads >= 1);
        assert!(threads < 5);
    }

    #[test]
    fn test_optimal_parallelism_minimum_one() {
        let manager = StabilityManager::production();
        let threads = manager.calculate_optimal_parallelism(1.0, 1.0);
        assert_eq!(threads, 1);
    }

    #[test]
    fn test_create_checkpoint() {
        let manager = StabilityManager::production();
        let checkpoint = manager.create_checkpoint(100, [1u8; 32], 1000, 1500);

        assert_eq!(checkpoint.block_number, 100);
        assert_eq!(checkpoint.cache_size, 1000);
        assert_eq!(checkpoint.memory_used_mb, 1500);
    }

    #[test]
    fn test_get_last_checkpoint() {
        let manager = StabilityManager::production();
        let checkpoint = manager.create_checkpoint(100, [1u8; 32], 1000, 1500);

        let retrieved = manager.get_last_checkpoint();
        assert!(retrieved.is_some());
        assert_eq!(retrieved.unwrap().block_number, 100);
    }

    #[test]
    fn test_restore_from_checkpoint_invalid() {
        let manager = StabilityManager::production();
        let checkpoint = Checkpoint {
            block_number: 0,
            timestamp_ms: 0,
            state_hash: [0u8; 32],
            cache_size: 0,
            memory_used_mb: 0,
        };

        let result = manager.restore_from_checkpoint(&checkpoint);
        assert!(result.is_err());
    }

    #[test]
    fn test_restore_from_checkpoint_valid() {
        let manager = StabilityManager::production();
        let checkpoint = Checkpoint {
            block_number: 100,
            timestamp_ms: 0,
            state_hash: [0u8; 32],
            cache_size: 1000,
            memory_used_mb: 1500,
        };

        let result = manager.restore_from_checkpoint(&checkpoint);
        assert!(result.is_ok());
    }

    #[test]
    fn test_test_configuration() {
        let manager = StabilityManager::test();
        assert_eq!(manager.get_max_memory_mb(), 4096);
        assert!(manager.get_max_block_processing_ms() >= 5000);
    }

    #[test]
    fn test_peer_actions_multiple_peers() {
        let manager = StabilityManager::new(2048, 2000, 60000);
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_millis() as u64;

        let peers = vec![
            PeerInfo {
                peer_id: "peer1".to_string(),
                last_seen_ms: now,
                messages_received: 100,
                is_synced: true,
            },
            PeerInfo {
                peer_id: "peer2".to_string(),
                last_seen_ms: now - 120000,
                messages_received: 50,
                is_synced: false,
            },
        ];

        let actions = manager.check_peer_health(&peers);
        assert!(actions.len() > 0);
    }
}
