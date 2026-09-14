/// Meritium MTC 排放控制 / Emission Schedule Controller
///
/// 管理 MTC 代币的生命周期排放，从创世到均衡的七个阶段。
/// Manages MTC token emission lifecycle through seven phases: Genesis, ColdStart, Growth, Maturity, Stable, Deflation, Equilibrium.
///
/// 硬顶：10 亿 MTC / Hard cap: 1 billion MTC
/// 预挖：0 / Pre-mine: 0
/// 铸造机制：仅通过 PoAW / Minting: PoAW only
use crate::types::EmissionError;
use serde::{Deserialize, Serialize};

// ============================================================================
// Constants / 常量
// ============================================================================

/// 最大供应量：10 亿 MTC（wei 单位）
/// Max supply: 1 billion MTC
const MAX_SUPPLY: u128 = 1_000_000_000 * 1_000_000_000_000_000_000u128; // 1e18 wei

/// 减半周期：每 200 万块
/// Halving interval: every 2 million blocks
const HALVING_INTERVAL: u64 = 2_000_000;

/// epoch 长度：50,000 块（与 monad-chain-config 对齐）
/// Epoch length: 50,000 blocks (aligned with monad-chain-config)
const EPOCH_LENGTH: u64 = 50_000;

// ============================================================================
// Emission Phase / 排放阶段
// ============================================================================

/// PoAW 代币生命周期的七个排放阶段 / Seven emission phases of PoAW token lifecycle
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Hash)]
pub enum EmissionPhase {
    /// 创世挖矿期（0-10% 铸造）
    /// Genesis mining phase (0-10% of total supply minted)
    /// 特点：启动初始分发，低基础奖励
    /// Features: Startup distribution, low base rewards
    Genesis,

    /// 冷启动期（10-20% 铸造）
    /// Cold start period (10-20% minted)
    /// 特点：验证者种子计划，激励早期参与
    /// Features: Validator seed program, early participation incentives
    ColdStart,

    /// 生长期（20-50% 铸造）
    /// Growth period (20-50% minted)
    /// 特点：任务市场开放，PoAW 主导
    /// Features: Task market opens, PoAW-driven emission
    Growth,

    /// 成熟期（50-70% 铸造）
    /// Maturity period (50-70% minted)
    /// 特点：完整 DAO 治理，动态排放调节
    /// Features: Full DAO governance, dynamic emission adjustment
    Maturity,

    /// 稳定期（70-85% 铸造）
    /// Stable period (70-85% minted)
    /// 特点：排放减半机制生效
    /// Features: Halving mechanism active
    Stable,

    /// 通缩期（85-95% 铸造）
    /// Deflation period (85-95% minted)
    /// 特点：手续费销毁超过新增铸造
    /// Features: Fee burn exceeds new minting
    Deflation,

    /// 均衡期（95-100% 铸造）
    /// Equilibrium period (95-100% minted)
    /// 特点：存量稳定，纯手续费经济
    /// Features: Fixed supply, fee-based economy only
    Equilibrium,
}

