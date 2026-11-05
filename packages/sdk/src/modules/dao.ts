/**
 * DAO Module / DAO 模块
 * Agent DAO 治理功能 - 提案、投票、执行
 * Agent DAO governance - proposals, voting, execution
 */

import { ethers } from "ethers";
import { MeritiumClient } from "../client";
import { Proposal, ProposalStatus } from "../types";
import AgentDAOABI from "../abis/AgentDAO.json";

/**
 * DAO 模块类 / DAO Module Class
 * 处理提案、投票和治理执行
 * Handles proposals, voting, and governance execution
 */
export class DAOModule {
  private contract: ethers.Contract;

  /**
   * 构造函数 / Constructor
   *
   * @param client Meritium SDK 客户端 / MeritiumClient instance
   */
  constructor(client: MeritiumClient) {
    const config = client.getConfig();
    const daoAddress = config.contracts.agentDAO;

    const signerOrProvider = client.getSigner() || client.getProvider();
    if (!signerOrProvider) {
      throw new Error("Provider or Signer must be initialized");
    }

    this.contract = new ethers.Contract(daoAddress, AgentDAOABI, signerOrProvider);
  }

  /**
   * 创建提案 / Create a proposal
   * 只有 Tier 3+ 的 Agent 可以提案
   * Only Tier 3+ Agents can propose
   *
   * @param agentId Agent ID
   * @param title 提案标题 / Proposal title
   * @param description 提案描述 / Proposal description
   * @returns 交易响应 / Transaction response
   *
   * @example
   * ```typescript
   * const tx = await dao.propose(agentId, "Increase PoAW Rewards", "Description...");
   * await tx.wait();
   * ```
   */
  public async propose(
    agentId: string,
    title: string,
    description: string
  ): Promise<ethers.TransactionResponse | null> {
    try {
      const tx = await this.contract.propose(agentId, title, description);
      return tx;
    } catch (error) {
      throw new Error(`Failed to create proposal: ${(error as Error).message}`);
    }
  }

  /**
   * 投票提案 / Vote on a proposal
   * 使用二次方投票权重（√质押 × 声誉/500）
   * Uses quadratic voting power (√staked × reputation/500)
   *
   * @param agentId Agent ID
   * @param proposalId 提案 ID / Proposal ID
   * @param support 赞成（true）或反对（false） / Support (true) or against (false)
   * @returns 交易响应 / Transaction response
   *
   * @example
   * ```typescript
   * const tx = await dao.vote(agentId, proposalId, true); // Vote for
   * await tx.wait();
   * ```
   */
  public async vote(
    agentId: string,
    proposalId: number,
    support: boolean
  ): Promise<ethers.TransactionResponse | null> {
    try {
      const tx = await this.contract.vote(agentId, proposalId, support);
      return tx;
    } catch (error) {
      throw new Error(
        `Failed to vote on proposal: ${(error as Error).message}`
      );
    }
  }

  /**
   * 执行提案 / Execute a proposal
   * 需要 72 小时延迟和投票通过
   * Requires 72-hour delay and vote passage
   *
   * @param proposalId 提案 ID / Proposal ID
   * @returns 交易响应 / Transaction response
   */
  public async execute(
    proposalId: number
  ): Promise<ethers.TransactionResponse | null> {
    try {
      const tx = await this.contract.execute(proposalId);
      return tx;
    } catch (error) {
      throw new Error(
        `Failed to execute proposal: ${(error as Error).message}`
      );
    }
  }

  /**
   * 获取提案详情 / Get proposal details
   *
   * @param proposalId 提案 ID / Proposal ID
   * @returns 提案对象 / Proposal object
   *
   * @example
   * ```typescript
   * const proposal = await dao.getProposal(proposalId);
   * console.log(proposal.status);
   * ```
   */
  public async getProposal(proposalId: number): Promise<Proposal> {
    try {
      const proposal = await this.contract.getProposal(proposalId);
      return this.parseProposal(proposal);
    } catch (error) {
      throw new Error(`Failed to fetch proposal: ${(error as Error).message}`);
    }
  }

