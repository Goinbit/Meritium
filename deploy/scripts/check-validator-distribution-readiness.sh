#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT_DIR"

pass_count=0
fail_count=0
warn_count=0

pass() {
  pass_count=$((pass_count + 1))
  printf '[PASS] %s\n' "$1"
}

fail() {
  fail_count=$((fail_count + 1))
  printf '[FAIL] %s\n' "$1"
}

warn() {
  warn_count=$((warn_count + 1))
  printf '[WARN] %s\n' "$1"
}

TARGET_HOSTS="${TARGET_HOSTS:-43.103.2.62,47.82.156.191}"
SSH_USER="${SSH_USER:-root}"
MIN_UNIQUE_VALIDATORS="${MIN_UNIQUE_VALIDATORS:-3}"

if ! command -v ssh >/dev/null 2>&1; then
  fail "ssh command is required"
  printf '\nSummary: PASS=%d FAIL=%d WARN=%d\n' "$pass_count" "$fail_count" "$warn_count"
  exit 1
fi

if [[ -n "${SSH_PASSWORD:-}" ]] && ! command -v sshpass >/dev/null 2>&1; then
  fail "SSH_PASSWORD is set but sshpass is missing"
  printf '\nSummary: PASS=%d FAIL=%d WARN=%d\n' "$pass_count" "$fail_count" "$warn_count"
  exit 1
fi

ssh_cmd() {
  local host="$1"
  shift
  if [[ -n "${SSH_PASSWORD:-}" ]]; then
    SSHPASS="${SSH_PASSWORD}" sshpass -e ssh \
      -o PreferredAuthentications=password \
      -o PubkeyAuthentication=no \
      -o StrictHostKeyChecking=no \
      "${SSH_USER}@${host}" "$@"
  else
    ssh "${SSH_USER}@${host}" "$@"
  fi
}

rows_file="$(mktemp /tmp/meritium-validator-topology.XXXXXX)"
trap 'rm -f "$rows_file"' EXIT

collect_host_validator() {
  local host="$1"
  local output

if ! output="$(ssh_cmd "$host" "bash -s" <<'REMOTE'
set -euo pipefail

node_cfg_path="$(ps -eo args | sed -n 's/.*monad-node .*--node-config \([^ ]*\).*/\1/p' | head -n1)"
cfg=""
if [[ -n "$node_cfg_path" ]]; then
  cfg_dir="$(dirname "$node_cfg_path")"
  if [[ -f "$cfg_dir/validators.toml" ]]; then
    cfg="$cfg_dir/validators.toml"
  fi
fi

if [[ -z "$cfg" ]]; then
  for p in \
    /root/devnet/validator-1/config/validators.toml \
    /root/devnet/validator-standby/config/validators.toml
  do
    if [[ -f "$p" ]]; then
      cfg="$p"
      break
    fi
  done
fi

if [[ -z "$cfg" ]]; then
  echo "error=no_validators_toml_found"
  exit 2
fi

node_id="$(sed -n 's/^node_id = "\(.*\)"/\1/p' "$cfg" | head -n1)"
cert_pubkey="$(sed -n 's/^cert_pubkey = "\(.*\)"/\1/p' "$cfg" | head -n1)"
block_hex="$(if [[ "$cfg" == *validator-standby* ]]; then
  curl -s -X POST -H "Content-Type: application/json" --data '{"jsonrpc":"2.0","method":"eth_blockNumber","params":[],"id":1}' \
    http://127.0.0.1:18545 | sed -n 's/.*"result":"\(0x[0-9a-fA-F]*\)".*/\1/p'
else
  curl -s -X POST -H "Content-Type: application/json" --data '{"jsonrpc":"2.0","method":"eth_blockNumber","params":[],"id":1}' \
    http://127.0.0.1:8545 | sed -n 's/.*"result":"\(0x[0-9a-fA-F]*\)".*/\1/p'
fi)"

printf 'config=%s\n' "$cfg"
printf 'node_id=%s\n' "$node_id"
printf 'cert_pubkey=%s\n' "$cert_pubkey"
printf 'block=%s\n' "${block_hex:-unknown}"
REMOTE
)"; then
    fail "Host ${host} validator metadata collection failed"
    return 1
  fi

  local node_id cert
  node_id="$(printf '%s\n' "$output" | awk -F= '/^node_id=/{print $2}')"
  cert="$(printf '%s\n' "$output" | awk -F= '/^cert_pubkey=/{print $2}')"
  local cfg block
  cfg="$(printf '%s\n' "$output" | awk -F= '/^config=/{print $2}')"
  block="$(printf '%s\n' "$output" | awk -F= '/^block=/{print $2}')"

  if [[ -z "$node_id" ]]; then
    fail "Host ${host} missing node_id in ${cfg:-validators.toml}"
    return 1
  fi

  printf '%s|%s|%s\n' "$host" "$node_id" "$cert" >>"$rows_file"
  pass "Host ${host} validator metadata collected (config=${cfg}, block=${block})"
  return 0
}

IFS=',' read -r -a hosts <<<"$TARGET_HOSTS"
for host in "${hosts[@]}"; do
  host="$(echo "$host" | xargs)"
  [[ -z "$host" ]] && continue
  collect_host_validator "$host" || true
done

if [[ ! -s "$rows_file" ]]; then
  fail "No host validator metadata collected"
  printf '\nSummary: PASS=%d FAIL=%d WARN=%d\n' "$pass_count" "$fail_count" "$warn_count"
  exit 1
fi

unique_count="$(cut -d'|' -f2 "$rows_file" | sed '/^$/d' | sort -u | wc -l | tr -d ' ')"
if [[ "$unique_count" -ge "$MIN_UNIQUE_VALIDATORS" ]]; then
  pass "Unique validator identities ${unique_count} >= ${MIN_UNIQUE_VALIDATORS}"
else
  fail "Unique validator identities ${unique_count} < ${MIN_UNIQUE_VALIDATORS}"
fi

while IFS='|' read -r host node_id cert; do
  [[ -z "$host" ]] && continue
  printf '[INFO] host=%s node_id=%s cert=%s\n' "$host" "$node_id" "$cert"
done <"$rows_file"

if [[ "$unique_count" -eq 1 ]]; then
  warn "All sampled hosts currently run the same validator identity; this is an HA replica, not independent consensus decentralization"
fi

printf '\nSummary: PASS=%d FAIL=%d WARN=%d\n' "$pass_count" "$fail_count" "$warn_count"
if [[ "$fail_count" -ne 0 ]]; then
  exit 1
fi
