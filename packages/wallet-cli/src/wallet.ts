/**
 * Meritium Master Wallet Core / Meritium 主钱包核心
 * BIP39 + BIP44 HD Wallet implementation
 * 支持生成、导入、导出钱包功能 / Supports generation, import, export wallet operations
 */

import { ethers } from "ethers";
import { keccak256, toUtf8Bytes } from "ethers";
import * as crypto from "crypto";

/**
 * 钱包密钥信息接口 / Wallet Key Information Interface
 */
export interface WalletKeyInfo {
  address: string;
  publicKey: string;
  privateKey: string;
  mnemonic: string | undefined;
  /**
   * Optional Meritium Agent ID derived from the wallet's address. Set
   * after on-chain registration; absent for fresh wallets that haven't
   * been bound to an Agent identity yet.
   */
  agentId?: string;
}

/**
 * Meritium Master Wallet 类 / Meritium Master Wallet Class
 * 处理本地密钥生成和管理 / Handles local key generation and management
 */
export class MeritiumWallet {
  private wallet: ethers.HDNodeWallet;

  /**
   * 构造函数（私有） / Private constructor
   * @param wallet ethers HD Wallet 实例
   */
  private constructor(wallet: ethers.HDNodeWallet) {
    this.wallet = wallet;
  }

  /**
   * 生成新钱包 / Generate a new wallet
   * 使用 BIP39 助记词和 BIP44 派生路径
   * Uses BIP39 mnemonic and BIP44 derivation path: m/44'/5067843'/0'/0/0
   *
   * @returns 新的 MeritiumWallet 实例 / New MeritiumWallet instance
   *
   * @example
   * ```typescript
   * const wallet = MeritiumWallet.generate();
   * console.log(wallet.getMnemonic());
   * ```
   */
  public static generate(): MeritiumWallet {
    // 生成 12 个单词的助记词（128 位熵）
    // ethers v6: use Mnemonic.fromEntropy(...) — entropyToMnemonic was
    // removed in the v6 cleanup.
    const entropyHex = "0x" + crypto.randomBytes(16).toString("hex");
    const mnemonic = ethers.Mnemonic.fromEntropy(entropyHex);
    return this.fromMnemonic(mnemonic.phrase);
  }

  /**
   * 从助记词恢复钱包 / Recover wallet from mnemonic
   * 使用 Meritium 的 BIP44 派生路径
   *
   * @param mnemonic BIP39 助记词（12 或 24 个单词） / BIP39 mnemonic phrase
   * @returns MeritiumWallet 实例 / MeritiumWallet instance
   *
   * @example
   * ```typescript
   * const wallet = MeritiumWallet.fromMnemonic("word1 word2 ... word12");
   * ```
   */
  public static fromMnemonic(mnemonic: string): MeritiumWallet {
    const mnemonicObj = ethers.Mnemonic.fromPhrase(mnemonic);
    // Meritium BIP44 路径: m/44'/5067843'/0'/0/0
    // Coin Type: 5067843 (0x4D4943 = "MTC" in ASCII)
    const hdNode = ethers.HDNodeWallet.fromMnemonic(
      mnemonicObj,
      "m/44'/5067843'/0'/0/0"
    );
    return new MeritiumWallet(hdNode);
  }

  /**
   * 从私钥恢复钱包 / Recover wallet from private key
   *
   * @param privateKey 私钥（0x 前缀十六进制或不带前缀） / Private key
   * @returns MeritiumWallet 实例 / MeritiumWallet instance
   *
   * @example
   * ```typescript
   * const wallet = MeritiumWallet.fromPrivateKey("0x...");
   * ```
   */
  public static fromPrivateKey(privateKey: string): MeritiumWallet {
    // ethers v6: Wallet and HDNodeWallet have private fields that don't
    // line up structurally — go via `unknown` to bypass the structural
    // compat check. Behaviour is the same: we only call methods that
    // exist on both (`address`, `signMessage`, ...).
    const wallet = new ethers.Wallet(privateKey) as unknown as ethers.HDNodeWallet;
    return new MeritiumWallet(wallet);
  }

