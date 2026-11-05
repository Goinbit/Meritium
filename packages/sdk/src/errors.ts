/**
 * Meritium SDK Error Classes / Meritium SDK 错误类
 * 统一的错误体系，用于所有 SDK 异常处理
 * Unified error hierarchy for all SDK exception handling
 */

/**
 * Meritium SDK 基础错误类
 * Base error class for all Meritium SDK errors
 */
export class MeritiumSDKError extends Error {
  /**
   * 错误代码 / Error code
   */
  public readonly code: string;

  /**
   * 原始错误对象，用于调试 / Original error object for debugging
   */
  public readonly cause?: Error;

  /**
   * 构造函数 / Constructor
   *
   * @param message 错误信息 / Error message
   * @param code 错误代码 / Error code
   * @param cause 原始错误 / Original error
   */
  constructor(message: string, code: string = "MERITIUM_ERROR", cause?: Error) {
    super(message);
    this.name = this.constructor.name;
    this.code = code;
    this.cause = cause;

    // 确保原型链正确 / Ensure prototype chain is correct
    Object.setPrototypeOf(this, MeritiumSDKError.prototype);
  }

  /**
   * 返回错误的完整信息 / Return full error information
   */
  public toString(): string {
    const causeStr = this.cause ? `\n  Caused by: ${this.cause.message}` : "";
    return `${this.name} [${this.code}]: ${this.message}${causeStr}`;
  }
}

/**
 * 合约交互错误
 * Contract interaction error
 */
export class ContractError extends MeritiumSDKError {
  /**
   * 交易哈希，如果可用 / Transaction hash, if available
   */
  public readonly txHash?: string;

  /**
   * 合约地址 / Contract address
   */
  public readonly contractAddress?: string;

  /**
   * 合约方法名 / Contract method name
   */
  public readonly methodName?: string;

  constructor(
    message: string,
    options?: {
      txHash?: string;
      contractAddress?: string;
      methodName?: string;
      cause?: Error;
    }
  ) {
    super(message, "CONTRACT_ERROR", options?.cause);
    this.txHash = options?.txHash;
    this.contractAddress = options?.contractAddress;
    this.methodName = options?.methodName;
    Object.setPrototypeOf(this, ContractError.prototype);
  }

  public toString(): string {
    const parts = [super.toString()];
    if (this.methodName) parts.push(`  Method: ${this.methodName}`);
    if (this.contractAddress) parts.push(`  Contract: ${this.contractAddress}`);
    if (this.txHash) parts.push(`  TxHash: ${this.txHash}`);
    return parts.join("\n");
  }
}

/**
 * 质押不足错误
 * Insufficient stake error
 */
export class InsufficientStakeError extends MeritiumSDKError {
  /**
   * 需要的质押金额 (wei) / Required stake amount (in wei)
   */
  public readonly required: bigint;

  /**
   * 实际质押金额 (wei) / Actual stake amount (in wei)
   */
  public readonly actual: bigint;

  /**
   * 目标等级 / Target tier
   */
  public readonly tier?: number;

  constructor(
    required: bigint,
    actual: bigint,
    tier?: number,
    cause?: Error
  ) {
    const tierStr = tier ? ` for Tier ${tier}` : "";
    super(
      `Insufficient stake${tierStr}: ${actual.toString()} < ${required.toString()}`,
      "INSUFFICIENT_STAKE",
      cause
    );
    this.required = required;
    this.actual = actual;
    this.tier = tier;
    Object.setPrototypeOf(this, InsufficientStakeError.prototype);
  }
}

/**
 * Agent 未找到错误
 * Agent not found error
 */
export class AgentNotFoundError extends MeritiumSDKError {
  /**
   * 查询的 Agent ID / Queried Agent ID
   */
  public readonly agentId: string;

  constructor(agentId: string, cause?: Error) {
    super(`Agent not found: ${agentId}`, "AGENT_NOT_FOUND", cause);
    this.agentId = agentId;
    Object.setPrototypeOf(this, AgentNotFoundError.prototype);
  }
}

/**
 * 任务未找到错误
 * Task not found error
 */
