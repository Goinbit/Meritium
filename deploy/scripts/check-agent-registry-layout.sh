#!/usr/bin/env bash
# M-13 — prove the C++ 0x0101 Agent precompile's hard-coded AgentRegistry
# storage constants still match the compiled contract layout.
#
# `monad-fork/monad/category/execution/ethereum/precompiles_agent.hpp`
# hard-codes the mapping slots (`_agents` = 1, `_walletToAgent` = 2), struct
# field offsets and byte positions inside packed words. Those constants were
# wrong once (the dead Rust sketch assumed slots 0/1 and a packed reputation),
# and a wrong constant does not fail loudly: the precompile just reads zero.
#
# This gate derives the numbers from the Solidity compiler instead of from a
# human-written comment:
#
#   forge inspect src/AgentRegistry.sol:AgentRegistry storageLayout --json
#
# Requires `forge`. In CI the Solidity job has it; set SKIP_IF_NO_FORGE=1 to
# turn a missing toolchain into an explicit SKIP rather than a failure.
#
# Exit: 0 = all constants match, 1 = drift or toolchain missing.
# -----------------------------------------------------------------------------
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CONTRACTS="$ROOT/contracts"
HEADER="$ROOT/monad-fork/monad/category/execution/ethereum/precompiles_agent.hpp"

if [[ ! -f "$HEADER" ]]; then
  echo "FAIL: 0x0101 precompile header not found at $HEADER" >&2
  exit 1
fi

if ! command -v forge >/dev/null 2>&1; then
  if [[ "${SKIP_IF_NO_FORGE:-0}" == "1" ]]; then
    echo "SKIP: forge not installed (SKIP_IF_NO_FORGE=1)"
    exit 0
  fi
  echo "FAIL: forge not found; cannot verify the AgentRegistry storage layout" >&2
  echo "      install foundry, or set SKIP_IF_NO_FORGE=1 to skip explicitly" >&2
  exit 1
fi

# `forge inspect` reads cached artifacts. Editing the contract can leave an
# artifact without a storageLayout, and forge then tells the *reader* to run
# `forge clean` — which is not something a gate should make people discover.
# Retry once after a clean build instead of failing with a confusing message.
inspect_layout() {
  (cd "$CONTRACTS" && forge inspect src/AgentRegistry.sol:AgentRegistry storageLayout --json)
}

if ! LAYOUT_JSON="$(inspect_layout 2>/tmp/meritium-layout-inspect.err)"; then
  if grep -q "storage layout missing from artifact" /tmp/meritium-layout-inspect.err; then
    echo "note: cached artifact has no storageLayout; running forge clean && forge build" >&2
    (cd "$CONTRACTS" && forge clean && forge build >/dev/null)
    LAYOUT_JSON="$(inspect_layout)"
  else
    cat /tmp/meritium-layout-inspect.err >&2
    echo "[FAIL] M-13: could not read the AgentRegistry storage layout" >&2
    exit 1
  fi
fi

LAYOUT_JSON="$LAYOUT_JSON" python3 - "$HEADER" <<'PY'
import json
import os
import re
import sys

header_path = sys.argv[1]
layout = json.loads(os.environ["LAYOUT_JSON"])
source = open(header_path, encoding="utf-8").read()

failures = []
passes = 0


def check(name: str, ok: bool, detail: str) -> None:
    global passes
    if ok:
        passes += 1
        print(f"[PASS] {name}")
    else:
        failures.append(name)
        print(f"[FAIL] {name} — {detail}")


def cpp_int(name: str, label: str) -> int:
    pattern = (
        rf"inline constexpr\s+(?:uint64_t|size_t)\s+{re.escape(name)}\s*=\s*(\d+);"
    )
    match = re.search(pattern, source)
    if not match:
        raise SystemExit(f"FAIL: cannot find {label} ({name}) in {header_path}")
    return int(match.group(1))


slots = {entry["label"]: entry for entry in layout["storage"]}
types = layout["types"]

slot_agents = cpp_int("AGENT_REGISTRY_SLOT_AGENTS", "AGENT_REGISTRY_SLOT_AGENTS")
slot_wallet_to_agent = cpp_int(
    "AGENT_REGISTRY_SLOT_WALLET_TO_AGENT", "AGENT_REGISTRY_SLOT_WALLET_TO_AGENT"
)

