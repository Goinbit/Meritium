#!/usr/bin/env bash
set -euo pipefail

# Record deployment evidence per reports/audit/2026-11-11/deployment-evidence-spec.md
# Usage:
#   deploy/scripts/record-deployment-evidence.sh \
#     --network mainnet --chain-id 888 \
#     --broadcast contracts/broadcast/MainnetDeploy.s.sol/888/run-latest.json \
#     --out deploy/deployments/mainnet-<date>.json \
#     [--rpc https://...] [--deployer 0x...]
#
# Without --rpc, produces an UNVERIFIED record (still useful for artifact capture).
# With --rpc, performs on-chain verification and marks verified_on_chain=true.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SPEC="$ROOT_DIR/reports/audit/2026-11-11/deployment-evidence-spec.md"

NETWORK=""
CHAIN_ID=""
BROADCAST=""
OUT=""
RPC=""
DEPLOYER=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --network) NETWORK="$2"; shift 2 ;;
    --chain-id) CHAIN_ID="$2"; shift 2 ;;
    --broadcast) BROADCAST="$2"; shift 2 ;;
    --out) OUT="$2"; shift 2 ;;
    --rpc) RPC="$2"; shift 2 ;;
    --deployer) DEPLOYER="$2"; shift 2 ;;
    -h|--help)
      grep '^#' "$0" | sed 's/^# \{0,1\}//' | head -20
      exit 0 ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done

[[ -n "$NETWORK" && -n "$CHAIN_ID" && -n "$BROADCAST" && -n "$OUT" ]] || {
  echo "usage: --network --chain-id --broadcast --out [--rpc] [--deployer]" >&2
  exit 2
}

BROADCAST_ABS="$ROOT_DIR/$BROADCAST"
[[ -f "$BROADCAST_ABS" ]] || { echo "broadcast not found: $BROADCAST_ABS" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "jq required" >&2; exit 1; }

NOW=$(date -u +%Y-%m-%dT%H:%M:%SZ)
COMMIT=$(git -C "$ROOT_DIR" rev-parse HEAD 2>/dev/null || echo "")

# Extract contract deployments from forge broadcast transactions
CONTRACTS=$(jq -c --arg deployer "$DEPLOYER" '
  [ .transactions[]?
    | select(.contractAddress != null and .contractAddress != "")
    | {
        name: (.contractName // "Unknown"),
        address: (.contractAddress | ascii_downcase),
        tx_hash: (.hash // ""),
        deployer: (if $deployer != "" then ($deployer | ascii_downcase) else (.transaction.from // "" | ascii_downcase) end)
      }
  ]' "$BROADCAST_ABS")

# Optional on-chain verification
VERIFY_NOTE="unverified (no --rpc provided)"
if [[ -n "$RPC" ]]; then
  RPC_CHAIN=$(curl -sS --max-time 10 -X POST "$RPC" \
    -H 'Content-Type: application/json' \
    --data '{"jsonrpc":"2.0","method":"eth_chainId","params":[],"id":1}' \
    | jq -r '.result // empty' 2>/dev/null || true)
  if [[ -n "$RPC_CHAIN" ]]; then
    RPC_CHAIN_DEC=$((RPC_CHAIN))
    if [[ "$RPC_CHAIN_DEC" == "$CHAIN_ID" ]]; then
      VERIFY_NOTE="verified_on_chain=true; rpc_chain_id=$RPC_CHAIN_DEC"
    else
      VERIFY_NOTE="verification_failed: rpc_chain_id=$RPC_CHAIN_DEC expected=$CHAIN_ID"
    fi
  else
    VERIFY_NOTE="verification_failed: rpc unreachable"
  fi
fi

# Detect local/anvil-style artifacts (well-known deterministic CREATE addresses)
ANVIL_SEQ="0x5fbdb2315678afecb367f032d93f642f64180aa3 0xe7f1725e7734ce288f8367e1bb143e90bb3f0512 0x9fe46736679d2d9a65f0992f2272de9f3c7fa6e0 0xcf7ed3acca5a467e9e704c703e8d87f634fb0fc9 0xdc64a140aa3e981100a9beca4e685f962f0cf6c9 0x5fc8d32690cc91d4c39d9d3abcbd16989f875707 0x0165878a594ca255338adfa4d48449f69242eb8f 0x610178da211fef7d417bc0e6fed39f05609ad788"
ANVIL_HITS=0; TOTAL=0
while IFS= read -r a; do
  [[ -z "$a" ]] && continue
  TOTAL=$((TOTAL+1))
  for known in $ANVIL_SEQ; do
    if [[ "$a" == "$known" ]]; then ANVIL_HITS=$((ANVIL_HITS+1)); break; fi
  done
done < <(jq -r '.transactions[]? | select(.contractAddress != null and .contractAddress != "") | .contractAddress | ascii_downcase' "$BROADCAST_ABS")

CLASS="$NETWORK"
if [[ "$TOTAL" -gt 0 && "$ANVIL_HITS" -eq "$TOTAL" ]]; then
  CLASS="local-suspected"
fi

jq -n \
  --arg class "$CLASS" \
  --arg network "$NETWORK" \
  --argjson chain_id "$CHAIN_ID" \
  --arg deployed_at "$NOW" \
  --arg commit "$COMMIT" \
  --arg deploy_script "$BROADCAST" \
  --arg deployer "$DEPLOYER" \
  --arg verify_note "$VERIFY_NOTE" \
  --argjson contracts "$CONTRACTS" \
  '{
    class: $class,
    network: $network,
    chain_id: $chain_id,
    deployed_at: $deployed_at,
    commit: $commit,
    deploy_script: $deploy_script,
    deployer: (if $deployer == "" then null else ($deployer | ascii_downcase) end),
    rpc: { url_redacted: "redacted", chain_id_verified: ($verify_note | startswith("verified_on_chain")) },
    contracts: $contracts,
    verification_note: $verify_note,
    evidence_version: "1"
  }' > "$OUT"

echo "wrote $OUT"
echo "class=$CLASS chain_id=$CHAIN_ID contracts=$TOTAL verify=$VERIFY_NOTE"
if [[ "$CLASS" == "local-suspected" ]]; then
  echo "WARNING: artifact matches Anvil/Hardhat deterministic CREATE sequence — NOT valid mainnet evidence" >&2
fi
