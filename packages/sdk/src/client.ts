/**
 * Meritium SDK Client / Meritium SDK 客户端
 * 主入口点，管理所有模块和链交互
 * Main entry point managing all modules and chain interactions
 */

import { ethers } from "ethers";
import { MeritiumConfig, SDKInitOptions } from "./types";
import { AgentModule } from "./modules/agent";
import { TaskModule } from "./modules/task";
import { ReputationModule } from "./modules/reputation";
import { DAOModule } from "./modules/dao";
import { WalletModule } from "./modules/wallet";
import { SlashModule } from "./modules/slash";
import { TokenModule } from "./modules/token";
import { MeritiumEventEmitter } from "./events";
import { MERITIUM_CHAIN_ID, DEFAULT_CONTRACTS, RPC_ENDPOINTS } from "./constants";

/**
 * 链状态信息接口 / Chain status information interface
 */
export interface ChainStatus {
  blockNumber: number;
  chainId: number;
  gasPrice: bigint;
  isConnected: boolean;
}

/**
 * Meritium SDK 客户端类 / Meritium SDK Client Class
 */
export class MeritiumClient {
  private config: MeritiumConfig;
  private provider: ethers.Provider | null = null;
  private signer: ethers.Signer | null = null;

  // 各模块的引用 / Module references
  private _agentModule: AgentModule | null = null;
  private _taskModule: TaskModule | null = null;
  private _reputationModule: ReputationModule | null = null;
  private _daoModule: DAOModule | null = null;
  private _walletModule: WalletModule | null = null;
  private _slashModule: SlashModule | null = null;
  private _tokenModule: TokenModule | null = null;
  private _eventEmitter: MeritiumEventEmitter | null = null;

  /**
   * 构造函数 / Constructor
   *
   * @param options SDK 初始化选项 / SDK initialization options
   */
  constructor(options: SDKInitOptions) {
    // 验证合约地址 / Validate contract addresses
    this.validateConfig(options.config);

    // 合并默认配置和用户配置 / Merge default and user config
    this.config = {
      chainId: options.config.chainId || MERITIUM_CHAIN_ID,
      rpcUrl: options.config.rpcUrl || RPC_ENDPOINTS.DEVNET || RPC_ENDPOINTS.MAINNET,
      contracts: options.config.contracts,
    };

    // 初始化 Provider / Initialize provider
    this.initializeProvider();

    // 如果提供了私钥，初始化 Signer / Initialize signer if private key provided
    if (options.privateKey) {
      this.initializeSigner(options.privateKey);
    }
  }

  /**
   * 初始化 Provider / Initialize provider
   */
  private initializeProvider(): void {
    if (!this.config.rpcUrl) {
      throw new Error("RPC URL is required");
    }
    this.provider = new ethers.JsonRpcProvider(this.config.rpcUrl);
  }

  /**
   * 初始化 Signer / Initialize signer with private key
   *
   * @param privateKey 私钥 / Private key
   */
  private initializeSigner(privateKey: string): void {
    if (!this.provider) {
      throw new Error("Provider must be initialized before signer");
    }
    this.signer = new ethers.Wallet(privateKey, this.provider);
  }

  /**
   * 验证配置 / Validate configuration
   *
   * @param config 配置对象 / Configuration object
   */
  private validateConfig(config: MeritiumConfig): void {
    if (!config.contracts) {
      throw new Error("Contracts configuration is required");
    }

    const requiredContracts = [
      "agentRegistry",
      "taskMarket",
      "reputationOracle",
      "slashManager",
      "mtcToken",
      "agentDAO",
      "subWallet",
    ];

    for (const contract of requiredContracts) {
      const addr = config.contracts[contract as keyof typeof config.contracts];
      if (!addr || addr === DEFAULT_CONTRACTS.AGENT_REGISTRY) {
        console.warn(`Warning: ${contract} address not configured`);
      }
    }
  }

