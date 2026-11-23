/**
 * Meritium MTC Faucet Service / Meritium MTC 水龙头服务
 *
 * 功能 / Features:
 * - RESTful API for MTC token distribution on testnet
 * - Rate limiting: 1000 MTC per address per 24 hours
 * - Address validation (Ethereum format)
 * - Error handling and logging
 * - Health check endpoint
 * - Faucet status monitoring
 *
 * 前置要求 / Prerequisites:
 * - Node.js >= 16
 * - ethers.js library
 * - Express.js
 * - TypeScript
 */

import express, { Request, Response, NextFunction } from 'express';
import { ethers } from 'ethers';
import dotenv from 'dotenv';
import cors from 'cors';

// 加载环境变量
dotenv.config();

// ============================================================================
// Types & Interfaces
// ============================================================================

interface FaucetConfig {
  rpcUrl: string;
  privateKey: string;
  mtcTokenAddress: string;
  maxPerDay: bigint;          // 每日最大领取量 1000 MTC
  cooldownHours: number;       // 冷却时间 24h
  port: number;
  minBalance: bigint;          // 水龙头最小余额
}

interface DripRequest {
  address: string;
}

interface DripResponse {
  success: boolean;
  message: string;
  txHash?: string;
  amount?: string;
  cooldownUntil?: number;
  error?: string;
}

interface FaucetStatus {
  active: boolean;
  balance: string;
  totalDistributed: string;
  networkInfo: {
    chainId: number;
    rpcUrl: string;
  };
  limits: {
    maxPerDay: string;
    cooldownHours: number;
  };
  uptime: number;
}

interface UserRecord {
  address: string;
  lastClaimTime: number;
  totalClaimed: bigint;
  claimCount: number;
}

// ============================================================================
// Configuration / 配置
// ============================================================================

const config: FaucetConfig = {
  rpcUrl: process.env.RPC_URL || 'http://localhost:8545',
  privateKey: process.env.FAUCET_PRIVATE_KEY || '0x' + '1'.repeat(64),
  mtcTokenAddress: process.env.MTC_TOKEN_ADDRESS || '0x5555555555555555555555555555555555555555',
  maxPerDay: BigInt(1000) * BigInt(10 ** 18),  // 1000 MTC with 18 decimals
  cooldownHours: 24,
  port: parseInt(process.env.FAUCET_PORT || '3000'),
  minBalance: BigInt(100) * BigInt(10 ** 18),  // 100 MTC minimum balance
};

// ============================================================================
// Global State / 全局状态
// ============================================================================

const app = express();
const userClaims = new Map<string, UserRecord>();
const serverStartTime = Date.now();

// Simple in-memory database for user claims
// 在实际应用中应使用数据库（Redis, PostgreSQL 等）
const claimDatabase = new Map<string, { timestamp: number; amount: bigint }[]>();

// ============================================================================
// EVM Provider & Signer Setup
// ============================================================================

let provider: ethers.JsonRpcProvider;
let signer: ethers.Wallet;
let mtcToken: ethers.Contract;

const initializeProvider = async () => {
  try {
    provider = new ethers.JsonRpcProvider(config.rpcUrl);
    signer = new ethers.Wallet(config.privateKey, provider);

    // MTC Token ABI (ERC20 + mint function)
    const mtcAbi = [
      'function transfer(address to, uint256 amount) public returns (bool)',
      'function balanceOf(address account) public view returns (uint256)',
      'function decimals() public view returns (uint8)',
      'function totalSupply() public view returns (uint256)',
      'function approve(address spender, uint256 amount) public returns (bool)',
      'event Transfer(address indexed from, address indexed to, uint256 value)',
    ];

    mtcToken = new ethers.Contract(config.mtcTokenAddress, mtcAbi, signer);

    console.log('[Faucet] Initialized');
    console.log(`[Faucet] Signer Address: ${await signer.getAddress()}`);
    console.log(`[Faucet] MTC Token Address: ${config.mtcTokenAddress}`);
    console.log(`[Faucet] RPC URL: ${config.rpcUrl}`);

    return true;
  } catch (error) {
    console.error('[Faucet] Initialization failed:', error);
    return false;
  }
};

