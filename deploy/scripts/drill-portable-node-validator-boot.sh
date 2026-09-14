#!/usr/bin/env bash
set -euo pipefail

RESTORE_DIR="${1:-${RESTORE_DIR:-}}"
MONAD_NODE_BIN="${MONAD_NODE_BIN:-monad-node}"
MONAD_EXEC_BIN="${MONAD_EXEC_BIN:-monad}"
MONAD_RPC_BIN="${MONAD_RPC_BIN:-monad-rpc}"
SYSTEM_SENDER_ENV="${SYSTEM_SENDER_ENV:-/etc/meritium/system-sender.env}"
BOOT_DRILL_DIR="${BOOT_DRILL_DIR:-}"
RPC_ADDR="${RPC_ADDR:-127.0.0.1}"
RPC_PORT="${RPC_PORT:-18547}"
SAMPLE_SECONDS="${SAMPLE_SECONDS:-20}"
NOFILE_LIMIT="${NOFILE_LIMIT:-65535}"
USE_SUDO="${USE_SUDO:-1}"
SET_SYSCTL="${SET_SYSCTL:-0}"
SET_HUGEPAGES="${SET_HUGEPAGES:-0}"
NET_BUFFER_MAX="${NET_BUFFER_MAX:-62500000}"
HUGEPAGES="${HUGEPAGES:-512}"

usage() {
  cat <<'USAGE'
Usage:
  RESTORE_DIR=/path/to/restored-node \
  MONAD_NODE_BIN=/path/to/monad-node \
  MONAD_EXEC_BIN=/path/to/monad \
  MONAD_RPC_BIN=/path/to/monad-rpc \
    deploy/scripts/drill-portable-node-validator-boot.sh

Purpose:
  Short-lived validator boot drill from a portable recovery restore directory.
  It starts monad-node + monad + monad-rpc, samples local RPC block growth,
  writes a proof file, then cleans up drill processes.

Safety:
  - Does not install systemd units.
  - Removes stale bootstrap peers from temporary drill configs.
  - Preserves peer_discovery.self_address/self_auth_port because name-record
    signatures are bound to those values.
  - Never prints SYSTEM_SENDER_ENV contents.

Environment:
  SYSTEM_SENDER_ENV  Default: /etc/meritium/system-sender.env
  BOOT_DRILL_DIR     Scratch output dir. Defaults to mktemp.
  RPC_ADDR           Default: 127.0.0.1
  RPC_PORT           Default: 18547
  SAMPLE_SECONDS     Default: 20
  USE_SUDO           Default: 1. Set 0 when already root.
  SET_SYSCTL         Default: 0. Set 1 to temporarily set rmem/wmem max.
  SET_HUGEPAGES      Default: 0. Set 1 to temporarily set vm.nr_hugepages.
  NET_BUFFER_MAX     Default: 62500000
  HUGEPAGES          Default: 512
USAGE
}

fail() {
  printf '[FAIL] %s\n' "$1" >&2
  exit 1
}

