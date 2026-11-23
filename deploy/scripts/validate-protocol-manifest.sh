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

need_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    fail "Missing required command: $1"
    return 1
  fi
  return 0
}

need_cmd jq || true
need_cmd rg || true

if [[ ! -f "$MANIFEST" ]]; then
  fail "Manifest not found: $MANIFEST"
  
# Drift scan: flag legacy/wrong chain IDs in package sources (best-effort).
# Excludes dist/build artifacts and known exceptions (wallet BIP44 coin type).
legacy_hits=$(rg -n "\\b5067843\\b|0x0000000000000000000000000000000000000010\\b" packages 2>/dev/null \
  | rg -v "/dist/|/node_modules/" \
  | rg -v "packages/wallet-cli/.*(BIP44|m/44'|coin type|5067843 \\(0x4D4943)" || true)
if [[ -n "$legacy_hits" ]]; then
  warn "Potential protocol constant drift in package sources (review legacy chain/precompile values; wallet BIP44 may be intentional)"
  printf '%s\n' "$legacy_hits" | sed -n '1,20p'
else
  pass "No obvious legacy chain/precompile drift in package sources (excluding dist/wallet BIP44 exceptions)"
fi


# SDK generated protocol module freshness check (best-effort)
SDK_PROTO="$ROOT_DIR/packages/sdk/src/protocol.ts"
if [[ -f "$SDK_PROTO" ]] && command -v python3 >/dev/null 2>&1; then
  if python3 - "$SDK_PROTO" "$MANIFEST" <<'PY'
import json, re, sys
sdk = open(sys.argv[1]).read()
m = json.load(open(sys.argv[2]))
# Default chain id must match
m_default = m["networks"]["devnet"]["chain_id_dec"]
m_ids = sorted(n["chain_id_dec"] for n in m["networks"].values())
ok = True
if f"export const DEFAULT_CHAIN_ID = {m_default};" not in sdk:
    ok = False
m = re.search(r"export const SUPPORTED_CHAIN_IDS = \[([0-9,\s]+)\] as const;", sdk)
if not m:
    ok = False
else:
    ids = sorted(int(x) for x in re.findall(r"\d+", m.group(1)))
    if ids != m_ids:
        ok = False
sys.exit(0 if ok else 1)
PY
  then
    pass "packages/sdk/src/protocol.ts matches manifest (default chain + supported ids)"
  else
    fail "packages/sdk/src/protocol.ts matches manifest (default chain + supported ids) - run: node deploy/scripts/sync-protocol-manifest-sdk.mjs"
  fi
else
  warn "packages/sdk/src/protocol.ts missing or python3 unavailable; skipping freshness check"
fi

printf '\nSummary: PASS=%d FAIL=%d WARN=%d\n' "$pass_count" "$fail_count" "$warn_count"
  exit 1
fi

if jq empty "$MANIFEST" >/dev/null 2>&1; then
  pass "Manifest JSON syntax valid"
else
  fail "Manifest JSON syntax invalid"
fi

# Required top-level keys
for key in manifest_version status networks system_contracts precompiles economics known_addresses events compatibility; do
  if jq -e --arg k "$key" 'has($k)' "$MANIFEST" >/dev/null 2>&1; then
    pass "Top-level key present: $key"
  else
    fail "Missing top-level key: $key"
  fi
done

# Network chain id consistency
while IFS= read -r net; do
  [[ -z "$net" ]] && continue
  dec=$(jq -r --arg n "$net" '.networks[$n].chain_id_dec' "$MANIFEST")
  hex=$(jq -r --arg n "$net" '.networks[$n].chain_id_hex' "$MANIFEST")
  if [[ "$dec" =~ ^[0-9]+$ ]]; then
    calc_hex=$(python3 - <<PY
print(hex($dec))
PY
)
    # normalize hex lowercase
    hex_norm=$(printf '%s' "$hex" | tr 'A-F' 'a-f')
    calc_norm=$(printf '%s' "$calc_hex" | tr 'A-F' 'a-f')
    if [[ "$hex_norm" == "$calc_norm" ]]; then
      pass "Network $net chain_id hex/dec consistent ($dec / $hex_norm)"
    else
      fail "Network $net chain_id mismatch: dec=$dec hex=$hex expected=$calc_norm"
    fi
  else
    fail "Network $net chain_id_dec is not numeric: $dec"
  fi
done < <(jq -r '.networks | keys[]' "$MANIFEST" 2>/dev/null || true)

# Address format checks
addr_re='^0x[0-9a-fA-F]{40}$'
check_addr() {
  local label="$1" value="$2"
  if [[ "$value" =~ $addr_re ]]; then
    pass "$label address format valid: $value"
  else
    fail "$label address format invalid: $value"
  fi
}

