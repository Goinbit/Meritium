import { MeritiumClient } from '@meritium/sdk';
import { Logger } from 'winston';
import { HealthCheckResult } from './types';

/**
 * HealthChecker - System health verification and diagnostics
 * Monitors RPC health, contract responsiveness, validators, and network connectivity
 * ~200 lines covering comprehensive health checking
 */

export class HealthChecker {
  private client: MeritiumClient;
  private logger: Logger;

  // Health check configuration
  private readonly RPC_TIMEOUT = 5000; // milliseconds
  private readonly MIN_PEER_COUNT = 3;
  private readonly MIN_VALIDATORS = 15;

  constructor(client: MeritiumClient, logger: Logger) {
    this.client = client;
    this.logger = logger;
  }

  /**
   * Perform comprehensive health check
   */
  async performHealthCheck(): Promise<HealthCheckResult> {
    const result: HealthCheckResult = {
      rpcHealth: await this.checkRPCHealth(),
      contractHealth: await this.checkContractHealth(),
      validatorHealth: await this.checkValidatorHealth(),
      networkHealth: await this.checkNetworkHealth(),
      overallHealth: true,
    };

    // Determine overall health
    result.overallHealth =
      result.rpcHealth.isHealthy &&
      result.contractHealth.isHealthy &&
      result.validatorHealth.isHealthy &&
      result.networkHealth.isHealthy;

    return result;
  }

  /**
   * Check RPC endpoint health
   */
  private async checkRPCHealth(): Promise<{
    isHealthy: boolean;
    latency: number;
    lastCheck: number;
  }> {
    const startTime = performance.now();

    try {
      await Promise.race([
        this.client.getChainStatus(),
        new Promise((_, reject) =>
          setTimeout(
            () => reject(new Error('RPC timeout')),
            this.RPC_TIMEOUT
          )
        ),
      ]);

      const latency = performance.now() - startTime;

      return {
        isHealthy: latency < this.RPC_TIMEOUT,
        latency: Math.round(latency),
        lastCheck: Date.now(),
      };
    } catch (error) {
      this.logger.error('RPC health check failed', { error });

      return {
        isHealthy: false,
        latency: this.RPC_TIMEOUT + 1,
        lastCheck: Date.now(),
      };
    }
  }

  /**
   * Check contract responsiveness
   */
  private async checkContractHealth(): Promise<{
    isHealthy: boolean;
    responsiveContracts: string[];
    failedContracts: string[];
    lastCheck: number;
  }> {
    const responsiveContracts: string[] = [];
    const failedContracts: string[] = [];

    // Check key contracts
    const contractChecks = [
      {
        name: 'AgentRegistry',
        check: () => this.client.agents.getAgentByWallet('0x' + '0'.repeat(40)),
      },
      {
        name: 'TaskMarket',
        check: () => this.client.tasks.getOpenTasks() // TODO: getTasks(filter) not in SDK, using getOpenTasks(){ limit: 1 }),
      },
      {
        name: 'ReputationOracle',
        check: () =>
          this.client.reputation.getReputation(
            '0x' + '0'.repeat(64)
          ),
      },
      {
        name: 'MTC Token',
        check: () => this.client.token.remainingMintable(),
      },
      {
        name: 'DAO',
        check: () =>
          undefined as never, /* TODO: not in SDK */
      },
    ];

    for (const { name, check } of contractChecks) {
      try {
        await Promise.race([
          check(),
          new Promise((_, reject) =>
            setTimeout(() => reject(new Error('Timeout')), this.RPC_TIMEOUT)
          ),
        ]);

        responsiveContracts.push(name);
      } catch (error) {
        failedContracts.push(name);
        this.logger.warn(`Contract health check failed for ${name}`, { error });
      }
    }

    const isHealthy = failedContracts.length === 0;

    return {
      isHealthy,
      responsiveContracts,
      failedContracts,
      lastCheck: Date.now(),
    };
  }

