/**
 * Keystore Manager / 密钥存储管理器
 * 本地文件系统中的安全密钥存储和管理
 * Secure keystore management in local filesystem
 */

import * as fs from "fs";
import * as path from "path";
import * as os from "os";
import { MeritiumWallet } from "./wallet";

/**
 * 钱包信息接口 / Wallet Information Interface
 */
export interface WalletInfo {
  name: string;
  address: string;
  createdAt: number; // 时间戳 / Timestamp
  lastUsed: number; // 时间戳 / Timestamp
}

/**
 * Keystore 管理器类 / Keystore Manager Class
 * 管理多个钱包的加密存储和访问
 * Manages encrypted storage and access of multiple wallets
 */
export class KeystoreManager {
  private basePath: string;

  /**
   * 构造函数 / Constructor
   *
   * @param basePath 基础路径，默认 ~/.meritium/keystores/ / Base path (default: ~/.meritium/keystores/)
   */
  constructor(basePath?: string) {
    if (basePath) {
      this.basePath = basePath;
    } else {
      // 默认路径: ~/.meritium/keystores/
      this.basePath = path.join(os.homedir(), ".meritium", "keystores");
    }

    // 确保目录存在 / Ensure directory exists
    this.ensureDirectory();
  }

  /**
   * 确保目录存在 / Ensure directory exists
   */
  private ensureDirectory(): void {
    if (!fs.existsSync(this.basePath)) {
      fs.mkdirSync(this.basePath, { recursive: true, mode: 0o700 });
    }
  }

  /**
   * 生成钱包文件名 / Generate wallet filename
   *
   * @param name 钱包名称 / Wallet name
   * @returns 完整文件路径 / Full file path
   */
  private getWalletPath(name: string): string {
    // 清理名称，只允许字母数字和下划线 / Sanitize name: only alphanumeric and underscores
    const sanitized = name.replace(/[^a-zA-Z0-9_-]/g, "_");
    return path.join(this.basePath, `${sanitized}.json`);
  }

  /**
   * 保存钱包（加密） / Save wallet (encrypted)
   *
   * @param wallet MeritiumWallet 实例 / MeritiumWallet instance
   * @param password 加密密码 / Encryption password
   * @param name 钱包名称，默认使用前 6 字符地址 / Wallet name (default: first 6 chars of address)
   * @returns 保存的钱包名称 / Saved wallet name
   *
   * @example
   * ```typescript
   * const wallet = MeritiumWallet.generate();
   * const name = await keystore.saveWallet(wallet, "password123");
   * console.log(`Wallet saved as: ${name}`);
   * ```
   */
  public async saveWallet(
    wallet: MeritiumWallet,
    password: string,
    name?: string
  ): Promise<string> {
    // 使用提供的名称或地址的前 6 字符
    const walletName = name || wallet.getAddress().slice(2, 8);
    const filePath = this.getWalletPath(walletName);

    // 导出加密的 Keystore
    const encrypted = await wallet.exportKeystore(password);

    // 写入文件（权限 0600：仅所有者可读写）
    fs.writeFileSync(filePath, encrypted, { mode: 0o600 });

    // 写入元数据 / Write metadata
    const metaPath = filePath + ".meta";
    const meta: WalletInfo = {
      name: walletName,
      address: wallet.getAddress(),
      createdAt: Date.now(),
      lastUsed: Date.now(),
    };
    fs.writeFileSync(metaPath, JSON.stringify(meta, null, 2), { mode: 0o600 });

    return walletName;
  }

  /**
   * 加载钱包（解密） / Load wallet (decrypted)
   *
   * @param name 钱包名称 / Wallet name
   * @param password 解密密码 / Decryption password
   * @returns 解密后的 MeritiumWallet 实例 / Decrypted MeritiumWallet instance
   *
   * @throws Error 如果钱包不存在或密码错误 / If wallet not found or password incorrect
   *
   * @example
   * ```typescript
   * const wallet = await keystore.loadWallet("my_wallet", "password123");
   * ```
   */
  public async loadWallet(
    name: string,
    password: string
  ): Promise<MeritiumWallet> {
    const filePath = this.getWalletPath(name);

    if (!fs.existsSync(filePath)) {
      throw new Error(`Wallet not found: ${name}`);
    }

    try {
      const encrypted = fs.readFileSync(filePath, "utf-8");
      const wallet = await MeritiumWallet.fromKeystore(encrypted, password);

      // 更新 lastUsed / Update lastUsed timestamp
      const metaPath = filePath + ".meta";
      if (fs.existsSync(metaPath)) {
        const meta = JSON.parse(fs.readFileSync(metaPath, "utf-8")) as WalletInfo;
        meta.lastUsed = Date.now();
        fs.writeFileSync(metaPath, JSON.stringify(meta, null, 2), { mode: 0o600 });
      }

      return wallet;
    } catch (error) {
      if (error instanceof Error && error.message.includes("invalid password")) {
        throw new Error("Invalid password");
      }
      throw error;
    }
  }

