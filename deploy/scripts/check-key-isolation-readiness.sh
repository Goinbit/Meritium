#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT_DIR"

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

check_no_match() {
  local label="$1"
  local pattern="$2"
  shift 2
  if rg -n "$pattern" "$@" >/tmp/meritium-key-isolation-check.out 2>/dev/null; then
    fail "$label"
    sed -n '1,30p' /tmp/meritium-key-isolation-check.out
  else
    pass "$label"
  fi
}

check_has_match() {
  local label="$1"
  local pattern="$2"
  shift 2
  if rg -n "$pattern" "$@" >/tmp/meritium-key-isolation-check.out 2>/dev/null; then
    pass "$label"
  else
    fail "$label"
  fi
}

check_no_match \
  "No hardcoded production system sender key constants" \
  "DEV_FALLBACK_SYSTEM_SENDER_PRIV_KEY|const SYSTEM_SENDER_PRIV_KEY" \
  monad-fork/monad-bft/monad-system-calls/src

check_no_match \
  "No plaintext private-key assignments in deploy scripts" \
  "(PRIVATE_KEY|FOUNDRY_PRIVATE_KEY|MERITIUM_SYSTEM_SENDER_PRIV_KEY)\\s*=\\s*0x[0-9a-fA-F]{64}" \
  deploy/scripts

check_no_match \
  "No private key fields in founders config" \
  "\"(private_key|foundry_private_key|system_sender_priv_key)\"" \
  deploy/config/founders.json

check_has_match \
  "H-02 runbook exists and documents EnvironmentFile model" \
  "EnvironmentFile=/etc/meritium/system-sender.env" \
  deploy/mainnet/H02-key-isolation-runbook.md

# Optional remote checks. Enabled only when SSH_PASSWORD is present.
if [ -n "${SSH_PASSWORD:-}" ]; then
  SSH_USER="${SSH_USER:-root}"
  TARGET_HOSTS="${TARGET_HOSTS:-47.82.156.191,43.103.2.62}"
  IFS=',' read -r -a hosts <<<"${TARGET_HOSTS}"

  remote_ok=1
  for host in "${hosts[@]}"; do
    host="$(echo "$host" | xargs)"
    [ -n "$host" ] || continue
    if ! sshpass -p "${SSH_PASSWORD}" ssh -o StrictHostKeyChecking=no -o ConnectTimeout=8 "${SSH_USER}@${host}" '
      set -e
      test -f /etc/meritium/system-sender.env
      stat -c "%a" /etc/meritium/system-sender.env | grep -q "^600$"
      svc_ok=0
      for svc in meritium.service meritium-co-validator.service; do
        if systemctl cat "$svc" >/tmp/meritium-key-check.unit 2>/dev/null; then
          if grep -q "EnvironmentFile=/etc/meritium/system-sender.env" /tmp/meritium-key-check.unit; then
            svc_ok=1
            break
          fi
        fi
      done
      test "$svc_ok" -eq 1
    ' >/dev/null 2>&1; then
      warn "Remote key-env check failed on ${host} (env file missing/mode mismatch or systemd EnvironmentFile not wired)"
      remote_ok=0
    fi
  done

  if [ "$remote_ok" -eq 1 ]; then
    pass "Remote key-env + systemd EnvironmentFile checks passed for TARGET_HOSTS=${TARGET_HOSTS}"
  fi
else
  warn "Skipping remote key-env checks (set SSH_PASSWORD to enable)"
fi

printf '\nSummary: PASS=%d FAIL=%d WARN=%d\n' "$pass_count" "$fail_count" "$warn_count"
if [[ "$fail_count" -ne 0 ]]; then
  exit 1
fi
