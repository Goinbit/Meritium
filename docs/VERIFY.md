# Verify Meritium yourself

当前进度的单页快照（版本锚点、已验证结论、主网差距、不要这样说）在
[`STATUS.md`](STATUS.md)；本文件只回答「怎么复核」。

This repository makes very few claims. Almost all of them are about **one
thing you can check in five minutes**: the chain pays a fixed schedule, and the
execution layer refuses any block that pays something else. Everything else
(mainnet, an audit, the 2026-04 testnet) is either not done or not checkable,
and says so.

Pick the path that matches what you have:

| Path | You need | Takes | What you check |
|---|---|---|---|
| **A. Read a run** | a browser or `gh` | 2 min | somebody else's Linux machine booted the chain from this source |
| **B. Boot it** | Linux x86-64 + AVX2 | ~30 min | the chain runs on *your* machine |
| **C. Do the arithmetic** | nothing | 5 min | the numbers reconcile without trusting the script |
| **D. Run every local gate** | cargo + forge (macOS or Linux) | 3–5 min | every gate, Rust and Solidity suite the repo can check locally |

## D. One command for every local check

```bash
./deploy/scripts/verify-all.sh          # offline gates + Rust + Solidity (~3–5 min)
./deploy/scripts/verify-all.sh --quick  # offline gates only, no toolchain (~seconds)
```

It runs, in order: the mainnet-blocker gate, reward-schedule consistency, devnet
chain-config wiring, the tracked-file keystore scan, key-isolation readiness,
the B1 mirror check, then `cargo fmt --check` + tests for `meritium-node`,
`chain/precompile` and `chain/poaw-engine`, then `forge fmt --check`,
`forge test`, the `AgentRegistry` storage-layout gate, and the
`monad-system-calls` tests that pin the 0x1004 system-call tail order
(the M-13 consensus constraint). Missing toolchains
produce an explicit `SKIP`, never a silent pass; the exit code is non-zero if
any required step fails, and the summary lists the failed steps.

What it still cannot check: a running devnet (path B), the C++ engine /
`monad-node` (Linux-only, see `build-evidence.yml`), multi-validator epoch
transitions, and anything money can buy (audit, HSM custody).

---

## A. Read a run instead of running one

GitHub Actions' `ubuntu-24.04` runners are native x86-64 with AVX2, which is the
only place this C++ engine builds and runs. The `Devnet Smoke` workflow boots a
chain there from the pushed commit and then reconciles it.

```bash
gh run list  -R Goinbit/Meritium --workflow devnet-smoke.yml --limit 3
gh run view  <id> -R Goinbit/Meritium --log
gh run download <id> -R Goinbit/Meritium -n devnet-smoke-logs   # boot logs
```

