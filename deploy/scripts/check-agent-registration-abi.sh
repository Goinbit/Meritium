#!/usr/bin/env bash
# Bind the 0x1004 registration calldata to the one parser that consumes it.
#
# The Rust proposer encodes `syscallAgentRegister(bytes32,address,uint8,uint16)`
# and the C++ execution layer parses that calldata by raw byte offset
# (`parse_agent_registration_update` in
#  monad-fork/monad/category/execution/monad/execute_system_transaction.cpp`).
#
# Neither side can see the other: a reordered word, a changed right-alignment
# or a flipped endianness produces a transaction that is structurally valid,
# passes every Rust test that only looks at the Rust side, and then writes a
# wrong tier/reputation into AgentStateTable — which 0x0101 serves back as
# truth. That is the same failure shape as M-09 (hand-written selectors) and
# M-13 (slot constants that only matched a stale sketch).
#
# So this gate derives the offsets from the ABI shape itself, then requires
# both files to agree with the derivation (not with a copied literal):
#
#   selector            0 .. 4
#   bytes32 agent_id    4 .. 36
#   address wallet     36 .. 68   (right-aligned: 36 + 12 .. 36 + 32)
#   uint8   tier       68 .. 100  (right-aligned: low byte = 99)
#   uint16  reputation 100 .. 132 (right-aligned: low 2 bytes = 130, 131)
#
# The Rust encoder is additionally exercised for real in
# `monad-system-calls/src/agent_registration_contract.rs` (unit tests) and in
# `verify-all.sh`; this script is the static half that catches a C++ edit.
#
# Usage: ./deploy/scripts/check-agent-registration-abi.sh
# Exit:  0 = both sides match the derived layout, 1 = drift or missing file.
# -----------------------------------------------------------------------------
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CPP="$ROOT/monad-fork/monad/category/execution/monad/execute_system_transaction.cpp"
VALIDATE="$ROOT/monad-fork/monad/category/execution/monad/validate_system_transaction.cpp"
RUST="$ROOT/monad-fork/monad-bft/monad-system-calls/src/agent_registration_contract.rs"

pass=0
fail=0

ok() {
  pass=$((pass + 1))
  printf '[PASS] %s\n' "$1"
}

bad() {
  fail=$((fail + 1))
  printf '[FAIL] %s\n' "$1"
}

if [[ ! -f "$CPP" || ! -f "$VALIDATE" || ! -f "$RUST" ]]; then
  echo "FAIL: missing source files; init the submodules first" >&2
  echo "      expected: monad-fork/monad/... and monad-fork/monad-bft/..." >&2
  exit 1
fi

CPP="$CPP" VALIDATE="$VALIDATE" RUST="$RUST" python3 - <<'PY'
import os
import re
import sys

cpp = open(os.environ["CPP"], encoding="utf-8").read()
validate = open(os.environ["VALIDATE"], encoding="utf-8").read()
rust = open(os.environ["RUST"], encoding="utf-8").read()

pass_count = 0
fail_count = 0


def ok(msg):
    global pass_count
    pass_count += 1
    print(f"[PASS] {msg}")


def bad(msg, detail=""):
    global fail_count
    fail_count += 1
    print(f"[FAIL] {msg}")
    if detail:
        for line in str(detail).splitlines():
            print(f"       {line}")


# --- derive the layout from the ABI shape --------------------------------
SELECTOR_END = 4
WORD = 32
word_starts = [SELECTOR_END + WORD * i for i in range(4)]
AGENT_WORD, WALLET_WORD, TIER_WORD, REP_WORD = word_starts
WALLET_START = WALLET_WORD + (WORD - 20)   # address right-aligned in its word
WALLET_END = WALLET_START + 20
TIER_BYTE = TIER_WORD + (WORD - 1)         # uint8 right-aligned
REP_HIGH = REP_WORD + (WORD - 2)           # uint16 right-aligned, big-endian
REP_LOW = REP_HIGH + 1
MIN_LEN = REP_WORD + WORD

# --- find the C++ parser ------------------------------------------------
m = re.search(r"parse_agent_registration_update\s*\([^)]*\)\s*\{(.*?)\n\}", cpp, re.S)
if not m:
    bad("C++ parser parse_agent_registration_update not found")
    print(f"\nSummary: PASS={pass_count} FAIL={fail_count}")
    sys.exit(1)
body = m.group(1)

# destination address
m_to = re.search(r"tx\.to\s*!=\s*Address\{(0x[0-9a-fA-F]+)\}", body)
m_rust_to = re.search(
    r"AGENT_REGISTRATION_CONTRACT_ADDRESS:\s*Address\s*=\s*\n?\s*Address::new\(hex!\(\"(0x[0-9a-fA-F]+)\"\)\)",
    rust,
)
if not m_to:
    bad("C++ parser has no tx.to check for the 0x1004 destination")
elif not m_rust_to:
    bad("Rust encoder has no AGENT_REGISTRATION_CONTRACT_ADDRESS constant")
else:
    cpp_to = int(m_to.group(1), 16)
    rust_to = int(m_rust_to.group(1), 16)
    if cpp_to == rust_to == 0x1004:
        ok("destination is 0x1004 on both sides")
    else:
        bad(
            "destination differs between C++ and Rust",
            f"C++={hex(cpp_to)} Rust={hex(rust_to)} expected=0x1004",
        )

# minimum calldata length
m_len = re.search(r"data\.size\(\)\s*<\s*(\d+)", body)
if not m_len:
    bad("C++ parser has no calldata length floor")
elif int(m_len.group(1)) == MIN_LEN:
    ok(f"C++ parser rejects calldata shorter than {MIN_LEN} bytes")
