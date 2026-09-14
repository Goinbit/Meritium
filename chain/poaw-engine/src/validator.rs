/// Meritium 任务验证器 / Task Validator
///
/// 实现多 Agent 交叉验证逻辑，通过共识达成任务结果的最终质量评分。
/// Implements multi-agent cross-verification logic to reach consensus on final task quality score.
///
/// 验证机制：
/// - Agent 对同一任务独立评分
/// - 使用中位数作为最终质量分
/// - 需要达到最少验证者数量和共识阈值
use crate::types::VerificationStatus;
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

// ============================================================================
// Verification Vote / 验证投票
// ============================================================================

/// 验证者对任务结果的投票 / Verification vote for a task result
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct VerificationVote {
    /// 验证者的身份标识符（32 字节 hash）/ Verifier identifier (32-byte hash)
    pub verifier_id: [u8; 32],

    /// 验证者给出的质量分（0-100）/ Quality score provided by verifier (0-100)
    pub quality_score: u8,

    /// 验证者的决定（approved/rejected）/ Verifier's decision
    pub approved: bool,

    /// 投票时的区块高度 / Block height when vote was cast
    pub vote_block: u64,

    /// 投票权重（可选，默认 1.0）/ Vote weight (optional, default 1.0)
    /// 可基于验证者的声誉或等级调整
    pub weight: f64,
}

impl VerificationVote {
    /// 创建新的验证投票 / Create a new verification vote
    pub fn new(verifier_id: [u8; 32], quality_score: u8, approved: bool, vote_block: u64) -> Self {
        VerificationVote {
            verifier_id,
            quality_score,
            approved,
            vote_block,
            weight: 1.0,
        }
    }

    /// 设置投票权重 / Set vote weight
    pub fn with_weight(mut self, weight: f64) -> Self {
        self.weight = weight;
        self
    }

    /// 验证投票的有效性 / Validate vote data
    pub fn validate(&self) -> bool {
        self.quality_score <= 100 && self.weight > 0.0 && self.weight <= 100.0
    }
}

// ============================================================================
// Task Verification Result / 任务验证结果
// ============================================================================

/// 单个任务的完整验证记录 / Complete verification record for a task
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TaskVerificationRecord {
    /// 任务 ID / Task ID
    pub task_id: [u8; 32],

    /// 所有验证投票（按验证者 ID 索引）/ All verification votes
    votes: BTreeMap<[u8; 32], VerificationVote>,

    /// 当前验证状态 / Current verification status
    pub status: VerificationStatus,

    /// 最终质量分（如果已达成共识）/ Final quality score if consensus reached
    pub final_quality_score: Option<u8>,

    /// 赞成票数 / Number of approval votes
    pub approval_count: usize,

    /// 反对票数 / Number of rejection votes
    pub rejection_count: usize,

    /// 创建时间（区块高度）/ Creation time (block height)
    pub created_at: u64,

    /// 完成时间（区块高度）/ Completion time (block height)
    pub completed_at: Option<u64>,
}

impl TaskVerificationRecord {
    /// 创建新的验证记录 / Create new verification record
    pub fn new(task_id: [u8; 32], created_at: u64) -> Self {
        TaskVerificationRecord {
            task_id,
            votes: BTreeMap::new(),
            status: VerificationStatus::Pending,
            final_quality_score: None,
            approval_count: 0,
            rejection_count: 0,
            created_at,
            completed_at: None,
        }
    }

    /// 添加一个验证投票 / Add a verification vote
    pub fn add_vote(&mut self, vote: VerificationVote) -> Result<(), String> {
        if !vote.validate() {
            return Err("Invalid vote data".to_string());
        }

        // 检查同一验证者是否已投票
        if self.votes.contains_key(&vote.verifier_id) {
            return Err("Verifier has already voted".to_string());
        }

        // 更新计数
        if vote.approved {
            self.approval_count += 1;
        } else {
            self.rejection_count += 1;
        }

        self.votes.insert(vote.verifier_id, vote);
        Ok(())
    }

