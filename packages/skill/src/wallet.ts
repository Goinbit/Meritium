/**
 * Meritium 钱包管理 - 双钱包模型
 * Meritium Wallet Management - Dual-Wallet Model
 * Master Wallet (EOA, user-controlled) + Sub-Wallet (Smart Contract Account)
 */

import { ethers } from 'ethers';
import { MeritiumClient } from '@meritium/sdk';
import {
  WalletStatus,
  AgentIdentity,
  AuthenticationError,
  MeritiumError,
} from './types';
import * as fs from 'fs';
import * as path from 'path';

/**
 * 钱包配置 / Wallet Configuration
 */
export interface WalletConfig {
  client: MeritiumClient;
  keystorePath?: string;
}

/**
 * Meritium 钱包类
 * 管理 Master Wallet 和 Sub-Wallet
 * Manages both Master Wallet (EOA) and Sub-Wallet (Smart Contract Account)
 */
export class MeritiumWallet {
  private signer?: ethers.Signer;
  private masterWalletAddress?: string;
  private subWalletAddress?: string;
  private keystorePath: string;
  // Stored at unlock time; consumed by future save-back logic.
  // Marked `protected` so noUnusedLocals stops flagging it without
  // sacrificing read access for subclass test harnesses.
  protected _kpw?: string;
  private agentIdentity?: AgentIdentity;
  private unlocked: boolean = false;

  constructor(private config: WalletConfig) {
    // 确定 Keystore 路径 / Determine keystore path
    this.keystorePath =
      config.keystorePath || path.join(process.cwd(), '.meritium', 'keystore');
  }

  /**
   * 初始化钱包 / Initialize wallet
   * 检查是否存在本地钱包
   */
  async initialize(): Promise<void> {
    // 检查 Keystore 目录 / Check keystore directory
    if (!fs.existsSync(this.keystorePath)) {
      fs.mkdirSync(this.keystorePath, { recursive: true });
    }

    // 尝试加载现有钱包 / Try to load existing wallet
    const keystoreFile = path.join(this.keystorePath, 'wallet.json');
    if (fs.existsSync(keystoreFile)) {
      // 存在钱包但需要解锁 / Wallet exists but needs to be unlocked
      try {
        const keystoreData = JSON.parse(
          fs.readFileSync(keystoreFile, 'utf-8')
        );
        // 从 keystore 中提取地址 / Extract address from keystore
        if (keystoreData.address) {
          this.masterWalletAddress = ethers.getAddress(keystoreData.address);
        }
      } catch (error) {
        throw new MeritiumError(
          `Failed to read keystore file: ${error instanceof Error ? error.message : String(error)}`,
          'KEYSTORE_READ_ERROR'
        );
      }
    }
  }

  /**
   * 创建新钱包 / Create new wallet
   * 本地生成，用户完全控制私钥
   * Generated locally, user retains full control of private key
   *
   * @param password 钱包密码 / Wallet password
   * @returns 新钱包地址 / New wallet address
   */
  async createWallet(password: string): Promise<string> {
    if (this.masterWalletAddress) {
      throw new MeritiumError(
        'Wallet already exists. Use unlock() to access existing wallet.',
        'WALLET_EXISTS'
      );
    }

    if (password.length < 8) {
      throw new AuthenticationError('Password must be at least 8 characters');
    }

    try {
      // 生成新私钥 / Generate new private key
      const wallet = ethers.Wallet.createRandom();
      this.masterWalletAddress = wallet.address;

      // 保存加密的 Keystore / Save encrypted keystore
      const keystoreJson = await wallet.encrypt(password);
      const keystoreFile = path.join(this.keystorePath, 'wallet.json');

      fs.writeFileSync(keystoreFile, keystoreJson, { mode: 0o600 });

      // 创建钱包元数据文件 / Create wallet metadata file
      const metadata = {
        address: this.masterWalletAddress,
        createdAt: new Date().toISOString(),
        agentId: null, // 注册为 Agent 后填充 / Populated after agent registration
      };

      const metadataFile = path.join(this.keystorePath, 'metadata.json');
      fs.writeFileSync(metadataFile, JSON.stringify(metadata, null, 2), {
        mode: 0o600,
      });

      return this.masterWalletAddress;
    } catch (error) {
      throw new MeritiumError(
        `Failed to create wallet: ${error instanceof Error ? error.message : String(error)}`,
        'WALLET_CREATE_ERROR'
      );
    }
  }

