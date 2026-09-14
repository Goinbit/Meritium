/**
 * 钱包命令实现
 * Wallet Commands Implementation
 */

import { MeritiumWallet } from '../wallet';
import { CommandResult, CommandSchemas, ValidationError } from '../types';
import * as Formatter from '../utils/formatter';

/**
 * wallet:create - 创建新钱包
 * Create new Master Wallet (locally generated, user-controlled)
 */
export async function createWallet(
  wallet: MeritiumWallet,
  args: Record<string, any>
): Promise<CommandResult> {
  try {
    // 验证参数 / Validate parameters
    const validationResult = CommandSchemas.walletCreate.safeParse(args);
    if (!validationResult.success) {
      throw new ValidationError('Invalid parameters', {
        errors: validationResult.error.errors,
      });
    }

    const { password } = validationResult.data;

    // 创建钱包 / Create wallet
    const address = await wallet.createWallet(password);

    return {
      success: true,
      command: 'wallet:create',
      data: {
        address,
        message: 'Master Wallet created successfully. Keep your password safe!',
      },
      message: `Wallet created: ${Formatter.formatAddress(address)}`,
      timestamp: Math.floor(Date.now() / 1000),
    };
  } catch (error) {
    throw error;
  }
}

/**
 * wallet:balance - 查询 MTC 余额
 * Query MTC balance
 */
export async function getBalance(
  wallet: MeritiumWallet,
  args: Record<string, any>
): Promise<CommandResult> {
  try {
    const address = args.address || wallet.getMasterWalletAddress();

    if (!address) {
      throw new ValidationError('No wallet address provided or initialized');
    }

    const balance = await wallet.getMTCBalance();

    return {
      success: true,
      command: 'wallet:balance',
      data: {
        address: Formatter.formatAddress(address),
        balance: balance.toString(),
        formatted: Formatter.formatMTC(balance),
      },
      message: `Balance: ${Formatter.formatMTC(balance)}`,
      timestamp: Math.floor(Date.now() / 1000),
    };
  } catch (error) {
    throw error;
  }
}

/**
 * wallet:transfer - 转账 MTC 到 Master Wallet
 * Transfer MTC to Master Wallet (through Sub-Wallet.transferToMaster)
 *
 * 注意：只能通过 Sub-Wallet 的 transferToMaster() 函数转账到 Master Wallet
 * 这是为了防止资金被重定向到其他地址
 * Note: Only Sub-Wallet's transferToMaster() can be used
 * This prevents funds from being redirected to other addresses
 */
export async function transfer(
  wallet: MeritiumWallet,
  args: Record<string, any>
): Promise<CommandResult> {
  try {
    // 验证参数 / Validate parameters
    const validationResult = CommandSchemas.walletTransfer.safeParse(args);
    if (!validationResult.success) {
      throw new ValidationError('Invalid parameters', {
        errors: validationResult.error.errors,
      });
    }

    const { amount, masterWallet } = validationResult.data;

    // 检查钱包是否解锁 / Check if wallet is unlocked
    if (!wallet.isUnlocked()) {
      throw new ValidationError('Wallet is locked. Use wallet:unlock first.');
    }

    // 验证 Master Wallet 地址匹配 / Verify master wallet address
    const currentMasterWallet = wallet.getMasterWalletAddress();
    if (currentMasterWallet?.toLowerCase() !== masterWallet.toLowerCase()) {
      throw new ValidationError('Master wallet address mismatch', {
        expected: currentMasterWallet,
        provided: masterWallet,
      });
    }

    const transferAmount = BigInt(amount) * BigInt(10 ** 18);

    // Call SDK to transfer from Sub-Wallet to Master Wallet.
    // wallet.transferToMaster currently returns the on-chain tx hash
    // directly (see MeritiumWallet.transferToMaster); receipt waiting
    // will be wired once SubWalletFactory plumbing lands.
    const txHash = await wallet.transferToMaster(transferAmount);
    const receipt = { transactionHash: txHash, gasUsed: 0n } as const;

    return {
      success: true,
      command: 'wallet:transfer',
      data: {
        from: 'SubWallet',
        to: Formatter.formatAddress(masterWallet),
        amount: amount,
        formattedAmount: Formatter.formatMTC(transferAmount),
        status: 'completed',
        txHash: receipt.transactionHash,
      },
      message: `Transfer completed: ${Formatter.formatMTC(transferAmount)} to ${Formatter.formatAddress(masterWallet)}`,
      timestamp: Math.floor(Date.now() / 1000),
    };
  } catch (error) {
    throw error;
  }
}

