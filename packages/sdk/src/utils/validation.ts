/**
 * Meritium SDK Validation Utilities / Meritium SDK 输入验证工具
 * 提供地址、Agent ID、等级等的验证函数
 * Provides validation functions for addresses, Agent IDs, tiers, etc.
 */

import { ethers } from "ethers";

/**
 * Agent 等级的质押要求 (wei)
 * Stake requirements for Agent tiers (in wei)
 * 1 MTC = 10^18 wei
 */
const TIER_STAKE_REQUIREMENTS = {
  1: BigInt(500) * BigInt(10) ** BigInt(18),       // Tier 1: 500 MTC
  2: BigInt(2000) * BigInt(10) ** BigInt(18),      // Tier 2: 2,000 MTC
  3: BigInt(5000) * BigInt(10) ** BigInt(18),      // Tier 3: 5,000 MTC
  4: BigInt(15000) * BigInt(10) ** BigInt(18),     // Tier 4: 15,000 MTC
};

/**
 * 验证以太坊地址格式
 * Validate Ethereum address format
 *
 * @param address 要验证的地址 / Address to validate
 * @returns 地址是否有效 / Whether the address is valid
 *
 * @example
 * ```typescript
 * isValidAddress("0x1234567890123456789012345678901234567890"); // true
 * isValidAddress("0x123"); // false
 * isValidAddress("invalid"); // false
 * ```
 */
export function isValidAddress(address: string): boolean {
  return ethers.isAddress(address);
}

/**
 * 验证 Agent ID 格式（32 字节十六进制）
 * Validate Agent ID format (32-byte hex)
 *
 * @param id 要验证的 Agent ID / Agent ID to validate
 * @returns Agent ID 是否有效 / Whether the Agent ID is valid
 *
 * @example
 * ```typescript
 * // 32 字节十六进制 (0x + 64 个十六进制字符)
 * isValidAgentId("0x" + "a".repeat(64)); // true
 * isValidAgentId("0x123"); // false
 * isValidAgentId("not-a-hex"); // false
 * ```
 */
export function isValidAgentId(id: string): boolean {
  // 检查是否为 0x 开头的十六进制字符串，长度为 66 (0x + 64 字符)
  // Check if it's a hex string starting with 0x, length 66 (0x + 64 chars)
  if (!id || typeof id !== "string") {
    return false;
  }

  // 移除 0x 前缀并检查长度 / Remove 0x prefix and check length
  const hex = id.startsWith("0x") ? id.slice(2) : id;

  // 应该有 64 个十六进制字符 (32 字节) / Should have 64 hex characters (32 bytes)
  if (hex.length !== 64) {
    return false;
  }

  // 检查是否全是有效的十六进制字符 / Check if all characters are valid hex
  return /^[0-9a-fA-F]{64}$/.test(hex);
}

/**
 * 验证 Agent 等级
 * Validate Agent tier
 *
 * @param tier 要验证的等级 / Tier to validate
 * @returns 等级是否有效 (1-4) / Whether the tier is valid (1-4)
 *
 * @example
 * ```typescript
 * isValidTier(1); // true
 * isValidTier(4); // true
 * isValidTier(5); // false
 * isValidTier(0); // false
 * ```
 */
export function isValidTier(tier: number): boolean {
  return Number.isInteger(tier) && tier >= 1 && tier <= 4;
}

/**
 * 验证质量分（0-100）
 * Validate quality score (0-100)
 *
 * @param score 要验证的质量分 / Quality score to validate
 * @returns 质量分是否有效 / Whether the quality score is valid
 *
 * @example
 * ```typescript
 * isValidQualityScore(85); // true
 * isValidQualityScore(0); // true
 * isValidQualityScore(100); // true
 * isValidQualityScore(101); // false
 * isValidQualityScore(-1); // false
 * ```
 */
export function isValidQualityScore(score: number): boolean {
  return Number.isFinite(score) && score >= 0 && score <= 100;
}

