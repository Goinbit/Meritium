#!/usr/bin/env node
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const root = path.resolve(__dirname, '../..');
const manifestPath = path.join(root, 'deploy/protocol/protocol-manifest.v1.json');
const outPath = path.join(root, 'packages/sdk/src/protocol.ts');

const manifest = JSON.parse(fs.readFileSync(manifestPath, 'utf8'));

const networks = manifest.networks || {};
const netEntries = Object.entries(networks).map(([name, n]) => {
  return `  ${JSON.stringify(name)}: {\n` +
    `    chainIdDec: ${n.chain_id_dec},\n` +
    `    chainIdHex: ${JSON.stringify(n.chain_id_hex)},\n` +
    `    rpcHint: ${JSON.stringify(n.rpc_hint ?? null)},\n` +
    `    explorerHint: ${JSON.stringify(n.explorer_hint ?? null)},\n` +
    `    blockTimeSeconds: ${n.block_time_seconds},\n` +
    `    consensus: ${JSON.stringify(n.consensus)},\n` +
    `    epochLengthBlocks: ${n.epoch_length_blocks},\n` +
    `    nativeToken: { symbol: ${JSON.stringify(n.native_token.symbol)}, name: ${JSON.stringify(n.native_token.name)}, decimals: ${n.native_token.decimals} },\n` +
    `  }`;
}).join(',\n');

const supported = Object.values(networks).map(n => n.chain_id_dec).sort((a,b)=>a-b).join(', ');

const content = `/**
 * AUTO-GENERATED from deploy/protocol/protocol-manifest.v1.json
 * Do not edit by hand. Run: node deploy/scripts/sync-protocol-manifest-sdk.mjs
 */

export const PROTOCOL_MANIFEST_VERSION = ${JSON.stringify(manifest.manifest_version)} as const;
export const PROTOCOL_MANIFEST_STATUS = ${JSON.stringify(manifest.status)} as const;

export const PROTOCOL_NETWORKS = {
${netEntries}
} as const;

export type ProtocolNetworkName = keyof typeof PROTOCOL_NETWORKS;

export const SUPPORTED_CHAIN_IDS = [${supported}] as const;

/** Default chain for current active development/test network (devnet). */
export const DEFAULT_CHAIN_ID = ${networks.devnet?.chain_id_dec ?? '20260401'};

export const SYSTEM_CONTRACTS = {
  agentReward: ${JSON.stringify(manifest.system_contracts.agent_reward.address)},
  agentAudit: ${JSON.stringify(manifest.system_contracts.agent_audit.address)},
  agentVerification: ${JSON.stringify(manifest.system_contracts.agent_verification.address)},
  agentRegistration: ${JSON.stringify(manifest.system_contracts.agent_registration.address)},
} as const;

export const PRECOMPILES = {
  agentIdentity: ${JSON.stringify(manifest.precompiles.agent_identity.address)},
} as const;

export const KNOWN_ADDRESSES = {
  protocolFund: ${JSON.stringify(manifest.known_addresses.protocol_fund)},
  founderMasterWallet: ${JSON.stringify(manifest.known_addresses.founder_master_wallet)},
} as const;

export const ECONOMICS = {
  blockRewardMtc: ${JSON.stringify(manifest.economics.block_reward_mtc)},
  protocolFeeBps: ${manifest.economics.protocol_fee_bps},
} as const;

export const EVENTS = {
  taskRewardSignal: {
    signature: ${JSON.stringify(manifest.events.task_reward_signal.signature)},
    contract: ${JSON.stringify(manifest.events.task_reward_signal.contract)},
  },
} as const;

export function getNetworkByChainId(chainId: number) {
  return Object.entries(PROTOCOL_NETWORKS).find(([, n]) => n.chainIdDec === chainId)?.[0] as ProtocolNetworkName | undefined;
}
`;

fs.mkdirSync(path.dirname(outPath), { recursive: true });
fs.writeFileSync(outPath, content);
console.log(`wrote ${path.relative(root, outPath)}`);
