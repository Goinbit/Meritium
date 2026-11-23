#!/usr/bin/env bash
set -euo pipefail

# Validate release metadata JSON (skeleton) against protocol manifest and basic expectations.
# Usage: deploy/scripts/check-release-metadata.sh [path/to/release-metadata.json]

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
META="${1:-}"
MANIFEST="$ROOT_DIR/deploy/protocol/protocol-manifest.v1.json"

pass_count=0
fail_count=0
warn_count=0
pass() { pass_count=$((pass_count + 1)); printf '[PASS] %s\n' "$1"; }
fail() { fail_count=$((fail_count + 1)); printf '[FAIL] %s\n' "$1"; }
warn() { warn_count=$((warn_count + 1)); printf '[WARN] %s\n' "$1"; }

[[ -n "$META" ]] || { echo "usage: $0 <release-metadata.json>" >&2; exit 2; }
[[ -f "$META" ]] || { fail "metadata file missing: $META"; printf '\nSummary: PASS=%d FAIL=%d WARN=%d\n' "$pass_count" "$fail_count" "$warn_count"; exit 1; }
command -v jq >/dev/null 2>&1 || { fail "jq required"; exit 1; }

if jq empty "$META" >/dev/null 2>&1; then
  pass "release metadata JSON syntax valid"
else
  fail "release metadata JSON syntax invalid"
  printf '\nSummary: PASS=%d FAIL=%d WARN=%d\n' "$pass_count" "$fail_count" "$warn_count"
  exit 1
fi

for k in version status created_at repo_commit submodules protocol_manifest_version protocol_manifest_sha256 networks known_open waivers; do
  if jq -e --arg k "$k" 'has($k)' "$META" >/dev/null 2>&1; then
    pass "key present: $k"
  else
    fail "missing key: $k"
  fi
done

if [[ -f "$MANIFEST" ]]; then
  exp_sha=""
  if command -v sha256sum >/dev/null 2>&1; then exp_sha=$(sha256sum "$MANIFEST" | awk '{print $1}'); elif command -v shasum >/dev/null 2>&1; then exp_sha=$(shasum -a 256 "$MANIFEST" | awk '{print $1}'); fi
  got_sha=$(jq -r '.protocol_manifest_sha256 // empty' "$META")
  if [[ -n "$exp_sha" && -n "$got_sha" && "$exp_sha" == "$got_sha" ]]; then
    pass "protocol_manifest_sha256 matches current manifest ($got_sha)"
  elif [[ -n "$exp_sha" && -n "$got_sha" ]]; then
    warn "protocol_manifest_sha256 differs from current manifest (metadata=$got_sha current=$exp_sha)"
  else
    warn "cannot compare protocol_manifest_sha256"
  fi
else
  warn "manifest not found for comparison: $MANIFEST"
fi

# Basic sanity: repo commit format if present
rc=$(jq -r '.repo_commit // empty' "$META")
if [[ -n "$rc" ]]; then
  if [[ "$rc" =~ ^[0-9a-f]{7,40}$ ]]; then pass "repo_commit looks like git hash"; else warn "repo_commit format unexpected: $rc"; fi
fi

# Waivers consistency hint
waivers_count=$(jq -r '.waivers | length' "$META" 2>/dev/null || echo 0)
known_open_count=$(jq -r '.known_open | length' "$META" 2>/dev/null || echo 0)
if [[ "$waivers_count" -gt 0 ]]; then
  warn "metadata declares $waivers_count waiver(s); ensure each is approved and time-bounded"
fi
pass "known_open entries: $known_open_count"

# artifact_hashes is optional but recommended
if jq -e 'has("artifact_hashes")' "$META" >/dev/null 2>&1; then
  ah=$(jq -r '.artifact_hashes | length' "$META" 2>/dev/null || echo 0)
  if [[ "$ah" -gt 0 ]]; then pass "artifact_hashes present ($ah entries)"; else warn "artifact_hashes empty (recommended for release candidates)"; fi
else
  warn "artifact_hashes key missing (recommended)"
fi

printf '\nSummary: PASS=%d FAIL=%d WARN=%d\n' "$pass_count" "$fail_count" "$warn_count"
[[ "$fail_count" -eq 0 ]] || exit 1
exit 0
