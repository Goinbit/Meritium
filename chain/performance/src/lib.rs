//! # Meritium Performance Optimization Module
//!
//! This module provides comprehensive performance optimization, parallel execution,
//! and node stability features for the Meritium blockchain.
//!
//! ## Architecture
//!
//! The module consists of five core components:
//!
//! 1. **Parallel Execution** (`parallel.rs`) - OCC-based transaction parallelization
//! 2. **Caching** (`cache.rs`) - Multi-tier Agent state caching (L1/L2/L3)
//! 3. **Metrics** (`metrics.rs`) - Performance monitoring and alerting
//! 4. **Stability** (`stability.rs`) - Node health management and graceful degradation
//! 5. **Benchmarking** (`benchmark.rs`) - Comprehensive performance testing
//!
//! ## Performance Targets
//!
//! - **TPS**: >10,000 (Transactions Per Second)
//! - **Block Time**: <2,000ms
//! - **Cache Hit Rate**: >95%
//! - **PoAW Calculation**: <100µs per Agent
//! - **Memory Usage**: <2,048MB
//!
//! ## Usage Example
//!
//! ```ignore
//! use meritium_performance::{ParallelExecutor, AgentStateCache, NodeMetrics};
//!
//! let executor = ParallelExecutor::new(16); // 16 threads
//! let cache = AgentStateCache::new(1000);   // 1000 hot entries
//! let mut metrics = NodeMetrics::default();
//! ```

pub mod parallel;
pub mod cache;
pub mod metrics;
pub mod stability;
pub mod benchmark;

// Re-export main types
pub use parallel::{ParallelExecutor, TransactionContext, AgentOperation, ExecutionResult};
pub use cache::{AgentStateCache, CacheStats, CacheResult};
pub use metrics::{NodeMetrics, MovingAverage, Alert, AlertLevel};
pub use stability::{StabilityManager, MemoryAction, TimeoutAction, Checkpoint};
pub use benchmark::{Benchmark, BenchmarkReport};

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_module_exports() {
        // Verify all major types are accessible
        let _: &str = std::any::type_name::<ParallelExecutor>();
        let _: &str = std::any::type_name::<AgentStateCache>();
        let _: &str = std::any::type_name::<NodeMetrics>();
    }
}
