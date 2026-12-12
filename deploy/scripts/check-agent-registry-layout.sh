#!/usr/bin/env bash
# M-13 — prove the Rust AgentRegistry decoder still matches the compiled
# contract layout.
#
# `chain/meritium-node/src/agent_registration_oracle.rs` hard-codes slot numbers
# (`_agents` = 1, `_agentIds` = 3), struct offsets and byte positions inside
# packed words. Those constants were wrong once (the dead sketch assumed slots
# 0/1 and a packed reputation), and a wrong constant does not fail loudly: the
# oracle just reads zero and emits no 0x1004 transactions.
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
DECODER="$ROOT/chain/meritium-node/src/agent_registration_oracle.rs"

if [[ ! -f "$DECODER" ]]; then
  echo "FAIL: decoder not found at $DECODER" >&2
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

LAYOUT_JSON="$LAYOUT_JSON" python3 - "$DECODER" <<'PY'
import json
import os
import re
import sys

decoder_path = sys.argv[1]
layout = json.loads(os.environ["LAYOUT_JSON"])
source = open(decoder_path, encoding="utf-8").read()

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


def rust_int(pattern: str, label: str) -> int:
    match = re.search(pattern, source)
    if not match:
        raise SystemExit(f"FAIL: cannot find {label} in {decoder_path}")
    return int(match.group(1))


def rust_range(start_pattern: str, end_pattern: str, label: str) -> tuple[int, int]:
    return rust_int(start_pattern, label + ".start"), rust_int(end_pattern, label + ".end")


slots = {entry["label"]: entry for entry in layout["storage"]}
types = layout["types"]

slot_agents = rust_int(r"pub const SLOT_AGENTS_MAPPING: u64 = (\d+);", "SLOT_AGENTS_MAPPING")
slot_ids = rust_int(r"pub const SLOT_AGENT_IDS_ARRAY: u64 = (\d+);", "SLOT_AGENT_IDS_ARRAY")

check(
    "M-13: _agents mapping slot matches the decoder",
    int(slots["_agents"]["slot"]) == slot_agents,
    f"contract slot {slots['_agents']['slot']} != decoder {slot_agents}",
)
check(
    "M-13: _agentIds array slot matches the decoder",
    int(slots["_agentIds"]["slot"]) == slot_ids,
    f"contract slot {slots['_agentIds']['slot']} != decoder {slot_ids}",
)
# The dead sketch read these two slots as _agents/_agentIds; OZ owns slot 0.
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


off_wallet_tier = rust_int(r"const AGENT_OFFSET_WALLET_TIER: u64 = (\d+);", "AGENT_OFFSET_WALLET_TIER")
off_reputation = rust_int(r"const AGENT_OFFSET_REPUTATION: u64 = (\d+);", "AGENT_OFFSET_REPUTATION")
off_registration = rust_int(
    r"const AGENT_OFFSET_REGISTRATION: u64 = (\d+);", "AGENT_OFFSET_REGISTRATION"
)

check(
    "M-13: masterWallet/tier word offset matches the decoder",
    member_word("masterWallet") == off_wallet_tier == member_word("tier"),
    f"contract {member_word('masterWallet')}/{member_word('tier')} != decoder {off_wallet_tier}",
)
check(
    "M-13: reputation is a full word at the decoder's base+2",
    member_word("reputation") == off_reputation
    and member_width("reputation") == 32
    and member_offset("reputation") == 0,
    f"contract slot {member_word('reputation')} offset {member_offset('reputation')} "
    f"width {member_width('reputation')} != decoder base+{off_reputation}",
)
check(
    "M-13: registeredAt/isActive word offset matches the decoder",
    member_word("registeredAt") == off_registration == member_word("isActive"),
    f"contract {member_word('registeredAt')}/{member_word('isActive')} "
    f"!= decoder {off_registration}",
)


def big_endian_span(member: str) -> tuple[int, int]:
    """Solidity packs from the low end: offset o, width w → bytes 32-o-w .. 32-o."""
    o, w = member_offset(member), member_width(member)
    return 32 - o - w, 32 - o


wallet_start, wallet_end = rust_range(
    r"const WALLET_BYTE_RANGE: std::ops::Range<usize> = (\d+)\.\.",
    r"\.\.(\d+);",
    "WALLET_BYTE_RANGE",
)
tier_byte = rust_int(r"const TIER_BYTE: usize = (\d+);", "TIER_BYTE")
reg_start, reg_end = rust_range(
    r"const REGISTERED_AT_BYTE_RANGE: std::ops::Range<usize> = (\d+)\.\.",
    r"\.\.(\d+);",
    "REGISTERED_AT_BYTE_RANGE",
)
active_byte = rust_int(r"const IS_ACTIVE_BYTE: usize = (\d+);", "IS_ACTIVE_BYTE")

check(
    "M-13: masterWallet byte range matches the packed layout",
    (wallet_start, wallet_end) == big_endian_span("masterWallet"),
    f"decoder {wallet_start}..{wallet_end} != contract {big_endian_span('masterWallet')}",
)
check(
    "M-13: tier byte matches the packed layout",
    tier_byte == big_endian_span("tier")[0],
    f"decoder {tier_byte} != contract {big_endian_span('tier')[0]}",
)
check(
    "M-13: registeredAt byte range matches the packed layout",
    (reg_start, reg_end) == big_endian_span("registeredAt"),
    f"decoder {reg_start}..{reg_end} != contract {big_endian_span('registeredAt')}",
)
check(
    "M-13: isActive byte matches the packed layout",
    active_byte == big_endian_span("isActive")[0],
    f"decoder {active_byte} != contract {big_endian_span('isActive')[0]}",
)

print(f"\nSummary: PASS={passes} FAIL={len(failures)}")
if failures:
    print("The Rust decoder and the compiled contract layout disagree.")
    print("Fix the decoder constants (or the contract) before enabling registrations.")
    sys.exit(1)
PY
