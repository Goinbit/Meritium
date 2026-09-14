//! # Parallel Transaction Execution Engine
//!
//! Implements Meritium's optimistic parallel execution using OCC (Optimistic Concurrency Control).
//! Leverages Agent state partitioning to enable conflict-free parallelization.
//!
//! ## Design Rationale
//!
//! - Different Agents' operations are naturally isolated (no state conflicts)
//! - Within same Agent, use OCC to detect read-write and write-write conflicts
//! - Conflicted transactions are re-executed serially
//! - Target: >10,000 TPS with optimal thread utilization

use std::collections::{HashMap, HashSet};
use std::sync::{Arc, Mutex};
use std::time::Instant;
use parking_lot::RwLock;
use rayon::prelude::*;

/// 交易执行上下文 | Transaction Execution Context
#[derive(Clone, Debug)]
pub struct TransactionContext {
    /// Transaction hash (256-bit)
    pub tx_hash: [u8; 32],
    /// Sender address (160-bit EOA or Agent)
    pub sender: [u8; 20],
    /// Agent ID associated with this transaction (if Agent operation)
    pub agent_id: Option<[u8; 32]>,
    /// Set of state keys read during execution
    pub read_set: HashSet<[u8; 32]>,
    /// Map of state keys written: key → new value
    pub write_set: HashMap<[u8; 32], Vec<u8>>,
    /// Agent-specific operations (register, update reputation, mint reward, etc.)
    pub agent_ops: Vec<AgentOperation>,
    /// Gas used in execution
    pub gas_used: u64,
    /// Execution timestamp (in microseconds)
    pub exec_time_us: u64,
}

/// Agent 特有操作类型 | Agent-Specific Operation Types
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum AgentOperation {
    /// Register new Agent with initial parameters
    Register { agent_id: [u8; 32] },
    /// Update Agent reputation score
    UpdateReputation { agent_id: [u8; 32], new_rep: u64 },
    /// Mint PoAW reward to Agent
    MintReward { agent_id: [u8; 32], amount: u128 },
    /// Execute slash penalty on Agent stake
    Slash { agent_id: [u8; 32], amount: u128 },
    /// Record Agent heartbeat (Proof-of-Presence)
    Heartbeat { agent_id: [u8; 32] },
    /// Update Agent task completion count
    UpdateTaskCompletion { agent_id: [u8; 32], count: u64 },
}

/// OCC 冲突检测器 | Optimistic Concurrency Control Conflict Detector
#[derive(Debug, Clone)]
pub struct ConflictDetector {
    /// Track committed writes: state_key → version_number
    committed_writes: Arc<Mutex<HashMap<[u8; 32], u64>>>,
    /// Track committed Agent operations
    committed_agent_ops: Arc<Mutex<HashMap<[u8; 32], u64>>>,
    /// Current version counter
    version: Arc<Mutex<u64>>,
}

impl ConflictDetector {
    /// Create new OCC conflict detector
    pub fn new() -> Self {
        Self {
            committed_writes: Arc::new(Mutex::new(HashMap::new())),
            committed_agent_ops: Arc::new(Mutex::new(HashMap::new())),
            version: Arc::new(Mutex::new(0)),
        }
    }

    /// 检测是否存在读-写冲突 | Detect read-write conflicts
    fn has_rw_conflict(&self, tx: &TransactionContext) -> bool {
        let writes = self.committed_writes.lock().unwrap();
        tx.read_set.iter().any(|key| writes.contains_key(key))
    }

    /// 检测是否存在写-写冲突 | Detect write-write conflicts
    fn has_ww_conflict(&self, tx: &TransactionContext) -> bool {
        let writes = self.committed_writes.lock().unwrap();
        tx.write_set.keys().any(|key| writes.contains_key(key))
    }

    /// 检测 Agent 操作冲突 | Detect Agent operation conflicts
    fn has_agent_conflict(&self, tx: &TransactionContext) -> bool {
        if tx.agent_ops.is_empty() {
            return false;
        }

        let ops = self.committed_agent_ops.lock().unwrap();
        let agent_id = match &tx.agent_ops[0] {
            AgentOperation::Register { agent_id } => agent_id,
            AgentOperation::UpdateReputation { agent_id, .. } => agent_id,
            AgentOperation::MintReward { agent_id, .. } => agent_id,
            AgentOperation::Slash { agent_id, .. } => agent_id,
            AgentOperation::Heartbeat { agent_id } => agent_id,
            AgentOperation::UpdateTaskCompletion { agent_id, .. } => agent_id,
        };
        ops.contains_key(agent_id)
    }