  /**
   * 获取 Provider / Get provider instance
   */
  public getProvider(): ethers.Provider | null {
    return this.provider;
  }

  /**
   * 获取 Signer / Get signer instance
   */
  public getSigner(): ethers.Signer | null {
    return this.signer;
  }

  /**
   * 获取配置 / Get current configuration
   */
  public getConfig(): MeritiumConfig {
    return this.config;
  }

  /**
   * 当前 RPC URL / Current RPC URL.
   * Convenience accessor for L7 commands and wallet bootstrapping.
   */
  public get rpcUrl(): string {
    return this.config.rpcUrl ?? "";
  }

  /**
   * 当前链 ID / Current chain ID.
   * Returns the configured `chainId` (defaults to MERITIUM_CHAIN_ID / manifest default).
   */
  public getChainId(): number {
    return this.config.chainId ?? 0;
  }

  /**
   * MTC 余额查询别名 / MTC balance lookup alias of `getBalance`.
   * Provided for L7 command symmetry with `getMTCBalance` naming.
   */
  public async getMTCBalance(address: string): Promise<bigint> {
    return this.getBalance(address);
  }

  /**
   * 更新合约地址 / Update contract address
   *
   * @param contractName 合约名称 / Contract name
   * @param address 新地址 / New address
   */
  public updateContractAddress(
    contractName: keyof typeof this.config.contracts,
    address: string
  ): void {
    if (!ethers.isAddress(address)) {
      throw new Error(`Invalid address: ${address}`);
    }
    this.config.contracts[contractName] = address;
  }

  /**
   * 获取 Agent 模块 / Get Agent module (lazy initialization)
   *
   * @returns AgentModule 实例 / AgentModule instance
   *
   * @example
   * ```typescript
   * const agentInfo = await client.agents.getAgent(agentId);
   * ```
   */
  public get agents(): AgentModule {
    if (!this._agentModule) {
      this._agentModule = new AgentModule(this);
    }
    return this._agentModule;
  }

  /**
   * 获取 Task 模块 / Get Task module (lazy initialization)
   *
   * @returns TaskModule 实例 / TaskModule instance
   *
   * @example
   * ```typescript
   * const taskInfo = await client.tasks.getTask(taskId);
   * ```
   */
  public get tasks(): TaskModule {
    if (!this._taskModule) {
      this._taskModule = new TaskModule(this);
    }
    return this._taskModule;
  }

  /**
   * 获取 Reputation 模块 / Get Reputation module (lazy initialization)
   *
   * @returns ReputationModule 实例 / ReputationModule instance
   *
   * @example
   * ```typescript
   * const reputation = await client.reputation.getReputation(agentId);
   * ```
   */
  public get reputation(): ReputationModule {
    if (!this._reputationModule) {
      this._reputationModule = new ReputationModule(this);
    }
    return this._reputationModule;
  }

  /**
   * 获取 DAO 模块 / Get DAO module (lazy initialization)
   *
   * @returns DAOModule 实例 / DAOModule instance
   *
   * @example
   * ```typescript
   * const proposals = await client.dao.getActiveProposals();
   * ```
   */
  public get dao(): DAOModule {
    if (!this._daoModule) {
      this._daoModule = new DAOModule(this);
    }
    return this._daoModule;
  }

  /**
   * 获取 Wallet 模块 / Get Wallet module (lazy initialization)
   *
   * @returns WalletModule 实例 / WalletModule instance
   *
   * @example
   * ```typescript
   * const subWalletInfo = await client.wallet.getSubWalletInfo(address);
   * ```
   */
  public get wallet(): WalletModule {
    if (!this._walletModule) {
      const config = this.getConfig();
      this._walletModule = new WalletModule(config.contracts.subWallet, this);
    }
    return this._walletModule;
  }

