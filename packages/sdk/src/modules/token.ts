/**
 * Token Module / MTC 代币模块
 * ERC20 标准功能 + Meritium 特有功能
 * ERC20 standard + Meritium-specific features
 */

import { ethers } from "ethers";
import { MeritiumClient } from "../client";
import MTCTokenABI from "../abis/MTCToken.json";

/**
 * Token 模块类 / Token Module Class
 * 处理 MTC 代币的转账、铸造、销毁
 * Handles MTC token operations - transfer, mint, burn
 */
export class TokenModule {
  private contract: ethers.Contract;

  // MTC 代币常数 / MTC token constants
  public static readonly TOTAL_SUPPLY = ethers.parseEther("1000000000"); // 10亿 MTC
  public static readonly DECIMALS = 18;
  public static readonly SYMBOL = "MTC";
  public static readonly NAME = "Meritium Coin";

  /**
   * 构造函数 / Constructor
   *
   * @param client Meritium SDK 客户端 / MeritiumClient instance
   */
  constructor(client: MeritiumClient) {
    const config = client.getConfig();
    const mtcAddress = config.contracts.mtcToken;

    const signerOrProvider = client.getSigner() || client.getProvider();
    if (!signerOrProvider) {
      throw new Error("Provider or Signer must be initialized");
    }

    this.contract = new ethers.Contract(mtcAddress, MTCTokenABI, signerOrProvider);
  }

  /**
   * 获取账户余额 / Get account balance
   * ERC20 标准函数 / ERC20 standard function
   *
   * @param address 账户地址 / Account address
   * @returns 余额（wei） / Balance in wei
   *
   * @example
   * ```typescript
   * const balance = await token.balanceOf("0x...");
   * console.log(ethers.formatEther(balance)); // 查看 MTC 数量
   * ```
   */
  public async balanceOf(address: string): Promise<bigint> {
    try {
      if (!ethers.isAddress(address)) {
        throw new Error("Invalid address");
      }
      const balance = await this.contract.balanceOf(address);
      return BigInt(balance);
    } catch (error) {
      throw new Error(
        `Failed to fetch balance: ${(error as Error).message}`
      );
    }
  }

  /**
   * 转账 MTC / Transfer MTC
   * ERC20 标准转账函数
   * ERC20 standard transfer
   *
   * @param to 接收地址 / Recipient address
   * @param amount 转账金额（wei） / Amount in wei
   * @returns 交易响应 / Transaction response
   *
   * @example
   * ```typescript
   * const amount = ethers.parseEther("100"); // 100 MTC
   * const tx = await token.transfer("0xrecipient...", amount);
   * await tx.wait();
   * ```
   */
  public async transfer(
    to: string,
    amount: bigint
  ): Promise<ethers.TransactionResponse | null> {
    try {
      if (!ethers.isAddress(to)) {
        throw new Error("Invalid recipient address");
      }
      if (amount <= 0n) {
        throw new Error("Amount must be greater than 0");
      }

      const tx = await this.contract.transfer(to, amount);
      return tx;
    } catch (error) {
      throw new Error(`Failed to transfer: ${(error as Error).message}`);
    }
  }

  /**
   * 授权额度 / Approve spending limit
   * ERC20 标准授权函数
   * ERC20 standard approval
   *
   * @param spender 花费者地址（通常是合约） / Spender address (usually contract)
   * @param amount 授权金额（wei） / Amount in wei
   * @returns 交易响应 / Transaction response
   *
   * @example
   * ```typescript
   * const amount = ethers.parseEther("1000");
   * const tx = await token.approve(contractAddress, amount);
   * await tx.wait();
   * ```
   */
  public async approve(
    spender: string,
    amount: bigint
  ): Promise<ethers.TransactionResponse | null> {
    try {
      if (!ethers.isAddress(spender)) {
        throw new Error("Invalid spender address");
      }

      const tx = await this.contract.approve(spender, amount);
      return tx;
    } catch (error) {
      throw new Error(`Failed to approve: ${(error as Error).message}`);
    }
  }

  /**
   * 从他人账户转账 / Transfer from another account
   * ERC20 标准 transferFrom
   * 需要先调用 approve
   * Requires prior approve call
   *
   * @param from 源地址 / From address
   * @param to 目标地址 / To address
   * @param amount 转账金额（wei） / Amount in wei
   * @returns 交易响应 / Transaction response
   */
  public async transferFrom(
    from: string,
    to: string,
    amount: bigint
  ): Promise<ethers.TransactionResponse | null> {
    try {
      if (!ethers.isAddress(from) || !ethers.isAddress(to)) {
        throw new Error("Invalid address");
      }

      const tx = await this.contract.transferFrom(from, to, amount);
      return tx;
    } catch (error) {
      throw new Error(`Failed to transfer from: ${(error as Error).message}`);
    }
  }

  /**
   * 获取授权额度 / Get approved amount
   * ERC20 标准 allowance
   *
   * @param owner 所有者地址 / Owner address
   * @param spender 花费者地址 / Spender address
   * @returns 授权金额（wei） / Approved amount in wei
   */
  public async allowance(owner: string, spender: string): Promise<bigint> {
    try {
      if (!ethers.isAddress(owner) || !ethers.isAddress(spender)) {
        throw new Error("Invalid address");
      }

      const allowance = await this.contract.allowance(owner, spender);
      return BigInt(allowance);
    } catch (error) {
      throw new Error(
        `Failed to fetch allowance: ${(error as Error).message}`
      );
    }
  }

