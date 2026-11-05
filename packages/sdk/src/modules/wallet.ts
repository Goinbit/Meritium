/**
 * Wallet Module / Sub-Wallet 钱包模块
 * Sub-Wallet 管理 - 创建、转账、限额控制
 * Sub-Wallet management - creation, transfers, limit control
 */

import { ethers } from "ethers";
import { MeritiumClient } from "../client";
import SubWalletABI from "../abis/SubWallet.json";

/**
 * Sub-Wallet 信息接口 / Sub-Wallet Information Interface
 */
export interface SubWalletInfo {
  address: string;
  masterWallet: string;
  operator: string;
  dailyGasLimit: bigint;
  gasUsedToday: bigint;
  balance: bigint;
}

/**
 * Wallet 模块类 / Wallet Module Class
 * 管理 Sub-Wallet 的生命周期和权限
 * Manages Sub-Wallet lifecycle and permissions
 */
export class WalletModule {
  private contract: ethers.Contract;
  private client: MeritiumClient;

  /**
   * 构造函数 / Constructor
   *
   * @param factoryAddress Sub-Wallet Factory 合约地址 / Factory address
   *   (currently informational; reserved for future Factory-aware lookups)
   * @param client Meritium SDK 客户端 / MeritiumClient instance
   */
  constructor(_factoryAddress: string, client: MeritiumClient) {
    this.client = client;

    // 工厂合约初始化（简化版，实际需要完整 ABI）
    const signerOrProvider = client.getSigner() || client.getProvider();
    if (!signerOrProvider) {
      throw new Error("Provider or Signer must be initialized");
    }

    // 这里使用简化的工厂 ABI，实际应该有完整的
    this.contract = new ethers.Contract(
      _factoryAddress,
      ["function createSubWallet(address masterWallet, address operator) returns (address)"],
      signerOrProvider
    );
  }

  /**
   * 创建 Sub-Wallet / Create a new Sub-Wallet
   * 由 OpenClaw 创建，绑定 Master Wallet
   * Created by OpenClaw, bound to Master Wallet
   *
   * @param masterWallet Master Wallet 地址 / Master wallet address
   * @param operator Operator 地址（通常是 OpenClaw） / Operator address
   * @returns Sub-Wallet 地址 / Sub-Wallet address
   *
   * @example
   * ```typescript
   * const subWalletAddress = await wallet.createSubWallet(
   *   "0xmaster...",
   *   "0xopenclaw..."
   * );
   * ```
   */
  public async createSubWallet(
    masterWallet: string,
    operator: string
  ): Promise<string> {
    try {
      if (!ethers.isAddress(masterWallet) || !ethers.isAddress(operator)) {
        throw new Error("Invalid address format");
      }

      const tx = await this.contract.createSubWallet(masterWallet, operator);
      const receipt = await tx.wait();

      if (!receipt) {
        throw new Error("Transaction failed");
      }

      // 解析合约创建地址（需要从日志中提取）
      // 实际实现中应该解析事件日志
      return receipt.to || "";
    } catch (error) {
      throw new Error(
        `Failed to create Sub-Wallet: ${(error as Error).message}`
      );
    }
  }

  /**
   * 转账到 Master Wallet / Transfer to master wallet
   * Sub-Wallet 唯一的对外转账方式，目标地址不可变
   * Only way to transfer out, destination immutable
   *
   * @param subWalletAddress Sub-Wallet 地址 / Sub-Wallet address
   * @param amount 转账金额（wei） / Amount in wei
   * @returns 交易响应 / Transaction response
   *
   * @example
   * ```typescript
   * const tx = await wallet.transferToMaster(subWalletAddress, amount);
   * await tx.wait();
   * ```
   */
  public async transferToMaster(
    subWalletAddress: string,
    amount: bigint
  ): Promise<ethers.TransactionResponse | null> {
    try {
      if (!ethers.isAddress(subWalletAddress)) {
        throw new Error("Invalid Sub-Wallet address");
      }

      const subWallet = new ethers.Contract(
        subWalletAddress,
        SubWalletABI,
        this.client.getSigner() || this.client.getProvider()
      );

      const tx = await subWallet.transferToMaster(amount);
      return tx;
    } catch (error) {
      throw new Error(
        `Failed to transfer to master: ${(error as Error).message}`
      );
    }
  }