// ============================================================================
// Middleware / 中间件
// ============================================================================

// CORS 支持
app.use(cors());

// JSON 解析
app.use(express.json());

// Request logging
app.use((req: Request, _res: Response, _next: NextFunction) => {
  const timestamp = new Date().toISOString();
  console.log(`[${timestamp}] ${req.method} ${req.path}`);
  _next();
});

// Error handling middleware
app.use((err: Error, req: Request, res: Response, _next: NextFunction) => {
  console.error('[Error]', err);
  res.status(500).json({
    success: false,
    error: 'Internal server error',
    message: err.message,
  });
});

// ============================================================================
// Helper Functions / 辅助函数
// ============================================================================

/**
 * 验证以太坊地址格式
 */
const isValidAddress = (address: string): boolean => {
  try {
    return ethers.isAddress(address);
  } catch {
    return false;
  }
};

/**
 * 规范化地址（转换为校验和格式）
 */
const normalizeAddress = (address: string): string => {
  return ethers.getAddress(address);
};

/**
 * 检查用户是否在冷却期内
 */
const isInCooldown = (address: string): { inCooldown: boolean; cooldownUntil: number } => {
  const record = userClaims.get(address.toLowerCase());

  if (!record) {
    return { inCooldown: false, cooldownUntil: 0 };
  }

  const cooldownUntil = record.lastClaimTime + config.cooldownHours * 3600 * 1000;
  const now = Date.now();

  return {
    inCooldown: now < cooldownUntil,
    cooldownUntil: cooldownUntil,
  };
};

/**
 * 检查用户今天是否已达到最大领取量
 */
const checkDailyLimit = (address: string): { withinLimit: boolean; claimed: bigint; remaining: bigint } => {
  const claims = claimDatabase.get(address.toLowerCase()) || [];

  // 过滤 24 小时内的领取记录
  const oneDayAgo = Date.now() - 24 * 3600 * 1000;
  const recentClaims = claims.filter((claim) => claim.timestamp > oneDayAgo);

  const totalClaimed = recentClaims.reduce((sum, claim) => sum + claim.amount, BigInt(0));
  const remaining = config.maxPerDay - totalClaimed;

  return {
    withinLimit: remaining > BigInt(0),
    claimed: totalClaimed,
    remaining: remaining > BigInt(0) ? remaining : BigInt(0),
  };
};

/**
 * 记录用户领取
 */
const recordClaim = (address: string, amount: bigint, _txHash: string): void => {
  const lowerAddress = address.toLowerCase();
  const normalizedAddress = normalizeAddress(address);

  // 更新用户记录
  const record = userClaims.get(lowerAddress) || {
    address: normalizedAddress,
    lastClaimTime: Date.now(),
    totalClaimed: BigInt(0),
    claimCount: 0,
  };

  record.lastClaimTime = Date.now();
  record.totalClaimed += amount;
  record.claimCount += 1;

  userClaims.set(lowerAddress, record);

  // 记录到数据库
  if (!claimDatabase.has(lowerAddress)) {
    claimDatabase.set(lowerAddress, []);
  }

  claimDatabase.get(lowerAddress)!.push({
    timestamp: Date.now(),
    amount: amount,
  });

  console.log(`[Record] Claim recorded: ${normalizedAddress} claimed ${ethers.formatEther(amount)} MTC`);
};

/**
 * 获取水龙头余额
 */
const getFaucetBalance = async (): Promise<bigint> => {
  try {
    const balance = await mtcToken.balanceOf(await signer.getAddress());
    return BigInt(balance.toString());
  } catch (error) {
    console.error('[Balance Check] Error:', error);
    return BigInt(0);
  }
};

/**
 * 执行 MTC 转账
 */
