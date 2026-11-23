#!/usr/bin/env bash
set -euo pipefail

# Validate deployment evidence JSON records against basic expectations from
# reports/audit/2026-11-11/deployment-evidence-spec.md (P0-09).
#
# Usage:
#   deploy/scripts/check-deployment-evidence.sh [--strict] <evidence.json> [...]
#   deploy/scripts/check-deployment-evidence.sh [--strict] --dir deploy/deployments
#
# --strict: treat warnings as failures (useful for release candidates claiming
#           credible mainnet evidence).

STRICT=0
DIR=""
FILES=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --strict) STRICT=1; shift ;;
    --dir) DIR="${2:-}"; shift 2 ;;
    -h|--help)
      sed -n '1,20p' "$0"; exit 0 ;;
    *) FILES+=("$1"); shift ;;
  esac
done

if [[ -n "$DIR" ]]; then
  [[ -d "$DIR" ]] || { echo "[FAIL] directory not found: $DIR"; exit 2; }
  while IFS= read -r f; do FILES+=("$f"); done < <(find "$DIR" -type f -name '*.json' | sort)
fi

if [[ ${#FILES[@]} -eq 0 ]]; then
  echo "usage: $0 [--strict] <evidence.json> [...] | --dir <dir>" >&2
  exit 2
fi
command -v jq >/dev/null 2>&1 || { echo "[FAIL] jq required"; exit 1; }

pass_count=0; fail_count=0; warn_count=0
pass() { pass_count=$((pass_count + 1)); printf '[PASS] %s\n' "$1"; }
fail() { fail_count=$((fail_count + 1)); printf '[FAIL] %s\n' "$1"; }
warn() { warn_count=$((warn_count + 1)); printf '[WARN] %s\n' "$1"; }

check_file() {
  local f="$1"
  echo "==> $f"
  if ! jq empty "$f" >/dev/null 2>&1; then
    fail "$f: invalid JSON"
    return
  fi
  pass "$f: valid JSON"

  local class network chain_id
  class=$(jq -r '.class // .kind // "unknown"' "$f")
  network=$(jq -r '.network // "unknown"' "$f")
  chain_id=$(jq -r '.chain_id // .chainId // "unknown"' "$f")

  case "$class" in
    local|local-suspected|devnet|testnet|mainnet|founder-vesting)
      pass "$f: class/kind present ($class)" ;;
    *)
      warn "$f: unknown class/kind '$class' (expected local/devnet/testnet/mainnet/local-suspected)" ;;
  esac

  # Chain/network consistency hints
  if [[ "$network" == "mainnet" || "$class" == "mainnet" ]]; then
    if [[ "$chain_id" == "888" ]]; then
      pass "$f: mainnet chain_id=888"
    else
      warn "$f: mainnet-labeled but chain_id='$chain_id' (expected 888)"
    fi
  fi

  # Local/test deployer heuristics
  if jq -e '.. | strings? | select(. == "0xf39fd6e51aad88f6f4ce6ab8827279cfffb92266" or . == "0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266")' "$f" >/dev/null 2>&1; then
    warn "$f: contains known Anvil/Hardhat test deployer address"
  fi
  if jq -e '.contracts[]?.address? // empty | ascii_downcase | select(test("^0x5fbdb2315678afecb367f032d93f642f64180aa3$|^0xe7f1725e7734ce288f8367e1bb143e90bb3f0512$"))' "$f" >/dev/null 2>&1; then
    warn "$f: contains deterministic Anvil CREATE addresses (local artifact signature)"
  fi

  # Credibility for mainnet claims
  if [[ "$class" == "local-suspected" || "$class" == "local" ]]; then
    warn "$f: not credible deployment evidence for claimed production network (class=$class)"
  fi
  if [[ "$network" == "mainnet" && "$class" != "mainnet" ]]; then
    warn "$f: network labeled mainnet but class '$class' is not verified mainnet evidence"
  fi

  # Basic required-ish fields (flexible across current formats)
  for k in contracts chain_id deployedAt deployed_at commit; do
    :; # informational only; formats vary
  done
  if jq -e 'has("contracts") or has("contract")' "$f" >/dev/null 2>&1; then
    pass "$f: contract record present"
  else
    warn "$f: missing contracts/contract record"
  fi
  if jq -e 'has("commit") or has("txHash") or (.contract.txHash? != null)' "$f" >/dev/null 2>&1; then
    pass "$f: traceability field present (commit/txHash)"
  else
    warn "$f: limited traceability (no commit/txHash fields found)"
  fi

  # Strong mainnet evidence hints (per spec) - warn if absent
  if [[ "$class" == "mainnet" ]]; then
    for k in deployer rpc post_conditions evidence_hash; do
      if jq -e --arg k "$k" 'has($k) and .[$k] != null' "$f" >/dev/null 2>&1; then
        pass "$f: mainnet field present: $k"
      else
        warn "$f: mainnet evidence missing recommended field: $k"
      fi
    done
  fi
}

for f in "${FILES[@]}"; do
  if [[ -f "$f" ]]; then
    check_file "$f"
  else
    fail "file not found: $f"
  fi
done

echo
printf 'Summary: PASS=%d FAIL=%d WARN=%d\n' "$pass_count" "$fail_count" "$warn_count"
if [[ "$fail_count" -gt 0 ]]; then exit 1; fi
if [[ "$STRICT" -eq 1 && "$warn_count" -gt 0 ]]; then exit 1; fi
exit 0
