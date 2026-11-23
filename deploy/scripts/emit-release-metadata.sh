#!/usr/bin/env bash
set -euo pipefail

# Emit protocol release metadata per reports/audit/2026-11-11/protocol-release-bundle-schema.md
# Usage:
#   deploy/scripts/emit-release-metadata.sh [--out <file>] [--status <draft|candidate|released>] [--version <vX.Y.Z>]
#
# Includes protocol manifest hash, repo/submodule commits, and active waiver IDs (if any).

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
MANIFEST="$ROOT_DIR/deploy/protocol/protocol-manifest.v1.json"
WAIVER_FILE="$ROOT_DIR/deploy/mainnet/waivers/active.md"

OUT=""
STATUS="draft"
VERSION=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --out) OUT="$2"; shift 2 ;;
    --status) STATUS="$2"; shift 2 ;;
    --version) VERSION="$2"; shift 2 ;;
    -h|--help)
      grep '^#' "$0" | sed 's/^# \{0,1\}//' | head -20
      exit 0 ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done

command -v jq >/dev/null 2>&1 || { echo "jq required" >&2; exit 1; }
[[ -f "$MANIFEST" ]] || { echo "manifest missing: $MANIFEST" >&2; exit 1; }

sha256_file() {
  local f="$1"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$f" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$f" | awk '{print $1}'
  else
    echo "need sha256sum or shasum" >&2
    exit 1
  fi
}

MANIFEST_SHA=$(sha256_file "$MANIFEST")
MANIFEST_VER=$(jq -r '.manifest_version // "unknown"' "$MANIFEST")
NOW=$(date -u +%Y-%m-%dT%H:%M:%SZ)
REPO_COMMIT=$(git -C "$ROOT_DIR" rev-parse HEAD 2>/dev/null || echo "")

SUB_MONAD=""
SUB_MONAD_BFT=""
if [[ -d "$ROOT_DIR/monad-fork/monad/.git" || -f "$ROOT_DIR/monad-fork/monad/.git" ]]; then
  SUB_MONAD=$(git -C "$ROOT_DIR/monad-fork/monad" rev-parse HEAD 2>/dev/null || echo "")
fi
if [[ -d "$ROOT_DIR/monad-fork/monad-bft/.git" || -f "$ROOT_DIR/monad-fork/monad-bft/.git" ]]; then
  SUB_MONAD_BFT=$(git -C "$ROOT_DIR/monad-fork/monad-bft" rev-parse HEAD 2>/dev/null || echo "")
fi

WAIVERS_JSON='[]'
if [[ -f "$WAIVER_FILE" ]]; then
  WAIVERS_JSON=$( (grep -E '^- (M|H)-[0-9]+:' "$WAIVER_FILE" || true) | sed -E 's/^- ((M|H)-[0-9]+):.*/\1/' | sort -u | jq -Rsc 'split("\n") | map(select(length>0))' )
fi

# Known open items (static snapshot reference; update as decisions resolve)
KNOWN_OPEN_JSON=$(jq -nc '["O-001","O-002","O-003","O-004","O-005","O-006","O-007","M-06","M-08","H-05","H-07"]')

json=$(jq -n \
  --arg version "$VERSION" \
  --arg status "$STATUS" \
  --arg created_at "$NOW" \
  --arg repo_commit "$REPO_COMMIT" \
  --arg sub_monad "$SUB_MONAD" \
  --arg sub_monad_bft "$SUB_MONAD_BFT" \
  --arg manifest_ver "$MANIFEST_VER" \
  --arg manifest_sha "$MANIFEST_SHA" \
  --argjson waivers "$WAIVERS_JSON" \
  --argjson known_open "$KNOWN_OPEN_JSON" \
  '{
    version: $version,
    status: $status,
    created_at: $created_at,
    repo_commit: $repo_commit,
    submodules: {
      "monad-fork/monad": $sub_monad,
      "monad-fork/monad-bft": $sub_monad_bft
    },
    protocol_manifest_version: $manifest_ver,
    protocol_manifest_sha256: $manifest_sha,
    networks: {
      devnet: { chain_id: 20260401 },
      testnet: { chain_id: 5067844 },
      mainnet: { chain_id: 888 }
    },
    artifact_hashes: {},
    known_open: $known_open,
    waivers: $waivers
  }')

if [[ -n "$OUT" ]]; then
  mkdir -p "$(dirname "$OUT")"
  printf '%s\n' "$json" > "$OUT"
  echo "wrote $OUT" >&2
else
  printf '%s\n' "$json"
fi