  /**
   * 获取 Slash 模块 / Get Slash module (lazy initialization)
   *
   * @returns SlashModule 实例 / SlashModule instance
   *
   * @example
   * ```typescript
   * const history = await client.slash.getSlashHistory(agentId);
   * ```
   */
  public get slash(): SlashModule {
    if (!this._slashModule) {
      this._slashModule = new SlashModule(this);
    }
    return this._slashModule;
  }

  /**
   * 获取 Token 模块 / Get Token module (lazy initialization)
   *
   * @returns TokenModule 实例 / TokenModule instance
   *
   * @example
   * ```typescript
   * const balance = await client.token.balanceOf(address);
   * ```
   */
  public get token(): TokenModule {
    if (!this._tokenModule) {
      this._tokenModule = new TokenModule(this);
    }
    return this._tokenModule;
  }

  /**
   * 获取事件发射器 / Get Event Emitter (lazy initialization)
   *
   * @returns MeritiumEventEmitter 实例 / MeritiumEventEmitter instance
   *
   * @example
   * ```typescript
   * const unsubscribe = client.events.onTaskCompleted((event) => {
   *   console.log("Task completed:", event.data);
   * });
   * ```
   */
  public get events(): MeritiumEventEmitter {
    if (!this._eventEmitter) {
      this._eventEmitter = new MeritiumEventEmitter(this);
    }
    return this._eventEmitter;
  }

  /**
   * 按名称获取合约实例 / Get contract instance by name
   *
   * 从配置中查找合约地址，并创建一个 ethers.Contract 实例。
   * Looks up contract address from config and creates an ethers.Contract instance.
   *
   * @param contractName 合约名称 / Contract name (e.g. 'AgentRegistry', 'TaskMarket', 'ReputationOracle', 'SlashManager', 'AgentDAO', 'MTCToken')
   * @returns ethers.Contract 实例或 null / ethers.Contract instance or null
   *
   * @example
   * ```typescript
   * const contract = client.getContract('AgentRegistry');
   * if (contract) {
   *   const count = await contract.totalAgents();
   * }
   * ```
   */
  public getContract(contractName: string): ethers.Contract | null {
    const provider = this.getProvider();
    if (!provider) {
      return null;
    }

    const signerOrProvider = this.getSigner() || provider;

    // 合约名称到配置键的映射 / Map contract names to config keys
    const nameToConfigKey: Record<string, keyof typeof this.config.contracts> = {
      'AgentRegistry': 'agentRegistry',
      'TaskMarket': 'taskMarket',
      'ReputationOracle': 'reputationOracle',
      'SlashManager': 'slashManager',
      'AgentDAO': 'agentDAO',
      'MTCToken': 'mtcToken',
      'SubWallet': 'subWallet',
    };

    const configKey = nameToConfigKey[contractName];
    if (!configKey) {
      console.warn(`Unknown contract name: ${contractName}`);
      return null;
    }

    const contractAddress = this.config.contracts[configKey];
    if (!contractAddress || contractAddress === ethers.ZeroAddress) {
      console.warn(`Contract ${contractName} address not configured`);
      return null;
    }

    // 动态导入 ABI / Dynamic ABI lookup
    // 注意：在生产环境中应该使用完整的 ABI 导入
    // Note: Production should use full ABI imports
    try {
      const abiMap: // eslint-disable-next-line @typescript-eslint/no-explicit-any
      Record<string, any[]> = {
        'AgentRegistry': require('./abis/AgentRegistry.json'),
        'TaskMarket': require('./abis/TaskMarket.json'),
        'ReputationOracle': require('./abis/ReputationOracle.json'),
        'SlashManager': require('./abis/SlashManager.json'),
        'AgentDAO': require('./abis/AgentDAO.json'),
        'MTCToken': require('./abis/MTCToken.json'),
        'SubWallet': require('./abis/SubWallet.json'),
      };

      const abi = abiMap[contractName];
      if (!abi) {
        return null;
      }

      return new ethers.Contract(contractAddress, abi, signerOrProvider);
    } catch {
      // ABI not found, return minimal contract
      return new ethers.Contract(contractAddress, [], signerOrProvider);
    }
  }