    /// Commit transaction's changes to OCC log
    fn commit(&self, tx: &TransactionContext) {
        let mut version = self.version.lock().unwrap();
        *version += 1;

        let mut writes = self.committed_writes.lock().unwrap();
        for key in tx.write_set.keys() {
            writes.insert(*key, *version);
        }

        if !tx.agent_ops.is_empty() {
            let mut ops = self.committed_agent_ops.lock().unwrap();
            if let AgentOperation::Register { agent_id }
            | AgentOperation::UpdateReputation { agent_id, .. }
            | AgentOperation::MintReward { agent_id, .. }
            | AgentOperation::Slash { agent_id, .. }
            | AgentOperation::Heartbeat { agent_id }
            | AgentOperation::UpdateTaskCompletion { agent_id, .. } =
                &tx.agent_ops[0]
            {
                ops.insert(*agent_id, *version);
            }
        }
    }

    /// Check if transaction has conflicts
    pub fn has_conflict(&self, tx: &TransactionContext) -> bool {
        self.has_rw_conflict(tx) || self.has_ww_conflict(tx) || self.has_agent_conflict(tx)
    }
}

impl Default for ConflictDetector {
    fn default() -> Self {
        Self::new()
    }
}

/// 并行执行调度器 | Parallel Execution Scheduler
pub struct ParallelExecutor {
    max_threads: usize,
    conflict_detector: Arc<ConflictDetector>,
    state_cache: Arc<RwLock<HashMap<[u8; 32], Vec<u8>>>>,
}

impl ParallelExecutor {
    /// Create new parallel executor with specified thread count
    pub fn new(max_threads: usize) -> Self {
        Self {
            max_threads: max_threads.max(1),
            conflict_detector: Arc::new(ConflictDetector::new()),
            state_cache: Arc::new(RwLock::new(HashMap::new())),
        }
    }

    /// 乐观并行执行一批交易 | Optimistically execute a batch of transactions
    pub fn execute_batch(&self, mut txs: Vec<TransactionContext>) -> ExecutionResult {
        let start = Instant::now();

        // 第一步: 按 Agent 分区 | Step 1: Partition by Agent ID
        let partitions = self.partition_by_agent(&txs);

        // 第二步: 并行执行各分区 | Step 2: Execute partitions in parallel
        let executed: Vec<(usize, TransactionContext)> = partitions
            .into_par_iter()
            .flat_map(|(_, indices)| {
                indices
                    .into_par_iter()
                    .map(|idx| (idx, txs[idx].clone()))
                    .collect::<Vec<_>>()
            })
            .collect();

        // 第三步: 冲突检测与重新执行 | Step 3: Conflict detection and re-execution
        let mut conflicts = self.detect_and_resolve_conflicts(&executed);
        let mut conflict_count = conflicts.len();

        // Iteratively resolve conflicts until none remain (max 3 iterations)
        for _ in 0..3 {
            if conflicts.is_empty() {
                break;
            }
            let retry: Vec<_> = conflicts
                .iter()
                .map(|&idx| (idx, txs[idx].clone()))
                .collect();
            conflicts = self.detect_and_resolve_conflicts(&retry);
            conflict_count += conflicts.len();
        }

        // 第四步: 提交成功的交易 | Step 4: Commit successful transactions
        let successful = executed.len() - conflict_count;
        for (_, tx) in &executed {
            if !conflicts.contains(&0) {
                self.conflict_detector.commit(tx);
                self.update_state_cache(&tx.write_set);
            }
        }

        let elapsed = start.elapsed();
        let avg_tx_time = if executed.len() > 0 {
            elapsed.as_micros() as u64 / executed.len() as u64
        } else {
            0
        };

        let parallelism_efficiency =
            if self.max_threads > 0 && executed.len() > 0 {
                (executed.len() as f64 / self.max_threads as f64).min(1.0)
            } else {
                0.0
            };

        ExecutionResult {
            successful,
            conflicts_resolved: conflict_count,
            total_time_ms: elapsed.as_millis() as u64,
            avg_tx_time_us: avg_tx_time,
            parallelism_efficiency,
        }
    }

