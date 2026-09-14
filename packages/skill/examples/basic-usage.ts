/**
 * Meritium Skill 基础使用示例
 * Basic Usage Example for Meritium Skill
 */

import { MeritiumSkill } from '../src/index';
import * as Formatter from '../src/utils/formatter';

/**
 * 示例：完整工作流
 * Example: Complete Workflow
 */
async function exampleWorkflow() {
  // 1. 初始化 Skill
  const skill = new MeritiumSkill({
    rpcUrl: 'https://rpc-testnet.meritium.io',
    keystorePath: process.env.HOME + '/.meritium',
    contracts: {
      agentRegistry: process.env.MERITIUM_AGENT_REGISTRY!,
      taskMarket: process.env.MERITIUM_TASK_MARKET!,
      reputationOracle: process.env.MERITIUM_REPUTATION_ORACLE!,
      slashManager: process.env.MERITIUM_SLASH_MANAGER!,
      agentDAO: process.env.MERITIUM_AGENT_DAO!,
      subWalletFactory: process.env.MERITIUM_SUB_WALLET_FACTORY!,
      mtcToken: process.env.MERITIUM_MTC_TOKEN!,
    },
  });

  await skill.initialize();
  console.log('Skill initialized ✓\n');

  // 2. 创建钱包
  console.log('=== STEP 1: Create Wallet ===');
  const walletResult = await skill.executeCommand('wallet:create', {
    password: 'secure-password-123',
  });

  if (walletResult.success) {
    console.log(walletResult.message);
    console.log(`Address: ${walletResult.data.address}\n`);
  }

  // 3. 解锁钱包
  console.log('=== STEP 2: Unlock Wallet ===');
  const unlockResult = await skill.executeCommand('wallet:unlock', {
    password: 'secure-password-123',
  });

  if (unlockResult.success) {
    console.log(unlockResult.message);
  }

  // 4. 查询余额
  console.log('\n=== STEP 3: Check Balance ===');
  const balanceResult = await skill.executeCommand('wallet:balance');

  if (balanceResult.success) {
    console.log(balanceResult.message);
  }

  // 5. 注册为 Agent
  console.log('\n=== STEP 4: Register as Agent ===');
  const registerResult = await skill.executeCommand('agent:register', {
    tier: 2,
    amount: '2000000000000000000000', // 2000 MTC in Wei
  });

  if (registerResult.success) {
    console.log(registerResult.message);
    console.log(`Agent ID: ${registerResult.data.agentId}`);
    console.log(`Tier: ${registerResult.data.tier}\n`);
  }

  // 6. 查询 Agent 信息
  console.log('=== STEP 5: Get Agent Info ===');
  const agentInfoResult = await skill.executeCommand('agent:info');

  if (agentInfoResult.success) {
    console.log(agentInfoResult.message);
    console.log(`Reputation: ${agentInfoResult.data.reputation}`);
    console.log(`Staked: ${agentInfoResult.data.formattedStaked}\n`);
  }

  // 7. 查询可用任务
  console.log('=== STEP 6: List Available Tasks ===');
  const tasksResult = await skill.executeCommand('task:list', {
    type: 'compute',
    page: 1,
    pageSize: 5,
  });

  if (tasksResult.success) {
    console.log(`Found ${tasksResult.data.tasks.length} tasks:`);
    for (const task of tasksResult.data.tasks) {
      console.log(`- ${task.title} (${task.baseReward})`);
    }
    console.log();
  }

  // 8. 领取第一个任务
  if (tasksResult.data.tasks.length > 0) {
    const firstTask = tasksResult.data.tasks[0];

    console.log('=== STEP 7: Assign Task ===');
    const assignResult = await skill.executeCommand('task:assign', {
      taskId: firstTask.id,
    });

    if (assignResult.success) {
      console.log(assignResult.message);
    }

    // 9. 完成任务
    console.log('\n=== STEP 8: Submit Task Completion ===');
    const completeResult = await skill.executeCommand('task:complete', {
      taskId: firstTask.id,
      result: 'Task completed successfully. All images classified.',
    });

    if (completeResult.success) {
      console.log(completeResult.message);
    }
  }

  // 10. 计算 PoAW 奖励
  console.log('\n=== STEP 9: Calculate PoAW Reward ===');
  const poawResult = await skill.executeCommand('reputation:poaw', {
    baseReward: '100000000000000000000', // 100 MTC
    qualityScore: 90,
    completionTime: 3600, // 1 hour
    taskDeadline: 604800, // 7 days
    reputation: 500,
    tier: 2,
  });

  if (poawResult.success) {
    console.log(poawResult.message);
    console.log('Breakdown:');
    console.log(`  Base Reward: ${poawResult.data.estimate.baseReward}`);
    console.log(`  Quality: ${poawResult.data.estimate.qualityCoeff}`);
    console.log(`  Speed: ${poawResult.data.estimate.speedCoeff}`);
    console.log(`  Final Reward: ${poawResult.data.estimate.finalReward}\n`);
  }

  // 11. 查询网络状态
  console.log('=== STEP 10: Get Network Status ===');
  const statusResult = await skill.executeCommand('network:status');

  if (statusResult.success) {
    console.log(statusResult.message);
    console.log(`Block Height: ${statusResult.data.blockHeight}`);
    console.log(`Active Agents: ${statusResult.data.activeAgents}`);
    console.log(`MTC in Circulation: ${statusResult.data.mtcSupply}\n`);
  }

  // 12. 查询声誉排行榜
  console.log('=== STEP 11: Get Reputation Leaderboard ===');
  const leaderboardResult = await skill.executeCommand(
    'reputation:leaderboard',
    {
      limit: 5,
    }
  );

  if (leaderboardResult.success) {
    console.log('Top 5 Agents:');
    for (const agent of leaderboardResult.data.agents) {
      console.log(
        `  #${agent.rank} ${agent.agentId} - Reputation: ${agent.reputation} (${agent.tier})`
      );
    }
    console.log();
  }

  // 13. 锁定钱包
  console.log('=== STEP 12: Lock Wallet ===');
  const lockResult = await skill.executeCommand('wallet:lock');

  if (lockResult.success) {
    console.log(lockResult.message);
  }

  // 14. 显示最终钱包状态
  console.log('\n=== Final Status ===');
  const finalStatus = await skill.getWalletStatus();
  console.log(`Master Wallet: ${Formatter.formatAddress(finalStatus.masterWallet)}`);
  console.log(`Initialized: ${finalStatus.initialized}`);
  console.log(`Unlocked: ${finalStatus.unlocked}`);
  console.log(`Agent Registered: ${finalStatus.agentRegistered}`);
  console.log(`MTC Balance: ${Formatter.formatMTC(finalStatus.mtcBalance)}`);
}

