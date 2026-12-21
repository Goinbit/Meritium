#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Keep the devnet's chain id and epoch length identical in the four places that
# must agree, without building anything.
#
# Why this exists: the devnet's own chain id (20260402) is what allows
# `--devnet-chain-config-override` at all — the parser refuses the file for any
# other id — and that override is the only way a test can reach an epoch
# boundary (M-06). Four files carry the number, in three languages:
#
#   monad-fork/monad/category/execution/monad/chain/monad_chain.hpp   (C++ consensus/genesis)
#   monad-fork/monad-bft/monad-chain-config/src/lib.rs                (Rust chain config)
#   deploy/scripts/devnet.sh                                          (which id it boots)
#   deploy/config/devnet/chain-config.override.toml                   (chain_id + epoch_length)
#
# A drift between them does not fail to compile. It fails at startup on a chain
# that CI spends 30 minutes building, or worse: the node accepts the override,
# the script waits for boundaries that the chain's real epoch length makes
# hours away, and the failure reads as a timeout. This check costs a second.
#
# It also pins the override file's *field set* to the Rust struct's, because
# `MonadChainConfig` uses `deny_unknown_fields` without `default`: a renamed or
# added field turns into a startup error that nobody sees until a full devnet
# run.
#
# Runs on macOS: python3 + grep only.
# -----------------------------------------------------------------------------
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

CPP_CHAIN_HPP="monad-fork/monad/category/execution/monad/chain/monad_chain.hpp"
RUST_CHAIN_CONFIG="monad-fork/monad-bft/monad-chain-config/src/lib.rs"
RUST_STAKING_CONFIG="monad-fork/monad-bft/monad-chain-config/src/staking_config.rs"
DEVNET_SH="deploy/scripts/devnet.sh"
DEVNET_MULTI_SH="deploy/scripts/devnet-multi.sh"
DEVNET_MULTI_REGISTRY_SH="deploy/scripts/devnet-multi-registry.sh"
OVERRIDE="deploy/config/devnet/chain-config.override.toml"

pass=0
fail=0
ok()   { pass=$((pass + 1)); printf '[PASS] %s\n' "$1"; }
bad()  { fail=$((fail + 1)); printf '[FAIL] %s\n' "$1"; }

for f in "$CPP_CHAIN_HPP" "$RUST_CHAIN_CONFIG" "$RUST_STAKING_CONFIG" "$DEVNET_SH" "$DEVNET_MULTI_SH" "$DEVNET_MULTI_REGISTRY_SH" "$OVERRIDE"; do
  [[ -f "$f" ]] || { bad "missing $f"; printf '\nSummary: PASS=%d FAIL=%d\n' "$pass" "$fail"; exit 1; }
done

python3 - "$CPP_CHAIN_HPP" "$RUST_CHAIN_CONFIG" "$RUST_STAKING_CONFIG" "$DEVNET_SH" "$DEVNET_MULTI_SH" "$DEVNET_MULTI_REGISTRY_SH" "$OVERRIDE" <<'PY'
import os
import re
import stat
import subprocess
import sys
import tomllib

(cpp_hpp, rust_lib, rust_staking, devnet_sh, devnet_multi_sh,
 registry_sh_p, override_path) = sys.argv[1:8]
failures = []
passes = []


def ok(msg):
    passes.append(msg)


def bad(msg):
    failures.append(msg)


def read(path):
    with open(path, encoding="utf-8") as fh:
        return fh.read()


# ---------------------------------------------------------------- constants --
cpp = read(cpp_hpp)
m = re.search(r"MERITIUM_DEVNET_CHAIN_ID\s*=\s*([0-9']+)\s*;", cpp)
cpp_devnet = int(m.group(1).replace("'", "")) if m else None
m = re.search(r"MERITIUM_TESTNET_CHAIN_ID\s*=\s*([0-9']+)\s*;", cpp)
cpp_testnet = int(m.group(1).replace("'", "")) if m else None

rust = read(rust_lib)
m = re.search(r"pub const MERITIUM_DEVNET_CHAIN_ID: u64 = ([0-9_]+);", rust)
rust_devnet = int(m.group(1).replace("_", "")) if m else None
m = re.search(r"pub const MERITIUM_TESTNET_CHAIN_ID: u64 = ([0-9_]+);", rust)
rust_testnet = int(m.group(1).replace("_", "")) if m else None

script = read(devnet_sh)
m = re.search(r'CHAIN_ID="\$\{CHAIN_ID:-([0-9]+)\}"', script)
script_devnet = int(m.group(1)) if m else None

with open(override_path, "rb") as fh:
    override = tomllib.load(fh)

