#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ARCHIVE="${1:-${SNAPSHOT_PATH:-}}"
RESTORE_DRILL_DIR="${RESTORE_DRILL_DIR:-}"
EXTRACT_FULL="${EXTRACT_FULL:-0}"

pass_count=0
fail_count=0

pass() {
  pass_count=$((pass_count + 1))
  printf '[PASS] %s\n' "$1"
}

fail() {
  fail_count=$((fail_count + 1))
  printf '[FAIL] %s\n' "$1"
}

usage() {
  cat <<'EOF'
Usage:
  deploy/scripts/drill-node-recovery-snapshot.sh <snapshot.tar[.zst]>

Purpose:
  Run a non-destructive recovery drill for a Meritium full-node snapshot.
  By default it verifies checksum/shape and extracts only critical forkpoint
  files into a scratch directory. Set EXTRACT_FULL=1 only on a standby host to
  extract the full archive into RESTORE_DRILL_DIR.

Environment:
  RESTORE_DRILL_DIR  Scratch destination. Defaults to mktemp.
  EXTRACT_FULL       Set to 1 for full archive extraction. Default: 0.
EOF
}

if [[ -z "$ARCHIVE" || "${ARCHIVE:-}" == "-h" || "${ARCHIVE:-}" == "--help" ]]; then
  usage
  exit 2
fi

if [[ ! -f "$ARCHIVE" ]]; then
  fail "archive does not exist: $ARCHIVE"
  printf '\nSummary: PASS=%d FAIL=%d\n' "$pass_count" "$fail_count"
  exit 1
fi

if [[ -z "$RESTORE_DRILL_DIR" ]]; then
  RESTORE_DRILL_DIR="$(mktemp -d "${TMPDIR:-/tmp}/meritium-restore-drill.XXXXXX")"
else
  mkdir -p "$RESTORE_DRILL_DIR"
fi

if find "$RESTORE_DRILL_DIR" -mindepth 1 -maxdepth 1 | grep -q .; then
  fail "RESTORE_DRILL_DIR must be empty: $RESTORE_DRILL_DIR"
  printf '\nSummary: PASS=%d FAIL=%d\n' "$pass_count" "$fail_count"
  exit 1
fi

sha_file="$ARCHIVE.sha256"
if [[ -f "$sha_file" ]]; then
  if command -v sha256sum >/dev/null 2>&1; then
    (cd "$(dirname "$ARCHIVE")" && sha256sum -c "$(basename "$sha_file")")
  elif command -v shasum >/dev/null 2>&1; then
    expected="$(awk '{print $1}' "$sha_file")"
    actual="$(shasum -a 256 "$ARCHIVE" | awk '{print $1}')"
    [[ "$expected" == "$actual" ]]
  else
    fail "sha256sum or shasum is required when $sha_file exists"
    printf '\nSummary: PASS=%d FAIL=%d\n' "$pass_count" "$fail_count"
    exit 1
  fi
  pass "snapshot checksum verified"
else
  pass "snapshot checksum skipped (no .sha256 file)"
fi

"$ROOT_DIR/deploy/scripts/check-node-recovery-snapshot.sh" "$ARCHIVE"
pass "snapshot shape verified"

tar_extract=(tar -xf "$ARCHIVE")
if ! tar -tf "$ARCHIVE" >/dev/null 2>&1; then
  if ! command -v zstd >/dev/null 2>&1; then
    fail "zstd is required to extract zstd-compressed archive"
    printf '\nSummary: PASS=%d FAIL=%d\n' "$pass_count" "$fail_count"
    exit 1
  fi
  tar_extract=(tar -I zstd -xf "$ARCHIVE")
fi

if [[ "$EXTRACT_FULL" == "1" ]]; then
  "${tar_extract[@]}" -C "$RESTORE_DRILL_DIR"
  pass "full archive extracted into restore drill directory"
else
  "${tar_extract[@]}" -C "$RESTORE_DRILL_DIR" \
    config/forkpoint.genesis.toml \
    config/forkpoint.genesis.rlp
  pass "critical forkpoint files extracted"
fi

for required in \
  "$RESTORE_DRILL_DIR/config/forkpoint.genesis.toml" \
  "$RESTORE_DRILL_DIR/config/forkpoint.genesis.rlp"; do
  if [[ -s "$required" ]]; then
    pass "extracted non-empty $(basename "$required")"
  else
    fail "missing or empty extracted file: $required"
  fi
done

cat > "$RESTORE_DRILL_DIR/RESTORE_DRILL_PROOF.txt" <<EOF
Meritium Snapshot Restore Drill
===============================
Created: $(date -u +%Y-%m-%dT%H:%M:%SZ)
Archive: $ARCHIVE
Mode: $(if [[ "$EXTRACT_FULL" == "1" ]]; then printf 'full'; else printf 'critical-files'; fi)
Destination: $RESTORE_DRILL_DIR
EOF
pass "restore drill proof written"

printf '\nRestore drill directory: %s\n' "$RESTORE_DRILL_DIR"
printf 'Summary: PASS=%d FAIL=%d\n' "$pass_count" "$fail_count"
if [[ "$fail_count" -ne 0 ]]; then
  exit 1
fi