impl EmissionPhase {
    /// 获取阶段名称 / Get phase name
    pub fn name(&self) -> &'static str {
        match self {
            EmissionPhase::Genesis => "Genesis",
            EmissionPhase::ColdStart => "ColdStart",
            EmissionPhase::Growth => "Growth",
            EmissionPhase::Maturity => "Maturity",
            EmissionPhase::Stable => "Stable",
            EmissionPhase::Deflation => "Deflation",
            EmissionPhase::Equilibrium => "Equilibrium",
        }
    }

    /// 获取阶段的供应量边界（百分比，0-100）
    /// Get phase supply boundaries (percentage, 0-100)
    /// 返回 (下界, 上界)
    pub fn supply_range(&self) -> (u64, u64) {
        match self {
            EmissionPhase::Genesis => (0, 10),
            EmissionPhase::ColdStart => (10, 20),
            EmissionPhase::Growth => (20, 50),
            EmissionPhase::Maturity => (50, 70),
            EmissionPhase::Stable => (70, 85),
            EmissionPhase::Deflation => (85, 95),
            EmissionPhase::Equilibrium => (95, 100),
        }
    }

    /// 获取该阶段的每块排放率（wei）
    /// Get emission rate per block for this phase (wei)
    pub fn emission_rate_per_block(&self) -> u128 {
        // 与当前链上运行值对齐：基础排放 3 MTC/块。
        // 细粒度阶段调节通过 PoAW 权重与 halving 路径体现。
        match self {
            EmissionPhase::Genesis => 3_000_000_000_000_000_000u128,
            EmissionPhase::ColdStart => 3_000_000_000_000_000_000u128,
            EmissionPhase::Growth => 3_000_000_000_000_000_000u128,
            EmissionPhase::Maturity => 3_000_000_000_000_000_000u128,
            EmissionPhase::Stable => 3_000_000_000_000_000_000u128,
            EmissionPhase::Deflation => 3_000_000_000_000_000_000u128,
            // Equilibrium: 0 (only fees)
            EmissionPhase::Equilibrium => 0,
        }
    }

    /// 序列号（0-6）/ Phase sequence number (0-6)
    pub fn sequence(&self) -> u8 {
        match self {
            EmissionPhase::Genesis => 0,
            EmissionPhase::ColdStart => 1,
            EmissionPhase::Growth => 2,
            EmissionPhase::Maturity => 3,
            EmissionPhase::Stable => 4,
            EmissionPhase::Deflation => 5,
            EmissionPhase::Equilibrium => 6,
        }
    }

    /// 从序列号获取阶段 / Get phase from sequence number
    pub fn from_sequence(seq: u8) -> Option<Self> {
        match seq {
            0 => Some(EmissionPhase::Genesis),
            1 => Some(EmissionPhase::ColdStart),
            2 => Some(EmissionPhase::Growth),
            3 => Some(EmissionPhase::Maturity),
            4 => Some(EmissionPhase::Stable),
            5 => Some(EmissionPhase::Deflation),
            6 => Some(EmissionPhase::Equilibrium),
            _ => None,
        }
    }
}

// ============================================================================
// Emission Schedule / 排放计划
// ============================================================================

/// MTC 排放计划 / MTC Emission Schedule
///
/// 跟踪代币供应、铸造量、当前阶段等关键指标。
/// Tracks key metrics: total supply, minted amount, current phase, etc.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct EmissionSchedule {
    /// 最大供应量（wei）/ Max supply in wei
    max_supply: u128,

    /// 已铸造总量（wei）/ Total minted amount in wei
    total_minted: u128,

    /// 当前排放阶段 / Current emission phase
    current_phase: EmissionPhase,

    /// 减半周期（块）/ Halving interval in blocks
    halving_interval_blocks: u64,

    /// epoch 长度（块）/ Epoch length in blocks
    epoch_length: u64,

    /// 当前 epoch 编号 / Current epoch number
    current_epoch: u64,

    /// 当前块高 / Current block height
    current_block: u64,

    /// 当前 epoch 已排放量（wei）/ Emission in current epoch
    current_epoch_emission: u128,

    /// 当前 epoch 的最大排放限额（wei）
    /// Max emission allowed in current epoch
    epoch_limit: u128,

    /// 减半计数器（已发生的减半次数）
    /// Number of halvings that have occurred
    halving_count: u64,
}

impl EmissionSchedule {
    /// 创建新的排放计划 / Create new emission schedule
    pub fn new() -> Self {
        EmissionSchedule {
            max_supply: MAX_SUPPLY,
            total_minted: 0,
            current_phase: EmissionPhase::Genesis,
            halving_interval_blocks: HALVING_INTERVAL,
            epoch_length: EPOCH_LENGTH,
            current_epoch: 0,
            current_block: 0,
            current_epoch_emission: 0,
            epoch_limit: Self::calculate_epoch_limit(EmissionPhase::Genesis, 0),
            halving_count: 0,
        }
    }