export class TaskNotFoundError extends MeritiumSDKError {
  /**
   * 查询的任务 ID / Queried task ID
   */
  public readonly taskId: string;

  constructor(taskId: string, cause?: Error) {
    super(`Task not found: ${taskId}`, "TASK_NOT_FOUND", cause);
    this.taskId = taskId;
    Object.setPrototypeOf(this, TaskNotFoundError.prototype);
  }
}

/**
 * 提案未找到错误
 * Proposal not found error
 */
export class ProposalNotFoundError extends MeritiumSDKError {
  /**
   * 查询的提案 ID / Queried proposal ID
   */
  public readonly proposalId: number;

  constructor(proposalId: number, cause?: Error) {
    super(`Proposal not found: ${proposalId}`, "PROPOSAL_NOT_FOUND", cause);
    this.proposalId = proposalId;
    Object.setPrototypeOf(this, ProposalNotFoundError.prototype);
  }
}

/**
 * 未授权错误
 * Unauthorized error
 */
export class UnauthorizedError extends MeritiumSDKError {
  /**
   * 需要的角色或权限 / Required role or permission
   */
  public readonly requiredRole?: string;

  /**
   * 发起者地址 / Initiator address
   */
  public readonly initiator?: string;

  constructor(
    message: string,
    options?: {
      requiredRole?: string;
      initiator?: string;
      cause?: Error;
    }
  ) {
    super(message, "UNAUTHORIZED", options?.cause);
    this.requiredRole = options?.requiredRole;
    this.initiator = options?.initiator;
    Object.setPrototypeOf(this, UnauthorizedError.prototype);
  }
}

/**
 * 网络错误
 * Network error
 */
export class NetworkError extends MeritiumSDKError {
  /**
   * RPC 端点 / RPC endpoint
   */
  public readonly rpcUrl?: string;

  /**
   * 网络错误的具体类型 / Network error type
   */
  public readonly errorType?: "TIMEOUT" | "CONNECTION_REFUSED" | "INVALID_RESPONSE" | "OTHER";

  constructor(
    message: string,
    options?: {
      rpcUrl?: string;
      errorType?: "TIMEOUT" | "CONNECTION_REFUSED" | "INVALID_RESPONSE" | "OTHER";
      cause?: Error;
    }
  ) {
    super(message, "NETWORK_ERROR", options?.cause);
    this.rpcUrl = options?.rpcUrl;
    this.errorType = options?.errorType || "OTHER";
    Object.setPrototypeOf(this, NetworkError.prototype);
  }
}

/**
 * 无效参数错误
 * Invalid parameter error
 */
export class InvalidParameterError extends MeritiumSDKError {
  /**
   * 参数名称 / Parameter name
   */
  public readonly paramName: string;

  /**
   * 收到的参数值 / Received parameter value
   */
  public readonly paramValue: unknown;

  /**
   * 预期的参数格式说明 / Expected parameter format description
   */
  public readonly expectedFormat?: string;

  constructor(
    paramName: string,
    paramValue: unknown,
    expectedFormat?: string,
    cause?: Error
  ) {
    const format = expectedFormat ? ` (expected: ${expectedFormat})` : "";
    super(
      `Invalid parameter: ${paramName}${format}`,
      "INVALID_PARAMETER",
      cause
    );
    this.paramName = paramName;
    this.paramValue = paramValue;
    this.expectedFormat = expectedFormat;
    Object.setPrototypeOf(this, InvalidParameterError.prototype);
  }
}

/**
 * 交易失败错误
 * Transaction failed error
 */
export class TransactionFailedError extends MeritiumSDKError {
  /**
   * 交易哈希 / Transaction hash
   */
  public readonly txHash?: string;

  /**
   * 失败原因 / Failure reason
   */
  public readonly reason?: string;

  /**
   * 是否已确认（失败已在链上确认） / Whether confirmed (failure confirmed on chain)
   */
  public readonly isConfirmed: boolean;