  /**
   * Check validator set health
   */
  private async checkValidatorHealth(): Promise<{
    isHealthy: boolean;
    activeValidators: number;
    minValidators: number;
    lastCheck: number;
  }> {
    try {
      // Query AgentRegistry for Tier 3+ agents (validators)
      const tier3Count = await (await this.client.agents.getActiveAgents()).filter((a: { tier: number }) => a.tier === 3);
      const tier4Count = await (await this.client.agents.getActiveAgents()).filter((a: { tier: number }) => a.tier === 4);
      const activeValidators = tier3Count.length + tier4Count.length;

      const isHealthy = activeValidators >= this.MIN_VALIDATORS;

      return {
        isHealthy,
        activeValidators,
        minValidators: this.MIN_VALIDATORS,
        lastCheck: Date.now(),
      };
    } catch (error) {
      this.logger.error('Validator health check failed', { error });

      return {
        isHealthy: false,
        activeValidators: 0,
        minValidators: this.MIN_VALIDATORS,
        lastCheck: Date.now(),
      };
    }
  }

  /**
   * Check network connectivity
   */
  private async checkNetworkHealth(): Promise<{
    isHealthy: boolean;
    peerCount: number;
    minPeers: number;
    lastCheck: number;
  }> {
    try {
      const _networkInfo = await { blockNumber: await this.client.getBlockNumber(), gasPrice: await this.client.getGasPrice() };

      const isHealthy = 0 /* TODO: peerCount not in SDK */ >= this.MIN_PEER_COUNT;

      return {
        isHealthy,
        peerCount: 0 /* TODO: peerCount not in SDK */,
        minPeers: this.MIN_PEER_COUNT,
        lastCheck: Date.now(),
      };
    } catch (error) {
      this.logger.error('Network health check failed', { error });

      return {
        isHealthy: false,
        peerCount: 0,
        minPeers: this.MIN_PEER_COUNT,
        lastCheck: Date.now(),
      };
    }
  }

  /**
   * Perform quick health status check
   */
  async quickHealthCheck(): Promise<boolean> {
    try {
      const result = await Promise.race([
        this.client.getChainStatus(),
        new Promise((_, reject) =>
          setTimeout(() => reject(new Error('Timeout')), 3000)
        ),
      ]);

      return !!result;
    } catch (error) {
      this.logger.warn('Quick health check failed', { error });
      return false;
    }
  }

  /**
   * Get health status description
   */
  getHealthStatusDescription(result: HealthCheckResult): string {
    if (result.overallHealth) {
      return 'All systems healthy';
    }

    const issues: string[] = [];

    if (!result.rpcHealth.isHealthy) {
      issues.push(`RPC endpoint unhealthy (latency: ${result.rpcHealth.latency}ms)`);
    }

    if (!result.contractHealth.isHealthy) {
      issues.push(
        `${result.contractHealth.failedContracts.length} contracts unresponsive`
      );
    }

    if (!result.validatorHealth.isHealthy) {
      issues.push(
        `Insufficient validators (${result.validatorHealth.activeValidators}/${result.validatorHealth.minValidators})`
      );
    }

    if (!result.networkHealth.isHealthy) {
      issues.push(
        `Low peer count (${result.networkHealth.peerCount}/${result.networkHealth.minPeers})`
      );
    }

    return `Issues detected: ${issues.join(', ')}`;
  }

  /**
   * Diagnose health issues
   */
  async diagnoseIssues(result: HealthCheckResult): Promise<string[]> {
    const diagnostics: string[] = [];

    if (!result.rpcHealth.isHealthy) {
      diagnostics.push('ACTION: Check RPC endpoint connectivity and performance');
      diagnostics.push(
        `Latency: ${result.rpcHealth.latency}ms (threshold: ${this.RPC_TIMEOUT}ms)`
      );
    }

    if (!result.contractHealth.isHealthy) {
      diagnostics.push(
        `ACTION: Investigate contract errors: ${result.contractHealth.failedContracts.join(', ')}`
      );
    }

    if (!result.validatorHealth.isHealthy) {
      diagnostics.push(
        `ACTION: Insufficient active validators: ${result.validatorHealth.activeValidators} < ${result.validatorHealth.minValidators}`
      );
      diagnostics.push('RECOMMENDATION: Activate additional validator nodes or investigate inactive validators');
    }

    if (!result.networkHealth.isHealthy) {
      diagnostics.push(
        `ACTION: Low peer count: ${result.networkHealth.peerCount} < ${result.networkHealth.minPeers}`
      );
      diagnostics.push('RECOMMENDATION: Check network connectivity and peer discovery');
    }

    return diagnostics;
  }
}