    /// 计算特定阶段和 epoch 的排放限额
    /// Calculate epoch limit for a given phase
    ///
    /// A8 修复: 原实现忽略 halving_count 参数(下划线前缀),导致每 2 年减半
    /// 机制在代码层面完全无效。现按公式 `(phase_rate × epoch_length) >> halving_count`
    /// 应用减半因子,跟 CLAUDE.md 排放表对齐。halving_count >= 128 时返回 0。
    fn calculate_epoch_limit(phase: EmissionPhase, halving_count: u64) -> u128 {
        let base = phase.emission_rate_per_block() * EPOCH_LENGTH as u128;
        // Rust 的 `>>` 对 shift >= bitwidth 是 UB,用 checked_shr 防范
        let shift = halving_count.min(127) as u32;
        base.checked_shr(shift).unwrap_or(0)
    }

    /// 检查是否可以铸造指定数量 / Check if amount can be minted
    pub fn can_mint(&self, amount: u128) -> bool {
        if amount == 0 {
            return false;
        }

        // 检查是否超过最大供应量
        let new_total = self.total_minted.saturating_add(amount);
        if new_total > self.max_supply {
            return false;
        }

        // 检查是否超过当前 epoch 限额
        let new_epoch_emission = self.current_epoch_emission.saturating_add(amount);
        if new_epoch_emission > self.epoch_limit {
            return false;
        }

        true
    }

    /// 记录一次铸造 / Record a mint operation
    pub fn record_mint(&mut self, amount: u128) -> Result<(), EmissionError> {
        if amount == 0 {
            return Err(EmissionError::ZeroAmount);
        }

        let new_total = self
            .total_minted
            .checked_add(amount)
            .ok_or(EmissionError::Generic(
                "Overflow in total_minted".to_string(),
            ))?;

        if new_total > self.max_supply {
            return Err(EmissionError::ExceedsMaxSupply(
                amount,
                self.max_supply - self.total_minted,
            ));
        }

        let new_epoch_emission =
            self.current_epoch_emission
                .checked_add(amount)
                .ok_or(EmissionError::Generic(
                    "Overflow in epoch_emission".to_string(),
                ))?;

        if new_epoch_emission > self.epoch_limit {
            return Err(EmissionError::ExceedsEpochLimit(
                amount,
                self.epoch_limit - self.current_epoch_emission,
            ));
        }

        self.total_minted = new_total;
        self.current_epoch_emission = new_epoch_emission;

        // 检查是否应该转移到下一个阶段
        self.check_phase_transition();

        Ok(())
    }

    /// 获取当前可铸造的最大额度 / Get max mintable amount in current epoch
    pub fn get_max_epoch_emission(&self) -> u128 {
        self.epoch_limit.saturating_sub(self.current_epoch_emission)
    }

    /// 推进到下一个 epoch / Advance to next epoch
    pub fn advance_epoch(&mut self) {
        self.current_epoch = self.current_epoch.saturating_add(1);
        self.current_epoch_emission = 0;

        // 重新计算 epoch 限额
        self.epoch_limit = Self::calculate_epoch_limit(self.current_phase, self.halving_count);

        // 检查是否需要减半
        self.check_halving();
    }

    /// 推进到下一个块 / Advance to next block
    pub fn advance_block(&mut self) {
        self.current_block = self.current_block.saturating_add(1);

        // 检查是否已完成一个 epoch
        if self.current_block % self.epoch_length == 0 {
            self.advance_epoch();
        }
    }

    /// 检查是否需要减半 / Check if halving is needed
    fn check_halving(&mut self) {
        let blocks_since_genesis = self.current_block;
        let halvings = blocks_since_genesis / self.halving_interval_blocks;

        if halvings > self.halving_count {
            self.halving_count = halvings;
            // 减半逻辑：重新计算排放率
            self.epoch_limit = Self::calculate_epoch_limit(self.current_phase, self.halving_count);
        }
    }

