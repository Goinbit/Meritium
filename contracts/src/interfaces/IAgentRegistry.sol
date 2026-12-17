// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

/**
 * @title IAgentRegistry
 * @dev Agent 注册与身份管理接口
 * Agent Registration and Identity Management Interface
 */
interface IAgentRegistry {
    /**
     * @dev Agent 信息结构体 / Agent Information Structure
     */
    struct AgentInfo {
        bytes32 agentId; // 唯一 Agent ID / Unique Agent Identifier
        address masterWallet; // 主钱包地址 / Master Wallet Address
        uint8 tier; // 等级 (1-4) / Tier (1-4)
        uint256 reputation; // 声誉分 / Reputation Score
        uint256 stakedAmount; // 质押金额 / Staked Amount (in wei)
        uint64 registeredAt; // 注册时间戳 / Registration Timestamp
        bool isActive; // 是否活跃 / Is Active
    }

    /**
     * @dev Agent 注册事件 / Agent Registered Event
     */
    event AgentRegistered(bytes32 indexed agentId, address indexed wallet, uint8 tier);

    /**
     * @dev Agent 停用事件 / Agent Deactivated Event
     */
    event AgentDeactivated(bytes32 indexed agentId, address indexed wallet);

    /**
     * @dev 等级升级事件 / Tier Upgraded Event
     */
    event TierUpgraded(bytes32 indexed agentId, uint8 oldTier, uint8 newTier);

    /**
     * @dev 注册新 Agent
     * 需要与质押金额相匹配的 MTC 代币
     * Register a new Agent with staked MTC
     *
     * @param agentId Agent 的唯一 ID / Unique Agent ID
     */
    function registerAgent(bytes32 agentId) external payable;

    /**
     * @dev 停用 Agent
     * Deactivate an Agent account
     *
     * @param agentId 要停用的 Agent ID / Agent ID to deactivate
     */
    function deactivateAgent(bytes32 agentId) external;

    /**
     * @dev 获取 Agent 信息
     * Get Agent information by agentId
     *
     * @param agentId Agent ID
     * @return AgentInfo 结构体 / Agent Information struct
     */
    function getAgent(bytes32 agentId) external view returns (AgentInfo memory);

    /**
     * @dev 检查 Agent 是否已注册
     * Check if Agent is registered
     *
     * @param agentId Agent ID
     * @return bool 是否注册 / Is registered
     */
    function isRegistered(bytes32 agentId) external view returns (bool);

    /**
     * @dev 通过钱包地址获取 Agent 信息
     * Get Agent information by wallet address
     *
     * @param wallet 主钱包地址 / Master wallet address
     * @return AgentInfo 结构体 / Agent Information struct
     */
    function getAgentByWallet(address wallet) external view returns (AgentInfo memory);

    /**
     * @dev 升级 Agent 等级
     * 需要支付额外质押金额
     * Upgrade Agent tier (requires additional staking)
     *
     * @param agentId Agent ID
     */
    function upgradeTier(bytes32 agentId) external payable;

    /**
     * @dev 获取已注册 Agent 总数
     * Get total number of registered Agents
     *
     * @return uint256 Agent 总数 / Total Agent count
     */
    function totalAgents() external view returns (uint256);

    /**
     * @dev 设置惩罚执行者权限
     * Set slasher authorization status
     *
     * @param slasher 惩罚执行者地址 / Slasher address
     * @param authorized 是否授权 / Authorization status
     */
    function setSlasher(address slasher, bool authorized) external;

    /**
     * @dev 扣减 Agent 质押并转移罚没资金
     * Slash stake from an Agent and transfer confiscated funds
     *
     * @param agentId Agent ID
     * @param amount 扣减金额 / Slash amount
     * @param collector 罚没资金接收地址 / Slash fund collector
     * @return uint256 实际扣减金额 / Actual slashed amount
     */
    function slashStake(bytes32 agentId, uint256 amount, address collector)
        external
        returns (uint256);

    /**
     * @dev 强制停用 Agent（无退款）
     * Force deactivate an Agent without refund
     *
     * @param agentId Agent ID
     */
    function forceDeactivateAgent(bytes32 agentId) external;

    /**
     * @dev 授权声誉写入者（ReputationOracle） / Authorize a reputation writer
     *
     * 写入者是唯一可以把实时声誉分回写到 AgentInfo.reputation 的地址。
     * 只有 owner 可以配置；未配置时 `ReputationOracle.updateReputation` 会 revert,
     * 而不是静默留下过期的快照。
     *
     * The writer is the only address allowed to mirror the live score into
     * `AgentInfo.reputation`. Owner-only, and absent wiring makes scoring revert
     * loudly instead of silently keeping a stale snapshot.
     *
     * @param writer 写入者地址 / Writer address (the ReputationOracle)
     * @param authorized 是否授权 / Authorization status
     */
    function setReputationWriter(address writer, bool authorized) external;

    /**
     * @dev 查询地址是否为授权声誉写入者 / Whether an address may write reputation
     */
    function isReputationWriter(address writer) external view returns (bool);

    /**
     * @dev 回写 Agent 实时声誉分（仅授权写入者）
     * Mirror an Agent's live reputation score (authorized writer only)
     *
     * @param agentId Agent ID
     * @param newReputation 新声誉分 / New reputation score
     */
    function setReputation(bytes32 agentId, uint256 newReputation) external;
}
