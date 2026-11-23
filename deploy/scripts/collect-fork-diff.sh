#!/usr/bin/env bash
set -euo pipefail

# Collect monad-fork submodule status/diff snapshots for P1-05 / release evidence.
# Usage:
#   deploy/scripts/collect-fork-diff.sh [output-dir]
# Default output-dir: reports/audit/<today>/fork-diff

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DATE_UTC="$(date -u +%Y-%m-%d)"
OUT_DIR="${1:-$ROOT_DIR/reports/audit/$DATE_UTC/fork-diff}"
mkdir -p "$OUT_DIR"

summary="$OUT_DIR/summary.txt"
{
  echo "# monad-fork diff snapshot"
  echo "generated_at_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "repo_commit=$(git -C "$ROOT_DIR" rev-parse HEAD 2>/dev/null || echo unknown)"
  echo
} > "$summary"

collect_one() {
  local name="$1" path="$2" slug="$3"
  local dir="$ROOT_DIR/$path"
  {
    echo "## $name ($path)"
    if [[ ! -d "$dir/.git" && ! -f "$dir/.git" ]]; then
      echo "missing_submodule=true"
      echo
      return
    fi
    echo "head=$(git -C "$dir" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "head_subject=$(git -C "$dir" log -1 --pretty=%s 2>/dev/null || echo unknown)"
    echo "status_porcelain:"
    git -C "$dir" status --porcelain=v1 2>/dev/null || true
    echo
  } >> "$summary"

  git -C "$dir" status --porcelain=v1 > "$OUT_DIR/${slug}.status.txt" 2>/dev/null || true
  git -C "$dir" diff --stat > "$OUT_DIR/${slug}.diffstat.txt" 2>/dev/null || true
  git -C "$dir" diff > "$OUT_DIR/${slug}.diff.patch" 2>/dev/null || true
  git -C "$dir" diff --cached --stat > "$OUT_DIR/${slug}.cached-diffstat.txt" 2>/dev/null || true
  git -C "$dir" diff --cached > "$OUT_DIR/${slug}.cached.diff.patch" 2>/dev/null || true
}

collect_one "monad" "monad-fork/monad" "monad"
collect_one "monad-bft" "monad-fork/monad-bft" "monad-bft"

# Index of produced files
( cd "$OUT_DIR" && ls -1 > files.txt )

echo "wrote fork diff snapshot to $OUT_DIR"
