/**
 * Meritium SDK Format Utilities / Meritium SDK 格式化工具
 * 提供 MTC、地址、时间戳等格式化函数
 * Provides formatting functions for MTC, addresses, timestamps, etc.
 */

import { ethers } from "ethers";

/**
 * MTC 代币精度 (wei) / MTC token precision (wei)
 * 1 MTC = 10^18 wei
 */
const MTC_DECIMALS = 18;

/**
 * 将 wei 格式化为易读的 MTC 字符串，带千分位分隔符
 * Format wei to human-readable MTC string with thousand separators
 *
 * @param wei 金额（wei） / Amount in wei
 * @param decimals 小数位数 / Decimal places (default: 6)
 * @returns 格式化的字符串，如 "1,234.567890 MTC" / Formatted string like "1,234.567890 MTC"
 *
 * @example
 * ```typescript
 * formatMTC(1500000000000000000n); // "1.500000 MTC"
 * formatMTC(1234567890000000000n, 2); // "1,234.57 MTC"
 * ```
 */
export function formatMTC(wei: bigint, decimals: number = 6): string {
  const mtcBigDecimal = parseFloat(ethers.formatUnits(wei, MTC_DECIMALS));

  // 处理小数位数 / Handle decimal places
  const fixed = mtcBigDecimal.toFixed(decimals);

  // 添加千分位分隔符 / Add thousand separators
  const [intPart, fracPart] = fixed.split(".");
  const formattedInt = intPart.replace(/\B(?=(\d{3})+(?!\d))/g, ",");

  return fracPart ? `${formattedInt}.${fracPart} MTC` : `${formattedInt} MTC`;
}

/**
 * 将 MTC 字符串转换为 wei
 * Parse MTC string to wei
 *
 * @param mtcString MTC 字符串，如 "1.5" / MTC string like "1.5"
 * @returns wei 格式的 BigInt / BigInt in wei format
 * @throws 如果字符串格式无效 / Throws if string format is invalid
 *
 * @example
 * ```typescript
 * parseMTC("1.5"); // 1500000000000000000n
 * parseMTC("1234.567890"); // 1234567890000000000n
 * ```
 */
export function parseMTC(mtcString: string): bigint {
  try {
    // 移除空白和 "MTC" 后缀 / Remove whitespace and "MTC" suffix
    const cleaned = mtcString.trim().replace(/\s*MTC\s*$/i, "").trim();

    // 使用 ethers 的 parseUnits 函数 / Use ethers' parseUnits function
    return ethers.parseUnits(cleaned, MTC_DECIMALS);
  } catch (error) {
    throw new Error(`Invalid MTC format: "${mtcString}". Expected format: "1.5" or "1,234.56"`);
  }
}

/**
 * 缩短地址，显示首尾各 4 个字符
 * Shorten address to show first and last 4 characters
 *
 * @param address 完整地址 / Full address
 * @returns 缩短的地址，如 "0x1234...5678" / Shortened address like "0x1234...5678"
 *
 * @example
 * ```typescript
 * shortenAddress("0x1234567890123456789012345678901234567890");
 * // "0x1234...7890"
 * ```
 */
export function shortenAddress(address: string): string {
  if (!address || address.length < 10) {
    return address;
  }
  return `${address.slice(0, 6)}...${address.slice(-4)}`;
}

/**
 * 缩短 Agent ID，显示首尾各 4 个字符
 * Shorten Agent ID to show first and last 4 characters
 *
 * @param id Agent ID (32字节十六进制) / Agent ID (32-byte hex)
 * @returns 缩短的 ID，如 "0xabcd...ef01" / Shortened ID like "0xabcd...ef01"
 *
 * @example
 * ```typescript
 * shortenAgentId("0xabcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789");
 * // "0xabcd...6789"
 * ```
 */
export function shortenAgentId(id: string): string {
  if (!id || id.length < 10) {
    return id;
  }
  return `${id.slice(0, 6)}...${id.slice(-4)}`;
}

/**
 * 格式化 Agent 等级为易读文本
 * Format Agent tier to human-readable text
 *
 * @param tier Agent 等级 (1-4) / Agent tier (1-4)
 * @returns 格式化的等级文本 / Formatted tier text
 *
 * @example
 * ```typescript
 * formatTier(1); // "Tier 1 (Basic) - 500 MTC"
 * formatTier(4); // "Tier 4 (Elite) - 15,000 MTC"
 * ```
 */