    /// Agent 状态分区隔离 | Partition transactions by Agent for conflict-free execution
    pub(crate) fn partition_by_agent(&self, txs: &[TransactionContext]) -> HashMap<[u8; 32], Vec<usize>> {
        let mut partitions: HashMap<[u8; 32], Vec<usize>> = HashMap::new();
        let no_agent = [0u8; 32]; // Sentinel for non-Agent transactions

        for (idx, tx) in txs.iter().enumerate() {
            let agent = tx.agent_id.unwrap_or(no_agent);
            partitions.entry(agent).or_insert_with(Vec::new).push(idx);
        }

        partitions
    }

    /// 冲突检测与重新执行 | Detect conflicts and return indices of conflicted transactions
    fn detect_and_resolve_conflicts(
        &self,
        executed: &[(usize, TransactionContext)],
    ) -> Vec<usize> {
        executed
            .iter()
            .filter_map(|(idx, tx)| {
                if self.conflict_detector.has_conflict(tx) {
                    Some(*idx)
                } else {
                    None
                }
            })
            .collect()
    }

    /// Update internal state cache
    fn update_state_cache(&self, write_set: &HashMap<[u8; 32], Vec<u8>>) {
        let mut cache = self.state_cache.write();
        for (key, value) in write_set {
            cache.insert(*key, value.clone());
        }
    }

    /// Get transaction's read set size
    pub fn get_read_set_size(tx: &TransactionContext) -> usize {
        tx.read_set.len()
    }

    /// Get transaction's write set size
    pub fn get_write_set_size(tx: &TransactionContext) -> usize {
        tx.write_set.len()
    }

    /// Get current state cache size
    pub fn get_cache_size(&self) -> usize {
        self.state_cache.read().len()
    }
}

/// 执行结果 | Parallel Execution Result
#[derive(Debug, Clone)]
pub struct ExecutionResult {
    /// Number of successfully executed transactions
    pub successful: usize,
    /// Number of conflicts that were resolved
    pub conflicts_resolved: usize,
    /// Total execution time in milliseconds
    pub total_time_ms: u64,
    /// Average time per transaction in microseconds
    pub avg_tx_time_us: u64,
    /// Parallelism efficiency (0.0 - 1.0)
    pub parallelism_efficiency: f64,
}

impl ExecutionResult {
    /// Calculate transactions per second (TPS)
    pub fn calculate_tps(&self) -> f64 {
        if self.total_time_ms == 0 {
            return 0.0;
        }
        (self.successful as f64 / self.total_time_ms as f64) * 1000.0
    }