const transferMTC = async (toAddress: string, amount: bigint): Promise<{ success: boolean; txHash?: string; error?: string }> => {
  try {
    const normalizedAddress = normalizeAddress(toAddress);

    // 检查水龙头余额
    const faucetBalance = await getFaucetBalance();
    if (faucetBalance < amount) {
      return {
        success: false,
        error: `Faucet balance insufficient. Available: ${ethers.formatEther(faucetBalance)} MTC, Requested: ${ethers.formatEther(amount)} MTC`,
      };
    }

    // 创建转账交易
    console.log(`[Transfer] Sending ${ethers.formatEther(amount)} MTC to ${normalizedAddress}`);

    const tx = await mtcToken.transfer(normalizedAddress, amount);
    const receipt = await tx.wait();

    if (receipt && receipt.hash) {
      console.log(`[Transfer] Success: ${receipt.hash}`);
      return { success: true, txHash: receipt.hash };
    } else {
      return { success: false, error: 'Transaction failed to confirm' };
    }
  } catch (error) {
    const errorMsg = error instanceof Error ? error.message : String(error);
    console.error('[Transfer] Error:', errorMsg);
    return { success: false, error: errorMsg };
  }
};

// ============================================================================
// API Routes / API 路由
// ============================================================================

/**
 * POST /api/drip
 * 领取 MTC 代币
 *
 * Request:
 * {
 *   "address": "0x..."
 * }
 *
 * Response:
 * {
 *   "success": true|false,
 *   "message": "...",
 *   "txHash": "0x...",
 *   "amount": "1000000000000000000",  // Wei
 *   "cooldownUntil": 1234567890000,
 *   "error": "..."
 * }
 */
app.post('/api/drip', async (req: Request, res: Response) => {
  try {
    const { address } = req.body as DripRequest;

    // 输入验证
    if (!address) {
      return res.status(400).json({
        success: false,
        message: 'Missing address parameter',
        error: 'address_required',
      });
    }

    // 地址格式验证
    if (!isValidAddress(address)) {
      return res.status(400).json({
        success: false,
        message: 'Invalid Ethereum address format',
        error: 'invalid_address',
      });
    }

    const normalizedAddress = normalizeAddress(address);
    const lowerAddress = normalizedAddress.toLowerCase();

    // 冷却期检查
    const cooldownCheck = isInCooldown(lowerAddress);
    if (cooldownCheck.inCooldown) {
      const cooldownHours = Math.ceil((cooldownCheck.cooldownUntil - Date.now()) / 3600000);
      return res.status(429).json({
        success: false,
        message: `Please wait ${cooldownHours} hours before claiming again`,
        cooldownUntil: cooldownCheck.cooldownUntil,
        error: 'in_cooldown',
      });
    }

    // 每日限额检查
    const limitCheck = checkDailyLimit(lowerAddress);
    if (!limitCheck.withinLimit) {
      return res.status(429).json({
        success: false,
        message: `Daily limit exceeded. Already claimed ${ethers.formatEther(limitCheck.claimed)} MTC today`,
        error: 'daily_limit_exceeded',
      });
    }

    // 确定实际转账金额（取决于剩余限额和水龙头余额）
    const amount = config.maxPerDay;

    // 执行转账
    const transferResult = await transferMTC(normalizedAddress, amount);

    if (!transferResult.success) {
      return res.status(400).json({
        success: false,
        message: `Transfer failed: ${transferResult.error}`,
        error: 'transfer_failed',
      });
    }

    // 记录领取
    recordClaim(normalizedAddress, amount, transferResult.txHash!);

    return res.status(200).json({
      success: true,
      message: 'MTC tokens distributed successfully',
      txHash: transferResult.txHash,
      amount: amount.toString(),
      cooldownUntil: Date.now() + config.cooldownHours * 3600 * 1000,
    } as DripResponse);
  } catch (error) {
    const errorMsg = error instanceof Error ? error.message : String(error);
    console.error('[Drip] Error:', errorMsg);
    return res.status(500).json({
      success: false,
      message: 'Internal server error',
      error: errorMsg,
    });
  }
});