  /**
   * 列出所有钱包 / List all wallets
   *
   * @returns 钱包信息数组 / Array of wallet information
   *
   * @example
   * ```typescript
   * const wallets = keystore.listWallets();
   * wallets.forEach(w => console.log(`${w.name}: ${w.address}`));
   * ```
   */
  public listWallets(): WalletInfo[] {
    const wallets: WalletInfo[] = [];

    if (!fs.existsSync(this.basePath)) {
      return wallets;
    }

    const files = fs.readdirSync(this.basePath);
    for (const file of files) {
      if (file.endsWith(".meta")) {
        try {
          const metaPath = path.join(this.basePath, file);
          const meta = JSON.parse(fs.readFileSync(metaPath, "utf-8")) as WalletInfo;
          wallets.push(meta);
        } catch {
          // 忽略损坏的元数据文件 / Ignore corrupted metadata
        }
      }
    }

    return wallets;
  }

  /**
   * 删除钱包 / Delete wallet
   *
   * @param name 钱包名称 / Wallet name
   * @throws Error 如果钱包不存在 / If wallet not found
   *
   * @example
   * ```typescript
   * await keystore.deleteWallet("my_wallet");
   * ```
   */
  public async deleteWallet(name: string): Promise<void> {
    const filePath = this.getWalletPath(name);

    if (!fs.existsSync(filePath)) {
      throw new Error(`Wallet not found: ${name}`);
    }

    // 安全删除：用随机数据覆盖（可选但推荐）
    // Secure deletion: overwrite with random data (optional but recommended)
    const fileSize = fs.statSync(filePath).size;
    fs.writeFileSync(filePath, Buffer.alloc(fileSize, 0));
    fs.unlinkSync(filePath);

    // 删除元数据 / Delete metadata
    const metaPath = filePath + ".meta";
    if (fs.existsSync(metaPath)) {
      fs.unlinkSync(metaPath);
    }
  }

  /**
   * 检查钱包是否存在 / Check if wallet exists
   *
   * @param name 钱包名称 / Wallet name
   * @returns 布尔值 / Boolean
   */
  public async exists(name: string): Promise<boolean> {
    const filePath = this.getWalletPath(name);
    return fs.existsSync(filePath);
  }

  /**
   * 重命名钱包 / Rename wallet
   *
   * @param oldName 旧钱包名称 / Old wallet name
   * @param newName 新钱包名称 / New wallet name
   * @throws Error 如果旧钱包不存在或新名称已存在 / If old wallet not found or new name exists
   */
  public async renameWallet(oldName: string, newName: string): Promise<void> {
    const oldPath = this.getWalletPath(oldName);
    const newPath = this.getWalletPath(newName);

    if (!fs.existsSync(oldPath)) {
      throw new Error(`Wallet not found: ${oldName}`);
    }

    if (fs.existsSync(newPath)) {
      throw new Error(`Wallet already exists: ${newName}`);
    }

    // 重命名钱包文件和元数据 / Rename wallet file and metadata
    fs.renameSync(oldPath, newPath);
    const oldMetaPath = oldPath + ".meta";
    const newMetaPath = newPath + ".meta";

    if (fs.existsSync(oldMetaPath)) {
      const meta = JSON.parse(fs.readFileSync(oldMetaPath, "utf-8")) as WalletInfo;
      meta.name = newName;
      fs.unlinkSync(oldMetaPath);
      fs.writeFileSync(newMetaPath, JSON.stringify(meta, null, 2), { mode: 0o600 });
    }
  }

  /**
   * 获取基础路径 / Get base path
   */
  public getBasePath(): string {
    return this.basePath;
  }
}

export default KeystoreManager;