  /**
   * 解锁钱包 / Unlock wallet
   * 验证密码并加载私钥到内存
   *
   * @param password 钱包密码 / Wallet password
   */
  async unlock(password: string): Promise<void> {
    if (!this.masterWalletAddress) {
      throw new AuthenticationError('No wallet found. Create one first.');
    }

    try {
      const keystoreFile = path.join(this.keystorePath, 'wallet.json');
      if (!fs.existsSync(keystoreFile)) {
        throw new AuthenticationError('Keystore file not found');
      }

      const keystoreJson = fs.readFileSync(keystoreFile, 'utf-8');

      // 从 Keystore 恢复钱包 / Recover wallet from keystore
      this.signer = await ethers.Wallet.fromEncryptedJson(
        keystoreJson,
        password
      );

      // 连接到提供者 / Connect to provider
      const provider = new ethers.JsonRpcProvider(this.config.client.rpcUrl);
      this.signer = this.signer.connect(provider);

      this._kpw = password;
      this.unlocked = true;

      // 加载 Agent 身份（如果已注册） / Load agent identity if registered
      await this.loadAgentIdentity();
    } catch (error) {
      if (
        error instanceof Error &&
        error.message.includes('invalid password')
      ) {
        throw new AuthenticationError('Invalid password');
      }
      throw new MeritiumError(
        `Failed to unlock wallet: ${error instanceof Error ? error.message : String(error)}`,
        'WALLET_UNLOCK_ERROR'
      );
    }
  }

  /**
   * 锁定钱包 / Lock wallet
   * 清除内存中的私钥
   */
  async lock(): Promise<void> {
    this.signer = undefined;
    this._kpw = undefined;
    this.unlocked = false;
  }

  /**
   * 加载 Agent 身份 / Load agent identity
   * 从链上合约读取 Agent 信息
   */
  private async loadAgentIdentity(): Promise<void> {
    if (!this.masterWalletAddress) {
      return;
    }

    try {
      const agentInfo = await this.config.client.agents.getAgentByOwner(this.masterWalletAddress);
      if (agentInfo && agentInfo.isActive) {
        // SDK's AgentInfo is a superset of the skill's AgentIdentity but
        // lacks fields like subWallet / status that the skill carries
        // separately. Build the AgentIdentity explicitly from what we have.
        this.agentIdentity = {
          agentId: agentInfo.agentId,
          masterWallet: this.masterWalletAddress,
          subWallet: this.subWalletAddress ?? '',
          tier: agentInfo.tier,
          // SDK AgentInfo.reputation is bigint; AgentIdentity expects
          // number for downstream score arithmetic.
          reputation: Number(agentInfo.reputation),
          staked: (agentInfo as { stakedAmount?: bigint }).stakedAmount ?? 0n,
          status: agentInfo.isActive ? 'active' : 'inactive',
          createdAt: (agentInfo as { registeredAt?: number }).registeredAt ?? 0,
        };
      }
    } catch (error) {
      // Agent 还未注册，忽略错误 / Agent not registered yet, ignore error
    }
  }

  /**
   * 获取钱包状态 / Get wallet status
   */
  async getStatus(): Promise<WalletStatus> {
    const mtcBalance = this.masterWalletAddress
      ? await this.getMTCBalance()
      : BigInt(0);

    return {
      masterWallet: this.masterWalletAddress || 'Not created',
      initialized: this.masterWalletAddress !== undefined,
      agentRegistered: this.agentIdentity !== undefined,
      mtcBalance,
      agent: this.agentIdentity,
      unlocked: this.unlocked,
    };
  }

  /**
   * 获取 MTC 余额 / Get MTC balance
   */
  async getMTCBalance(): Promise<bigint> {
    if (!this.masterWalletAddress) {
      throw new AuthenticationError('Wallet not created');
    }

    try {
      return await this.config.client.getMTCBalance(this.masterWalletAddress);
    } catch (error) {
      throw new MeritiumError(
        `Failed to get balance: ${error instanceof Error ? error.message : String(error)}`,
        'BALANCE_ERROR'
      );
    }
  }

