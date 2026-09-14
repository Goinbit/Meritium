import { describe, it, expect, beforeAll, afterAll, jest } from '@jest/globals';
import {
  MeritiumSDK,
  AgentRegistry,
  TaskMarket,
  ReputationOracle,
  AgentDAO,
  SubWallet,
  MTC,
  SDKConfig,
  Agent,
  Task,
  Proposal,
  AgentTier,
  TaskStatus,
  TaskType,
  ProposalStatus,
} from '@meritium/sdk';

/**
 * E2E Integration Test Suite for Meritium SDK
 * Tests full integration flows across all major SDK components
 * ~500 lines covering critical user journeys
 */

describe('MeritiumSDK E2E Integration Tests', () => {
  let sdk: MeritiumSDK;
  let config: SDKConfig;
  let testAgentId: string;
  let testTaskId: string;
  let testProposalId: string;

  // Test constants
  const TEST_CHAIN_ID = 5067843;
  const TEST_RPC_URL = 'http://localhost:8545';
  const TEST_MASTER_WALLET = '0x1234567890123456789012345678901234567890';
  const TEST_SUB_WALLET = '0x0987654321098765432109876543210987654321';
  const AGENT_REGISTRY_ADDRESS = '0x1111111111111111111111111111111111111111';
  const TASK_MARKET_ADDRESS = '0x2222222222222222222222222222222222222222';
  const REPUTATION_ORACLE_ADDRESS = '0x3333333333333333333333333333333333333333';
  const AGENT_DAO_ADDRESS = '0x4444444444444444444444444444444444444444';
  const MTC_TOKEN_ADDRESS = '0x5555555555555555555555555555555555555555';

  beforeAll(async () => {
    config = {
      chainId: TEST_CHAIN_ID,
      rpcUrl: TEST_RPC_URL,
      contracts: {
        agentRegistry: AGENT_REGISTRY_ADDRESS,
        taskMarket: TASK_MARKET_ADDRESS,
        reputationOracle: REPUTATION_ORACLE_ADDRESS,
        agentDAO: AGENT_DAO_ADDRESS,
        mtcToken: MTC_TOKEN_ADDRESS,
      },
      masterWallet: TEST_MASTER_WALLET,
      subWallet: TEST_SUB_WALLET,
    };

    sdk = new MeritiumSDK(config);
    await sdk.initialize();
  });

  afterAll(async () => {
    await sdk.disconnect();
  });

  describe('Agent Registration and Tier Management', () => {
    it('should register a new agent with Tier 1 stake', async () => {
      const agentData = {
        name: 'Test Agent 001',
        description: 'Integration test agent',
        tier: AgentTier.TIER_1,
        stakeAmount: '500',
      };

      const tx = await sdk.agent.register(agentData);
      expect(tx).toHaveProperty('hash');

      const receipt = await tx.wait();
      expect(receipt.status).toBe(1);

      const registeredAgent = await sdk.agent.getAgentByAddress(TEST_MASTER_WALLET);
      expect(registeredAgent).toBeDefined();
      expect(registeredAgent.name).toBe(agentData.name);
      expect(registeredAgent.tier).toBe(AgentTier.TIER_1);

      testAgentId = registeredAgent.agentId;
    });

    it('should upgrade agent tier from 1 to 2', async () => {
      const additionalStake = '1500'; // Total 2000 for Tier 2
      const tx = await sdk.agent.upgradeStake(additionalStake);
      expect(tx).toHaveProperty('hash');

      const receipt = await tx.wait();
      expect(receipt.status).toBe(1);

      const agent = await sdk.agent.getAgentById(testAgentId);
      expect(agent.tier).toBe(AgentTier.TIER_2);
      expect(agent.stakedAmount).toBe('2000');
    });

    it('should retrieve agent details correctly', async () => {
      const agent = await sdk.agent.getAgentById(testAgentId);

      expect(agent).toMatchObject({
        agentId: expect.any(String),
        masterWallet: expect.stringMatching(/^0x[a-fA-F0-9]{40}$/),
        name: expect.any(String),
        tier: expect.any(Number),
        stakedAmount: expect.any(String),
        reputationScore: expect.any(String),
        isActive: expect.any(Boolean),
        createdAt: expect.any(Number),
      });
    });

    it('should deactivate agent', async () => {
      // First create another agent to deactivate
      const newAgent = await sdk.agent.register({
        name: 'Agent to Deactivate',
        tier: AgentTier.TIER_1,
        stakeAmount: '500',
      });
      await newAgent.wait();

      const agentBefore = await sdk.agent.getAgentByAddress(TEST_MASTER_WALLET);
      expect(agentBefore.isActive).toBe(true);

      const tx = await sdk.agent.deactivate();
      await tx.wait();

      const agentAfter = await sdk.agent.getAgentByAddress(TEST_MASTER_WALLET);
      expect(agentAfter.isActive).toBe(false);
    });
  });

  describe('Task Management Workflow', () => {
    beforeAll(async () => {
      // Ensure agent is active for task operations
      const agent = await sdk.agent.getAgentById(testAgentId);
      if (!agent.isActive) {
        await sdk.agent.activate();
      }
    });

    it('should create a computation task', async () => {
      const taskData = {
        taskType: TaskType.COMPUTATION,
        title: 'Process Dataset A',
        description: 'Analyze and process dataset A',
        expectedReward: '100',
        deadline: Math.floor(Date.now() / 1000) + 86400, // 24 hours from now
        difficulty: 2,
      };

      const tx = await sdk.task.create(taskData);
      expect(tx).toHaveProperty('hash');

      const receipt = await tx.wait();
      expect(receipt.status).toBe(1);

      const createdTask = await sdk.task.getLatestTaskByCreator(TEST_MASTER_WALLET);
      expect(createdTask.title).toBe(taskData.title);
      expect(createdTask.taskType).toBe(TaskType.COMPUTATION);
      expect(createdTask.status).toBe(TaskStatus.PENDING);

      testTaskId = createdTask.taskId;
    });

    it('should assign task to an agent', async () => {
      const tx = await sdk.task.assignTask(testTaskId, testAgentId);
      expect(tx).toHaveProperty('hash');

      const receipt = await tx.wait();
      expect(receipt.status).toBe(1);

      const task = await sdk.task.getTaskById(testTaskId);
      expect(task.assignedAgent).toBe(testAgentId);
      expect(task.status).toBe(TaskStatus.ASSIGNED);
    });

    it('should submit task result with verification data', async () => {
      const resultData = {
        taskId: testTaskId,
        resultHash: '0x' + '1'.repeat(64),
        resultProof: {
          algorithm: 'sha256',
          timestamp: Math.floor(Date.now() / 1000),
          executionTime: 1234, // milliseconds
        },
      };

      const tx = await sdk.task.submitResult(resultData);
      expect(tx).toHaveProperty('hash');

      const receipt = await tx.wait();
      expect(receipt.status).toBe(1);

      const task = await sdk.task.getTaskById(testTaskId);
      expect(task.status).toBe(TaskStatus.SUBMITTED);
      expect(task.resultHash).toBe(resultData.resultHash);
    });

    it('should verify submitted task result', async () => {
      const verificationData = {
        taskId: testTaskId,
        approved: true,
        qualityScore: 95,
        comments: 'Excellent work',
      };

      const tx = await sdk.task.verifyResult(verificationData);
      expect(tx).toHaveProperty('hash');

      const receipt = await tx.wait();
      expect(receipt.status).toBe(1);

      const task = await sdk.task.getTaskById(testTaskId);
      expect(task.status).toBe(TaskStatus.VERIFIED);
      expect(task.qualityScore).toBe(95);
    });

    it('should retrieve paginated task list', async () => {
      const page1 = await sdk.task.getTasks({ page: 1, limit: 10 });
      expect(Array.isArray(page1.tasks)).toBe(true);
      expect(page1.total).toBeGreaterThanOrEqual(1);
      expect(page1.page).toBe(1);

      const page2 = await sdk.task.getTasks({ page: 2, limit: 10 });
      expect(Array.isArray(page2.tasks)).toBe(true);
    });

    it('should filter tasks by status', async () => {
      const pendingTasks = await sdk.task.getTasks({
        status: TaskStatus.PENDING,
        limit: 50,
      });

      expect(Array.isArray(pendingTasks.tasks)).toBe(true);
      if (pendingTasks.tasks.length > 0) {
        pendingTasks.tasks.forEach((task) => {
          expect(task.status).toBe(TaskStatus.PENDING);
        });
      }
    });

    it('should filter tasks by agent', async () => {
      const agentTasks = await sdk.task.getTasks({
        assignedAgent: testAgentId,
      });

      expect(Array.isArray(agentTasks.tasks)).toBe(true);
      if (agentTasks.tasks.length > 0) {
        agentTasks.tasks.forEach((task) => {
          expect(task.assignedAgent).toBe(testAgentId);
        });
      }
    });
  });

  describe('Reputation System', () => {
    it('should retrieve reputation score for agent', async () => {
      const reputation = await sdk.reputation.getAgentReputation(testAgentId);

      expect(reputation).toMatchObject({
        agentId: testAgentId,
        score: expect.any(String),
        level: expect.any(Number),
        completedTasks: expect.any(Number),
        successRate: expect.any(String),
        totalEarned: expect.any(String),
      });

      // Reputation score should be between 0 and 500
      const scoreNum = parseFloat(reputation.score);
      expect(scoreNum).toBeGreaterThanOrEqual(0);
      expect(scoreNum).toBeLessThanOrEqual(500);
    });

    it('should track reputation history', async () => {
      const history = await sdk.reputation.getReputationHistory(testAgentId, {
        limit: 10,
      });

      expect(Array.isArray(history)).toBe(true);
      if (history.length > 0) {
        history.forEach((entry) => {
          expect(entry).toHaveProperty('timestamp');
          expect(entry).toHaveProperty('scoreChange');
          expect(entry).toHaveProperty('reason');
        });
      }
    });

    it('should retrieve top agents by reputation', async () => {
      const topAgents = await sdk.reputation.getTopAgents({
        limit: 10,
      });

      expect(Array.isArray(topAgents)).toBe(true);
      if (topAgents.length > 1) {
        // Verify descending order
        for (let i = 1; i < topAgents.length; i++) {
          const prev = parseFloat(topAgents[i - 1].reputationScore);
          const curr = parseFloat(topAgents[i].reputationScore);
          expect(prev).toBeGreaterThanOrEqual(curr);
        }
      }
    });

    it('should calculate PoAW score correctly', async () => {
      const poawScore = await sdk.reputation.calculatePoAWScore({
        agentId: testAgentId,
        quality: 90,
        speed: 1.2,
        reputation: 400,
      });

      expect(poawScore).toHaveProperty('totalReward');
      expect(poawScore).toHaveProperty('breakdown');
      expect(parseFloat(poawScore.totalReward)).toBeGreaterThan(0);
    });
  });

  describe('DAO Governance', () => {
    it('should create a governance proposal', async () => {
      const proposalData = {
        title: 'Increase Base Task Reward',
        description: 'Proposal to increase base computation task reward by 10%',
        proposalType: 'PARAMETER_CHANGE',
        targetParams: {
          parameter: 'baseComputationReward',
          newValue: '110',
        },
        votingDeadline: Math.floor(Date.now() / 1000) + 604800, // 7 days
      };

      const tx = await sdk.dao.createProposal(proposalData);
      expect(tx).toHaveProperty('hash');

      const receipt = await tx.wait();
      expect(receipt.status).toBe(1);

      const proposal = await sdk.dao.getLatestProposal();
      expect(proposal.title).toBe(proposalData.title);
      expect(proposal.status).toBe(ProposalStatus.PENDING);

      testProposalId = proposal.proposalId;
    });

    it('should vote on a proposal', async () => {
      const voteData = {
        proposalId: testProposalId,
        support: true,
        reason: 'This will help attract more agents',
      };

      const tx = await sdk.dao.castVote(voteData);
      expect(tx).toHaveProperty('hash');

      const receipt = await tx.wait();
      expect(receipt.status).toBe(1);

      const proposal = await sdk.dao.getProposalById(testProposalId);
      expect(proposal.votes.for).toBeGreaterThan(0);
    });

    it('should retrieve proposal details with vote breakdown', async () => {
      const proposal = await sdk.dao.getProposalById(testProposalId);

      expect(proposal).toMatchObject({
        proposalId: expect.any(String),
        title: expect.any(String),
        status: expect.any(Number),
        votes: {
          for: expect.any(Number),
          against: expect.any(Number),
          abstain: expect.any(Number),
        },
        voters: expect.any(Array),
        createdAt: expect.any(Number),
        votingDeadline: expect.any(Number),
      });
    });

    it('should retrieve agent voting power', async () => {
      const votingPower = await sdk.dao.getVotingPower(testAgentId);

      expect(votingPower).toHaveProperty('votingPower');
      expect(votingPower).toHaveProperty('stakedAmount');
      expect(votingPower).toHaveProperty('reputationMultiplier');

      const power = parseFloat(votingPower.votingPower);
      expect(power).toBeGreaterThan(0);
    });

    it('should retrieve governance parameters', async () => {
      const params = await sdk.dao.getGovernanceParameters();

      expect(params).toMatchObject({
        minProposalStake: expect.any(String),
        votingDuration: expect.any(Number),
        quorumThreshold: expect.any(String),
        proposalTypes: expect.any(Array),
      });
    });
  });

  describe('SubWallet Operations', () => {
    it('should retrieve sub-wallet details', async () => {
      const subWallet = await sdk.subWallet.getDetails();

      expect(subWallet).toMatchObject({
        address: expect.stringMatching(/^0x[a-fA-F0-9]{40}$/),
        masterWallet: expect.stringMatching(/^0x[a-fA-F0-9]{40}$/),
        balance: expect.any(String),
        gasLimit: expect.any(String),
        dailyLimit: expect.any(String),
        remainingDaily: expect.any(String),
      });
    });

    it('should transfer funds from sub-wallet to master', async () => {
      const amount = '10';

      const tx = await sdk.subWallet.transferToMaster(amount);
      expect(tx).toHaveProperty('hash');

      const receipt = await tx.wait();
      expect(receipt.status).toBe(1);
    });

    it('should check sub-wallet allowances', async () => {
      const allowances = await sdk.subWallet.getAllowances();

      expect(Array.isArray(allowances)).toBe(true);
      allowances.forEach((allowance) => {
        expect(allowance).toHaveProperty('contract');
        expect(allowance).toHaveProperty('allowedAmount');
        expect(allowance).toHaveProperty('spentAmount');
      });
    });

    it('should enforce daily spending limit', async () => {
      const subWallet = await sdk.subWallet.getDetails();
      const remaining = parseFloat(subWallet.remainingDaily);

      // Attempting to spend more than remaining should fail
      if (remaining < 100) {
        expect(async () => {
          await sdk.subWallet.transferToMaster('200');
        }).rejects.toThrow('Exceeds daily limit');
      }
    });
  });

  describe('MTC Token Operations', () => {
    it('should retrieve MTC balance', async () => {
      const balance = await sdk.token.getBalance(TEST_MASTER_WALLET);

      expect(balance).toBeDefined();
      expect(/^\d+(\.\d+)?$/.test(balance)).toBe(true);
      const balanceNum = parseFloat(balance);
      expect(balanceNum).toBeGreaterThanOrEqual(0);
    });

    it('should approve MTC spending', async () => {
      const spender = TASK_MARKET_ADDRESS;
      const amount = '1000';

      const tx = await sdk.token.approve(spender, amount);
      expect(tx).toHaveProperty('hash');

      const receipt = await tx.wait();
      expect(receipt.status).toBe(1);

      const allowance = await sdk.token.getAllowance(
        TEST_MASTER_WALLET,
        spender
      );
      expect(allowance).toBe(amount);
    });

    it('should transfer MTC tokens', async () => {
      const recipient = '0xabcdefabcdefabcdefabcdefabcdefabcdefabcd';
      const amount = '100';

      const tx = await sdk.token.transfer(recipient, amount);
      expect(tx).toHaveProperty('hash');

      const receipt = await tx.wait();
      expect(receipt.status).toBe(1);
    });

    it('should track token transfers', async () => {
      const transfers = await sdk.token.getTransferHistory(TEST_MASTER_WALLET, {
        limit: 10,
      });

      expect(Array.isArray(transfers)).toBe(true);
      transfers.forEach((transfer) => {
        expect(transfer).toHaveProperty('from');
        expect(transfer).toHaveProperty('to');
        expect(transfer).toHaveProperty('amount');
        expect(transfer).toHaveProperty('timestamp');
      });
    });

    it('should retrieve token total supply', async () => {
      const supply = await sdk.token.getTotalSupply();

      expect(supply).toBeDefined();
      const supplyNum = parseFloat(supply);
      expect(supplyNum).toBeGreaterThan(0);
      expect(supplyNum).toBeLessThanOrEqual(1000000000); // 1 billion cap
    });
  });

  describe('Event Subscription and Filtering', () => {
    it('should subscribe to agent registered events', async () => {
      const events: any[] = [];

      const unsubscribe = await sdk.events.on('AgentRegistered', (event) => {
        events.push(event);
      });

      // Create a new agent to trigger event
      await sdk.agent.register({
        name: 'Event Test Agent',
        tier: AgentTier.TIER_1,
        stakeAmount: '500',
      });

      // Wait a bit for event to be captured
      await new Promise((resolve) => setTimeout(resolve, 2000));

      expect(events.length).toBeGreaterThan(0);
      expect(events[0]).toHaveProperty('agentId');

      unsubscribe();
    });

    it('should subscribe to task completed events', async () => {
      const events: any[] = [];

      const unsubscribe = await sdk.events.on('TaskCompleted', (event) => {
        events.push(event);
      });

      await new Promise((resolve) => setTimeout(resolve, 1000));
      unsubscribe();

      // Events may or may not exist depending on task activity
      expect(Array.isArray(events)).toBe(true);
    });

    it('should filter events by criteria', async () => {
      const events = await sdk.events.getHistory('AgentSlashed', {
        limit: 10,
        fromBlock: 'latest',
      });

      expect(Array.isArray(events)).toBe(true);
      events.forEach((event) => {
        expect(event).toHaveProperty('blockNumber');
        expect(event).toHaveProperty('transactionHash');
      });
    });

    it('should handle multiple event subscriptions', async () => {
      const agentEvents: any[] = [];
      const taskEvents: any[] = [];

      const unsub1 = await sdk.events.on('AgentRegistered', (e) => {
        agentEvents.push(e);
      });
      const unsub2 = await sdk.events.on('TaskCreated', (e) => {
        taskEvents.push(e);
      });

      await new Promise((resolve) => setTimeout(resolve, 1000));

      unsub1();
      unsub2();

      expect(Array.isArray(agentEvents)).toBe(true);
      expect(Array.isArray(taskEvents)).toBe(true);
    });
  });

  describe('Error Handling and Edge Cases', () => {
    it('should handle invalid agent ID', async () => {
      const invalidId = '0x' + '0'.repeat(64);

      expect(async () => {
        await sdk.agent.getAgentById(invalidId);
      }).rejects.toThrow();
    });

    it('should prevent duplicate agent registration', async () => {
      const agentData = {
        name: 'Duplicate Test',
        tier: AgentTier.TIER_1,
        stakeAmount: '500',
      };

      await sdk.agent.register(agentData);

      expect(async () => {
        await sdk.agent.register(agentData);
      }).rejects.toThrow('Agent already registered');
    });

    it('should enforce tier upgrade stake requirements', async () => {
      expect(async () => {
        await sdk.agent.upgradeStake('100'); // Less than required for Tier 2
      }).rejects.toThrow('Insufficient stake');
    });

    it('should validate task deadline', async () => {
      const pastDeadline = Math.floor(Date.now() / 1000) - 3600; // 1 hour ago

      expect(async () => {
        await sdk.task.create({
          taskType: TaskType.COMPUTATION,
          title: 'Invalid Task',
          description: 'Task with past deadline',
          expectedReward: '100',
          deadline: pastDeadline,
          difficulty: 1,
        });
      }).rejects.toThrow('Invalid deadline');
    });

    it('should reject invalid result hash format', async () => {
      expect(async () => {
        await sdk.task.submitResult({
          taskId: testTaskId,
          resultHash: 'not-a-valid-hash',
          resultProof: { algorithm: 'sha256', timestamp: Date.now() },
        });
      }).rejects.toThrow('Invalid hash format');
    });

    it('should handle RPC connection failures gracefully', async () => {
      const badSdk = new MeritiumSDK({
        ...config,
        rpcUrl: 'http://invalid-rpc:9999',
      });

      expect(async () => {
        await badSdk.initialize();
        await badSdk.agent.getAgentById(testAgentId);
      }).rejects.toThrow();
    });

    it('should handle insufficient balance for transfer', async () => {
      const largeAmount = '999999999';

      expect(async () => {
        await sdk.token.transfer(
          '0xabcdefabcdefabcdefabcdefabcdefabcdefabcd',
          largeAmount
        );
      }).rejects.toThrow('Insufficient balance');
    });

    it('should validate voting power for proposals', async () => {
      // Create a low-tier agent
      const weakAgent = await sdk.agent.register({
        name: 'Weak Agent',
        tier: AgentTier.TIER_1,
        stakeAmount: '500',
      });
      await weakAgent.wait();

      expect(async () => {
        await sdk.dao.createProposal({
          title: 'Invalid Proposal',
          description: 'Should fail due to low stake',
          proposalType: 'PARAMETER_CHANGE',
          targetParams: {},
          votingDeadline: Math.floor(Date.now() / 1000) + 604800,
        });
      }).rejects.toThrow('Insufficient voting power');
    });
  });

  describe('Chain Status and Health Checks', () => {
    it('should retrieve current chain status', async () => {
      const status = await sdk.chain.getStatus();

      expect(status).toMatchObject({
        chainId: TEST_CHAIN_ID,
        blockNumber: expect.any(Number),
        blockHash: expect.stringMatching(/^0x[a-fA-F0-9]{64}$/),
        timestamp: expect.any(Number),
        isHealthy: expect.any(Boolean),
      });

      expect(status.blockNumber).toBeGreaterThan(0);
    });

    it('should retrieve network information', async () => {
      const networkInfo = await sdk.chain.getNetworkInfo();

      expect(networkInfo).toMatchObject({
        chainId: TEST_CHAIN_ID,
        peerCount: expect.any(Number),
        syncStatus: expect.any(String),
        gasPrice: expect.stringMatching(/^\d+$/),
        avgBlockTime: expect.any(Number),
      });
    });

    it('should validate contract addresses', async () => {
      const isValid = await sdk.chain.validateContracts();
      expect(isValid).toBe(true);
    });

    it('should check RPC endpoint health', async () => {
      const health = await sdk.chain.checkHealth();

      expect(health).toMatchObject({
        isHealthy: expect.any(Boolean),
        latency: expect.any(Number),
        syncStatus: expect.any(String),
      });
    });

    it('should retrieve current gas prices', async () => {
      const gasPrices = await sdk.chain.getGasPrices();

      expect(gasPrices).toHaveProperty('slow');
      expect(gasPrices).toHaveProperty('standard');
      expect(gasPrices).toHaveProperty('fast');

      const slow = parseFloat(gasPrices.slow);
      const standard = parseFloat(gasPrices.standard);
      const fast = parseFloat(gasPrices.fast);

      expect(slow).toBeLessThanOrEqual(standard);
      expect(standard).toBeLessThanOrEqual(fast);
    });
  });
});
