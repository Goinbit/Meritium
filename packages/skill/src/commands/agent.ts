/**
 * Agent 命令实现
 * Agent Commands Implementation
 */

import { MeritiumWallet } from '../wallet';
import { MeritiumClient } from '@meritium/sdk';
import { CommandResult, CommandSchemas, ValidationError } from '../types';
import * as Formatter from '../utils/formatter';

/**
 * agent:register - 注册 Agent
 * Register as an Agent with specified tier and staking amount
 */
export async function registerAgent(
  _wallet: MeritiumWallet,
  client: MeritiumClient,
  args: Record<string, any>
): Promise<CommandResult> {
  try {
    const validationResult = CommandSchemas.agentRegister.safeParse(args);
    if (!validationResult.success) {
      throw new ValidationError('Invalid parameters', {
        errors: validationResult.error.errors,
      });
    }

    const { tier, amount } = validationResult.data;

    // Generate unique agent ID
    const agentId = '0x' + Array.from(crypto.getRandomValues(new Uint8Array(32)))
      .map(b => b.toString(16).padStart(2, '0'))
      .join('');

    const stakeAmount = BigInt(amount) * BigInt(10 ** 18);

    // Call SDK to register agent on-chain
    const txResponse = await client.agents.registerAgent(agentId, stakeAmount);
    const receipt = await txResponse.wait();

    if (!receipt) {
      throw new Error('Transaction failed - no receipt received');
    }

    return {
      success: true,
      command: 'agent:register',
      data: {
        agentId,
        tier: Formatter.formatTier(tier),
        staked: amount,
        formattedStaked: Formatter.formatMTC(stakeAmount),
        status: 'active',
        txHash: receipt.hash,
      },
      message: `Agent registered: ${Formatter.formatTier(tier)} with ${Formatter.formatMTC(stakeAmount)} staked`,
      timestamp: Math.floor(Date.now() / 1000),
    };
  } catch (error) {
    throw error;
  }
}

/**
 * agent:info - 查询 Agent 详情
 * Query agent information
 */
export async function getAgentInfo(
  wallet: MeritiumWallet,
  _client: MeritiumClient,
  _args: Record<string, any>
): Promise<CommandResult> {
  try {
    const agent = wallet.getAgentIdentity();

    if (!agent) {
      throw new ValidationError('No agent registered for this wallet');
    }

    return {
      success: true,
      command: 'agent:info',
      data: {
        agentId: agent.agentId,
        tier: Formatter.formatTier(agent.tier),
        reputation: agent.reputation,
        staked: agent.staked.toString(),
        formattedStaked: Formatter.formatMTC(agent.staked),
        status: agent.status,
        createdAt: Formatter.formatTimestamp(agent.createdAt),
      },
      message: `Agent ${agent.agentId}: ${Formatter.formatTier(agent.tier)} | Reputation: ${agent.reputation} | Staked: ${Formatter.formatMTC(agent.staked)}`,
      timestamp: Math.floor(Date.now() / 1000),
    };
  } catch (error) {
    throw error;
  }
}

/**
 * agent:upgrade - 升级 Agent 等级
 * Upgrade agent to a higher tier
 */
export async function upgradeAgent(
  wallet: MeritiumWallet,
  client: MeritiumClient,
  args: Record<string, any>
): Promise<CommandResult> {
  try {
    const newTier = args.newTier;

    if (!newTier || newTier < 1 || newTier > 4) {
      throw new ValidationError('Invalid tier (must be 1-4)');
    }

    const agent = wallet.getAgentIdentity();
    if (!agent) {
      throw new ValidationError('No agent registered for this wallet');
    }

    // Calculate additional stake required for tier upgrade
    const tierStakeRequirements: { [key: number]: bigint } = {
      1: BigInt(500) * BigInt(10 ** 18),
      2: BigInt(2000) * BigInt(10 ** 18),
      3: BigInt(5000) * BigInt(10 ** 18),
      4: BigInt(15000) * BigInt(10 ** 18),
    };

    const currentStakeRequired = tierStakeRequirements[agent.tier];
    const newStakeRequired = tierStakeRequirements[newTier];
    const additionalStake = newStakeRequired - currentStakeRequired;

    if (additionalStake <= 0n) {
      throw new ValidationError('Cannot downgrade tier');
    }

    // Call SDK to upgrade tier
    const txResponse = await client.agents.upgradeTier(agent.agentId, additionalStake);
    const receipt = await txResponse.wait();

    if (!receipt) {
      throw new Error('Transaction failed - no receipt received');
    }

    return {
      success: true,
      command: 'agent:upgrade',
      data: {
        agentId: agent.agentId,
        newTier: Formatter.formatTier(newTier),
        additionalStake: Formatter.formatMTC(additionalStake),
        status: 'upgraded',
        txHash: receipt.hash,
      },
      message: `Agent upgraded to ${Formatter.formatTier(newTier)} (additional stake: ${Formatter.formatMTC(additionalStake)})`,
      timestamp: Math.floor(Date.now() / 1000),
    };
  } catch (error) {
    throw error;
  }
}

