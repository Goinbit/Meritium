#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Deploy ValidatorRegistry to the running devnet, point the node at it, and
# prove an epoch boundary takes the validator set from the contract.
#
# This is the second half of M-06. The plain `devnet.sh verify-epoch` proves the
# boundary machinery runs, but its validator set is served by the boot-time
# validators.toml fallback because no registry is deployed. That leaves the
# actual C4 path — decode the Solidity storage layout, build the set, hand it to
# BFT — unexecuted on a chain. This script executes it.
#
# Nothing here is usable on a real network: it uses public Foundry Anvil
# development keys and the public upstream validator fixture. The deployer key
# is a second file next to the system-sender key because monad-eth-txpool
# rejects any user tx signed by the system sender; see
# deploy/config/devnet/README.md. Neither key is a secret on this devnet.
#
# Prereqs: `cast` + `forge` (foundry), a running `devnet.sh up`, and validator
# artifacts built by `forge build` in contracts/.
#
#   ./deploy/scripts/devnet-registry.sh run     # deploy + attach + verify
#   ./deploy/scripts/devnet-registry.sh status  # show what was deployed
# -----------------------------------------------------------------------------
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DEVNET_DIR="${DEVNET_DIR:-$HOME/.meritium/devnet}"
RPC_ADDR="${RPC_ADDR:-127.0.0.1}"
RPC_PORT="${RPC_PORT:-8545}"
RPC="http://${RPC_ADDR}:${RPC_PORT}"
DEVNET_SH="$ROOT/deploy/scripts/devnet.sh"

# The deployer is Anvil key #1, also funded in the C++ genesis alloc. It must
# NOT be key #0: monad-eth-txpool rejects every user transaction whose signer is
# the system sender (`InvalidSignature`), and key #0 is that sender. Both keys
# are public Foundry development keys, already printed by `anvil` on every
# start; see deploy/config/devnet/README.md. This key is unused by the chain,
# so its nonce cannot race the six system txs signed by key #0 per block.
DEPLOYER_KEY_FILE="$ROOT/deploy/config/devnet/registry-deployer.key"
DEPLOYER="0x70997970C51812dc3A010C7d01b50e0d17dc79C8"
# Normally 0. Kept as a knob for the rare case where a prior submission from
# this key is still in flight when the script restarts.
NONCE_OFFSET="${NONCE_OFFSET:-0}"

# MIN_STAKE in ValidatorRegistry.sol. Paying it is what makes snapshot()
# report the validator as active at the next epoch.
REGISTER_STAKE="${REGISTER_STAKE:-5000ether}"
IP_PORT="${IP_PORT:-127.0.0.1:8000}"
# monad-tfm::base_fee::MIN_BASE_FEE is 100 gwei and PoolTx::validate rejects
# anything below it before looking at the chain's actual base fee. Use 2x so a
# small base-fee drift cannot turn into "Transaction fee too low" again.
GAS_PRICE="${GAS_PRICE:-200000000000}"

log()  { printf '[registry] %s\n' "$*"; }
warn() { printf '[registry] WARNING: %s\n' "$*" >&2; }
die()  { printf '[registry] ERROR: %s\n' "$*" >&2; exit 1; }

registry_file() { printf '%s/config/validator-registry-address' "$DEVNET_DIR"; }
node_log()      { printf '%s/logs/monad-node.log' "$DEVNET_DIR"; }
epoch_length() {
  python3 -c 'import sys,tomllib
print(tomllib.load(open(sys.argv[1], "rb"))["epoch_length"])' \
    "$ROOT/deploy/config/devnet/chain-config.override.toml"
}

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

require_tools() {
  for tool in cast forge curl python3; do
    command -v "$tool" >/dev/null 2>&1 || die "$tool is required (install foundry: https://getfoundry.sh)"
  done
  [[ -f "$DEPLOYER_KEY_FILE" ]] || die "missing $DEPLOYER_KEY_FILE"
  [[ -f "$DEVNET_DIR/config/validators.toml" ]] || die "no devnet config in $DEVNET_DIR — run devnet.sh up first"
  local h
  h="$(block_number)"
  [[ -n "$h" ]] || die "RPC unavailable at $RPC — is the devnet up?"
}

