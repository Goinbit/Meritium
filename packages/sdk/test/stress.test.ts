import { describe, it, expect, beforeAll } from '@jest/globals';
import { MeritiumClient } from '../src/client';
import { MeritiumConfig } from '../src/types';
import { getErrorMessage } from '../src/errors';

/**
 * SDK Resilience Tests — validates error handling and edge cases
 * against the real MeritiumClient API.
 * Replaces the previous aspirational stress suite (490 lines).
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

describe('MeritiumClient Resilience', () => {
  it('handles rapid client creation/destruction', () => {
    for (let i = 0; i < 100; i++) {
      const client = new MeritiumClient({ config: VALID_CONFIG });
      expect(client.getConfig()).toBeDefined();
    }
  });

  it('handles concurrent module access', () => {
    const client = new MeritiumClient({ config: VALID_CONFIG });
    const modules = [
      () => client.agents,
      () => client.tasks,
      () => client.reputation,
      () => client.dao,
      () => client.wallet,
      () => client.slash,
      () => client.token,
      () => client.events,
    ];
    const results = modules.map((fn) => {
      try {
        fn();
        return true;
      } catch {
        return false;
      }
    });
    expect(results.every(Boolean)).toBe(true);
  });

  it('handles config with minimal fields', () => {
    const minimalConfig: MeritiumConfig = {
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
    const client = new MeritiumClient({ config: minimalConfig });
    expect(client.getConfig().contracts.agentRegistry).toBe(
      '0x0000000000000000000000000000000000001000'
    );
  });
});

describe('Error Message Extraction Resilience', () => {
  it('handles deeply nested error objects', () => {
    const nested = {
      message: 'inner message',
      code: 'CALL_EXCEPTION',
      data: { reason: 'outer reason' },
    };
    expect(getErrorMessage(nested)).toBe('inner message');
  });

  it('handles ethers-style revert errors', () => {
    const ethersError = {
      code: 'CALL_EXCEPTION',
      reason: 'execution reverted',
      message: 'execution reverted: insufficient balance',
    };
    expect(getErrorMessage(ethersError)).toBe('execution reverted: insufficient balance');
  });

  it('handles numeric values', () => {
    expect(getErrorMessage(42)).toBe('42');
    expect(getErrorMessage(0)).toBe('0');
    expect(getErrorMessage(NaN)).toBe('NaN');
  });

  it('handles Symbol values without throwing', () => {
    expect(() => getErrorMessage(Symbol('test'))).not.toThrow();
  });

  it('handles circular references gracefully', () => {
    const obj: Record<string, unknown> = {};
    obj.self = obj;
    expect(() => getErrorMessage(obj)).not.toThrow();
  });
});

describe('Module Method Signatures', () => {
  let client: MeritiumClient;

  beforeAll(() => {
    client = new MeritiumClient({ config: VALID_CONFIG });
  });

  it('agent methods return Promises', () => {
    const registerResult = client.agents.registerAgent('0x01', BigInt(500));
    expect(registerResult).toBeInstanceOf(Promise);
    registerResult.catch(() => {});
  });

  it('task methods return Promises', () => {
    const createResult = client.tasks.createTask('0x01', 1, BigInt(100));
    expect(createResult).toBeInstanceOf(Promise);
    createResult.catch(() => {});
  });

  it('token methods return Promises', () => {
    const balanceResult = client.token.balanceOf('0x1234567890123456789012345678901234567890');
    expect(balanceResult).toBeInstanceOf(Promise);
    balanceResult.catch(() => {});
  });
});