check_addr "system_contracts.agent_reward" "$(jq -r '.system_contracts.agent_reward.address' "$MANIFEST")"
check_addr "system_contracts.agent_audit" "$(jq -r '.system_contracts.agent_audit.address' "$MANIFEST")"
check_addr "system_contracts.agent_verification" "$(jq -r '.system_contracts.agent_verification.address' "$MANIFEST")"
check_addr "system_contracts.agent_registration" "$(jq -r '.system_contracts.agent_registration.address' "$MANIFEST")"
check_addr "precompiles.agent_identity" "$(jq -r '.precompiles.agent_identity.address' "$MANIFEST")"
check_addr "known_addresses.protocol_fund" "$(jq -r '.known_addresses.protocol_fund' "$MANIFEST")"
check_addr "known_addresses.founder_master_wallet" "$(jq -r '.known_addresses.founder_master_wallet' "$MANIFEST")"

# Canonical expected addresses
expect_eq() {
  local label="$1" actual="$2" expected="$3"
  actual_n=$(printf '%s' "$actual" | tr 'A-F' 'a-f')
  expected_n=$(printf '%s' "$expected" | tr 'A-F' 'a-f')
  if [[ "$actual_n" == "$expected_n" ]]; then
    pass "$label matches expected $expected_n"
  else
    fail "$label mismatch: actual=$actual_n expected=$expected_n"
  fi
}

expect_eq "agent_reward" "$(jq -r '.system_contracts.agent_reward.address' "$MANIFEST")" "0x0000000000000000000000000000000000001001"
expect_eq "agent_audit" "$(jq -r '.system_contracts.agent_audit.address' "$MANIFEST")" "0x0000000000000000000000000000000000001002"
expect_eq "agent_verification" "$(jq -r '.system_contracts.agent_verification.address' "$MANIFEST")" "0x0000000000000000000000000000000000001003"
expect_eq "agent_registration" "$(jq -r '.system_contracts.agent_registration.address' "$MANIFEST")" "0x0000000000000000000000000000000000001004"
expect_eq "agent_identity precompile" "$(jq -r '.precompiles.agent_identity.address' "$MANIFEST")" "0x0000000000000000000000000000000000000101"

# Event signature best-effort consistency
sig=$(jq -r '.events.task_reward_signal.signature' "$MANIFEST")
if [[ "$sig" == "TaskRewardSignal(bytes32,bytes32,uint256,uint256,uint64,uint64,bytes32,string)" ]]; then
  pass "TaskRewardSignal signature value present in manifest"
  if rg -n "TaskRewardSignal\(bytes32,bytes32,uint256,uint256,uint64,uint64,bytes32,string\)" chain contracts packages 2>/dev/null >/tmp/manifest-sig.out; then
    pass "TaskRewardSignal signature found in codebase references"
  else
    warn "TaskRewardSignal signature not found via grep in chain/contracts/packages (may be generated or named differently)"
  fi
else
  fail "Unexpected TaskRewardSignal signature in manifest: $sig"
fi

# Devnet node.toml alignment (best-effort)
if [[ -f "$ROOT_DIR/deploy/config/meritium/node.toml" ]]; then
  node_chain=$(rg -n "^chain_id\s*=\s*[0-9]+" "$ROOT_DIR/deploy/config/meritium/node.toml" | head -n1 | sed -E 's/^.*chain_id[[:space:]]*=[[:space:]]*([0-9]+).*/\1/' || true)
  manifest_devnet=$(jq -r '.networks.devnet.chain_id_dec' "$MANIFEST")
  if [[ -n "$node_chain" && "$node_chain" == "$manifest_devnet" ]]; then
    pass "deploy/config/meritium/node.toml chain_id matches devnet manifest ($node_chain)"
  elif [[ -n "$node_chain" ]]; then
    warn "deploy/config/meritium/node.toml chain_id ($node_chain) differs from devnet manifest ($manifest_devnet)"
  else
    warn "Could not parse chain_id from deploy/config/meritium/node.toml"
  fi
else
  warn "deploy/config/meritium/node.toml not found; skipping devnet config alignment check"
fi

# Manifest hash binding file (deploy/protocol/manifest.sha256)
MANIFEST_SHA_FILE="$ROOT_DIR/deploy/protocol/manifest.sha256"
CALC_HASH=""
if command -v sha256sum >/dev/null 2>&1; then
  CALC_HASH=$(sha256sum "$MANIFEST" | awk '{print $1}')
elif command -v shasum >/dev/null 2>&1; then
  CALC_HASH=$(shasum -a 256 "$MANIFEST" | awk '{print $1}')
