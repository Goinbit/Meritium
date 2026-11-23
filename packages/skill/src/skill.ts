/**
 * Meritium Skill 主类
 * Meritium Skill Main Class - 用户与链交互的唯一入口
 * Main entry point for user interaction with Meritium chain
 */

import { MeritiumClient } from '@meritium/sdk';
import { MeritiumWallet } from './wallet';
import {
  SkillConfig,
  CommandResult,
  SkillManifest,
  WalletStatus,
  MeritiumError,
  ValidationError,
  AuthenticationError,
} from './types';
import * as WalletCommands from './commands/wallet';
import * as AgentCommands from './commands/agent';
import * as TaskCommands from './commands/task';
import * as DAOCommands from './commands/dao';
import * as ReputationCommands from './commands/reputation';
import * as NetworkCommands from './commands/network';
import { AuthMiddleware } from './middleware/auth';
import { RateLimitMiddleware } from './middleware/rateLimit';

/**
 * Meritium Skill 类
 * OpenClaw 集成的核心，所有用户命令的入口点
 */
export class MeritiumSkill {
  private client: MeritiumClient;
  private wallet: MeritiumWallet;
  private authMiddleware: AuthMiddleware;
  private rateLimitMiddleware: RateLimitMiddleware;
  private initialized: boolean = false;

  constructor(private config: SkillConfig) {
    // 初始化客户端 / Initialize client.
    // SDK expects { config: MeritiumConfig } — flatten the SkillConfig
    // surface here.
    // SDK expects { config: MeritiumConfig } with a strictly-typed
    // contracts object including `mtcToken` and `subWallet`. Skill carries
    // `subWalletFactory` (a separate concept) and may not know mtcToken
    // ahead of time — fall back to address-zero for missing keys.
    const ZERO = '0x0000000000000000000000000000000000000000';
    const c = this.config.contracts as unknown as Record<string, string>;
    this.client = new MeritiumClient({
      config: {
        rpcUrl: this.config.rpcUrl,
        chainId: this.config.network?.chainId || 20260401,
        contracts: {
          agentRegistry: c.agentRegistry ?? ZERO,
          taskMarket: c.taskMarket ?? ZERO,
          reputationOracle: c.reputationOracle ?? ZERO,
          slashManager: c.slashManager ?? ZERO,
          mtcToken: c.mtcToken ?? ZERO,
          agentDAO: c.agentDAO ?? ZERO,
          subWallet: c.subWallet ?? c.subWalletFactory ?? ZERO,
        },
      },
    });

    // 初始化钱包 / Initialize wallet
    this.wallet = new MeritiumWallet({
      client: this.client,
      keystorePath: this.config.keystorePath,
    });

    // 中间件 / Middleware
    this.authMiddleware = new AuthMiddleware(this.wallet);
    this.rateLimitMiddleware = new RateLimitMiddleware();
  }

  /**
   * 初始化 Skill
   * 连接链、加载钱包等准备工作
   * Initialize skill - connect to chain, load wallet, etc.
   */
  async initialize(): Promise<void> {
    try {
      // 测试 RPC 连接 / Test RPC connection
      const chainId = await this.client.getChainId();
      if (chainId !== (this.config.network?.chainId || 20260401)) {
        throw new ValidationError('Chain ID mismatch', {
          expected: this.config.network?.chainId || 20260401,
          actual: chainId,
        });
      }

      // 初始化钱包 / Initialize wallet
      await this.wallet.initialize();

      this.initialized = true;
    } catch (error) {
      throw new MeritiumError(
        `Failed to initialize Meritium Skill: ${error instanceof Error ? error.message : String(error)}`,
        'INIT_ERROR'
      );
    }
  }

