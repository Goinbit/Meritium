/**
 * 输出格式化工具函数
 * Output Formatting Utilities
 */

/**
 * 格式化 MTC 金额
 * Format MTC amount with proper decimals and thousand separators
 *
 * @param wei 以 Wei 为单位的金额 / Amount in Wei (10^18 = 1 MTC)
 * @returns 格式化后的字符串 / Formatted string like "1,234.56 MTC"
 */
export function formatMTC(wei: bigint): string {
  // 1 MTC = 10^18 Wei
  const mtc = Number(wei) / 10 ** 18;

  // 格式化为千位分隔符和 2 位小数 / Format with commas and 2 decimals
  return `${mtc.toLocaleString('en-US', {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  })} MTC`;
}

/**
 * 格式化 Gas 价格
 * Format gas price in Gwei
 *
 * @param wei Gas 价格（Wei） / Gas price in Wei
 * @returns 格式化后的字符串 / Formatted string like "100 Gwei"
 */
export function formatGasPrice(wei: bigint): string {
  const gwei = Number(wei) / 10 ** 9;

  return `${gwei.toLocaleString('en-US', {
    minimumFractionDigits: 0,
    maximumFractionDigits: 2,
  })} Gwei`;
}

/**
 * 格式化钱包地址
 * Format wallet address for display (shortened)
 *
 * @param address 完整地址 / Full address
 * @param chars 前后各保留的字符数 / Characters to show on each side
 * @returns 缩写后的地址 / Shortened address like "0x123...abc"
 */
export function formatAddress(address: string, chars: number = 6): string {
  if (address.length <= chars * 2 + 2) {
    return address;
  }

  return `${address.slice(0, chars)}...${address.slice(-chars)}`;
}

/**
 * 格式化 Agent ID
 * Format Agent ID for display
 *
 * @param agentId Agent ID
 * @returns 格式化后的 ID / Formatted Agent ID
 */
export function formatAgentId(agentId: string): string {
  if (agentId.length <= 12) {
    return agentId;
  }

  return `${agentId.slice(0, 6)}...${agentId.slice(-6)}`;
}

/**
 * 格式化 Agent 等级
 * Format Agent tier with visual indicators
 *
 * @param tier 等级数字 (1-4) / Tier number (1-4)
 * @returns 格式化后的等级描述 / Formatted tier description
 */
export function formatTier(tier: number): string {
  const tierNames: { [key: number]: string } = {
    1: '⭐ Tier 1 (Basic)',
    2: '⭐⭐ Tier 2 (Advanced)',
    3: '⭐⭐⭐ Tier 3 (Expert)',
    4: '⭐⭐⭐⭐ Tier 4 (Elite)',
  };

  return tierNames[tier] || `Tier ${tier}`;
}

/**
 * 格式化状态文本
 * Format status with color indicators (for CLI)
 *
 * @param status 状态字符串 / Status string
 * @returns 带颜色标记的状态文本 / Status with color markers
 */
export function formatStatus(status: string): string {
  const statusMap: { [key: string]: string } = {
    active: '✓ Active',
    inactive: '✗ Inactive',
    pending: '⏳ Pending',
    completed: '✓ Completed',
    failed: '✗ Failed',
    slashed: '⚠ Slashed',
    submitted_for_verification: '⏳ Awaiting Verification',
    verified_approved: '✓ Verified & Approved',
    verified_rejected: '✗ Verified & Rejected',
  };

  return statusMap[status] || status;
}

/**
 * 格式化时间戳
 * Format Unix timestamp to human-readable date/time
 *
 * @param timestamp Unix 时间戳（秒） / Unix timestamp in seconds
 * @returns 格式化后的时间字符串 / Formatted time string
 */
export function formatTimestamp(timestamp: number): string {
  const date = new Date(timestamp * 1000);

  // 如果是今天，显示时间；否则显示日期 / Show time if today, else date
  const today = new Date();
  const isToday =
    date.getFullYear() === today.getFullYear() &&
    date.getMonth() === today.getMonth() &&
    date.getDate() === today.getDate();

  if (isToday) {
    return date.toLocaleTimeString('en-US', {
      hour: '2-digit',
      minute: '2-digit',
      second: '2-digit',
    });
  }

  return date.toLocaleDateString('en-US', {
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  });
}

