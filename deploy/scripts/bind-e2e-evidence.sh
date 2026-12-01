#!/usr/bin/env bash
set -euo pipefail

# P0-09: Bind E2E evidence files to source commit + manifest hash.
#
# Usage:
#   deploy/scripts/bind-e2e-evidence.sh <evidence_file> <evidence_type> [result]
#
# Creates a companion <evidence_file>.evidence.json with:
#   - artifact_sha256 (hash of the evidence file)
#   - source_commit (current git HEAD)
#   - protocol_manifest_sha256 (current manifest hash)
#   - timestamp_utc, result, class
#
# Verification mode:
#   deploy/scripts/bind-e2e-evidence.sh --verify <evidence_file>
#
# Class is set via EVIDENCE_CLASS env (default: local).

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
MANIFEST="$ROOT_DIR/deploy/protocol/protocol-manifest.v1.json"
EVIDENCE_CLASS="${EVIDENCE_CLASS:-local}"

usage() {
  echo "Usage: $0 <evidence_file> <evidence_type> [result]" >&2
  echo "       $0 --verify <evidence_file>" >&2
  echo "Types: forge-test, sdk-test, rust-test, anvil-smoke, deployment, snapshot" >&2
  exit 2
}

[[ $# -ge 2 ]] || usage

if [[ "$1" == "--verify" ]]; then
  FILE="$2"
  BINDING="${FILE}.evidence.json"
  [[ -f "$FILE" ]] || { echo "FAIL: evidence file missing: $FILE" >&2; exit 1; }
  [[ -f "$BINDING" ]] || { echo "FAIL: binding missing: $BINDING" >&2; exit 1; }
  command -v jq >/dev/null 2>&1 || { echo "jq required" >&2; exit 1; }

  EXPECTED_HASH=$(jq -r '.artifact_sha256' "$BINDING")
  if command -v sha256sum >/dev/null 2>&1; then
    ACTUAL_HASH=$(sha256sum "$FILE" | awk '{print $1}')
  else
    ACTUAL_HASH=$(shasum -a 256 "$FILE" | awk '{print $1}')
  fi

  if [[ "$EXPECTED_HASH" == "$ACTUAL_HASH" ]]; then
    echo "PASS: $FILE hash matches binding ($ACTUAL_HASH)"
    exit 0
  else
    echo "FAIL: $FILE hash mismatch (expected=$EXPECTED_HASH actual=$ACTUAL_HASH)"
    exit 1
  fi
fi

FILE="$1"
TYPE="$2"
RESULT="${3:-PASS}"

[[ -f "$FILE" ]] || { echo "FAIL: evidence file missing: $FILE" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "jq required" >&2; exit 1; }

# Compute artifact hash
if command -v sha256sum >/dev/null 2>&1; then
  ARTIFACT_HASH=$(sha256sum "$FILE" | awk '{print $1}')
else
  ARTIFACT_HASH=$(shasum -a 256 "$FILE" | awk '{print $1}')
fi

# Compute manifest hash
if command -v sha256sum >/dev/null 2>&1; then
  MANIFEST_HASH=$(sha256sum "$MANIFEST" | awk '{print $1}')
else
  MANIFEST_HASH=$(shasum -a 256 "$MANIFEST" | awk '{print $1}')
fi

# Get git commit
SOURCE_COMMIT=$(git -C "$ROOT_DIR" rev-parse HEAD 2>/dev/null || echo "unknown")

# Timestamp
TIMESTAMP=$(date -u +%Y-%m-%dT%H:%M:%SZ)

# Relative path from ROOT_DIR
REL_PATH="${FILE#$ROOT_DIR/}"

BINDING="${FILE}.evidence.json"

jq -n \
  --arg type "$TYPE" \
  --arg path "$REL_PATH" \
  --arg hash "$ARTIFACT_HASH" \
  --arg commit "$SOURCE_COMMIT" \
  --arg manifest "$MANIFEST_HASH" \
  --arg ts "$TIMESTAMP" \
  --arg result "$RESULT" \
  --arg class "$EVIDENCE_CLASS" \
  '{
    evidence_type: $type,
    artifact_path: $path,
    artifact_sha256: $hash,
    source_commit: $commit,
    protocol_manifest_sha256: $manifest,
    timestamp_utc: $ts,
    result: $result,
    class: $class
  }' > "$BINDING"

echo "PASS: binding created: $BINDING"
echo "  type=$TYPE result=$RESULT class=$EVIDENCE_CLASS"
echo "  artifact_sha256=$ARTIFACT_HASH"
echo "  source_commit=$SOURCE_COMMIT"
echo "  manifest_sha256=$MANIFEST_HASH"
