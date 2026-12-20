#!/usr/bin/env bash
set -euo pipefail

# Capture a local release-readiness snapshot (P0-09/P1-08 evidence aid).
# Runs available repo checks and records outputs + hashes. Does NOT claim
# E2E/runtime/deployment closure.
#
# Usage:
#   deploy/scripts/release-readiness-snapshot.sh [output-dir]
#   STRICT_ARTIFACTS=1 deploy/scripts/release-readiness-snapshot.sh [output-dir]

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DATE_UTC="$(date -u +%Y%m%dT%H%M%SZ)"
OUT_DIR="${1:-$ROOT_DIR/reports/audit/release-readiness-$DATE_UTC}"
mkdir -p "$OUT_DIR"

STRICT_ARTIFACTS="${STRICT_ARTIFACTS:-0}"
export STRICT_ARTIFACTS

run_check() {
  local name="$1"; shift
  local out="$OUT_DIR/${name}.log"
  local rc=0
  echo "==> $name"
  if "$@" >"$out" 2>&1; then
    rc=0
  else
    rc=$?
  fi
  echo "$rc" > "$OUT_DIR/${name}.rc"
  tail -n 20 "$out" || true
  return 0
}

# Core checks (best-effort availability)
run_check validate-protocol-manifest "$ROOT_DIR/deploy/scripts/validate-protocol-manifest.sh"
run_check check-mainnet-blockers "$ROOT_DIR/deploy/scripts/check-mainnet-blockers.sh"
run_check protocol-check "$ROOT_DIR/deploy/scripts/protocol-check.sh"
run_check check-contract-artifacts "$ROOT_DIR/deploy/scripts/check-contract-artifacts.sh"
run_check check-permissions-config "$ROOT_DIR/deploy/scripts/check-permissions-config.sh"
run_check check-release-metadata-sh-syntax bash -n "$ROOT_DIR/deploy/scripts/check-release-metadata.sh"

# Optional helper checks
if compgen -G "$ROOT_DIR/deploy/deployments/*.json" > /dev/null; then
  run_check check-deployment-evidence "$ROOT_DIR/deploy/scripts/check-deployment-evidence.sh" "$ROOT_DIR"/deploy/deployments/*.json
fi
run_check check-alert-rules "$ROOT_DIR/deploy/scripts/check-alert-rules.sh" || true

# Metadata emission sample
if "$ROOT_DIR/deploy/scripts/emit-release-metadata.sh" --status snapshot --out "$OUT_DIR/release-metadata.sample.json" >"$OUT_DIR/emit-release-metadata.log" 2>&1; then
  echo 0 > "$OUT_DIR/emit-release-metadata.rc"
  run_check check-release-metadata-sample "$ROOT_DIR/deploy/scripts/check-release-metadata.sh" "$OUT_DIR/release-metadata.sample.json"
else
  echo $? > "$OUT_DIR/emit-release-metadata.rc"
fi

# Optional fork diff snapshot (P1-05 provenance aid)
if [[ "${COLLECT_FORK_DIFF:-0}" == "1" && -x "$ROOT_DIR/deploy/scripts/collect-fork-diff.sh" ]]; then
  run_check collect-fork-diff "$ROOT_DIR/deploy/scripts/collect-fork-diff.sh" "$OUT_DIR/fork-diff"
fi

# P0-09: hash-bind every check log to source commit + protocol manifest.
# Each <name>.log gets a <name>.log.evidence.json companion (artifact sha256,
# source commit, manifest sha256, result, class), then the loop is closed by
# re-verifying every binding against its artifact. Set BIND_EVIDENCE=0 to
# skip (e.g. when jq is unavailable in a minimal environment).
if [[ "${BIND_EVIDENCE:-1}" == "1" && -x "$ROOT_DIR/deploy/scripts/bind-e2e-evidence.sh" ]]; then
  BIND="$ROOT_DIR/deploy/scripts/bind-e2e-evidence.sh"
  for log in "$OUT_DIR"/*.log; do
    [[ -e "$log" ]] || continue
    name="$(basename "$log" .log)"
    rc="$(cat "$OUT_DIR/${name}.rc" 2>/dev/null || echo 1)"
    result="PASS"
    [[ "$rc" != "0" ]] && result="FAIL"
    etype="snapshot"
    case "$name" in
      check-deployment-evidence) etype="deployment" ;;
    esac
    "$BIND" "$log" "$etype" "$result" || echo "WARN: evidence bind failed for $log" >&2
  done
  if command -v jq >/dev/null 2>&1; then
    for binding in "$OUT_DIR"/*.evidence.json; do
      [[ -e "$binding" ]] || continue
      "$BIND" --verify "${binding%.evidence.json}" || echo "WARN: evidence verify failed for $binding" >&2
    done
  fi
fi

# Hashes and context
{
  echo "generated_at_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "repo_commit=$(git -C "$ROOT_DIR" rev-parse HEAD 2>/dev/null || echo unknown)"
  echo "strict_artifacts=$STRICT_ARTIFACTS"
  echo "monad_fork_monad=$(git -C "$ROOT_DIR/monad-fork/monad" rev-parse HEAD 2>/dev/null || echo unknown)"
  echo "monad_fork_monad_bft=$(git -C "$ROOT_DIR/monad-fork/monad-bft" rev-parse HEAD 2>/dev/null || echo unknown)"
} > "$OUT_DIR/context.txt"

( cd "$OUT_DIR" && { sha256sum * 2>/dev/null || shasum -a 256 *; } > SHA256SUMS.txt ) || true

# Summary
python3 - "$OUT_DIR" <<'PY'
import glob, os, sys
out=sys.argv[1]
print('snapshot_dir='+out)
for rc in sorted(glob.glob(os.path.join(out,'*.rc'))):
    name=os.path.basename(rc)[:-3]
    val=open(rc).read().strip()
    print(f'{name}: rc={val}')
PY
echo "wrote release readiness snapshot to $OUT_DIR"
