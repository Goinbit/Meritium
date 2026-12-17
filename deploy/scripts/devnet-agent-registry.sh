#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# M-13 option D: deploy AgentRegistry to the genesis-frozen protocol address
# and read it back through the 0x0101 precompile on a running devnet.
#
# What this proves on a real chain (not a C++ unit test with a map reader):
#   1. AgentRegistry bytecode lands at AGENT_REGISTRY_ADDRESS
#      (0x663F3ad617193148711d28f5334eE4Ed07016602) from Anvil key #2 nonce 0.
#   2. registerAgent(agentId) with the 500 MTC Tier-1 stake stores the Agent.
#   3. eth_call to 0x0101 — which now takes the storage-backed path because
#      the registry has code — returns agentId / wallet / tier 1 / reputation
#      500 and verifyAgent == true; unregistered lookups stay zero.
#   4. setReputationWriter(deployer) + setReputation(agentId, 750) (the M-13b
#      write-through target) is visible at 0x0101 without a restart or a
#      0x1004 transaction.
#   5. restart mode stops and starts the devnet, then re-runs (3)+(4) so the
#      registry storage read proves persisted chain state, not process memory.
#
# Prereq: devnet.sh up already running; forge artifacts buildable in
# contracts/. Uses only public Foundry Anvil test keys (see
# deploy/config/devnet/README.md); never a secret.
#
#   ./deploy/scripts/devnet-agent-registry.sh run      # deploy + write + assert
#   ./deploy/scripts/devnet-agent-registry.sh verify   # assert current state
#   ./deploy/scripts/devnet-agent-registry.sh restart  # down/up then verify
# -----------------------------------------------------------------------------
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DEVNET_DIR="${DEVNET_DIR:-$HOME/.meritium/devnet}"
RPC_ADDR="${RPC_ADDR:-127.0.0.1}"
RPC_PORT="${RPC_PORT:-8545}"
RPC="http://${RPC_ADDR}:${RPC_PORT}"
DEVNET_SH="$ROOT/deploy/scripts/devnet.sh"

# Anvil key #2 (public Foundry development key). Funded in the C++ devnet
# genesis alloc. Not the system sender (key #0) and not the ValidatorRegistry
# deployer (key #1); see deploy/config/devnet/README.md.
DEPLOYER_KEY_FILE="$ROOT/deploy/config/devnet/agent-registry-deployer.key"
DEPLOYER="0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC"

# Genesis-frozen protocol constant; mirror of AGENT_REGISTRY_ADDRESS in
# monad-fork/monad/category/execution/ethereum/precompiles_agent.hpp.
AGENT_REGISTRY="0x663F3ad617193148711d28f5334eE4Ed07016602"

# Deterministic agentId in a fresh namespace:
#   cast keccak "meritium-devnet-agent-registry-e2e"
AGENT_ID="0xaeb5351945f02c78ef8b377ffc003002e242c72de0bf033636930fdf1f06c0d5"
REGISTER_STAKE_WEI="${REGISTER_STAKE_WEI:-500000000000000000000}"   # TIER1_STAKE = 500 MTC
INITIAL_REPUTATION=500
SYNCED_REPUTATION=750

# >= monad-tfm MIN_BASE_FEE (100 gwei); 2x so a small base-fee drift cannot
# fail the tx as "fee too low".
GAS_PRICE="${GAS_PRICE:-200000000000}"

log()  { printf '[agent-registry] %s\n' "$*"; }
die()  { printf '[agent-registry] ERROR: %s\n' "$*" >&2; exit 1; }

require_tools() {
  for tool in cast forge curl python3; do
    command -v "$tool" >/dev/null 2>&1 || die "$tool is required (install foundry: https://getfoundry.sh)"
  done
  [[ -f "$DEPLOYER_KEY_FILE" ]] || die "missing $DEPLOYER_KEY_FILE"
  cast nonce --rpc-url "$RPC" "$DEPLOYER" >/dev/null 2>&1 \
    || die "RPC unavailable at $RPC — is the devnet up?"
}

account_nonce() {
  cast nonce --rpc-url "$RPC" "$DEPLOYER" \
    | python3 -c 'import sys; print(int(sys.stdin.read().strip(), 0))'
}

