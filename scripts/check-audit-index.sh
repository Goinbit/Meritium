#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPORTS_DIR="$ROOT_DIR/audit/reports"
INDEX_FILE="$REPORTS_DIR/INDEX.md"

if [[ ! -f "$INDEX_FILE" ]]; then
  echo "ERROR: missing index file: $INDEX_FILE"
  exit 1
fi

tmp_actual="$(mktemp)"
tmp_indexed="$(mktemp)"
cleanup() {
  rm -f "$tmp_actual" "$tmp_indexed"
}
trap cleanup EXIT

# Actual report files on disk (excluding the index itself)
find "$REPORTS_DIR" -maxdepth 1 -type f -name '*.md' ! -name 'INDEX.md' -print \
  | sed 's|.*/||' \
  | sort -u > "$tmp_actual"

# Files referenced in index (lines like: - `file.md`)
grep -oE '`[^`]+\.md`' "$INDEX_FILE" \
  | tr -d '`' \
  | sort -u > "$tmp_indexed"

missing_in_index="$(comm -23 "$tmp_actual" "$tmp_indexed" || true)"
missing_on_disk="$(comm -13 "$tmp_actual" "$tmp_indexed" || true)"

if [[ -n "$missing_in_index" ]]; then
  echo "ERROR: report files missing from INDEX.md:"
  echo "$missing_in_index" | sed 's/^/  - /'
fi

if [[ -n "$missing_on_disk" ]]; then
  echo "ERROR: INDEX.md references files that do not exist on disk:"
  echo "$missing_on_disk" | sed 's/^/  - /'
fi

if [[ -n "$missing_in_index" || -n "$missing_on_disk" ]]; then
  exit 1
fi

echo "OK: audit report index is in sync ($REPORTS_DIR)"