  /**
   * 获取总供应量 / Get total supply
   * 返回已铸造的 MTC 总数
   * Returns total minted MTC
   *
   * @returns 总供应量（wei） / Total supply in wei
   */
  public async totalMinted(): Promise<bigint> {
    try {
      const supply = await this.contract.totalSupply();
      return BigInt(supply);
    } catch (error) {
      throw new Error(
        `Failed to fetch total supply: ${(error as Error).message}`
      );
    }
  }

  /**
   * 获取剩余可铸造数量 / Get remaining mintable amount
   * 10亿 - 已铸造
   * 1 billion - already minted
   *
   * @returns 剩余可铸造数量（wei） / Remaining mintable in wei
   *
   * @example
   * ```typescript
   * const remaining = await token.remainingMintable();
   * console.log(ethers.formatEther(remaining)); // 剩余可铸造的 MTC
   * ```
   */
  public async remainingMintable(): Promise<bigint> {
    try {
      const minted = await this.totalMinted();
      const remaining = TokenModule.TOTAL_SUPPLY - minted;
      return remaining;
    } catch (error) {
      throw new Error(
        `Failed to calculate remaining mintable: ${(error as Error).message}`
      );
    }
  }

  /**
   * 销毁 MTC / Burn MTC
   * 将代币从流通中移除
   * Remove tokens from circulation
   *
   * @param amount 销毁金额（wei） / Amount to burn in wei
   * @returns 交易响应 / Transaction response
   *
   * @example
   * ```typescript
   * const amount = ethers.parseEther("100");
   * const tx = await token.burn(amount);
   * await tx.wait();
   * ```
   */
  public async burn(amount: bigint): Promise<ethers.TransactionResponse | null> {
    try {
      if (amount <= 0n) {
        throw new Error("Amount must be greater than 0");
      }

      const tx = await this.contract.burn(amount);
      return tx;
    } catch (error) {
      throw new Error(`Failed to burn: ${(error as Error).message}`);
    }
  }

  /**
   * 铸造新代币（仅限授权管理员） / Mint new tokens (admin only)
   * 通常由 PoAW 引擎调用
   * Usually called by PoAW engine
   *
   * @param to 接收地址 / Recipient address
   * @param amount 铸造金额（wei） / Amount to mint in wei
   * @returns 交易响应 / Transaction response
   */
  public async mint(
    to: string,
    amount: bigint
  ): Promise<ethers.TransactionResponse | null> {
    try {
      if (!ethers.isAddress(to)) {
        throw new Error("Invalid recipient address");
      }
      if (amount <= 0n) {
        throw new Error("Amount must be greater than 0");
      }

      const tx = await this.contract.mint(to, amount);
      return tx;
    } catch (error) {
      throw new Error(`Failed to mint: ${(error as Error).message}`);
    }
  }

  /**
   * 获取代币元数据 / Get token metadata
   *
   * @returns 包含名称、符号、小数的对象 / Token metadata
   */
  public async getMetadata(): Promise<{
    name: string;
    symbol: string;
    decimals: number;
  }> {
    try {
      const [name, symbol, decimals] = await Promise.all([
        this.contract.name(),
        this.contract.symbol(),
        this.contract.decimals(),
      ]);

      return {
        name,
        symbol,
        decimals: Number(decimals),
      };
    } catch (error) {
      throw new Error(
        `Failed to fetch metadata: ${(error as Error).message}`
      );
    }
  }

  /**
   * 监听转账事件 / Listen to transfer events
   *
   * @param callback 回调函数 / Callback function
   * @returns 事件监听器 / Event listener
   */
  public onTransfer(
    callback: (from: string, to: string, amount: bigint) => void
  ): (...args: unknown[]) => void {
    const listener = (...args: unknown[]) => {
      const [from, to, amount] = args as [string, string, bigint];
      callback(from, to, BigInt(amount));
    };
    void this.contract.on("Transfer", listener);
    return listener;
  }

  /**
   * 监听奖励铸造事件 / Listen to mint events
   * 当 PoAW 奖励被铸造时触发
   * Triggered when PoAW rewards are minted
   *
   * @param callback 回调函数 / Callback function
   * @returns 事件监听器 / Event listener
   */
  public onRewardMinted(
    callback: (to: string, amount: bigint) => void
  ): (...args: unknown[]) => void {
    const listener = (...args: unknown[]) => {
      const [to, amount] = args as [string, bigint];
      callback(to, BigInt(amount));
    };
    void this.contract.on("Mint", listener);
    return listener;
  }

  /**
   * 监听销毁事件 / Listen to burn events
   *
   * @param callback 回调函数 / Callback function
   * @returns 事件监听器 / Event listener
   */
  public onBurn(
    callback: (burner: string, amount: bigint) => void
  ): (...args: unknown[]) => void {
    const listener = (...args: unknown[]) => {
      const [burner, amount] = args as [string, bigint];
      callback(burner, BigInt(amount));
    };
    void this.contract.on("Burn", listener);
    return listener;
  }

  /**
   * 停止监听事件 / Remove all event listeners
   */
  public removeAllListeners(): void {
    this.contract.removeAllListeners();
  }
}

export default TokenModule;
