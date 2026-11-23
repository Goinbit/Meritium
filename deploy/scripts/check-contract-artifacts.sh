#!/usr/bin/env bash
set -euo pipefail

# Contract deployment artifact reconciliation against protocol manifest.
# Purpose: catch drift between deployed addresses/chain ids and the canonical manifest.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
MANIFEST="$ROOT_DIR/deploy/protocol/protocol-manifest.v1.json"

pass_count=0
fail_count=0
warn_count=0

pass() { pass_count=$((pass_count + 1)); printf '[PASS] %s\n' "$1"; }
fail() { fail_count=$((fail_count + 1)); printf '[FAIL] %s\n' "$1"; }
warn() { warn_count=$((warn_count + 1)); printf '[WARN] %s\n' "$1"; }

[[ -f "$MANIFEST" ]] || { fail "manifest missing: $MANIFEST"; printf '\nSummary: PASS=%d FAIL=%d WARN=%d\n' "$pass_count" "$fail_count" "$warn_count"; exit 1; }

norm() { printf '%s' "$1" | tr 'A-F' 'a-f'; }

# --- 1) founders.json known addresses vs manifest ---
FOUNDERS="$ROOT_DIR/deploy/config/founders.json"
if [[ -f "$FOUNDERS" ]] && command -v jq >/dev/null 2>&1; then
  if jq empty "$FOUNDERS" >/dev/null 2>&1; then
    pass "founders.json is valid JSON"
  else
    fail "founders.json is valid JSON"
  fi

  fw=$(jq -r '.founder_wallet.address // empty' "$FOUNDERS")
  pf=$(jq -r '.protocol_fund.address // empty' "$FOUNDERS")
  fv=$(jq -r '.founder_vesting.address // empty' "$FOUNDERS")

  exp_fw=$(jq -r '.known_addresses.founder_master_wallet' "$MANIFEST")
  exp_pf=$(jq -r '.known_addresses.protocol_fund' "$MANIFEST")

  [[ -n "$fw" ]] || { fail "founders.json founder_wallet.address present"; }
  if [[ -n "$fw" ]]; then
    if [[ "$(norm "$fw")" == "$(norm "$exp_fw")" ]]; then
      pass "founder wallet matches manifest ($fw)"
    else
      fail "founder wallet mismatch: founders.json=$fw manifest=$exp_fw"
    fi
  fi

  [[ -n "$pf" ]] || { fail "founders.json protocol_fund.address present"; }
  if [[ -n "$pf" ]]; then
    if [[ "$(norm "$pf")" == "$(norm "$exp_pf")" ]]; then
      pass "protocol fund matches manifest ($pf)"
    else
      fail "protocol fund mismatch: founders.json=$pf manifest=$exp_pf"
    fi
  fi

  if [[ -n "$fv" ]]; then
    if [[ "$(norm "$fv")" =~ ^0x[0-9a-f]{40}$ ]]; then
      pass "founder vesting address present and well-formed ($fv)"
    else
      fail "founder vesting address malformed: $fv"
    fi
  else
    warn "founder vesting address not recorded in founders.json"
  fi
else
  warn "founders.json missing or jq unavailable; skipping address reconciliation"
fi