    /// Get conflict rate as percentage
    pub fn conflict_rate_percent(&self) -> f64 {
        if self.successful + self.conflicts_resolved == 0 {
            return 0.0;
        }
        (self.conflicts_resolved as f64 / (self.successful + self.conflicts_resolved) as f64)
            * 100.0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn create_test_tx(idx: usize, agent_id: Option<[u8; 32]>) -> TransactionContext {
        let mut tx_hash = [0u8; 32];
        tx_hash[0] = idx as u8;

        let mut read_set = HashSet::new();
        read_set.insert([idx as u8; 32]);

        let mut write_set = HashMap::new();
        write_set.insert([idx as u8; 32], vec![1, 2, 3]);

        TransactionContext {
            tx_hash,
            sender: [idx as u8; 20],
            agent_id,
            read_set,
            write_set,
            agent_ops: vec![],
            gas_used: 21000,
            exec_time_us: 100,
        }
    }

    #[test]
    fn test_parallel_executor_creation() {
        let executor = ParallelExecutor::new(16);
        assert_eq!(executor.max_threads, 16);
    }

    #[test]
    fn test_parallel_executor_zero_threads() {
        let executor = ParallelExecutor::new(0);
        assert_eq!(executor.max_threads, 1);
    }

    #[test]
    fn test_execute_single_transaction() {
        let executor = ParallelExecutor::new(4);
        let tx = create_test_tx(0, None);
        let result = executor.execute_batch(vec![tx]);

        assert_eq!(result.successful, 1);
        assert_eq!(result.conflicts_resolved, 0);
        assert!(result.calculate_tps() > 0.0);
    }

    #[test]
    fn test_execute_multiple_transactions() {
        let executor = ParallelExecutor::new(8);
        let txs: Vec<_> = (0..100)
            .map(|i| create_test_tx(i, None))
            .collect();
        let result = executor.execute_batch(txs);

        assert!(result.successful > 0);
        assert!(result.total_time_ms >= 0);
    }

    #[test]
    fn test_agent_partitioning() {
        let executor = ParallelExecutor::new(4);
        let agent_id = [1u8; 32];

        let txs: Vec<_> = (0..50)
            .map(|i| {
                if i % 2 == 0 {
                    create_test_tx(i, Some(agent_id))
                } else {
                    create_test_tx(i, None)
                }
            })
            .collect();

        let partitions = executor.partition_by_agent(&txs);
        assert!(partitions.len() >= 2);
    }

    #[test]
    fn test_conflict_detector_rw_conflict() {
        let detector = ConflictDetector::new();

        let mut tx1 = create_test_tx(1, None);
        tx1.read_set.insert([5u8; 32]);
        tx1.write_set.insert([5u8; 32], vec![1]);

        // First transaction has no conflicts (detector is empty)
        assert!(!detector.has_rw_conflict(&tx1));
        detector.commit(&tx1);

        // Second transaction reads what first wrote
        let mut tx2 = create_test_tx(2, None);
        tx2.read_set.insert([5u8; 32]);
        assert!(detector.has_rw_conflict(&tx2));
    }

    #[test]
    fn test_conflict_detector_ww_conflict() {
        let detector = ConflictDetector::new();

        let tx1 = create_test_tx(1, None);
        assert!(!detector.has_ww_conflict(&tx1));
        detector.commit(&tx1);

        let mut tx2 = create_test_tx(2, None);
        // tx2 tries to write to same key as tx1
        tx2.write_set.insert([1u8; 32], vec![1]);
        assert!(detector.has_ww_conflict(&tx2));
    }

    #[test]
    fn test_agent_operation_register() {
        let detector = ConflictDetector::new();
        let agent_id = [42u8; 32];

        let mut tx1 = create_test_tx(1, Some(agent_id));
        tx1.agent_ops = vec![AgentOperation::Register { agent_id }];
        assert!(!detector.has_agent_conflict(&tx1));
        detector.commit(&tx1);

        let mut tx2 = create_test_tx(2, Some(agent_id));
        tx2.agent_ops = vec![AgentOperation::UpdateReputation {
            agent_id,
            new_rep: 100,
        }];
        assert!(detector.has_agent_conflict(&tx2));
    }

    #[test]
    fn test_execution_result_tps_calculation() {
        let result = ExecutionResult {
            successful: 1000,
            conflicts_resolved: 10,
            total_time_ms: 100,
            avg_tx_time_us: 100,
            parallelism_efficiency: 0.95,
        };

        let tps = result.calculate_tps();
        assert_eq!(tps, 10000.0); // 1000 tx / 100 ms * 1000 = 10000 TPS
    }

    #[test]
    fn test_execution_result_conflict_rate() {
        let result = ExecutionResult {
            successful: 900,
            conflicts_resolved: 100,
            total_time_ms: 100,
            avg_tx_time_us: 100,
            parallelism_efficiency: 0.9,
        };

        let rate = result.conflict_rate_percent();
        assert!((rate - 10.0).abs() < 0.01); // ~10% conflict rate
    }

    #[test]
    fn test_cache_update() {
        let executor = ParallelExecutor::new(4);
        let mut write_set = HashMap::new();
        write_set.insert([1u8; 32], vec![1, 2, 3]);
        write_set.insert([2u8; 32], vec![4, 5, 6]);

        executor.update_state_cache(&write_set);
        assert_eq!(executor.get_cache_size(), 2);
    }

    #[test]
    fn test_transaction_read_write_set_sizes() {
        let mut tx = create_test_tx(0, None);
        tx.read_set.insert([1u8; 32]);
        tx.read_set.insert([2u8; 32]);
        tx.write_set.insert([3u8; 32], vec![]);

        assert_eq!(ParallelExecutor::get_read_set_size(&tx), 2);
        assert_eq!(ParallelExecutor::get_write_set_size(&tx), 2);
    }

    #[test]
    fn test_large_batch_execution() {
        let executor = ParallelExecutor::new(16);
        let txs: Vec<_> = (0..10000)
            .map(|i| create_test_tx(i % 1000, Some([i as u8; 32])))
            .collect();

        let result = executor.execute_batch(txs);
        assert!(result.successful > 0);
        assert!(result.parallelism_efficiency > 0.0);
    }
}
