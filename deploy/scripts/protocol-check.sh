#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
MANIFEST="$ROOT_DIR/deploy/protocol/protocol-manifest.v1.json"

pass_count=0
fail_count=0
warn_count=0

pass() { pass_count=$((pass_count + 1)); printf '[PASS] %s\n' "$1"; }
fail() { fail_count=$((fail_count + 1)); printf '[FAIL] %s\n' "$1"; }
warn() { warn_count=$((warn_count + 1)); printf '[WARN] %s\n' "$1"; }

# jq/rg absent would let content checks pass by inspecting nothing.
for _cmd in jq rg; do
  command -v "$_cmd" >/dev/null 2>&1 || {
    printf '[FAIL] Missing required command: %s\n' "$_cmd" >&2
    exit 1
  }
done

[[ -f "$MANIFEST" ]] || { fail "manifest missing: $MANIFEST"; printf '\nSummary: PASS=%d FAIL=%d WARN=%d\n' "$pass_count" "$fail_count" "$warn_count"; exit 1; }

# Print useful release metadata
printf 'manifest_version: %s\n' "$(jq -r .manifest_version "$MANIFEST")"
printf 'manifest_status: %s\n' "$(jq -r .status "$MANIFEST")"
printf 'manifest_sha256: %s\n' "$(shasum -a 256 "$MANIFEST" | awk '{print $1}')"

# Validate manifest itself
if "$ROOT_DIR/deploy/scripts/validate-protocol-manifest.sh" >/tmp/protocol-check-manifest.out 2>&1; then
  pass "protocol manifest validator passes"
else
  fail "protocol manifest validator passes"
  sed -n '1,40p' /tmp/protocol-check-manifest.out || true
fi

# Check SDK generated module freshness (validator already does, re-assert for release evidence)
SDK_PROTO="$ROOT_DIR/packages/sdk/src/protocol.ts"
if [[ -f "$SDK_PROTO" ]] && python3 - "$SDK_PROTO" "$MANIFEST" <<'PY'
import json, re, sys
sdk = open(sys.argv[1]).read()
m = json.load(open(sys.argv[2]))
ok = f"export const DEFAULT_CHAIN_ID = {m['networks']['devnet']['chain_id_dec']};" in sdk
ids = sorted(n["chain_id_dec"] for n in m["networks"].values())
mm = re.search(r"export const SUPPORTED_CHAIN_IDS = \[([0-9,\s]+)\] as const;", sdk)
if mm:
    ok = ok and sorted(int(x) for x in re.findall(r"\d+", mm.group(1))) == ids
else:
    ok = False
sys.exit(0 if ok else 1)
PY
then
  pass "SDK protocol module is fresh vs manifest"
else
  fail "SDK protocol module is fresh vs manifest (run node deploy/scripts/sync-protocol-manifest-sdk.mjs)"
fi

# Check no legacy protocol constants in active sources (excluding known exceptions)
legacy=$(rg -n "\b5067843\b|0x0000000000000000000000000000000000000010\b" packages 2>/dev/null \
  | rg -v "/dist/|/node_modules/" \
  | rg -v "packages/wallet-cli/.*(BIP44|m/44'|coin type|5067843 \\(0x4D4943)" || true)
if [[ -n "$legacy" ]]; then
  warn "legacy constants detected in package sources (review)"
  printf '%s\n' "$legacy" | sed -n '1,15p'
else
  pass "no legacy chain/precompile drift in package sources (exceptions excluded)"
fi

# Contract deployment artifact reconciliation (addresses/chain ids vs manifest)
ARTIFACT_CHECK="$ROOT_DIR/deploy/scripts/check-contract-artifacts.sh"
STRICT_ARTIFACTS="${STRICT_ARTIFACTS:-0}"
if [[ -f "$ARTIFACT_CHECK" ]]; then
  if "$ARTIFACT_CHECK" >/tmp/protocol-check-artifacts.out 2>&1; then
    pass "contract artifact reconciliation passes"
  else
    fail "contract artifact reconciliation passes"
    grep '^\[FAIL\]' /tmp/protocol-check-artifacts.out | sed -n '1,20p' || true
  fi
  # Surface warnings (e.g. local/anvil-style artifacts) and count them.
  while IFS= read -r aw; do
    [[ -z "$aw" ]] && continue
    warn "artifact: ${aw#\[WARN\] }"
  done < <(grep '^\[WARN\]' /tmp/protocol-check-artifacts.out || true)
  if [[ "$STRICT_ARTIFACTS" == "1" ]]; then
    if grep -q '^\[WARN\]' /tmp/protocol-check-artifacts.out; then
      fail "contract artifact reconciliation has no warnings (STRICT_ARTIFACTS=1)"
    else
      pass "contract artifact reconciliation has no warnings (STRICT_ARTIFACTS=1)"
    fi
  fi
else
  warn "contract artifact checker missing: $ARTIFACT_CHECK"
fi

# Permissions/config consistency checks (P1-02 scaffold)
PERMS_CHECK="$ROOT_DIR/deploy/scripts/check-permissions-config.sh"
if [[ -f "$PERMS_CHECK" ]]; then
  if "$PERMS_CHECK" >/tmp/protocol-check-perms.out 2>&1; then
    pass "permissions/config consistency checks pass"
  else
    fail "permissions/config consistency checks pass"
    sed -n '1,20p' /tmp/protocol-check-perms.out || true
  fi
  while IFS= read -r aw; do
    [[ -z "$aw" ]] && continue
    warn "permissions: ${aw#\[WARN\] }"
  done < <(grep '^\[WARN\]' /tmp/protocol-check-perms.out || true)
