#!/usr/bin/env bash
set -euo pipefail

# P1-02 (draft): offline permission/config sanity checks + optional on-chain checks.
#
# Usage:
#   deploy/scripts/check-permissions-config.sh [--assertions-file path.json]
#   RPC_URL=http://... deploy/scripts/check-permissions-config.sh --onchain \
#     [--deployment-file path.json] [--assertions-file path.json]
#
# --assertions-file: validate P1-02 permissions assertions JSON structure offline.
#   With --onchain, also compares selected fields (owner/verifier/paused) when
#   addresses and RPC are available. Scaffold; not full ABI/role coverage.
# On-chain checks require: cast (Foundry) and RPC_URL. Contract addresses may be
# provided via env vars (AGENT_REGISTRY,TASK_MARKET,REPUTATION_ORACLE,SLASH_MANAGER,
# AGENT_DAO,MTCTOKEN,PROTOCOL_FUND,TIMELOCK) and/or extracted best-effort from
# --deployment-file.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
FOUNDERS="$ROOT_DIR/deploy/config/founders.json"
MANIFEST="$ROOT_DIR/deploy/protocol/protocol-manifest.v1.json"
ONCHAIN=0
RPC_URL="${RPC_URL:-}"
DEPLOYMENT_FILE="${DEPLOYMENT_FILE:-}"
ASSERTIONS_FILE="${ASSERTIONS_FILE:-}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --onchain) ONCHAIN=1; shift ;;
    --deployment-file) DEPLOYMENT_FILE="${2:-}"; shift 2 ;;
    --assertions-file) ASSERTIONS_FILE="${2:-}"; shift 2 ;;
    -h|--help) sed -n '1,60p' "$0"; exit 0 ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done

pass_count=0; fail_count=0; warn_count=0
pass() { pass_count=$((pass_count + 1)); printf '[PASS] %s\n' "$1"; }
fail() { fail_count=$((fail_count + 1)); printf '[FAIL] %s\n' "$1"; }
warn() { warn_count=$((warn_count + 1)); printf '[WARN] %s\n' "$1"; }
norm() { printf '%s' "$1" | tr 'A-F' 'a-f'; }
is_addr() { [[ "$(norm "$1")" =~ ^0x[0-9a-f]{40}$ ]]; }

command -v jq >/dev/null 2>&1 || { echo "[FAIL] jq required"; exit 1; }
[[ -f "$FOUNDERS" ]] || fail "founders.json missing: $FOUNDERS"
[[ -f "$MANIFEST" ]] || fail "manifest missing: $MANIFEST"

if [[ -f "$FOUNDERS" ]] && jq empty "$FOUNDERS" >/dev/null 2>&1; then
  pass "founders.json valid JSON"

  fw=$(jq -r '.founder_wallet.address // empty' "$FOUNDERS")
  pf=$(jq -r '.protocol_fund.address // empty' "$FOUNDERS")
  thr=$(jq -r '.multisig_threshold // empty' "$FOUNDERS")
  members=$(jq -r '.multisig_members | length' "$FOUNDERS" 2>/dev/null || echo 0)

  if is_addr "$fw"; then pass "founder wallet address well-formed ($fw)"; else fail "founder wallet address invalid/missing"; fi
  if is_addr "$pf"; then pass "protocol fund address well-formed ($pf)"; else fail "protocol fund address invalid/missing"; fi

  if [[ -f "$MANIFEST" ]]; then
    mfw=$(jq -r '.known_addresses.founder_master_wallet // empty' "$MANIFEST")
    mpf=$(jq -r '.known_addresses.protocol_fund // empty' "$MANIFEST")
    [[ -n "$fw" && "$(norm "$fw")" == "$(norm "$mfw")" ]] && pass "founder wallet matches manifest" || fail "founder wallet != manifest"
    [[ -n "$pf" && "$(norm "$pf")" == "$(norm "$mpf")" ]] && pass "protocol fund matches manifest" || fail "protocol fund != manifest"
  fi

  if [[ "$thr" =~ ^[0-9]+$ && "$members" =~ ^[0-9]+$ ]]; then
    if (( thr >= 1 && thr <= members )); then
      pass "multisig threshold consistent ($thr of $members)"
    else
      fail "multisig threshold inconsistent ($thr of $members)"
    fi
  else
    warn "multisig threshold/members not fully specified"
  fi

  bad_members=0
  while IFS= read -r a; do
    [[ -z "$a" ]] && continue
    if ! is_addr "$a"; then bad_members=1; fi
  done < <(jq -r '.multisig_members[]?.address // empty' "$FOUNDERS")
  if [[ $bad_members -eq 0 && $members -gt 0 ]]; then pass "all multisig member addresses well-formed"; else warn "multisig member addresses missing or malformed"; fi

  # Founder agents basic checks
  agents=$(jq -r '.founder_agents | length' "$FOUNDERS" 2>/dev/null || echo 0)
  if [[ "$agents" =~ ^[0-9]+$ && $agents -gt 0 ]]; then
    pass "founder agent records present ($agents)"
    dup_wallets=$(jq -r '.founder_agents[].wallet | ascii_downcase' "$FOUNDERS" | sort | uniq -d || true)
    if [[ -z "$dup_wallets" ]]; then pass "founder agent wallets unique"; else fail "duplicate founder agent wallets detected"; fi
  else
    warn "no founder agent records found"
  fi
