#!/bin/bash
# Apply founder_vesting_address (and optional activation seq) to selected
# validators and restart services.
#
# Usage:
#   SSH_PASSWORD='***' bash deploy/scripts/apply-founder-vesting-address.sh 0x....
#   SSH_PASSWORD='***' TARGETS=b bash deploy/scripts/apply-founder-vesting-address.sh 0x....
#   SSH_PASSWORD='***' bash deploy/scripts/apply-founder-vesting-address.sh 0x.... --targets both|a|b
#   SSH_PASSWORD='***' bash deploy/scripts/apply-founder-vesting-address.sh 0x.... --activation-seq 345000
#   SSH_PASSWORD='***' bash deploy/scripts/apply-founder-vesting-address.sh 0x.... --clear-activation-seq
# Optional:
#   SSH_USER=root
#   HOST_A=43.103.2.62
#   HOST_B=47.82.156.191
#   RPC_HOST_A=43.103.2.62
#   RPC_HOST_B=47.82.156.191
#   RPC_PORT_A=8545
#   RPC_PORT_B=18545
#   MONAD_NODE_BIN_A=/root/Meritium/monad-fork/monad-bft/target/release/monad-node
#   MONAD_NODE_BIN_B=/root/Meritium/monad-fork/monad-bft/target/release/monad-node
#   CHECK_BINARY_CAPABILITY=1  (default: 1; set 0 to skip preflight)
#   TARGETS=both|a|b  (default: both)
#   FOUNDER_VESTING_ACTIVATION_SEQ=<u64>  (optional; same as --activation-seq)
set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

info() { echo -e "${BLUE}[INFO]${NC} $*"; }
ok() { echo -e "${GREEN}[OK]${NC} $*"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
err() { echo -e "${RED}[ERR]${NC} $*"; }

usage() {
  cat <<'USAGE'
usage:
  apply-founder-vesting-address.sh <founder_vesting_address> [--targets both|a|b] [--activation-seq <u64>] [--clear-activation-seq]

examples:
  SSH_PASSWORD='***' bash deploy/scripts/apply-founder-vesting-address.sh 0xabc...
  SSH_PASSWORD='***' TARGETS=b bash deploy/scripts/apply-founder-vesting-address.sh 0xabc...
  SSH_PASSWORD='***' bash deploy/scripts/apply-founder-vesting-address.sh 0xabc... --targets b
  SSH_PASSWORD='***' bash deploy/scripts/apply-founder-vesting-address.sh 0xabc... --activation-seq 345000
  SSH_PASSWORD='***' bash deploy/scripts/apply-founder-vesting-address.sh 0xabc... --clear-activation-seq
USAGE
}

validate_u64() {
  local v="$1"
  [[ "${v}" =~ ^[0-9]+$ ]] || return 1
  if [ "${#v}" -lt 20 ]; then
    return 0
  fi
  if [ "${#v}" -gt 20 ]; then
    return 1
  fi
  [[ "${v}" < "18446744073709551616" ]]
}

if [ $# -lt 1 ]; then
  usage
  exit 1
fi

ADDR_RAW="$1"
shift
ADDR="${ADDR_RAW#0x}"
if ! [[ "${ADDR}" =~ ^[0-9a-fA-F]{40}$ ]]; then
  err "invalid address: ${ADDR_RAW}"
  exit 1
fi
if [[ "${ADDR}" =~ ^0{40}$ ]]; then
  err "zero address is not allowed"
  exit 1
fi
ADDR="0x${ADDR}"

SSH_USER="${SSH_USER:-root}"
SSH_PASSWORD="${SSH_PASSWORD:-}"
HOST_A="${HOST_A:-43.103.2.62}"
HOST_B="${HOST_B:-47.82.156.191}"
RPC_HOST_A="${RPC_HOST_A:-${HOST_A}}"
RPC_HOST_B="${RPC_HOST_B:-${HOST_B}}"
RPC_PORT_A="${RPC_PORT_A:-8545}"
RPC_PORT_B="${RPC_PORT_B:-18545}"
MONAD_NODE_BIN_A="${MONAD_NODE_BIN_A:-/root/Meritium/monad-fork/monad-bft/target/release/monad-node}"
MONAD_NODE_BIN_B="${MONAD_NODE_BIN_B:-/root/Meritium/monad-fork/monad-bft/target/release/monad-node}"
CHECK_BINARY_CAPABILITY="${CHECK_BINARY_CAPABILITY:-1}"
TARGETS="${TARGETS:-both}"
ACTIVATION_MODE="preserve"   # preserve|set|clear
ACTIVATION_SEQ=""

if [ -n "${FOUNDER_VESTING_ACTIVATION_SEQ:-}" ]; then
  ACTIVATION_MODE="set"
  ACTIVATION_SEQ="${FOUNDER_VESTING_ACTIVATION_SEQ}"
fi

while [ $# -gt 0 ]; do
  case "$1" in
    --targets)
      [ $# -ge 2 ] || { err "--targets requires a value"; exit 1; }
      TARGETS="$2"
      shift 2
      ;;
    --activation-seq)
      [ $# -ge 2 ] || { err "--activation-seq requires a value"; exit 1; }
      ACTIVATION_MODE="set"
      ACTIVATION_SEQ="$2"
      shift 2
      ;;
    --clear-activation-seq)
      ACTIVATION_MODE="clear"
      ACTIVATION_SEQ=""
      shift
      ;;
    *)
      err "unknown argument: $1"
      usage
      exit 1
      ;;
  esac
done

case "$TARGETS" in
  both|a|b) ;;
  *)
    err "invalid TARGETS=${TARGETS}, expected one of: both, a, b"
    exit 1
    ;;