/**
 * GET /api/status
 * 获取水龙头状态
 *
 * Response:
 * {
 *   "active": true,
 *   "balance": "1000000000000000000",
 *   "totalDistributed": "5000000000000000000",
 *   "networkInfo": {
 *     "chainId": 1337,
 *     "rpcUrl": "http://localhost:8545"
 *   },
 *   "limits": {
 *     "maxPerDay": "1000000000000000000",
 *     "cooldownHours": 24
 *   },
 *   "uptime": 3600000
 * }
 */
app.get('/api/status', async (req: Request, res: Response) => {
  try {
    const faucetBalance = await getFaucetBalance();
    const totalDistributed = Array.from(userClaims.values()).reduce(
      (sum, record) => sum + record.totalClaimed,
      BigInt(0)
    );

    let chainId = 20260401; // devnet default; actual value read from provider when available
    try {
      const network = await provider.getNetwork();
      chainId = Number(network.chainId);
    } catch (e) {
      console.warn('[Status] Could not fetch chain ID:', e);
    }

    const status: FaucetStatus = {
      active: faucetBalance >= config.minBalance,
      balance: faucetBalance.toString(),
      totalDistributed: totalDistributed.toString(),
      networkInfo: {
        chainId: chainId,
        rpcUrl: config.rpcUrl,
      },
      limits: {
        maxPerDay: config.maxPerDay.toString(),
        cooldownHours: config.cooldownHours,
      },
      uptime: Date.now() - serverStartTime,
    };

    return res.json(status);
  } catch (error) {
    const errorMsg = error instanceof Error ? error.message : String(error);
    console.error('[Status] Error:', errorMsg);
    return res.status(500).json({
      error: errorMsg,
    });
  }
});

/**
 * GET /api/cooldown/:address
 * 查询特定地址的冷却状态
 *
 * Response:
 * {
 *   "address": "0x...",
 *   "inCooldown": false,
 *   "cooldownUntil": null,
 *   "hoursRemaining": 0
 * }
 */
app.get('/api/cooldown/:address', (req: Request, res: Response) => {
  try {
    const { address } = req.params;

    if (!isValidAddress(address)) {
      return res.status(400).json({
        error: 'Invalid address format',
      });
    }

    const normalizedAddress = normalizeAddress(address);
    const cooldownCheck = isInCooldown(normalizedAddress.toLowerCase());
    const hoursRemaining = cooldownCheck.inCooldown
      ? Math.ceil((cooldownCheck.cooldownUntil - Date.now()) / 3600000)
      : 0;

    return res.json({
      address: normalizedAddress,
      inCooldown: cooldownCheck.inCooldown,
      cooldownUntil: cooldownCheck.inCooldown ? cooldownCheck.cooldownUntil : null,
      hoursRemaining: hoursRemaining,
    });
  } catch (error) {
    const errorMsg = error instanceof Error ? error.message : String(error);
    console.error('[Cooldown] Error:', errorMsg);
    return res.status(500).json({
      error: errorMsg,
    });
  }
});

/**
 * GET /api/info/:address
 * 获取用户的领取信息
 *
 * Response:
 * {
 *   "address": "0x...",
 *   "totalClaimed": "5000000000000000000",
 *   "claimCount": 5,
 *   "lastClaimTime": 1234567890000,
 *   "dailyClaimed": "1000000000000000000",
 *   "dailyRemaining": "0"
 * }
 */