fi

# Optional assertions file validation (P1-02)
if [[ -n "$ASSERTIONS_FILE" ]]; then
  if [[ ! -f "$ASSERTIONS_FILE" ]]; then
    fail "assertions file not found: $ASSERTIONS_FILE"
  elif ! jq empty "$ASSERTIONS_FILE" >/dev/null 2>&1; then
    fail "assertions file invalid JSON: $ASSERTIONS_FILE"
  else
    pass "assertions file valid JSON ($ASSERTIONS_FILE)"
    aver=$(jq -r '.version // empty' "$ASSERTIONS_FILE")
    [[ -n "$aver" ]] && pass "assertions version present ($aver)" || warn "assertions version missing"
    cid=$(jq -r '.chain_id // empty' "$ASSERTIONS_FILE")
    [[ -n "$cid" ]] && pass "assertions chain_id present ($cid)" || warn "assertions chain_id missing"
    if jq -e '.contracts | type=="object"' "$ASSERTIONS_FILE" >/dev/null 2>&1; then
      pass "assertions contracts map present"
      bad=0
      while IFS= read -r row; do
        [[ -z "$row" ]] && continue
        name="${row%%|*}"; addr="${row#*|}"
        if [[ -z "$addr" || "$addr" == "null" ]]; then
          warn "assertions: $name missing address"; bad=1
        elif ! is_addr "$addr"; then
          warn "assertions: $name address malformed ($addr)"; bad=1
        fi
      done < <(jq -r '.contracts | to_entries[] | "\(.key)|\(.value.address // empty)"' "$ASSERTIONS_FILE")
      [[ $bad -eq 0 ]] && pass "assertions contract addresses well-formed (placeholders allowed if zero-address)" || true

      # Optional structure checks (scaffold)
      if jq -e '.contracts.ProtocolFund.expect.multisig_threshold' "$ASSERTIONS_FILE" >/dev/null 2>&1; then
        athr=$(jq -r '.contracts.ProtocolFund.expect.multisig_threshold // empty' "$ASSERTIONS_FILE")
        amem=$(jq -r '.contracts.ProtocolFund.expect.members | length // 0' "$ASSERTIONS_FILE")
        if [[ "$athr" =~ ^[0-9]+$ && "$amem" =~ ^[0-9]+$ && $athr -ge 1 && $athr -le $amem ]]; then
          pass "assertions: ProtocolFund multisig threshold/members consistent ($athr of $amem)"
        else
          warn "assertions: ProtocolFund multisig threshold/members inconsistent or missing"
        fi
        if [[ -f "$FOUNDERS" ]]; then
          fthr=$(jq -r '.multisig_threshold // empty' "$FOUNDERS")
          [[ -n "$athr" && -n "$fthr" && "$athr" == "$fthr" ]] && pass "assertions: ProtocolFund threshold matches founders config ($athr)" || warn "assertions: ProtocolFund threshold differs from founders config or unavailable"
        fi
      fi
      for cname in AgentRegistry TaskMarket ReputationOracle SlashManager AgentDAO MTCToken; do
        if jq -e --arg n "$cname" '.contracts[$n].expect | type=="object"' "$ASSERTIONS_FILE" >/dev/null 2>&1; then
          : # expect object present; field-level ABI checks are scaffold-only
        fi
      done
    else
      warn "assertions contracts map missing/invalid"
    fi
  fi
fi

