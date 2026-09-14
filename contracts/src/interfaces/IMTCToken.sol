// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

/**
 * @title IMTCToken
 * @dev MTC 代币接口 (ERC20 扩展)
 * Meritium Coin Token Interface (ERC20 Extended)
 */
interface IMTCToken {
    /**
     * @dev 奖励铸造事件 / Reward Minted Event
     */
    event RewardMinted(
        bytes32 indexed agentId,
        uint256 amount,
        bytes32 indexed taskId,
        uint64 timestamp
    );

    /**
     * @dev 代币转账事件 / Transfer Event (ERC20 standard)
     */
    event Transfer(address indexed from, address indexed to, uint256 value);

    /**
     * @dev 授权事件 / Approval Event (ERC20 standard)
     */
    event Approval(address indexed owner, address indexed spender, uint256 value);

    /**
     * @dev 获取代币总供应量
     * Get total token supply
     *
     * @return uint256 当前总供应量 / Current total supply
     */
    function totalSupply() external view returns (uint256);

    /**
     * @dev 获取账户余额
     * Get balance of an account (ERC20 standard)
     *
     * @param account 账户地址 / Account address
     * @return uint256 余额 / Balance
     */
    function balanceOf(address account) external view returns (uint256);

    /**
     * @dev 转账函数 (ERC20 standard)
     * Transfer tokens
     *
     * @param to 收款地址 / Recipient address
     * @param amount 转账金额 / Transfer amount
     * @return bool 是否成功 / Success flag
     */
    function transfer(address to, uint256 amount) external returns (bool);

    /**
     * @dev 授权转账 (ERC20 standard)
     * Approve spending
     *
     * @param spender 被授权地址 / Spender address
     * @param amount 授权金额 / Approval amount
     * @return bool 是否成功 / Success flag
     */
    function approve(address spender, uint256 amount) external returns (bool);

    /**
     * @dev 从其他账户转账 (ERC20 standard)
     * Transfer tokens on behalf of another account
     *
     * @param from 转出地址 / Source address
     * @param to 收款地址 / Recipient address
     * @param amount 转账金额 / Transfer amount
     * @return bool 是否成功 / Success flag
     */
    function transferFrom(address from, address to, uint256 amount)
        external
        returns (bool);

    /**
     * @dev 获取授权余额 (ERC20 standard)
     * Get allowance for a spender
     *
     * @param owner 拥有者地址 / Owner address
     * @param spender 被授权地址 / Spender address
     * @return uint256 授权余额 / Allowance amount
     */
    function allowance(address owner, address spender)
        external
        view
        returns (uint256);

    /**
     * @dev 通过 PoAW 铸造奖励代币 (仅限授权调用)
     * Mint reward tokens via PoAW (restricted to authorized callers)
     *
     * @param agentId 被奖励的 Agent ID / Agent being rewarded
     * @param amount 铸造金额 / Mint amount
     * @param taskId 相关任务 ID / Related task ID
     */
    function mintReward(bytes32 agentId, uint256 amount, bytes32 taskId)
        external;

    /**
     * @dev 获取已铸造总量
     * Get total amount minted so far
     *
     * @return uint256 已铸造总量 / Total minted
     */
    function totalMinted() external view returns (uint256);

    /**
     * @dev 获取最大供应量
     * Get maximum supply cap
     *
     * @return uint256 最大供应量 (10亿) / Max supply (1 billion)
     */
    function getMaxSupply() external view returns (uint256);

    /**
     * @dev 获取剩余可铸造量
     * Get remaining mintable amount
     *
     * @return uint256 剩余可铸造量 / Remaining mintable
     */
    function remainingMintable() external view returns (uint256);
}