fi
if [[ -f "$MANIFEST_SHA_FILE" ]]; then
  file_hash=$(awk '{print $1}' "$MANIFEST_SHA_FILE" | head -n1 | tr 'A-F' 'a-f')
  file_name=$(awk '{print $2}' "$MANIFEST_SHA_FILE" | head -n1)
  if [[ -n "$CALC_HASH" && "$file_hash" == "$CALC_HASH" ]]; then
    pass "deploy/protocol/manifest.sha256 matches protocol-manifest.v1.json ($file_hash)"
  elif [[ -n "$CALC_HASH" ]]; then
    fail "deploy/protocol/manifest.sha256 mismatch: file=$file_hash computed=$CALC_HASH"
  else
    warn "Cannot compute manifest hash; skipping manifest.sha256 consistency check"
  fi
  if [[ -n "$file_name" && "$file_name" != "protocol-manifest.v1.json" ]]; then
    warn "manifest.sha256 references '$file_name' (expected protocol-manifest.v1.json)"
  fi
else
  warn "deploy/protocol/manifest.sha256 not found; release bundles should include manifest hash binding"
fi

# Config/template marker binding: "# protocol-manifest: sha256=<hash> ..."
if [[ -n "$CALC_HASH" ]] && command -v rg >/dev/null 2>&1; then
  marker_hits=$(rg -n "# protocol-manifest: sha256=" deploy/config 2>/dev/null || true)
  if [[ -n "$marker_hits" ]]; then
    marker_bad=0
    while IFS= read -r hit; do
      [[ -z "$hit" ]] && continue
      f="${hit%%:*}"
      if printf '%s' "$hit" | rg -q "# protocol-manifest: sha256=${CALC_HASH}"; then
        pass "Config manifest marker matches current hash: ${f#"$ROOT_DIR/"}"
      else
        fail "Config manifest marker hash mismatch: ${f#"$ROOT_DIR/"} (expected ${CALC_HASH})"
        marker_bad=1
      fi
    done <<< "$marker_hits"
    if [[ "$marker_bad" -eq 0 ]]; then
      :
    fi
  else
    warn "No '# protocol-manifest: sha256=' markers found in deploy/config (optional binding)"
  fi
fi


# Drift scan: flag legacy/wrong chain IDs in package sources (best-effort).
# Excludes dist/build artifacts and known exceptions (wallet BIP44 coin type).
legacy_hits=$(rg -n "\\b5067843\\b|0x0000000000000000000000000000000000000010\\b" packages 2>/dev/null \
  | rg -v "/dist/|/node_modules/" \
  | rg -v "packages/wallet-cli/.*(BIP44|m/44'|coin type|5067843 \\(0x4D4943)" || true)
if [[ -n "$legacy_hits" ]]; then
  warn "Potential protocol constant drift in package sources (review legacy chain/precompile values; wallet BIP44 may be intentional)"
  printf '%s\n' "$legacy_hits" | sed -n '1,20p'
else
  pass "No obvious legacy chain/precompile drift in package sources (excluding dist/wallet BIP44 exceptions)"
fi


# SDK generated protocol module freshness check (best-effort)
SDK_PROTO="$ROOT_DIR/packages/sdk/src/protocol.ts"
if [[ -f "$SDK_PROTO" ]] && command -v python3 >/dev/null 2>&1; then
  if python3 - "$SDK_PROTO" "$MANIFEST" <<'PY'
import json, re, sys
sdk = open(sys.argv[1]).read()
m = json.load(open(sys.argv[2]))
# Default chain id must match
m_default = m["networks"]["devnet"]["chain_id_dec"]
m_ids = sorted(n["chain_id_dec"] for n in m["networks"].values())
ok = True
if f"export const DEFAULT_CHAIN_ID = {m_default};" not in sdk:
    ok = False
m = re.search(r"export const SUPPORTED_CHAIN_IDS = \[([0-9,\s]+)\] as const;", sdk)
if not m:
    ok = False
else:
    ids = sorted(int(x) for x in re.findall(r"\d+", m.group(1)))
    if ids != m_ids:
        ok = False
sys.exit(0 if ok else 1)
PY
  then
    pass "packages/sdk/src/protocol.ts matches manifest (default chain + supported ids)"
  else
    fail "packages/sdk/src/protocol.ts matches manifest (default chain + supported ids) - run: node deploy/scripts/sync-protocol-manifest-sdk.mjs"
  fi
else
  warn "packages/sdk/src/protocol.ts missing or python3 unavailable; skipping freshness check"
fi

printf '\nSummary: PASS=%d FAIL=%d WARN=%d\n' "$pass_count" "$fail_count" "$warn_count"
if [[ "$fail_count" -ne 0 ]]; then
  exit 1
fi
exit 0