  /**
   * 获取 Sub-Wallet 信息 / Get Sub-Wallet information
   *
   * @param address Sub-Wallet 地址 / Sub-Wallet address
   * @returns Sub-Wallet 信息对象 / SubWalletInfo object
   */
  public async getSubWalletInfo(address: string): Promise<SubWalletInfo> {
    try {
      if (!ethers.isAddress(address)) {
        throw new Error("Invalid address");
      }

      const subWallet = new ethers.Contract(
        address,
        SubWalletABI,
        this.client.getProvider()
      );

      const [masterWallet, operator, dailyGasLimit, gasUsedToday, balance] =
        await Promise.all([
          subWallet.masterWallet(),
          subWallet.operator(),
          subWallet.dailyGasLimit(),
          subWallet.gasUsedToday(),
          subWallet.getBalance(),
        ]);

      return {
        address,
        masterWallet,
        operator,
        dailyGasLimit: BigInt(dailyGasLimit),
        gasUsedToday: BigInt(gasUsedToday),
        balance: BigInt(balance),
      };
    } catch (error) {
      throw new Error(
        `Failed to fetch Sub-Wallet info: ${(error as Error).message}`
      );
    }
  }

  /**
   * 设置每日 Gas 限额 / Set daily gas limit
   * 限制 Sub-Wallet 每天的 Gas 消耗
   * Limits daily gas spending
   *
   * @param subWalletAddress Sub-Wallet 地址 / Sub-Wallet address
   * @param limit Gas 限额（wei） / Gas limit in wei
   * @returns 交易响应 / Transaction response
   */
  public async setDailyGasLimit(
    subWalletAddress: string,
    limit: bigint
  ): Promise<ethers.TransactionResponse | null> {
    try {
      const subWallet = new ethers.Contract(
        subWalletAddress,
        SubWalletABI,
        this.client.getSigner() || this.client.getProvider()
      );

      const tx = await subWallet.setDailyGasLimit(limit);
      return tx;
    } catch (error) {
      throw new Error(
        `Failed to set daily gas limit: ${(error as Error).message}`
      );
    }
  }

  /**
   * 添加白名单合约 / Add whitelisted contract
   * 允许 Sub-Wallet 与特定合约交互
   * Allows Sub-Wallet to interact with specific contracts
   *
   * @param subWalletAddress Sub-Wallet 地址 / Sub-Wallet address
   * @param contract 合约地址 / Contract address
   * @returns 交易响应 / Transaction response
   */
  public async addWhitelistedContract(
    subWalletAddress: string,
    contract: string
  ): Promise<ethers.TransactionResponse | null> {
    try {
      if (!ethers.isAddress(contract)) {
        throw new Error("Invalid contract address");
      }

      const subWallet = new ethers.Contract(
        subWalletAddress,
        SubWalletABI,
        this.client.getSigner() || this.client.getProvider()
      );

      const tx = await subWallet.addWhitelistedContract(contract);
      return tx;
    } catch (error) {
      throw new Error(
        `Failed to add whitelisted contract: ${(error as Error).message}`
      );
    }
  }

  /**
   * 移除白名单合约 / Remove whitelisted contract
   *
   * @param subWalletAddress Sub-Wallet 地址 / Sub-Wallet address
   * @param contract 合约地址 / Contract address
   * @returns 交易响应 / Transaction response
   */
  public async removeWhitelistedContract(
    subWalletAddress: string,
    contract: string
  ): Promise<ethers.TransactionResponse | null> {
    try {
      const subWallet = new ethers.Contract(
        subWalletAddress,
        SubWalletABI,
        this.client.getSigner() || this.client.getProvider()
      );

      const tx = await subWallet.removeWhitelistedContract(contract);
      return tx;
    } catch (error) {
      throw new Error(
        `Failed to remove whitelisted contract: ${(error as Error).message}`
      );
    }
  }

  /**
   * 获取 Sub-Wallet 余额 / Get Sub-Wallet balance
   *
   * @param subWalletAddress Sub-Wallet 地址 / Sub-Wallet address
   * @returns 余额（wei） / Balance in wei
   */
  public async getBalance(subWalletAddress: string): Promise<bigint> {
    try {
      if (!ethers.isAddress(subWalletAddress)) {
        throw new Error("Invalid address");
      }

      const provider = this.client.getProvider();
      if (!provider) {
        throw new Error("Provider not initialized");
      }

      const balance = await provider.getBalance(subWalletAddress);
      return balance;
    } catch (error) {
      throw new Error(
        `Failed to fetch balance: ${(error as Error).message}`
      );
    }
  }

  /**
   * 监听转账到 Master 事件 / Listen to transfer to master events
   *
   * @param callback 回调函数 / Callback function
   * @returns 事件监听器 / Event listener
   */
  public onTransferToMaster(
    callback: (masterWallet: string, amount: bigint) => void
  ): (...args: unknown[]) => void {
    const listener = (...args: unknown[]) => {
      const [to, amount] = args as [string, bigint];
      callback(to, BigInt(amount));
    };
    void this.contract.on("TransferToMaster", listener);
    return listener;
  }
}

export default WalletModule;