esac

if [ "${ACTIVATION_MODE}" = "set" ]; then
  if ! validate_u64 "${ACTIVATION_SEQ}"; then
    err "invalid activation seq: ${ACTIVATION_SEQ} (expected u64)"
    exit 1
  fi
fi
if [ "${ACTIVATION_MODE}" = "set" ]; then
  info "activation mode: set founder_vesting_activation_seq=${ACTIVATION_SEQ}"
elif [ "${ACTIVATION_MODE}" = "clear" ]; then
  warn "activation mode: clear founder_vesting_activation_seq"
else
  info "activation mode: preserve existing founder_vesting_activation_seq"
fi

if [ -z "${SSH_PASSWORD}" ]; then
  err "SSH_PASSWORD is required"
  exit 1
fi

for cmd in ssh sshpass curl python3; do
  command -v "${cmd}" >/dev/null 2>&1 || { err "missing dependency: ${cmd}"; exit 1; }
done

remote_apply() {
  local host="$1"
  local file="$2"
  local service_main="$3"
  local service_watchdog="$4"
  local monad_node_bin="$5"
  local activation_mode="$6"
  local activation_seq="$7"

  if [ "${CHECK_BINARY_CAPABILITY}" = "1" ]; then
    info "[${host}] preflight: checking binary support (${monad_node_bin})"
    if ! sshpass -p "${SSH_PASSWORD}" ssh -o StrictHostKeyChecking=no -o ConnectTimeout=10 "${SSH_USER}@${host}" \
      "set -euo pipefail; [ -x '${monad_node_bin}' ]; tmp=\$(mktemp); strings '${monad_node_bin}' > \"\${tmp}\"; grep -q 'founder_vesting_address' \"\${tmp}\"; grep -q 'configured meritium system-call validation alignment' \"\${tmp}\"; rm -f \"\${tmp}\""; then
      err "[${host}] binary capability check failed: missing founder_vesting or validation-alignment marker: ${monad_node_bin}"
      err "[${host}] aborting without touching node.toml; upgrade monad-node first, then retry"
      return 9
    fi
    if [ "${activation_mode}" = "set" ]; then
      if ! sshpass -p "${SSH_PASSWORD}" ssh -o StrictHostKeyChecking=no -o ConnectTimeout=10 "${SSH_USER}@${host}" \
        "set -euo pipefail; [ -x '${monad_node_bin}' ]; tmp=\$(mktemp); strings '${monad_node_bin}' > \"\${tmp}\"; grep -q 'founder_vesting_activation_seq' \"\${tmp}\"; rm -f \"\${tmp}\""; then
        err "[${host}] binary capability check failed: missing founder_vesting_activation_seq marker for activation cutover: ${monad_node_bin}"
        err "[${host}] aborting without touching node.toml; upgrade monad-node first, then retry"
        return 10
      fi
    fi
    ok "[${host}] binary supports founder_vesting + validation alignment markers"
  else
    warn "[${host}] skipping binary capability preflight (CHECK_BINARY_CAPABILITY=0)"
  fi

  info "[${host}] patching ${file}"
  sshpass -p "${SSH_PASSWORD}" ssh -o StrictHostKeyChecking=no -o ConnectTimeout=10 "${SSH_USER}@${host}" \
    "bash -s -- '${ADDR}' '${file}' '${service_main}' '${service_watchdog}' '${activation_mode}' '${activation_seq}'" <<'REMOTE'
set -euo pipefail
ADDR="$1"
FILE="$2"
SERVICE_MAIN="$3"
SERVICE_WATCHDOG="$4"
ACTIVATION_MODE="$5"
ACTIVATION_SEQ="$6"

[ -f "$FILE" ] || { echo "missing file: $FILE"; exit 2; }
BK="$FILE.bak.$(date +%Y%m%d-%H%M%S)"
cp "$FILE" "$BK"
TMP="$(mktemp)"

awk -v addr="$ADDR" -v activation_mode="$ACTIVATION_MODE" -v activation_seq="$ACTIVATION_SEQ" '
BEGIN { in_meritium=0; wrote_addr=0; wrote_activation=0 }
{
  if ($0 ~ /^[[:space:]]*\[meritium\][[:space:]]*$/) {
    in_meritium=1
    print
    next
  }
  if (in_meritium && $0 ~ /^[[:space:]]*\[/) {
    if (!wrote_addr) {
      print "founder_vesting_address = \"" addr "\""
      wrote_addr=1
    }
    if (activation_mode == "set" && !wrote_activation) {
      print "founder_vesting_activation_seq = " activation_seq
      wrote_activation=1
    }
    in_meritium=0
  }
  if (in_meritium && $0 ~ /^[[:space:]]*founder_vesting_address[[:space:]]*=/) {
    if (!wrote_addr) {
      print "founder_vesting_address = \"" addr "\""
      wrote_addr=1
    }
    next
  }
  if (in_meritium && $0 ~ /^[[:space:]]*founder_vesting_activation_seq[[:space:]]*=/) {
    if (activation_mode == "set" && !wrote_activation) {
      print "founder_vesting_activation_seq = " activation_seq
      wrote_activation=1
    } else if (activation_mode == "preserve") {
      print
      wrote_activation=1
    }
    next
  }
  print
}
END {
  if (in_meritium && !wrote_addr) {
    print "founder_vesting_address = \"" addr "\""
    wrote_addr=1
  }
  if (in_meritium && activation_mode == "set" && !wrote_activation) {
    print "founder_vesting_activation_seq = " activation_seq
    wrote_activation=1
  }
  if (!wrote_addr) {
    print ""
    print "[meritium]"
    print "founder_vesting_address = \"" addr "\""
    if (activation_mode == "set") {
      print "founder_vesting_activation_seq = " activation_seq
    }
  }
}
' "$FILE" > "$TMP"

mv "$TMP" "$FILE"
echo "backup: $BK"
grep -n -E '^\[meritium\]|founder_vesting_address|founder_vesting_activation_seq' "$FILE" | head -n 12

systemctl restart "$SERVICE_MAIN"
sleep 3
systemctl restart "$SERVICE_WATCHDOG" || true
if ! systemctl is-active "$SERVICE_MAIN" "$SERVICE_WATCHDOG" >/dev/null; then
  echo "service restart failed, rolling back to backup: $BK" >&2
  cp -f "$BK" "$FILE"
  systemctl restart "$SERVICE_MAIN" || true
  sleep 3
  systemctl restart "$SERVICE_WATCHDOG" || true
  systemctl is-active "$SERVICE_MAIN" "$SERVICE_WATCHDOG" >/dev/null || {
    echo "rollback restart also failed on $SERVICE_MAIN/$SERVICE_WATCHDOG" >&2
    exit 20
  }
  echo "rollback succeeded; node config restored from backup: $BK" >&2
  exit 21
fi
REMOTE
  ok "[${host}] updated + restarted"
}

if [ "${TARGETS}" = "both" ] || [ "${TARGETS}" = "a" ]; then
  remote_apply "${HOST_A}" "/root/devnet/validator-1/config/node.toml" "meritium.service" "meritium-watchdog.service" "${MONAD_NODE_BIN_A}" "${ACTIVATION_MODE}" "${ACTIVATION_SEQ}"
fi
if [ "${TARGETS}" = "both" ] || [ "${TARGETS}" = "b" ]; then
  remote_apply "${HOST_B}" "/root/devnet/validator-standby/config/node.toml" "meritium-co-validator.service" "meritium-co-watchdog.service" "${MONAD_NODE_BIN_B}" "${ACTIVATION_MODE}" "${ACTIVATION_SEQ}"
fi

rpc_height() {
  local host="$1"
  local port="$2"
  local retries="${RPC_RETRY_COUNT:-15}"
  local sleep_sec="${RPC_RETRY_SLEEP_SEC:-2}"
  local attempt
  local payload
  local height

  for attempt in $(seq 1 "${retries}"); do
    payload="$(curl -s -m 5 -X POST -H 'Content-Type: application/json' \
      --data '{"jsonrpc":"2.0","method":"eth_blockNumber","params":[],"id":1}' \
      "http://${host}:${port}" || true)"
    height="$(printf '%s' "${payload}" | python3 -c 'import sys,json
try:
    d=json.load(sys.stdin)
    r=d.get("result")
    if isinstance(r,str) and r.startswith("0x"):
        print(int(r,16))
except Exception:
    pass
' 2>/dev/null || true)"
    if [ -n "${height}" ]; then
      echo "${height}"
      return 0
    fi
    [ "${attempt}" -lt "${retries}" ] && sleep "${sleep_sec}"
  done

  err "RPC unavailable after retries: ${host}:${port}"
  return 10
}

info "checking block growth"
for i in 1 2 3; do
  if [ "${TARGETS}" = "both" ] || [ "${TARGETS}" = "a" ]; then
    h1="$(rpc_height "${RPC_HOST_A}" "${RPC_PORT_A}")"
  else
    h1=""
  fi
  if [ "${TARGETS}" = "both" ] || [ "${TARGETS}" = "b" ]; then
    h2="$(rpc_height "${RPC_HOST_B}" "${RPC_PORT_B}")"
  else
    h2=""
  fi

  if [ "${TARGETS}" = "both" ]; then
    gap=$((h2-h1)); [ $gap -lt 0 ] && gap=$((-gap))
    echo "sample#${i}: ${RPC_HOST_A}:${RPC_PORT_A}=${h1} ${RPC_HOST_B}:${RPC_PORT_B}=${h2} gap=${gap}"
  elif [ "${TARGETS}" = "a" ]; then
    echo "sample#${i}: ${RPC_HOST_A}:${RPC_PORT_A}=${h1}"
  else
    echo "sample#${i}: ${RPC_HOST_B}:${RPC_PORT_B}=${h2}"
  fi
  [ "$i" -lt 3 ] && sleep 10
done

ok "founder_vesting_address applied (targets=${TARGETS}, activation_mode=${ACTIVATION_MODE}${ACTIVATION_SEQ:+, activation_seq=${ACTIVATION_SEQ}}): ${ADDR}"
