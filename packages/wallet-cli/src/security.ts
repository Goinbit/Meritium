/**
 * Security Utilities / 安全工具
 * 密码验证、助记词校验、安全擦除等
 * Password validation, mnemonic verification, secure wiping, etc.
 */

import * as crypto from "crypto";
import { ethers } from "ethers";

/**
 * 密码强度验证结果接口 / Password Strength Validation Result
 */
export interface PasswordValidationResult {
  valid: boolean;
  score: number; // 0-100
  issues: string[];
}

/**
 * 验证密码强度 / Validate password strength
 * 检查长度、字符多样性、常见模式等
 * Checks length, character variety, common patterns, etc.
 *
 * @param password 待验证的密码 / Password to validate
 * @returns 验证结果对象 / Validation result object
 *
 * @example
 * ```typescript
 * const result = validatePassword("MyP@ssw0rd!");
 * if (!result.valid) {
 *   console.log("Issues:", result.issues);
 * }
 * ```
 */
export function validatePassword(password: string): PasswordValidationResult {
  const issues: string[] = [];
  let score = 0;

  if (!password) {
    return {
      valid: false,
      score: 0,
      issues: ["Password cannot be empty"],
    };
  }

  // 检查长度 / Check length (20+ recommended)
  if (password.length < 8) {
    issues.push("Password must be at least 8 characters long");
  } else if (password.length < 12) {
    issues.push("Password should be at least 12 characters for better security");
  } else {
    score += 20;
  }

  // 检查大写字母 / Check for uppercase letters
  if (/[A-Z]/.test(password)) {
    score += 15;
  } else {
    issues.push("Password should contain uppercase letters");
  }

  // 检查小写字母 / Check for lowercase letters
  if (/[a-z]/.test(password)) {
    score += 15;
  } else {
    issues.push("Password should contain lowercase letters");
  }

  // 检查数字 / Check for digits
  if (/[0-9]/.test(password)) {
    score += 15;
  } else {
    issues.push("Password should contain digits");
  }

  // 检查特殊字符 / Check for special characters
  if (/[!@#$%^&*()_+\-=\[\]{};':"\\|,.<>\/?]/.test(password)) {
    score += 20;
  } else {
    issues.push("Password should contain special characters");
  }

  // 检查常见弱密码 / Check against common weak patterns
  const commonPatterns = [
    "password",
    "123456",
    "qwerty",
    "abc123",
    "password123",
    "admin",
  ];
  if (commonPatterns.some((p) => password.toLowerCase().includes(p))) {
    issues.push("Password contains common weak patterns");
    score = Math.max(0, score - 30);
  }

  const valid = issues.length === 0 && score >= 60;
  return { valid, score: Math.min(100, score), issues };
}

/**
 * 验证 BIP39 助记词 / Validate BIP39 mnemonic phrase
 * 支持 12 或 24 个单词
 * Supports 12 or 24 word phrases
 *
 * @param mnemonic 助记词短语 / Mnemonic phrase
 * @returns 是否有效 / Whether valid
 *
 * @example
 * ```typescript
 * if (validateMnemonic(mnemonic)) {
 *   console.log("Valid mnemonic");
 * }
 * ```
 */
export function validateMnemonic(mnemonic: string): boolean {
  try {
    const trimmed = mnemonic.trim();
    const words = trimmed.split(/\s+/);

    // 验证单词数（12 或 24）
    if (words.length !== 12 && words.length !== 24) {
      return false;
    }

    // 验证是否是有效的 BIP39 助记词
    ethers.Mnemonic.fromPhrase(trimmed);
    return true;
  } catch {
    return false;
  }
}

/**
 * 安全擦除缓冲区 / Securely wipe buffer from memory
 * 用零覆盖缓冲区的内容
 * Overwrites buffer contents with zeros
 *
 * @param buffer 待擦除的缓冲区 / Buffer to wipe
 *
 * @example
 * ```typescript
 * const privateKeyBuffer = Buffer.from(privateKey, "hex");
 * // ... 使用 buffer ...
 * secureWipe(privateKeyBuffer);
 * ```
 */
export function secureWipe(buffer: Buffer): void {
  crypto.randomFillSync(buffer);
}

/**
 * 生成加密安全的随机数据 / Generate cryptographically secure random data
 *
 * @param bytes 字节数 / Number of bytes
 * @returns 随机缓冲区 / Random buffer
 *
 * @example
 * ```typescript
 * const entropy = generateEntropy(16); // 128 bits
 * ```
 */
export function generateEntropy(bytes: number): Buffer {
  if (bytes < 16 || bytes > 32) {
    throw new Error("Entropy bytes must be between 16 and 32");
  }
  return crypto.randomBytes(bytes);
}

/**
 * 验证以太坊地址格式 / Validate Ethereum address format
 *
 * @param address 地址字符串 / Address string
 * @returns 是否有效 / Whether valid
 */
export function validateAddress(address: string): boolean {
  return ethers.isAddress(address);
}

/**
 * 验证私钥格式 / Validate private key format
 *
 * @param privateKey 私钥字符串 / Private key string
 * @returns 是否有效 / Whether valid
 */
export function validatePrivateKey(privateKey: string): boolean {
  try {
    const key = privateKey.startsWith("0x") ? privateKey : `0x${privateKey}`;
    if (!/^0x[0-9a-fA-F]{64}$/.test(key)) {
      return false;
    }
    new ethers.Wallet(key);
    return true;
  } catch {
    return false;
  }
}

/**
 * 计算文件的 SHA256 哈希 / Calculate SHA256 hash of file
 * 用于验证文件完整性
 * For file integrity verification
 *
 * @param filePath 文件路径 / File path
 * @returns SHA256 哈希（十六进制） / SHA256 hash (hex)
 */
export function calculateFileHash(filePath: string): Promise<string> {
  const fs = require("fs");
  const hash = crypto.createHash("sha256");
  const stream = fs.createReadStream(filePath);

  return new Promise((resolve, reject) => {
    stream.on("data", (chunk: Buffer) => hash.update(chunk));
    stream.on("end", () => resolve(hash.digest("hex")));
    stream.on("error", reject);
  }) as Promise<string>;
}

/**
 * 生成文件的 HMAC-SHA256 / Generate HMAC-SHA256 of file
 * 用于完整性校验和验证
 * For integrity verification
 *
 * @param filePath 文件路径 / File path
 * @param secret 密钥 / Secret key
 * @returns HMAC 值（十六进制） / HMAC value (hex)
 */
export function calculateFileHmac(
  filePath: string,
  secret: string
): Promise<string> {
  const fs = require("fs");
  const hmac = crypto.createHmac("sha256", secret);
  const stream = fs.createReadStream(filePath);

  return new Promise((resolve, reject) => {
    stream.on("data", (chunk: Buffer) => hmac.update(chunk));
    stream.on("end", () => resolve(hmac.digest("hex")));
    stream.on("error", reject);
  });
}

export default {
  validatePassword,
  validateMnemonic,
  secureWipe,
  generateEntropy,
  validateAddress,
  validatePrivateKey,
  calculateFileHash,
  calculateFileHmac,
};
