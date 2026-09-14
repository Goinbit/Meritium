// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/**
 * Meritium Agent Library / Meritium Agent 库
 * 提供 Agent 相关的共享逻辑，包括等级、质押要求、ID 验证等
 * Provides shared Agent logic including tiers, stake requirements, ID validation, etc.
 */

/**
 * @title AgentLib
 * @dev Agent 相关的工具函数库
 * Agent-related utility function library
 */
library AgentLib {
    /**
     * Agent 等级的质押要求 (wei) / Stake requirements for Agent tiers (in wei)
     * 1 MTC = 10^18 wei
     */
    uint256 public constant TIER_1_STAKE = 500 * 10**18; // 500 MTC
    uint256 public constant TIER_2_STAKE = 2000 * 10**18; // 2,000 MTC
    uint256 public constant TIER_3_STAKE = 5000 * 10**18; // 5,000 MTC
    uint256 public constant TIER_4_STAKE = 15000 * 10**18; // 15,000 MTC

    /**
     * Agent 等级的倍数 / Agent tier multipliers
     * 用于 PoAW 评分计算 / Used for PoAW scoring calculation
     */
    uint256 public constant TIER_1_MULTIPLIER = 100; // 1.00x (100/100)
    uint256 public constant TIER_2_MULTIPLIER = 150; // 1.50x (150/100)
    uint256 public constant TIER_3_MULTIPLIER = 220; // 2.20x (220/100)
    uint256 public constant TIER_4_MULTIPLIER = 350; // 3.50x (350/100)

    /**
     * 获取等级的质押要求
     * Get stake requirement for a tier
     *
     * @param tier Agent 等级 (1-4) / Agent tier (1-4)
     * @return 质押要求 (wei) / Stake requirement (in wei)
     *
     */
    function getStakeForTier(uint8 tier) internal pure returns (uint256) {
        if (tier == 1) return TIER_1_STAKE;
        if (tier == 2) return TIER_2_STAKE;
        if (tier == 3) return TIER_3_STAKE;
        if (tier == 4) return TIER_4_STAKE;
        revert("AgentLib: invalid tier");
    }

    /**
     * 获取等级的倍数
     * Get multiplier for a tier
     *
     * @param tier Agent 等级 (1-4) / Agent tier (1-4)
     * @return 倍数 (基数为 100，即 100 = 1.00x) / Multiplier (base 100, i.e., 100 = 1.00x)
     *
     */
    function getTierMultiplier(uint8 tier) internal pure returns (uint256) {
        if (tier == 1) return TIER_1_MULTIPLIER;
        if (tier == 2) return TIER_2_MULTIPLIER;
        if (tier == 3) return TIER_3_MULTIPLIER;
        if (tier == 4) return TIER_4_MULTIPLIER;
        revert("AgentLib: invalid tier");
    }

    /**
     * 根据质押金额获取等级
     * Get tier for a stake amount
     *
     * @param stakedAmount 质押金额 (wei) / Staked amount (in wei)
     * @return 对应的最高等级 (1-4)，如果金额不足则返回 0 / Highest tier (1-4), or 0 if insufficient
     *
     */
    function getTierForStake(uint256 stakedAmount) internal pure returns (uint8) {
        if (stakedAmount >= TIER_4_STAKE) return 4;
        if (stakedAmount >= TIER_3_STAKE) return 3;
        if (stakedAmount >= TIER_2_STAKE) return 2;
        if (stakedAmount >= TIER_1_STAKE) return 1;
        return 0;
    }

    /**
     * 验证 Agent ID 的有效性
     * Validate Agent ID format
     * Agent ID 应该是 32 字节的非零值 / Agent ID should be 32 bytes non-zero value
     *
     * @param agentId 要验证的 Agent ID / Agent ID to validate
     * @return 是否有效 / Whether it's valid
     *
     */
    function isValidAgentId(bytes32 agentId) internal pure returns (bool) {
        // Agent ID 不能为零 / Agent ID cannot be zero
        return agentId != bytes32(0);
    }

    /**
     * 验证等级有效性
     * Validate tier
     *
     * @param tier 要验证的等级 / Tier to validate
     * @return 是否有效 (1-4) / Whether it's valid (1-4)
     */
    function isValidTier(uint8 tier) internal pure returns (bool) {
        return tier >= 1 && tier <= 4;
    }

    /**
     * 验证质量分有效性
     * Validate quality score
     *
     * @param score 要验证的质量分 / Quality score to validate
     * @return 是否有效 (0-100) / Whether it's valid (0-100)
     */
    function isValidQualityScore(uint256 score) internal pure returns (bool) {
        return score <= 100;
    }

    /**
     * 验证声誉分有效性
     * Validate reputation score
     *
     * @param reputation 要验证的声誉分 / Reputation score to validate
     * @return 是否有效 / Whether it's valid
     */
    function isValidReputation(uint256 reputation) internal pure returns (bool) {
        // 声誉分应该是非负的 / Reputation should be non-negative
        return reputation >= 0;
    }

    /**
     * PoAW 评分计算：baseReward × qualityScore × speedCoefficient × (reputation / 500) × tierMultiplier
     * PoAW scoring calculation
     *
     * @param baseReward 基础奖励 / Base reward
     * @param qualityScore 质量分 (0-100) / Quality score (0-100)
     * @param speedCoefficient 速度系数 (基数为 100) / Speed coefficient (base 100)
     * @param reputation 声誉分 / Reputation score
     * @param tierMultiplier 等级倍数 (基数为 100) / Tier multiplier (base 100)
     * @return 最终奖励 / Final reward
     *
     * @dev 公式：finalReward = baseReward * qualityScore * speedCoeff * (reputation/500) * tierMult
     *      Formula: finalReward = baseReward * qualityScore * speedCoeff * (reputation/500) * tierMult
     */
    function calculatePoAWReward(
        uint256 baseReward,
        uint256 qualityScore,
        uint256 speedCoefficient,
        uint256 reputation,
        uint256 tierMultiplier
    ) internal pure returns (uint256) {
        require(baseReward > 0, "AgentLib: invalid base reward");
        require(qualityScore <= 100, "AgentLib: invalid quality score");
        require(speedCoefficient > 0, "AgentLib: invalid speed coefficient");
        require(tierMultiplier > 0, "AgentLib: invalid tier multiplier");

        // 计算每一步，防止溢出 / Calculate step by step to prevent overflow
        // 第1步：baseReward * qualityScore / 100
        uint256 reward = (baseReward * qualityScore) / 100;

        // 第2步：result * speedCoefficient / 100
        reward = (reward * speedCoefficient) / 100;

        // 第3步：result * reputation / 500
        // 使用 (reputation + 250) / 500 实现四舍五入 / Use (reputation + 250) / 500 for rounding
        reward = (reward * reputation) / 500;

        // 第4步：result * tierMultiplier / 100
        reward = (reward * tierMultiplier) / 100;

        return reward;
    }

    /**
     * 计算 DAO 投票权重：sqrt(stake) × reputation / 500
     * Calculate DAO voting power: sqrt(stake) × reputation / 500
     * 用于二次方投票 / Used for quadratic voting
     *
     * @param stake 质押金额 / Stake amount
     * @param reputation 声誉分 / Reputation score
     * @return 投票权重 / Voting power
     */
    function calculateVotingPower(uint256 stake, uint256 reputation)
        internal
        pure
        returns (uint256)
    {
        if (stake == 0 || reputation == 0) return 0;

        // 计算 sqrt(stake)
        uint256 sqrtStake = isqrt(stake);

        // 计算 sqrtStake * reputation / 500
        return (sqrtStake * reputation) / 500;
    }

    /**
     * 计算整数平方根
     * Calculate integer square root
     *
     * @param n 输入值 / Input value
     * @return 平方根 / Square root
     */
    function isqrt(uint256 n) internal pure returns (uint256) {
        if (n == 0) return 0;
        if (n == 1) return 1;

        uint256 x = n;
        uint256 y = (x + 1) / 2;

        while (y < x) {
            x = y;
            y = (x + n / x) / 2;
        }

        return x;
    }

    /**
     * 格式化 Agent ID 为可读字符串（仅用于事件/日志）
     * Format Agent ID to readable string (for events/logs only)
     *
     * @param agentId Agent ID
     * @return 格式化的字符串 / Formatted string
     */
    function formatAgentId(bytes32 agentId) internal pure returns (string memory) {
        bytes memory hexChars = "0123456789abcdef";
        bytes memory result = new bytes(10); // "0x" + 8 chars

        result[0] = "0";
        result[1] = "x";

        for (uint256 i = 0; i < 4; i++) {
            uint8 value = uint8(agentId[i]);
            result[2 + i * 2] = hexChars[value >> 4];
            result[3 + i * 2] = hexChars[value & 0x0f];
        }

        return string(result);
    }

    /**
     * 验证 Agent 的完整信息
     * Validate complete Agent information
     *
     * @param agentId Agent ID
     * @param tier Agent 等级
     * @param stakedAmount 质押金额
     * @return 是否所有信息都有效 / Whether all information is valid
     */
    function validateAgentInfo(
        bytes32 agentId,
        uint8 tier,
        uint256 stakedAmount
    ) internal pure returns (bool) {
        if (!isValidAgentId(agentId)) return false;
        if (!isValidTier(tier)) return false;
        if (stakedAmount < getStakeForTier(tier)) return false;
        return true;
    }

    /**
     * 检查 Agent 是否可以执行某项操作（基于等级）
     * Check if Agent can perform an action (based on tier)
     *
     * @param agentTier Agent 等级 / Agent tier
     * @param requiredTier 所需的最低等级 / Required minimum tier
     * @return 是否有权限 / Whether authorized
     */
    function isAuthorized(uint8 agentTier, uint8 requiredTier)
        internal
        pure
        returns (bool)
    {
        return agentTier >= requiredTier;
    }
}