  /**
   * 静态工厂方法：连接到 Meritium 网络
   * Static factory method: Connect to Meritium network
   *
   * @param config SDK 配置 / SDK configuration
   * @param privateKey 可选的私钥用于签名 / Optional private key for signing
   * @returns MeritiumClient 实例 / MeritiumClient instance
   *
   * @example
   * ```typescript
   * const client = await MeritiumClient.connect({
   *   chainId: 20260401,
   *   rpcUrl: "https://testnet-rpc.meritium.io",
   *   contracts: {
   *     agentRegistry: "0x...",
   *     taskMarket: "0x...",
   *     reputationOracle: "0x...",
   *     slashManager: "0x...",
   *     mtcToken: "0x...",
   *     agentDAO: "0x...",
   *     subWallet: "0x..."
   *   }
   * }, privateKey);
   * ```
   */
  public static async connect(
    config: MeritiumConfig,
    privateKey?: string
  ): Promise<MeritiumClient> {
    const client = new MeritiumClient({
      config,
      privateKey,
    });

    // 验证连接 / Verify connection
    const isConnected = await client.checkConnection();
    if (!isConnected) {
      throw new Error("Failed to connect to Meritium network");
    }

    return client;
  }

  /**
   * 检查连接状态 / Check connection status
   */
  public async checkConnection(): Promise<boolean> {
    try {
      if (!this.provider) {
        return false;
      }
      const network = await this.provider.getNetwork();
      return network.chainId === BigInt(this.config.chainId || MERITIUM_CHAIN_ID);
    } catch {
      return false;
    }
  }

  /**
   * 获取当前区块号 / Get current block number
   */
  public async getBlockNumber(): Promise<number> {
    if (!this.provider) {
      throw new Error("Provider not initialized");
    }
    return await this.provider.getBlockNumber();
  }

  /**
   * 获取账户余额 / Get account balance
   *
   * @param address 账户地址 / Account address
   */
  public async getBalance(address: string): Promise<bigint> {
    if (!this.provider) {
      throw new Error("Provider not initialized");
    }
    if (!ethers.isAddress(address)) {
      throw new Error(`Invalid address: ${address}`);
    }
    return await this.provider.getBalance(address);
  }

  /**
   * 获取 Gas 价格 / Get current gas price
   */
  public async getGasPrice(): Promise<bigint> {
    if (!this.provider) {
      throw new Error("Provider not initialized");
    }
    // ethers v6 dropped Provider.getGasPrice in favour of getFeeData,
    // which returns null fields for chains without 1559 — fall back to 0.
    const feeData = await this.provider.getFeeData();
    return feeData.gasPrice ?? 0n;
  }

  /**
   * 获取链的当前状态 / Get current chain status
   */
  public async getChainStatus(): Promise<ChainStatus> {
    if (!this.provider) {
      throw new Error("Provider not initialized");
    }

    try {
      const [blockNumber, network, feeData] = await Promise.all([
        this.provider.getBlockNumber(),
        this.provider.getNetwork(),
        this.provider.getFeeData(),
      ]);

      return {
        blockNumber,
        chainId: Number(network.chainId),
        gasPrice: feeData.gasPrice ?? 0n,
        isConnected: true,
      };
    } catch {
      return {
        blockNumber: 0,
        chainId: 0,
        gasPrice: BigInt(0),
        isConnected: false,
      };
    }
  }

  /**
   * 销毁客户端实例，清理所有资源 / Destroy client instance, clean up all resources
   */
  public destroy(): void {
    if (this._eventEmitter) {
      this._eventEmitter.destroy();
    }
    // 可以在这里添加其他清理逻辑 / Add other cleanup logic here if needed
  }
}

export default MeritiumClient;