app.get('/api/info/:address', (req: Request, res: Response) => {
  try {
    const { address } = req.params;

    if (!isValidAddress(address)) {
      return res.status(400).json({
        error: 'Invalid address format',
      });
    }

    const normalizedAddress = normalizeAddress(address);
    const lowerAddress = normalizedAddress.toLowerCase();
    const record = userClaims.get(lowerAddress);
    const limitCheck = checkDailyLimit(lowerAddress);

    if (!record) {
      return res.json({
        address: normalizedAddress,
        totalClaimed: '0',
        claimCount: 0,
        lastClaimTime: null,
        dailyClaimed: '0',
        dailyRemaining: config.maxPerDay.toString(),
      });
    }

    return res.json({
      address: normalizedAddress,
      totalClaimed: record.totalClaimed.toString(),
      claimCount: record.claimCount,
      lastClaimTime: record.lastClaimTime,
      dailyClaimed: limitCheck.claimed.toString(),
      dailyRemaining: limitCheck.remaining.toString(),
    });
  } catch (error) {
    const errorMsg = error instanceof Error ? error.message : String(error);
    console.error('[Info] Error:', errorMsg);
    return res.status(500).json({
      error: errorMsg,
    });
  }
});

/**
 * GET /health
 * 健康检查端点
 */
app.get('/health', (req: Request, res: Response) => {
  res.json({
    status: 'ok',
    timestamp: new Date().toISOString(),
    uptime: Date.now() - serverStartTime,
  });
});

/**
 * GET /
 * 根路由 - 显示 API 文档
 */
app.get('/', (req: Request, res: Response) => {
  res.json({
    name: 'Meritium MTC Faucet',
    version: '1.0.0',
    description: 'RESTful API for MTC token distribution on Meritium testnet',
    endpoints: {
      'POST /api/drip': 'Claim 1000 MTC tokens',
      'GET /api/status': 'Get faucet status and statistics',
      'GET /api/cooldown/:address': 'Check cooldown status for an address',
      'GET /api/info/:address': 'Get claim information for an address',
      'GET /health': 'Health check',
    },
    limits: {
      maxPerDay: `${ethers.formatEther(config.maxPerDay)} MTC`,
      cooldownHours: config.cooldownHours,
    },
    config: {
      rpcUrl: config.rpcUrl,
      mtcTokenAddress: config.mtcTokenAddress,
    },
  });
});

// ============================================================================
// Server Startup / 服务器启动
// ============================================================================

const startServer = async () => {
  try {
    console.log('[Server] Initializing Meritium MTC Faucet...');

    // 初始化 EVM 提供者
    const initialized = await initializeProvider();
    if (!initialized) {
      console.error('[Server] Failed to initialize provider, retrying...');
      setTimeout(startServer, 5000);
      return;
    }

    // 启动 Express 服务器
    app.listen(config.port, () => {
      console.log(`[Server] Faucet running on http://localhost:${config.port}`);
      console.log(`[Server] Configuration:`);
      console.log(`  - RPC URL: ${config.rpcUrl}`);
      console.log(`  - MTC Token: ${config.mtcTokenAddress}`);
      console.log(`  - Max Per Day: ${ethers.formatEther(config.maxPerDay)} MTC`);
      console.log(`  - Cooldown: ${config.cooldownHours} hours`);
      console.log('');
      console.log('[Server] API Endpoints:');
      console.log(`  - POST /api/drip`);
      console.log(`  - GET /api/status`);
      console.log(`  - GET /api/cooldown/:address`);
      console.log(`  - GET /api/info/:address`);
      console.log(`  - GET /health`);
      console.log('');
      console.log('[Server] Example usage:');
      console.log(`  curl -X POST http://localhost:${config.port}/api/drip \\`);
      console.log('    -H "Content-Type: application/json" \\');
      console.log('    -d \'{"address": "0x..."}\'');
    });
  } catch (error) {
    console.error('[Server] Startup error:', error);
    process.exit(1);
  }
};

// 处理优雅关闭
process.on('SIGINT', () => {
  console.log('[Server] Shutting down gracefully...');
  process.exit(0);
});

process.on('SIGTERM', () => {
  console.log('[Server] Terminating gracefully...');
  process.exit(0);
});

// 启动服务器
startServer();

export { app, config };

