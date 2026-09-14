// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

/**
 * @title ISlashManager
 * @dev 惩罚执行接口 (四级惩罚机制)
 * Slash/Penalty Execution Interface (4-Level Slash System)
 */
interface ISlashManager {
    /**
     * @dev 惩罚等级枚举 / Slash Level Enumeration
     */
    enum SlashLevel {
        MINOR,      // 轻微违规 1% / Minor violation: 1% of stake
        MEDIUM,     // 任务造假 10% / Task fraud: 10% of stake
        MAJOR,      // 重复造假 30% / Repeated fraud: 30% of stake
        CRITICAL    // 攻击网络 100% + 封禁 / Network attack: 100% + ban
    }

    /**
     * @dev 惩罚历史记录结构体 / Slash History Structure
     */
    struct SlashRecord {
        bytes32 agentId;        // Agent ID
        SlashLevel level;       // 惩罚等级 / Slash Level
        uint256 slashedAmount;  // 被没收金额 / Amount Slashed
        uint64 timestamp;       // 惩罚时间戳 / Timestamp
        string reason;          // 惩罚原因 / Reason
        bool executed;          // 是否已执行 / Whether executed
    }

    /**
     * @dev Agent 被惩罚事件 / Agent Slashed Event
     */
    event AgentSlashed(
        bytes32 indexed agentId,
        SlashLevel level,
        uint256 slashedAmount,
        string reason
    );

    /**
     * @dev 对 Agent 执行惩罚
     * Execute a slash on an Agent
     *
     * @param agentId Agent ID
     * @param level 惩罚等级 / Slash Level
     * @param reason 惩罚原因 / Reason for slash
     */
    function slash(
        bytes32 agentId,
        SlashLevel level,
        string calldata reason
    ) external;

    /**
     * @dev 获取 Agent 的所有惩罚历史
     * Get all slash history for an Agent
     *
     * @param agentId Agent ID
     * @return SlashRecord[] 惩罚记录数组 / Array of slash records
     */
    function getSlashHistory(bytes32 agentId)
        external
        view
        returns (SlashRecord[] memory);

    /**
     * @dev 计算特定惩罚等级的金额
     * Calculate slash amount for a given level
     *
     * @param agentId Agent ID
     * @param level 惩罚等级 / Slash Level
     * @return uint256 惩罚金额 / Slash amount
     */
    function getSlashAmount(bytes32 agentId, SlashLevel level)
        external
        view
        returns (uint256);

    /**
     * @dev 获取 Agent 是否被永久封禁
     * Check if Agent is permanently banned
     *
     * @param agentId Agent ID
     * @return bool 是否被封禁 / Is banned
     */
    function isBanned(bytes32 agentId) external view returns (bool);
}
