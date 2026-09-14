#!/usr/bin/env bash
set -euo pipefail

BUNDLE="${1:-${BUNDLE_PATH:-}}"
RESTORE_DRILL_DIR="${RESTORE_DRILL_DIR:-}"
RESTORE_TRIEDB="${RESTORE_TRIEDB:-0}"
MONAD_MPT_BIN="${MONAD_MPT_BIN:-monad-mpt}"
TRIEDB_STORAGE_SIZE="${TRIEDB_STORAGE_SIZE:-600G}"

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
  deploy/scripts/drill-portable-node-recovery-bundle.sh <bundle.tar.zst>

Purpose:
  Verify and optionally restore a portable Meritium recovery bundle created by
  create-portable-node-recovery-bundle.sh.

Environment:
  RESTORE_DRILL_DIR    Scratch destination. Defaults to mktemp.
  RESTORE_TRIEDB       Set to 1 to run monad-mpt --restore. Default: 0.
  MONAD_MPT_BIN        monad-mpt binary path when RESTORE_TRIEDB=1.
  TRIEDB_STORAGE_SIZE  Sparse target size for restored triedb. Default: 600G.

When RESTORE_TRIEDB=1, the host must have enough disk and hugepage/memlock
capacity for monad-mpt restore.
EOF
}

if [[ -z "$BUNDLE" || "${BUNDLE:-}" == "-h" || "${BUNDLE:-}" == "--help" ]]; then
  usage
  exit 2
fi

if [[ ! -f "$BUNDLE" ]]; then
  fail "bundle does not exist: $BUNDLE"
  printf '\nSummary: PASS=%d FAIL=%d\n' "$pass_count" "$fail_count"
  exit 1
fi

if [[ -z "$RESTORE_DRILL_DIR" ]]; then
  RESTORE_DRILL_DIR="$(mktemp -d "${TMPDIR:-/tmp}/meritium-portable-restore.XXXXXX")"
else
  mkdir -p "$RESTORE_DRILL_DIR"
fi

if find "$RESTORE_DRILL_DIR" -mindepth 1 -maxdepth 1 | grep -q .; then
  fail "RESTORE_DRILL_DIR must be empty: $RESTORE_DRILL_DIR"
  printf '\nSummary: PASS=%d FAIL=%d\n' "$pass_count" "$fail_count"
  exit 1
fi

sha_file="$BUNDLE.sha256"
if [[ -f "$sha_file" ]]; then
  (cd "$(dirname "$BUNDLE")" && sha256sum -c "$(basename "$sha_file")")
  pass "bundle checksum verified"
else
  pass "bundle checksum skipped (no .sha256 file)"
fi

tar_list=(tar -tf "$BUNDLE")
tar_extract=(tar -xf "$BUNDLE")
if ! entries="$("${tar_list[@]}" 2>/dev/null)"; then
  tar_list=(tar -I zstd -tf "$BUNDLE")
  tar_extract=(tar -I zstd -xf "$BUNDLE")
  entries="$("${tar_list[@]}")"
fi

grep -Eq '(^|.*/)triedb\.monad-mpt\.archive\.zst$' <<<"$entries" && pass "contains portable triedb archive" || fail "missing portable triedb archive"
grep -Eq '(^|.*/)data/ledger(/|$)' <<<"$entries" && pass "contains data/ledger/" || fail "missing data/ledger/"
grep -Eq '(^|.*/)config/forkpoint\.genesis\.toml$' <<<"$entries" && pass "contains config/forkpoint.genesis.toml" || fail "missing config/forkpoint.genesis.toml"
grep -Eq '(^|.*/)config/forkpoint\.genesis\.rlp$' <<<"$entries" && pass "contains config/forkpoint.genesis.rlp" || fail "missing config/forkpoint.genesis.rlp"

if [[ "$fail_count" -ne 0 ]]; then
  printf '\nSummary: PASS=%d FAIL=%d\n' "$pass_count" "$fail_count"
  exit 1
fi

"${tar_extract[@]}" -C "$RESTORE_DRILL_DIR"
pass "bundle extracted"

if [[ "$RESTORE_TRIEDB" == "1" ]]; then
  mkdir -p "$RESTORE_DRILL_DIR/triedb"
  truncate -s "$TRIEDB_STORAGE_SIZE" "$RESTORE_DRILL_DIR/triedb/test.db"
  "$MONAD_MPT_BIN" \
    --storage "$RESTORE_DRILL_DIR/triedb/test.db" \
    --restore "$RESTORE_DRILL_DIR/triedb.monad-mpt.archive.zst" \
    --yes \
    >"$RESTORE_DRILL_DIR/monad-mpt-restore.log" 2>&1
  pass "triedb restored with monad-mpt"
fi

cat > "$RESTORE_DRILL_DIR/PORTABLE_RESTORE_DRILL_PROOF.txt" <<EOF
Meritium Portable Restore Drill
===============================
Created: $(date -u +%Y-%m-%dT%H:%M:%SZ)
Bundle: $BUNDLE
Restore triedb: $RESTORE_TRIEDB
Destination: $RESTORE_DRILL_DIR
EOF
pass "portable restore drill proof written"

printf '\nRestore drill directory: %s\n' "$RESTORE_DRILL_DIR"
printf 'Summary: PASS=%d FAIL=%d\n' "$pass_count" "$fail_count"
if [[ "$fail_count" -ne 0 ]]; then
  exit 1
fi