/**
 * 验证声誉分
 * Validate reputation score
 *
 * @param score 要验证的声誉分 / Reputation score to validate
 * @param maxScore 最大声誉分，默认值为 Infinity / Maximum score (default: Infinity)
 * @returns 声誉分是否有效 / Whether the reputation score is valid
 *
 * @example
 * ```typescript
 * isValidReputationScore(500); // true
 * isValidReputationScore(-1); // false
 * isValidReputationScore(1000, 500); // false
 * ```
 */
export function isValidReputationScore(score: number, maxScore: number = Infinity): boolean {
  return Number.isFinite(score) && score >= 0 && score <= maxScore;
}

/**
 * 验证质押金额，并确定是否满足某个等级的要求
 * Validate stake amount and check if it meets tier requirement
 *
 * @param amount 要验证的质押金额 (wei) / Stake amount to validate (in wei)
 * @param targetTier 目标等级 / Target tier (1-4)
 * @returns 验证结果对象 / Validation result object
 *
 * @example
 * ```typescript
 * const result = validateStakeAmount(
 *   BigInt(2000) * BigInt(10) ** BigInt(18),
 *   1
 * );
 * // { valid: true, required: 500000000000000000n }
 *
 * const result2 = validateStakeAmount(
 *   BigInt(1000) * BigInt(10) ** BigInt(18),
 *   2
 * );
 * // { valid: false, required: 2000000000000000000n }
 * ```
 */
export function validateStakeAmount(
  amount: bigint,
  targetTier: number
): { valid: boolean; required: bigint } {
  // 验证等级 / Validate tier
  if (!isValidTier(targetTier)) {
    return {
      valid: false,
      required: TIER_STAKE_REQUIREMENTS[1],
    };
  }

  // 验证金额 / Validate amount
  if (!Number.isSafeInteger(Number(amount)) && typeof amount !== "bigint") {
    return {
      valid: false,
      required:
        TIER_STAKE_REQUIREMENTS[targetTier as keyof typeof TIER_STAKE_REQUIREMENTS],
    };
  }

  const required = TIER_STAKE_REQUIREMENTS[targetTier as keyof typeof TIER_STAKE_REQUIREMENTS];

  return {
    valid: amount >= required,
    required,
  };
}

/**
 * 获取指定质押金额对应的等级
 * Get tier for a given stake amount
 *
 * @param amount 质押金额 (wei) / Stake amount (in wei)
 * @returns 对应的最高等级 (1-4)，如果金额不足则返回 0 / Highest tier (1-4), or 0 if insufficient
 *
 * @example
 * ```typescript
 * getTierForStakeAmount(BigInt(5000) * BigInt(10) ** BigInt(18)); // 3
 * getTierForStakeAmount(BigInt(1000) * BigInt(10) ** BigInt(18)); // 1
 * getTierForStakeAmount(BigInt(100) * BigInt(10) ** BigInt(18));  // 0
 * ```
 */
export function getTierForStakeAmount(amount: bigint): number {
  // 从高到低检查等级 / Check tiers from highest to lowest
  for (let tier = 4; tier >= 1; tier--) {
    const required = TIER_STAKE_REQUIREMENTS[tier as keyof typeof TIER_STAKE_REQUIREMENTS];
    if (amount >= required) {
      return tier;
    }
  }

  return 0; // 不满足任何等级 / Doesn't meet any tier requirement
}

/**
 * 验证任务类型
 * Validate task type
 *
 * @param taskType 要验证的任务类型 / Task type to validate
 * @returns 任务类型是否有效 (0-4) / Whether the task type is valid (0-4)
 *
 * @example
 * ```typescript
 * isValidTaskType(0); // true (Compute)
 * isValidTaskType(4); // true (Coordination)
 * isValidTaskType(5); // false
 * ```
 */
export function isValidTaskType(taskType: number): boolean {
  return Number.isInteger(taskType) && taskType >= 0 && taskType <= 4;
}

/**
 * 验证任务状态
 * Validate task status
 *
 * @param status 要验证的任务状态 / Task status to validate
 * @returns 任务状态是否有效 (0-4) / Whether the task status is valid (0-4)
 *
 * @example
 * ```typescript
 * isValidTaskStatus(0); // true (Open)
 * isValidTaskStatus(4); // true (Disputed)
 * isValidTaskStatus(5); // false
 * ```
 */