else:
    bad(
        "C++ calldata length floor drifted from the ABI size",
        f"parser={m_len.group(1)} derived={MIN_LEN}",
    )

# agent_id word
m_agent = re.search(r"memcpy\(agent_id\.bytes,\s*cd\s*\+\s*(\d+),\s*(\d+)\)", body)
if not m_agent:
    bad("C++ parser does not copy agent_id from a fixed offset")
else:
    off, width = int(m_agent.group(1)), int(m_agent.group(2))
    if (off, width) == (AGENT_WORD, WORD):
        ok(f"C++ agent_id is the full word at offset {AGENT_WORD}")
    else:
        bad("C++ agent_id offset/width drifted", f"got +{off}/{width}, derived +{AGENT_WORD}/{WORD}")

# wallet word
m_wallet = re.search(r"memcpy\(wallet\.bytes,\s*cd\s*\+\s*(\d+)\s*\+\s*(\d+),\s*(\d+)\)", body)
if not m_wallet:
    bad("C++ parser does not copy the wallet from `cd + word + offset`")
else:
    base, shift, width = (int(g) for g in m_wallet.groups())
    if (base + shift, width) == (WALLET_START, 20):
        ok(f"C++ wallet is the low 20 bytes of the word at {WALLET_WORD} ({WALLET_START}..{WALLET_END})")
    else:
        bad(
            "C++ wallet offset drifted",
            f"got +{base}+{shift}/{width}, derived +{WALLET_WORD}+{WORD - 20}/20",
        )

# tier byte
m_tier = re.search(r"cd\[(\d+)\]", body)
if not m_tier:
    bad("C++ parser reads no single-byte field")
elif int(m_tier.group(1)) == TIER_BYTE:
    ok(f"C++ tier is the low byte of the tier word (byte {TIER_BYTE})")
else:
    bad("C++ tier byte drifted", f"got cd[{m_tier.group(1)}], derived cd[{TIER_BYTE}]")

# reputation bytes + endianness
m_rep = re.search(
    r"static_cast<uint16_t>\(cd\[(\d+)\]\)\s*<<\s*8\s*\|\s*static_cast<uint16_t>\(cd\[(\d+)\]\)",
    body,
)
if not m_rep:
    bad("C++ parser does not read reputation as (cd[hi] << 8) | cd[lo]")
else:
    hi, lo = int(m_rep.group(1)), int(m_rep.group(2))
    if (hi, lo) == (REP_HIGH, REP_LOW):
        ok(f"C++ reputation is big-endian bytes {REP_HIGH}..{REP_LOW + 1}")
    else:
        bad(
            "C++ reputation bytes drifted",
            f"got cd[{hi}] << 8 | cd[{lo}], derived cd[{REP_HIGH}] << 8 | cd[{REP_LOW}]",
        )

# tier sentinel mapping
if re.search(r"tier_raw\s*<=\s*4\s*\?.*AgentTier::Unregistered", body, re.S):
    ok("C++ maps tier > 4 to the unregistered sentinel")
else:
    bad("C++ no longer maps tier > 4 to AgentTier::Unregistered")

# system-transaction whitelist
if re.search(r"tx\.to\s*!=\s*Address\{0x1004\}", validate):
    ok("C++ system-transaction whitelist still allows 0x1004")
else:
    bad("C++ validate_system_transaction no longer whitelists 0x1004")

# --- Rust encoder -------------------------------------------------------
if re.search(r"input\.len\(\),\s*132", rust):
    ok("Rust test pins the encoded calldata length to 132")
else:
    bad("Rust test no longer asserts the 132-byte calldata length")

if re.search(rf"input\[{TIER_BYTE}\]", rust):
    ok(f"Rust test pins the tier byte at {TIER_BYTE}")
else:
    bad(f"Rust test does not pin the tier byte at {TIER_BYTE}")

if re.search(rf"input\[{REP_HIGH}\],\s*input\[{REP_LOW}\]", rust):
    ok(f"Rust test pins the reputation bytes at {REP_HIGH}..{REP_LOW + 1}")
else:
    bad(f"Rust test does not pin the reputation bytes at {REP_HIGH}..{REP_LOW + 1}")

if re.search(rf"input\[{WALLET_START}\.\.{WALLET_END}\]", rust):
    ok(f"Rust test pins the wallet bytes at {WALLET_START}..{WALLET_END}")
else:
    bad(f"Rust test does not pin the wallet bytes at {WALLET_START}..{WALLET_END}")

# word order inside get_transaction_input: agent_id, wallet, tier, reputation
m_enc = re.search(r"fn get_transaction_input\(&self\)\s*->\s*Bytes\s*\{(.*?)\n    \}", rust, re.S)
if not m_enc:
    bad("Rust encoder get_transaction_input not found")
else:
    enc = m_enc.group(1)
    order = [
        (enc.find(marker), name)
        for marker, name in (
            ("agent_id.abi_encode", "agent_id"),
            ("wallet.abi_encode", "wallet"),
            ("entry.tier", "tier"),
            ("entry.reputation", "reputation"),
        )
    ]
    if any(pos < 0 for pos, _ in order):
        bad("Rust encoder is missing one of the four calldata words")
    elif [pos for pos, _ in order] != sorted(pos for pos, _ in order):
        bad(
            "Rust encoder writes the words out of ABI order",
            f"order={[name for _, name in order]}",
        )
    else:
        ok("Rust encoder writes selector, agent_id, wallet, tier, reputation in ABI order")

print(f"\nSummary: PASS={pass_count} FAIL={fail_count}")
sys.exit(1 if fail_count else 0)
PY
