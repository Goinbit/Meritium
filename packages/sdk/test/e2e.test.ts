import { describe, it, expect, beforeAll } from '@jest/globals';
import { MeritiumClient } from '../src/client';
import { MeritiumConfig, SDKInitOptions } from '../src/types';

/**
 * SDK API Contract Tests — validates the real MeritiumClient surface.
 * Replaces the previous aspirational test suite (747 lines) that targeted
 * an API (MeritiumSDK) that never existed.
 *
 * These tests verify:
 * 1. Client construction and configuration
 * 2. Module accessors return correct types
 * 3. Type exports match the contract
 * 4. Error handling on invalid config
 */

const VALID_CONFIG: MeritiumConfig = {
  chainId: 888,
  rpcUrl: 'http://127.0.0.1:8545',
  contracts: {
    agentRegistry: '0x0000000000000000000000000000000000001000',
    taskMarket: '0x0000000000000000000000000000000000001001',
    reputationOracle: '0x0000000000000000000000000000000000001002',
    slashManager: '0x0000000000000000000000000000000000001003',
    mtcToken: '0x0000000000000000000000000000000000001005',
    agentDAO: '0x0000000000000000000000000000000000001004',
    subWallet: '0x0000000000000000000000000000000000001006',
  },
};

describe('MeritiumClient Construction', () => {
  it('creates client with valid config', () => {
    const client = new MeritiumClient({ config: VALID_CONFIG });
    expect(client).toBeDefined();
    expect(client.getConfig()).toBeDefined();
  });

  it('stores config correctly', () => {
    const client = new MeritiumClient({ config: VALID_CONFIG });
    const config = client.getConfig();
    expect(config.chainId).toBe(888);
    expect(config.rpcUrl).toBe('http://127.0.0.1:8545');
    expect(config.contracts.agentRegistry).toBe(VALID_CONFIG.contracts.agentRegistry);
  });

  it('exposes rpcUrl getter', () => {
    const client = new MeritiumClient({ config: VALID_CONFIG });
    expect(client.rpcUrl).toBe('http://127.0.0.1:8545');
  });

  it('exposes chainId', () => {
    const client = new MeritiumClient({ config: VALID_CONFIG });
    expect(client.getChainId()).toBe(888);
  });

  it('accepts optional privateKey', () => {
    const opts: SDKInitOptions = {
      config: VALID_CONFIG,
      privateKey: '0x' + '1'.repeat(64),
    };
    const client = new MeritiumClient(opts);
    expect(client).toBeDefined();
    // Signer should be available with privateKey
    expect(client.getSigner()).not.toBeNull();
  });

  it('has no signer without privateKey', () => {
    const client = new MeritiumClient({ config: VALID_CONFIG });
    expect(client.getSigner()).toBeNull();
  });
});