/**
 * 格式化持续时间
 * Format duration in human-readable format
 *
 * @param seconds 秒数 / Duration in seconds
 * @returns 格式化后的持续时间 / Formatted duration like "1d 2h 30m"
 */
export function formatDuration(seconds: number): string {
  const days = Math.floor(seconds / 86400);
  const hours = Math.floor((seconds % 86400) / 3600);
  const minutes = Math.floor((seconds % 3600) / 60);
  const secs = seconds % 60;

  const parts: string[] = [];

  if (days > 0) parts.push(`${days}d`);
  if (hours > 0) parts.push(`${hours}h`);
  if (minutes > 0) parts.push(`${minutes}m`);
  if (secs > 0 && parts.length === 0) parts.push(`${secs}s`);

  return parts.join(' ') || '0s';
}

/**
 * 格式化表格
 * Format data as an ASCII table for CLI display
 *
 * @param rows 表格行 / Table rows
 * @param columns 列名 / Column names
 * @returns 格式化后的表格字符串 / Formatted table string
 */
export function formatTable(
  rows: Record<string, any>[],
  columns: string[]
): string {
  if (rows.length === 0) {
    return 'No data';
  }

  // 计算列宽 / Calculate column widths
  const widths: { [key: string]: number } = {};

  for (const col of columns) {
    widths[col] = col.length;

    for (const row of rows) {
      const value = String(row[col] || '');
      widths[col] = Math.max(widths[col], value.length);
    }
  }

  // 构建分隔线 / Build separator line
  const separator =
    '+-' +
    columns.map((col) => '-'.repeat(widths[col])).join('-+-') +
    '-+';

  // 构建表头 / Build header
  const header =
    '| ' +
    columns.map((col) => col.padEnd(widths[col])).join(' | ') +
    ' |';

  // 构建行 / Build rows
  const lines = [separator, header, separator];

  for (const row of rows) {
    const line =
      '| ' +
      columns
        .map((col) => String(row[col] || '').padEnd(widths[col]))
        .join(' | ') +
      ' |';

    lines.push(line);
  }

  lines.push(separator);

  return lines.join('\n');
}

/**
 * 格式化百分比
 * Format percentage with proper notation
 *
 * @param value 百分比值 (0-100) / Percentage value (0-100)
 * @param decimals 小数位数 / Number of decimals
 * @returns 格式化百分比 / Formatted percentage like "45.67%"
 */
export function formatPercentage(value: number, decimals: number = 2): string {
  return `${value.toFixed(decimals)}%`;
}

/**
 * 格式化大数字
 * Format large numbers with K, M, B notation
 *
 * @param num 数字 / Number
 * @returns 格式化后的数字 / Formatted number like "1.2M"
 */
export function formatLargeNumber(num: number): string {
  if (num >= 1000000000) {
    return `${(num / 1000000000).toFixed(1)}B`;
  }

  if (num >= 1000000) {
    return `${(num / 1000000).toFixed(1)}M`;
  }

  if (num >= 1000) {
    return `${(num / 1000).toFixed(1)}K`;
  }

  return String(num);
}

/**
 * 颜色代码（用于 CLI 输出） / ANSI color codes for CLI
 */
export const colors = {
  reset: '\x1b[0m',
  bright: '\x1b[1m',
  dim: '\x1b[2m',
  red: '\x1b[31m',
  green: '\x1b[32m',
  yellow: '\x1b[33m',
  blue: '\x1b[34m',
  magenta: '\x1b[35m',
  cyan: '\x1b[36m',
};

/**
 * 添加颜色到文本 / Add color to text
 *
 * @param text 文本 / Text
 * @param color 颜色代码 / Color code
 * @returns 带颜色的文本 / Colored text
 */
export function colorize(text: string, color: string): string {
  return `${color}${text}${colors.reset}`;
}

/**
 * 成功消息格式化 / Format success message
 */
export function success(message: string): string {
  return colorize(`✓ ${message}`, colors.green);
}

/**
 * 错误消息格式化 / Format error message
 */
export function error(message: string): string {
  return colorize(`✗ ${message}`, colors.red);
}

/**
 * 警告消息格式化 / Format warning message
 */
export function warning(message: string): string {
  return colorize(`⚠ ${message}`, colors.yellow);
}

/**
 * 信息消息格式化 / Format info message
 */
export function info(message: string): string {
  return colorize(`ℹ ${message}`, colors.cyan);
}