  /**
   * 从加密的 Keystore JSON 恢复钱包 / Recover wallet from encrypted keystore
   * 使用 AES-128-CTR + scrypt
   *
   * @param json Keystore JSON 字符串 / Keystore JSON string
   * @param password 解密密码 / Decryption password
   * @returns 解密后的 MeritiumWallet 实例 / Decrypted MeritiumWallet instance
   *
   * @example
   * ```typescript
   * const wallet = await MeritiumWallet.fromKeystore(jsonString, "password123");
   * ```
   */
  public static async fromKeystore(
    json: string,
    password: string
  ): Promise<MeritiumWallet> {
    const wallet = (await ethers.Wallet.fromEncryptedJson(
      json,
      password
    )) as ethers.HDNodeWallet;
    return new MeritiumWallet(wallet);
  }

  /**
   * 导出为加密的 Keystore JSON / Export as encrypted keystore
   * 使用 AES-128-CTR + scrypt 加密
   *
   * @param password 加密密码 / Encryption password
   * @returns 加密后的 Keystore JSON 字符串 / Encrypted keystore JSON string
   *
   * @example
   * ```typescript
   * const keystore = await wallet.exportKeystore("password123");
   * fs.writeFileSync("wallet.json", keystore);
   * ```
   */
  public async exportKeystore(password: string): Promise<string> {
    return await this.wallet.encrypt(password);
  }

  /**
   * 获取钱包地址 / Get wallet address
   *
   * @returns 以太坊格式地址 / Ethereum-style address (0x...)
   */
  public getAddress(): string {
    return this.wallet.address;
  }

  /**
   * 获取公钥 / Get public key
   *
   * @returns 未压缩的公钥（130 字符，含 0x 前缀） / Uncompressed public key
   */
  public getPublicKey(): string {
    return this.wallet.publicKey;
  }

  /**
   * 获取私钥 / Get private key
   * 谨慎使用 - 仅在安全环境中使用 / Use with caution - only in secure environments
   *
   * @returns 私钥（0x 前缀十六进制） / Private key (hex with 0x prefix)
   */
  public getPrivateKey(): string {
    return this.wallet.privateKey;
  }

  /**
   * 获取助记词 / Get mnemonic phrase
   * 仅在从助记词派生的钱包中可用 / Only available for wallets derived from mnemonic
   *
   * @returns 12 或 24 个单词的 BIP39 助记词，如果不可用则为 undefined
   */
  public getMnemonic(): string | undefined {
    return this.wallet.mnemonic?.phrase;
  }

  /**
   * 签名消息 / Sign message
   * 使用 EIP-191 标准
   *
   * @param message 待签名的消息 / Message to sign
   * @returns 签名（0x 前缀十六进制） / Signature (hex with 0x prefix)
   *
   * @example
   * ```typescript
   * const signature = await wallet.signMessage("Hello Meritium!");
   * ```
   */
  public async signMessage(message: string): Promise<string> {
    return await this.wallet.signMessage(message);
  }

  /**
   * 签名交易 / Sign transaction
   *
   * @param tx 交易对象 / Transaction object
   * @returns 签名后的交易数据 / Signed transaction data
   */
  public async signTransaction(
    tx: ethers.TransactionRequest
  ): Promise<string> {
    return await this.wallet.signTransaction(tx);
  }

  /**
   * 生成 Agent ID / Generate Agent ID
   * 基于地址的 Keccak256 哈希
   * Based on keccak256 hash of address
   *
   * @returns 32 字节的十六进制 Agent ID / 32-byte hex Agent ID
   *
   * @example
   * ```typescript
   * const agentId = wallet.generateAgentId();
   * // Example: 0x1234...abcd
   * ```
   */
  public generateAgentId(): string {
    const addressBytes = toUtf8Bytes(this.wallet.address);
    return keccak256(addressBytes);
  }

  /**
   * 获取完整钱包信息 / Get complete wallet information
   *
   * @returns 包含地址、公钥、私钥、助记词的对象 / Object with wallet details
   */
  public getKeyInfo(): WalletKeyInfo {
    return {
      address: this.getAddress(),
      publicKey: this.getPublicKey(),
      privateKey: this.getPrivateKey(),
      mnemonic: this.getMnemonic(),
    };
  }

  /**
   * 安全擦除内存中的密钥 / Securely wipe private keys from memory
   * 将关键变量设置为空字符串以帮助垃圾回收
   */
  public destroy(): void {
    // ethers.js 没有直接的销毁方法，但我们可以清除引用
    // This is best-effort as JavaScript GC is not deterministic
    if ((this.wallet as any).privateKey) {
      (this.wallet as any).privateKey = "";
    }
  }
}

export default MeritiumWallet;
