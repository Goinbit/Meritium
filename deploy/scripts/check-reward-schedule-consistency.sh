#!/usr/bin/env bash
# Cross-language consistency for the Meritium emission schedule.
#
# The schedule now exists in three places:
#   1. monad-system-calls/src/lib.rs          (Rust — the consensus definition)
#   2. category/execution/monad/validate_monad_block.cpp  (C++ — the independent
#      execution-layer check added by M-11 B-1)
#   3. validate_monad_block_test.cpp          (C++ tests)
#
# A drift between (1) and (2) is a consensus split: the proposer would emit a
# list the execution layer rejects, or the execution layer would accept an
# amount the protocol never authorised. Neither shows up as a compile error, and
# both are invisible until the first block that hits the difference — the same
# shape as M-12. This gate is the only thing that ties them together.
#
# Run: ./deploy/scripts/check-reward-schedule-consistency.sh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT_DIR"

python3 - <<'PY'
import re
import sys
import pathlib

RUST = pathlib.Path("monad-fork/monad-bft/monad-system-calls/src/lib.rs")
RUST_CHAIN_IDS = pathlib.Path("monad-fork/monad-bft/monad-chain-config/src/lib.rs")
CPP = pathlib.Path("monad-fork/monad/category/execution/monad/validate_monad_block.cpp")
CPP_TEST = pathlib.Path(
    "monad-fork/monad/category/execution/monad/validate_monad_block_test.cpp"
)
CHAIN_HPP = pathlib.Path(
    "monad-fork/monad/category/execution/monad/chain/monad_chain.hpp"
)
DEVNET_SH = pathlib.Path("deploy/scripts/devnet.sh")

problems = []
checks = 0


def check(label, left, right):
    global checks
    checks += 1
    if left == right:
        print(f"[PASS] {label}")
    else:
        print(f"[FAIL] {label}: rust={left!r} cpp={right!r}")
        problems.append(label)


def read(path):
    if not path.exists():
        print(f"[FAIL] missing file: {path}")
        sys.exit(1)
    return path.read_text()


def cpp_bytes_to_hex(block):
    values = re.findall(r"0x([0-9a-fA-F]{2})", block)
    return "".join(v.lower() for v in values)


def cpp_wallet_array(text, name, count):
    """Extract `name` as a list of hex wallets from a C++ brace-initialised array."""
    match = re.search(
        rf"{name}\s*(?:=\s*)?\{{\s*((?:\{{[^}}]*\}}\s*,?\s*)+)\}}", text, re.S
    )
    if not match:
        print(f"[FAIL] cannot locate {name} in C++ source")
        sys.exit(1)
    wallets = [cpp_bytes_to_hex(block) for block in re.findall(r"\{[^}]*\}", match.group(1))]
    wallets = [w for w in wallets if len(w) == 40]
    if len(wallets) != count:
        print(f"[FAIL] {name}: expected {count} wallets, parsed {len(wallets)}")
        sys.exit(1)
    return wallets


def rust_wallet_list(text, name, count):
    match = re.search(rf"{name}[^=]*=\s*\[(.*?)\];", text, re.S)
    if not match:
        print(f"[FAIL] cannot locate {name} in Rust source")
        sys.exit(1)
    wallets = [w.lower() for w in re.findall(r'hex!\("(?:0x)?([0-9a-fA-F]{40})"\)', match.group(1))]
    if len(wallets) != count:
        print(f"[FAIL] {name}: expected {count} wallets, parsed {len(wallets)}")
        sys.exit(1)
    return wallets


def rust_u64(text, name):
    match = re.search(rf"{name}\s*:\s*u64\s*=\s*([\d_]+)", text)
    if not match:
        print(f"[FAIL] cannot locate {name} in Rust source")
        sys.exit(1)
    return int(match.group(1).replace("_", ""))


def rust_u128(text, name):
    match = re.search(rf"{name}\s*:\s*u128\s*=\s*([\d_]+)", text)
    if not match:
        print(f"[FAIL] cannot locate {name} in Rust source")
        sys.exit(1)
    return int(match.group(1).replace("_", ""))


def cpp_u64(text, name):
    match = re.search(rf"{name}\s*=\s*([\d']+)", text)
    if not match:
        print(f"[FAIL] cannot locate {name} in C++ source")
        sys.exit(1)
    return int(match.group(1).replace("'", ""))


def sh_int(text, name):
    """Top-level `NAME=1234` assignment in a bash script."""
    match = re.search(rf"(?m)^{re.escape(name)}=(\d+)\s*$", text)
    if not match:
        print(f"[FAIL] cannot locate {name} in devnet.sh")
        sys.exit(1)
    return int(match.group(1))


def sh_default_int(text, name):
    """`NAME="${NAME:-1234}"` — an overridable integer default in a bash script."""
    match = re.search(rf'(?m)^{re.escape(name)}="\$\{{{re.escape(name)}:-(\d+)\}}"', text)
    if not match:
        print(f"[FAIL] cannot locate overridable {name} default in devnet.sh")
        sys.exit(1)
    return int(match.group(1))