values = {
    "C++ MERITIUM_DEVNET_CHAIN_ID": cpp_devnet,
    "Rust MERITIUM_DEVNET_CHAIN_ID": rust_devnet,
    "devnet.sh default CHAIN_ID": script_devnet,
    "chain-config.override.toml chain_id": override.get("chain_id"),
}
missing = [k for k, v in values.items() if v is None]
if missing:
    bad("could not read: " + ", ".join(missing))
else:
    distinct = set(values.values())
    if len(distinct) == 1:
        ok("devnet chain id is 20260402 in all four places (C++, Rust, script, override)")
    else:
        bad("devnet chain id disagrees: "
            + ", ".join(f"{k}={v}" for k, v in values.items()))

for name, devnet, testnet in (("C++", cpp_devnet, cpp_testnet),
                              ("Rust", rust_devnet, rust_testnet)):
    if devnet is None or testnet is None:
        continue
    if devnet != testnet:
        ok(f"{name}: devnet chain id is distinct from testnet ({devnet} != {testnet})")
    else:
        bad(f"{name}: devnet and testnet share chain id {devnet} — the devnet "
            "cannot take an epoch override (this was the M-06 blocker)")

# --------------------------------------------------------------- epoch rules --
epoch_length = override.get("epoch_length")
if isinstance(epoch_length, int) and 0 < epoch_length <= 1000:
    ok(f"override epoch_length={epoch_length}: a boundary is reachable in a test "
       f"(3 boundaries ~= {3 * epoch_length} blocks)")
else:
    bad(f"override epoch_length={epoch_length!r} must be a positive int <= 1000; "
        "anything larger makes the boundary unreachable in CI")

delay = override.get("epoch_start_delay")
if isinstance(delay, int) and delay > 0:
    ok(f"override epoch_start_delay={delay} rounds (must be > 0: the round clock "
       "must not enter the new epoch before its validator set is installed)")
else:
    bad(f"override epoch_start_delay={delay!r} must be a positive int")

# ------------------------------------------- the override is actually applied --
if "--devnet-chain-config-override" in script:
    ok("devnet.sh passes --devnet-chain-config-override to monad-node")
else:
    bad("devnet.sh never passes --devnet-chain-config-override: the file would be "
        "dead weight and the epoch would stay at the chain-config default")

if re.search(r"verify-epoch\)\s*cmd_verify_epoch", script):
    ok("devnet.sh exposes the verify-epoch action")
else:
    bad("devnet.sh has no verify-epoch dispatch — nothing asserts the boundary path")

# The 3-validator script repeats the same chain id and override wiring. A
# drift here fails as "the node refuses the override" on a chain CI spent
# 40 minutes building, so pin it at the same place.
multi = read(devnet_multi_sh)
m = re.search(r'CHAIN_ID="\$\{CHAIN_ID:-([0-9]+)\}"', multi)
multi_devnet = int(m.group(1)) if m else None
if multi_devnet is not None and multi_devnet == override.get("chain_id"):
    ok("devnet-multi.sh default CHAIN_ID matches the devnet chain id")
else:
    bad(f"devnet-multi.sh default CHAIN_ID={multi_devnet!r} != override chain_id "
        f"{override.get('chain_id')!r}")
if "--devnet-chain-config-override" in multi:
    ok("devnet-multi.sh passes --devnet-chain-config-override to monad-node")
else:
    bad("devnet-multi.sh never passes --devnet-chain-config-override")
if re.search(r"verify-epoch\)\s*cmd_verify_epoch", multi):
    ok("devnet-multi.sh exposes the verify-epoch action")
else:
    bad("devnet-multi.sh has no verify-epoch dispatch — nothing asserts the multi-validator boundary path")

# --------------------------------------------- field set matches the Rust type --
def struct_fields(source, name):
    m = re.search(r"pub struct " + name + r"\s*\{(.*?)\n\}", source, re.S)
    if not m:
        m = re.search(r"struct " + name + r"\s*\{(.*?)\n\}", source, re.S)
    if not m:
        return None
    return set(re.findall(r"^\s*(?:pub\s+)?([a-z_][a-z0-9_]*)\s*:", m.group(1), re.M))


chain_fields = struct_fields(rust, "MonadChainConfig")
staking = read(rust_staking)
staking_fields = struct_fields(staking, "MonadStakingConfig")
reward_fields = struct_fields(staking, "BlockRewardConfig")

if chain_fields is None or staking_fields is None or reward_fields is None:
    bad("could not parse MonadChainConfig / MonadStakingConfig / BlockRewardConfig "
        "field lists out of the Rust sources")