check(
    "M-13: _agents mapping slot matches the 0x0101 precompile",
    int(slots["_agents"]["slot"]) == slot_agents,
    f"contract slot {slots['_agents']['slot']} != precompile {slot_agents}",
)
check(
    "M-13: _walletToAgent mapping slot matches the 0x0101 precompile",
    int(slots["_walletToAgent"]["slot"]) == slot_wallet_to_agent,
    f"contract slot {slots['_walletToAgent']['slot']} != precompile {slot_wallet_to_agent}",
)
# The dead sketch read these slots as the Agent mappings; OZ owns slot 0.
check(
    "M-13: slot 0 is still OZ _owner/_paused, not an Agent mapping",
    slots["_owner"]["slot"] == "0"
    and slots["_owner"]["offset"] == 0
    and slots["_paused"]["slot"] == "0"
    and slots["_paused"]["offset"] == 20,
    f"_owner={slots['_owner']} _paused={slots['_paused']}",
)

struct_type = types[slots["_agents"]["type"]]["value"]
members = {member["label"]: member for member in types[struct_type]["members"]}


def member_word(label: str) -> int:
    return int(members[label]["slot"])


def member_offset(label: str) -> int:
    return int(members[label]["offset"])


def member_width(label: str) -> int:
    return int(types[members[label]["type"]]["numberOfBytes"])


off_agent_id = cpp_int("AGENT_INFO_OFFSET_AGENT_ID", "AGENT_INFO_OFFSET_AGENT_ID")
off_wallet_tier = cpp_int("AGENT_INFO_OFFSET_WALLET_TIER", "AGENT_INFO_OFFSET_WALLET_TIER")
off_reputation = cpp_int("AGENT_INFO_OFFSET_REPUTATION", "AGENT_INFO_OFFSET_REPUTATION")
off_registration = cpp_int(
    "AGENT_INFO_OFFSET_REGISTRATION", "AGENT_INFO_OFFSET_REGISTRATION"
)

check(
    "M-13: agentId word offset matches the 0x0101 precompile",
    member_word("agentId") == off_agent_id == 0,
    f"contract {member_word('agentId')} != precompile {off_agent_id}",
)
check(
    "M-13: masterWallet/tier word offset matches the 0x0101 precompile",
    member_word("masterWallet") == off_wallet_tier == member_word("tier"),
    f"contract {member_word('masterWallet')}/{member_word('tier')} != precompile {off_wallet_tier}",
)
check(
    "M-13: reputation is a full word at the precompile's base+2",
    member_word("reputation") == off_reputation
    and member_width("reputation") == 32
    and member_offset("reputation") == 0,
    f"contract slot {member_word('reputation')} offset {member_offset('reputation')} "
    f"width {member_width('reputation')} != precompile base+{off_reputation}",
)
check(
    "M-13: registeredAt/isActive word offset matches the 0x0101 precompile",
    member_word("registeredAt") == off_registration == member_word("isActive"),
    f"contract {member_word('registeredAt')}/{member_word('isActive')} "
    f"!= precompile {off_registration}",
)


def big_endian_span(member: str) -> tuple[int, int]:
    """Solidity packs from the low end: offset o, width w → bytes 32-o-w .. 32-o."""
    o, w = member_offset(member), member_width(member)
    return 32 - o - w, 32 - o


wallet_byte = cpp_int("AGENT_WALLET_BYTE_OFFSET", "AGENT_WALLET_BYTE_OFFSET")
tier_byte = cpp_int("AGENT_TIER_BYTE", "AGENT_TIER_BYTE")
registered_at_byte = cpp_int(
    "AGENT_REGISTERED_AT_BYTE_OFFSET", "AGENT_REGISTERED_AT_BYTE_OFFSET"
)
active_byte = cpp_int("AGENT_IS_ACTIVE_BYTE", "AGENT_IS_ACTIVE_BYTE")

check(
    "M-13: masterWallet byte range matches the packed layout",
    (wallet_byte, wallet_byte + 20) == big_endian_span("masterWallet"),
    f"precompile {wallet_byte}..{wallet_byte + 20} != contract {big_endian_span('masterWallet')}",
)
check(
    "M-13: tier byte matches the packed layout",
    tier_byte == big_endian_span("tier")[0],
    f"precompile {tier_byte} != contract {big_endian_span('tier')[0]}",
)
check(
    "M-13: registeredAt byte range matches the packed layout",
    (registered_at_byte, registered_at_byte + 8) == big_endian_span("registeredAt"),
    f"precompile {registered_at_byte}..{registered_at_byte + 8} != contract {big_endian_span('registeredAt')}",
)
check(
    "M-13: isActive byte matches the packed layout",
    active_byte == big_endian_span("isActive")[0],
    f"precompile {active_byte} != contract {big_endian_span('isActive')[0]}",
)

print(f"\nSummary: PASS={passes} FAIL={len(failures)}")
if failures:
    print("The C++ 0x0101 precompile and the compiled AgentRegistry layout disagree.")
    print("Fix the precompile constants (or the contract) before enabling live reads.")
    sys.exit(1)
PY