export function formatTier(tier: number): string {
  const tierInfo: Record<number, { name: string; stake: number }> = {
    1: { name: "Basic", stake: 500 },
    2: { name: "Advanced", stake: 2000 },
    3: { name: "Expert", stake: 5000 },
    4: { name: "Elite", stake: 15000 },
  };

  const info = tierInfo[tier];
  if (!info) {
    return `Unknown (Tier ${tier})`;
  }

  return `Tier ${tier} (${info.name}) - ${info.stake.toLocaleString()} MTC`;
}

/**
 * 格式化 UNIX 时间戳为可读的日期时间字符串
 * Format UNIX timestamp to human-readable datetime string
 *
 * @param timestamp UNIX 时间戳（秒） / UNIX timestamp in seconds
 * @param locale 地区码 / Locale code (default: "en-US")
 * @returns 格式化的日期时间，如 "2026-04-01 12:00:00 UTC" / Formatted datetime like "2026-04-01 12:00:00 UTC"
 *
 * @example
 * ```typescript
 * formatTimestamp(1743638400); // "2026-04-01 00:00:00 UTC"
 * ```
 */
export function formatTimestamp(timestamp: number, locale: string = "en-US"): string {
  const date = new Date(timestamp * 1000); // 转换为毫秒 / Convert to milliseconds

  // 使用 toLocaleString 获取本地化的日期时间 / Use toLocaleString for localized datetime
  const dateStr = date.toLocaleString(locale, {
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
    hour12: false,
    timeZone: "UTC",
  });

  // 转换为 YYYY-MM-DD HH:MM:SS UTC 格式 / Convert to YYYY-MM-DD HH:MM:SS UTC format
  const parts = dateStr.match(/(\d+)\/(\d+)\/(\d+),\s(\d+):(\d+):(\d+)/);
  if (parts) {
    const [, month, day, year, hour, minute, second] = parts;
    return `${year}-${month}-${day} ${hour}:${minute}:${second} UTC`;
  }

  return date.toISOString();
}

/**
 * 格式化时间差，显示为易读的相对时间
 * Format time difference as human-readable relative time
 *
 * @param startTime 开始时间戳（秒） / Start timestamp in seconds
 * @param endTime 结束时间戳（秒），默认为当前时间 / End timestamp in seconds, defaults to now
 * @returns 相对时间字符串，如 "2 days ago" 或 "in 3 hours" / Relative time string like "2 days ago" or "in 3 hours"
 *
 * @example
 * ```typescript
 * const now = Math.floor(Date.now() / 1000);
 * formatTimestamp(now - 7200); // "2 hours ago"
 * ```
 */
export function formatRelativeTime(startTime: number, endTime?: number): string {
  const end = endTime || Math.floor(Date.now() / 1000);
  const diff = end - startTime;
  const absDiff = Math.abs(diff);

  const units = [
    { name: "year", seconds: 31536000 },
    { name: "month", seconds: 2592000 },
    { name: "day", seconds: 86400 },
    { name: "hour", seconds: 3600 },
    { name: "minute", seconds: 60 },
  ];

  for (const unit of units) {
    if (absDiff >= unit.seconds) {
      const count = Math.floor(absDiff / unit.seconds);
      const plural = count > 1 ? "s" : "";
      const direction = diff < 0 ? "ago" : "from now";
      return `${count} ${unit.name}${plural} ${direction}`;
    }
  }

  return "just now";
}

/**
 * 格式化百分比数值
 * Format percentage value
 *
 * @param value 百分比值 (0-100) / Percentage value (0-100)
 * @param decimals 小数位数 / Decimal places (default: 2)
 * @returns 格式化的百分比字符串，如 "85.50%" / Formatted percentage string like "85.50%"
 *
 * @example
 * ```typescript
 * formatPercentage(85.5); // "85.50%"
 * formatPercentage(33.333, 1); // "33.3%"
 * ```
 */
export function formatPercentage(value: number, decimals: number = 2): string {
  return `${value.toFixed(decimals)}%`;
}

/**
 * 格式化大数字，使用 K、M、B 等后缀
 * Format large numbers with K, M, B suffixes
 *
 * @param num 数字 / Number
 * @param decimals 小数位数 / Decimal places (default: 2)
 * @returns 格式化的字符串，如 "1.23K" 或 "456.78M" / Formatted string like "1.23K" or "456.78M"
 *
 * @example
 * ```typescript
 * formatCompactNumber(1234); // "1.23K"
 * formatCompactNumber(1234567); // "1.23M"
 * formatCompactNumber(1234567890); // "1.23B"
 * ```
 */
export function formatCompactNumber(num: number, decimals: number = 2): string {
  const suffixes = ["", "K", "M", "B", "T"];
  let index = 0;
  let value = num;

  while (value >= 1000 && index < suffixes.length - 1) {
    value /= 1000;
    index++;
  }

  return `${value.toFixed(decimals)}${suffixes[index]}`;
}