def sh_wallet_list(text, name, count):
    match = re.search(rf"(?m)^{re.escape(name)}=\(\s*((?:\s*0x[0-9a-fA-F]{{40}}\s*)+)\)", text)
    if not match:
        print(f"[FAIL] cannot locate {name} in devnet.sh")
        sys.exit(1)
    wallets = [w.lower() for w in re.findall(r"0x([0-9a-fA-F]{40})", match.group(1))]
    if len(wallets) != count:
        print(f"[FAIL] {name}: expected {count} wallets, parsed {len(wallets)}")
        sys.exit(1)
    return wallets


rust = read(RUST)
rust_chain_ids = read(RUST_CHAIN_IDS)
cpp = read(CPP)
cpp_test = read(CPP_TEST)
devnet_sh = read(DEVNET_SH)
chain = read(CHAIN_HPP)

# --- payees ---------------------------------------------------------------
rust_agents = rust_wallet_list(rust, "MERITIUM_DEFAULT_AGENT_WALLETS", 5)
cpp_agents = cpp_wallet_array(cpp, "MERITIUM_FOUNDER_WALLETS", 5)
test_agents = cpp_wallet_array(cpp_test, "FOUNDER_WALLETS", 5)

check("agent wallets: Rust == C++ validator", rust_agents, cpp_agents)
check("agent wallets: Rust == C++ tests", rust_agents, test_agents)

rust_fund = re.search(
    r'MERITIUM_PROTOCOL_FUND_ADDRESS[^=]*=\s*Address::new\(hex!\("(?:0x)?([0-9a-fA-F]{40})"\)\)',
    rust,
)
if not rust_fund:
    print("[FAIL] cannot locate MERITIUM_PROTOCOL_FUND_ADDRESS in Rust source")
    sys.exit(1)
fund_match = re.search(
    r"MERITIUM_PROTOCOL_FUND_WALLET\{\s*((?:0x[0-9a-fA-F]{2}\s*,?\s*)+)\}", cpp
)
if not fund_match:
    print("[FAIL] cannot locate MERITIUM_PROTOCOL_FUND_WALLET in C++ source")
    sys.exit(1)
check(
    "protocol fund wallet: Rust == C++",
    rust_fund.group(1).lower(),
    cpp_bytes_to_hex(fund_match.group(1)),
)
test_fund = re.search(
    r"PROTOCOL_FUND_WALLET\s*=\s*\{\s*((?:0x[0-9a-fA-F]{2}\s*,?\s*)+)\}", cpp_test
)
if not test_fund:
    print("[FAIL] cannot locate PROTOCOL_FUND_WALLET in C++ tests")
    sys.exit(1)
check(
    "protocol fund wallet: Rust == C++ tests",
    rust_fund.group(1).lower(),
    cpp_bytes_to_hex(test_fund.group(1)),
)

# The one-command devnet prints a by-hand verification report against hard-coded
# numbers. If those drift from the protocol the report lies: it would call a
# wrong chain correct, or fail a correct one. Pin them to the Rust definition.
check(
    "devnet.sh agent wallets: == Rust payees",
    rust_agents,
    sh_wallet_list(devnet_sh, "AGENT_WALLETS", 5),
)
devnet_fund = re.search(r"(?m)^FUND_WALLET=0x([0-9a-fA-F]{40})\s*$", devnet_sh)
if not devnet_fund:
    print("[FAIL] cannot locate FUND_WALLET in devnet.sh")
    sys.exit(1)
check(
    "devnet.sh fund wallet: == Rust",
    rust_fund.group(1).lower(),
    devnet_fund.group(1).lower(),
)
check(
    "devnet.sh per-agent wei: == Rust",
    rust_u128(rust, "MERITIUM_PER_AGENT_REWARD_WEI"),
    sh_int(devnet_sh, "PER_AGENT_WEI"),
)
check(
    "devnet.sh fund wei: == Rust",
    rust_u128(rust, "MERITIUM_PROTOCOL_FEE_WEI"),
    sh_int(devnet_sh, "FUND_WEI"),
)
check(
    "devnet.sh total wei: == 3 MTC",
    3 * 10**18,
    sh_int(devnet_sh, "TOTAL_WEI"),
)
# The devnet chain id is now the Rust "devnet" constant: Meritium gave the
# devnet its own id (20260402) precisely so `--devnet-chain-config-override`
# could be used to shrink the epoch length for testing (M-06). Both the devnet
# and the testnet ids route to the 2,000,000-block halving interval, so the
# strict emission schedule applies either way; what matters here is that
# node.toml and the execution engine agree, or the node refuses to start with
# "wrong chain id".
check(
    "devnet.sh default chain id: == C++ monad_devnet chain id",
    cpp_u64(chain, "MERITIUM_DEVNET_CHAIN_ID"),
    sh_default_int(devnet_sh, "CHAIN_ID"),
)

