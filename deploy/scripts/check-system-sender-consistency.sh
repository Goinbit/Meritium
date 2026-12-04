#!/usr/bin/env bash
#
# M-01 gate: the system-sender address must be identical in the C++ execution
# layer and in the Rust consensus layer, must differ from the public test pair,
# and the revoked key must not be usable anywhere.
#
# Run from the repository root:  ./deploy/scripts/check-system-sender-consistency.sh
# Exit code 0 = consistent, 1 = blocking inconsistency.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT_DIR"

RUST_LIB="monad-fork/monad-bft/monad-system-calls/src/lib.rs"
CPP_HPP="monad-fork/monad/category/execution/monad/system_sender.hpp"
CPP_HPP_NESTED="monad-fork/monad-bft/monad-execution/category/execution/monad/system_sender.hpp"
CPP_TEST="monad-fork/monad/category/execution/monad/execute_system_transaction_test.cpp"

REVOKED_ADDR="6f49a8f621353f12378d0046e7d7e4b9b249dc9e"

pass_count=0
fail_count=0

pass() { pass_count=$((pass_count + 1)); printf '[PASS] %s\n' "$1"; }
fail() { fail_count=$((fail_count + 1)); printf '[FAIL] %s\n' "$1"; }

require_file() {
  if [[ ! -f "$1" ]]; then
    fail "missing file: $1"
    return 1
  fi
}

for f in "$RUST_LIB" "$CPP_HPP" "$CPP_TEST"; do require_file "$f" || true; done

# --- 1. C++ authoritative constant -------------------------------------------
# inline constexpr Address SYSTEM_SENDER = evmc::literals::parse<evmc::address>(
#     "0x....");
cpp_addr="$(
  python3 - "$CPP_HPP" <<'PY'
import re, sys
src = open(sys.argv[1]).read()
m = re.search(r'SYSTEM_SENDER\s*=\s*evmc::literals::parse<evmc::address>\s*\(\s*"0x([0-9a-fA-F]{40})"', src)
print(m.group(1).lower() if m else "")
PY
)"
if [[ -n "$cpp_addr" ]]; then
  pass "C++ SYSTEM_SENDER parsed: 0x$cpp_addr"
else
  fail "could not parse SYSTEM_SENDER from $CPP_HPP"
fi

# --- 2. Rust production and test arms ----------------------------------------
read -r rust_prod rust_test < <(
  python3 - "$RUST_LIB" <<'PY'
import re, sys
src = open(sys.argv[1]).read()
prod = re.search(
    r'#\[cfg\(not\(any\(test, feature = "test-system-sender-key"\)\)\)\]\s*'
    r'pub const SYSTEM_SENDER_ETH_ADDRESS: Address =\s*'
    r'Address::new\(hex!\("0x([0-9a-fA-F]{40})"\)\);', src)
test = re.search(
    r'#\[cfg\(any\(test, feature = "test-system-sender-key"\)\)\]\s*'
    r'pub const SYSTEM_SENDER_ETH_ADDRESS: Address =\s*'
    r'Address::new\(hex!\("0x([0-9a-fA-F]{40})"\)\);', src)
print((prod.group(1).lower() if prod else "MISSING"), (test.group(1).lower() if test else "MISSING"))
PY
)

if [[ "$rust_prod" == "MISSING" ]]; then
  fail "could not parse the production SYSTEM_SENDER_ETH_ADDRESS from $RUST_LIB"
fi
if [[ "$rust_test" == "MISSING" ]]; then
  fail "could not parse the test SYSTEM_SENDER_ETH_ADDRESS from $RUST_LIB"
fi

# --- 3. Cross-layer equality (release builds only) ---------------------------
if [[ -n "$cpp_addr" && "$rust_prod" != "MISSING" ]]; then
  if [[ "$cpp_addr" == "$rust_prod" ]]; then
    pass "C++ and Rust system sender addresses agree (0x$rust_prod)"
  else
    fail "address drift: C++=0x$cpp_addr Rust(release)=0x$rust_prod"
  fi
fi

# --- 4. Nested execution copy must not drift --------------------------------
if [[ -f "$CPP_HPP_NESTED" ]]; then
  nested_addr="$(
    python3 - "$CPP_HPP_NESTED" <<'PY'
import re, sys
src = open(sys.argv[1]).read()
m = re.search(r'SYSTEM_SENDER\s*=\s*evmc::literals::parse<evmc::address>\s*\(\s*"0x([0-9a-fA-F]{40})"', src)
print(m.group(1).lower() if m else "")
PY
  )"
  if [[ -n "$cpp_addr" && "$nested_addr" == "$cpp_addr" ]]; then
    pass "nested monad-execution copy matches the authoritative C++ fork"
  else
    fail "nested monad-execution copy drifted: 0x${nested_addr:-MISSING} != 0x${cpp_addr:-MISSING}"
  fi