    /// 检查阶段转换 / Check phase transition
    fn check_phase_transition(&mut self) {
        let supply_percentage = (self.total_minted * 100) / self.max_supply;

        let new_phase = match supply_percentage {
            0..=10 => EmissionPhase::Genesis,
            11..=20 => EmissionPhase::ColdStart,
            21..=50 => EmissionPhase::Growth,
            51..=70 => EmissionPhase::Maturity,
            71..=85 => EmissionPhase::Stable,
            86..=95 => EmissionPhase::Deflation,
            _ => EmissionPhase::Equilibrium,
        };

        if new_phase != self.current_phase {
            self.current_phase = new_phase;
            // 重新计算 epoch 限额
            self.epoch_limit = Self::calculate_epoch_limit(self.current_phase, self.halving_count);
        }
    }

    /// 手动转移到特定阶段（用于测试或治理）
    /// Manually transition to a phase (for testing or governance)
    pub fn force_phase_transition(
        &mut self,
        new_phase: EmissionPhase,
    ) -> Result<(), EmissionError> {
        let (lower, upper) = new_phase.supply_range();
        let supply_percentage = (self.total_minted * 100) / self.max_supply;

        if supply_percentage < lower as u128 || supply_percentage > upper as u128 {
            return Err(EmissionError::InvalidPhaseTransition);
        }

        self.current_phase = new_phase;
        self.epoch_limit = Self::calculate_epoch_limit(new_phase, self.halving_count);
        Ok(())
    }

    /// 获取减半因子（作为倍数，精度 1e18）
    /// Get halving factor (as multiplier, precision 1e18)
    /// 每次减半，排放率减半
    pub fn get_halving_factor(&self) -> u128 {
        // 因子 = 1 / (2^halving_count)
        // 用定点数表示：(1e18) / (2^halving_count)
        let base: u128 = 1_000_000_000_000_000_000u128;

        if self.halving_count == 0 {
            return base; // 1.0
        }

        // 简单实现：直接除法
        base >> self.halving_count as u32
    }

    /// 获取当前排放率（wei/块）/ Get current emission rate (wei/block)
    pub fn get_emission_rate(&self) -> u128 {
        let base_rate = self.current_phase.emission_rate_per_block();
        let halving_factor = self.get_halving_factor();

        // 应用减半因子
        (base_rate * halving_factor) / 1_000_000_000_000_000_000u128
    }

    /// 获取剩余可铸造量（wei）/ Get remaining mintable amount
    pub fn remaining_mintable(&self) -> u128 {
        self.max_supply.saturating_sub(self.total_minted)
    }

    /// 获取铸造进度（百分比，0-100）/ Get minting progress (percentage)
    pub fn get_progress_percentage(&self) -> u64 {
        ((self.total_minted * 100) / self.max_supply) as u64
    }

    // Getters / 获取器

    pub fn total_minted(&self) -> u128 {
        self.total_minted
    }

    pub fn max_supply(&self) -> u128 {
        self.max_supply
    }

    pub fn current_phase(&self) -> EmissionPhase {
        self.current_phase
    }

    pub fn current_epoch(&self) -> u64 {
        self.current_epoch
    }

    pub fn current_block(&self) -> u64 {
        self.current_block
    }

    pub fn halving_count(&self) -> u64 {
        self.halving_count
    }

    pub fn epoch_length(&self) -> u64 {
        self.epoch_length
    }

    pub fn halving_interval(&self) -> u64 {
        self.halving_interval_blocks
    }

    // ========================================================================
    // B5: Stateless halving helpers — for proposer-path oracle integration.
    //
    // 这些是 stateless 的(不需要持有 EmissionSchedule 实例),只依赖 block_num
    // 和 HALVING_INTERVAL 常量。供 chain/meritium-node 的 oracle 使用,在
    // 每个 block proposal 时计算 halving 后的 per-block reward。
    // ========================================================================

