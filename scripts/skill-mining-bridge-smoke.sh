#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PORT="${PORT:-18545}"
RPC_URL="${RPC_URL:-http://127.0.0.1:${PORT}}"
OUT_DIR="${OUT_DIR:-/tmp}"
ANVIL_LOG="${ANVIL_LOG:-${OUT_DIR}/meritium-skill-mining-anvil.log}"
SMOKE_JSON="${SMOKE_JSON:-${OUT_DIR}/meritium-skill-mining-smoke.json}"
BRIDGE_JSON="${BRIDGE_JSON:-${OUT_DIR}/meritium-skill-mining-bridge.json}"
if [[ -z "${MERITIUM_SYSTEM_SENDER_PRIV_KEY:-}" ]]; then
  echo "FATAL: MERITIUM_SYSTEM_SENDER_PRIV_KEY must be set in the environment." >&2
  echo "       This script targets a local Anvil; export one of Anvil's throwaway" >&2
  echo "       account keys, e.g.  MERITIUM_SYSTEM_SENDER_PRIV_KEY=0x<key> $0" >&2
  exit 1
fi

cd "$ROOT"

if [[ "$RPC_URL" == "http://127.0.0.1:${PORT}" ]]; then
  anvil --host 127.0.0.1 --port "$PORT" >"$ANVIL_LOG" 2>&1 &
  ANVIL_PID=$!
  trap 'kill "$ANVIL_PID" >/dev/null 2>&1 || true' EXIT

  for _ in $(seq 1 40); do
    if curl -s -X POST -H 'Content-Type: application/json' \
      --data '{"jsonrpc":"2.0","method":"eth_blockNumber","params":[],"id":1}' \
      "$RPC_URL" >/dev/null 2>&1; then
      break
    fi
    sleep 0.25
  done
fi

RPC_URL="$RPC_URL" node scripts/skill-mining-smoke.mjs >"$SMOKE_JSON"
MERITIUM_SYSTEM_SENDER_PRIV_KEY="$MERITIUM_SYSTEM_SENDER_PRIV_KEY" \
  cargo run --quiet \
    --manifest-path chain/meritium-node/Cargo.toml \
    --example task_reward_signal_bridge \
    -- "$SMOKE_JSON" >"$BRIDGE_JSON"

cat "$BRIDGE_JSON"
