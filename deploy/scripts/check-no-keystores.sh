#!/usr/bin/env bash
# H-08: a validator keystore must never be committed.
#
# `.gitignore` already lists `id-bls`, `id-secp` and `*.keystore`, but ignore
# rules are advisory — `git add -f` and `git commit -a` inside a directory that
# was force-added both sail straight past them, and the failure is silent until
# someone clones the repo. This gate looks at what is actually tracked, so it
# catches the mistake after it happens rather than trusting the pattern.
#
# Two signals:
#   1. Path      — the upstream/legacy key filenames, `*.keystore`, anything
#                  under a `keys/` directory next to deploy config.
#   2. Shape     — a tracked JSON object with `cipher` + `ciphertext` + `kdf`.
#                  That is monad-keystore's on-disk format (AES-128-CTR +
#                  scrypt). Source files such as packages/wallet-cli/src/
#                  keystore.ts are excluded by name and by not being JSON.
#
# Exit 0 = clean. Exit 1 = at least one tracked file looks like a keystore.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT_DIR"

command -v git >/dev/null 2>&1 || { echo "FAIL: git not found" >&2; exit 1; }
command -v python3 >/dev/null 2>&1 || { echo "FAIL: python3 not found" >&2; exit 1; }

tracked="$(git ls-files)"

# --- 1. path-level check ---------------------------------------------------
path_hits="$(
  printf '%s\n' "$tracked" \
    | grep -E '(^|/)(id-secp|id-bls)$|\.keystore$|(^|/)keys/[^/]+\.json$' \
    || true
)"

if [[ -n "$path_hits" ]]; then
  echo "FAIL: tracked files that look like validator keys (H-08):"
  printf '  %s\n' $path_hits
  echo "  Generate per node instead of shipping them:"
  echo "  deploy/RUNBOOK-NEW-VALIDATOR.md step 3"
  exit 1
fi

# --- 2. shape-level check --------------------------------------------------
# Keystore JSON is small and always has this triple. Read only the first 64 KB
# of each candidate so a stray large JSON blob cannot make this slow.
shape_hits="$(
  python3 - "$tracked" <<'PY'
import json
import sys

names = sys.argv[1].splitlines()

for name in names:
    if not name.endswith(".json"):
        continue
    try:
        with open(name, "rb") as fh:
            head = fh.read(65536)
        doc = json.loads(head)
    except (OSError, UnicodeDecodeError, json.JSONDecodeError):
        continue
    if not isinstance(doc, dict):
        continue
    if {"cipher", "ciphertext", "kdf"} <= set(doc):
        print(name)
PY
)"

if [[ -n "$shape_hits" ]]; then
  echo "FAIL: tracked JSON files with keystore structure (cipher/ciphertext/kdf), H-08:"
  printf '  %s\n' $shape_hits
  echo "  A keystore in the repo is a node identity anyone can sign with."
  exit 1
fi

echo "PASS: no keystore files are tracked (path scan + JSON-shape scan, $(printf '%s\n' "$tracked" | wc -l | tr -d ' ') files)"
