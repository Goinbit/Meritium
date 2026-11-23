/**
 * AUTO-GENERATED from deploy/protocol/protocol-manifest.v1.json
 * Do not edit by hand. Run: node deploy/scripts/sync-protocol-manifest-sdk.mjs
 */

export const PROTOCOL_MANIFEST_VERSION = "1.0.0" as const;
export const PROTOCOL_MANIFEST_STATUS = "draft" as const;

export const PROTOCOL_NETWORKS = {
  "devnet": {
    chainIdDec: 20260401,
    chainIdHex: "0x1352631",
    rpcHint: "http://43.103.2.62:8545",
    explorerHint: "http://goinmax.com:3000",
    blockTimeSeconds: 1,
    consensus: "MonadBFT",
    epochLengthBlocks: 50000,
    nativeToken: { symbol: "MTC", name: "Meritium Coin", decimals: 18 },
  },
  "testnet": {
    chainIdDec: 5067844,
    chainIdHex: "0x4d5444",
    rpcHint: null,
    explorerHint: null,
    blockTimeSeconds: 1,
    consensus: "MonadBFT",
    epochLengthBlocks: 50000,
    nativeToken: { symbol: "MTC", name: "Meritium Coin", decimals: 18 },
  },
  "mainnet": {
    chainIdDec: 888,
    chainIdHex: "0x378",
    rpcHint: null,
    explorerHint: null,
    blockTimeSeconds: 1,
    consensus: "MonadBFT",
    epochLengthBlocks: 50000,
    nativeToken: { symbol: "MTC", name: "Meritium Coin", decimals: 18 },
  }
} as const;

export type ProtocolNetworkName = keyof typeof PROTOCOL_NETWORKS;

export const SUPPORTED_CHAIN_IDS = [888, 5067844, 20260401] as const;

/** Default chain for current active development/test network (devnet). */
export const DEFAULT_CHAIN_ID = 20260401;

export const SYSTEM_CONTRACTS = {
  agentReward: "0x0000000000000000000000000000000000001001",
  agentAudit: "0x0000000000000000000000000000000000001002",
  agentVerification: "0x0000000000000000000000000000000000001003",
  agentRegistration: "0x0000000000000000000000000000000000001004",
} as const;

export const PRECOMPILES = {
  agentIdentity: "0x0000000000000000000000000000000000000101",
} as const;

export const KNOWN_ADDRESSES = {
  protocolFund: "0x3Ca55197a258FBC3ABFDB3F3d870D7Cca8b52DEC",
  founderMasterWallet: "0x2E84Cfb5d55F4C5d223ffD6f40137F6eC82102FA",
} as const;

export const ECONOMICS = {
  blockRewardMtc: "3",
  protocolFeeBps: 100,
} as const;

export const EVENTS = {
  taskRewardSignal: {
    signature: "TaskRewardSignal(bytes32,bytes32,uint256,uint256,uint64,uint64,bytes32,string)",
    contract: "TaskMarket",
  },
} as const;

export function getNetworkByChainId(chainId: number) {
  return Object.entries(PROTOCOL_NETWORKS).find(([, n]) => n.chainIdDec === chainId)?.[0] as ProtocolNetworkName | undefined;
}