# --- amounts --------------------------------------------------------------
check(
    "per-agent reward wei",
    rust_u128(rust, "MERITIUM_PER_AGENT_REWARD_WEI"),
    cpp_u64(cpp, "MERITIUM_PER_AGENT_REWARD_WEI"),
)
check(
    "protocol fee wei",
    rust_u128(rust, "MERITIUM_PROTOCOL_FEE_WEI"),
    cpp_u64(cpp, "MERITIUM_PROTOCOL_FEE_WEI"),
)
check(
    "per-agent reward wei (C++ tests)",
    rust_u128(rust, "MERITIUM_PER_AGENT_REWARD_WEI"),
    cpp_u64(cpp_test, "PER_AGENT_REWARD_WEI"),
)
check(
    "protocol fee wei (C++ tests)",
    rust_u128(rust, "MERITIUM_PROTOCOL_FEE_WEI"),
    cpp_u64(cpp_test, "PROTOCOL_FEE_WEI"),
)

# --- halving schedule (M-12) ---------------------------------------------
check(
    "mainnet halving interval",
    rust_u64(rust, "MERITIUM_HALVING_INTERVAL_MAINNET_BLOCKS"),
    cpp_u64(cpp, "MERITIUM_HALVING_MAINNET_BLOCKS"),
)
check(
    "devnet halving interval",
    rust_u64(rust, "MERITIUM_HALVING_INTERVAL_DEVNET_BLOCKS"),
    cpp_u64(cpp, "MERITIUM_HALVING_DEVNET_BLOCKS"),
)
check(
    "mainnet halving interval (C++ tests)",
    rust_u64(rust, "MERITIUM_HALVING_INTERVAL_MAINNET_BLOCKS"),
    cpp_u64(cpp_test, "MAINNET_HALVING_BLOCKS"),
)
check(
    "devnet halving interval (C++ tests)",
    rust_u64(rust, "MERITIUM_HALVING_INTERVAL_DEVNET_BLOCKS"),
    cpp_u64(cpp_test, "DEVNET_HALVING_BLOCKS"),
)

# Chain ids. Three C++ copies exist: the execution-layer check, the chain
# definitions in monad_chain.hpp, and the tests. All of them must agree with the
# Rust constants, or a node can route to a different halving schedule than the
# one the proposer used.
testnet = rust_u64(rust_chain_ids, "MERITIUM_TESTNET_CHAIN_ID")
devnet = rust_u64(rust_chain_ids, "MERITIUM_DEVNET_CHAIN_ID")
mainnet = rust_u64(rust_chain_ids, "MERITIUM_MAINNET_CHAIN_ID")

check(
    "mainnet chain id: Rust == C++ schedule == C++ chain == C++ tests",
    [mainnet] * 3,
    [
        cpp_u64(cpp, "MERITIUM_MAINNET_ID"),
        cpp_u64(chain, "MERITIUM_MAINNET_CHAIN_ID"),
        cpp_u64(cpp_test, "MERITIUM_MAINNET_ID"),
    ],
)
check(
    "testnet chain id: Rust == C++ schedule == C++ chain == C++ tests",
    [testnet] * 3,
    [
        cpp_u64(cpp, "MERITIUM_TESTNET_ID"),
        cpp_u64(chain, "MERITIUM_TESTNET_CHAIN_ID"),
        cpp_u64(cpp_test, "MERITIUM_TESTNET_ID"),
    ],
)
# monad_chain.hpp used to alias its devnet constant to the testnet id; since
# 2026-12-09 the devnet has its own id (so it can take an epoch-length
# override), and all three C++ copies must now say so.
check(
    "devnet chain id: Rust == C++ schedule == C++ chain == C++ tests",
    [devnet] * 3,
    [
        cpp_u64(cpp, "MERITIUM_DEVNET_ID"),
        cpp_u64(chain, "MERITIUM_DEVNET_CHAIN_ID"),
        cpp_u64(cpp_test, "MERITIUM_DEVNET_ID"),
    ],
)

# --- arithmetic invariant -------------------------------------------------
# 5 x per-agent + fee must be exactly the 3 MTC block reward the tokenomics
# document specifies, at every halving level that is arithmetically exact.
per_agent = rust_u128(rust, "MERITIUM_PER_AGENT_REWARD_WEI")
fee = rust_u128(rust, "MERITIUM_PROTOCOL_FEE_WEI")
checks += 1
if 5 * per_agent + fee == 3 * 10**18:
    print("[PASS] 5 x per-agent + fee == 3 MTC")
else:
    print(f"[FAIL] 5 x per-agent + fee != 3 MTC ({5 * per_agent + fee})")
    problems.append("block reward invariant")

checks += 1
if 5 * per_agent == 99 * fee:
    print("[PASS] agent total : fund == 99 : 1")
else:
    print(f"[FAIL] agent total : fund != 99 : 1 ({5 * per_agent} vs {99 * fee})")
    problems.append("99:1 ratio")

print(f"\nSummary: checks={checks} problems={len(problems)}")
sys.exit(1 if problems else 0)
PY