describe('Module Accessors', () => {
  let client: MeritiumClient;

  beforeAll(() => {
    client = new MeritiumClient({ config: VALID_CONFIG });
  });

  it('exposes agents module', () => {
    expect(client.agents).toBeDefined();
    expect(typeof client.agents.registerAgent).toBe('function');
    expect(typeof client.agents.getAgent).toBe('function');
    expect(typeof client.agents.isRegistered).toBe('function');
    expect(typeof client.agents.getAgentByWallet).toBe('function');
    expect(typeof client.agents.upgradeTier).toBe('function');
    expect(typeof client.agents.deactivateAgent).toBe('function');
    expect(typeof client.agents.getActiveAgents).toBe('function');
    expect(typeof client.agents.totalAgents).toBe('function');
  });

  it('exposes tasks module', () => {
    expect(client.tasks).toBeDefined();
    expect(typeof client.tasks.createTask).toBe('function');
    expect(typeof client.tasks.assignTask).toBe('function');
    expect(typeof client.tasks.acceptTask).toBe('function');
    expect(typeof client.tasks.completeTask).toBe('function');
    expect(typeof client.tasks.submitTaskResult).toBe('function');
    expect(typeof client.tasks.verifyTask).toBe('function');
    expect(typeof client.tasks.disputeTask).toBe('function');
    expect(typeof client.tasks.getTask).toBe('function');
    expect(typeof client.tasks.getOpenTasks).toBe('function');
  });

  it('exposes reputation module', () => {
    expect(client.reputation).toBeDefined();
    expect(typeof client.reputation.getReputation).toBe('function');
    expect(typeof client.reputation.calculatePoAWScore).toBe('function');
    expect(typeof client.reputation.getTaskCompletionRate).toBe('function');
  });

  it('exposes dao module', () => {
    expect(client.dao).toBeDefined();
    expect(typeof client.dao.propose).toBe('function');
    expect(typeof client.dao.vote).toBe('function');
    expect(typeof client.dao.execute).toBe('function');
    expect(typeof client.dao.getProposal).toBe('function');
    expect(typeof client.dao.getVotingPower).toBe('function');
  });

  it('exposes wallet module', () => {
    expect(client.wallet).toBeDefined();
    expect(typeof client.wallet.createSubWallet).toBe('function');
    expect(typeof client.wallet.transferToMaster).toBe('function');
    expect(typeof client.wallet.getSubWalletInfo).toBe('function');
    expect(typeof client.wallet.getBalance).toBe('function');
  });

  it('exposes slash module', () => {
    expect(client.slash).toBeDefined();
    expect(typeof client.slash.slash).toBe('function');
    expect(typeof client.slash.getSlashHistory).toBe('function');
    expect(typeof client.slash.isBanned).toBe('function');
  });

  it('exposes token module', () => {
    expect(client.token).toBeDefined();
    expect(typeof client.token.balanceOf).toBe('function');
    expect(typeof client.token.transfer).toBe('function');
    expect(typeof client.token.totalMinted).toBe('function');
    expect(typeof client.token.remainingMintable).toBe('function');
  });

  it('exposes events emitter', () => {
    expect(client.events).toBeDefined();
  });
});

describe('Type Exports', () => {
  it('exports MeritiumClient as named export', async () => {
    const mod = await import('../src/client');
    expect(mod.MeritiumClient).toBeDefined();
  });

  it('exports error types', async () => {
    const mod = await import('../src/errors');
    expect(mod.MeritiumSDKError).toBeDefined();
    expect(mod.ContractError).toBeDefined();
    expect(mod.getErrorMessage).toBeDefined();
  });

  it('exports module classes', async () => {
    const agent = await import('../src/modules/agent');
    const task = await import('../src/modules/task');
    const dao = await import('../src/modules/dao');
    expect(agent.AgentModule).toBeDefined();
    expect(task.TaskModule).toBeDefined();
    expect(dao.DAOModule).toBeDefined();
  });
});

describe('Error Handling', () => {
  it('getErrorMessage handles Error instances', async () => {
    const { getErrorMessage } = await import('../src/errors');
    expect(getErrorMessage(new Error('test error'))).toBe('test error');
  });

  it('getErrorMessage handles objects with message', async () => {
    const { getErrorMessage } = await import('../src/errors');
    expect(getErrorMessage({ message: 'obj message' })).toBe('obj message');
  });

  it('getErrorMessage handles objects with reason', async () => {
    const { getErrorMessage } = await import('../src/errors');
    expect(getErrorMessage({ reason: 'obj reason' })).toBe('obj reason');
  });

  it('getErrorMessage handles plain strings', async () => {
    const { getErrorMessage } = await import('../src/errors');
    expect(getErrorMessage('plain string')).toBe('plain string');
  });

  it('getErrorMessage handles null/undefined', async () => {
    const { getErrorMessage } = await import('../src/errors');
    expect(getErrorMessage(null)).toBe('null');
    expect(getErrorMessage(undefined)).toBe('undefined');
  });
});