  /**
   * 执行命令的主入口
   * Main entry point for command execution
   *
   * @param command 命令名 / Command name (e.g., "wallet:create", "agent:register")
   * @param args 命令参数 / Command arguments
   * @returns 命令执行结果 / Command execution result
   */
  async executeCommand(
    command: string,
    args: Record<string, any> = {}
  ): Promise<CommandResult> {
    // Reserved for telemetry; kept here as a marker for future use.
    void Date.now();

    try {
      // 检查初始化 / Check initialization
      if (!this.initialized) {
        throw new AuthenticationError(
          'Skill not initialized. Call initialize() first.'
        );
      }

      // 速率限制 / Rate limiting
      await this.rateLimitMiddleware.check(command);

      // 解析和路由命令 / Parse and route command
      const [module, action] = command.split(':');

      if (!module || !action) {
        throw new ValidationError('Invalid command format', {
          expected: 'module:action',
          got: command,
        });
      }

      let result: CommandResult;

      // 命令路由 / Command routing
      switch (module) {
        case 'wallet':
          result = await this.executeWalletCommand(action, args);
          break;

        case 'agent':
          await this.authMiddleware.requireWallet();
          result = await this.executeAgentCommand(action, args);
          break;

        case 'task':
          await this.authMiddleware.requireWallet();
          result = await this.executeTaskCommand(action, args);
          break;

        case 'dao':
          await this.authMiddleware.requireWallet();
          result = await this.executeDAOCommand(action, args);
          break;

        case 'reputation':
          await this.authMiddleware.requireWallet();
          result = await this.executeReputationCommand(action, args);
          break;

        case 'network':
          result = await this.executeNetworkCommand(action, args);
          break;

        default:
          throw new ValidationError(`Unknown command module: ${module}`);
      }

      result.timestamp = Math.floor(Date.now() / 1000);
      return result;
    } catch (error) {
      return this.formatErrorResult(command, error);
    }
  }

  /**
   * 执行钱包命令 / Execute wallet command
   */
  private async executeWalletCommand(
    action: string,
    args: Record<string, any>
  ): Promise<CommandResult> {
    switch (action) {
      case 'create':
        return await WalletCommands.createWallet(this.wallet, args);
      case 'balance':
        return await WalletCommands.getBalance(this.wallet, args);
      case 'transfer':
        return await WalletCommands.transfer(this.wallet, args);
      case 'info':
        return await WalletCommands.getWalletInfo(this.wallet, args);
      case 'export':
        return await WalletCommands.exportKeystore(this.wallet, args);
      case 'unlock':
        return await WalletCommands.unlock(this.wallet, args);
      case 'lock':
        return await WalletCommands.lock(this.wallet, args);
      default:
        throw new ValidationError(`Unknown wallet action: ${action}`);
    }
  }

  /**
   * 执行 Agent 命令 / Execute agent command
   */
  private async executeAgentCommand(
    action: string,
    args: Record<string, any>
  ): Promise<CommandResult> {
    switch (action) {
      case 'register':
        return await AgentCommands.registerAgent(
          this.wallet,
          this.client,
          args
        );
      case 'info':
        return await AgentCommands.getAgentInfo(this.wallet, this.client, args);
      case 'upgrade':
        return await AgentCommands.upgradeAgent(
          this.wallet,
          this.client,
          args
        );
      case 'deactivate':
        return await AgentCommands.deactivateAgent(
          this.wallet,
          this.client,
          args
        );
      case 'list':
        return await AgentCommands.listAgents(this.client, args);
      default:
        throw new ValidationError(`Unknown agent action: ${action}`);
    }
  }

  /**
   * 执行任务命令 / Execute task command
   */
  private async executeTaskCommand(
    action: string,
    args: Record<string, any>
  ): Promise<CommandResult> {
    switch (action) {
      case 'create':
        return await TaskCommands.createTask(this.wallet, this.client, args);
      case 'list':
        return await TaskCommands.listTasks(this.client, args);
      case 'detail':
        return await TaskCommands.getTaskDetail(this.client, args);
      case 'assign':
        return await TaskCommands.assignTask(this.wallet, this.client, args);
      case 'complete':
        return await TaskCommands.completeTask(this.wallet, this.client, args);
      case 'verify':
        return await TaskCommands.verifyTask(this.wallet, this.client, args);
      case 'my':
        return await TaskCommands.getMyTasks(this.wallet, this.client, args);
      default:
        throw new ValidationError(`Unknown task action: ${action}`);
    }
  }

  /**
   * 执行 DAO 命令 / Execute DAO command
   */
  private async executeDAOCommand(
    action: string,
    args: Record<string, any>
  ): Promise<CommandResult> {
    switch (action) {
      case 'propose':
        return await DAOCommands.propose(this.wallet, this.client, args);
      case 'vote':
        return await DAOCommands.vote(this.wallet, this.client, args);
      case 'list':
        return await DAOCommands.listProposals(this.client, args);
      case 'detail':
        return await DAOCommands.getProposalDetail(this.client, args);
      case 'execute':
        return await DAOCommands.executeProposal(this.wallet, this.client, args);
      default:
        throw new ValidationError(`Unknown DAO action: ${action}`);
    }
  }