wait_nonce() {
  local want="$1" deadline=$(( $(date +%s) + 120 )) got=""
  while [[ $(date +%s) -lt $deadline ]]; do
    got="$(account_nonce 2>/dev/null || true)"
    if [[ -n "$got" && "$got" -ge "$want" ]]; then return 0; fi
    sleep 2
  done
  die "deployer nonce did not reach $want (stuck at ${got:-unreadable})"
}

send_tx() {
  # send_tx <nonce> <gas-limit> <calldata args...>
  local nonce="$1" gas_limit="$2"; shift 2
  local out
  if ! out="$(cast send --rpc-url "$RPC" \
      --private-key "$(cat "$DEPLOYER_KEY_FILE")" \
      --nonce "$nonce" --gas-limit "$gas_limit" \
      --gas-price "$GAS_PRICE" --priority-gas-price 0 \
      --async "$@" 2>&1)"; then
    die "tx submission failed (nonce $nonce): $out"
  fi
  printf '%s\n' "$out"
  wait_nonce $((nonce + 1))
}

registry_code() {
  cast code --rpc-url "$RPC" "$AGENT_REGISTRY" 2>/dev/null || true
}

wait_registry_code() {
  local deadline=$(( $(date +%s) + 120 )) code=""
  while [[ $(date +%s) -lt $deadline ]]; do
    code="$(registry_code)"
    if [[ -n "$code" && "$code" != "0x" ]]; then return 0; fi
    sleep 2
  done
  die "no bytecode at $AGENT_REGISTRY after 120s — deployment did not land"
}

is_registered_contract() {
  cast call --rpc-url "$RPC" "$AGENT_REGISTRY" \
      'isRegistered(bytes32)(bool)' "$AGENT_ID" 2>/dev/null \
    | tr -d '[:space:]' || true
}

is_reputation_writer_contract() {
  cast call --rpc-url "$RPC" "$AGENT_REGISTRY" \
      'isReputationWriter(address)(bool)' "$DEPLOYER" 2>/dev/null \
    | tr -d '[:space:]' || true
}

assert_precompile() {
  # assert_precompile <stage> <expected-reputation>
  local stage="$1" expected_rep="$2"
  python3 - "$RPC" "$DEPLOYER" "$AGENT_ID" "$stage" "$expected_rep" <<'PY'
import json
import sys
import urllib.request

rpc, wallet, agent_id, stage, expected_rep = (
    sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4], int(sys.argv[5]))
PRECOMPILE = "0x" + "0" * 37 + "101"          # 0x0000…0101 (40 hex digits)
# Anvil key #1, funded in genesis. Same eth_call shape the M-08 script proved
# through monad-rpc: `from`, EIP-1559 fee, BOTH input and data, chainId 0x0.
CALL_FROM = "0x70997970c51812dc3a010c7d01b50e0d17dc79c8"
FEE = hex(200_000_000_000)
ZERO_WORD = "0x" + "00" * 32

# Anvil key #3 (funded in alloc, no Agent registered on this devnet) and an
# unused agentId, used for negative lookups.
UNREGISTERED_WALLET = "0x90f79bf6eb2c4f870365e785982e1f101e93b906"
UNREGISTERED_ID = "0x" + "00" * 31 + "aa"

# Recompute selectors from the ABI signatures? Python has no stdlib keccak;
# these are pinned by `cast sig` in the repo docs and cross-checked by the
# C++ test's independent keccak computation.
SEL_VERIFY = "d7f64027"
SEL_AGENT_ID = "042324b6"
SEL_WALLET = "789d392a"
SEL_IS_REGISTERED = "27258b22"
SEL_TIER = "f31ec6c1"
SEL_REPUTATION = "d14519d2"


def word_int(n):
    return "0x" + format(n, "064x")


def word_addr(a):
    return "0x" + "0" * 24 + a[2:].lower()


def word_bytes32(b):
    return "0x" + b[2:].lower()


def rpc_call(method, params):
    body = json.dumps(
        {"jsonrpc": "2.0", "method": method, "params": params, "id": 1}
    ).encode()
    req = urllib.request.Request(
        rpc, data=body, headers={"Content-Type": "application/json"}
    )
    with urllib.request.urlopen(req, timeout=20) as response:
        return json.load(response)


def eth_call(selector, words):
    cd = selector + words
    tx = {
        "from": CALL_FROM,
        "to": PRECOMPILE,
        "maxFeePerGas": FEE,
        "input": "0x" + cd,
        "data": "0x" + cd,
        "chainId": "0x0",
    }
    return rpc_call("eth_call", [tx, "latest"])