resolve_bin() {
  local value="$1"
  if [[ "$value" == */* ]]; then
    [[ -x "$value" ]] || fail "binary is not executable: $value"
    printf '%s\n' "$value"
  else
    command -v "$value" || fail "binary not found in PATH: $value"
  fi
}

run_priv() {
  if [[ "$USE_SUDO" == "1" ]]; then
    sudo -n "$@"
  else
    "$@"
  fi
}

quote_args() {
  printf '%q ' "$@"
}

start_with_system_sender() {
  local name="$1"
  local logfile="$2"
  shift 2
  local env_q cmd_q
  env_q=$(printf '%q' "$SYSTEM_SENDER_ENV")
  cmd_q=$(quote_args "$@")
  if [[ "$USE_SUDO" == "1" ]]; then
    sudo -n bash -lc "ulimit -n $NOFILE_LIMIT; set -a; source $env_q; set +a; exec $cmd_q" >"$logfile" 2>&1 &
  else
    bash -lc "ulimit -n $NOFILE_LIMIT; set -a; source $env_q; set +a; exec $cmd_q" >"$logfile" 2>&1 &
  fi
  echo $! >"$BOOT_DRILL_DIR/$name.pid"
}

start_plain() {
  local name="$1"
  local logfile="$2"
  shift 2
  local cmd_q
  cmd_q=$(quote_args "$@")
  if [[ "$USE_SUDO" == "1" ]]; then
    sudo -n bash -lc "ulimit -n $NOFILE_LIMIT; exec $cmd_q" >"$logfile" 2>&1 &
  else
    bash -lc "ulimit -n $NOFILE_LIMIT; exec $cmd_q" >"$logfile" 2>&1 &
  fi
  echo $! >"$BOOT_DRILL_DIR/$name.pid"
}

list_drill_pids() {
  ps -eo pid=,cmd= | awk -v bin_dir="$(dirname "$MONAD_NODE_BIN")/" -v restore="$RESTORE_DIR/" '
    index($0, bin_dir) && index($0, restore) && $0 !~ /awk -v/ { print $1 }
  '
}

require_file() {
  [[ -f "$1" ]] || fail "required file missing: $1"
}

require_dir() {
  [[ -d "$1" ]] || fail "required directory missing: $1"
}

if [[ -z "$RESTORE_DIR" || "${RESTORE_DIR:-}" == "-h" || "${RESTORE_DIR:-}" == "--help" ]]; then
  usage
  exit 2
fi

RESTORE_DIR="${RESTORE_DIR%/}"
MONAD_NODE_BIN=$(resolve_bin "$MONAD_NODE_BIN")
MONAD_EXEC_BIN=$(resolve_bin "$MONAD_EXEC_BIN")
MONAD_RPC_BIN=$(resolve_bin "$MONAD_RPC_BIN")

require_file "$SYSTEM_SENDER_ENV"
require_file "$RESTORE_DIR/config/node.toml"
require_file "$RESTORE_DIR/config/node.rpc.toml"
require_file "$RESTORE_DIR/config/forkpoint.genesis.toml"
require_file "$RESTORE_DIR/config/validators.toml"
require_file "$RESTORE_DIR/config/id-bls"
require_file "$RESTORE_DIR/config/id-secp"
require_file "$RESTORE_DIR/triedb/test.db"
require_dir "$RESTORE_DIR/data/ledger"

if [[ -z "$BOOT_DRILL_DIR" ]]; then
  BOOT_DRILL_DIR=$(mktemp -d "${TMPDIR:-/tmp}/meritium-validator-boot.XXXXXX")
else
  mkdir -p "$BOOT_DRILL_DIR"
fi

NODE_CFG="$RESTORE_DIR/config/node.drill.toml"
RPC_CFG="$RESTORE_DIR/config/node.rpc.drill.toml"
cp "$RESTORE_DIR/config/node.toml" "$NODE_CFG"
cp "$RESTORE_DIR/config/node.rpc.toml" "$RPC_CFG"
for cfg in "$NODE_CFG" "$RPC_CFG"; do
  perl -0pi -e 's/\[bootstrap\]\n\[\[bootstrap\.peers\]\].*?\n\n/[bootstrap]\npeers = []\n\n/s' "$cfg"
done

OLD_RMEM=$(sysctl -n net.core.rmem_max 2>/dev/null || true)
OLD_WMEM=$(sysctl -n net.core.wmem_max 2>/dev/null || true)
OLD_HUGEPAGES=$(sysctl -n vm.nr_hugepages 2>/dev/null || true)

cleanup() {
  local pids
  pids=$(list_drill_pids | tr '\n' ' ' || true)
  if [[ -n "$pids" ]]; then
    run_priv kill $pids 2>/dev/null || true
    sleep 3
    run_priv kill -9 $pids 2>/dev/null || true
  fi
  if [[ "$SET_HUGEPAGES" == "1" && -n "$OLD_HUGEPAGES" ]]; then
    run_priv sysctl -w vm.nr_hugepages="$OLD_HUGEPAGES" >/dev/null 2>&1 || true
  fi
  if [[ "$SET_SYSCTL" == "1" ]]; then
    [[ -n "$OLD_RMEM" ]] && run_priv sysctl -w net.core.rmem_max="$OLD_RMEM" >/dev/null 2>&1 || true
    [[ -n "$OLD_WMEM" ]] && run_priv sysctl -w net.core.wmem_max="$OLD_WMEM" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT

if [[ "$SET_SYSCTL" == "1" ]]; then
  run_priv sysctl -w net.core.rmem_max="$NET_BUFFER_MAX" net.core.wmem_max="$NET_BUFFER_MAX" >/dev/null
fi
if [[ "$SET_HUGEPAGES" == "1" ]]; then
  run_priv sysctl -w vm.nr_hugepages="$HUGEPAGES" >/dev/null || true
fi

rm -f /tmp/meritium-drill-mempool.ipc /tmp/meritium-drill-control.ipc /tmp/meritium-drill-statesync.sock
mkdir -p "$RESTORE_DIR/data/wal-drill"

start_with_system_sender monad-node "$BOOT_DRILL_DIR/monad-node.log" \
  "$MONAD_NODE_BIN" \
  --bls-identity "$RESTORE_DIR/config/id-bls" \
  --secp-identity "$RESTORE_DIR/config/id-secp" \
  --node-config "$NODE_CFG" \
  --forkpoint-config "$RESTORE_DIR/config/forkpoint.genesis.toml" \
  --validators-path "$RESTORE_DIR/config/validators.toml" \
  --wal-path "$RESTORE_DIR/data/wal-drill" \
  --ledger-path "$RESTORE_DIR/data/ledger" \
  --mempool-ipc-path /tmp/meritium-drill-mempool.ipc \
  --triedb-path "$RESTORE_DIR/triedb/" \
  --control-panel-ipc-path /tmp/meritium-drill-control.ipc \
  --statesync-ipc-path /tmp/meritium-drill-statesync.sock \
  --persisted-peers-path "$BOOT_DRILL_DIR/peers.json"

for _ in $(seq 1 45); do
  [[ -S /tmp/meritium-drill-statesync.sock ]] && break
  if ! kill -0 "$(cat "$BOOT_DRILL_DIR/monad-node.pid")" 2>/dev/null; then
    tail -n 200 "$BOOT_DRILL_DIR/monad-node.log" >&2 || true
    fail "monad-node exited before statesync socket"
  fi
  sleep 1
done
[[ -S /tmp/meritium-drill-statesync.sock ]] || { tail -n 200 "$BOOT_DRILL_DIR/monad-node.log" >&2 || true; fail "statesync socket missing"; }

start_plain monad-exec "$BOOT_DRILL_DIR/monad-exec.log" \
  "$MONAD_EXEC_BIN" \
  --chain monad_devnet \
  --db "$RESTORE_DIR/triedb/test.db" \
  --block-db "$RESTORE_DIR/data/ledger" \
  --statesync /tmp/meritium-drill-statesync.sock \
  --log-level ERROR

start_plain monad-rpc "$BOOT_DRILL_DIR/monad-rpc.log" \
  "$MONAD_RPC_BIN" \
  --ipc-path /tmp/meritium-drill-mempool.ipc \
  --triedb-path "$RESTORE_DIR/triedb/" \
  --node-config "$RPC_CFG" \
  --rpc-addr "$RPC_ADDR" \
  --rpc-port "$RPC_PORT"

sleep 12
actual_pids=$(list_drill_pids | tr '\n' ' ' || true)
[[ -n "$actual_pids" ]] || fail "no drill processes found after startup"

rpc_call() {
  local method="$1"
  curl -s -X POST -H 'Content-Type: application/json' \
    --data "{\"jsonrpc\":\"2.0\",\"method\":\"$method\",\"params\":[],\"id\":1}" \
    "http://$RPC_ADDR:$RPC_PORT"
}

chain_json=$(rpc_call eth_chainId)
h1_json=$(rpc_call eth_blockNumber)
sleep "$SAMPLE_SECONDS"
h2_json=$(rpc_call eth_blockNumber)
h1_hex=$(sed -n 's/.*"result":"0x\([0-9a-fA-F]*\)".*/\1/p' <<<"$h1_json")
h2_hex=$(sed -n 's/.*"result":"0x\([0-9a-fA-F]*\)".*/\1/p' <<<"$h2_json")
[[ -n "$h1_hex" && -n "$h2_hex" ]] || fail "failed to parse RPC block heights"
h1_dec=$((16#$h1_hex))
h2_dec=$((16#$h2_hex))
delta=$((h2_dec - h1_dec))
[[ "$delta" -gt 0 ]] || fail "block height did not increase: $h1_dec -> $h2_dec"

cat >"$BOOT_DRILL_DIR/VALIDATOR_BOOT_DRILL_PROOF.txt" <<PROOF
Meritium Portable Validator Boot Drill
======================================
Created: $(date -u +%Y-%m-%dT%H:%M:%SZ)
Restore dir: $RESTORE_DIR
RPC: http://$RPC_ADDR:$RPC_PORT
Chain: $chain_json
Height 1: $h1_json
Height 2: $h2_json
Delta: $delta
Drill PIDs: $actual_pids
Note: SYSTEM_SENDER_ENV contents are intentionally not printed.
PROOF

printf '[PASS] validator boot drill block growth: %d -> %d (delta=%d over %ss)\n' "$h1_dec" "$h2_dec" "$delta" "$SAMPLE_SECONDS"
printf 'Boot drill directory: %s\n' "$BOOT_DRILL_DIR"
