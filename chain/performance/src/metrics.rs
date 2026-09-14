//! # Performance Metrics Collection & Monitoring
//!
//! Collects node-level performance metrics for monitoring, alerting, and optimization.
//! Exports to Prometheus format for integration with monitoring stacks.
//!
//! Targets:
//! - Block time: <2,000ms
//! - TPS: >10,000
//! - Cache hit rate: >95%
//! - Memory: <2,048MB

use std::collections::VecDeque;
use parking_lot::RwLock;
use std::sync::Arc;

/// 移动平均窗口 | Moving Average Window
#[derive(Clone, Debug)]
pub struct MovingAverage {
    window_size: usize,
    values: Arc<RwLock<VecDeque<f64>>>,
}

impl MovingAverage {
    /// Create new moving average with window size
    pub fn new(window_size: usize) -> Self {
        Self {
            window_size: window_size.max(1),
            values: Arc::new(RwLock::new(VecDeque::with_capacity(window_size))),
        }
    }

    /// Record new value
    pub fn record(&self, value: f64) {
        let mut values = self.values.write();
        values.push_back(value);

        if values.len() > self.window_size {
            values.pop_front();
        }
    }

    /// Get current average
    pub fn get_average(&self) -> f64 {
        let values = self.values.read();
        if values.is_empty() {
            return 0.0;
        }
        values.iter().sum::<f64>() / values.len() as f64
    }

    /// Get min value in window
    pub fn get_min(&self) -> f64 {
        let values = self.values.read();
        values
            .iter()
            .copied()
            .fold(f64::INFINITY, f64::min)
    }

    /// Get max value in window
    pub fn get_max(&self) -> f64 {
        let values = self.values.read();
        values
            .iter()
            .copied()
            .fold(f64::NEG_INFINITY, f64::max)
    }

    /// Get sample count
    pub fn get_sample_count(&self) -> usize {
        self.values.read().len()
    }
}

/// 告警级别 | Alert Severity Level
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub enum AlertLevel {
    Info = 0,
    Warning = 1,
    Critical = 2,
}

/// 性能告警 | Performance Alert
#[derive(Debug, Clone)]
pub struct Alert {
    pub level: AlertLevel,
    pub metric: String,
    pub value: f64,
    pub threshold: f64,
    pub message: String,
}

/// 区块信息 | Block Execution Metrics
#[derive(Clone, Debug)]
pub struct BlockMetrics {
    pub block_number: u64,
    pub transaction_count: usize,
    pub block_time_ms: u64,
    pub agent_transaction_count: usize,
    pub precompile_calls: u64,
    pub poaw_calculations: u64,
    pub memory_used_mb: u64,
    pub peer_count: u32,
}

/// 节点性能指标 | Node Performance Metrics
#[derive(Clone)]
pub struct NodeMetrics {
    block_time_ms: Arc<RwLock<MovingAverage>>,
    tps: Arc<RwLock<MovingAverage>>,
    cache_hit_rate: Arc<RwLock<f64>>,
    agent_tx_ratio: Arc<RwLock<f64>>,
    precompile_calls_per_block: Arc<RwLock<u64>>,
    poaw_calculations_per_block: Arc<RwLock<u64>>,
    parallel_efficiency: Arc<RwLock<f64>>,
    memory_usage_mb: Arc<RwLock<u64>>,
    peer_count: Arc<RwLock<u32>>,
    total_blocks: Arc<RwLock<u64>>,
    total_transactions: Arc<RwLock<u64>>,
}

impl NodeMetrics {
    /// Create new metrics tracker with default parameters
    pub fn new() -> Self {
        Self {
            block_time_ms: Arc::new(RwLock::new(MovingAverage::new(100))), // 100-block window
            tps: Arc::new(RwLock::new(MovingAverage::new(100))),
            cache_hit_rate: Arc::new(RwLock::new(0.0)),
            agent_tx_ratio: Arc::new(RwLock::new(0.0)),
            precompile_calls_per_block: Arc::new(RwLock::new(0)),
            poaw_calculations_per_block: Arc::new(RwLock::new(0)),
            parallel_efficiency: Arc::new(RwLock::new(0.0)),
            memory_usage_mb: Arc::new(RwLock::new(0)),
            peer_count: Arc::new(RwLock::new(0)),
            total_blocks: Arc::new(RwLock::new(0)),
            total_transactions: Arc::new(RwLock::new(0)),
        }
    }