fixture_keys() {
  python3 - "$DEVNET_DIR/config/validators.toml" "$DEVNET_DIR/config/node.toml" <<'PY'
import sys, tomllib
vals = tomllib.load(open(sys.argv[1], "rb"))
nodes = tomllib.load(open(sys.argv[2], "rb"))
v = vals["validator_sets"][0]["validators"][0]
secp = v["node_id"]
bls = v["cert_pubkey"]
# node.toml puts this under [peer_discovery], not at the top level. Monad's
# NameRecord signature is 65 bytes (r||s||v) while ValidatorRegistry requires
# exactly 64 (r||s) — BFT never verifies it, the oracle only checks the length,
# so dropping the recovery byte is enough for this fixture.
sig = nodes["peer_discovery"]["self_name_record_sig"]
sig = sig[2:] if sig.startswith("0x") else sig
if len(sig) != 130:
    raise SystemExit(f"fixture name record sig is {len(sig)//2} bytes, expected 65")
sig = "0x" + sig[:128]
for name, value, size in (("secp", secp, 33), ("bls", bls, 48), ("sig", sig, 64)):
    raw = value[2:] if value.startswith("0x") else value
    if len(raw) != size * 2:
        raise SystemExit(f"{name} is {len(raw)//2} bytes, expected {size}: {value[:20]}…")
    print(value)
PY
}