# Optional on-chain checks (scaffold)
if [[ $ONCHAIN -eq 1 ]]; then
  if ! command -v cast >/dev/null 2>&1; then
    fail "--onchain requested but cast not found"
  elif [[ -z "$RPC_URL" ]]; then
    fail "--onchain requested but RPC_URL not set"
  else
    # Best-effort address extraction from deployment/broadcast JSON
    if [[ -n "$DEPLOYMENT_FILE" && -f "$DEPLOYMENT_FILE" ]]; then
      extract_addr() {
        local name="$1"
        jq -r --arg n "$name" '
          (.. | objects | select((.contractName? // .name? // "") == $n) | .contractAddress? // .address? // empty) as $a
          | if ($a|type)=="string" and ($a|length)>0 then $a else empty end' "$DEPLOYMENT_FILE" 2>/dev/null | head -n1
      }
      : "${AGENT_REGISTRY:=$(extract_addr AgentRegistry)}"
      : "${TASK_MARKET:=$(extract_addr TaskMarket)}"
      : "${REPUTATION_ORACLE:=$(extract_addr ReputationOracle)}"
      : "${SLASH_MANAGER:=$(extract_addr SlashManager)}"
      : "${AGENT_DAO:=$(extract_addr AgentDAO)}"
      : "${MTCTOKEN:=$(extract_addr MTCToken)}"
      : "${TIMELOCK:=$(extract_addr TimelockController)}"
      [[ -n "${AGENT_REGISTRY:-}${TASK_MARKET:-}${REPUTATION_ORACLE:-}${SLASH_MANAGER:-}${AGENT_DAO:-}${MTCTOKEN:-}" ]] && pass "on-chain: extracted contract addresses from deployment file (best-effort)" || warn "on-chain: could not extract contract addresses from deployment file"
    fi

    # Fill addresses/expectations from assertions file if not provided
    if [[ -n "$ASSERTIONS_FILE" && -f "$ASSERTIONS_FILE" ]]; then
      aget_addr() { jq -r --arg n "$1" '.contracts[$n].address // empty' "$ASSERTIONS_FILE" 2>/dev/null || true; }
      aget_exp() { jq -r --arg n "$1" --arg k "$2" '.contracts[$n].expect[$k] // empty' "$ASSERTIONS_FILE" 2>/dev/null || true; }
      : "${AGENT_REGISTRY:=$(aget_addr AgentRegistry)}"
      : "${TASK_MARKET:=$(aget_addr TaskMarket)}"
      : "${REPUTATION_ORACLE:=$(aget_addr ReputationOracle)}"
      : "${SLASH_MANAGER:=$(aget_addr SlashManager)}"
      : "${AGENT_DAO:=$(aget_addr AgentDAO)}"
      : "${MTCTOKEN:=$(aget_addr MTCToken)}"
      : "${PROTOCOL_FUND:=$(aget_addr ProtocolFund)}"
    fi

    check_owner() {
      local label="$1" addr="$2" expected="${3:-}"
      [[ -z "$addr" || "$addr" == "0x0000000000000000000000000000000000000000" ]] && { warn "on-chain: $label address not provided/placeholder"; return; }
      if ! is_addr "$addr"; then fail "on-chain: $label address malformed ($addr)"; return; fi
      local owner
      owner=$(cast call "$addr" "owner()(address)" --rpc-url "$RPC_URL" 2>/dev/null || echo "")
      if [[ -z "$owner" ]]; then
        warn "on-chain: $label.owner() unreadable (may be non-Ownable or RPC/ABI mismatch): $addr"
        return
      fi
      pass "on-chain: $label.owner() readable ($addr -> $owner)"
      if [[ -n "$expected" && "$expected" != "0x0000000000000000000000000000000000000000" ]]; then
        if [[ "$(norm "$owner")" == "$(norm "$expected")" ]]; then
          pass "on-chain: $label.owner matches assertions"
        else
          fail "on-chain: $label.owner mismatch (expected $expected, got $owner)"
        fi
      fi
    }

    check_bool() {
      local label="$1" addr="$2" method="$3" expected="${4:-}"
      [[ -z "$addr" || "$addr" == "0x0000000000000000000000000000000000000000" ]] && return
      local val
      val=$(cast call "$addr" "${method}()(bool)" --rpc-url "$RPC_URL" 2>/dev/null || echo "")
      [[ -z "$val" ]] && { warn "on-chain: $label.${method}() unreadable ($addr)"; return; }
      pass "on-chain: $label.${method}() readable ($val)"
      if [[ -n "$expected" && "$expected" != "null" ]]; then
        local ev="$expected"; [[ "$expected" == "true" ]] && ev="true"; [[ "$expected" == "false" ]] && ev="false"
        if [[ "$(echo "$val" | tr 'A-Z' 'a-z')" == "$(echo "$ev" | tr 'A-Z' 'a-z')" ]]; then
          pass "on-chain: $label.${method} matches assertions"
        else
          fail "on-chain: $label.${method} mismatch (expected $expected, got $val)"
        fi
      fi
    }

    if [[ -n "${PROTOCOL_FUND:-}" ]] && is_addr "${PROTOCOL_FUND:-}"; then
      bal=$(cast balance "$PROTOCOL_FUND" --rpc-url "$RPC_URL" 2>/dev/null || echo "")
      if [[ -n "$bal" ]]; then pass "on-chain: protocol fund balance readable ($PROTOCOL_FUND)"; else warn "on-chain: failed to read protocol fund balance"; fi
    else
      warn "on-chain: PROTOCOL_FUND not provided; skipping protocol fund balance check"
    fi

    check_owner "AgentRegistry" "${AGENT_REGISTRY:-}" "$(aget_exp AgentRegistry owner 2>/dev/null || echo "")"
    check_owner "TaskMarket" "${TASK_MARKET:-}" "$(aget_exp TaskMarket owner 2>/dev/null || echo "")"
    check_owner "ReputationOracle" "${REPUTATION_ORACLE:-}" "$(aget_exp ReputationOracle owner 2>/dev/null || echo "")"
    check_owner "SlashManager" "${SLASH_MANAGER:-}" "$(aget_exp SlashManager owner 2>/dev/null || echo "")"
    check_owner "AgentDAO" "${AGENT_DAO:-}" "$(aget_exp AgentDAO owner 2>/dev/null || echo "")"
    check_owner "MTCToken" "${MTCTOKEN:-}" "$(aget_exp MTCToken owner 2>/dev/null || echo "")"

    # Optional paused assertions (scaffold)
    check_bool "AgentRegistry" "${AGENT_REGISTRY:-}" "paused" "$(aget_exp AgentRegistry paused 2>/dev/null || echo "")"
    check_bool "TaskMarket" "${TASK_MARKET:-}" "paused" "$(aget_exp TaskMarket paused 2>/dev/null || echo "")"
    check_bool "ReputationOracle" "${REPUTATION_ORACLE:-}" "paused" "$(aget_exp ReputationOracle paused 2>/dev/null || echo "")"
    check_bool "SlashManager" "${SLASH_MANAGER:-}" "paused" "$(aget_exp SlashManager paused 2>/dev/null || echo "")"
    check_bool "AgentDAO" "${AGENT_DAO:-}" "paused" "$(aget_exp AgentDAO paused 2>/dev/null || echo "")"
    check_bool "MTCToken" "${MTCTOKEN:-}" "paused" "$(aget_exp MTCToken paused 2>/dev/null || echo "")"

    # Optional address-role assertions (scaffold, best-effort ABI names)
    check_role_addr() {
      local label="$1" addr="$2" method="$3" expected="${4:-}"
      [[ -z "$addr" || "$addr" == "0x0000000000000000000000000000000000000000" ]] && return
      [[ -z "$expected" || "$expected" == "0x0000000000000000000000000000000000000000" ]] && return
      local got
      got=$(cast call "$addr" "${method}()(address)" --rpc-url "$RPC_URL" 2>/dev/null || echo "")
      [[ -z "$got" ]] && { warn "on-chain: $label.${method}() unreadable ($addr)"; return; }
      pass "on-chain: $label.${method}() readable ($addr -> $got)"
      if [[ "$(norm "$got")" == "$(norm "$expected")" ]]; then
        pass "on-chain: $label.${method} matches assertions"
      else
        fail "on-chain: $label.${method} mismatch (expected $expected, got $got)"
      fi
    }
    check_role_addr "TaskMarket" "${TASK_MARKET:-}" "verifier" "$(aget_exp TaskMarket verifier 2>/dev/null || echo "")"
    check_role_addr "TaskMarket" "${TASK_MARKET:-}" "reputationOracle" "$(aget_exp TaskMarket reputationOracle 2>/dev/null || echo "")"
    check_role_addr "SlashManager" "${SLASH_MANAGER:-}" "reputationOracle" "$(aget_exp SlashManager reputationOracle 2>/dev/null || echo "")"

    warn "on-chain permission checks are scaffold-only; extend with slasher/minter/timelock/pauser/authorized-caller assertions and compare against expected config"
  fi
fi

printf '\nSummary: PASS=%d FAIL=%d WARN=%d\n' "$pass_count" "$fail_count" "$warn_count"
[[ "$fail_count" -eq 0 ]] || exit 1
exit 0