    /// Record metrics for a newly produced block
    pub fn record_block(&self, block_info: &BlockMetrics) {
        // Update block time
        self.block_time_ms.read().record(block_info.block_time_ms as f64);

        // Calculate TPS for this block
        let tps = if block_info.block_time_ms > 0 {
            (block_info.transaction_count as f64 / block_info.block_time_ms as f64) * 1000.0
        } else {
            0.0
        };
        self.tps.read().record(tps);

        // Update Agent transaction ratio
        let agent_ratio = if block_info.transaction_count > 0 {
            block_info.agent_transaction_count as f64 / block_info.transaction_count as f64
        } else {
            0.0
        };
        *self.agent_tx_ratio.write() = agent_ratio;

        // Update precompile and PoAW metrics
        *self.precompile_calls_per_block.write() = block_info.precompile_calls;
        *self.poaw_calculations_per_block.write() = block_info.poaw_calculations;

        // Update memory and peer count
        *self.memory_usage_mb.write() = block_info.memory_used_mb;
        *self.peer_count.write() = block_info.peer_count;

        // Increment totals
        *self.total_blocks.write() += 1;
        *self.total_transactions.write() += block_info.transaction_count as u64;
    }

    /// Update cache hit rate
    pub fn update_cache_hit_rate(&self, hit_rate: f64) {
        *self.cache_hit_rate.write() = hit_rate.clamp(0.0, 1.0);
    }

    /// Update parallel execution efficiency (0.0-1.0)
    pub fn update_parallel_efficiency(&self, efficiency: f64) {
        *self.parallel_efficiency.write() = efficiency.clamp(0.0, 1.0);
    }

    /// Get average block time
    pub fn get_avg_block_time_ms(&self) -> f64 {
        self.block_time_ms.read().get_average()
    }

    /// Get average TPS
    pub fn get_avg_tps(&self) -> f64 {
        self.tps.read().get_average()
    }

    /// Get current cache hit rate
    pub fn get_cache_hit_rate(&self) -> f64 {
        *self.cache_hit_rate.read()
    }

    /// Get Agent transaction ratio
    pub fn get_agent_tx_ratio(&self) -> f64 {
        *self.agent_tx_ratio.read()
    }

    /// Get memory usage
    pub fn get_memory_usage_mb(&self) -> u64 {
        *self.memory_usage_mb.read()
    }

    /// Get connected peer count
    pub fn get_peer_count(&self) -> u32 {
        *self.peer_count.read()
    }

    /// Get parallel execution efficiency
    pub fn get_parallel_efficiency(&self) -> f64 {
        *self.parallel_efficiency.read()
    }

    /// Check if node is healthy based on metrics
    pub fn is_healthy(&self) -> bool {
        let block_time = self.get_avg_block_time_ms();
        let memory = self.get_memory_usage_mb();
        let hit_rate = self.get_cache_hit_rate();

        // All checks must pass
        block_time < 3000.0                 // Block time within 150% of target
            && memory < 3000                // Memory within 146% of target
            && hit_rate > 0.80              // Hit rate at least 80%
    }

    /// Get list of active alerts
    pub fn get_alerts(&self) -> Vec<Alert> {
        let mut alerts = Vec::new();

        // Block time alert
        let block_time = self.get_avg_block_time_ms();
        if block_time > 3000.0 {
            alerts.push(Alert {
                level: AlertLevel::Critical,
                metric: "block_time_ms".to_string(),
                value: block_time,
                threshold: 2000.0,
                message: format!(
                    "Block time exceeds threshold: {:.0}ms > 2000ms",
                    block_time
                ),
            });
        } else if block_time > 2500.0 {
            alerts.push(Alert {
                level: AlertLevel::Warning,
                metric: "block_time_ms".to_string(),
                value: block_time,
                threshold: 2000.0,
                message: format!("Block time elevated: {:.0}ms", block_time),
            });
        }

        // TPS alert
        let tps = self.get_avg_tps();
        if tps < 8000.0 {
            alerts.push(Alert {
                level: AlertLevel::Warning,
                metric: "tps".to_string(),
                value: tps,
                threshold: 10000.0,
                message: format!("TPS below target: {:.0} < 10000", tps),
            });
        }

        // Cache hit rate alert
        let hit_rate = self.get_cache_hit_rate();
        if hit_rate < 0.90 {
            alerts.push(Alert {
                level: AlertLevel::Warning,
                metric: "cache_hit_rate".to_string(),
                value: hit_rate,
                threshold: 0.95,
                message: format!("Cache hit rate low: {:.1}% < 95%", hit_rate * 100.0),
            });
        }

        // Memory alert
        let memory = self.get_memory_usage_mb();
        if memory > 3000 {
            alerts.push(Alert {
                level: AlertLevel::Critical,
                metric: "memory_usage_mb".to_string(),
                value: memory as f64,
                threshold: 2048.0,
                message: format!("Memory usage critical: {}MB > 2048MB", memory),
            });
        } else if memory > 2500 {
            alerts.push(Alert {
                level: AlertLevel::Warning,
                metric: "memory_usage_mb".to_string(),
                value: memory as f64,
                threshold: 2048.0,
                message: format!("Memory usage elevated: {}MB", memory),
            });
        }

        alerts
    }

