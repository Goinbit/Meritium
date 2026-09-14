#!/usr/bin/env bash
set -euo pipefail

ARCHIVE="${1:-${SNAPSHOT_PATH:-}}"

pass_count=0
fail_count=0
warn_count=0

pass() {
  pass_count=$((pass_count + 1))
  printf '[PASS] %s\n' "$1"
}

fail() {
  fail_count=$((fail_count + 1))
  printf '[FAIL] %s\n' "$1"
}

warn() {
  warn_count=$((warn_count + 1))
  printf '[WARN] %s\n' "$1"
}

usage() {
  cat <<'EOF'
Usage:
  deploy/scripts/check-node-recovery-snapshot.sh <snapshot.tar[.zst]>

Purpose:
  Verify that a recovery artifact is a full Meritium node snapshot, not only a
  monad-mpt triedb archive. A full recovery snapshot must contain:
    - triedb/
    - data/ledger/
    - config/forkpoint.genesis.toml
    - config/forkpoint.genesis.rlp
EOF
}

if [[ -z "$ARCHIVE" ]]; then
  usage
  exit 2
fi

if [[ ! -f "$ARCHIVE" ]]; then
  fail "archive does not exist: $ARCHIVE"
  printf '\nSummary: PASS=%d FAIL=%d WARN=%d\n' "$pass_count" "$fail_count" "$warn_count"
  exit 1
fi

if ! command -v tar >/dev/null 2>&1; then
  fail "tar command is required"
  printf '\nSummary: PASS=%d FAIL=%d WARN=%d\n' "$pass_count" "$fail_count" "$warn_count"
  exit 1
fi

list_plain() {
  tar -tf "$ARCHIVE" 2>/dev/null
}

list_zstd() {
  tar -I zstd -tf "$ARCHIVE" 2>/dev/null
}

entries=""
format="unknown"

if entries="$(list_plain)"; then
  format="plain-tar"
elif command -v zstd >/dev/null 2>&1 && entries="$(list_zstd)"; then
  format="zstd-tar"
else
  fail "archive is not readable by tar or tar+zstd: $ARCHIVE"
  printf '\nSummary: PASS=%d FAIL=%d WARN=%d\n' "$pass_count" "$fail_count" "$warn_count"
  exit 1
fi

pass "archive is readable ($format)"

has_entry_prefix() {
  local prefix="${1%/}"
  grep -Eq "(^|.*/)$prefix(/|$)" <<<"$entries"
}

has_entry_exact() {
  local path="$1"
  grep -Eq "(^|.*/)$path$" <<<"$entries"
}

top_levels="$(printf '%s\n' "$entries" | awk -F/ '{print $1}' | sort -u | tr '\n' ' ')"
printf 'Top-level entries: %s\n' "$top_levels"

if [[ "$top_levels" =~ (^|[[:space:]])cnv([[:space:]]|$) ]] &&
   [[ "$top_levels" =~ (^|[[:space:]])seq([[:space:]]|$) ]] &&
   ! [[ "$top_levels" =~ (^|[[:space:]])data([[:space:]]|$) ]]; then
  fail "archive looks like monad-mpt triedb archive only (cnv/ + seq/), not a full node snapshot"
fi

if has_entry_prefix "triedb/"; then
  pass "contains triedb/"
else
  fail "missing triedb/"
fi

if has_entry_prefix "data/ledger/"; then
  pass "contains data/ledger/"
else
  fail "missing data/ledger/"
fi

if has_entry_exact "config/forkpoint.genesis.toml"; then
  pass "contains config/forkpoint.genesis.toml"
else
  fail "missing config/forkpoint.genesis.toml"
fi

if has_entry_exact "config/forkpoint.genesis.rlp"; then
  pass "contains config/forkpoint.genesis.rlp"
else
  fail "missing config/forkpoint.genesis.rlp"
fi

if ! has_entry_prefix "data/ledger/bodies/"; then
  warn "cannot confirm ledger bodies; archive may not include committed payload bodies"
fi

printf '\nSummary: PASS=%d FAIL=%d WARN=%d\n' "$pass_count" "$fail_count" "$warn_count"
if [[ "$fail_count" -ne 0 ]]; then
  exit 1
fi