# --- 2) Broadcast chain id vs manifest network ---
BROADCAST_DIR="$ROOT_DIR/contracts/broadcast"
if [[ -d "$BROADCAST_DIR" ]]; then
  shopt -s nullglob
  runs=("$BROADCAST_DIR"/*/*/run-latest.json)
  shopt -u nullglob
  if [[ ${#runs[@]} -eq 0 ]]; then
    warn "no forge broadcast run-latest.json found"
  else
    for run in "${runs[@]}"; do
      rel=${run#"$ROOT_DIR/"}
      chain=$(jq -r '.chain // empty' "$run" 2>/dev/null || true)
      if [[ -z "$chain" ]]; then
        warn "$rel: no chain id recorded"
        continue
      fi
      matched=""
      for net in devnet testnet mainnet; do
        cid=$(jq -r --arg n "$net" '.networks[$n].chain_id_dec' "$MANIFEST")
        if [[ "$chain" == "$cid" ]]; then
          matched="$net"
          break
        fi
      done
      if [[ -n "$matched" ]]; then
        pass "$rel chain=$chain matches manifest network '$matched'"
      else
        fail "$rel chain=$chain does not match any manifest network (devnet/testnet/mainnet)"
      fi
    done
  fi
else
  warn "contracts/broadcast missing; skipping broadcast reconciliation"
fi

# --- 3) Deployed contract address extraction + evidence records ---
if command -v jq >/dev/null 2>&1 && [[ -d "$BROADCAST_DIR" ]]; then
  shopt -s nullglob
  runs=("$BROADCAST_DIR"/*/*/run-latest.json)
  shopt -u nullglob
  found_any=0
  # Well-known Anvil/Hardhat deterministic CREATE addresses (account #0 nonce sequence).
  anvil_seq="0x5fbdb2315678afecb367f032d93f642f64180aa3 0xe7f1725e7734ce288f8367e1bb143e90bb3f0512 0x9fe46736679d2d9a65f0992f2272de9f3c7fa6e0 0xcf7ed3acca5a467e9e704c703e8d87f634fb0fc9 0xdc64a140aa3e981100a9beca4e685f962f0cf6c9 0x5fc8d32690cc91d4c39d9d3abcbd16989f875707 0x0165878a594ca255338adfa4d48449f69242eb8f 0x610178da211fef7d417bc0e6fed39f05609ad788"
  for run in "${runs[@]}"; do
    rel=${run#"$ROOT_DIR/"}
    addrs=$(jq -r '.transactions[]? | select(.contractAddress != null and .contractAddress != "") | "\(.contractName // "?")=\(.contractAddress)"' "$run" 2>/dev/null || true)
    if [[ -n "$addrs" ]]; then
      found_any=1
      printf '\nDeployed contracts (%s):\n' "$rel"
      printf '%s\n' "$addrs" | sed -n '1,40p'
      # Detect local/anvil-style deterministic deployment
      hits=0; total=0
      while IFS= read -r line; do
        [[ -z "$line" ]] && continue
        total=$((total+1))
        a="${line##*=}"
        a_n=$(norm "$a")
        for known in $anvil_seq; do
          if [[ "$a_n" == "$(norm "$known")" ]]; then hits=$((hits+1)); break; fi
        done
      done <<< "$addrs"
      if [[ "$total" -gt 0 && "$hits" -eq "$total" ]]; then
        warn "$rel: all $total deployed addresses match Anvil/Hardhat deterministic CREATE sequence — likely a LOCAL deployment artifact, not a real network deployment"
      elif [[ "$hits" -gt 0 ]]; then
        warn "$rel: $hits/$total addresses match Anvil deterministic sequence — review whether this is a local artifact"
      fi
      # Companion evidence record check
      ev_match=0
      for ev in "$ROOT_DIR"/deploy/deployments/*.evidence.json; do
        [[ -f "$ev" ]] || continue
        ds=$(jq -r '.deploy_script // empty' "$ev" 2>/dev/null || true)
        if [[ "$ds" == "$rel" || "$ds" == "contracts/broadcast/"* && "$rel" == "$ds" ]]; then
          ev_match=1
          ev_rel=${ev#"$ROOT_DIR/"}
          ev_class=$(jq -r '.class // "unknown"' "$ev" 2>/dev/null || echo "unknown")
          ev_verified=$(jq -r '.rpc.chain_id_verified // false' "$ev" 2>/dev/null || echo "false")
          if [[ "$ev_class" == "local-suspected" || "$ev_class" == "local" ]]; then
            warn "$ev_rel: class=$ev_class for $rel — not valid mainnet/testnet evidence"
          elif [[ "$ev_verified" != "true" ]]; then
            warn "$ev_rel: chain_id_verified=$ev_verified for $rel — evidence unverified"
          else
            pass "$ev_rel: verified evidence record for $rel (class=$ev_class)"
          fi
        fi
      done
      if [[ "$ev_match" -eq 0 ]]; then
        warn "$rel: no companion evidence record in deploy/deployments/*.evidence.json"
      fi
    fi
  done
  if [[ "$found_any" -eq 0 ]]; then
    warn "no deployed contract addresses found in broadcast artifacts"
  fi
fi

printf '\nSummary: PASS=%d FAIL=%d WARN=%d\n' "$pass_count" "$fail_count" "$warn_count"
if [[ "$fail_count" -ne 0 ]]; then
  exit 1
fi
exit 0
