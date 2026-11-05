/**
 * Agent 模块 / Agent Module
 * 处理 Agent 注册、信息查询和等级升级
 * Handles Agent registration, information queries, and tier upgrades
 */

import { ethers } from "ethers";
import { callMethod, getErrorMessage } from '../errors';
import { AgentInfo, AgentTier } from "../types";
import type { MeritiumClient } from "../client";
import AgentRegistryABI from "../abis/AgentRegistry.json";

/**
 * Agent 模块类 / Agent Module Class
 */
export class AgentModule {
  private client: MeritiumClient;
  private contract: ethers.Contract | null = null;

  /**
   * 构造函数 / Constructor
   *
   * @param client Meritium SDK 客户端实例 / Meritium SDK client instance
   */
  constructor(client: MeritiumClient) {
    this.client = client;
  }

  /**
   * 获取或初始化合约实例 / Get or initialize contract instance
   */
  private getContract(): ethers.Contract {
    if (!this.contract) {
      const config = this.client.getConfig();
      const provider = this.client.getProvider();
      const signer = this.client.getSigner();

      if (!provider) {
        throw new Error("Provider not initialized");
      }

      const signerOrProvider = signer || provider;
      this.contract = new ethers.Contract(
        config.contracts.agentRegistry,
        AgentRegistryABI,
        signerOrProvider
      );
    }
    return this.contract;
  }

  /**
   * 注册新 Agent
   * Register a new Agent
   *
   * @param agentId Agent 的唯一 ID / Unique Agent ID (32-byte hex string)
   * @param stakeAmount 质押金额 (wei) / Staked amount in wei
   * @returns 交易响应 / Transaction response
   *
   * @example
   * ```typescript
   * const agentId = '0x' + '01'.repeat(32);
   * const stakeAmount = ethers.parseEther('1000'); // 1000 MTC
   * const txResponse = await client.agents.registerAgent(agentId, stakeAmount);
   * const receipt = await txResponse.wait();
   * ```
   */
  public async registerAgent(
    agentId: string,
    stakeAmount: bigint
  ): Promise<ethers.TransactionResponse> {
    const signer = this.client.getSigner();
    if (!signer) {
      throw new Error("Signer not initialized. Cannot register Agent.");
    }

    // 验证 Agent ID 格式 / Validate Agent ID format
    this.validateAgentId(agentId);

    // 验证质押金额 / Validate stake amount
    if (stakeAmount <= 0n) {
      throw new Error("Stake amount must be greater than zero");
    }

    const contract = this.getContract().connect(signer);

    try {
      const tx = await callMethod(contract, 'registerAgent', agentId, { value: stakeAmount });
      return tx as ethers.TransactionResponse;
    } catch (error: unknown) {
      throw new Error(
        `Failed to register Agent: ${getErrorMessage(error)}`
      );
    }
  }

  /**
   * 获取 Agent 信息
   * Get Agent information by ID
   *
   * @param agentId Agent ID (32-byte hex string)
   * @returns Agent 信息结构 / Agent information
   *
   * @example
   * ```typescript
   * const agentId = '0x' + '01'.repeat(32);
   * const agentInfo = await client.agents.getAgent(agentId);
   * console.log(`Agent Tier: ${agentInfo.tier}`);
   * console.log(`Reputation: ${agentInfo.reputation}`);
   * ```
   */
  public async getAgent(agentId: string): Promise<AgentInfo> {
    const provider = this.client.getProvider();
    if (!provider) {
      throw new Error("Provider not initialized");
    }

    // 验证 Agent ID 格式 / Validate Agent ID format
    this.validateAgentId(agentId);

    const contract = this.getContract();

    try {
      const agentInfo = await contract.getAgent(agentId);
      return {
        agentId: agentInfo.agentId,
        masterWallet: agentInfo.masterWallet,
        tier: agentInfo.tier as AgentTier,
        reputation: BigInt(agentInfo.reputation),
        stakedAmount: BigInt(agentInfo.stakedAmount),
        registeredAt: Number(agentInfo.registeredAt),
        isActive: agentInfo.isActive,
      };
    } catch (error: unknown) {
      throw new Error(
        `Failed to get Agent info: ${getErrorMessage(error)}`
      );
    }
  }

