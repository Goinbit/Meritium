// Copyright (C) 2026 Meritium contributors.
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.

//! Canonical on-chain fixed value table for the five Meritium task types.
//!
//! Per `CLAUDE.md` §Tokenomics §五种任务类型, each task type has a
//! canonical base reward (in MTC wei) that anchors PoAW scoring. The
//! TaskMarket Solidity contract MUST set submitted task base_reward to
//! the value returned by [`TaskValueTable::base_reward`] for the
//! corresponding [`TaskType`]; validators reject blocks that distribute
//! rewards inconsistent with this table.
//!
//! "Dynamic" task types (Compute, Creative) use the table value as the
//! *floor* base reward — quality/speed multipliers in the PoAW scoring
//! engine modulate the final payout above this floor.

use serde::{Deserialize, Serialize};

use crate::types::TaskType;

/// 1 MTC = 10^18 wei.
pub const MTC: u128 = 1_000_000_000_000_000_000;

/// Canonical base rewards per task type, as specified in CLAUDE.md
/// §Tokenomics. Stored as `u128` so the values can be compared against
/// EVM `uint256` payloads without overflow.
///
/// All values are in MTC wei. The numbers follow the design table:
///
/// | TaskType    | Base reward |
/// |-------------|-------------|
/// | Compute     |   2 MTC     |
/// | Data        |   1 MTC     |
/// | Verification|   0.5 MTC   |
/// | Creative    |   3 MTC     |
/// | Coordination|   1.5 MTC   |
///
/// Verification gets a smaller base because it is a fast, low-risk
/// task; Creative gets the largest because it is the most ambiguous
/// to grade.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct TaskValueTable {
    pub compute: u128,
    pub data: u128,
    pub verification: u128,
    pub creative: u128,
    pub coordination: u128,
}

impl TaskValueTable {
    /// The canonical Meritium-mainnet table — these are the values that
    /// every node MUST agree on. Constants only; no float arithmetic.
    pub const MAINNET: Self = Self {
        compute: 2 * MTC,
        data: 1 * MTC,
        verification: MTC / 2,
        creative: 3 * MTC,
        coordination: 3 * MTC / 2,
    };

    /// Look up the base reward for a single task type.
    pub const fn base_reward(&self, kind: TaskType) -> u128 {
        match kind {
            TaskType::Compute => self.compute,
            TaskType::Data => self.data,
            TaskType::Verification => self.verification,
            TaskType::Creative => self.creative,
            TaskType::Coordination => self.coordination,
        }
    }

    /// Returns `true` iff the given (kind, base_reward) pair matches
    /// this table. Used by validators to check that proposed task
    /// submissions don't try to claim arbitrary rewards.
    pub const fn is_canonical(&self, kind: TaskType, base_reward: u128) -> bool {
        self.base_reward(kind) == base_reward
    }
}

impl Default for TaskValueTable {
    fn default() -> Self {
        Self::MAINNET
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn mainnet_table_uses_canonical_amounts() {
        let t = TaskValueTable::MAINNET;
        assert_eq!(t.compute, 2 * MTC);
        assert_eq!(t.data, MTC);
        assert_eq!(t.verification, MTC / 2);
        assert_eq!(t.creative, 3 * MTC);
        assert_eq!(t.coordination, 3 * MTC / 2);
    }

    #[test]
    fn base_reward_dispatch_covers_all_task_types() {
        let t = TaskValueTable::MAINNET;
        assert_eq!(t.base_reward(TaskType::Compute), t.compute);
        assert_eq!(t.base_reward(TaskType::Data), t.data);
        assert_eq!(t.base_reward(TaskType::Verification), t.verification);
        assert_eq!(t.base_reward(TaskType::Creative), t.creative);
        assert_eq!(t.base_reward(TaskType::Coordination), t.coordination);
    }

    #[test]
    fn is_canonical_accepts_table_values() {
        let t = TaskValueTable::MAINNET;
        assert!(t.is_canonical(TaskType::Compute, 2 * MTC));
        assert!(t.is_canonical(TaskType::Data, MTC));
        assert!(t.is_canonical(TaskType::Verification, MTC / 2));
        assert!(t.is_canonical(TaskType::Creative, 3 * MTC));
        assert!(t.is_canonical(TaskType::Coordination, 3 * MTC / 2));
    }

    #[test]
    fn is_canonical_rejects_off_table_values() {
        let t = TaskValueTable::MAINNET;
        // Right type, wrong amount.
        assert!(!t.is_canonical(TaskType::Compute, MTC));
        // Right amount, wrong type (Compute amount on a Data submission).
        assert!(!t.is_canonical(TaskType::Data, 2 * MTC));
        // Zero is never canonical.
        assert!(!t.is_canonical(TaskType::Verification, 0));
    }

    #[test]
    fn default_equals_mainnet() {
        assert_eq!(TaskValueTable::default(), TaskValueTable::MAINNET);
    }

    #[test]
    fn no_two_task_types_share_a_value() {
        // Sanity: every type has a distinct base reward so a misrouted
        // payload (e.g. Data tagged as Compute) can be detected purely
        // by amount mismatch.
        let t = TaskValueTable::MAINNET;
        let values: Vec<u128> = vec![
            t.compute,
            t.data,
            t.verification,
            t.creative,
            t.coordination,
        ];
        let mut sorted = values.clone();
        sorted.sort_unstable();
        sorted.dedup();
        assert_eq!(sorted.len(), values.len(), "task values must be distinct");
    }
}
