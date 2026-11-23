#!/usr/bin/env bash
set -euo pipefail

# Best-effort Prometheus alert rule syntax check (P0-08/P0-09).
# Requires promtool (prometheus package). Exits 0 with warning if unavailable.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT_DIR"

pass() { printf '[PASS] %s\n' "$1"; }
warn() { printf '[WARN] %s\n' "$1"; }
fail() { printf '[FAIL] %s\n' "$1"; exit 1; }

if ! command -v promtool >/dev/null 2>&1; then
  warn "promtool not installed; skipping alert rule syntax checks"
  exit 0
fi

files=(
  deploy/prometheus-rules/meritium-alerts.yml
  deploy/prometheus-rules/meritium-protocol-alerts.yml
)
rc=0
for f in "${files[@]}"; do
  if [[ -f "$f" ]]; then
    if promtool check rules "$f"; then
      pass "promtool check rules: $f"
    else
      printf '[FAIL] promtool check rules: %s\n' "$f"
      rc=1
    fi
  else
    warn "missing rules file: $f"
  fi
done
exit $rc