  /**
   * 检查 Agent 是否已注册
   * Check if an Agent is registered
   *
   * @param agentId Agent ID (32-byte hex string)
   * @returns 是否已注册 / Is registered
   */
  public async isRegistered(agentId: string): Promise<boolean> {
    const provider = this.client.getProvider();
    if (!provider) {
      throw new Error("Provider not initialized");
    }

    // 验证 Agent ID 格式 / Validate Agent ID format
    this.validateAgentId(agentId);

    const contract = this.getContract();

    try {
      return await contract.isRegistered(agentId);
    } catch (error: unknown) {
      throw new Error(
        `Failed to check Agent registration: ${getErrorMessage(error)}`
      );
    }
  }

  /**
   * 通过钱包地址获取 Agent 信息
   * Get Agent information by wallet address
   *
   * @param wallet 主钱包地址 / Master wallet address
   * @returns Agent 信息结构 / Agent information
   */
  public async getAgentByWallet(wallet: string): Promise<AgentInfo> {
    const provider = this.client.getProvider();
    if (!provider) {
      throw new Error("Provider not initialized");
    }

    // 验证地址格式 / Validate address format
    if (!ethers.isAddress(wallet)) {
      throw new Error(`Invalid wallet address: ${wallet}`);
    }

    const contract = this.getContract();

    try {
      const agentInfo = await contract.getAgentByWallet(wallet);
      return {
        agentId: agentInfo.agentId,
        masterWallet: agentInfo.masterWallet,
        tier: agentInfo.tier as AgentTier,
        reputation: BigInt(agentInfo.reputation),
        stakedAmount: BigInt(agentInfo.stakedAmount),
        registeredAt: Number(agentInfo.registeredAt),
        isActive: agentInfo.isActive,
      };
    } catch (error: unknown) {
      throw new Error(
        `Failed to get Agent by wallet: ${getErrorMessage(error)}`
      );
    }
  }

  /**
   * 升级 Agent 等级
   * Upgrade Agent tier (requires additional staking)
   *
   * @param agentId Agent ID (32-byte hex string)
   * @param additionalStake 额外质押金额 / Additional stake amount
   * @returns 交易响应 / Transaction response
   *
   * @example
   * ```typescript
   * const agentId = '0x' + '01'.repeat(32);
   * const additionalStake = ethers.parseEther('1500'); // 1500 additional MTC
   * const txResponse = await client.agents.upgradeTier(agentId, additionalStake);
   * const receipt = await txResponse.wait();
   * ```
   */
  public async upgradeTier(
    agentId: string,
    additionalStake: bigint
  ): Promise<ethers.TransactionResponse> {
    const signer = this.client.getSigner();
    if (!signer) {
      throw new Error("Signer not initialized. Cannot upgrade tier.");
    }

    // 验证 Agent ID 和额外质押 / Validate Agent ID and additional stake
    this.validateAgentId(agentId);

    if (additionalStake <= 0n) {
      throw new Error("Additional stake must be greater than zero");
    }

    const contract = this.getContract().connect(signer);

    try {
      const tx = await callMethod(contract, 'upgradeTier', agentId, { value: additionalStake });
      return tx as ethers.TransactionResponse;
    } catch (error: unknown) {
      throw new Error(
        `Failed to upgrade tier: ${getErrorMessage(error)}`
      );
    }
  }