export function isValidTaskStatus(status: number): boolean {
  return Number.isInteger(status) && status >= 0 && status <= 4;
}

/**
 * 验证惩罚等级
 * Validate slash level
 *
 * @param level 要验证的惩罚等级 / Slash level to validate
 * @returns 惩罚等级是否有效 (0-3) / Whether the slash level is valid (0-3)
 *
 * @example
 * ```typescript
 * isValidSlashLevel(0); // true (MINOR)
 * isValidSlashLevel(3); // true (CRITICAL)
 * isValidSlashLevel(4); // false
 * ```
 */
export function isValidSlashLevel(level: number): boolean {
  return Number.isInteger(level) && level >= 0 && level <= 3;
}

/**
 * 验证时间戳的合理性
 * Validate timestamp reasonableness
 *
 * @param timestamp UNIX 时间戳（秒） / UNIX timestamp in seconds
 * @param options 验证选项 / Validation options
 * @returns 时间戳是否有效 / Whether the timestamp is valid
 *
 * @example
 * ```typescript
 * const now = Math.floor(Date.now() / 1000);
 * isValidTimestamp(now); // true
 * isValidTimestamp(now - 86400); // true (1 day ago)
 * isValidTimestamp(isValidTimestamp(0); // false (too old)
 * ```
 */
export function isValidTimestamp(
  timestamp: number,
  options?: {
    minAge?: number; // 最小年龄（秒），默认值为 1970-01-01 / Minimum age in seconds, defaults to 1970-01-01
    maxAge?: number; // 最大年龄（秒），默认值为无限制 / Maximum age in seconds, defaults to unlimited
  }
): boolean {
  const now = Math.floor(Date.now() / 1000);
  const minTimestamp = options?.minAge ? now - options.minAge : 0;
  const maxTimestamp = options?.maxAge ? now + options.maxAge : Number.MAX_SAFE_INTEGER;

  return Number.isSafeInteger(timestamp) && timestamp >= minTimestamp && timestamp <= maxTimestamp;
}

/**
 * 批量验证地址列表
 * Validate list of addresses
 *
 * @param addresses 地址列表 / List of addresses
 * @returns 所有地址是否都有效 / Whether all addresses are valid
 *
 * @example
 * ```typescript
 * const addrs = ["0x123...890", "0x456...234"];
 * areValidAddresses(addrs); // true or false
 * ```
 */
export function areValidAddresses(addresses: string[]): boolean {
  if (!Array.isArray(addresses) || addresses.length === 0) {
    return false;
  }

  return addresses.every(isValidAddress);
}

/**
 * 创建一个包含错误信息的验证结果
 * Create a validation result with error message
 *
 * @param valid 是否有效 / Whether valid
 * @param error 错误信息，仅当 valid 为 false 时需要 / Error message (only required if valid is false)
 * @returns 验证结果对象 / Validation result object
 */
export interface ValidationResult {
  valid: boolean;
  error?: string;
}

/**
 * 综合验证 Agent 信息
 * Comprehensive Agent information validation
 *
 * @param agentId Agent ID / Agent ID
 * @param masterWallet 主钱包地址 / Master wallet address
 * @param tier 等级 / Tier
 * @param stakedAmount 质押金额 (wei) / Staked amount (in wei)
 * @returns 验证结果 / Validation result
 */
export function validateAgentInfo(
  agentId: string,
  masterWallet: string,
  tier: number,
  stakedAmount: bigint
): ValidationResult {
  if (!isValidAgentId(agentId)) {
    return {
      valid: false,
      error: `Invalid Agent ID format: ${agentId}`,
    };
  }

  if (!isValidAddress(masterWallet)) {
    return {
      valid: false,
      error: `Invalid master wallet address: ${masterWallet}`,
    };
  }

  if (!isValidTier(tier)) {
    return {
      valid: false,
      error: `Invalid tier: ${tier} (must be 1-4)`,
    };
  }

  const stakeValidation = validateStakeAmount(stakedAmount, tier);
  if (!stakeValidation.valid) {
    return {
      valid: false,
      error: `Insufficient stake for tier ${tier}: ${stakedAmount.toString()} < ${stakeValidation.required.toString()}`,
    };
  }

  return { valid: true };
}
