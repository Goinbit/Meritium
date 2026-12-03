#!/usr/bin/env bash
#
# Rotate the network system-sender key pair (M-01 close-out).
#
# The system sender signs every system transaction (staking, agent rewards,
# audits, verifications). Its *address* is a public network parameter compiled
# into both the C++ execution layer and the Rust consensus layer; its *private
# key* must exist only in the operator's environment file. The pair used before
# 2026-12-04 was committed to this repository and is revoked.
#
# Subcommands
#   generate [--out PATH]   Create a fresh key, write it to an env file with mode
#                           0600, print ONLY the address. The private key is never
#                           printed and never written inside the repo.
#   apply 0x<address>       Rewrite the address in every authoritative location:
#                           Rust consensus, the C++ fork, the nested execution
#                           copy and the C++ fixtures.
#   verify                  Run the cross-layer consistency gate.
#
# Typical use
#   ./deploy/scripts/rotate-system-sender.sh generate
#   ./deploy/scripts/rotate-system-sender.sh apply 0x...
#   ./deploy/scripts/rotate-system-sender.sh verify
#   # then rebuild + re-release (see deploy/mainnet/H02-key-isolation-runbook.md)

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT_DIR"

RUST_LIB="monad-fork/monad-bft/monad-system-calls/src/lib.rs"
CPP_HPP="monad-fork/monad/category/execution/monad/system_sender.hpp"
CPP_HPP_NESTED="monad-fork/monad-bft/monad-execution/category/execution/monad/system_sender.hpp"
CPP_TEST="monad-fork/monad/category/execution/monad/execute_system_transaction_test.cpp"
CPP_TEST_NESTED="monad-fork/monad-bft/monad-execution/category/execution/monad/execute_system_transaction_test.cpp"

usage() {
  awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "${BASH_SOURCE[0]}"
  exit "${1:-2}"
}

cmd_generate() {
  local out="${HOME}/.meritium/system-sender.env"
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --out) out="$2"; shift 2 ;;
      *) echo "unknown argument: $1" >&2; usage 2 ;;
    esac
  done

  local mkdir_target; mkdir_target="$(dirname "$out")"
  mkdir -p "$mkdir_target"
  chmod 700 "$mkdir_target" 2>/dev/null || true

  if [[ -e "$out" ]]; then
    echo "[FAIL] $out already exists; refusing to overwrite an existing key" >&2
    echo "       move it away first if you really mean to rotate" >&2
    exit 1
  fi

  local addr key
  read -r addr key < <(
    python3 - <<'PY'
import json
import secrets
import shutil
import subprocess

if shutil.which("cast"):
    out = subprocess.run(
        ["cast", "wallet", "new", "--json"], capture_output=True, text=True, check=True
    ).stdout
    item = json.loads(out)[0]
    print(item["address"], item["private_key"])
else:
    # Fallback: coincurve + pycryptodome, no external binaries.
    try:
        import coincurve
        from Crypto.Hash import keccak
    except ImportError:
        raise SystemExit(
            "need either foundry (`cast`) or: pip install coincurve pycryptodome"
        )
    key = "0x" + secrets.token_hex(32)
    pub = coincurve.PrivateKey(bytes.fromhex(key[2:])).public_key.format(
        compressed=False
    )[1:]
    h = keccak.new(digest_bits=256)
    h.update(pub)
    print("0x" + h.hexdigest()[-40:], key)
PY
  )

  if [[ -z "${addr:-}" || -z "${key:-}" ]]; then
    echo "[FAIL] key generation produced no output" >&2
    exit 1
  fi

  ( umask 077; printf 'MERITIUM_SYSTEM_SENDER_PRIV_KEY=%s\n' "$key" > "$out" )
  chmod 600 "$out"

  cat <<EOF
Generated a fresh system-sender pair.

  address      $addr
  key file     $out   (mode 600, outside the repository)

The private key was written to the file only and was not printed.

Next:
  ./deploy/scripts/rotate-system-sender.sh apply $addr
  ./deploy/scripts/rotate-system-sender.sh verify
  rm -f $out   # after you have copied it to the operator's secret store

Wire it into systemd on every node:
  install -d -m 700 /etc/meritium
  install -m 600 $out /etc/meritium/system-sender.env
  # then add EnvironmentFile=/etc/meritium/system-sender.env to meritium.service