cmd_deploy() {
  require_tools

  log "building contracts (forge build)"
  (cd "$ROOT/contracts" && forge build) >&2

  local artifact="$ROOT/contracts/out/ValidatorRegistry.sol/ValidatorRegistry.json"
  [[ -f "$artifact" ]] || die "forge build did not produce $artifact"

  local epoch bytecode constructor nonce address tx deadline
  epoch="$(epoch_length)"
  bytecode="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["bytecode"]["object"])' "$artifact")"
  constructor="$(cast abi-encode 'constructor(uint256,address)' "$epoch" "$DEPLOYER")"
  # Both cast commands print 0x-prefixed hex; keep exactly one prefix.
  constructor="${constructor#0x}"

  nonce="$(cast nonce --rpc-url "$RPC" "$DEPLOYER" \
    | python3 -c 'import sys;print(int(sys.stdin.read().strip(), 0))')"
  nonce=$(( nonce + NONCE_OFFSET ))
  # CREATE's address is deterministic from (sender, nonce). Computing it here
  # avoids parsing `cast send --json`: that receipt has to satisfy cast's typed
  # deserializer, which is stricter than monad-rpc's JSON and was the first
  # thing that broke in CI. `--async` likewise avoids waiting on a receipt: on
  # this chain execution trails inclusion by a few blocks.
  address="$(cast compute-address --nonce "$nonce" "$DEPLOYER" | awk '{print $NF}')"
  [[ "$address" =~ ^0x[0-9a-fA-F]{40}$ ]] || die "bad computed contract address: '$address'"
  log "deploying ValidatorRegistry(epoch_length=$epoch, slashManager=$DEPLOYER) at nonce $nonce -> $address"

  if ! tx="$(cast send --rpc-url "$RPC" \
      --private-key "$(cat "$DEPLOYER_KEY_FILE")" \
      --nonce "$nonce" --gas-limit 5000000 --gas-price "$GAS_PRICE" --priority-gas-price 0 \
      --async --create "${bytecode}${constructor}" 2>&1)"; then
    die "deployment submission failed: $tx"
  fi
  log "deployment tx $tx; waiting for code at $address"

  deadline=$(( $(date +%s) + 120 ))
  while [[ $(date +%s) -lt $deadline ]]; do
    local code
    code="$(cast code --rpc-url "$RPC" "$address" 2>/dev/null || true)"
    [[ "$code" != "0x" && -n "$code" ]] && break
    sleep 2
  done
  [[ "$code" != "0x" && -n "$code" ]] \
    || die "no code at $address after $tx — deployment did not land"
  log "deployed (code ${#code} hex chars)"

  printf '%s\n' "$address" > "$(registry_file)"
  chmod 600 "$(registry_file)"

  local secp bls sig line
  local -a keys=()
  while IFS= read -r line; do keys+=("$line"); done < <(fixture_keys)
  [[ ${#keys[@]} -eq 3 ]] || die "could not read the fixture secp/BLS/name-record keys"
  secp="${keys[0]}"; bls="${keys[1]}"; sig="${keys[2]}"

  log "registering the fixture validator (secp 33 bytes, BLS 48 bytes, MIN_STAKE)"
  if ! tx="$(cast send --rpc-url "$RPC" \
      --private-key "$(cat "$DEPLOYER_KEY_FILE")" \
      --nonce "$((nonce + 1))" --gas-limit 2000000 --gas-price "$GAS_PRICE" --priority-gas-price 0 \
      --value "$REGISTER_STAKE" --async \
      "$address" 'register(bytes,bytes,bytes,string)' "$secp" "$bls" "$sig" "$IP_PORT" 2>&1)"; then
    die "registration submission failed: $tx"
  fi
  log "registration tx $tx; waiting for activeOperators[0] == $DEPLOYER"

  deadline=$(( $(date +%s) + 120 ))
  while [[ $(date +%s) -lt $deadline ]]; do
    local op
    op="$(cast call --rpc-url "$RPC" "$address" 'activeOperators(uint256)(address)' 0 2>/dev/null || true)"
    if printf '%s' "$op" | grep -qiFx "$DEPLOYER"; then break; fi
    sleep 2
  done
  if ! printf '%s' "${op:-}" | grep -qiFx "$DEPLOYER"; then
    die "activeOperators[0] is '${op:-empty}', expected $DEPLOYER after $tx"
  fi

  # Informational only. The real proof is the oracle decoding the contract's
  # storage at an epoch boundary; if this node's RPC cannot serve eth_call with
  # cast's decode strictness, that must not mask the actual test.
  local snapshot
  snapshot="$(cast call --rpc-url "$RPC" "$address" \
      'snapshot()(bytes[],bytes[],uint128[],string[])' 2>/dev/null || true)"
  log "snapshot() raw response: ${snapshot:0:66}"

  echo "address=$address"
  echo "epoch_length=$epoch"
  echo "secp_pubkey=$secp"
}

cmd_attach() {
  require_tools
  local address
  address="$(cat "$(registry_file)" 2>/dev/null || true)"
  [[ "$address" =~ ^0x[0-9a-fA-F]{40}$ ]] || die "no registry address in $(registry_file) — run '$0 deploy' first"

  python3 - "$DEVNET_DIR/config/node.toml" "$address" <<'PY'
import re, sys
path, address = sys.argv[1:]
s = open(path).read()
if "[meritium]" not in s:
    raise SystemExit("node.toml has no [meritium] section — devnet.sh up should have added it")
if re.search(r'(?m)^validator_registry_address\s*=', s):
    s = re.sub(r'(?m)^validator_registry_address\s*=.*$',
               f'validator_registry_address = "{address}"', s, count=1)
else:
    s = s.replace("[meritium]\n",
                  f'[meritium]\nvalidator_registry_address = "{address}"\n', 1)
open(path, "w").write(s)
print(f"validator_registry_address = {address}")
PY

  log "restarting the node with the registry address (chain data is kept)"
  "$DEVNET_SH" down
  "$DEVNET_SH" up

  grep -q 'sourcing BFT validator sets from on-chain ValidatorRegistry' "$(node_log)" \
    || die "node did not log that it is sourcing validator sets from the registry"
  log "node is sourcing validator sets from $address"
}

cmd_verify() {
  require_tools
  local address h wanted deadline reads
  address="$(cat "$(registry_file)" 2>/dev/null || true)"
  [[ "$address" =~ ^0x[0-9a-fA-F]{40}$ ]] || die "no registry address in $(registry_file) — run '$0 deploy' first"

  # The boundary block is committed before the valset reader can read it (it
  # waits for finality), so poll for the oracle line itself rather than for a
  # guessed height. A fixed height made devnet.sh verify-epoch flaky once
  # already (run 48449423695); this path must not repeat it.
  deadline=$(( $(date +%s) + 300 ))
  node_log_file="$(node_log)"
  log "waiting for a registry-sourced valset read (from block ${h:-unknown})"
  while [[ $(date +%s) -lt $deadline ]]; do
    h="$(block_number)"
    reads="$(grep -c 'valset sourced from C4 oracle (option B)' "$node_log_file" 2>/dev/null || true)"
    [[ "${reads:-0}" -ge 1 ]] && break
    sleep 2
  done
  [[ "${reads:-0}" -ge 1 ]] || {
    echo "--- last 40 lines of monad-node.log ---" >&2
    tail -n 40 "$node_log_file" >&2 || true
    die "no C4 oracle valset read in the node log after block ${h:-unknown}"
  }
  if grep -q 'valset_len=0' "$node_log_file"; then
    die "the oracle returned an empty set — that is the EmptyValidatorSet path"
  fi

  # Emission must stay exact across the registry-sourced boundary too.
  "$DEVNET_SH" verify

  echo
  echo "epoch boundary with on-chain registry"
  echo "  registry           : $address"
  echo "  block height       : $h"
  echo "  oracle valset reads: $reads (valset came from ValidatorRegistry storage)"
  echo
  echo "PASS: an epoch boundary fetched the validator set from the deployed"
  echo "      ValidatorRegistry on a real chain, installed it into BFT, and the"
  echo "      chain kept producing blocks with the exact emission equality."
}

case "${1:-}" in
  deploy)  cmd_deploy ;;
  attach)  cmd_attach ;;
  verify)  cmd_verify ;;
  run)     cmd_deploy; cmd_attach; cmd_verify ;;
  status)
    echo "registry: $(cat "$(registry_file)" 2>/dev/null || echo '(not deployed)')"
    echo "block:    $(block_number || echo '(RPC down)')"
    "$DEVNET_SH" status
    ;;
  *) sed -n '2,26p' "${BASH_SOURCE[0]}" | sed 's/^# \?//'; exit 2 ;;
esac