/**
 * 示例：错误处理
 * Example: Error Handling
 */
async function exampleErrorHandling() {
  const skill = new MeritiumSkill({
    rpcUrl: 'https://rpc-testnet.meritium.io',
    contracts: {
      agentRegistry: '0x...',
      taskMarket: '0x...',
      reputationOracle: '0x...',
      slashManager: '0x...',
      agentDAO: '0x...',
      subWalletFactory: '0x...',
      mtcToken: '0x...',
    },
  });

  await skill.initialize();

  // 尝试执行需要认证的命令但未初始化钱包
  console.log('=== Error Handling Example ===\n');

  try {
    const result = await skill.executeCommand('agent:info');
    console.log(result.message);
  } catch (error) {
    console.log(`Error caught: ${error instanceof Error ? error.message : String(error)}`);
  }

  // 尝试使用无效参数创建任务
  try {
    const result = await skill.executeCommand('task:create', {
      type: 'invalid_type', // 无效类型
      title: 'X', // 太短
    });
  } catch (error) {
    if (error instanceof Error) {
      console.log(`Validation Error: ${error.message}`);
    }
  }
}

/**
 * 示例：格式化工具
 * Example: Formatter Utilities
 */
function exampleFormatting() {
  console.log('=== Formatting Examples ===\n');

  // MTC 格式化
  console.log('MTC Formatting:');
  console.log(`  ${Formatter.formatMTC(BigInt(100) * BigInt(10 ** 18))}`);
  console.log(`  ${Formatter.formatMTC(BigInt(1234567) * BigInt(10 ** 15))}`);

  // Tier 格式化
  console.log('\nTier Formatting:');
  for (let i = 1; i <= 4; i++) {
    console.log(`  ${Formatter.formatTier(i)}`);
  }

  // 地址格式化
  console.log('\nAddress Formatting:');
  const address = '0x1234567890abcdef1234567890abcdef12345678';
  console.log(`  Full: ${address}`);
  console.log(`  Short: ${Formatter.formatAddress(address)}`);

  // 状态格式化
  console.log('\nStatus Formatting:');
  console.log(`  ${Formatter.formatStatus('active')}`);
  console.log(`  ${Formatter.formatStatus('pending')}`);
  console.log(`  ${Formatter.formatStatus('completed')}`);

  // 时间戳格式化
  console.log('\nTimestamp Formatting:');
  const now = Math.floor(Date.now() / 1000);
  console.log(`  Now: ${Formatter.formatTimestamp(now)}`);
  console.log(`  Yesterday: ${Formatter.formatTimestamp(now - 86400)}`);

  // 持续时间格式化
  console.log('\nDuration Formatting:');
  console.log(`  ${Formatter.formatDuration(3661)}`);
  console.log(`  ${Formatter.formatDuration(86400 + 3600 + 60)}`);

  // 表格格式化
  console.log('\nTable Formatting:');
  const data = [
    { id: '1', name: 'Agent 001', status: 'Active', reputation: '950' },
    { id: '2', name: 'Agent 002', status: 'Active', reputation: '820' },
    { id: '3', name: 'Agent 003', status: 'Inactive', reputation: '150' },
  ];

  const table = Formatter.formatTable(data, ['id', 'name', 'status', 'reputation']);
  console.log(table);
}

// 运行示例
if (require.main === module) {
  console.log('Meritium Skill Examples\n');
  console.log('Choose an example to run:');
  console.log('1. exampleWorkflow() - Complete workflow');
  console.log('2. exampleErrorHandling() - Error handling');
  console.log('3. exampleFormatting() - Formatting utilities\n');

  // 仅运行格式化示例（不需要网络连接）
  exampleFormatting();
}
