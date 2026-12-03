#!/usr/bin/env bash
#
# M-09 release gate: a shipped `monad` binary must contain the real keccak256
# selectors of the Agent precompile and must not contain the fabricated ones.
#
# Why this exists
# ---------------
# The v1.1-phase-a binary (build-artifacts/v1.1-phase-a-2026-04-24/monad)
# shipped six hand-typed selectors that are not keccak256 of any signature, so
# every real `cast call 0x0101 ...` reverted. Both the C++ and the Rust unit
# tests were self-referential (they built calldata from the same wrong
# constants), so nothing caught it for months. This gate scans the *artifact*
# instead of the source, which is the only place the mistake is visible.
#
# Usage:
#   ./deploy/scripts/verify-release-artifact.sh <binary> [<binary> ...]
#
# Exit codes: 0 = pass, 1 = blocking failure, 2 = bad usage / missing tooling.

set -euo pipefail

if [[ $# -lt 1 ]]; then
  echo "usage: $0 <binary> [<binary> ...]" >&2
  exit 2
fi

for bin in "$@"; do
  if [[ ! -f "$bin" ]]; then
    echo "[FAIL] not a file: $bin" >&2
    exit 2
  fi
done

if ! command -v python3 >/dev/null 2>&1; then
  echo "[FAIL] python3 is required" >&2
  exit 2
fi

python3 - "$@" <<'PY'
import hashlib
import subprocess
import sys

# signature -> expected keccak256 selector (verified independently with `cast sig`)
EXPECTED = {
    "verifyAgent(bytes32,address)": "d7f64027",
    "getAgentId(address)": "042324b6",
    "getWallet(bytes32)": "789d392a",
    "isRegistered(bytes32)": "27258b22",
    "getAgentTier(bytes32)": "f31ec6c1",
    "getReputation(bytes32)": "d14519d2",
}

# Selectors that were fabricated and shipped in v1.1; presence = regression.
FABRICATED = ["85504c3f", "736f42f1", "697b79e5", "3d3e1996", "8ca719ce", "5a1c253b"]


def selector_from_signature(sig):
    # Prefer foundry (same tool operators use to call the precompile).
    try:
        out = subprocess.run(
            ["cast", "sig", sig], capture_output=True, text=True, check=True
        ).stdout.strip()
        if out.startswith("0x") and len(out) == 10:
            return out[2:]
    except (FileNotFoundError, subprocess.CalledProcessError):
        pass
    try:
        from Crypto.Hash import keccak  # pycryptodome

        h = keccak.new(digest_bits=256)
        h.update(sig.encode())
        return h.hexdigest()[:8]
    except ImportError:
        return None


computed = {}
for sig, want in EXPECTED.items():
    got = selector_from_signature(sig)
    if got is None:
        print(
            "[FAIL] cannot compute keccak256: install foundry (cast) or "
            "python3-pycryptodome",
            file=sys.stderr,
        )
        sys.exit(2)
    if got != want:
        print(
            f"[FAIL] signature table drift: {sig} -> {got}, table says {want}",
            file=sys.stderr,
        )
        sys.exit(1)
    computed[sig] = got

failures = 0

for path in sys.argv[1:]:
    data = open(path, "rb").read()
    print(f"\n== {path}")
    print(f"   size   {len(data)} bytes")
    print(f"   sha256 {hashlib.sha256(data).hexdigest()}")
    print(f"   md5    {hashlib.md5(data).hexdigest()}")

    print("\n   real selectors (must all be present):")
    real_missing = []
    for sig, sel in computed.items():
        raw = bytes.fromhex(sel)
        big = data.count(raw)
        little = data.count(raw[::-1])
        ok = (big + little) > 0
        print(
            f"     [{'PASS' if ok else 'FAIL'}] {sel}  {sig:32s} "
            f"hits={big + little} (be={big}, le={little})"
        )
        if not ok:
            real_missing.append(sel)

    print("\n   fabricated selectors (must all be absent):")
    fake_present = []
    for sel in FABRICATED:
        raw = bytes.fromhex(sel)
        hits = data.count(raw) + data.count(raw[::-1])
        ok = hits == 0
        print(f"     [{'PASS' if ok else 'FAIL'}] {sel}  hits={hits}")
        if not ok:
            fake_present.append(sel)

    if real_missing or fake_present:
        failures += 1
        if real_missing:
            print(f"\n   [FAIL] {path} lacks real selectors: {', '.join(real_missing)}")
        if fake_present:
            print(
                f"\n   [FAIL] {path} contains fabricated selectors: "
                f"{', '.join(fake_present)} — every real call to 0x0101 will revert"
            )
    else:
        print(f"\n   [PASS] {path} carries all six real selectors and no fabricated ones")

if failures:
    print(f"\nSummary: {failures} artifact(s) rejected", file=sys.stderr)
    sys.exit(1)

print("\nSummary: all artifacts passed the M-09 selector gate")
PY
