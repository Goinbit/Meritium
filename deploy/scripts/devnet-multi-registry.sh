#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# M-06 registry half on the N-validator devnet: a ValidatorRegistry-sourced
# validator set actually changes membership at an epoch boundary.
#
#   ./deploy/scripts/devnet-multi-registry.sh run     # deploy + attach + verify
#   ./deploy/scripts/devnet-multi-registry.sh deploy  # deploy + register only
#   ./deploy/scripts/devnet-multi-registry.sh attach  # restart nodes with address
#   ./deploy/scripts/devnet-multi-registry.sh verify  # grow to N+1, exit, shrink
#   ./deploy/scripts/devnet-multi-registry.sh status
#
# Precondition: a chain booted by deploy/scripts/devnet-multi.sh is running
# (normally after its `verify-epoch` step). This script uses the public
# deployments' operator keys (Anvil accounts 1..N+1, all funded in the C++
# devnet genesis alloc; index 0 is the system sender and cannot send user txs):
#
#   1. Deploy ValidatorRegistry(EPOCH_LENGTH, deployer) from Anvil key #1.
#   2. Register each live node's secp/BLS/name-record key from its own operator
#      key (#1..#N), plus one spare operator key (#N+1) with deterministic
#      throwaway keys that is never started.
#   3. Write $DEVNET_DIR/config/validator-registry-address, rotate the old
#      logs, restart all nodes. Every node now has
#      [meritium].validator_registry_address and reads the set from storage.
#   4. At an epoch boundary every node installs the N+1 member set decoded from
#      the registry, including the spare key. The N live stakes (5000 MTC each)
#      exceed the N/(N+1) supermajority threshold, so the chain keeps
#      committing with the spare offline (exercising missing-leader rounds).
#   5. Wait for the N-member set locked at the boundary to become the active
#      consensus epoch (boundary + epoch_start_delay rounds), then stop node N
#      after confirming it has voted in this registry phase. With N=3 the
#      equal-stake threshold requires all 3, so production stalls; with N>=4
#      the remaining N-1 members still exceed the 2/3 threshold, so production
#      must continue (a crash-stop fault-tolerance check for one active voter).
#      Restart node N against the same chain data and confirm production.
#   6. Call requestExit() for the spare. At a later boundary its exitsAtEpoch
#      makes the oracle filter it out, and every node installs the N-member set
#      again.
#   7. Call slash(operator_N, 1 wei, ...) from the deployer (the registry's
#      slashManager). Its stake drops below MIN_STAKE and slash() sets
#      exitsAtEpoch, so the next boundary installs an N-1 member set on every
#      node. Wait for that epoch to become active, then stop node N after it is
#      excluded: the remaining live members keep producing blocks; restart it
#      and re-check emission.
#   8. The exact emission equality is re-checked at the end.
#
# All keys are public devnet test keys with no security value. Never use this
# against a public network. Requires: cast + forge (foundry), the devnet-multi
# binaries (for up/down and monad-keystore/sign-name-record), and x86-64 Linux
# with AVX2 (only up is executable there; the log checks themselves are plain
# python).
# -----------------------------------------------------------------------------
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
MULTI_SH="$ROOT/deploy/scripts/devnet-multi.sh"
OVERRIDE="${OVERRIDE:-$ROOT/deploy/config/devnet/chain-config.override.toml}"

DEVNET_DIR="${DEVNET_DIR:-$HOME/.meritium/devnet-multi}"
RPC_ADDR="${RPC_ADDR:-127.0.0.1}"
RPC_PORT="${RPC_PORT:-8545}"
RPC="http://${RPC_ADDR}:${RPC_PORT}"
NODE_COUNT="${NODE_COUNT:-3}"
BASE_P2P_PORT="${BASE_P2P_PORT:-8000}"
CHAIN_ID="${CHAIN_ID:-20260402}"
WAIT_SECONDS="${REGISTRY_WAIT_SECONDS:-420}"

CAST_BIN="${CAST_BIN:-cast}"
FORGE_BIN="${FORGE_BIN:-forge}"
MONAD_KEYSTORE_BIN="${MONAD_KEYSTORE_BIN:-$ROOT/monad-fork/monad-bft/target/release/monad-keystore}"
SIGN_NAME_RECORD_BIN="${SIGN_NAME_RECORD_BIN:-$ROOT/monad-fork/monad-bft/target/release/examples/sign-name-record}"

DEPLOYER_KEY_FILE="$ROOT/deploy/config/devnet/registry-deployer.key"
# Foundry's public test mnemonic: accounts 0.. are funded in the C++ devnet
# genesis alloc (deploy/config/devnet/README.md). Index 0 is the system sender
# and is rejected by the txpool, so operators start at index 1.
DEVNET_MNEMONIC="${DEVNET_MNEMONIC:-test test test test test test test test test test test junk}"

REGISTER_STAKE="5000ether"
MIN_STAKE_WEI="5000000000000000000000"
GAS_PRICE="${GAS_PRICE:-200000000000}"

log()  { printf '[multi-registry] %s\n' "$*"; }
warn() { printf '[multi-registry] WARNING: %s\n' "$*" >&2; }
die()  { printf '[multi-registry] ERROR: %s\n' "$*" >&2; exit 1; }

registry_file()  { printf '%s/config/validator-registry-address' "$DEVNET_DIR"; }
spare_tsv()      { printf '%s/registry-spare.tsv' "$DEVNET_DIR"; }
operators_tsv()  { printf '%s/registry-operators.tsv' "$DEVNET_DIR"; }
history_file()   { printf '%s/registry-history.tsv' "$DEVNET_DIR"; }
spare_dir()      { printf '%s/registry-spare' "$DEVNET_DIR"; }

rpc() {
  local method="$1"; shift
  local params="${1:-[]}"
  curl -s --connect-timeout 5 --max-time 30 -X POST \
    -H 'Content-Type: application/json' \
    --data "{\"jsonrpc\":\"2.0\",\"method\":\"${method}\",\"params\":${params},\"id\":1}" \
    "$RPC"
}

block_number() {
  rpc eth_blockNumber '[]' 2>/dev/null \
    | python3 -c 'import sys,json
try:
    print(int(json.load(sys.stdin)["result"], 16))
except Exception:
    pass' 2>/dev/null || true
}

epoch_length() {
  python3 -c 'import sys,tomllib
print(tomllib.load(open(sys.argv[1], "rb"))["epoch_length"])' "$OVERRIDE"
}

epoch_start_delay() {
  python3 -c 'import sys,tomllib
print(tomllib.load(open(sys.argv[1], "rb"))["epoch_start_delay"])' "$OVERRIDE"
}