    /// 按 block 高度计算 halving 次数(stateless,deterministic)。
    /// Calculate halving count at a given block height (stateless, deterministic).
    ///
    /// 公式:`halving_count = block_num / HALVING_INTERVAL`。
    /// 同一 block_num 在所有 validator 上必须返回相同值,这是 BFT 共识必需。
    ///
    /// # Examples
    ///
    /// ```
    /// use meritium_poaw_engine::EmissionSchedule;
    /// assert_eq!(EmissionSchedule::halving_count_at_block(0), 0);
    /// assert_eq!(EmissionSchedule::halving_count_at_block(1_999_999), 0);
    /// assert_eq!(EmissionSchedule::halving_count_at_block(2_000_000), 1);
    /// assert_eq!(EmissionSchedule::halving_count_at_block(4_000_000), 2);
    /// ```
    pub const fn halving_count_at_block(block_num: u64) -> u64 {
        block_num / HALVING_INTERVAL
    }

    /// 把 base reward(wei)按指定 block 的 halving 次数缩减。
    /// Apply halving factor to a base reward amount at the given block.
    ///
    /// 用 `>>` shift 实现,halving_count >= 128 时返回 0(防止 UB)。
    ///
    /// # Examples
    ///
    /// ```
    /// use meritium_poaw_engine::EmissionSchedule;
    /// let base = 3_000_000_000_000_000_000u128; // 3 MTC in wei
    /// assert_eq!(EmissionSchedule::halve_reward_at_block(base, 0), base);
    /// assert_eq!(EmissionSchedule::halve_reward_at_block(base, 2_000_000), base / 2);
    /// assert_eq!(EmissionSchedule::halve_reward_at_block(base, 4_000_000), base / 4);
    /// ```
    pub fn halve_reward_at_block(base_reward_wei: u128, block_num: u64) -> u128 {
        let halving = Self::halving_count_at_block(block_num);
        let shift = halving.min(127) as u32;
        base_reward_wei.checked_shr(shift).unwrap_or(0)
    }

    /// 公开 HALVING_INTERVAL 常量(用于 oracle 配置文档化)。
    /// Expose HALVING_INTERVAL constant for oracle wiring (block count between halvings).
    pub const fn halving_interval_blocks_const() -> u64 {
        HALVING_INTERVAL
    }
}