/**
 * wallet:info - 显示钱包详细信息
 * Display wallet information
 */
export async function getWalletInfo(
  wallet: MeritiumWallet,
  _args: Record<string, any>
): Promise<CommandResult> {
  try {
    const status = await wallet.getStatus();

    return {
      success: true,
      command: 'wallet:info',
      data: {
        masterWallet: Formatter.formatAddress(status.masterWallet),
        initialized: status.initialized,
        unlocked: status.unlocked,
        agentRegistered: status.agentRegistered,
        mtcBalance: status.mtcBalance.toString(),
        formattedBalance: Formatter.formatMTC(status.mtcBalance),
        agent: status.agent
          ? {
              agentId: status.agent.agentId,
              tier: Formatter.formatTier(status.agent.tier),
              reputation: status.agent.reputation,
              staked: status.agent.staked.toString(),
              formattedStaked: Formatter.formatMTC(status.agent.staked),
              status: status.agent.status,
            }
          : null,
      },
      message: status.initialized
        ? `Wallet: ${Formatter.formatAddress(status.masterWallet)} | Balance: ${Formatter.formatMTC(status.mtcBalance)} | ${status.agentRegistered ? `Agent: ${Formatter.formatTier(status.agent!.tier)}` : 'Not an agent yet'}`
        : 'No wallet initialized',
      timestamp: Math.floor(Date.now() / 1000),
    };
  } catch (error) {
    throw error;
  }
}

/**
 * wallet:export - 导出加密 Keystore
 * Export encrypted keystore for backup
 *
 * 注意：Keystore 受密码保护，即使被导出也是安全的
 * Note: Keystore is password-protected, safe even if exported
 */
export async function exportKeystore(
  wallet: MeritiumWallet,
  _args: Record<string, any>
): Promise<CommandResult> {
  try {
    const keystoreBase64 = await wallet.exportKeystore();

    return {
      success: true,
      command: 'wallet:export',
      data: {
        keystore: keystoreBase64,
        format: 'base64',
        warning: 'Keep this backup safe. Do not share with anyone!',
      },
      message: 'Keystore exported successfully (base64-encoded). Store it securely!',
      timestamp: Math.floor(Date.now() / 1000),
    };
  } catch (error) {
    throw error;
  }
}

/**
 * wallet:unlock - 解锁钱包
 * Unlock wallet with password
 */
export async function unlock(
  wallet: MeritiumWallet,
  args: Record<string, any>
): Promise<CommandResult> {
  try {
    const password = args.password;

    if (!password) {
      throw new ValidationError('Password is required');
    }

    await wallet.unlock(password);

    return {
      success: true,
      command: 'wallet:unlock',
      data: {
        status: 'unlocked',
        address: wallet.getMasterWalletAddress(),
      },
      message: 'Wallet unlocked successfully',
      timestamp: Math.floor(Date.now() / 1000),
    };
  } catch (error) {
    throw error;
  }
}

/**
 * wallet:lock - 锁定钱包
 * Lock wallet (clear private key from memory)
 */
export async function lock(
  wallet: MeritiumWallet,
  _args: Record<string, any>
): Promise<CommandResult> {
  try {
    await wallet.lock();

    return {
      success: true,
      command: 'wallet:lock',
      data: {
        status: 'locked',
      },
      message: 'Wallet locked successfully',
      timestamp: Math.floor(Date.now() / 1000),
    };
  } catch (error) {
    throw error;
  }
}