else:
    got_top = set(override)
    want_top = (chain_fields - {"staking_config"}) | {"staking_config"}
    if got_top == want_top:
        ok(f"override top-level keys match MonadChainConfig ({len(want_top)} fields)")
    else:
        bad("override keys do not match MonadChainConfig: "
            f"missing={sorted(want_top - got_top)} unknown={sorted(got_top - want_top)}")

    got_staking = set(override.get("staking_config", {}))
    if got_staking == staking_fields:
        ok(f"override [staking_config] keys match MonadStakingConfig")
    else:
        bad("[staking_config] keys do not match MonadStakingConfig: "
            f"missing={sorted(staking_fields - got_staking)} "
            f"unknown={sorted(got_staking - staking_fields)}")

    reward = override.get("staking_config", {}).get("block_reward_v_one", {})
    if isinstance(reward, dict) and set(reward) == reward_fields:
        ok("override block_reward_v_one keys match BlockRewardConfig")
    else:
        bad("block_reward_v_one keys do not match BlockRewardConfig: "
            f"missing={sorted(reward_fields - set(reward if isinstance(reward, dict) else {}))} "
            f"unknown={sorted(set(reward if isinstance(reward, dict) else {}) - reward_fields)}")

# ---------------------------------------- M-06 registry membership scenario --
registry_sh = read(registry_sh_p)
if os.stat(registry_sh_p).st_mode & stat.S_IXUSR:
    ok("devnet-multi-registry.sh is executable")
else:
    bad("devnet-multi-registry.sh is not executable")

syntax = subprocess.run(["bash", "-n", devnet_multi_sh, registry_sh_p],
                        capture_output=True, text=True)
if syntax.returncode == 0:
    ok("devnet-multi.sh and devnet-multi-registry.sh pass bash -n")
else:
    bad("bash -n failed: " + (syntax.stderr.strip() or syntax.stdout.strip()))

if "validator-registry-address" in multi and "validator_registry_address" in multi:
    ok("devnet-multi.sh injects [meritium].validator_registry_address from the address file")
else:
    bad("devnet-multi.sh does not wire validator-registry-address into node.toml")

if 'rm -f "$DEVNET_DIR/config/validator-registry-address"' in multi:
    ok("devnet-multi.sh reset drops the registry address together with the chain data")
else:
    bad("devnet-multi.sh reset does not remove the stale registry address")

m = re.search(r'CHAIN_ID="\$\{CHAIN_ID:-([0-9]+)\}"', registry_sh)
registry_chain = int(m.group(1)) if m else None
if registry_chain == override.get("chain_id"):
    ok("devnet-multi-registry.sh default CHAIN_ID matches the devnet chain id")
else:
    bad(f"devnet-multi-registry.sh default CHAIN_ID={registry_chain!r} != override "
        f"chain_id {override.get('chain_id')!r}")

registry_requirements = {
    "address file + config injection": (
        "validator-registry-address" in registry_sh and "validator_registry_address" in registry_sh),
    "creates the shared config dir before writing the address": (
        'mkdir -p "$DEVNET_DIR/config"' in registry_sh),
    "epoch_length from the devnet override": (
        "chain-config.override.toml" in registry_sh and "epoch_length" in registry_sh),
    "restart through devnet-multi.sh down/up": (
        '"$MULTI_SH" down' in registry_sh and '"$MULTI_SH" up' in registry_sh),
    "membership grow/exit/shrink verification": (
        "requestExit()" in registry_sh and "registry_log_check" in registry_sh
        and "valset_len" in registry_sh),
    "live-member stop and restart recovery": (
        "stop-node" in registry_sh and "start-node" in registry_sh
        and "stop-node)" in multi and "start-node)" in multi),
    "slash() filtering and excluded-member offline check": (
        "slash(address,uint128,string)" in registry_sh and "totalSlashed" in registry_sh
        and 'mode == "slashed"' in registry_sh and "h_removed_b" in registry_sh),
    "active-voter stop tolerance branch for N>=4": (
        "assert_active_voter" in registry_sh and "tolerate_active_loss" in registry_sh
        and '"$NODE_COUNT" -ge 4' in registry_sh and "h_stall_b" in registry_sh),
    "deploy only in an early-epoch window so no boundary lands mid-registration": (
        "max_rem" in registry_sh and "reserve" in registry_sh and "block_number" in registry_sh
        and "early-epoch deploy window" in registry_sh),
}
for label, present in registry_requirements.items():
    if present:
        ok(f"devnet-multi-registry.sh covers {label}")
    else:
        bad(f"devnet-multi-registry.sh is missing coverage for {label}")

for msg in passes:
    print(f"[PASS] {msg}")
for msg in failures:
    print(f"[FAIL] {msg}")
print()
print(f"Summary: PASS={len(passes)} FAIL={len(failures)}")
sys.exit(1 if failures else 0)
PY