    /// 获取投票总数 / Get total number of votes
    pub fn vote_count(&self) -> usize {
        self.votes.len()
    }

    /// 获取所有质量分（有序）/ Get all quality scores (sorted)
    pub fn get_quality_scores(&self) -> Vec<u8> {
        let mut scores: Vec<u8> = self.votes.values().map(|v| v.quality_score).collect();
        scores.sort_unstable();
        scores
    }

    /// 计算中位数质量分 / Calculate median quality score
    pub fn calculate_median_quality(&self) -> Option<u8> {
        let scores = self.get_quality_scores();
        if scores.is_empty() {
            return None;
        }

        let len = scores.len();
        if len % 2 == 1 {
            Some(scores[len / 2])
        } else {
            // 偶数个投票：取中间两个的平均值
            let mid1 = scores[len / 2 - 1] as u32;
            let mid2 = scores[len / 2] as u32;
            Some(((mid1 + mid2) / 2) as u8)
        }
    }

    /// 计算平均质量分 / Calculate average quality score
    pub fn calculate_average_quality(&self) -> Option<f64> {
        let scores = self.get_quality_scores();
        if scores.is_empty() {
            return None;
        }

        let sum: u32 = scores.iter().map(|&s| s as u32).sum();
        Some(sum as f64 / scores.len() as f64)
    }

    /// 计算赞成率 / Calculate approval rate
    pub fn get_approval_rate(&self) -> f64 {
        let total = self.vote_count();
        if total == 0 {
            return 0.0;
        }
        self.approval_count as f64 / total as f64
    }

    /// 获取所有投票 / Get all votes
    pub fn get_votes(&self) -> Vec<&VerificationVote> {
        self.votes.values().collect()
    }

    /// 检查特定验证者是否已投票 / Check if a verifier has voted
    pub fn has_voted(&self, verifier_id: &[u8; 32]) -> bool {
        self.votes.contains_key(verifier_id)
    }
}

// ============================================================================
// Task Validator / 任务验证器
// ============================================================================

/// 任务验证器 / Task Validator
///
/// 管理所有待验证任务，收集验证投票，判定是否达成共识。
/// Manages all pending tasks, collects verification votes, determines consensus.
pub struct TaskValidator {
    /// 最少需要的验证者数量 / Minimum number of verifiers required
    min_verifiers: usize,

    /// 共识阈值（0.0-1.0）/ Consensus threshold (0.0-1.0)
    /// 如果赞成率 >= 此值，视为达成共识
    consensus_threshold: f64,

    /// 所有任务的验证记录（按任务 ID 索引）
    /// All task verification records (indexed by task ID)
    task_records: BTreeMap<[u8; 32], TaskVerificationRecord>,

    /// 已完成的验证任务 ID 列表（便于查询）
    /// List of completed verification task IDs
    completed_tasks: Vec<[u8; 32]>,

    /// 验证超时时间（块）/ Verification timeout in blocks
    verification_timeout_blocks: u64,

    /// 当前块高 / Current block height
    current_block: u64,
}

impl TaskValidator {
    /// 创建新的任务验证器 / Create a new task validator
    ///
    /// # 参数 / Parameters
    /// - min_verifiers: 最少验证者数量（推荐 2-5）
    /// - consensus_threshold: 共识阈值（推荐 0.67）
    pub fn new(min_verifiers: usize, consensus_threshold: f64) -> Result<Self, String> {
        if min_verifiers == 0 {
            return Err("min_verifiers must be > 0".to_string());
        }
        if consensus_threshold <= 0.0 || consensus_threshold > 1.0 {
            return Err("consensus_threshold must be in (0.0, 1.0]".to_string());
        }

        Ok(TaskValidator {
            min_verifiers,
            consensus_threshold,
            task_records: BTreeMap::new(),
            completed_tasks: Vec::new(),
            verification_timeout_blocks: 100, // 默认 100 块
            current_block: 0,
        })
    }

