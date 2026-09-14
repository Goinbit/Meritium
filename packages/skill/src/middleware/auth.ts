/**
 * 认证中间件
 * Authentication Middleware
 */

import { MeritiumWallet } from '../wallet';
import { AuthenticationError, ValidationError } from '../types';

/**
 * 认证中间件类
 * Handles wallet and agent authentication checks
 */
export class AuthMiddleware {
  constructor(private wallet: MeritiumWallet) {}

  /**
   * 检查钱包是否已初始化和解锁
   * Check if wallet is initialized and unlocked
   */
  async requireWallet(): Promise<void> {
    const masterWallet = this.wallet.getMasterWalletAddress();

    if (!masterWallet) {
      throw new AuthenticationError(
        'Wallet not initialized. Use wallet:create first.'
      );
    }

    if (!this.wallet.isUnlocked()) {
      throw new AuthenticationError('Wallet is locked. Use wallet:unlock first.');
    }
  }

  /**
   * 检查是否已注册为 Agent
   * Check if registered as an agent
   */
  async requireAgent(): Promise<void> {
    await this.requireWallet();

    const agent = this.wallet.getAgentIdentity();

    if (!agent) {
      throw new AuthenticationError('Not registered as an agent. Use agent:register first.');
    }

    if (agent.status !== 'active') {
      throw new ValidationError(`Agent status is ${agent.status}. Cannot perform this action.`);
    }
  }

  /**
   * 检查 Agent 最低等级要求
   * Check minimum agent tier requirement
   */
  async requireTier(minTier: number): Promise<void> {
    await this.requireAgent();

    const agent = this.wallet.getAgentIdentity();

    if (!agent || agent.tier < minTier) {
      throw new AuthenticationError(
        `Tier ${minTier}+ required. Current tier: ${agent?.tier || 'none'}`
      );
    }
  }

  /**
   * 检查最小声誉分要求
   * Check minimum reputation requirement
   */
  async requireReputation(minReputation: number): Promise<void> {
    await this.requireAgent();

    const agent = this.wallet.getAgentIdentity();

    if (!agent || agent.reputation < minReputation) {
      throw new ValidationError(
        `Minimum reputation ${minReputation} required. Current: ${agent?.reputation || 0}`
      );
    }
  }

  /**
   * 检查是否有足够的 MTC 余额
   * Check if has sufficient MTC balance
   */
  async requireBalance(amount: bigint): Promise<void> {
    await this.requireWallet();

    const balance = await this.wallet.getMTCBalance();

    if (balance < amount) {
      throw new ValidationError(
        `Insufficient balance. Required: ${amount}, Available: ${balance}`
      );
    }
  }

  /**
   * 验证签名
   * Verify a message signature
   *
   * @param message The signed message
   * @param signature The signature (v + r + s format)
   * @returns True if signature is valid, false otherwise
   */
  async verifySignature(
    message: string,
    signature: string
  ): Promise<boolean> {
    try {
      const { ethers } = await import('ethers');

      // Recover signer address from message and signature
      const signerAddress = ethers.verifyMessage(message, signature);

      // Compare with wallet's master wallet address
      const expectedAddress = this.wallet.getMasterWalletAddress();
      if (!expectedAddress) {
        return false;
      }

      // Case-insensitive comparison
      return signerAddress.toLowerCase() === expectedAddress.toLowerCase();
    } catch (error) {
      // Invalid signature format or verification failed
      return false;
    }
  }
}
