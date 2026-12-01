/**
 * Meritium SDK Version Information / Meritium SDK 版本信息
 */

/**
 * SDK 版本号 / SDK version number
 * See CHANGELOG.md for version history.
 */
export const SDK_VERSION = "0.1.0";

/**
 * SDK 语义版本对象 / SDK semantic version object
 */
export const SDK_VERSION_PARTS = {
  major: 0,
  minor: 1,
  patch: 0,
};

import { SUPPORTED_CHAIN_IDS as MANIFEST_SUPPORTED_CHAIN_IDS } from "./protocol";

/**
 * 支持的 Meritium 链 ID / Supported Meritium chain IDs
 * Derived from protocol manifest (devnet/testnet/mainnet).
 */
export const SUPPORTED_CHAIN_IDS: number[] = [...MANIFEST_SUPPORTED_CHAIN_IDS];

/**
 * 最小支持的 Solidity 版本 / Minimum supported Solidity version
 */
export const MIN_SOLIDITY_VERSION = "0.8.24";

/**
 * 最小支持的 ethers.js 版本 / Minimum supported ethers.js version
 */
export const MIN_ETHERS_VERSION = "6.0.0";

/**
 * SDK 发布信息 / SDK release information
 */
export const RELEASE_INFO = {
  version: SDK_VERSION,
  releaseDate: "2026-04-01",
  stability: "STABLE" as const,
  features: [
    "Complete Agent module for registry and management",
    "Task Market for task creation and assignment",
    "Reputation system with oracle integration",
    "DAO governance module with voting",
    "Wallet integration for SubWallet management",
    "Slash manager for penalty execution",
    "Token module for MTC operations",
    "Event emission system for real-time updates",
    "Comprehensive error handling",
    "Format utilities for MTC, addresses, timestamps",
    "Validation utilities for input verification",
  ],
};

/**
 * 获取 SDK 版本信息 / Get SDK version information
 *
 * @returns 版本信息对象 / Version information object
 *
 * @example
 * ```typescript
 * const info = getVersionInfo();
 * console.log(info.version); // "1.0.0"
 * console.log(info.releaseDate); // "2026-04-01"
 * ```
 */
export function getVersionInfo() {
  return {
    version: SDK_VERSION,
    major: SDK_VERSION_PARTS.major,
    minor: SDK_VERSION_PARTS.minor,
    patch: SDK_VERSION_PARTS.patch,
    releaseDate: RELEASE_INFO.releaseDate,
    stability: RELEASE_INFO.stability,
    supportedChains: SUPPORTED_CHAIN_IDS,
    minSolidityVersion: MIN_SOLIDITY_VERSION,
    minEthersVersion: MIN_ETHERS_VERSION,
  };
}

/**
 * 检查版本是否满足最小要求 / Check if version meets minimum requirement
 *
 * @param version 要检查的版本字符串 / Version string to check
 * @param minVersion 最小要求版本 / Minimum required version
 * @returns 是否满足要求 / Whether version meets requirement
 *
 * @example
 * ```typescript
 * isVersionCompatible("6.5.0", "6.0.0"); // true
 * isVersionCompatible("5.9.0", "6.0.0"); // false
 * ```
 */
export function isVersionCompatible(version: string, minVersion: string): boolean {
  const parseVersion = (v: string): number[] => {
    return v.split(".").map((part) => parseInt(part, 10) || 0);
  };

  const versionParts = parseVersion(version);
  const minParts = parseVersion(minVersion);

  for (let i = 0; i < Math.max(versionParts.length, minParts.length); i++) {
    const v = versionParts[i] || 0;
    const m = minParts[i] || 0;

    if (v > m) return true;
    if (v < m) return false;
  }

  return true;
}

/**
 * 检查 SDK 是否在支持的链上 / Check if SDK is on a supported chain
 *
 * @param chainId 链 ID / Chain ID
 * @returns 是否在支持的链上 / Whether on supported chain
 *
 * @example
 * ```typescript
 * isSupportedChain(20260401); // true
 * isSupportedChain(1); // false
 * ```
 */
export function isSupportedChain(chainId: number): boolean {
  return SUPPORTED_CHAIN_IDS.includes(chainId);
}