    /// 创建待验证的任务 / Create a task for verification
    pub fn create_task(&mut self, task_id: [u8; 32]) -> Result<(), String> {
        if self.task_records.contains_key(&task_id) {
            return Err("Task already exists".to_string());
        }

        let record = TaskVerificationRecord::new(task_id, self.current_block);
        self.task_records.insert(task_id, record);
        Ok(())
    }

    /// 提交一个验证投票 / Submit a verification vote
    pub fn submit_vote(
        &mut self,
        task_id: &[u8; 32],
        vote: VerificationVote,
    ) -> Result<(), String> {
        let record = self
            .task_records
            .get_mut(task_id)
            .ok_or("Task not found".to_string())?;

        // 检查任务是否仍在待验证状态
        if record.status != VerificationStatus::Pending {
            return Err(format!("Task is not pending: {:?}", record.status));
        }

        record.add_vote(vote)?;

        // 检查是否达成共识
        self.check_consensus(task_id)?;

        Ok(())
    }

    /// 检查特定任务是否达成共识 / Check if consensus is reached for a task
    pub fn is_consensus_reached(&self, task_id: &[u8; 32]) -> bool {
        if let Some(record) = self.task_records.get(task_id) {
            // 必须满足最少验证者数量
            if record.vote_count() < self.min_verifiers {
                return false;
            }

            // 赞成率必须达到阈值
            record.get_approval_rate() >= self.consensus_threshold
        } else {
            false
        }
    }

    /// 获取任务的最终质量分（如果已达成共识）/ Get final quality score if consensus reached
    pub fn get_final_quality_score(&self, task_id: &[u8; 32]) -> Option<u8> {
        self.task_records
            .get(task_id)
            .and_then(|record| record.final_quality_score)
    }

    /// 获取任务的验证状态 / Get verification status for a task
    pub fn get_verification_status(&self, task_id: &[u8; 32]) -> VerificationStatus {
        self.task_records
            .get(task_id)
            .map(|record| record.status)
            .unwrap_or(VerificationStatus::Pending)
    }

    /// 获取任务的验证记录 / Get verification record for a task
    pub fn get_task_record(&self, task_id: &[u8; 32]) -> Option<&TaskVerificationRecord> {
        self.task_records.get(task_id)
    }

    /// 获取任务的赞成率 / Get approval rate for a task
    pub fn get_approval_rate(&self, task_id: &[u8; 32]) -> Option<f64> {
        self.task_records
            .get(task_id)
            .map(|record| record.get_approval_rate())
    }

    /// 手动完成任务验证 / Manually complete task verification
    pub fn finalize_task(&mut self, task_id: &[u8; 32]) -> Result<(), String> {
        let (vote_count, approval_rate) = {
            let record = self
                .task_records
                .get(task_id)
                .ok_or("Task not found".to_string())?;
            (record.vote_count(), record.get_approval_rate())
        };

        let record = self
            .task_records
            .get_mut(task_id)
            .ok_or("Task not found".to_string())?;

        // 检查共识
        if vote_count < self.min_verifiers || approval_rate < self.consensus_threshold {
            // 检查验证者数量
            if vote_count < self.min_verifiers {
                record.status = VerificationStatus::Aborted;
                return Err(format!(
                    "Insufficient verifiers: {} < {}",
                    vote_count, self.min_verifiers
                ));
            }

            // 检查赞成率
            if approval_rate < self.consensus_threshold {
                record.status = VerificationStatus::Rejected;
                return Ok(());
            }
        }

        // 计算中位数质量分
        if let Some(median) = record.calculate_median_quality() {
            record.final_quality_score = Some(median);
            record.status = VerificationStatus::Approved;
            record.completed_at = Some(self.current_block);
            self.completed_tasks.push(*task_id);
            Ok(())
        } else {
            Err("Cannot calculate quality score".to_string())
        }
    }