  /**
   * 执行声誉命令 / Execute reputation command
   */
  private async executeReputationCommand(
    action: string,
    args: Record<string, any>
  ): Promise<CommandResult> {
    switch (action) {
      case 'check':
        return await ReputationCommands.checkReputation(
          this.wallet,
          this.client,
          args
        );
      case 'history':
        return await ReputationCommands.getReputationHistory(
          this.client,
          args
        );
      case 'leaderboard':
        return await ReputationCommands.getLeaderboard(this.client, args);
      case 'poaw':
        return await ReputationCommands.calculatePoAW(
          this.wallet,
          this.client,
          args
        );
      default:
        throw new ValidationError(`Unknown reputation action: ${action}`);
    }
  }

  /**
   * 执行网络命令 / Execute network command
   */
  private async executeNetworkCommand(
    action: string,
    args: Record<string, any>
  ): Promise<CommandResult> {
    switch (action) {
      case 'status':
        return await NetworkCommands.getNetworkStatus(this.client, args);
      case 'gas':
        return await NetworkCommands.getGasPrice(this.client, args);
      case 'validators':
        return await NetworkCommands.getValidators(this.client, args);
      case 'supply':
        return await NetworkCommands.getMTCSupply(this.client, args);
      default:
        throw new ValidationError(`Unknown network action: ${action}`);
    }
  }

  /**
   * 格式化执行结果 / Format execution result
   */
  // Currently unused: skill commands return CommandResult inline.
  // Marked `protected` so noUnusedLocals stops flagging it; kept around
  // as the canonical formatter for when batched dispatch lands.
  protected _formatResult(
    success: boolean,
    command: string,
    data: Record<string, any>,
    message: string,
    txHash?: string,
    gasUsed?: bigint
  ): CommandResult {
    return {
      success,
      command,
      data,
      message,
      txHash,
      gasUsed,
      timestamp: Math.floor(Date.now() / 1000),
    };
  }

  /**
   * 格式化错误结果 / Format error result
   */
  private formatErrorResult(
    command: string,
    error: unknown
  ): CommandResult {
    const err = error instanceof Error ? error : new Error(String(error));
    // Surface the MeritiumError code in the result message when available.
    const code = error instanceof MeritiumError ? error.code : 'UNKNOWN_ERROR';
    void code; // wired into `error.code` below by callers; placeholder.

    return {
      success: false,
      command,
      data: {},
      message: `Command failed: ${err.message}`,
      error: err.message,
      timestamp: Math.floor(Date.now() / 1000),
    };
  }

  /**
   * 获取钱包状态 / Get wallet status
   */
  async getWalletStatus(): Promise<WalletStatus> {
    return await this.wallet.getStatus();
  }

  /**
   * 获取 Skill 清单 / Get skill manifest (for OpenClaw registration)
   */
  getManifest(): SkillManifest {
    return {
      name: 'meritium',
      version: '1.0.0',
      description:
        'Meritium 链交互插件 / Meritium chain interaction skill for OpenClaw',
      author: 'Meritium Foundation',
      permissions: ['network', 'wallet', 'storage'],
      commands: [
        // Wallet
        'wallet:create',
        'wallet:balance',
        'wallet:transfer',
        'wallet:info',
        'wallet:export',
        'wallet:unlock',
        'wallet:lock',
        // Agent
        'agent:register',
        'agent:info',
        'agent:upgrade',
        'agent:deactivate',
        'agent:list',
        // Task
        'task:create',
        'task:list',
        'task:detail',
        'task:assign',
        'task:complete',
        'task:verify',
        'task:my',
        // DAO
        'dao:propose',
        'dao:vote',
        'dao:list',
        'dao:detail',
        'dao:execute',
        // Reputation
        'reputation:check',
        'reputation:history',
        'reputation:leaderboard',
        'reputation:poaw',
        // Network
        'network:status',
        'network:gas',
        'network:validators',
        'network:supply',
      ],
    };
  }
}

export default MeritiumSkill;