agent_word = word_bytes32(agent_id)
wallet_word = word_addr(wallet)
wallet_arg = wallet_word[2:]                # no 0x: appended after selector
unregistered_arg = word_addr(UNREGISTERED_WALLET)[2:]
agent_arg = agent_word[2:]
unregistered_id_arg = UNREGISTERED_ID[2:]

IDENTITY = [
    ("verifyAgent(agentId,wallet)", SEL_VERIFY, agent_arg + wallet_arg,
     word_int(1)),
    ("verifyAgent(agentId,other wallet)", SEL_VERIFY,
     agent_arg + unregistered_arg, word_int(0)),
    ("getAgentId(wallet)", SEL_AGENT_ID, wallet_arg, agent_word),
    ("getWallet(agentId)", SEL_WALLET, agent_arg, wallet_word),
    ("isRegistered(agentId)", SEL_IS_REGISTERED, agent_arg, word_int(1)),
    ("getAgentTier(agentId)", SEL_TIER, agent_arg, word_int(1)),
]
NEGATIVES = [
    ("verifyAgent(unregisteredId,otherWallet)", SEL_VERIFY,
     unregistered_id_arg + unregistered_arg, ZERO_WORD),
    ("getAgentId(other wallet)", SEL_AGENT_ID, unregistered_arg, ZERO_WORD),
    ("getWallet(unregisteredId)", SEL_WALLET, unregistered_id_arg, ZERO_WORD),
    ("isRegistered(unregisteredId)", SEL_IS_REGISTERED,
     unregistered_id_arg, ZERO_WORD),
    ("getAgentTier(unregisteredId)", SEL_TIER,
     unregistered_id_arg, ZERO_WORD),
    ("getReputation(unregisteredId)", SEL_REPUTATION,
     unregistered_id_arg, ZERO_WORD),
]

cases = IDENTITY + [
    ("getReputation(agentId)", SEL_REPUTATION, agent_arg,
     word_int(expected_rep)),
] + NEGATIVES

failures = []
print(f"0x0101 precompile at {PRECOMPILE} ({stage}, expected reputation={expected_rep})")
for label, selector, args, expected in cases:
    response = eth_call(selector, args)
    if "error" in response:
        actual = f"ERROR: {response['error'].get('message', response['error'])}"
        ok = False
    else:
        actual = (response.get("result") or "").lower()
        ok = actual == expected
    print(f"  {label:42} {str(actual)[:70]:70} {'OK' if ok else 'MISMATCH'}")
    if not ok:
        failures.append(f"{label}: got {actual!r}, expected {expected!r}")

# Unknown selector must fail rather than return a zero word (the M-09 shape).
bogus = eth_call("85504c3f", agent_arg + wallet_arg)
bogus_ok = "error" in bogus or (bogus.get("result") in (None, "", "0x"))
print(f"  {'unknown selector rejected':42} {'OK' if bogus_ok else 'MISMATCH'}")
if not bogus_ok:
    failures.append(f"unknown selector returned {bogus!r}")

if failures:
    print("\nFAIL:")
    for failure in failures:
        print("  " + failure)
    raise SystemExit(1)
print(f"PASS: {len(cases)} 0x0101 assertions ({stage}); unregistered lookups are zero")
PY
}