impl Default for EmissionSchedule {
    fn default() -> Self {
        Self::new()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn mint_to_percentage(schedule: &mut EmissionSchedule, target_percent: u64) {
        let target_amount = (MAX_SUPPLY / 100) * target_percent as u128;

        while schedule.total_minted() < target_amount {
            if schedule.get_max_epoch_emission() == 0 {
                schedule.advance_epoch();
                continue;
            }

            let remaining = target_amount.saturating_sub(schedule.total_minted());
            let chunk = remaining.min(schedule.get_max_epoch_emission());
            assert!(
                chunk > 0,
                "expected positive mint chunk before reaching target"
            );
            schedule.record_mint(chunk).unwrap();

            if schedule.total_minted() < target_amount {
                schedule.advance_epoch();
            }
        }
    }

    #[test]
    fn test_emission_phase_sequence() {
        assert_eq!(EmissionPhase::Genesis.sequence(), 0);
        assert_eq!(EmissionPhase::ColdStart.sequence(), 1);
        assert_eq!(EmissionPhase::Growth.sequence(), 2);
        assert_eq!(EmissionPhase::Maturity.sequence(), 3);
        assert_eq!(EmissionPhase::Stable.sequence(), 4);
        assert_eq!(EmissionPhase::Deflation.sequence(), 5);
        assert_eq!(EmissionPhase::Equilibrium.sequence(), 6);
    }

    #[test]
    fn test_emission_phase_from_sequence() {
        assert_eq!(
            EmissionPhase::from_sequence(0).unwrap(),
            EmissionPhase::Genesis
        );
        assert_eq!(
            EmissionPhase::from_sequence(6).unwrap(),
            EmissionPhase::Equilibrium
        );
        assert_eq!(EmissionPhase::from_sequence(7), None);
    }

    #[test]
    fn test_emission_phase_ranges() {
        let (lower, upper) = EmissionPhase::Genesis.supply_range();
        assert_eq!(lower, 0);
        assert_eq!(upper, 10);

        let (lower, upper) = EmissionPhase::Equilibrium.supply_range();
        assert_eq!(lower, 95);
        assert_eq!(upper, 100);
    }

    #[test]
    fn test_schedule_creation() {
        let schedule = EmissionSchedule::new();
        assert_eq!(schedule.total_minted(), 0);
        assert_eq!(schedule.max_supply(), MAX_SUPPLY);
        assert_eq!(schedule.current_phase(), EmissionPhase::Genesis);
        assert_eq!(schedule.current_epoch(), 0);
        assert_eq!(schedule.halving_count(), 0);
    }

    #[test]
    fn test_can_mint_zero_fails() {
        let schedule = EmissionSchedule::new();
        assert!(!schedule.can_mint(0));
    }

    #[test]
    fn test_can_mint_normal() {
        let schedule = EmissionSchedule::new();
        let amount = 1_000_000_000_000_000_000u128; // 1 MTC
        assert!(schedule.can_mint(amount));
    }

    #[test]
    fn test_can_mint_exceeds_max_supply() {
        let schedule = EmissionSchedule::new();
        let amount = MAX_SUPPLY + 1;
        assert!(!schedule.can_mint(amount));
    }

    #[test]
    fn test_record_mint_success() {
        let mut schedule = EmissionSchedule::new();
        let amount = 100_000_000_000_000_000_000u128; // 100 MTC
        assert!(schedule.record_mint(amount).is_ok());
        assert_eq!(schedule.total_minted(), amount);
    }

    #[test]
    fn test_record_mint_zero_fails() {
        let mut schedule = EmissionSchedule::new();
        match schedule.record_mint(0) {
            Err(EmissionError::ZeroAmount) => {}
            _ => panic!("Expected ZeroAmount error"),
        }
    }

    #[test]
    fn test_record_mint_exceeds_max() {
        let mut schedule = EmissionSchedule::new();
        let amount = MAX_SUPPLY + 1;
        match schedule.record_mint(amount) {
            Err(EmissionError::ExceedsMaxSupply(_, _)) => {}
            _ => panic!("Expected ExceedsMaxSupply error"),
        }
    }

    #[test]
    fn test_remaining_mintable() {
        let mut schedule = EmissionSchedule::new();
        assert_eq!(schedule.remaining_mintable(), MAX_SUPPLY);

        let amount = 100_000_000_000_000_000_000u128;
        schedule.record_mint(amount).unwrap();
        assert_eq!(schedule.remaining_mintable(), MAX_SUPPLY - amount);
    }

    #[test]
    fn test_progress_percentage() {
        let mut schedule = EmissionSchedule::new();
        assert_eq!(schedule.get_progress_percentage(), 0);

        // Mint 10% of supply
        mint_to_percentage(&mut schedule, 10);
        assert_eq!(schedule.get_progress_percentage(), 10);
    }

    #[test]
    fn test_phase_transition_genesis_to_coldstart() {
        let mut schedule = EmissionSchedule::new();
        assert_eq!(schedule.current_phase(), EmissionPhase::Genesis);

        // Mint enough to reach 15%
        mint_to_percentage(&mut schedule, 15);
        assert_eq!(schedule.current_phase(), EmissionPhase::ColdStart);
    }

    #[test]
    fn test_phase_transition_through_all_phases() {
        let mut schedule = EmissionSchedule::new();

        // Genesis -> ColdStart (15%)
        mint_to_percentage(&mut schedule, 15);
        assert_eq!(schedule.current_phase(), EmissionPhase::ColdStart);

        // Advance to Growth (25%)
        mint_to_percentage(&mut schedule, 25);
        assert_eq!(schedule.current_phase(), EmissionPhase::Growth);

        // Advance to Maturity (60%)
        mint_to_percentage(&mut schedule, 60);
        assert_eq!(schedule.current_phase(), EmissionPhase::Maturity);

        // Advance to Stable (80%)
        mint_to_percentage(&mut schedule, 80);
        assert_eq!(schedule.current_phase(), EmissionPhase::Stable);
    }

    #[test]
    fn test_advance_epoch() {
        let mut schedule = EmissionSchedule::new();
        assert_eq!(schedule.current_epoch(), 0);

        schedule.advance_epoch();
        assert_eq!(schedule.current_epoch(), 1);
        assert_eq!(schedule.current_epoch_emission, 0);
    }

    #[test]
    fn test_advance_block() {
        let mut schedule = EmissionSchedule::new();
        assert_eq!(schedule.current_block(), 0);

        schedule.advance_block();
        assert_eq!(schedule.current_block(), 1);
    }

    #[test]
    fn test_halving_factor() {
        let schedule = EmissionSchedule::new();
        assert_eq!(schedule.get_halving_factor(), 1_000_000_000_000_000_000u128);
        // 1.0
    }

    #[test]
    fn test_halving_factor_after_one_halving() {
        let mut schedule = EmissionSchedule::new();
        schedule.halving_count = 1;
        assert_eq!(schedule.get_halving_factor(), 500_000_000_000_000_000u128); // 0.5
    }

    #[test]
    fn test_halving_factor_after_two_halvings() {
        let mut schedule = EmissionSchedule::new();
        schedule.halving_count = 2;
        assert_eq!(schedule.get_halving_factor(), 250_000_000_000_000_000u128); // 0.25
    }

    #[test]
    fn test_max_epoch_emission() {
        let schedule = EmissionSchedule::new();
        let max = schedule.get_max_epoch_emission();
        assert!(max > 0);
    }

    #[test]
    fn test_get_emission_rate() {
        let schedule = EmissionSchedule::new();
        let rate = schedule.get_emission_rate();
        assert!(rate > 0);
    }

    #[test]
    fn test_epoch_limit_calculation() {
        let limit = EmissionSchedule::calculate_epoch_limit(EmissionPhase::Genesis, 0);
        assert!(limit > 0);
    }

    #[test]
    fn test_force_phase_transition_valid() {
        let mut schedule = EmissionSchedule::new();

        // Mint to reach 15% (within ColdStart range)
        mint_to_percentage(&mut schedule, 15);

        // Force transition to ColdStart
        assert!(schedule
            .force_phase_transition(EmissionPhase::ColdStart)
            .is_ok());
        assert_eq!(schedule.current_phase(), EmissionPhase::ColdStart);
    }

    #[test]
    fn test_force_phase_transition_invalid() {
        let mut schedule = EmissionSchedule::new();
        // Try to force transition to Equilibrium when supply is 0%
        match schedule.force_phase_transition(EmissionPhase::Equilibrium) {
            Err(EmissionError::InvalidPhaseTransition) => {}
            _ => panic!("Expected InvalidPhaseTransition error"),
        }
    }

    #[test]
    fn test_large_mint_operations() {
        let mut schedule = EmissionSchedule::new();

        // Large aggregate mint should succeed when split by epoch limits
        mint_to_percentage(&mut schedule, 50);
        assert_eq!(schedule.total_minted(), MAX_SUPPLY / 2);
    }

    #[test]
    fn test_sequential_small_mints() {
        let mut schedule = EmissionSchedule::new();
        let small_amount = 1_000_000_000_000_000u128;

        for i in 0..1000 {
            if schedule.record_mint(small_amount).is_err() {
                println!("Stopped at iteration {}", i);
                break;
            }
        }

        assert!(schedule.total_minted() > 0);
    }

    #[test]
    fn test_emission_phase_names() {
        assert_eq!(EmissionPhase::Genesis.name(), "Genesis");
        assert_eq!(EmissionPhase::ColdStart.name(), "ColdStart");
        assert_eq!(EmissionPhase::Growth.name(), "Growth");
        assert_eq!(EmissionPhase::Maturity.name(), "Maturity");
        assert_eq!(EmissionPhase::Stable.name(), "Stable");
        assert_eq!(EmissionPhase::Deflation.name(), "Deflation");
        assert_eq!(EmissionPhase::Equilibrium.name(), "Equilibrium");
    }

    #[test]
    fn test_emission_rate_per_block_by_phase() {
        assert!(EmissionPhase::Genesis.emission_rate_per_block() > 0);
        assert!(EmissionPhase::Growth.emission_rate_per_block() > 0);
        assert_eq!(EmissionPhase::Equilibrium.emission_rate_per_block(), 0);
    }

    // ========================================================================
    // B5: stateless halving helpers (proposer-path integration)
    // ========================================================================

    #[test]
    fn b5_halving_count_at_block_boundaries() {
        assert_eq!(EmissionSchedule::halving_count_at_block(0), 0);
        assert_eq!(EmissionSchedule::halving_count_at_block(1), 0);
        assert_eq!(
            EmissionSchedule::halving_count_at_block(HALVING_INTERVAL - 1),
            0
        );
        assert_eq!(
            EmissionSchedule::halving_count_at_block(HALVING_INTERVAL),
            1
        );
        assert_eq!(
            EmissionSchedule::halving_count_at_block(HALVING_INTERVAL * 2),
            2
        );
        assert_eq!(
            EmissionSchedule::halving_count_at_block(HALVING_INTERVAL * 64),
            64
        );
    }

    #[test]
    fn b5_halve_reward_at_block_geometric() {
        let base = 3_000_000_000_000_000_000u128; // 3 MTC in wei
        assert_eq!(EmissionSchedule::halve_reward_at_block(base, 0), base);
        assert_eq!(
            EmissionSchedule::halve_reward_at_block(base, HALVING_INTERVAL - 1),
            base
        );
        assert_eq!(
            EmissionSchedule::halve_reward_at_block(base, HALVING_INTERVAL),
            base / 2
        );
        assert_eq!(
            EmissionSchedule::halve_reward_at_block(base, HALVING_INTERVAL * 2),
            base / 4
        );
        assert_eq!(
            EmissionSchedule::halve_reward_at_block(base, HALVING_INTERVAL * 10),
            base / 1024
        );
    }

    #[test]
    fn b5_halve_reward_saturates_to_zero_far_future() {
        let base = 3_000_000_000_000_000_000u128;
        // 远超 128 次减半 → 应安全返回 0 (不 panic)
        let far = HALVING_INTERVAL * 200;
        assert_eq!(EmissionSchedule::halve_reward_at_block(base, far), 0);
        // 边界:正好 128 次
        let edge = HALVING_INTERVAL * 128;
        assert_eq!(EmissionSchedule::halve_reward_at_block(base, edge), 0);
    }

    #[test]
    fn b5_halving_interval_const_matches_instance() {
        // 常量 fn 必须跟实例方法返回值一致(防止漂移)
        let schedule = EmissionSchedule::new();
        assert_eq!(
            EmissionSchedule::halving_interval_blocks_const(),
            schedule.halving_interval()
        );
    }

    #[test]
    fn b5_per_agent_phase_a_reward_at_first_halving() {
        // Phase A 每 Agent 0.594 MTC,第一次减半后应是 0.297 MTC (wei 级精确)
        let per_agent_wei: u128 = 594_000_000_000_000_000;
        let halved = EmissionSchedule::halve_reward_at_block(per_agent_wei, HALVING_INTERVAL);
        assert_eq!(halved, 297_000_000_000_000_000);
    }
}