else
  printf '[WARN] %s not present (CI overrides it with a symlink); skipped\n' "$CPP_HPP_NESTED"
fi

# --- 5. Test pair must never equal the live network pair --------------------
if [[ "$rust_prod" != "MISSING" && "$rust_test" != "MISSING" ]]; then
  if [[ "$rust_prod" == "$rust_test" ]]; then
    fail "test key pair equals the live network pair; test credentials must be public-only"
  else
    pass "test pair (0x$rust_test) differs from the live network pair"
  fi
fi

# --- 6. The revoked address must not come back ------------------------------
# The revoked pair's private key is deliberately not stored anywhere in this
# repository (it was published in git history and purged on 2026-12-04), so the
# gate can only look for the public address. Allowed locations: the Rust
# denylist constant and audit/history documentation.
revoked_hits="$(
  grep -rIn --exclude-dir=.git --exclude-dir=node_modules --exclude-dir=target \
    -e "$REVOKED_ADDR" . 2>/dev/null \
    | grep -v "^./$RUST_LIB:" \
    | grep -v "^./deploy/MAINNET_BLOCKERS.md:" \
    | grep -v "^./deploy/scripts/check-system-sender-consistency.sh:" \
    | grep -v "^./deploy/mainnet/system-sender-history.txt:" \
    | grep -v "^./reports/" \
    | grep -v "^./build-artifacts/" || true
)"
if [[ -z "$revoked_hits" ]]; then
  pass "revoked M-01 address only appears in the denylist and audit records"
else
  fail "revoked M-01 address reappeared outside the denylist:"
  printf '%s\n' "$revoked_hits" | sed -n '1,20p'
fi

# --- 6b. Denylist must be address-based, and match the history file ---------
# A `REVOKED_*_PRIV_KEY` constant would mean the secret is stored in the tree
# again; after the 2026-12-04 purge the denylist compares derived addresses.
if grep -rIn --exclude-dir=.git --exclude-dir=node_modules --exclude-dir=target \
     -E "const[[:space:]]+REVOKED_SYSTEM_SENDER_PRIV_KEY" . >/dev/null 2>&1; then
  fail "a REVOKED_SYSTEM_SENDER_PRIV_KEY constant exists again: the revoked key must never be stored in this tree"
else
  pass "system-sender denylist stores no private key (address-based only)"
fi

rust_revoked="$(
  python3 - "$RUST_LIB" <<'PY'
import re, sys
src = open(sys.argv[1]).read()
m = re.search(
    r'pub const REVOKED_SYSTEM_SENDER_ADDRESS: Address =\s*'
    r'Address::new\(hex!\("0x([0-9a-fA-F]{40})"\)\);', src)
print(m.group(1).lower() if m else "")
PY
)"
if [[ "$rust_revoked" == "$REVOKED_ADDR" ]]; then
  pass "Rust revoked-address denylist matches the recorded M-01 address"
else
  fail "Rust revoked-address denylist is 0x${rust_revoked:-MISSING}, expected 0x$REVOKED_ADDR"
fi

history_revoked="$(
  awk '$1 == "revoked" { print tolower(substr($2, 3)); exit }' \
    deploy/mainnet/system-sender-history.txt 2>/dev/null || true
)"
if [[ "$history_revoked" == "$REVOKED_ADDR" ]]; then
  pass "address history records the same revoked M-01 address"
else
  fail "address history records 0x${history_revoked:-MISSING}, gate expects 0x$REVOKED_ADDR"
fi

# --- 7. No plaintext system sender key in tracked config --------------------
key_literal_hits="$(
  grep -rIn --exclude-dir=.git --exclude-dir=node_modules --exclude-dir=target \
    -E 'MERITIUM_SYSTEM_SENDER_PRIV_KEY[[:space:]]*=[[:space:]]*(0x)?[0-9a-fA-F]{64}' . 2>/dev/null \
    | grep -v '\.md:' || true
)"
if [[ -z "$key_literal_hits" ]]; then
  pass "no plaintext MERITIUM_SYSTEM_SENDER_PRIV_KEY literal outside documentation"
else
  fail "plaintext system sender key found in tracked files:"
  printf '%s\n' "$key_literal_hits" | sed -n '1,20p'
fi

# --- 8. C++ fixtures must exercise the live address ------------------------
if [[ -f "$CPP_TEST" && -n "$cpp_addr" ]]; then
  fixture_hits="$(grep -c "\"0x$cpp_addr\"" "$CPP_TEST" || true)"
  if [[ "${fixture_hits:-0}" -ge 1 ]]; then
    pass "C++ execution fixtures reference the live system sender ($fixture_hits occurrences)"
  else
    fail "C++ execution fixtures do not reference the live system sender 0x$cpp_addr"
  fi
fi

printf '\nSummary: PASS=%d FAIL=%d\n' "$pass_count" "$fail_count"
if [[ "$fail_count" -ne 0 ]]; then
  exit 1
fi
