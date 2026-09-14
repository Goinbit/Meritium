/**
 * DAO 治理命令实现
 * DAO Governance Commands Implementation
 */

import { MeritiumWallet } from '../wallet';
import { MeritiumClient, ProposalStatus } from '@meritium/sdk';
import { CommandResult, CommandSchemas, ValidationError } from '../types';
import * as Formatter from '../utils/formatter';

/**
 * dao:propose - 发起提案
 * Create a governance proposal (Tier 3+ only)
 */
export async function propose(
  wallet: MeritiumWallet,
  client: MeritiumClient,
  args: Record<string, any>
): Promise<CommandResult> {
  try {
    const validationResult = CommandSchemas.daoPropose.safeParse(args);
    if (!validationResult.success) {
      throw new ValidationError('Invalid parameters', {
        errors: validationResult.error.errors,
      });
    }

    const agent = wallet.getAgentIdentity();
    if (!agent || agent.tier < 3) {
      throw new ValidationError(
        'Only Tier 3+ agents can propose governance proposals'
      );
    }

    const { title, description, proposalType } = validationResult.data;

    // Call SDK to create proposal
    const txResponse = await client.dao.propose(agent.agentId, title, description);
    if (!txResponse) {
      throw new Error('Failed to create proposal');
    }

    const receipt = await txResponse.wait();
    if (!receipt) {
      throw new Error('Transaction failed - no receipt received');
    }

    // Extract proposalId from transaction receipt events
    const contract = client.getContract('AgentDAO');
    let proposalId = 0;
    if (receipt && receipt.logs) {
      for (const log of receipt.logs) {
        try {
          const parsed = contract?.interface.parseLog({ topics: [...log.topics], data: log.data });
          if (parsed && parsed.name === 'ProposalCreated') {
            proposalId = Number(parsed.args.proposalId);
            break;
          }
        } catch {
          continue;
        }
      }
    }
    // Fallback: use proposal count as ID
    if (proposalId === 0) {
      try {
        proposalId = Number(await contract?.getProposalCount());
      } catch {
        proposalId = Date.now(); // Last resort
      }
    }

    return {
      success: true,
      command: 'dao:propose',
      data: {
        proposalId,
        title,
        proposalType,
        status: 'pending',
        createdAt: Formatter.formatTimestamp(Math.floor(Date.now() / 1000)),
        txHash: receipt.hash,
      },
      message: `Proposal created: ${title}. Voting starts after voting delay.`,
      timestamp: Math.floor(Date.now() / 1000),
    };
  } catch (error) {
    throw error;
  }
}

/**
 * dao:vote - 对提案投票
 * Vote on a proposal (shows voting power)
 */
export async function vote(
  wallet: MeritiumWallet,
  client: MeritiumClient,
  args: Record<string, any>
): Promise<CommandResult> {
  try {
    const validationResult = CommandSchemas.daoVote.safeParse(args);
    if (!validationResult.success) {
      throw new ValidationError('Invalid parameters', {
        errors: validationResult.error.errors,
      });
    }

    const { proposalId, support } = validationResult.data;
    const agent = wallet.getAgentIdentity();

    if (!agent) {
      throw new ValidationError('Must be registered as an agent to vote');
    }

    // 计算投票权重 / Calculate voting power: sqrt(staked) × (reputation/500)
    const stakedSqrt = Math.sqrt(Number(agent.staked) / 10 ** 18);
    const reputationMultiplier = agent.reputation / 500;
    const votingPower = stakedSqrt * reputationMultiplier;

    // Call SDK to vote — proposalId arrives as a string from CLI args,
    // but DAOModule.vote takes a numeric ID.
    // `support` arrives as a string ("yes"/"no") from CLI; SDK takes bool.
    const txResponse = await client.dao.vote(
      agent.agentId,
      Number(proposalId),
      String(support).toLowerCase() === 'yes' || String(support).toLowerCase() === 'true'
    );
    if (!txResponse) {
      throw new Error('Failed to vote');
    }

    const receipt = await txResponse.wait();
    if (!receipt) {
      throw new Error('Transaction failed - no receipt received');
    }

    return {
      success: true,
      command: 'dao:vote',
      data: {
        proposalId,
        vote: support ? 'for' : 'against',
        votingPower: votingPower.toFixed(2),
        tier: Formatter.formatTier(agent.tier),
        reputation: agent.reputation,
        txHash: receipt.hash,
      },
      message: `Vote cast: ${support ? 'FOR' : 'AGAINST'} with voting power ${votingPower.toFixed(2)}`,
      timestamp: Math.floor(Date.now() / 1000),
    };
  } catch (error) {
    throw error;
  }
}

/**
 * dao:list - 列出活跃提案
 * List active proposals
 */