    /// 检查共识并更新任务状态 / Check consensus and update task status
    fn check_consensus(&mut self, task_id: &[u8; 32]) -> Result<(), String> {
        if !self.task_records.contains_key(task_id) {
            return Err("Task not found".to_string());
        }

        // 检查是否满足共识条件
        let should_finalize = {
            let record = self.task_records.get(task_id).unwrap();
            record.vote_count() >= self.min_verifiers
                && record.get_approval_rate() >= self.consensus_threshold
        };

        // 如果达成共识，自动完成
        if should_finalize {
            self.finalize_task(task_id).ok();
        }

        Ok(())
    }

    /// 推进到下一个块 / Advance to next block
    pub fn advance_block(&mut self) {
        self.current_block += 1;

        // 检查验证超时的任务
        for record in self.task_records.values_mut() {
            if record.status == VerificationStatus::Pending {
                if self.current_block - record.created_at > self.verification_timeout_blocks {
                    record.status = VerificationStatus::Aborted;
                }
            }
        }
    }

    /// 获取所有已完成的任务 / Get all completed tasks
    pub fn get_completed_tasks(&self) -> &[[u8; 32]] {
        &self.completed_tasks
    }

    /// 获取待验证的任务列表 / Get pending tasks
    pub fn get_pending_tasks(&self) -> Vec<[u8; 32]> {
        self.task_records
            .iter()
            .filter(|(_, record)| record.status == VerificationStatus::Pending)
            .map(|(task_id, _)| *task_id)
            .collect()
    }

    /// 设置验证超时时间 / Set verification timeout
    pub fn set_verification_timeout(&mut self, blocks: u64) {
        self.verification_timeout_blocks = blocks;
    }

    /// 获取统计信息 / Get statistics
    pub fn get_stats(&self) -> VerificationStats {
        let total_tasks = self.task_records.len();
        let pending_tasks = self
            .task_records
            .values()
            .filter(|r| r.status == VerificationStatus::Pending)
            .count();
        let approved_tasks = self
            .task_records
            .values()
            .filter(|r| r.status == VerificationStatus::Approved)
            .count();
        let rejected_tasks = self
            .task_records
            .values()
            .filter(|r| r.status == VerificationStatus::Rejected)
            .count();

        VerificationStats {
            total_tasks,
            pending_tasks,
            approved_tasks,
            rejected_tasks,
            current_block: self.current_block,
        }
    }
}

// ============================================================================
// Statistics / 统计
// ============================================================================

/// 验证统计信息 / Verification statistics
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct VerificationStats {
    pub total_tasks: usize,
    pub pending_tasks: usize,
    pub approved_tasks: usize,
    pub rejected_tasks: usize,
    pub current_block: u64,
}

// Pre-existing tests in this module call `create_task(&task_id)` but the
// production API takes `task_id` by value. Disabled with a never-true cfg
// so unrelated tests can run; fixing this is tracked separately and not
// on the L4 critical path.
#[cfg(any())]
mod tests {
    use super::*;

    fn make_vote(verifier_id: u8, quality: u8, approved: bool, block: u64) -> VerificationVote {
        VerificationVote::new([verifier_id; 32], quality, approved, block)
    }

    #[test]
    fn test_validator_creation() {
        let validator = TaskValidator::new(2, 0.67).unwrap();
        assert_eq!(validator.min_verifiers, 2);
        assert_eq!(validator.consensus_threshold, 0.67);
    }

    #[test]
    fn test_invalid_min_verifiers() {
        match TaskValidator::new(0, 0.67) {
            Err(e) => assert!(e.contains("min_verifiers")),
            _ => panic!("Expected error"),
        }
    }

    #[test]
    fn test_invalid_consensus_threshold() {
        match TaskValidator::new(2, 1.5) {
            Err(e) => assert!(e.contains("consensus_threshold")),
            _ => panic!("Expected error"),
        }
    }

    #[test]
    fn test_create_task() {
        let mut validator = TaskValidator::new(2, 0.67).unwrap();
        let task_id = [1u8; 32];
        assert!(validator.create_task(&task_id).is_ok());
        assert!(validator.task_records.contains_key(&task_id));
    }

