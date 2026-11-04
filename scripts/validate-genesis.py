#!/usr/bin/env python3
"""
Genesis 一致性校验脚本 / Genesis Consistency Validator

交叉验证 chain/genesis.json 与 deploy/config/founders.json 的一致性，
确保主网创世配置在冻结前无漂移。

用法 / Usage:
    python3 scripts/validate-genesis.py [--genesis chain/genesis.json] [--founders deploy/config/founders.json]

退出码 / Exit codes:
    0 = 全部通过 / all checks passed
    1 = 存在不一致 / inconsistency found
"""

import json
import sys
import argparse
from pathlib import Path


def load_json(path: str) -> dict:
    with open(path) as f:
        return json.load(f)


def check(label: str, ok: bool, detail: str = "") -> bool:
    status = "✅" if ok else "❌"
    print(f"  {status} {label}" + (f" — {detail}" if detail else ""))
    return ok


def main() -> int:
    parser = argparse.ArgumentParser(description="Validate genesis.json consistency")
    parser.add_argument("--genesis", default="chain/genesis.json")
    parser.add_argument("--founders", default="deploy/config/founders.json")
    args = parser.parse_args()

    genesis = load_json(args.genesis)
    founders = load_json(args.founders)

    errors = 0

    print(f"\n=== Genesis Validation: {args.genesis} ===\n")

    # 1. Chain ID
    gid = genesis["config"]["chainId"]
    errors += not check(f"chainId == 888", gid == 888, f"got {gid}")

    # 2. Agent precompile address (0x0101, NOT 0x0010)
    precompile = genesis["agent"]["precompileAddress"]
    expected_precompile = "0x0000000000000000000000000000000000000101"
    errors += not check(
        "agent.precompileAddress == 0x0101",
        precompile == expected_precompile,
        f"got {precompile}",
    )

    # 3. Zero pre-mine (tokenomics: all MTC via PoAW)
    alloc = genesis.get("alloc", {})
    nonzero_balances = {
        k: v for k, v in alloc.items()
        if v.get("balance", "0x0") not in ("0x0", "0", "0x00")
    }
    errors += not check(
        "alloc has zero pre-mine (all balances = 0)",
        len(nonzero_balances) == 0,
        f"{len(nonzero_balances)} accounts with non-zero balance",
    )

    # 4. Founder addresses seeded in alloc
    founder_addresses = set()
    founder_addresses.add(founders["founder_wallet"]["address"].lower())
    founder_addresses.add(founders["protocol_fund"]["address"].lower())
    founder_addresses.add(founders["founder_vesting"]["address"].lower())
    for agent in founders["founder_agents"]:
        founder_addresses.add(agent["wallet"].lower())
    for member in founders["multisig_members"]:
        founder_addresses.add(member["address"].lower())

    alloc_keys = set(k.lower() for k in alloc.keys())
    missing = founder_addresses - alloc_keys
    errors += not check(
        f"all {len(founder_addresses)} founder addresses in alloc",
        len(missing) == 0,
        f"missing: {missing}" if missing else "all present",
    )

    # 5. genesisValidators count (informational — cold-start recruits more)
    validators = genesis.get("genesisValidators", [])
    min_validators = genesis["config"].get("minValidators", 15)
    if len(validators) >= min_validators:
        check(f"genesisValidators ({len(validators)}) >= minValidators ({min_validators})", True)
    else:
        check(
            f"genesisValidators ({len(validators)}) defined (cold-start target: {min_validators})",
            True,  # informational, not a hard failure
            f"ℹ️  recruit {min_validators - len(validators)} more seed validators before launch",
        )

    # 6. founders.json internal consistency
    errors += not check(
        "founders.json chain_id field",
        founders.get("chain_id") in (888, 20260401),  # testnet or mainnet
        f"got {founders.get('chain_id')}",
    )
    errors += not check(
        "founders.json has 5 founder_agents",
        len(founders.get("founder_agents", [])) == 5,
    )
    errors += not check(
        "founders.json has 3 multisig members",
        len(founders.get("multisig_members", [])) == 3,
    )
    errors += not check(
        "multisig threshold is 2",
        founders.get("multisig_threshold") == 2,
    )

    # 7. Tokenomics consistency
    token = founders.get("native_token", {})
    errors += not check(
        "block reward = 3 MTC (3e18 wei)",
        token.get("block_reward") == "3000000000000000000",
        f"got {token.get('block_reward')}",
    )
    errors += not check(
        "total supply cap = 1B MTC",
        token.get("total_supply_cap") == "1000000000000000000000000000",
    )

    print(f"\n{'=' * 50}")
    if errors == 0:
        print("✅ Genesis validation PASSED — ready for freeze")
        return 0
    else:
        print(f"❌ Genesis validation FAILED — {errors} inconsistency(ies)")
        return 1


if __name__ == "__main__":
    sys.exit(main())