  constructor(
    txHash: string,
    options?: {
      reason?: string;
      isConfirmed?: boolean;
      cause?: Error;
    }
  ) {
    super(
      `Transaction failed: ${txHash}${options?.reason ? ` (${options.reason})` : ""}`,
      "TRANSACTION_FAILED",
      options?.cause
    );
    this.txHash = txHash;
    this.reason = options?.reason;
    this.isConfirmed = options?.isConfirmed ?? false;
    Object.setPrototypeOf(this, TransactionFailedError.prototype);
  }
}

/**
 * 交易超时错误
 * Transaction timeout error
 */
export class TransactionTimeoutError extends MeritiumSDKError {
  /**
   * 交易哈希 / Transaction hash
   */
  public readonly txHash?: string;

  /**
   * 超时时间（毫秒） / Timeout duration (milliseconds)
   */
  public readonly timeoutMs: number;

  constructor(
    timeoutMs: number,
    txHash?: string,
    cause?: Error
  ) {
    super(
      `Transaction timeout after ${timeoutMs}ms${txHash ? `: ${txHash}` : ""}`,
      "TRANSACTION_TIMEOUT",
      cause
    );
    this.txHash = txHash;
    this.timeoutMs = timeoutMs;
    Object.setPrototypeOf(this, TransactionTimeoutError.prototype);
  }
}

/**
 * 配置错误
 * Configuration error
 */
export class ConfigurationError extends MeritiumSDKError {
  /**
   * 缺失或无效的配置项 / Missing or invalid config key
   */
  public readonly configKey?: string;

  constructor(
    message: string,
    configKey?: string,
    cause?: Error
  ) {
    super(message, "CONFIGURATION_ERROR", cause);
    this.configKey = configKey;
    Object.setPrototypeOf(this, ConfigurationError.prototype);
  }
}

/**
 * 余额不足错误
 * Insufficient balance error
 */
export class InsufficientBalanceError extends MeritiumSDKError {
  /**
   * 所需的余额 / Required balance
   */
  public readonly required: bigint;

  /**
   * 实际余额 / Actual balance
   */
  public readonly actual: bigint;

  /**
   * 代币符号 / Token symbol
   */
  public readonly tokenSymbol?: string;

  constructor(
    required: bigint,
    actual: bigint,
    tokenSymbol?: string,
    cause?: Error
  ) {
    const symbol = tokenSymbol ? ` ${tokenSymbol}` : "";
    super(
      `Insufficient balance${symbol}: ${actual.toString()} < ${required.toString()}`,
      "INSUFFICIENT_BALANCE",
      cause
    );
    this.required = required;
    this.actual = actual;
    this.tokenSymbol = tokenSymbol;
    Object.setPrototypeOf(this, InsufficientBalanceError.prototype);
  }
}

/**
 * 检查错误是否为某个特定类型
 * Check if error is of a specific type
 *
 * @param error 错误对象 / Error object
 * @param errorClass 错误类 / Error class
 * @returns 是否为该类型 / Whether it's that type
 *
 * @example
 * ```typescript
 * try {
 *   // some operation
 * } catch (error) {
 *   if (isError(error, AgentNotFoundError)) {
 *     console.log("Agent not found");
 *   }
 * }
 * ```
 */
export function isError<T extends MeritiumSDKError>(
  error: unknown,
  errorClass: new (...args: unknown[]) => T
): error is T {
  return error instanceof errorClass;
}

/**
 * 安全地获取错误信息
 * Safely get error message
 *
 * @param error 任何错误对象 / Any error object
 * @returns 错误信息 / Error message
 *
 * @example
 * ```typescript
 * const msg = getErrorMessage(error);
 * console.log(msg);
 * ```
 */
export function getErrorMessage(error: unknown): string {
  if (error instanceof Error) {
    return error.message;
  }

  if (typeof error === "string") {
    return error;
  }

  if (error && typeof error === "object") {
    const e = error as Record<string, unknown>;
    return String(e.message || e.reason || e);
  }

  return String(error);
}

/**
 * Type-safe dynamic contract method invocation.
 * Replaces `(contract as any).method(...)` patterns.
 */
// eslint-disable-next-line @typescript-eslint/no-explicit-any
export function callMethod(contract: any, method: string, ...args: unknown[]): Promise<any> {
  return contract[method](...args);
}