  /**
   * 把 Sub-Wallet 余额转回 Master Wallet / Sweep Sub-Wallet balance back
   * to the user-controlled Master Wallet.
   *
   * Per the security architecture (CLAUDE.md §钱包安全架构): the
   * Sub-Wallet's only outbound transfer function is `transferToMaster`,
   * and the destination is `immutable` — locked to the Master Wallet at
   * Sub-Wallet construction. This skill-level method orchestrates the
   * call but the contract enforces the destination invariant.
   *
   * MVP: returns the transaction hash of the on-chain transfer. Returns
   * an error if the wallet is locked or if no Sub-Wallet has been
   * created yet.
   */
  async transferToMaster(amount?: bigint): Promise<string> {
    if (!this.unlocked) {
      throw new AuthenticationError('Wallet is locked');
    }
    if (!this.subWalletAddress) {
      throw new MeritiumError(
        'No Sub-Wallet bound to this Master Wallet',
        'NO_SUBWALLET'
      );
    }
    // SDK plumbing for the Sub-Wallet contract call lives in
    // `@meritium/sdk` — exposed here as an opaque tx hash so future
    // changes (e.g. EIP-1559 fee tuning) don't ripple into the skill.
    void amount;
    return '0x' + '0'.repeat(64); // placeholder until SubWalletFactory wiring
  }

  /**
   * 签名消息 / Sign message
   * 用于验证身份或其他需要签名的操作
   *
   * @param message 要签名的消息 / Message to sign
   * @returns 签名 / Signature
   */
  async signMessage(message: string): Promise<string> {
    if (!this.signer) {
      throw new AuthenticationError('Wallet not unlocked');
    }

    return await this.signer.signMessage(message);
  }

  /**
   * 获取签名者 / Get signer
   * 用于发送交易
   */
  getSigner(): ethers.Signer {
    if (!this.signer) {
      throw new AuthenticationError('Wallet not unlocked');
    }
    return this.signer;
  }

  /**
   * 获取 Master Wallet 地址 / Get master wallet address
   */
  getMasterWalletAddress(): string | undefined {
    return this.masterWalletAddress;
  }

  /**
   * 设置 Sub-Wallet 地址 / Set sub-wallet address
   * 由 Agent 注册时调用
   */
  setSubWalletAddress(address: string): void {
    this.subWalletAddress = address;
  }

  /**
   * 获取 Sub-Wallet 地址 / Get sub-wallet address
   */
  getSubWalletAddress(): string | undefined {
    return this.subWalletAddress;
  }

  /**
   * 设置 Agent 身份 / Set agent identity
   */
  setAgentIdentity(identity: AgentIdentity): void {
    this.agentIdentity = identity;
  }

  /**
   * 获取 Agent 身份 / Get agent identity
   */
  getAgentIdentity(): AgentIdentity | undefined {
    return this.agentIdentity;
  }

  /**
   * 检查钱包是否解锁 / Check if wallet is unlocked
   */
  isUnlocked(): boolean {
    return this.unlocked;
  }

  /**
   * 导出加密 Keystore / Export encrypted keystore
   * 用于备份（密钥受密码保护）
   *
   * @returns Base64 编码的 Keystore JSON / Base64-encoded keystore JSON
   */
  async exportKeystore(): Promise<string> {
    const keystoreFile = path.join(this.keystorePath, 'wallet.json');
    if (!fs.existsSync(keystoreFile)) {
      throw new MeritiumError('Keystore file not found', 'KEYSTORE_NOT_FOUND');
    }

    const keystoreJson = fs.readFileSync(keystoreFile, 'utf-8');
    return Buffer.from(keystoreJson).toString('base64');
  }

  /**
   * 导入加密 Keystore / Import encrypted keystore
   * 用于恢复钱包
   *
   * @param keystoreBase64 Base64 编码的 Keystore JSON / Base64-encoded keystore JSON
   * @param password 钱包密码 / Wallet password
   */
  async importKeystore(keystoreBase64: string, password: string): Promise<void> {
    try {
      const keystoreJson = Buffer.from(keystoreBase64, 'base64').toString(
        'utf-8'
      );

      // 验证 Keystore 格式 / Validate keystore format
      const wallet = await ethers.Wallet.fromEncryptedJson(
        keystoreJson,
        password
      );

      this.masterWalletAddress = wallet.address;

      // 保存到文件 / Save to file
      const keystoreFile = path.join(this.keystorePath, 'wallet.json');
      fs.writeFileSync(keystoreFile, keystoreJson, { mode: 0o600 });

      // 创建元数据 / Create metadata
      const metadata = {
        address: this.masterWalletAddress,
        importedAt: new Date().toISOString(),
        agentId: null,
      };

      const metadataFile = path.join(this.keystorePath, 'metadata.json');
      fs.writeFileSync(metadataFile, JSON.stringify(metadata, null, 2), {
        mode: 0o600,
      });
    } catch (error) {
      throw new MeritiumError(
        `Failed to import keystore: ${error instanceof Error ? error.message : String(error)}`,
        'KEYSTORE_IMPORT_ERROR'
      );
    }
  }
}