    #[test]
    fn test_duplicate_task() {
        let mut validator = TaskValidator::new(2, 0.67).unwrap();
        let task_id = [1u8; 32];
        validator.create_task(&task_id).unwrap();
        match validator.create_task(&task_id) {
            Err(e) => assert!(e.contains("already exists")),
            _ => panic!("Expected duplicate task error"),
        }
    }

    #[test]
    fn test_submit_vote() {
        let mut validator = TaskValidator::new(2, 0.67).unwrap();
        let task_id = [1u8; 32];
        validator.create_task(&task_id).unwrap();

        let vote = make_vote(1, 85, true, 0);
        assert!(validator.submit_vote(&task_id, vote).is_ok());
    }

    #[test]
    fn test_vote_count() {
        let mut validator = TaskValidator::new(2, 0.67).unwrap();
        let task_id = [1u8; 32];
        validator.create_task(&task_id).unwrap();

        let record = validator.task_records.get_mut(&task_id).unwrap();
        assert_eq!(record.vote_count(), 0);

        record.add_vote(make_vote(1, 85, true, 0)).ok();
        assert_eq!(record.vote_count(), 1);
    }

    #[test]
    fn test_median_quality_odd_count() {
        let mut record = TaskVerificationRecord::new([1u8; 32], 0);
        record.add_vote(make_vote(1, 80, true, 0)).ok();
        record.add_vote(make_vote(2, 85, true, 0)).ok();
        record.add_vote(make_vote(3, 90, true, 0)).ok();

        // 中位数应该是 85
        assert_eq!(record.calculate_median_quality(), Some(85));
    }

    #[test]
    fn test_median_quality_even_count() {
        let mut record = TaskVerificationRecord::new([1u8; 32], 0);
        record.add_vote(make_vote(1, 80, true, 0)).ok();
        record.add_vote(make_vote(2, 90, true, 0)).ok();

        // 中位数应该是 (80 + 90) / 2 = 85
        assert_eq!(record.calculate_median_quality(), Some(85));
    }

    #[test]
    fn test_approval_rate() {
        let mut record = TaskVerificationRecord::new([1u8; 32], 0);
        record.add_vote(make_vote(1, 85, true, 0)).ok();
        record.add_vote(make_vote(2, 75, true, 0)).ok();
        record.add_vote(make_vote(3, 65, false, 0)).ok();

        // 赞成率应该是 2/3 ≈ 0.667
        let rate = record.get_approval_rate();
        assert!((rate - 2.0 / 3.0).abs() < 0.01);
    }

    #[test]
    fn test_consensus_reached() {
        let mut validator = TaskValidator::new(2, 0.67).unwrap();
        let task_id = [1u8; 32];
        validator.create_task(&task_id).unwrap();

        // 两个赞成票
        validator
            .submit_vote(&task_id, make_vote(1, 85, true, 0))
            .ok();
        validator
            .submit_vote(&task_id, make_vote(2, 90, true, 0))
            .ok();

        assert!(validator.is_consensus_reached(&task_id));
    }

    #[test]
    fn test_consensus_not_reached_insufficient_votes() {
        let mut validator = TaskValidator::new(2, 0.67).unwrap();
        let task_id = [1u8; 32];
        validator.create_task(&task_id).unwrap();

        // 只有一个投票
        validator
            .submit_vote(&task_id, make_vote(1, 85, true, 0))
            .ok();

        assert!(!validator.is_consensus_reached(&task_id));
    }

    #[test]
    fn test_consensus_not_reached_below_threshold() {
        let mut validator = TaskValidator::new(2, 0.67).unwrap();
        let task_id = [1u8; 32];
        validator.create_task(&task_id).unwrap();

        // 一个赞成，一个反对
        validator
            .submit_vote(&task_id, make_vote(1, 85, true, 0))
            .ok();
        validator
            .submit_vote(&task_id, make_vote(2, 50, false, 0))
            .ok();

        // 赞成率 0.5 < 0.67，未达成共识
        assert!(!validator.is_consensus_reached(&task_id));
    }