    /// Export metrics in Prometheus format
    pub fn export_prometheus(&self) -> String {
        let mut output = String::new();

        output.push_str(&format!(
            "# HELP meritium_block_time_ms Average block time in milliseconds\n"
        ));
        output.push_str(&format!(
            "# TYPE meritium_block_time_ms gauge\n"
        ));
        output.push_str(&format!(
            "meritium_block_time_ms {}\n",
            self.get_avg_block_time_ms()
        ));

        output.push_str(&format!(
            "# HELP meritium_tps Transactions per second\n"
        ));
        output.push_str(&format!("# TYPE meritium_tps gauge\n"));
        output.push_str(&format!("meritium_tps {}\n", self.get_avg_tps()));

        output.push_str(&format!(
            "# HELP meritium_cache_hit_rate Cache hit rate (0-1)\n"
        ));
        output.push_str(&format!(
            "# TYPE meritium_cache_hit_rate gauge\n"
        ));
        output.push_str(&format!(
            "meritium_cache_hit_rate {}\n",
            self.get_cache_hit_rate()
        ));

        output.push_str(&format!(
            "# HELP meritium_memory_usage_mb Memory usage in MB\n"
        ));
        output.push_str(&format!("# TYPE meritium_memory_usage_mb gauge\n"));
        output.push_str(&format!(
            "meritium_memory_usage_mb {}\n",
            self.get_memory_usage_mb()
        ));

        output.push_str(&format!(
            "# HELP meritium_peer_count Number of connected peers\n"
        ));
        output.push_str(&format!("# TYPE meritium_peer_count gauge\n"));
        output.push_str(&format!("meritium_peer_count {}\n", self.get_peer_count()));

        output.push_str(&format!(
            "# HELP meritium_total_blocks Total blocks produced\n"
        ));
        output.push_str(&format!("# TYPE meritium_total_blocks counter\n"));
        output.push_str(&format!(
            "meritium_total_blocks {}\n",
            *self.total_blocks.read()
        ));

        output.push_str(&format!(
            "# HELP meritium_total_transactions Total transactions processed\n"
        ));
        output.push_str(&format!(
            "# TYPE meritium_total_transactions counter\n"
        ));
        output.push_str(&format!(
            "meritium_total_transactions {}\n",
            *self.total_transactions.read()
        ));

        output
    }

    /// Export metrics as JSON
    pub fn export_json(&self) -> String {
        serde_json::json!({
            "block_time_ms": {
                "avg": self.get_avg_block_time_ms(),
                "min": self.block_time_ms.read().get_min(),
                "max": self.block_time_ms.read().get_max(),
            },
            "tps": {
                "avg": self.get_avg_tps(),
                "min": self.tps.read().get_min(),
                "max": self.tps.read().get_max(),
            },
            "cache_hit_rate": self.get_cache_hit_rate(),
            "memory_usage_mb": self.get_memory_usage_mb(),
            "peer_count": self.get_peer_count(),
            "agent_tx_ratio": self.get_agent_tx_ratio(),
            "total_blocks": *self.total_blocks.read(),
            "total_transactions": *self.total_transactions.read(),
        })
        .to_string()
    }
}

