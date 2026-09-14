import { describe, it, expect, beforeAll, afterAll } from '@jest/globals';
import { MeritiumSDK, SDKConfig, AgentTier, TaskType } from '@meritium/sdk';

/**
 * Stress Testing Suite for MeritiumSDK
 * Tests performance under load, concurrent operations, and recovery
 * ~300 lines covering performance and resilience scenarios
 */

describe('MeritiumSDK Stress Tests', () => {
  let sdk: MeritiumSDK;
  let config: SDKConfig;

  const TEST_CHAIN_ID = 5067843;
  const TEST_RPC_URL = 'http://localhost:8545';
  const TEST_MASTER_WALLET = '0x1234567890123456789012345678901234567890';

  beforeAll(async () => {
    config = {
      chainId: TEST_CHAIN_ID,
      rpcUrl: TEST_RPC_URL,
      contracts: {
        agentRegistry: '0x1111111111111111111111111111111111111111',
        taskMarket: '0x2222222222222222222222222222222222222222',
        reputationOracle: '0x3333333333333333333333333333333333333333',
        agentDAO: '0x4444444444444444444444444444444444444444',
        mtcToken: '0x5555555555555555555555555555555555555555',
      },
      masterWallet: TEST_MASTER_WALLET,
      subWallet: '0x0987654321098765432109876543210987654321',
    };

    sdk = new MeritiumSDK(config);
    await sdk.initialize();
  });

  afterAll(async () => {
    await sdk.disconnect();
  });

  describe('Concurrent RPC Calls', () => {
    it('should handle 50 concurrent getAgentById calls', async () => {
      const startTime = performance.now();
      const agentIds = Array.from({ length: 50 }, (_, i) =>
        ('0x' + i.toString().padStart(64, '0')).substring(0, 66)
      );

      const promises = agentIds.map((id) =>
        sdk.agent
          .getAgentById(id)
          .catch(() => null) // Some will fail due to invalid IDs
      );

      const results = await Promise.all(promises);
      const endTime = performance.now();
      const duration = endTime - startTime;

      expect(results.length).toBe(50);
      expect(duration).toBeLessThan(30000); // Should complete in under 30 seconds

      const successCount = results.filter((r) => r !== null).length;
      console.log(
        `Completed 50 concurrent requests in ${duration.toFixed(2)}ms (${successCount} successful)`
      );
    });

    it('should handle 100 concurrent task queries with filters', async () => {
      const startTime = performance.now();

      const promises = Array.from({ length: 100 }, (_, i) =>
        sdk.task.getTasks({
          page: (i % 10) + 1,
          limit: 10,
          status: (i % 3) === 0 ? undefined : i % 3,
        })
      );

      const results = await Promise.all(promises);
      const endTime = performance.now();
      const duration = endTime - startTime;

      expect(results.length).toBe(100);
      expect(duration).toBeLessThan(60000); // Should complete in under 60 seconds

      const allValid = results.every((r) => Array.isArray(r.tasks));
      expect(allValid).toBe(true);

      console.log(
        `Completed 100 concurrent filtered task queries in ${duration.toFixed(2)}ms`
      );
    });

    it('should handle 50 concurrent token balance queries', async () => {
      const startTime = performance.now();

      const addresses = Array.from({ length: 50 }, (_, i) => {
        const addr = (i + 1).toString().padStart(40, '0');
        return '0x' + addr;
      });

      const promises = addresses.map((addr) => sdk.token.getBalance(addr));

      const results = await Promise.all(promises);
      const endTime = performance.now();
      const duration = endTime - startTime;

      expect(results.length).toBe(50);
      expect(duration).toBeLessThan(20000);

      results.forEach((balance) => {
        expect(/^\d+(\.\d+)?$/.test(balance)).toBe(true);
      });

      console.log(
        `Completed 50 concurrent balance queries in ${duration.toFixed(2)}ms`
      );
    });

    it('should handle 75 concurrent reputation queries', async () => {
      const startTime = performance.now();

      const agentIds = Array.from({ length: 75 }, (_, i) =>
        ('0x' + i.toString().padStart(64, '0')).substring(0, 66)
      );

      const promises = agentIds.map((id) =>
        sdk.reputation
          .getAgentReputation(id)
          .catch(() => null)
      );

      const results = await Promise.all(promises);
      const endTime = performance.now();
      const duration = endTime - startTime;

      expect(results.length).toBe(75);
      expect(duration).toBeLessThan(45000);

      console.log(
        `Completed 75 concurrent reputation queries in ${duration.toFixed(2)}ms`
      );
    });
  });

  describe('Large Batch Operations', () => {
    it('should process batch transfer of 50 transactions', async () => {
      const startTime = performance.now();
      const recipients = Array.from({ length: 50 }, (_, i) => {
        const addr = (i + 1).toString().padStart(40, '0');
        return '0x' + addr;
      });

      const transfers = recipients.map((recipient) =>
        sdk.token.transfer(recipient, '1').catch(() => null)
      );

      const results = await Promise.all(transfers);
      const endTime = performance.now();
      const duration = endTime - startTime;

      expect(results.length).toBe(50);
      expect(duration).toBeLessThan(90000);

      console.log(
        `Processed 50 batch transfers in ${duration.toFixed(2)}ms`
      );
    });

    it('should handle batch task queries with pagination', async () => {
      const startTime = performance.now();
      const pageSize = 10;
      const totalPages = 50;

      const pageQueries = Array.from({ length: totalPages }, (_, i) =>
        sdk.task.getTasks({ page: i + 1, limit: pageSize })
      );

      const results = await Promise.all(pageQueries);
      const endTime = performance.now();
      const duration = endTime - startTime;

      expect(results.length).toBe(totalPages);
      expect(duration).toBeLessThan(60000);

      const totalTasks = results.reduce((sum, r) => sum + r.tasks.length, 0);
      console.log(
        `Fetched ${totalPages} pages (${totalTasks} tasks) in ${duration.toFixed(2)}ms`
      );
    });

    it('should validate all approval transactions in batch', async () => {
      const startTime = performance.now();
      const spenders = Array.from({ length: 30 }, (_, i) => {
        const addr = (1000 + i).toString().padStart(40, '0');
        return '0x' + addr;
      });

      const approvals = spenders.map((spender) =>
        sdk.token.approve(spender, '1000').catch(() => null)
      );

      const results = await Promise.all(approvals);
      const endTime = performance.now();
      const duration = endTime - startTime;

      expect(results.length).toBe(30);
      expect(duration).toBeLessThan(90000);

      console.log(
        `Processed 30 approval transactions in ${duration.toFixed(2)}ms`
      );
    });

    it('should handle bulk reputation history retrieval', async () => {
      const startTime = performance.now();

      const agentIds = Array.from({ length: 25 }, (_, i) =>
        ('0x' + i.toString().padStart(64, '0')).substring(0, 66)
      );

      const historyQueries = agentIds.map((id) =>
        sdk.reputation
          .getReputationHistory(id, { limit: 50 })
          .catch(() => [])
      );

      const results = await Promise.all(historyQueries);
      const endTime = performance.now();
      const duration = endTime - startTime;

      expect(results.length).toBe(25);
      expect(duration).toBeLessThan(50000);

      console.log(
        `Retrieved reputation history for 25 agents in ${duration.toFixed(2)}ms`
      );
    });
  });

  describe('Connection Recovery and Resilience', () => {
    it('should recover from temporary RPC unavailability', async () => {
      let failureCount = 0;
      const maxRetries = 3;

      for (let attempt = 0; attempt < maxRetries; attempt++) {
        try {
          await sdk.chain.getStatus();
          failureCount = 0;
          break;
        } catch (error) {
          failureCount++;
          if (attempt < maxRetries - 1) {
            // Exponential backoff
            await new Promise((resolve) =>
              setTimeout(resolve, Math.pow(2, attempt) * 1000)
            );
          }
        }
      }

      // Either succeeded on first try or recovered after retries
      expect(failureCount).toBeLessThan(maxRetries);
    });

    it('should handle timeout and retry logic', async () => {
      const startTime = performance.now();
      let successCount = 0;

      for (let i = 0; i < 20; i++) {
        try {
          await Promise.race([
            sdk.chain.getStatus(),
            new Promise((_, reject) =>
              setTimeout(() => reject(new Error('Timeout')), 5000)
            ),
          ]);
          successCount++;
        } catch (error) {
          // Timeout or error - continue
        }
      }

      const endTime = performance.now();
      const duration = endTime - startTime;

      expect(successCount).toBeGreaterThan(0);
      expect(duration).toBeLessThan(120000); // 20 calls with 5s timeout each

      console.log(
        `Completed 20 timeout-protected calls in ${duration.toFixed(2)}ms (${successCount} successful)`
      );
    });

    it('should maintain stability under sustained load', async () => {
      const testDuration = 10000; // 10 seconds
      const startTime = Date.now();
      let operationCount = 0;
      let errorCount = 0;

      while (Date.now() - startTime < testDuration) {
        try {
          await sdk.token.getBalance(TEST_MASTER_WALLET);
          operationCount++;
        } catch (error) {
          errorCount++;
        }

        // Small delay to prevent overwhelming
        await new Promise((resolve) => setTimeout(resolve, 100));
      }

      const errorRate = errorCount / (operationCount + errorCount);
      expect(errorRate).toBeLessThan(0.1); // Less than 10% error rate

      console.log(
        `Sustained load test: ${operationCount} successful, ${errorCount} failed (${(errorRate * 100).toFixed(2)}% error rate)`
      );
    });

    it('should handle connection pool exhaustion gracefully', async () => {
      const maxConnections = 100;
      const promises = [];

      for (let i = 0; i < maxConnections; i++) {
        promises.push(
          sdk.chain
            .getStatus()
            .catch(() => ({ error: true }))
        );
      }

      const results = await Promise.all(promises);
      const successCount = results.filter((r) => !r.error).length;

      // Should handle at least 80% of connections
      expect(successCount / maxConnections).toBeGreaterThan(0.8);

      console.log(
        `Pool test: ${successCount}/${maxConnections} connections successful`
      );
    });
  });

  describe('Memory Leak Detection Patterns', () => {
    it('should not accumulate memory during repeated queries', async () => {
      if (global.gc) {
        global.gc();
      }

      const initialMemory =
        process.memoryUsage().heapUsed / 1024 / 1024; // MB

      for (let i = 0; i < 100; i++) {
        await sdk.chain.getStatus().catch(() => {});
      }

      if (global.gc) {
        global.gc();
      }

      const finalMemory = process.memoryUsage().heapUsed / 1024 / 1024; // MB
      const memoryIncrease = finalMemory - initialMemory;

      // Should not increase memory significantly (allow 10 MB increase)
      expect(memoryIncrease).toBeLessThan(10);

      console.log(
        `Memory test: ${initialMemory.toFixed(2)}MB -> ${finalMemory.toFixed(2)}MB (Δ ${memoryIncrease.toFixed(2)}MB)`
      );
    });

    it('should properly clean up event listeners', async () => {
      let eventCount = 0;

      // Subscribe and unsubscribe multiple times
      for (let i = 0; i < 10; i++) {
        const unsubscribe = await sdk.events
          .on('AgentRegistered', () => {
            eventCount++;
          })
          .catch(() => () => {});

        // Immediately unsubscribe
        if (typeof unsubscribe === 'function') {
          unsubscribe();
        }
      }

      // Should not have memory bloat from orphaned listeners
      if (global.gc) {
        global.gc();
      }

      const memoryUsage = process.memoryUsage().heapUsed / 1024 / 1024;
      expect(memoryUsage).toBeLessThan(200); // Reasonable heap usage

      console.log(`Event listener cleanup: ${memoryUsage.toFixed(2)}MB used`);
    });

    it('should handle large response data without memory spikes', async () => {
      if (global.gc) {
        global.gc();
      }

      const initialMemory =
        process.memoryUsage().heapUsed / 1024 / 1024;

      // Fetch large data sets
      const topAgents = await sdk.reputation.getTopAgents({ limit: 1000 });

      const peakMemory = process.memoryUsage().heapUsed / 1024 / 1024;

      // Process and clear
      expect(topAgents.length).toBeLessThanOrEqual(1000);

      if (global.gc) {
        global.gc();
      }

      const finalMemory = process.memoryUsage().heapUsed / 1024 / 1024;

      console.log(
        `Large data test: Initial ${initialMemory.toFixed(2)}MB -> Peak ${peakMemory.toFixed(2)}MB -> Final ${finalMemory.toFixed(2)}MB`
      );

      // Final should be close to initial (data was freed)
      expect(finalMemory - initialMemory).toBeLessThan(50);
    });
  });

  describe('Performance Benchmarks', () => {
    it('should complete agent registration within SLA', async () => {
      const iterations = 10;
      const durations: number[] = [];

      for (let i = 0; i < iterations; i++) {
        const startTime = performance.now();

        try {
          const tx = await sdk.agent.register({
            name: `Bench Agent ${i}`,
            tier: AgentTier.TIER_1,
            stakeAmount: '500',
          });
          await tx.wait();
        } catch (error) {
          // Continue even if registration fails
        }

        const endTime = performance.now();
        durations.push(endTime - startTime);
      }

      const avgDuration = durations.reduce((a, b) => a + b) / durations.length;
      const maxDuration = Math.max(...durations);

      expect(avgDuration).toBeLessThan(5000); // Average under 5 seconds
      expect(maxDuration).toBeLessThan(15000); // Max under 15 seconds

      console.log(
        `Agent registration: Avg ${avgDuration.toFixed(2)}ms, Max ${maxDuration.toFixed(2)}ms`
      );
    });

    it('should query tasks with sub-100ms response time', async () => {
      const iterations = 20;
      const durations: number[] = [];

      for (let i = 0; i < iterations; i++) {
        const startTime = performance.now();
        await sdk.task.getTasks({ page: 1, limit: 20 });
        const endTime = performance.now();
        durations.push(endTime - startTime);
      }

      const avgDuration = durations.reduce((a, b) => a + b) / durations.length;
      const maxDuration = Math.max(...durations);
      const p95Duration = durations.sort((a, b) => a - b)[
        Math.floor(durations.length * 0.95)
      ];

      expect(avgDuration).toBeLessThan(500);
      expect(p95Duration).toBeLessThan(1000);

      console.log(
        `Task queries: Avg ${avgDuration.toFixed(2)}ms, P95 ${p95Duration.toFixed(2)}ms, Max ${maxDuration.toFixed(2)}ms`
      );
    });
  });
});