cmd_run() {
  require_tools

  log "building contracts (forge build)"
  (cd "$ROOT/contracts" && forge build) >&2

  local artifact="$ROOT/contracts/out/AgentRegistry.sol/AgentRegistry.json"
  [[ -f "$artifact" ]] || die "forge build did not produce $artifact"

  local nonce code bytecode address
  nonce="$(account_nonce)"
  code="$(registry_code)"

  if [[ -n "$code" && "$code" != "0x" ]]; then
    log "AgentRegistry already has code at $AGENT_REGISTRY (${#code} hex chars)"
  else
    bytecode="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["bytecode"]["object"])' "$artifact")"
    bytecode="${bytecode#0x}"
    [[ "$bytecode" =~ ^[0-9a-fA-F]+$ ]] || die "artifact bytecode is not hex: ${bytecode:0:40}"
    [[ "$bytecode" != *__* ]] || die "artifact has unlinked library placeholders"

    # The precompile reads a genesis-frozen address, so the deploy MUST be the
    # CREATE result of key #2 at its current nonce. On a fresh devnet that is
    # nonce 0 -> 0x663F…6602; any other nonce means a tx already advanced this
    # key, and deploying elsewhere would be invisible to 0x0101.
    address="$(cast compute-address --nonce "$nonce" "$DEPLOYER" | awk '{print $NF}')"
    if [[ "${address,,}" != "${AGENT_REGISTRY,,}" ]]; then
      die "deployer nonce is $nonce: CREATE address would be $address, not the frozen $AGENT_REGISTRY. A fresh devnet is required (devnet.sh reset)."
    fi
    log "deploying AgentRegistry() from $DEPLOYER nonce $nonce -> $address"

    local out
    if ! out="$(cast send --rpc-url "$RPC" \
        --private-key "$(cat "$DEPLOYER_KEY_FILE")" \
        --nonce "$nonce" --gas-limit 5000000 \
        --gas-price "$GAS_PRICE" --priority-gas-price 0 \
        --async --create "$bytecode" 2>&1)"; then
      die "deployment submission failed: $out"
    fi
    log "deployment tx $out; waiting for code at $AGENT_REGISTRY"
    wait_registry_code
    wait_nonce $((nonce + 1))
    nonce=$((nonce + 1))
  fi

  if [[ "$(is_registered_contract)" == "true" ]]; then
    log "agent $AGENT_ID already registered"
  else
    log "registerAgent($AGENT_ID) with stake $REGISTER_STAKE_WEI wei (Tier 1)"
    local tx
    tx="$(send_tx "$nonce" 1000000 --value "$REGISTER_STAKE_WEI" \
        "$AGENT_REGISTRY" 'registerAgent(bytes32)' "$AGENT_ID")"
    log "registerAgent tx: $tx"
    nonce=$((nonce + 1))
  fi

  assert_precompile "after registerAgent" "$INITIAL_REPUTATION"

  if [[ "$(is_reputation_writer_contract)" == "true" ]]; then
    log "$DEPLOYER already authorized as reputation writer"
  else
    log "setReputationWriter($DEPLOYER, true)"
    local tx
    tx="$(send_tx "$nonce" 500000 \
        "$AGENT_REGISTRY" 'setReputationWriter(address,bool)' "$DEPLOYER" true)"
    log "setReputationWriter tx: $tx"
    nonce=$((nonce + 1))
    [[ "$(is_reputation_writer_contract)" == "true" ]] \
      || die "isReputationWriter($DEPLOYER) is still false"
  fi

  log "setReputation($AGENT_ID, $SYNCED_REPUTATION) — M-13b write-through target"
  local tx
  tx="$(send_tx "$nonce" 500000 \
      "$AGENT_REGISTRY" 'setReputation(bytes32,uint256)' \
      "$AGENT_ID" "$SYNCED_REPUTATION")"
  log "setReputation tx: $tx"

  assert_precompile "after setReputation" "$SYNCED_REPUTATION"

  echo
  echo "agent registry"
  echo "  AgentRegistry address : $AGENT_REGISTRY"
  echo "  deployer / wallet     : $DEPLOYER (Anvil key #2)"
  echo "  agentId               : $AGENT_ID"
  echo "  tier / reputation     : 1 / $SYNCED_REPUTATION (initial was $INITIAL_REPUTATION)"
  echo
  echo "PASS: AgentRegistry was deployed to the frozen address, registerAgent"
  echo "      and setReputation wrote contract storage, and the 0x0101"
  echo "      precompile read those writes back over raw eth_call."
}

cmd_verify() {
  require_tools
  local code
  code="$(registry_code)"
  [[ -n "$code" && "$code" != "0x" ]] \
    || die "no AgentRegistry bytecode at $AGENT_REGISTRY — run '$0 run' first"
  [[ "$(is_registered_contract)" == "true" ]] \
    || die "AgentRegistry.isRegistered($AGENT_ID) is not true"
  assert_precompile "verify" "$SYNCED_REPUTATION"
}

cmd_restart() {
  require_tools
  log "restarting the devnet (chain data is kept)"
  "$DEVNET_SH" down
  "$DEVNET_SH" up
  cmd_verify
  log "PASS: the registered Agent and its reputation survived a node restart"
}

case "${1:-}" in
  run)     cmd_run ;;
  verify)  cmd_verify ;;
  restart) cmd_restart ;;
  *)
    sed -n '2,25p' "${BASH_SOURCE[0]}" | sed 's/^# \?//'
    exit 2
    ;;
esac