The run for commit `4fd824d8` (run
[47619359865](https://github.com/Goinbit/Meritium/actions/runs/47619359865))
ends with:

```
block 44, balances read at that height
  Agent-1       26.136000 MTC  expected      26.136000  OK
  ...
  Fund           1.320000 MTC  expected       1.320000  OK
  Total        132.000000 MTC  expected     132.000000  OK

PASS: every block paid 0.594 MTC to five founder wallets and 0.03 MTC to the
      protocol fund, and the C++ execution layer accepted each block only
      because the amounts matched the schedule it computed itself (M-11 B-1).
```

It has been repeated since: run
[47622096400](https://github.com/Goinbit/Meritium/actions/runs/47622096400)
at commit `fb53d691` reached 47 blocks with `141.000000 = 3 × 47`, and run
[48283749210](https://github.com/Goinbit/Meritium/actions/runs/48283749210)
at commit `e888f63` — the commit that wires the on-chain `ValidatorRegistry`
into the validator set — reached the same 47 blocks and the same equality. Its
build evidence is [48279604770](https://github.com/Goinbit/Meritium/actions/runs/48279604770)
(4/4 green, and the only job that compiles `monad-node` at all). Two runs
agreeing is worth more than one succeeding — a single pass can be a coincidence
of timing.

One caveat, because the badge is part of the evidence: the *scheduled* run on
2026-12-07 failed while booting, not while verifying — `devnet.sh` declared a
live `monad-node` dead because `/proc/<pid>/cmdline` is empty between fork and
exec and the check greps it. The chain booted on both sides of that run. The
fix and the reasoning are in
[`docs/evidence/2026-12-09-c4-wiring.md`](evidence/2026-12-09-c4-wiring.md).

Four things to note about that log, because a log is only evidence if you know
what it is evidence *of*:

- The run page names the commit it built. `git log <commit>` shows the exact
  code that produced these numbers — nothing was hand-edited into the log.
- 132 = 3 × 44. The total is not read from a config file; it is the sum of six
  account balances at a fixed block height.
- The download contains `monad-node.log`, `monad-exec.log`, `monad-rpc.log` and
  `smoke.log`. **`monad-exec.log` being empty is the success case**: the engine is
  started at `--log-level ERROR`, so it says nothing while it accepts blocks. When
  it rejects one, the reason lands there — that is how the third attempt failed,
  with `tx 0 … to=0x…1001 validation failed: bad sender`. Grep it for `failed`
  and `error`; an empty file is not a missing file.
- It contains no key material. The validator keystores are not uploaded.

A copy of that output, with the commit hashes and the block-commit lines from
`monad-node.log`, is committed at
`docs/evidence/2026-12-06-devnet-boot.md` so the proof does not expire with the
CI artifact.

## B. Boot it on your own machine

Hard requirement: **native Linux x86-64 with AVX2**. `keccak_impl.S` refuses to
compile without AVX2 and dies with SIGILL if you force it. Apple Silicon and
Windows are out — use a Linux box, a cheap VPS, or the CI path above.

```bash
git clone https://github.com/Goinbit/Meritium.git
cd Meritium

# C++ engine (monad + monad-mpt). AVX2 toolchain file, gcc-15.
git submodule update --init --recursive monad-fork/monad monad-fork/monad-bft
# ... see deploy/README.md §1-4 for the dependency install; the CI workflow
#     .github/workflows/devnet-smoke.yml is the copy that is known to work.

# Rust node + RPC
cd monad-fork/monad-bft
TRIEDB_TARGET=triedb_driver cargo build --release -p monad-node -p monad-rpc
cd ../..

./deploy/scripts/devnet.sh up       # writes genesis, starts node + engine + RPC
./deploy/scripts/devnet.sh verify   # reconciles every wallet against the schedule
./deploy/scripts/devnet-agent-precompile.sh   # call all six 0x0101 selectors over RPC
./deploy/scripts/devnet.sh verify-epoch   # three epoch boundaries, then reconcile
./deploy/scripts/devnet-registry.sh run   # deploy ValidatorRegistry, cross a registry-sourced boundary (needs foundry)
./deploy/scripts/devnet.sh down
```

Data lands in `~/.meritium/devnet`, never in the repo. The triedb is a sparse
512 GiB file, so the filesystem must allow a file that large even though the
blocks themselves are small.

`up` and `verify` are separate commands on purpose: `up` proves the chain runs,
`verify` proves it pays what it promised, and you can run `verify` again hours
later.

Two things this chain does **not** have:

- **Security.** The validator keys are the public test keys from upstream
  Monad's devnet fixtures, with no passphrase, and the reward transactions are
  signed by a throwaway key committed as `deploy/config/devnet/system-sender.key`.
  Anyone who can read this repository can sign as that validator. Never expose
  this chain to a network you do not control.
- **A second validator.** This is a single-validator chain. It says nothing
  about BFT behaviour under a faulty peer.

## C. Check the numbers without trusting the script

`verify` computes what each wallet *should* have and compares. If you do not
want to trust the script's idea of "should", here is the whole rule, and here is
how to check it with `curl`.

Per block, on a Meritium chain:

```
3 MTC total  =  5 × 0.594 MTC (agents)  +  0.03 MTC (protocol fund, 1%)
```

So after N blocks: each agent wallet holds `0.594 × N`, the protocol fund holds
`0.03 × N`, and all six together hold `3 × N`.

```bash
RPC=http://127.0.0.1:8545
call() { curl -s -X POST -H 'Content-Type: application/json' \
  --data "{\"jsonrpc\":\"2.0\",\"method\":\"$1\",\"params\":$2,\"id\":1}" $RPC; }

call eth_blockNumber '[]'
call eth_getBalance '["0xEF08abD86c983EaD2908663d1115fb8Abe4eF176","latest"]'
call eth_getBalance '["0x3Ca55197a258FBC3ABFDB3F3d870D7Cca8b52DEC","latest"]'
```

Balances come back as hex wei. Divide by 1e18 and compare against `0.594 × N`
and `0.03 × N`. The five agent wallets are listed in
`deploy/scripts/devnet.sh` (`AGENT_WALLETS`), and the fund address is
`MERITIUM_PROTOCOL_FUND_ADDRESS` in
`monad-fork/monad-bft/monad-system-calls/src/lib.rs`.

The rule is defined twice, once per language, and the two definitions are
compared by a gate:

| Side | Where | What it does |
|---|---|---|
| Producer (Rust) | `monad-system-calls/src/lib.rs`, `build_meritium_reward_entries_for_seq` | builds five agent entries + one fund entry, amount shifted by `block / halving_interval` |
| Validator (C++) | `category/execution/monad/validate_monad_block.cpp`, `static_validate_monad_body` | recomputes both amounts from `(chain_id, block_number)` and rejects the block unless every value-bearing system tx goes to `0x1001` for exactly that amount |
| Cross-check | `deploy/scripts/check-reward-schedule-consistency.sh` | greps both definitions and fails if the constants disagree |

The C++ check is the interesting one: it is an **equality**, not a cap. Upstream
Monad allowed one reward transaction of up to 25 MON with no constraint on the
recipient; Meritium replaced that with "exactly these six, for exactly these
amounts, or the block is invalid". A block that pays an extra wallet, a wrong
amount, or nothing at all while rewards are enabled is rejected — by the
engine, not by a monitoring script.

```
./deploy/scripts/check-reward-schedule-consistency.sh   # no build needed
```

## What this proves, and what it does not

| Claim | Status |
|---|---|
| A chain boots from this source on Linux x86-64 and produces blocks | **proven** — run 47619359865, 44 blocks; again at the C4 commit `e888f63`, run 48283749210, 47 blocks |
| `monad-node` compiles (the binary, not just its crates) | **proven** — Build Evidence 48279604770 (at the C4 commit) and 48295088926, both 4/4 green |
| Every block pays exactly 3 MTC as 5 × 0.594 + 0.03 | **proven** on that run, to the wei |
| The Agent precompile is reachable through RPC, including a registered Agent | **proven** — run [48907748916](https://github.com/Goinbit/Meritium/actions/runs/48907748916): six real selectors answered through `eth_call`, the fabricated M-09 selector reverted, and a 0x1004 registration made `verifyAgent` / `isRegistered` / `getAgentTier` return `0x01` without restarting RPC. The registration is a **static devnet fixture**, not a live `AgentRegistry.sol` oracle (M-13). Evidence: [`docs/evidence/2026-12-12-agent-registration-e2e.md`](evidence/2026-12-12-agent-registration-e2e.md) |
| An epoch boundary runs on a real chain | **proven** — run [48295003630](https://github.com/Goinbit/Meritium/actions/runs/48295003630): three boundaries at blocks 63/127/191, three validator-set reads, `585 MTC = 3 × 195`, three processes alive; that run used the boot-time `validators.toml` fallback. Run [48464997128](https://github.com/Goinbit/Meritium/actions/runs/48464997128) then deployed a real `ValidatorRegistry` and read the set from its storage at block 319 (`valset_len=1`), continuing to 335 with `1005 MTC = 3 × 335`. Details in [`docs/evidence/2026-12-10-epoch-boundary.md`](evidence/2026-12-10-epoch-boundary.md) |
| The execution layer rejects blocks that pay something else | **proven** on the live chain (it accepted all 44) and by `validate_monad_block_test` — 20 typed cases × 11 trait revisions = 220, including `over_emission_by_one_wei_is_rejected`, `under_emission_by_one_wei_is_rejected`, `extra_reward_txn_is_rejected`, `missing_protocol_fund_is_rejected`, `reward_to_unknown_wallet_is_rejected`, `value_on_non_reward_system_contract_is_rejected` |
| Multi-validator BFT under a faulty peer | **not proven** |
| Mainnet running | **not done** — no public RPC |
| The 2026-04 testnet's block heights and balances | **not verifiable** — that instance was retired; do not trust those numbers |
| Security audit | **not done** — internal review only |

Anything in this repository that quotes block heights, agent balances or "24
hour conservation" from the retired testnet belongs to the table's last-but-one
row. Only what a run id or a command above produces should be treated as
evidence.

## These look like bugs and are not

| Symptom | Why |
|---|---|
| `eth_getBlockByNumber` shows `transactions: []` while the node log says `num_tx=6` | the RPC filters Meritium system transactions; the rewards are there, the JSON-RPC view hides them |
| the chain "does nothing" on the first block | the engine needs the node's statesync socket; `devnet.sh` starts them in the right order, hand-rolled setups often do not |
| `MERITIUM_SYSTEM_SENDER_PRIV_KEY is required in non-test builds` | you are starting the node without a system sender. `devnet.sh` supplies the throwaway devnet pair; a real network supplies the operator's key (see `deploy/config/devnet/README.md`) |
| `validation failed: bad sender` | `MERITIUM_SYSTEM_SENDER_ADDRESS` and the signing key do not match. They must be set as a pair, never guessed |
| `no eth_header found, can't propose` | the first proposal was rejected, usually a dirty forkpoint from an earlier run. `devnet.sh reset` |
| `logs/monad-exec.log` is empty while blocks are clearly being produced | the engine runs at `--log-level ERROR`; silence is the success case. Rejections appear here |

`deploy/README.md` has the longer troubleshooting table.