impl Default for NodeMetrics {
    fn default() -> Self {
        Self::new()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_moving_average_creation() {
        let ma = MovingAverage::new(10);
        assert_eq!(ma.get_sample_count(), 0);
        assert_eq!(ma.get_average(), 0.0);
    }

    #[test]
    fn test_moving_average_record() {
        let ma = MovingAverage::new(10);
        ma.record(5.0);
        ma.record(10.0);
        ma.record(15.0);

        assert_eq!(ma.get_sample_count(), 3);
        assert_eq!(ma.get_average(), 10.0);
    }

    #[test]
    fn test_moving_average_min_max() {
        let ma = MovingAverage::new(10);
        ma.record(5.0);
        ma.record(10.0);
        ma.record(15.0);

        assert_eq!(ma.get_min(), 5.0);
        assert_eq!(ma.get_max(), 15.0);
    }

    #[test]
    fn test_moving_average_window_overflow() {
        let ma = MovingAverage::new(3);
        ma.record(1.0);
        ma.record(2.0);
        ma.record(3.0);
        assert_eq!(ma.get_sample_count(), 3);

        ma.record(4.0); // Should drop oldest
        assert_eq!(ma.get_sample_count(), 3);
        assert_eq!(ma.get_min(), 2.0);
    }

    #[test]
    fn test_node_metrics_creation() {
        let metrics = NodeMetrics::new();
        assert_eq!(metrics.get_avg_block_time_ms(), 0.0);
        assert_eq!(metrics.get_avg_tps(), 0.0);
    }

    #[test]
    fn test_record_block() {
        let metrics = NodeMetrics::new();
        let block = BlockMetrics {
            block_number: 1,
            transaction_count: 5000,
            block_time_ms: 500,
            agent_transaction_count: 2500,
            precompile_calls: 100,
            poaw_calculations: 200,
            memory_used_mb: 1000,
            peer_count: 50,
        };

        metrics.record_block(&block);

        assert_eq!(metrics.get_memory_usage_mb(), 1000);
        assert_eq!(metrics.get_peer_count(), 50);
        assert!((metrics.get_avg_tps() - 10000.0).abs() < 1.0);
    }

    #[test]
    fn test_agent_tx_ratio() {
        let metrics = NodeMetrics::new();
        let block = BlockMetrics {
            block_number: 1,
            transaction_count: 1000,
            block_time_ms: 500,
            agent_transaction_count: 600,
            precompile_calls: 0,
            poaw_calculations: 0,
            memory_used_mb: 0,
            peer_count: 0,
        };

        metrics.record_block(&block);
        assert!((metrics.get_agent_tx_ratio() - 0.6).abs() < 0.01);
    }

    #[test]
    fn test_is_healthy() {
        let metrics = NodeMetrics::new();
        let block = BlockMetrics {
            block_number: 1,
            transaction_count: 10000,
            block_time_ms: 1000,
            agent_transaction_count: 5000,
            precompile_calls: 0,
            poaw_calculations: 0,
            memory_used_mb: 1500,
            peer_count: 30,
        };

        metrics.record_block(&block);
        metrics.update_cache_hit_rate(0.96);

        assert!(metrics.is_healthy());
    }

    #[test]
    fn test_unhealthy_block_time() {
        let metrics = NodeMetrics::new();
        for _ in 0..10 {
            let block = BlockMetrics {
                block_number: 1,
                transaction_count: 1000,
                block_time_ms: 5000, // Too high
                agent_transaction_count: 500,
                precompile_calls: 0,
                poaw_calculations: 0,
                memory_used_mb: 1500,
                peer_count: 30,
            };
            metrics.record_block(&block);
        }

        assert!(!metrics.is_healthy());
    }

    #[test]
    fn test_get_alerts() {
        let metrics = NodeMetrics::new();
        let block = BlockMetrics {
            block_number: 1,
            transaction_count: 1000,
            block_time_ms: 3500, // Critical
            agent_transaction_count: 500,
            precompile_calls: 0,
            poaw_calculations: 0,
            memory_used_mb: 3500, // Critical
            peer_count: 30,
        };

        metrics.record_block(&block);
        let alerts = metrics.get_alerts();

        assert!(alerts.len() >= 2);
        assert!(alerts.iter().any(|a| a.level == AlertLevel::Critical));
    }

    #[test]
    fn test_export_prometheus() {
        let metrics = NodeMetrics::new();
        let block = BlockMetrics {
            block_number: 1,
            transaction_count: 5000,
            block_time_ms: 1000,
            agent_transaction_count: 2500,
            precompile_calls: 100,
            poaw_calculations: 200,
            memory_used_mb: 1000,
            peer_count: 50,
        };

        metrics.record_block(&block);
        let prometheus = metrics.export_prometheus();

        assert!(prometheus.contains("meritium_block_time_ms"));
        assert!(prometheus.contains("meritium_tps"));
        assert!(prometheus.contains("meritium_memory_usage_mb"));
    }

    #[test]
    fn test_export_json() {
        let metrics = NodeMetrics::new();
        let block = BlockMetrics {
            block_number: 1,
            transaction_count: 5000,
            block_time_ms: 1000,
            agent_transaction_count: 2500,
            precompile_calls: 100,
            poaw_calculations: 200,
            memory_used_mb: 1000,
            peer_count: 50,
        };

        metrics.record_block(&block);
        let json = metrics.export_json();

        assert!(json.contains("block_time_ms"));
        assert!(json.contains("cache_hit_rate"));
    }
}