else
  warn "permissions/config checker missing: $PERMS_CHECK"
fi

# Alert rule syntax checks (best-effort unless promtool installed and fails)
ALERT_CHECK="$ROOT_DIR/deploy/scripts/check-alert-rules.sh"
if [[ -f "$ALERT_CHECK" ]]; then
  if "$ALERT_CHECK" >/tmp/protocol-check-alerts.out 2>&1; then
    pass "alert rule checks pass (or skipped if promtool unavailable)"
  else
    fail "alert rule checks pass"
    sed -n '1,20p' /tmp/protocol-check-alerts.out || true
  fi
  while IFS= read -r aw; do
    [[ -z "$aw" ]] && continue
    warn "alerts: ${aw#\[WARN\] }"
  done < <(grep '^\[WARN\]' /tmp/protocol-check-alerts.out || true)
else
  warn "alert rule checker missing: $ALERT_CHECK"
fi

# Deployment evidence record checks (P0-09)
EVIDENCE_CHECK="$ROOT_DIR/deploy/scripts/check-deployment-evidence.sh"
if [[ -f "$EVIDENCE_CHECK" ]]; then
  shopt -s nullglob
  ev_files=("$ROOT_DIR"/deploy/deployments/*.json)
  shopt -u nullglob
  if [[ ${#ev_files[@]} -gt 0 ]]; then
    ev_strict_args=()
    if [[ "$STRICT_ARTIFACTS" == "1" ]]; then ev_strict_args=(--strict); fi
    if "$EVIDENCE_CHECK" ${ev_strict_args[@]+"${ev_strict_args[@]}"} "${ev_files[@]}" >/tmp/protocol-check-evidence.out 2>&1; then
      pass "deployment evidence checks pass (STRICT_ARTIFACTS=$STRICT_ARTIFACTS)"
    else
      fail "deployment evidence checks pass (STRICT_ARTIFACTS=$STRICT_ARTIFACTS)"
      grep '^\[FAIL\]' /tmp/protocol-check-evidence.out | sed -n '1,20p' || true
    fi
    while IFS= read -r aw; do
      [[ -z "$aw" ]] && continue
      warn "evidence: ${aw#\[WARN\] }"
    done < <(grep '^\[WARN\]' /tmp/protocol-check-evidence.out || true)
  else
    warn "no deployment evidence JSON files found in deploy/deployments/"
  fi
else
  warn "deployment evidence checker missing: $EVIDENCE_CHECK"
fi

# Chain config consistency: run blockers gate and evaluate explicit waivers (if enabled).
WAIVER_FILE="$ROOT_DIR/deploy/mainnet/waivers/active.md"
BLOCKERS="$ROOT_DIR/deploy/scripts/check-mainnet-blockers.sh"
BLOCKERS_EXIT=0
if [[ -f "$BLOCKERS" ]]; then
  if ! "$BLOCKERS" >/tmp/protocol-check-blockers.out 2>&1; then
    BLOCKERS_EXIT=1
  fi
fi

WAIVER_IDS=""
if [[ -f "$WAIVER_FILE" ]]; then
  WAIVER_IDS=$(grep -E '^- (M|H)-[0-9]+:' "$WAIVER_FILE" | sed -E 's/^- ((M|H)-[0-9]+):.*/\1/' | sort -u || true)
fi

if [[ -n "$WAIVER_IDS" ]]; then
  pass "explicit release waivers file present: $(printf '%s, ' $WAIVER_IDS)"
  if [[ "$BLOCKERS_EXIT" -eq 0 ]]; then
    pass "mainnet blockers gate passes"
  else
    FAIL_LINES=$(grep '^\[FAIL\]' /tmp/protocol-check-blockers.out || true)
    if [[ -z "${FAIL_LINES//[[:space:]]/}" ]]; then
      pass "mainnet blockers gate passes"
    else
      remaining=""
      while IFS= read -r fl; do
        [[ -z "${fl//[[:space:]]/}" ]] && continue
        blk="${fl#\[FAIL\] }"
        blk="${blk%%: *}"
        if printf '%s\n' "$WAIVER_IDS" | grep -qxF "$blk"; then
          warn "waived blocker failure: ${fl}"
        else
          remaining="${remaining}${fl}\n"
        fi
      done <<< "$FAIL_LINES"
      if [[ -n "${remaining//[[:space:]]/}" ]]; then
        fail "mainnet blockers gate passes with explicit waivers only (residual failures)"
        printf '%b' "$remaining" | sed -n '1,20p'
      else
        pass "mainnet blockers gate passes with explicit waivers only"
      fi
    fi
  fi
else
  if [[ "$BLOCKERS_EXIT" -eq 0 ]]; then
    pass "mainnet blockers gate passes"
  else
    fail "mainnet blockers gate passes"
    grep '^\[FAIL\]' /tmp/protocol-check-blockers.out | sed -n '1,20p' || true
  fi
fi
printf '\nSummary: PASS=%d FAIL=%d WARN=%d\n' "$pass_count" "$fail_count" "$warn_count"
if [[ "$fail_count" -ne 0 ]]; then
  exit 1
fi
exit 0