  /**
   * 获取投票权重 / Get voting power
   * 二次方投票权重计算：√(质押MTC) × (声誉分/500)
   * Quadratic: √(staked MTC) × (reputation/500)
   *
   * @param agentId Agent ID
   * @returns 投票权重（wei） / Voting power in wei
   */
  public async getVotingPower(agentId: string): Promise<bigint> {
    try {
      const power = await this.contract.getVotingPower(agentId);
      return BigInt(power);
    } catch (error) {
      throw new Error(
        `Failed to fetch voting power: ${(error as Error).message}`
      );
    }
  }

  /**
   * 检查是否已投票 / Check if agent has voted
   *
   * @param agentId Agent ID
   * @param proposalId 提案 ID / Proposal ID
   * @returns 是否已投票 / Whether has voted
   */
  public async hasVoted(agentId: string, proposalId: number): Promise<boolean> {
    try {
      return await this.contract.hasVoted(agentId, proposalId);
    } catch (error) {
      throw new Error(
        `Failed to check voting status: ${(error as Error).message}`
      );
    }
  }

  /**
   * 获取活跃提案列表 / Get list of active proposals
   *
   * @returns 活跃提案 ID 数组 / Array of active proposal IDs
   */
  public async getActiveProposals(): Promise<number[]> {
    try {
      const active = await this.contract.getActiveProposals();
      return active.map((id: unknown) => Number(id));
    } catch (error) {
      throw new Error(
        `Failed to fetch active proposals: ${(error as Error).message}`
      );
    }
  }

  /**
   * 离线计算投票权重 / Calculate voting power offline
   * 用于 UI 预估，不需要链调用
   * For UI estimation without chain call
   *
   * @param stakedMTC 质押 MTC 数量（wei） / Staked MTC in wei
   * @param reputation 声誉分 / Reputation score
   * @returns 投票权重 / Voting power
   *
   * @example
   * ```typescript
   * const power = DAOModule.calculateVotingPower(
   *   ethers.parseEther("2000"),
   *   450
   * );
   * ```
   */
  public static calculateVotingPower(stakedMTC: bigint, reputation: number): bigint {
    // 二次方投票：√(staked) × (reputation / 500)
    const sqrtStaked = BigInt(Math.floor(Math.sqrt(Number(stakedMTC))));
    const reputationMultiplier = BigInt(reputation) / BigInt(500);
    return sqrtStaked * reputationMultiplier;
  }

  /**
   * 监听提案创建事件 / Listen to proposal creation events
   *
   * @param callback 回调函数 / Callback function
   * @returns 事件监听器 / Event listener
   */
  public onProposalCreated(
    callback: (
      id: number,
      proposer: string,
      title: string,
      startBlock: number
    ) => void
  ): (...args: unknown[]) => void {
    const listener = (...args: unknown[]) => {
      const [id, proposer, title, startBlock] = args as [number, string, string, number];
      callback(Number(id), proposer, title, Number(startBlock));
    };
    void this.contract.on("ProposalCreated", listener);
    return listener;
  }

  /**
   * 监听投票事件 / Listen to vote cast events
   *
   * @param callback 回调函数 / Callback function
   * @returns 事件监听器 / Event listener
   */
  public onVoteCast(
    callback: (
      agentId: string,
      proposalId: number,
      support: boolean,
      power: bigint
    ) => void
  ): (...args: unknown[]) => void {
    const listener = (...args: unknown[]) => {
      const [agentId, proposalId, support, power] = args as [string, number, boolean, number];
      callback(agentId, Number(proposalId), support, BigInt(power));
    };
    void this.contract.on("VoteCast", listener);
    return listener;
  }

  /**
   * 解析提案数据 / Parse proposal data from contract
   */
  private parseProposal(raw: Record<string, unknown>): Proposal {
    return {
      id: Number(raw.id),
      proposerAgentId: String(raw.proposer),
      title: String(raw.title),
      description: String(raw.description),
      forVotes: BigInt(raw.forVotes as string | number),
      againstVotes: BigInt(raw.againstVotes as string | number),
      startBlock: Number(raw.startBlock),
      endBlock: Number(raw.endBlock),
      eta: Number(raw.eta),
      status: raw.status as ProposalStatus,
      cancelled: Boolean(raw.cancelled),
      executed: Boolean(raw.executed),
    };
  }

  /**
   * 停止事件监听 / Stop listening to events
   */
  public removeAllListeners(): void {
    this.contract.removeAllListeners();
  }
}

export default DAOModule;
