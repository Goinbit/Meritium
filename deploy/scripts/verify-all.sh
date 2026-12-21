#!/usr/bin/env bash
# One command that runs every local check the repo can make on its own.
#
# The point is the rule this project keeps breaking: a claim is only worth
# something if a stranger can re-run the command behind it. Instead of asking
# readers to remember six gate scripts and three test suites, this script runs
# them in a fixed order and prints one table.
#
# Usage:
#   ./deploy/scripts/verify-all.sh            # default: offline gates + Rust + Solidity
#   ./deploy/scripts/verify-all.sh --quick    # offline gates only (no cargo/forge)
#   ./deploy/scripts/verify-all.sh --full     # same as default, named explicitly
#
# What it does NOT cover (and must not be read as covered):
#   * a running devnet (`devnet.sh up`, the 0x0101 E2E, `devnet-multi.sh`) —
#     needs Linux x86-64 with AVX2 and huge pages; verified by
#     `.github/workflows/devnet-smoke.yml` (e.g. run 50326851428 for the
#     3-validator registry-sourced membership change, run 50439433958 for
#     slash() filtering, restart recovery and excluded-node offline, and run
#     50738228491 for the 4-validator active-voter crash-stop tolerance of
#     3/4 > 2/3 plus slash filtering);
#   * the C++ execution engine and `monad-node` — Linux-only build, verified by
#     `.github/workflows/build-evidence.yml`;
#   * third-party audit, physical key custody (H-02), network-partition or
#     Byzantine tolerance, losing >1 active member, automatic cross-epoch
#     catch-up of a restarted lagging node, multi-machine topology (H-05), or a
#     public-network 50,000-block epoch (M-06 stays PARTIAL after the single-host
#     4-validator registry runs).
#
# Exit: 0 only if every required step passed. SKIPs are printed, not hidden.
# -----------------------------------------------------------------------------
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

MODE="full"
case "${1:-}" in
  --quick) MODE="quick" ;;
  --full | "") MODE="full" ;;
  -h | --help)
    sed -n '2,22p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
    exit 0
    ;;
  *)
    echo "unknown option: $1 (use --quick, --full or --help)" >&2
    exit 2
    ;;
esac

pass=0
fail=0
skip=0
failed_names=()

run_step() {
  local name="$1"
  shift
  printf '\n== %s\n' "$name"
  if "$@"; then
    pass=$((pass + 1))
    printf 'RESULT: PASS  %s\n' "$name"
  else
    fail=$((fail + 1))
    failed_names+=("$name")
    printf 'RESULT: FAIL  %s\n' "$name"
  fi
}

skip_step() {
  local name="$1" reason="$2"
  printf '\n== %s\nSKIP: %s\n' "$name" "$reason"
  skip=$((skip + 1))
}

have() { command -v "$1" >/dev/null 2>&1; }

printf 'Meritium local verification matrix (mode=%s)\n' "$MODE"
printf 'repo: %s\n' "$ROOT"
printf 'head: %s\n' "$(git rev-parse --short HEAD 2>/dev/null || echo 'not a git checkout')"

# ---------------------------------------------------------------------------
# Offline gates: no toolchain, no network, no chain.
# ---------------------------------------------------------------------------
run_step "mainnet blocker gates" ./deploy/scripts/check-mainnet-blockers.sh
run_step "reward schedule consistency" ./deploy/scripts/check-reward-schedule-consistency.sh
run_step "devnet chain-config wiring" ./deploy/scripts/check-devnet-chain-config.sh
run_step "no keystores in tracked files" ./deploy/scripts/check-no-keystores.sh
run_step "key-isolation readiness (local only)" ./deploy/scripts/check-key-isolation-readiness.sh

if [[ -f monad-fork/monad-bft/Cargo.toml ]]; then
  run_step "B1 mirror matches the monad-bft submodule" ./deploy/scripts/sync-b1-mirror.sh
else
  skip_step "B1 mirror matches the monad-bft submodule" \
    "monad-bft submodule not initialised (git submodule update --init monad-fork/monad-bft)"
fi

if [[ "$MODE" == "quick" ]]; then
  printf '\n== toolchain suites\nSKIP: --quick requested, Rust/Solidity suites not run\n'
  skip=$((skip + 1))
else
  # -------------------------------------------------------------------------
  # Rust
  # -------------------------------------------------------------------------
  if have cargo; then
    run_step "meritium-node formatting" \
      bash -c 'cd chain/meritium-node && cargo fmt --check'
    run_step "meritium-node tests" \
      bash -c 'cd chain/meritium-node && cargo test --lib --tests'
  else
    skip_step "meritium-node formatting + tests" "cargo not installed"
  fi

  if have cargo; then
    run_step "agent precompile mirror formatting" \
      bash -c 'cd chain/precompile && cargo fmt --check'
    run_step "agent precompile mirror tests" \
      bash -c 'cd chain/precompile && cargo test'
  else
    skip_step "agent precompile mirror" "cargo not installed"
  fi

  if have cargo; then
    run_step "poaw-engine formatting" \
      bash -c 'cd chain/poaw-engine && cargo fmt --check'
    run_step "poaw-engine tests" \
      bash -c 'cd chain/poaw-engine && cargo test --lib'
  else
    skip_step "poaw-engine" "cargo not installed"
  fi

  # M-13: the validator rebuilds the expected system-call list and compares it
  # position-by-position with the proposer's, so the reward/audit/verification
  # tail order is a consensus rule, not an implementation detail.
  if have cargo && [[ -f monad-fork/monad-bft/Cargo.toml ]]; then
    run_step "system-call tail order (M-13)" \
      bash -c 'cd monad-fork/monad-bft && cargo test -p monad-system-calls --lib'
  else
    skip_step "system-call tail order (M-13)" \
      "cargo or the monad-bft submodule is missing"
  fi

  # -------------------------------------------------------------------------
  # Solidity
  # -------------------------------------------------------------------------
  if have forge; then
    run_step "contract formatting" bash -c 'cd contracts && forge fmt --check'
    run_step "contract tests" bash -c 'cd contracts && forge test'
    run_step "AgentRegistry layout gate (M-13)" ./deploy/scripts/check-agent-registry-layout.sh
  else
    skip_step "contract formatting + tests + layout gate" "forge not installed"
  fi
fi

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
printf '\n=====================================================================\n'
printf 'Summary: PASS=%d FAIL=%d SKIP=%d\n' "$pass" "$fail" "$skip"
if [[ "$fail" -ne 0 ]]; then
  printf 'Failed steps:\n'
  for name in "${failed_names[@]}"; do
    printf '  - %s\n' "$name"
  done
  printf '\nThis run is NOT green. Do not cite it as evidence.\n'
  exit 1
fi

printf 'All required local checks passed.\n'
printf 'Still NOT verified here: running devnet E2E and registry-driven membership-change\n'
printf 'boundaries plus slash/restart/offline recovery and 4-validator active-voter\n'
printf 'crash-stop tolerance (CI Devnet Smoke), C++/monad-node build (CI Build Evidence),\n'
printf 'network-partition/Byzantine tolerance, losing >1 active member, automatic\n'
printf 'cross-epoch catch-up of a lagging node, multi-machine topology,\n'
printf 'public-network 50k epochs, third-party audit, physical key custody.\n'
