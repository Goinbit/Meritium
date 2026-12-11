#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# M-08, EVM-level: call the Meritium Agent precompile at 0x0101 through
# monad-rpc on a running devnet and assert the exact return bytes.
#
# Why this exists: everything before this was either a C++ unit test that
# built its own calldata from the same constants (self-attesting, and it is
# exactly how M-09's fabricated selectors stayed green for months), or a doc
# containing an unexecuted `cast call`. This sends raw eth_call JSON-RPC to the
# node over the wire, so it exercises the real binary: RPC chain-id routing →
# monad_eth_call FFI → libmonad_execution.so → precompile dispatch at 0x0101 →
# block-scoped AgentStateTable → ABI encode of the answer.
#
# On a fresh devnet nothing emits 0x1004 (AgentRegistrationCall), so every
# lookup must return the 32-byte zero word. A fabricated selector from M-09
# must NOT return the zero word — it falls into the precompile's default gas
# branch and fails. Both directions are asserted.
#
# Prereq: `deploy/scripts/devnet.sh up` already running. No foundry needed.
# -----------------------------------------------------------------------------
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
RPC_ADDR="${RPC_ADDR:-127.0.0.1}"
RPC_PORT="${RPC_PORT:-8545}"
RPC="http://${RPC_ADDR}:${RPC_PORT}"
DEVNET_CHAIN_ID=20260402

python3 - "$RPC" "$DEVNET_CHAIN_ID" <<'PY'
import json
import sys
import urllib.request

rpc, expected_chain_id = sys.argv[1], int(sys.argv[2])
PRECOMPILE = "0x" + "0" * 39 + "101"          # 0x0000…0101
FROM = "0x70997970c51812dc3a010c7d01b50e0d17dc79c8"  # Anvil #1, funded in genesis
GAS_PRICE = hex(200_000_000_000)              # >= monad_tfm MIN_BASE_FEE (100 gwei)
GAS = hex(100_000)
ZERO_WORD = "0x" + "00" * 32

WALLET_WORD = "0" * 24 + FROM[2:]             # standard right-aligned ABI address
ZERO_32 = "0" * 64


def call(method, params):
    body = json.dumps({
        "jsonrpc": "2.0", "method": method, "params": params, "id": 1,
    }).encode()
    req = urllib.request.Request(
        rpc, data=body, headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=20) as response:
        return json.load(response)


chain = call("eth_chainId", [])
if "error" in chain:
    raise SystemExit(f"eth_chainId error: {chain['error']}")
got_chain = int(chain["result"], 16)
if got_chain != expected_chain_id:
    raise SystemExit(
        f"chain id is {got_chain}, expected {expected_chain_id} — "
        "this check is only valid against the devnet fork")

# Discover which eth_call parameter shape this monad-rpc revision accepts.
# `MonadEthCallParams` has `transaction`, `block` and a defaulted third field;
# whether a 2-element tuple is enough depends on the #[rpc] macro. Probing once
# is more robust than hard-coding a shape that changes between revisions.
PROBE_DATA = "0x042324b6" + WALLET_WORD       # getAgentId(address)


def tx_template(data_field, fee_fields):
    tx = {
        "from": FROM,
        "to": PRECOMPILE,
        data_field: "0x" + data_field_value[0],
        "gas": GAS,
    }
    tx.update(fee_fields)
    return tx


data_field_value = [PROBE_DATA[2:]]
PROBE_VARIANTS = []
for field in ("input", "data"):
    for fees in (
        {"gasPrice": GAS_PRICE},
        {"maxFeePerGas": GAS_PRICE, "maxPriorityFeePerGas": "0x0"},
        {},
    ):
        tx = tx_template(field, fees)
        for params in ([tx, "latest"], [tx, "latest", {}], [tx]):
            PROBE_VARIANTS.append((field, json.dumps(fees, sort_keys=True), len(params), params))

# Also try a JSON-RPC object for params (monad-rpc takes params as RawValue).
PROBE_OBJECT = {"transaction": json.loads(json.dumps(tx_template("input", {"gasPrice": GAS_PRICE}))), "block": "latest"}
PROBE_VARIANTS.append(("object-params", '{"gasPrice": "' + GAS_PRICE + '"}', 0, PROBE_OBJECT))

probe_errors = []
template = None
for field, fee_name, nparams, params in PROBE_VARIANTS:
    response = call("eth_call", params)
    if "error" not in response and response.get("result") is not None:
        template = (field, fee_name, nparams)
        print(f"eth_call shape: data_field={field} fees={fee_name} params={nparams}")
        break
    probe_errors.append(
        f"{field}/{fee_name}/{nparams}params: {json.dumps(response)[:500]}")
if template is None:
    print("No accepted eth_call shape. Tried:")
    for e in probe_errors:
        print("  " + e)
    raise SystemExit(1)

field, _fee_name, nparams = template


def eth_call(calldata):
    tx = {
        "from": FROM,
        "to": PRECOMPILE,
        field: "0x" + calldata,
        "gas": GAS,
    }
    if field == "input":
        # Both fields are accepted by CallInput, but TryFrom only reads `input`.
        pass
    # Reuse the exact fee fields that the probe found acceptable.
    fee_fields = json.loads(_fee_name) if _fee_name != "{}" else {}
    tx.update(fee_fields)
    if nparams == 3:
        params = [tx, "latest", {}]
    elif nparams == 2:
        params = [tx, "latest"]
    elif nparams == 1:
        params = [tx]
    else:
        params = {"transaction": tx, "block": "latest"}
    return call("eth_call", params)


# (label, selector, calldata words after the selector, expected == zero word)
CASES = [
    ("verifyAgent(bytes32,address)", "d7f64027", ZERO_32 + WALLET_WORD, True),
    ("getAgentId(address)",          "042324b6", WALLET_WORD,          True),
    ("getWallet(bytes32)",           "789d392a", ZERO_32,              True),
    ("isRegistered(bytes32)",        "27258b22", ZERO_32,              True),
    ("getAgentTier(bytes32)",        "f31ec6c1", ZERO_32,              True),
    ("getReputation(bytes32)",       "d14519d2", ZERO_32,              True),
    # M-09 regression: this used to be the fabricated verifyAgent selector.
    ("M-09 fake verifyAgent selector", "85504c3f", ZERO_32 + WALLET_WORD, False),
]

failures = []
print(f"Agent precompile at {PRECOMPILE}, chain id {got_chain}")
print(f"  {'case':34} {'result':>66}  {'expected':>12}")
for label, selector, words, want_zero in CASES:
    response = eth_call(selector + words)
    if "error" in response:
        result = f"ERROR: {response['error'].get('message', response['error'])}"
        is_zero = False
    else:
        result = response.get("result") or ""
        is_zero = result == ZERO_WORD
    expected = "zero word" if want_zero else "NOT zero word"
    ok = is_zero == want_zero
    print(f"  {label:34} {result[:66]:>66}  {expected:>12}  {'OK' if ok else 'MISMATCH'}")
    if not ok:
        failures.append(label)

if failures:
    print()
    print("FAIL: " + ", ".join(failures))
    print("A zero word on an empty chain means the precompile ran; anything else")
    print("means the call never reached 0x0101 (stale .so, wrong address, fake")
    print("selector) or the AgentStateTable context was missing.")
    raise SystemExit(1)

print()
print("PASS: all six real selectors reached the C++ Agent precompile through")
print("      monad-rpc and returned the exact zero word; the fabricated M-09")
print("      selector did not. This is a live EVM call, not a self-attesting")
print("      unit test built from the same constants.")
PY