  /**
   * 停用 Agent
   * Deactivate an Agent account
   *
   * @param agentId Agent ID (32-byte hex string)
   * @returns 交易响应 / Transaction response
   */
  public async deactivateAgent(
    agentId: string
  ): Promise<ethers.TransactionResponse> {
    const signer = this.client.getSigner();
    if (!signer) {
      throw new Error("Signer not initialized. Cannot deactivate Agent.");
    }

    // 验证 Agent ID 格式 / Validate Agent ID format
    this.validateAgentId(agentId);

    const contract = this.getContract().connect(signer);

    try {
      const tx = await callMethod(contract, 'deactivateAgent', agentId);
      return tx as ethers.TransactionResponse;
    } catch (error: unknown) {
      throw new Error(
        `Failed to deactivate Agent: ${getErrorMessage(error)}`
      );
    }
  }

  /**
   * 获取已注册 Agent 总数
   * Get total number of registered Agents
   *
   * @returns Agent 总数 / Total Agent count
   */
  /**
   * 列出活跃 Agent / List currently active agents.
   *
   * MVP: returns an empty list. Production wiring requires a contract
   * enumeration helper or off-chain indexer; tracked as L7 follow-up.
   */
  public async getActiveAgents(_limit: number = 50): Promise<AgentInfo[]> {
    return [];
  }

  /**
   * 按 owner 钱包查询 Agent / Find an Agent by its owner wallet.
   *
   * Alias of {@link getAgentByWallet} — kept for L7 command symmetry.
   */
  public async getAgentByOwner(wallet: string): Promise<AgentInfo> {
    return this.getAgentByWallet(wallet);
  }

  public async totalAgents(): Promise<number> {
    const provider = this.client.getProvider();
    if (!provider) {
      throw new Error("Provider not initialized");
    }

    const contract = this.getContract();

    try {
      const total = await contract.totalAgents();
      return Number(total);
    } catch (error: unknown) {
      throw new Error(
        `Failed to get total Agent count: ${getErrorMessage(error)}`
      );
    }
  }

  /**
   * 监听 Agent 注册事件 / Listen for Agent registration events
   *
   * @param callback 回调函数 / Callback function
   * @returns 事件监听器 / Event listener
   */
  public onAgentRegistered(
    callback: (agentId: string, wallet: string, tier: number) => void
  ): (...args: unknown[]) => void {
    const contract = this.getContract();
    const listener = (...args: unknown[]) => {
      const [agentId, wallet, tier] = args as [string, string, number];
      callback(agentId, wallet, Number(tier));
    };

    contract.on("AgentRegistered", listener);
    return listener;
  }

  /**
   * 监听 Agent 等级升级事件 / Listen for Agent tier upgrade events
   *
   * @param callback 回调函数 / Callback function
   * @returns 事件监听器 / Event listener
   */
  public onTierUpgraded(
    callback: (agentId: string, oldTier: number, newTier: number) => void
  ): (...args: unknown[]) => void {
    const contract = this.getContract();
    const listener = (...args: unknown[]) => {
      const [agentId, oldTier, newTier] = args as [string, number, number];
      callback(agentId, Number(oldTier), Number(newTier));
    };

    contract.on("TierUpgraded", listener);
    return listener;
  }

  /**
   * 移除事件监听 / Remove event listener
   *
   * @param eventName 事件名称 / Event name
   * @param listener 监听器 / Listener
   */
  public removeListener(eventName: string, listener: ethers.Listener): void {
    const contract = this.getContract();
    contract.removeListener(eventName, listener);
  }

  /**
   * 验证 Agent ID 格式 / Validate Agent ID format
   * Agent ID 应该是 32 字节的十六进制字符串
   *
   * @param agentId Agent ID
   */
  private validateAgentId(agentId: string): void {
    // 检查是否是有效的 32 字节十六进制字符串
    // Check if it's a valid 32-byte hex string
    if (!/^0x[a-fA-F0-9]{64}$/.test(agentId)) {
      throw new Error(
        "Invalid Agent ID format. Must be a 32-byte hex string (0x...)"
      );
    }
  }
}