export async function listProposals(
  client: MeritiumClient,
  args: Record<string, any>
): Promise<CommandResult> {
  try {
    const status = args.status || 'active'; // active | pending | passed | failed
    const page = args.page || 1;
    const pageSize = args.pageSize || 20;

    // Calculate pagination
    const offset = (page - 1) * pageSize;
    const limit = pageSize;

    // Query proposals using contract interface
    let proposals: any[] = [];
    const contract = client.getContract('AgentDAO');
    if (contract) {
      try {
        const proposalCount = await contract.getProposalCount();
        const total = Number(proposalCount);
        const start = Math.max(0, total - offset - limit);
        const end = Math.max(0, total - offset);

        for (let i = start; i < end; i++) {
          try {
            const proposal = await contract.getProposal(i + 1); // 1-indexed
            proposals.push({
              id: i + 1,
              title: proposal.title || `Proposal #${i + 1}`,
              proposer: proposal.proposer,
              forVotes: proposal.forVotes?.toString() ?? '0',
              againstVotes: proposal.againstVotes?.toString() ?? '0',
              status: proposal.executed ? 'Executed' : proposal.queued ? 'Queued' : 'Active',
            });
          } catch {
            continue;
          }
        }
      } catch {
        // Fallback: query events
        const filter = contract?.filters?.ProposalCreated?.();
        if (filter) {
          const events = await contract.queryFilter(filter, -100000);
          proposals = events.slice(offset, offset + limit).map((e: any) => ({
            id: Number(e.args?.proposalId ?? 0),
            title: e.args?.description || 'Untitled',
            proposer: e.args?.proposer,
            status: 'Created',
          }));
        }
      }
    }

    return {
      success: true,
      command: 'dao:list',
      data: {
        page,
        pageSize,
        total: proposals.length,
        proposals: proposals.map((p) => ({
          id: p.id,
          title: p.title,
          proposalType: p.type,
          status: p.status,
          forVotes: Formatter.formatMTC(p.forVotes),
          againstVotes: Formatter.formatMTC(p.againstVotes),
        })),
      },
      message: `Found ${proposals.length} proposals with status '${status}'`,
      timestamp: Math.floor(Date.now() / 1000),
    };
  } catch (error) {
    throw error;
  }
}

/**
 * dao:detail - 提案详情
 * Get proposal details with voting progress and time lock countdown
 */
export async function getProposalDetail(
  client: MeritiumClient,
  args: Record<string, any>
): Promise<CommandResult> {
  try {
    const proposalId = args.proposalId;

    if (!proposalId) {
      throw new ValidationError('proposalId is required');
    }

    // Call SDK to fetch proposal details
    const proposal = await client.dao.getProposal(proposalId);

    const now = Math.floor(Date.now() / 1000);

    return {
      success: true,
      command: 'dao:detail',
      data: {
        proposalId,
        title: proposal.title,
        description: proposal.description,
        proposalType: proposal.proposalType,
        // proposer is optional on the SDK Proposal type; fall back to the
        // canonical proposerAgentId so the formatter always sees a string.
        proposer: Formatter.formatAddress(proposal.proposer ?? proposal.proposerAgentId),
        status: proposal.status,
        forVotes: Formatter.formatMTC(proposal.forVotes),
        againstVotes: Formatter.formatMTC(proposal.againstVotes),
        totalVotes: Formatter.formatMTC(proposal.forVotes + proposal.againstVotes),
        votingPercentage: proposal.forVotes > 0n
          ? ((Number(proposal.forVotes) / Number(proposal.forVotes + proposal.againstVotes)) * 100).toFixed(2) + '%'
          : '0%',
        quorumMet: proposal.quorumMet,
        endBlock: Formatter.formatTimestamp(proposal.endBlock),
        timeLockCountdown: `${Math.max(0, Math.floor((proposal.endBlock - now) / 3600))} hours remaining`,
        canExecute: proposal.status === ProposalStatus.Succeeded && now > proposal.endBlock + 259200, // 72 hours
        executionDelay: 'Requires 72-hour time lock after passage',
      },
      message: 'Proposal details retrieved',
      timestamp: Math.floor(Date.now() / 1000),
    };
  } catch (error) {
    throw error;
  }
}

/**
 * dao:execute - 执行已通过的提案
 * Execute a passed proposal (after time lock delay)
 */
export async function executeProposal(
  _wallet: MeritiumWallet,
  client: MeritiumClient,
  args: Record<string, any>
): Promise<CommandResult> {
  try {
    const proposalId = args.proposalId;

    if (!proposalId) {
      throw new ValidationError('proposalId is required');
    }

    // Verify proposal is ready for execution
    const proposal = await client.dao.getProposal(proposalId);

    const now = Math.floor(Date.now() / 1000);
    const timeLockExpired = now > proposal.endBlock + 259200; // 72 hours after voting ends

    if (!timeLockExpired) {
      throw new ValidationError(
        `Time lock not expired. Voting ends in ${Math.floor((proposal.endBlock - now) / 3600)} hours`
      );
    }

    if (proposal.status !== ProposalStatus.Succeeded) {
      throw new ValidationError(`Proposal status is '${proposal.status}', cannot execute`);
    }

    // Call SDK to execute proposal
    const txResponse = await client.dao.execute(proposalId);
    if (!txResponse) {
      throw new Error('Failed to execute proposal');
    }

    const receipt = await txResponse.wait();
    if (!receipt) {
      throw new Error('Transaction failed - no receipt received');
    }

    return {
      success: true,
      command: 'dao:execute',
      data: {
        proposalId,
        status: 'executed',
        txHash: receipt.hash,
        effectiveAt: Formatter.formatTimestamp(Math.floor(Date.now() / 1000)),
      },
      message: 'Proposal executed successfully',
      timestamp: Math.floor(Date.now() / 1000),
    };
  } catch (error) {
    throw error;
  }
}
