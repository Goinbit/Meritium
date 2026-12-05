# Phase A (2026-04) — the monad-bft implementation that ran for 24h

This directory preserves the Meritium `monad-bft` changes that were **actually
running** during the 2026-04-24 testnet steady state (5-agent reward split,
1% protocol fund, 24h with < 0.001% emission error). It is the only code in the
project where that configuration was proven in production-like conditions.

## What is here

`monad-bft-phase-a.patch` — 23 files, 1,992 insertions, as a patch against the
upstream `monad-bft` tree (`7bff1fc0`). It is the diff from the local branch `master`
(`d03214bf`, based on upstream `7bff1fc0` "Fix coherency test harness") down to
its parent.

Contains, among other things:

| Area | What it does |
|---|---|
| `monad-system-calls/src/validator.rs` | Partitions block system txs into Monad staking txs (checked against the expected list) and Meritium oracle txs (structurally validated, with `MAX_REWARD_PER_BLOCK` value cap + calldata shape check). This is the G5 fix that stopped the devnet from rejecting its own oracle transactions. |
| `monad-system-calls/src/lib.rs` | A1 (no bare `assert!` on attacker-controlled block contents), A2/A6 oracle tx bounds, M7 oracle bundle plumbing. |
| `monad-blocksync` | Single-validator devnet no longer panics with "no nodes to blocksync from". |
| `monad-chain-config` | `chain_id` 888 mainnet / 20260401 devnet, `epoch_length` 1M workaround, separate `MERITIUM_STAKING_CONFIG`. |
| `monad-node` | Oracle bundle assembly (PoAW reward / VRF audit / threshold verification) wired into the txpool. |

## Why a patch and not a branch

Scrubbing the key out of that lineage and pushing it as `archive/phase-a-2026-04`
was tried and rejected: the revoked system-sender key is hardcoded in the
**upstream** Category Labs tree, so it is present in every one of the 2,382
commits on that line. Removing it rewrites all 2,382 of them, which would upload
a complete second copy of `monad-bft`'s history to the fork to preserve seven
Meritium commits. That is a lot of repository for no review benefit.

A patch keeps the part that matters (the code, in text, greppable and
`git apply`-able) without duplicating history.

## The key is zeroed

In this export the system-sender private key literal is replaced with 64 zeros,
the same convention used for the 2026-12-04 history rewrite. The patch therefore
**cannot sign transactions** and must not be treated as a runnable checkout. The
validator partition logic does not need a key to read or to reuse.

Note the historical hazard this code has and the current branch does not: it
stamps `SYSTEM_SENDER_ETH_ADDRESS` as a constant instead of deriving it from the
signer, so a rotated key silently produced transactions carrying someone else's
address. That is the bug M-01 fixed on the current branch; do not copy the
constant-stamping pattern back.

## How it relates to the current branch

Current branch (`meritium/chain-id-888-rust`) is a **different design**, not a
later revision of this one:

- Phase A (this patch): validators partition meritium txs and only structurally
  validate them, so the proposer may use a dynamic reward source.
- Current branch: validators reconstruct the exact expected list from
  `build_meritium_reward_entries_for_seq`, so the reward source must be
  deterministic. That is what makes M-11 (reward-signal indexer) unusable, and
  why it is guarded.

Neither has real PoAW rewards on chain (M-05). Choosing between the two designs
is recorded in `deploy/MAINNET_BLOCKERS.md` M-11.

Several Phase A findings are superseded on the current branch by stricter work:
M-01 (address-based revoked-key denylist instead of a stored key), M-02 (VRF
verification), M-10 (mainnet must not fall back to `validators.toml`).

## Using it

The one thing it deliberately does **not** carry is the `monad-execution` entry:
April's tree had it as a symlink to the Meritium C++ fork (the CI arrangement),
upstream has it as a submodule gitlink, and including that type change makes
`git apply` abort with "expected submodule path 'monad-execution' not to be a
symbolic link". Check out the submodule pointer yourself if you need it.

```bash
# inside a monad-bft checkout at upstream 7bff1fc0 (or any tree close to it)
git apply --stat deploy/archive/phase-a-2026-04/monad-bft-phase-a.patch
git apply      deploy/archive/phase-a-2026-04/monad-bft-phase-a.patch

# or just read the partitioned-validation hunk
sed -n '/diff --git a\/monad-system-calls\/src\/validator.rs/,/^diff --git a\/monad-system-calls\/src\/[^v]/p' \
  deploy/archive/phase-a-2026-04/monad-bft-phase-a.patch | head -120
```

Full lineage (all 2,382 commits, key intact) is in
`~/meritium-rewrite-backup-20261204/monad-bft-pre-rewrite.bundle`, mode 600, on
one machine. This patch is the durable copy; the bundle is the convenience copy.