EOF
}

cmd_apply() {
  local addr="${1:-}"
  if [[ ! "$addr" =~ ^0x[0-9a-fA-F]{40}$ ]]; then
    echo "usage: $0 apply 0x<40 hex address>" >&2
    exit 2
  fi
  local bare="${addr#0x}"

  python3 - "$RUST_LIB" "$CPP_HPP" "$CPP_HPP_NESTED" "$CPP_TEST" "$CPP_TEST_NESTED" "$bare" <<'PY'
import pathlib
import re
import sys

rust, hpp, hpp_nested, cpp_test, cpp_test_nested, new = sys.argv[1:7]
new = new.lower()

# 1. Rust: only the release arm of SYSTEM_SENDER_ETH_ADDRESS.
p = pathlib.Path(rust)
s = p.read_text()
pattern = re.compile(
    r'(#\[cfg\(not\(any\(test, feature = "test-system-sender-key"\)\)\)\]\s*'
    r'pub const SYSTEM_SENDER_ETH_ADDRESS: Address =\s*'
    r'Address::new\(hex!\("0x)([0-9a-fA-F]{40})("\)\);)'
)
s2, n = pattern.subn(lambda m: m.group(1) + new + m.group(3), s)
if n != 1:
    raise SystemExit(f"expected exactly one release arm in {rust}, replaced {n}")
p.write_text(s2)
print(f"updated {rust} (release arm)")

# 2. C++ headers: SYSTEM_SENDER constant.
hpp_pattern = re.compile(
    r'(SYSTEM_SENDER\s*=\s*evmc::literals::parse<evmc::address>\s*\(\s*"0x)([0-9a-fA-F]{40})("\s*\);)'
)
for path in (hpp, hpp_nested):
    p = pathlib.Path(path)
    if not p.exists():
        print(f"skipped missing {path}")
        continue
    s = p.read_text()
    s2, n = hpp_pattern.subn(lambda m: m.group(1) + new + m.group(3), s)
    if n != 1:
        raise SystemExit(f"expected exactly one SYSTEM_SENDER in {path}, replaced {n}")
    p.write_text(s2)
    print(f"updated {path}")

# 3. C++ fixtures: only the current system-sender account may be rewritten.
#    (A bare "any 40-hex address before `": {`" pattern also hits the staking
#    contract and every other fixture account — never do that.)
hpp_src = pathlib.Path(hpp).read_text()
m = re.search(r'SYSTEM_SENDER\s*=\s*evmc::literals::parse<evmc::address>\s*\(\s*"0x([0-9a-fA-F]{40})"', hpp_src)
if not m:
    raise SystemExit(f"could not read the current SYSTEM_SENDER from {hpp}")
old = m.group(1).lower()

if old == new:
    print("headers already reference the target address")
targets = {old}
# Every historical address on record may still linger in fixtures.
history = pathlib.Path("deploy/mainnet/system-sender-history.txt")
if history.exists():
    for line in history.read_text().splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split()
        if len(parts) >= 2 and parts[1].lower().startswith("0x"):
            targets.add(parts[1].lower()[2:])
targets.discard(new)
if not targets:
    print("fixtures already reference the target address; nothing to rewrite")
else:
    for path in (cpp_test, cpp_test_nested):
        p = pathlib.Path(path)
        if not p.exists():
            print(f"skipped missing {path}")
            continue
        s = p.read_text()
        total = 0
        for t in sorted(targets):
            s, n = re.subn(re.escape("0x" + t), "0x" + new, s, flags=re.IGNORECASE)
            total += n
        p.write_text(s)
        print(f"updated {path} ({total} fixture references to superseded addresses)")
PY

  echo
  echo "Address applied. Now run: $0 verify"
  echo "Then rebuild both layers — a split Rust/C++ pair is a consensus break."
}

cmd_verify() {
  "$ROOT_DIR/deploy/scripts/check-system-sender-consistency.sh"
}

case "${1:-}" in
  generate) shift; cmd_generate "$@" ;;
  apply) shift; cmd_apply "$@" ;;
  verify) shift; cmd_verify ;;
  -h|--help|help) usage 0 ;;
  *) usage 2 ;;
esac