parse_keystore_pubkey() {
  local kind="$1" out="$2" hex len
  case "$kind" in
    secp) hex="$(printf '%s\n' "$out" | sed -n 's/^Secp public key: //p' | tail -1)"; len=66 ;;
    bls)  hex="$(printf '%s\n' "$out" | sed -n 's/^BLS public key: //p' | tail -1)"; len=96 ;;
    *) die "parse_keystore_pubkey: bad kind $kind" ;;
  esac
  hex="$(printf '%s' "$hex" | tr -d '[:space:]"')"
  hex="${hex#0x}"
  [[ "$hex" =~ ^[0-9a-fA-F]+$ && ${#hex} -eq "$len" ]] \
    || die "could not parse a $kind public key (expected $len hex chars, got '$hex')"
  printf '0x%s' "$(printf '%s' "$hex" | tr 'A-F' 'a-f')"
}

require_rpc_tools() {
  for tool in "$CAST_BIN" curl python3; do
    command -v "$tool" >/dev/null 2>&1 || die "$tool is required (cast comes with foundry: https://getfoundry.sh)"
  done
  [[ "$NODE_COUNT" =~ ^[0-9]+$ && "$NODE_COUNT" -ge 3 && "$NODE_COUNT" -le 6 ]] \
    || die "NODE_COUNT must be an integer between 3 and 6 (got '$NODE_COUNT'): with N+1 equal-stake members, N live members must still exceed the 2/3 threshold"
  [[ -f "$DEPLOYER_KEY_FILE" ]] || die "missing $DEPLOYER_KEY_FILE"
  [[ -f "$DEVNET_DIR/config/node.toml" || -f "$DEVNET_DIR/node-1/config/node.toml" ]] \
    || die "no multi-validator devnet in $DEVNET_DIR — run devnet-multi.sh up first"
  [[ -f "$DEVNET_DIR/keys.tsv" ]] || die "missing $DEVNET_DIR/keys.tsv — run devnet-multi.sh up first"
  local h
  h="$(block_number)"
  [[ -n "$h" ]] || die "RPC unavailable at $RPC — is the multi-validator devnet up?"
}

require_deploy_tools() {
  require_rpc_tools
  command -v "$FORGE_BIN" >/dev/null 2>&1 || die "forge is required (install foundry: https://getfoundry.sh)"
  for bin in "$MONAD_KEYSTORE_BIN" "$SIGN_NAME_RECORD_BIN"; do
    [[ -x "$bin" ]] || die "required binary not executable: $bin
Set MONAD_KEYSTORE_BIN / SIGN_NAME_RECORD_BIN like devnet-multi.sh expects."
  done
  [[ -f "$OVERRIDE" ]] || die "missing $OVERRIDE"
}

operator_key() {
  local idx="$1"
  if [[ "$idx" == "1" ]]; then
    tr -d '[:space:]' < "$DEPLOYER_KEY_FILE"
  else
    "$CAST_BIN" wallet private-key "$DEVNET_MNEMONIC" "$idx"
  fi
}

nonce_of() {
  "$CAST_BIN" nonce --rpc-url "$RPC" "$1" \
    | python3 -c 'import sys; print(int(sys.stdin.read().strip(), 0))'
}

wait_receipt() {
  local hash="$1" deadline status
  deadline=$(( $(date +%s) + 180 ))
  while [[ $(date +%s) -lt $deadline ]]; do
    status="$(rpc eth_getTransactionReceipt "[\"$hash\"]" | python3 -c '
import json, sys
try:
    r = json.load(sys.stdin).get("result")
    s = (r or {}).get("status", "")
    if s:
        print(int(s, 16))
except Exception:
    pass
' 2>/dev/null || true)"
    case "${status:-}" in
      1) return 0 ;;
      0) die "transaction $hash reverted (receipt status 0x0)" ;;
    esac
    sleep 1
  done
  die "no receipt for transaction $hash after 180s"
}

tx_block() {
  local hash="$1" out
  out="$(rpc eth_getTransactionReceipt "[\"$hash\"]" | python3 -c '
import json, sys
try:
    r = json.load(sys.stdin).get("result") or {}
    bn = r.get("blockNumber", "")
    print(int(bn, 16) if bn else "")
except Exception:
    pass
' 2>/dev/null || true)"
  printf '%s' "$out"
}

# Sends a transaction with an explicit nonce, waits for a successful receipt,
# and prints the transaction hash. `value` may be empty for no-value calls.
send_and_wait() {
  local key="$1" nonce="$2" gas="$3" value="$4"; shift 4
  local -a args=(send --rpc-url "$RPC" --private-key "$key" --nonce "$nonce"
    --gas-limit "$gas" --gas-price "$GAS_PRICE" --priority-gas-price 0)
  [[ -n "$value" ]] && args+=(--value "$value")
  args+=(--async "$@")
  local out hash
  if ! out="$("$CAST_BIN" "${args[@]}" 2>&1)"; then
    die "transaction submission failed: $out"
  fi
  hash="$(printf '%s\n' "$out" | grep -oE '0x[0-9a-fA-F]{64}' | head -1 || true)"
  [[ -n "$hash" ]] || die "cast send printed no transaction hash: $out"
  wait_receipt "$hash"
  printf '%s' "$hash"
}

stake_of() {
  local address="$1" operator="$2" out
  out="$("$CAST_BIN" call --rpc-url "$RPC" "$address" \
    'stakeOf(address)(uint128)' "$operator" 2>/dev/null || true)"
  printf '%s' "$out" | awk 'NR==1{print $1}'
}

exits_at_epoch() {
  local address="$1" operator="$2"
  "$CAST_BIN" call --rpc-url "$RPC" "$address" \
    'validators(address)((bytes,bytes,bytes,uint128,uint64,uint64,address,string))' \
    "$operator" 2>/dev/null \
    | python3 -c '
import re, sys
s = sys.stdin.read()
m = re.search(r",\s*(\d+),\s*(\d+),\s*0x[0-9a-fA-F]{40},\s*\"", s)
print(m.group(2) if m else "")
'
}

# The spare is one extra deterministic throwaway identity (IKM index N+1) that
# is registered in the registry but never started as a node.
ensure_spare_keys() {
  local sp idx ikm out secp bls p2p auth sig
  sp="$(spare_dir)"
  mkdir -p "$sp"
  chmod 700 "$sp"
  idx=$((NODE_COUNT + 1))
  ikm="$(python3 -c 'import sys; print(sys.argv[1] * 32)' "$(printf '%02x' "$idx")")"
  if [[ ! -f "$sp/id-secp" ]]; then
    "$MONAD_KEYSTORE_BIN" import --ikm "$ikm" --keystore-path "$sp/id-secp" \
      --password "" --key-type secp >/dev/null \
      || die "monad-keystore import (spare secp) failed"
  fi
  if [[ ! -f "$sp/id-bls" ]]; then
    "$MONAD_KEYSTORE_BIN" import --ikm "$ikm" --keystore-path "$sp/id-bls" \
      --password "" --key-type bls >/dev/null \
      || die "monad-keystore import (spare bls) failed"
  fi
  chmod 600 "$sp/id-secp" "$sp/id-bls"
  out="$("$MONAD_KEYSTORE_BIN" recover --keystore-path "$sp/id-secp" --password "" --key-type secp)"
  secp="$(parse_keystore_pubkey secp "$out")"
  out="$("$MONAD_KEYSTORE_BIN" recover --keystore-path "$sp/id-bls" --password "" --key-type bls)"
  bls="$(parse_keystore_pubkey bls "$out")"

  p2p=$(( BASE_P2P_PORT + 1000 * NODE_COUNT ))
  auth=$(( p2p + 1 ))
  if [[ ! -f "$sp/name-record.txt" ]]; then
    "$SIGN_NAME_RECORD_BIN" \
      --address "127.0.0.1:${p2p}" \
      --authenticated-udp-port "$auth" \
      --self-record-seq-num 0 \
      --keystore-path "$sp/id-secp" \
      --password "" > "$sp/name-record.txt" \
      || die "sign-name-record failed for the spare validator"
  fi
  sig="$(sed -n 's/^self_name_record_sig = "\(.*\)"$/\1/p' "$sp/name-record.txt" | tail -1)"
  sig="${sig#0x}"
  [[ "$sig" =~ ^[0-9a-fA-F]{130}$ ]] \
    || die "spare name-record signature is not 65 bytes (got ${#sig} hex chars)"
  # ValidatorRegistry stores 64 bytes (r||s); drop the 65-byte recovery byte.
  printf '%s\t%s\t%s\t%s\n' "$secp" "$bls" "0x${sig:0:128}" "127.0.0.1:${p2p}" > "$(spare_tsv)"
  chmod 600 "$(spare_tsv)"
}

build_operators_tsv() {
  local out="$1" i secp bls sig raw p2p auth spare_secp spare_bls spare_sig spare_ip rows
  : > "$out"
  while IFS=$'\t' read -r i secp bls sig p2p auth; do
    [[ -n "${i:-}" ]] || continue
    raw="${sig#0x}"
    [[ "$raw" =~ ^[0-9a-fA-F]{130}$ ]] || die "node-$i name-record signature is not 65 bytes"
    printf '%s\t%s\t%s\t%s\t%s\n' \
      "$i" "$secp" "$bls" "0x${raw:0:128}" "127.0.0.1:${p2p}" >> "$out"
  done < "$DEVNET_DIR/keys.tsv"
  IFS=$'\t' read -r spare_secp spare_bls spare_sig spare_ip < "$(spare_tsv)"
  printf '%s\t%s\t%s\t%s\t%s\n' \
    "$((NODE_COUNT + 1))" "$spare_secp" "$spare_bls" "$spare_sig" "$spare_ip" >> "$out"
  chmod 600 "$out"
  rows="$(wc -l < "$out" | tr -d ' ')"
  [[ "$rows" == "$((NODE_COUNT + 1))" ]] \
    || die "expected $((NODE_COUNT + 1)) operator rows, got $rows"
}

cmd_deploy() {
  require_deploy_tools
  local epoch bytecode constructor artifact nonce address tx code deadline
  local dep_key dep_addr idx secp bls sig ip_port key op_addr stake

  log "building contracts (forge build)"
  (cd "$ROOT/contracts" && "$FORGE_BIN" build) >&2
  artifact="$ROOT/contracts/out/ValidatorRegistry.sol/ValidatorRegistry.json"
  [[ -f "$artifact" ]] || die "forge build did not produce $artifact"

  ensure_spare_keys
  build_operators_tsv "$(operators_tsv)"

  epoch="$(epoch_length)"
  # Deploy only in the early part of an epoch. Every register() waits for its
  # receipt (several blocks), so a deploy/registration wave that straddles a
  # boundary leaves the registry holding a partial member set at that
  # historical block. After `attach`, the oracle replays that boundary from
  # the registry and reconstructs the partial set, which splits consensus from
  # the still-running fallback history (seen in run 50733604314: deploy at
  # block 248, only operator 1 registered at boundary 255). Wait for the next
  # window when the remaining blocks cannot fit the deploy + (N+1) register
  # transactions.
  local reserve max_rem h rem waited=0 deadline
  reserve=$(( 8 + 7 * (NODE_COUNT + 1) ))
  max_rem=$(( epoch - 1 - reserve ))
  (( max_rem >= 0 )) \
    || die "epoch_length=$epoch is too short to deploy and register $((NODE_COUNT + 1)) operators before a boundary (reserve=$reserve blocks)"
  deadline=$(( $(date +%s) + 240 ))
  while true; do
    h="$(block_number)"
    if [[ "$h" =~ ^[0-9]+$ ]]; then
      rem=$(( h % epoch ))
      if (( rem <= max_rem )); then
        [[ "$waited" == "1" ]] \
          && log "at block $h (epoch remainder $rem <= $max_rem): deploying now"
        break
      fi
      if [[ "$waited" == "0" ]]; then
        log "block $h is at epoch remainder $rem (need <= $max_rem to fit deploy + $((NODE_COUNT + 1)) registrations before the next boundary); waiting for the next early-epoch window"
        waited=1
      fi
    fi
    [[ $(date +%s) -lt $deadline ]] \
      || die "timed out waiting for an early-epoch deploy window (height=${h:-unknown}, epoch=$epoch, max_rem=$max_rem)"
    sleep 1
  done
  bytecode="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["bytecode"]["object"])' "$artifact")"
  dep_key="$(operator_key 1)"
  dep_addr="$("$CAST_BIN" wallet address --private-key "$dep_key")"
  constructor="$("$CAST_BIN" abi-encode 'constructor(uint256,address)' "$epoch" "$dep_addr")"
  constructor="${constructor#0x}"
  nonce="$(nonce_of "$dep_addr")"
  address="$("$CAST_BIN" compute-address --nonce "$nonce" "$dep_addr" | awk '{print $NF}')"
  [[ "$address" =~ ^0x[0-9a-fA-F]{40}$ ]] || die "bad computed registry address: '$address'"
  log "deploying ValidatorRegistry(epoch_length=$epoch, slashManager=$dep_addr) at nonce $nonce -> $address"

  tx="$(send_and_wait "$dep_key" "$nonce" 5000000 "" --create "${bytecode}${constructor}")"
  local deploy_block hist
  deploy_block="$(tx_block "$tx")"
  [[ "$deploy_block" =~ ^[0-9]+$ ]] \
    || die "could not read deployment block for tx $tx"
  hist="$(history_file)"
  printf 'deploy\t%s\n' "$deploy_block" > "$hist"
  log "deployment tx $tx at block $deploy_block"

  deadline=$(( $(date +%s) + 120 ))
  code=""
  while [[ $(date +%s) -lt $deadline ]]; do
    code="$("$CAST_BIN" code --rpc-url "$RPC" "$address" 2>/dev/null || true)"
    [[ -n "$code" && "$code" != "0x" ]] && break
    sleep 2
  done
  [[ -n "$code" && "$code" != "0x" ]] \
    || die "no code at $address after deployment tx $tx"
  log "deployed (code ${#code} hex chars)"

  while IFS=$'\t' read -r idx secp bls sig ip_port; do
    [[ -n "${idx:-}" ]] || continue
    key="$(operator_key "$idx")"
    op_addr="$("$CAST_BIN" wallet address --private-key "$key")"
    local op_nonce
    if [[ "$idx" == "1" ]]; then
      # Operator 1 is the deployer itself. The deployment receipt is already
      # confirmed, so the next nonce is locally known — no RPC read can race
      # the receipt's state update.
      op_nonce=$((nonce + 1))
    else
      op_nonce="$(nonce_of "$op_addr")"
      [[ "$op_nonce" =~ ^[0-9]+$ ]] || die "could not read nonce for operator $idx ($op_addr): '$op_nonce'"
    fi
    log "operator $idx ($op_addr): registering ${ip_port} (stake $REGISTER_STAKE)"
    tx="$(send_and_wait "$key" "$op_nonce" 2000000 "$REGISTER_STAKE" \
      "$address" 'register(bytes,bytes,bytes,string)' "$secp" "$bls" "$sig" "$ip_port")"
    stake="$(stake_of "$address" "$op_addr")"
    if [[ "$stake" != "$MIN_STAKE_WEI" ]]; then
      # State can trail the receipt by a block; poll briefly.
      deadline=$(( $(date +%s) + 60 ))
      while [[ $(date +%s) -lt $deadline ]]; do
        stake="$(stake_of "$address" "$op_addr")"
        [[ "$stake" == "$MIN_STAKE_WEI" ]] && break
        sleep 2
      done
    fi
    [[ "$stake" == "$MIN_STAKE_WEI" ]] \
      || die "operator $idx stake is '$stake', expected $MIN_STAKE_WEI after tx $tx"
    local reg_block
    reg_block="$(tx_block "$tx")"
    [[ "$reg_block" =~ ^[0-9]+$ ]] \
      || die "could not read registration block for operator $idx tx $tx"
    printf 'op\t%s\t%s\t%s\t%s\n' "$idx" "$reg_block" "$secp" "$bls" >> "$hist"
    log "registered operator $idx (tx $tx at block $reg_block)"
  done < "$(operators_tsv)"
  chmod 600 "$hist"

  # Only publish the address after every registration landed: `attach` trusts
  # this file, and a partial registry would make the nodes install a set with
  # missing live validators. The multi-validator devnet keeps per-node configs
  # under node-*/config and has no shared config dir until now; create it.
  mkdir -p "$DEVNET_DIR/config"
  printf '%s\n' "$address" > "$(registry_file)"
  chmod 600 "$(registry_file)"
  log "registry ready at $address with $((NODE_COUNT + 1)) operators (one is the offline spare)"
}

# Pre-registry epoch boundaries were committed with the boot-time fallback
# set (3 live identities, stake 1). The registry contract is deployed and
# populated while the chain is still running, so a boundary block may land in
# the middle of registration (e.g. only 3 of 4 operators registered). On the
# next restart the BFT node replays that boundary block and re-reads the
# registry at that historical block. If the locked epoch entry in
# validators.toml was written from the fallback set while the registry already
# had a partial/complete membership, ValidatorsEpochMapping::insert panics on
# the stake/membership mismatch. Align each locked epoch in validators.toml
# with the exact set the oracle reconstructs at that boundary block, using the
# recorded deploy/register block numbers (registry-history.tsv).
align_locked_validators_toml() {
  local i forkpoint validators epoch_len
  local hist
  hist="$(history_file)"
  [[ -f "$hist" ]] || die "missing $hist — run '$0 deploy' first"
  epoch_len="$(epoch_length)"
  for i in $(seq 1 "$NODE_COUNT"); do
    forkpoint="$DEVNET_DIR/node-$i/config/forkpoint.genesis.toml"
    validators="$DEVNET_DIR/node-$i/config/validators.toml"
    [[ -f "$forkpoint" ]] || die "missing $forkpoint"
    [[ -f "$validators" ]] || die "missing $validators"
    python3 - "$forkpoint" "$validators" "$hist" "$epoch_len" "$i" <<'PY'
import os, sys, tomllib

forkpoint_path, validators_path, history_path, epoch_len_s, node_label = sys.argv[1:6]
epoch_len = int(epoch_len_s)

deploy_block = None
ops = []
for line in open(history_path):
    parts = line.rstrip("\n").split("\t")
    if not parts or not parts[0]:
        continue
    if parts[0] == "deploy" and len(parts) >= 2:
        deploy_block = int(parts[1])
    elif parts[0] == "op" and len(parts) >= 5:
        ops.append({"idx": int(parts[1]), "block": int(parts[2]),
                    "secp": parts[3], "bls": parts[4]})
if deploy_block is None:
    raise SystemExit("FAIL: registry-history.tsv has no deploy block")

try:
    fp = tomllib.load(open(forkpoint_path, "rb"))
    locked_epochs = sorted(int(e["epoch"]) for e in fp.get("validator_sets", []))
    vc = tomllib.load(open(validators_path, "rb"))
    existing = {int(s["epoch"]): s["validators"] for s in vc.get("validator_sets", [])}
except Exception as exc:
    raise SystemExit(f"FAIL: cannot parse {forkpoint_path}/{validators_path}: {exc}")

def canon(v):
    v = str(v).strip().lower()
    return v[2:] if v.startswith("0x") else v

def hex_stake(value):
    if isinstance(value, int):
        n = value
    else:
        n = int(str(value), 0)
    return "0x%x" % n

sets = {}
for epoch, entries in existing.items():
    sets[epoch] = [
        {"node_id": e["node_id"], "stake": hex_stake(e["stake"]),
         "cert_pubkey": e["cert_pubkey"]}
        for e in entries
    ]

for epoch in locked_epochs:
    # Boundary block that locks this epoch: (epoch - 2) * L + (L - 1).
    boundary = (epoch - 2) * epoch_len + (epoch_len - 1)
    if deploy_block > boundary:
        # Registry had no code in that block's state: oracle falls through to
        # the validators.toml entry already recorded for this epoch.
        continue
    # Operator register() is visible in the boundary block's post-state once
    # its transaction block <= boundary; registeredAtEpoch is in effect by the
    # time the boundary locks this epoch.
    active = sorted(
        (op for op in ops if op["block"] <= boundary),
        key=lambda op: canon(op["secp"]),
    )
    if not active:
        # Registry deployed but still empty at this historical block: oracle
        # returns EmptyRegistry and falls back to the existing set.
        continue
    sets[epoch] = [
        {"node_id": op["secp"], "stake": "0x10f0cf064dd59200000",
         "cert_pubkey": op["bls"]}
        for op in active
    ]
    print(f"[multi-registry] node-{node_label} validators.toml epoch {epoch}: "
          f"aligned to registry-at-block-{boundary} set ({len(active)} members, stake 5000 MTC)")

out = []
for epoch in sorted(sets):
    out += ["[[validator_sets]]", f"epoch = {epoch}", ""]
    for e in sets[epoch]:
        out += [
            "[[validator_sets.validators]]",
            f'node_id = "{e["node_id"]}"',
            f'stake = "{e["stake"]}"',
            f'cert_pubkey = "{e["cert_pubkey"]}"',
            "",
        ]
tmp = validators_path + ".align.tmp"
with open(tmp, "w") as f:
    f.write("\n".join(out))
os.replace(tmp, validators_path)
PY
    chmod 600 "$validators"
  done
}

cmd_attach() {
  require_rpc_tools
  local address i p logf
  address="$(cat "$(registry_file)" 2>/dev/null || true)"
  [[ "$address" =~ ^0x[0-9a-fA-F]{40}$ ]] \
    || die "no registry address in $(registry_file) — run '$0 deploy' first"

  # Preserve the fallback-boundary logs from before the restart.
  for i in $(seq 1 "$NODE_COUNT"); do
    for p in monad-node monad-exec; do
      logf="$DEVNET_DIR/node-$i/logs/$p.log"
      if [[ -f "$logf" ]]; then mv -f "$logf" "$logf.pre-registry"; fi
    done
  done
  logf="$DEVNET_DIR/node-1/logs/monad-rpc.log"
  if [[ -f "$logf" ]]; then mv -f "$logf" "$logf.pre-registry"; fi

  log "restarting $NODE_COUNT nodes with validator_registry_address=$address (chain data kept)"
  env DEVNET_DIR="$DEVNET_DIR" RPC_ADDR="$RPC_ADDR" RPC_PORT="$RPC_PORT" \
    NODE_COUNT="$NODE_COUNT" BASE_P2P_PORT="$BASE_P2P_PORT" CHAIN_ID="$CHAIN_ID" \
    "$MULTI_SH" down
  # Chain is now stopped and forkpoint.genesis.toml is final for this boot;
  # reconcile locked epoch sets before consensus replays historical boundaries.
  align_locked_validators_toml
  env DEVNET_DIR="$DEVNET_DIR" RPC_ADDR="$RPC_ADDR" RPC_PORT="$RPC_PORT" \
    NODE_COUNT="$NODE_COUNT" BASE_P2P_PORT="$BASE_P2P_PORT" CHAIN_ID="$CHAIN_ID" \
    "$MULTI_SH" up

  # `up` returns as soon as blocks exist (the chain already had data), so give
  # each node time to flush its startup log line. Poll instead of grepping once.
  local deadline=$(( $(date +%s) + 90 )) ready=0
  while [[ $(date +%s) -lt $deadline ]]; do
    ready=1
    for i in $(seq 1 "$NODE_COUNT"); do
      grep -qF "validator_registry_address = \"$address\"" "$DEVNET_DIR/node-$i/config/node.toml" \
        || ready=0
      grep -qF 'sourcing BFT validator sets from on-chain ValidatorRegistry' \
        "$DEVNET_DIR/node-$i/logs/monad-node.log" 2>/dev/null || ready=0
    done
    [[ "$ready" == "1" ]] && break
    sleep 1
  done
  if [[ "$ready" != "1" ]]; then
    for i in $(seq 1 "$NODE_COUNT"); do
      echo "--- node-$i monad-node.log head ---" >&2
      head -n 40 "$DEVNET_DIR/node-$i/logs/monad-node.log" >&2 2>/dev/null || true
    done
    die "all $NODE_COUNT nodes did not load validator_registry_address=$address within 90s"
  fi
  log "all $NODE_COUNT nodes now source validator sets from $address"
}

# Parse post-restart JSON logs for a registry-sourced boundary. `grown` wants a
# (N+1)-member set whose read event names every live + spare key; `shrunk`
# wants an N-member set with only the live keys and a block_num > min_block.
registry_log_check() {
  local mode="$1" min_block="$2" i
  local -a logs=()
  for i in $(seq 1 "$NODE_COUNT"); do
    logs+=("$DEVNET_DIR/node-$i/logs/monad-node.log")
  done
  python3 - "$mode" "$min_block" "$DEVNET_DIR/keys.tsv" "$(spare_tsv)" "$NODE_COUNT" "${logs[@]}" <<'PY'
import json, sys

mode, min_block, keys_tsv, spare_tsv, n_nodes = (
    sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4], int(sys.argv[5]))
log_paths = sys.argv[6:]
if len(log_paths) != n_nodes:
    raise SystemExit(f"FAIL: expected {n_nodes} node logs, got {len(log_paths)}")

def canon(value):
    value = str(value).strip().lower()
    return value[2:] if value.startswith("0x") else value

live = {}
for line in open(keys_tsv):
    parts = line.rstrip("\n").split("\t")
    if len(parts) < 6:
        continue
    try:
        idx = int(parts[0])
    except ValueError:
        continue
    live[idx] = (canon(parts[1]), canon(parts[2]))
if sorted(live) != list(range(1, n_nodes + 1)):
    raise SystemExit(f"FAIL: keys.tsv indices {sorted(live)} do not match nodes 1..{n_nodes}")
live_secp = {v[0] for v in live.values()}
live_bls = {v[1] for v in live.values()}
if len(live_secp) != n_nodes or len(live_bls) != n_nodes:
    raise SystemExit(f"FAIL: keys.tsv has {len(live_secp)} secp / {len(live_bls)} BLS keys for {n_nodes} nodes")

spare = open(spare_tsv).read().rstrip("\n").split("\t")
if len(spare) < 2:
    raise SystemExit(f"FAIL: malformed spare metadata: {spare!r}")
spare_secp, spare_bls = canon(spare[0]), canon(spare[1])

if mode == "grown":
    want_len = n_nodes + 1
    required = live_secp | live_bls | {spare_secp, spare_bls}
    forbidden = []
elif mode == "shrunk":
    want_len = n_nodes
    required = live_secp | live_bls
    forbidden = [(spare_secp, "spare-secp-present"), (spare_bls, "spare-bls-present")]
elif mode == "slashed":
    if n_nodes < 3:
        raise SystemExit("FAIL: slashed mode requires at least 3 nodes (so N-1 >= 2)")
    # The slashed operator is removed from the active set at this boundary.
    # The remaining active members (1..N-1) are the consensus participants
    # that must read and lock the (N-1)-member set; the excluded node's own
    # log is not authoritative for a set it is no longer part of.
    target_secp, target_bls = live[n_nodes]
    want_len = n_nodes - 1
    required = set()
    for idx in range(1, n_nodes):
        required.update(live[idx])
    forbidden = [
        (spare_secp, "spare-secp-present"),
        (spare_bls, "spare-bls-present"),
        (target_secp, f"node-{n_nodes}-secp-present"),
        (target_bls, f"node-{n_nodes}-bls-present"),
    ]
else:
    raise SystemExit(f"FAIL: unknown registry log check mode {mode!r}")

failures = []
blocks_by_node = {}
checked_indices = list(range(1, n_nodes + 1))
excluded_idx = n_nodes if mode == "slashed" else None
if excluded_idx is not None:
    checked_indices = list(range(1, n_nodes))
for idx, path in enumerate(log_paths, start=1):
    pending = []
    blocks = set()
    events = 0
    is_excluded = (idx == excluded_idx)
    try:
        lines = open(path, errors="replace")
    except OSError as exc:
        if not is_excluded:
            failures.append(f"node-{idx}: cannot read log {path}: {exc}")
        blocks_by_node[idx] = blocks
        continue
    for raw in lines:
        raw = raw.strip()
        if not raw.startswith("{"):
            continue
        try:
            obj = json.loads(raw)
        except Exception:
            continue
        fields = obj.get("fields")
        if not isinstance(fields, dict):
            continue
        msg = str(fields.get("message", ""))
        if msg == "validator set sourced from on-chain ValidatorRegistry":
            vl, bn = fields.get("valset_len"), fields.get("block_num")
            if isinstance(vl, int) and isinstance(bn, int):
                pending.append((vl, bn))
            continue
        if msg != "read next validator set from triedb":
            continue
        if not pending:
            continue
        vl, bn = pending.pop(0)
        if vl != want_len or bn <= min_block:
            continue
        low = raw.lower()
        missing = [k for k in required if k not in low]
        for key, label in forbidden:
            if key in low:
                missing.append(label)
        if missing:
            if not is_excluded:
                failures.append(
                    f"node-{idx}: boundary block {bn} valset_len={vl} read event missing {missing[:4]}"
                )
            continue
        blocks.add(bn)
        events += 1
    blocks_by_node[idx] = blocks
    if is_excluded:
        print(f"  node-{idx}: slashed/excluded from the active set; {events} registry-sourced "
              f"{want_len}-member boundary event(s) in its own log at blocks {sorted(blocks)} "
              f"(not required: only active members 1..{n_nodes - 1} must lock the new set)")
        continue
    print(f"  node-{idx}: {events} registry-sourced {want_len}-member boundary event(s) at blocks {sorted(blocks)}")
    if not blocks:
        failures.append(
            f"node-{idx}: no registry-sourced {want_len}-member boundary with block_num > {min_block}"
        )

nonempty = [blocks_by_node[i] for i in checked_indices if blocks_by_node.get(i)]
if len(nonempty) == len(checked_indices):
    common = set.intersection(*nonempty)
    if not common:
        failures.append(
            f"no single boundary block carried the {want_len}-member set on every checked node "
            f"({checked_indices})"
        )
    else:
        print(f"  common {want_len}-member boundary blocks across active nodes {checked_indices}: {sorted(common)}")

if failures:
    for f in failures:
        print(f"  FAIL: {f}")
    sys.exit(1)
print(f"MAX_BLOCK={max(common)}")
PY
}

wait_stage() {
  local mode="$1" min_block="$2" label="$3" deadline out i
  deadline=$(( $(date +%s) + WAIT_SECONDS ))
  while [[ $(date +%s) -lt $deadline ]]; do
    if out="$(registry_log_check "$mode" "$min_block" 2>&1)"; then
      printf '%s\n' "$out"
      return 0
    fi
    sleep 2
  done
  printf '%s\n' "$out" >&2 || true
  for i in $(seq 1 "$NODE_COUNT"); do
    echo "--- node-$i monad-node.log tail ---" >&2
    tail -n 30 "$DEVNET_DIR/node-$i/logs/monad-node.log" >&2 2>/dev/null || true
  done
  die "timed out after ${WAIT_SECONDS}s waiting for a registry-sourced ${label} validator set"
}

wait_epoch_active() {
  local boundary="$1" delay="$2" label="$3" target h deadline
  target=$(( boundary + delay + 2 ))
  deadline=$(( $(date +%s) + WAIT_SECONDS ))
  h=""
  while [[ $(date +%s) -lt $deadline ]]; do
    h="$(block_number || true)"
    [[ "$h" =~ ^[0-9]+$ && "$h" -ge "$target" ]] && break
    sleep 2
  done
  [[ "$h" =~ ^[0-9]+$ && "$h" -ge "$target" ]] \
    || die "chain did not reach block $target to activate the $label set locked at $boundary (last height ${h:-unavailable})"
  log "chain reached block $h (>= boundary $boundary + epoch_start_delay $delay): $label set is active in consensus"
}

# Confirm the validator we are about to stop actually voted in the registry
# phase. `attach` rotated the pre-registry logs to *.pre-registry, so the live
# monad-node logs only cover events after the nodes started sourcing sets from
# the contract. We require the target's own log to carry its signed vote and
# at least one peer log to have observed that author.
assert_active_voter() {
  local target_idx="$1" secp i
  secp="$(awk -F'\t' -v n="$target_idx" '$1==n {print $2}' "$DEVNET_DIR/keys.tsv")"
  [[ -n "$secp" ]] || die "cannot read secp key for node-$target_idx from $DEVNET_DIR/keys.tsv"
  local -a logs=()
  for i in $(seq 1 "$NODE_COUNT"); do
    logs+=("$DEVNET_DIR/node-$i/logs/monad-node.log")
  done
  python3 - "$target_idx" "$secp" "${logs[@]}" <<'PY'
import json, sys

target_idx = int(sys.argv[1])
target = sys.argv[2].strip().lower()
if target.startswith("0x"):
    target = target[2:]
paths = sys.argv[3:]
counts = []
for path in paths:
    count = 0
    try:
        fh = open(path, errors="replace")
    except OSError:
        counts.append(0)
        continue
    for raw in fh:
        raw = raw.strip()
        if not raw.startswith("{"):
            continue
        try:
            obj = json.loads(raw)
        except Exception:
            continue
        fields = obj.get("fields")
        if not isinstance(fields, dict):
            continue
        if fields.get("message") != "vote message":
            continue
        author = str(fields.get("author", "")).strip().lower()
        if author.startswith("0x"):
            author = author[2:]
        if author == target:
            count += 1
    counts.append(count)

own = counts[target_idx - 1] if 0 < target_idx <= len(counts) else 0
peers = sum(c for i, c in enumerate(counts, start=1) if i != target_idx and c > 0)
if own == 0:
    raise SystemExit(
        f"FAIL: node-{target_idx} ({target}) logged no own vote message in the registry phase"
    )
if peers == 0:
    raise SystemExit(
        f"FAIL: no peer node log observed a vote from node-{target_idx} ({target}) in the registry phase"
    )
print(f"  node-{target_idx} active-voter check: own_log={own} vote(s); peer logs observing author={peers}/{len(counts) - 1}")
PY
}

cmd_verify() {
  require_rpc_tools
  local address grown_out cutoff spare_idx spare_key spare_addr nonce tx exits
  local deadline shrunk_out shrunk_block target_idx target_key target_addr dep_key dep_addr dep_nonce
  local epoch_delay slash_tx slash_cutoff expected_stake stake total_slashed slashed_out slashed_block
  local h_stall_a h_stall_b h_resume h_removed_a h_removed_b
  address="$(cat "$(registry_file)" 2>/dev/null || true)"
  [[ "$address" =~ ^0x[0-9a-fA-F]{40}$ ]] \
    || die "no registry address in $(registry_file) — run '$0 deploy' first"
  epoch_delay="$(epoch_start_delay)"
  [[ "$epoch_delay" =~ ^[0-9]+$ ]] \
    || die "could not read epoch_start_delay from $OVERRIDE"

  log "waiting for every node to install a $((NODE_COUNT + 1))-member registry set at a boundary"
  grown_out="$(wait_stage grown 0 "grown")"
  printf '%s\n' "$grown_out"
  cutoff="$(printf '%s\n' "$grown_out" | sed -n 's/^MAX_BLOCK=//p' | tail -1)"
  [[ "$cutoff" =~ ^[0-9]+$ ]] || die "could not read grown boundary block from verifier output"

  spare_idx=$((NODE_COUNT + 1))
  spare_key="$(operator_key "$spare_idx")"
  spare_addr="$("$CAST_BIN" wallet address --private-key "$spare_key")"
  nonce="$(nonce_of "$spare_addr")"
  log "requesting exit for offline spare operator $spare_addr (operator index $spare_idx)"
  tx="$(send_and_wait "$spare_key" "$nonce" 200000 "" "$address" 'requestExit()')"
  log "requestExit tx $tx; waiting for exitsAtEpoch > 0"

  deadline=$(( $(date +%s) + 120 ))
  exits=""
  while [[ $(date +%s) -lt $deadline ]]; do
    exits="$(exits_at_epoch "$address" "$spare_addr" || true)"
    [[ "$exits" =~ ^[0-9]+$ && "$exits" -gt 0 ]] && break
    sleep 2
  done
  [[ "$exits" =~ ^[0-9]+$ && "$exits" -gt 0 ]] \
    || die "spare validator exitsAtEpoch did not become nonzero after tx $tx"
  log "spare validator exitsAtEpoch=$exits; waiting for the oracle to filter it out at a later boundary"

  shrunk_out="$(wait_stage shrunk "$cutoff" "shrunk")"
  printf '%s\n' "$shrunk_out"
  shrunk_block="$(printf '%s\n' "$shrunk_out" | sed -n 's/^MAX_BLOCK=//p' | tail -1)"
  [[ "$shrunk_block" =~ ^[0-9]+$ ]] || die "could not read shrunk boundary block from verifier output"
  wait_epoch_active "$shrunk_block" "$epoch_delay" "$NODE_COUNT-member"

  log "checking emission equality and process liveness after the set shrank"
  env DEVNET_DIR="$DEVNET_DIR" RPC_ADDR="$RPC_ADDR" RPC_PORT="$RPC_PORT" \
    NODE_COUNT="$NODE_COUNT" BASE_P2P_PORT="$BASE_P2P_PORT" CHAIN_ID="$CHAIN_ID" \
    "$MULTI_SH" verify

  # --- stop an active member of the N-member registry-sourced set ----------
  target_idx="$NODE_COUNT"
  assert_active_voter "$target_idx"
  local tolerate_active_loss=0
  if [[ "$NODE_COUNT" -ge 4 ]]; then
    tolerate_active_loss=1
    log "stopping active member node-$target_idx of the $NODE_COUNT-member set; remaining $((NODE_COUNT - 1)) equal-stake members still exceed the 2/3 threshold"
  else
    log "stopping live node-$target_idx; equal-stake $NODE_COUNT-member quorum requires all $NODE_COUNT votes"
  fi
  env DEVNET_DIR="$DEVNET_DIR" RPC_ADDR="$RPC_ADDR" RPC_PORT="$RPC_PORT" \
    NODE_COUNT="$NODE_COUNT" BASE_P2P_PORT="$BASE_P2P_PORT" CHAIN_ID="$CHAIN_ID" \
    "$MULTI_SH" stop-node "$target_idx"
  sleep 3
  h_stall_a="$(block_number)"
  sleep 6
  h_stall_b="$(block_number)"
  [[ "$h_stall_a" =~ ^[0-9]+$ && "$h_stall_b" =~ ^[0-9]+$ ]] \
    || die "RPC unavailable while observing production without node-$target_idx (height=$h_stall_a -> $h_stall_b)"
  if [[ "$tolerate_active_loss" == "1" ]]; then
    [[ "$h_stall_b" -gt "$h_stall_a" ]] \
      || die "chain did not advance ($h_stall_a -> $h_stall_b) after active member node-$target_idx stopped even though the remaining $((NODE_COUNT - 1)) of $NODE_COUNT stakes exceed the 2/3 quorum"
    log "chain kept producing with active member node-$target_idx stopped: $h_stall_a -> $h_stall_b (remaining $((NODE_COUNT - 1))/$NODE_COUNT > 2/3 threshold)"
  else
    [[ "$h_stall_b" -le "$h_stall_a" ]] \
      || die "chain advanced from $h_stall_a to $h_stall_b after node-$target_idx stopped; $NODE_COUNT-member quorum appears to tolerate a lost vote"
    log "chain stalled at block $h_stall_a with node-$target_idx stopped (expected: $NODE_COUNT-of-$NODE_COUNT needs every live member)"
  fi
  log "restarting node-$target_idx against its existing chain data"
  env DEVNET_DIR="$DEVNET_DIR" RPC_ADDR="$RPC_ADDR" RPC_PORT="$RPC_PORT" \
    NODE_COUNT="$NODE_COUNT" BASE_P2P_PORT="$BASE_P2P_PORT" CHAIN_ID="$CHAIN_ID" \
    "$MULTI_SH" start-node "$target_idx"
  deadline=$(( $(date +%s) + 120 ))
  h_resume=""
  while [[ $(date +%s) -lt $deadline ]]; do
    h_resume="$(block_number)"
    if [[ "$h_resume" =~ ^[0-9]+$ && "$h_resume" -gt "$h_stall_b" ]]; then break; fi
    sleep 2
  done
  [[ "$h_resume" =~ ^[0-9]+$ && "$h_resume" -gt "$h_stall_b" ]] \
    || die "chain did not resume after restarting node-$target_idx within 120s (height=$h_resume, last observed $h_stall_b)"
  if [[ "$tolerate_active_loss" == "1" ]]; then
    log "active member node-$target_idx restarted after the stop fault; chain data kept and chain now at block $h_resume (was $h_stall_a -> $h_stall_b while stopped)"
    env DEVNET_DIR="$DEVNET_DIR" RPC_ADDR="$RPC_ADDR" RPC_PORT="$RPC_PORT" \
      NODE_COUNT="$NODE_COUNT" BASE_P2P_PORT="$BASE_P2P_PORT" CHAIN_ID="$CHAIN_ID" \
      "$MULTI_SH" verify
  else
    log "node-$target_idx recovered production after restart: $h_stall_a -> $h_resume (chain data kept)"
  fi

  # --- slash a previously voting member; next boundary must filter it out ---
  target_key="$(operator_key "$target_idx")"
  target_addr="$("$CAST_BIN" wallet address --private-key "$target_key")"
  dep_key="$(operator_key 1)"
  dep_addr="$("$CAST_BIN" wallet address --private-key "$dep_key")"
  dep_nonce="$(nonce_of "$dep_addr")"
  expected_stake="$(python3 -c 'import sys; print(int(sys.argv[1]) - 1)' "$MIN_STAKE_WEI")"
  log "slashing active validator operator $target_addr (node-$target_idx) by 1 wei from slashManager $dep_addr"
  slash_tx="$(send_and_wait "$dep_key" "$dep_nonce" 300000 "" "$address" \
    'slash(address,uint128,string)' "$target_addr" 1 "M06 devnet: below MIN_STAKE")"

  deadline=$(( $(date +%s) + 120 ))
  stake=""
  while [[ $(date +%s) -lt $deadline ]]; do
    stake="$(stake_of "$address" "$target_addr" || true)"
    [[ "$stake" == "$expected_stake" ]] && break
    sleep 2
  done
  [[ "$stake" == "$expected_stake" ]] \
    || die "operator $target_addr stake is '$stake', expected $expected_stake after slash tx $slash_tx"

  deadline=$(( $(date +%s) + 120 ))
  exits=""
  while [[ $(date +%s) -lt $deadline ]]; do
    exits="$(exits_at_epoch "$address" "$target_addr" || true)"
    [[ "$exits" =~ ^[0-9]+$ && "$exits" -gt 0 ]] && break
    sleep 2
  done
  [[ "$exits" =~ ^[0-9]+$ && "$exits" -gt 0 ]] \
    || die "slashed operator exitsAtEpoch did not become nonzero after slash tx $slash_tx"

  deadline=$(( $(date +%s) + 120 ))
  total_slashed=""
  while [[ $(date +%s) -lt $deadline ]]; do
    total_slashed="$("$CAST_BIN" call --rpc-url "$RPC" "$address" \
      'totalSlashed()(uint256)' 2>/dev/null | awk 'NR==1{print $1}' || true)"
    [[ "$total_slashed" == "1" ]] && break
    sleep 2
  done
  [[ "$total_slashed" == "1" ]] \
    || die "totalSlashed() is '$total_slashed', expected 1 after slash tx $slash_tx"
  slash_cutoff="$(block_number)"
  [[ "$slash_cutoff" =~ ^[0-9]+$ ]] || die "RPC unavailable after slash tx $slash_tx"
  log "slash tx $slash_tx: stake=$stake (< MIN_STAKE), exitsAtEpoch=$exits, totalSlashed=$total_slashed; waiting for boundary > $slash_cutoff"

  slashed_out="$(wait_stage slashed "$slash_cutoff" "slashed")"
  printf '%s\n' "$slashed_out"
  slashed_block="$(printf '%s\n' "$slashed_out" | sed -n 's/^MAX_BLOCK=//p' | tail -1)"
  [[ "$slashed_block" =~ ^[0-9]+$ ]] || die "could not read slashed boundary block from verifier output"
  wait_epoch_active "$slashed_block" "$epoch_delay" "$((NODE_COUNT - 1))-member"

  log "checking emission equality and process liveness after slash filtered node-$target_idx out"
  env DEVNET_DIR="$DEVNET_DIR" RPC_ADDR="$RPC_ADDR" RPC_PORT="$RPC_PORT" \
    NODE_COUNT="$NODE_COUNT" BASE_P2P_PORT="$BASE_P2P_PORT" CHAIN_ID="$CHAIN_ID" \
    "$MULTI_SH" verify

  # --- excluded node offline: remaining N-1 active members must keep going --
  log "stopping slashed/excluded node-$target_idx; remaining $((NODE_COUNT - 1)) active members must keep producing"
  env DEVNET_DIR="$DEVNET_DIR" RPC_ADDR="$RPC_ADDR" RPC_PORT="$RPC_PORT" \
    NODE_COUNT="$NODE_COUNT" BASE_P2P_PORT="$BASE_P2P_PORT" CHAIN_ID="$CHAIN_ID" \
    "$MULTI_SH" stop-node "$target_idx"
  sleep 3
  h_removed_a="$(block_number)"
  sleep 6
  h_removed_b="$(block_number)"
  [[ "$h_removed_a" =~ ^[0-9]+$ && "$h_removed_b" =~ ^[0-9]+$ ]] \
    || die "RPC unavailable while excluded node-$target_idx was offline (height=$h_removed_a -> $h_removed_b)"
  [[ "$h_removed_b" -gt "$h_removed_a" ]] \
    || die "chain did not advance with slashed node-$target_idx offline ($h_removed_a -> $h_removed_b)"
  log "chain kept producing with slashed node-$target_idx offline: $h_removed_a -> $h_removed_b"

  log "restarting excluded node-$target_idx and confirming all process pairs return"
  env DEVNET_DIR="$DEVNET_DIR" RPC_ADDR="$RPC_ADDR" RPC_PORT="$RPC_PORT" \
    NODE_COUNT="$NODE_COUNT" BASE_P2P_PORT="$BASE_P2P_PORT" CHAIN_ID="$CHAIN_ID" \
    "$MULTI_SH" start-node "$target_idx"
  deadline=$(( $(date +%s) + 120 ))
  h_resume=""
  while [[ $(date +%s) -lt $deadline ]]; do
    h_resume="$(block_number)"
    if [[ "$h_resume" =~ ^[0-9]+$ && "$h_resume" -gt "$h_removed_b" ]]; then break; fi
    sleep 2
  done
  [[ "$h_resume" =~ ^[0-9]+$ && "$h_resume" -gt "$h_removed_b" ]] \
    || die "RPC height did not advance after restarting excluded node-$target_idx (height=$h_resume)"
  log "excluded node-$target_idx restarted (processes alive; still outside the active set)"

  log "final emission equality and process liveness check"
  env DEVNET_DIR="$DEVNET_DIR" RPC_ADDR="$RPC_ADDR" RPC_PORT="$RPC_PORT" \
    NODE_COUNT="$NODE_COUNT" BASE_P2P_PORT="$BASE_P2P_PORT" CHAIN_ID="$CHAIN_ID" \
    "$MULTI_SH" verify

  echo
  echo "validator-set membership change via on-chain ValidatorRegistry"
  echo "  registry address       : $address"
  echo "  live validators        : $NODE_COUNT (stake 5000 MTC each, registered on-chain)"
  echo "  spare validator        : offline, registered then requestExit()"
  echo "  grown boundary block   : $cutoff ($((NODE_COUNT + 1))-member set installed)"
  echo "  shrunk boundary block  : $shrunk_block ($NODE_COUNT-member set installed)"
  echo "  slash tx               : $slash_tx"
  echo "  slashed operator       : $target_addr (node-$target_idx, stake $stake, exitsAtEpoch=$exits)"
  echo "  slashed boundary block : $slashed_block ($((NODE_COUNT - 1))-member set installed; node-$target_idx key filtered out)"
  echo "  excluded node offline  : chain advanced $h_removed_a -> $h_removed_b without node-$target_idx"
  if [[ "$tolerate_active_loss" == "1" ]]; then
    echo "  active-member stop     : chain advanced $h_stall_a -> $h_stall_b with active node-$target_idx stopped"
  else
    echo "  active-member stop     : chain stalled at $h_stall_a with node-$target_idx stopped, resumed to $h_resume after restart"
  fi
  echo
  echo "PASS: every node installed a $((NODE_COUNT + 1))-member validator set decoded from ValidatorRegistry"
  echo "      while only $NODE_COUNT members were online, kept committing, and installed the $NODE_COUNT-member"
  echo "      set after requestExit()/exitsAtEpoch; active members 1..$((NODE_COUNT - 1)) then installed the"
  echo "      $((NODE_COUNT - 1))-member set after slash()/exitsAtEpoch removed previously voting node-$target_idx,"
  echo "      and the remaining active members kept producing with the excluded node offline."
  if [[ "$tolerate_active_loss" == "1" ]]; then
    echo "      With $NODE_COUNT equal-stake members (quorum >2/3), the active-member stop test shows the"
    echo "      $((NODE_COUNT - 1)) remaining members kept producing without node-$target_idx."
  fi
  echo
  if [[ "$tolerate_active_loss" == "1" ]]; then
    echo "NOT proven here: network partition (the stopped node was crash-stopped, not isolated), Byzantine"
    echo "      equivocation, losing more than one active member, automatic catch-up/resync of a restarted"
    echo "      node that fell behind across an epoch boundary (the restart check only confirms its"
    echo "      processes and chain data return; the stopped node's log is not required for the later"
    echo "      slashed set), multi-machine topology, physical key custody, third-party audit, or a"
    echo "      public-network 50,000-block epoch."
  else
    echo "NOT proven here: tolerating the loss of a currently active member of a >2/3 quorum, third-party"
    echo "      audit, multi-machine topology, physical key custody, or a public-network 50,000-block epoch."
  fi
}

cmd_status() {
  echo "registry: $(cat "$(registry_file)" 2>/dev/null || echo '(not deployed)')"
  echo "block:    $(block_number || echo '(RPC down)')"
  env DEVNET_DIR="$DEVNET_DIR" RPC_ADDR="$RPC_ADDR" RPC_PORT="$RPC_PORT" \
    NODE_COUNT="$NODE_COUNT" BASE_P2P_PORT="$BASE_P2P_PORT" CHAIN_ID="$CHAIN_ID" \
    "$MULTI_SH" status
}

case "${1:-}" in
  deploy) cmd_deploy ;;
  attach) cmd_attach ;;
  verify) cmd_verify ;;
  run)    cmd_deploy; cmd_attach; cmd_verify ;;
  status) cmd_status ;;
  *) sed -n '2,34p' "${BASH_SOURCE[0]}" | sed 's/^# \?//'; exit 2 ;;
esac