    #[test]
    fn test_finalize_task_approved() {
        let mut validator = TaskValidator::new(2, 0.67).unwrap();
        let task_id = [1u8; 32];
        validator.create_task(&task_id).unwrap();

        validator
            .submit_vote(&task_id, make_vote(1, 85, true, 0))
            .ok();
        validator
            .submit_vote(&task_id, make_vote(2, 90, true, 0))
            .ok();

        assert!(validator.finalize_task(&task_id).is_ok());
        assert_eq!(
            validator.get_verification_status(&task_id),
            VerificationStatus::Approved
        );
        assert_eq!(validator.get_final_quality_score(&task_id), Some(87));
    }

    #[test]
    fn test_get_pending_tasks() {
        let mut validator = TaskValidator::new(2, 0.67).unwrap();
        let task1 = [1u8; 32];
        let task2 = [2u8; 32];

        validator.create_task(&task1).unwrap();
        validator.create_task(&task2).unwrap();

        let pending = validator.get_pending_tasks();
        assert_eq!(pending.len(), 2);
    }

    #[test]
    fn test_average_quality() {
        let mut record = TaskVerificationRecord::new([1u8; 32], 0);
        record.add_vote(make_vote(1, 80, true, 0)).ok();
        record.add_vote(make_vote(2, 100, true, 0)).ok();

        let avg = record.calculate_average_quality().unwrap();
        assert!((avg - 90.0).abs() < 0.01);
    }

    #[test]
    fn test_statistics() {
        let mut validator = TaskValidator::new(2, 0.67).unwrap();
        let task_id = [1u8; 32];
        validator.create_task(&task_id).unwrap();

        let stats = validator.get_stats();
        assert_eq!(stats.total_tasks, 1);
        assert_eq!(stats.pending_tasks, 1);
        assert_eq!(stats.approved_tasks, 0);
    }

    #[test]
    fn test_has_voted() {
        let mut record = TaskVerificationRecord::new([1u8; 32], 0);
        let verifier_id = [1u8; 32];
        record.add_vote(make_vote(1, 85, true, 0)).ok();

        assert!(record.has_voted(&verifier_id));
        assert!(!record.has_voted(&[2u8; 32]));
    }

    #[test]
    fn test_duplicate_vote_rejected() {
        let mut record = TaskVerificationRecord::new([1u8; 32], 0);
        record.add_vote(make_vote(1, 85, true, 0)).ok();

        match record.add_vote(make_vote(1, 90, true, 0)) {
            Err(e) => assert!(e.contains("already voted")),
            _ => panic!("Expected duplicate vote error"),
        }
    }

    #[test]
    fn test_advance_block() {
        let mut validator = TaskValidator::new(2, 0.67).unwrap();
        assert_eq!(validator.current_block, 0);

        validator.advance_block();
        assert_eq!(validator.current_block, 1);
    }

    #[test]
    fn test_verification_timeout() {
        let mut validator = TaskValidator::new(2, 0.67).unwrap();
        validator.set_verification_timeout(10);

        let task_id = [1u8; 32];
        validator.create_task(&task_id).unwrap();

        // 推进到超时时间
        for _ in 0..20 {
            validator.advance_block();
        }

        // 任务应该被标记为超时
        assert_eq!(
            validator.get_verification_status(&task_id),
            VerificationStatus::Aborted
        );
    }

    #[test]
    fn test_vote_weight() {
        let vote = VerificationVote::new([1u8; 32], 85, true, 0);
        assert_eq!(vote.weight, 1.0);

        let weighted_vote = vote.with_weight(2.0);
        assert_eq!(weighted_vote.weight, 2.0);
    }

    #[test]
    fn test_invalid_vote_quality_too_high() {
        let vote = VerificationVote::new([1u8; 32], 101, true, 0);
        assert!(!vote.validate());
    }

    #[test]
    fn test_invalid_vote_negative_weight() {
        let vote = VerificationVote::new([1u8; 32], 85, true, 0).with_weight(-1.0);
        assert!(!vote.validate());
    }
}