/**
 * agent:deactivate - 停用 Agent
 * Deactivate agent and withdraw staked MTC
 */
export async function deactivateAgent(
  wallet: MeritiumWallet,
  client: MeritiumClient,
  _args: Record<string, any>
): Promise<CommandResult> {
  try {
    const agent = wallet.getAgentIdentity();

    if (!agent) {
      throw new ValidationError('No agent registered for this wallet');
    }

    // Call SDK to deactivate agent
    const txResponse = await client.agents.deactivateAgent(agent.agentId);
    const receipt = await txResponse.wait();

    if (!receipt) {
      throw new Error('Transaction failed - no receipt received');
    }

    return {
      success: true,
      command: 'agent:deactivate',
      data: {
        agentId: agent.agentId,
        status: 'inactive',
        stakedWithdrawn: Formatter.formatMTC(agent.staked),
        txHash: receipt.hash,
      },
      message: `Agent deactivated. ${Formatter.formatMTC(agent.staked)} MTC will be returned.`,
      timestamp: Math.floor(Date.now() / 1000),
    };
  } catch (error) {
    throw error;
  }
}

/**
 * agent:list - 列出所有活跃 Agent
 * List all active agents (paginated)
 */
export async function listAgents(
  client: MeritiumClient,
  args: Record<string, any>
): Promise<CommandResult> {
  try {
    const page = args.page || 1;
    const pageSize = args.pageSize || 20;

    // Get total agent count
    const totalCount = await client.agents.totalAgents();

    // Calculate pagination
    const offset = (page - 1) * pageSize;
    const limit = pageSize;

    // Query agents using SDK contract interface
    let agents: any[] = [];

    const contract = client.getContract('AgentRegistry');
    if (contract) {
      try {
        // Use getActiveAgentIds from the contract with pagination
        const agentIds = await contract.getActiveAgentIds(offset, limit);
        agents = await Promise.all(
          agentIds.map(async (id: string) => {
            try {
              const info = await client.agents.getAgent(id);
              // info already carries agentId; spread takes precedence so the
              // explicit `agentId: id` here would be overwritten — drop it.
              return { ...info, agentId: id };
            } catch {
              return null;
            }
          })
        );
        agents = agents.filter(Boolean);
      } catch {
        // Fallback: query AgentRegistered events
        const filter = contract.filters?.AgentRegistered?.();
        if (filter) {
          const events = await contract.queryFilter(filter, -50000);
          agents = events.slice(offset, offset + limit).map((e: any) => ({
            agentId: e.args?.agentId,
            wallet: e.args?.wallet,
            tier: Number(e.args?.tier ?? 1),
            stakedAmount: e.args?.stakedAmount?.toString() ?? '0',
          }));
        }
      }
    }

    return {
      success: true,
      command: 'agent:list',
      data: {
        page,
        pageSize,
        total: totalCount,
        agents: agents.map((a) => ({
          agentId: a.agentId,
          tier: Formatter.formatTier(a.tier),
          reputation: Number(a.reputation),
          staked: Formatter.formatMTC(a.stakedAmount || a.staked),
          status: a.isActive ? 'active' : 'inactive',
        })),
      },
      message: `Found ${agents.length} agents on page ${page} (${totalCount} total)`,
      timestamp: Math.floor(Date.now() / 1000),
    };
  } catch (error) {
    throw error;
  }
}
