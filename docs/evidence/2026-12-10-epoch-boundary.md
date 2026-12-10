# 2026-12-09/10 — an epoch boundary finally ran on a chain

## Why this needed a new chain id

M-06 was stuck for a structural reason, not for lack of a test. The only way to
shorten an epoch for testing is `monad-node --devnet-chain-config-override`, and
`MonadChainConfig::new` honours that file **only** for the devnet chain ids
(20143 / 20260402). But the C++ `monad_devnet` reported 20260401 — the same
number as the Meritium *testnet*. A devnet therefore could not take the
override; its epoch stayed at 10,000 blocks and testnet's at 50,000 (~6.5 h).
Nobody waits six hours in CI, so the boundary path had never executed:

- `ValSetUpdater` asks the state backend for the next epoch's validator set at
  each boundary block;
- the reader falls through oracle → triedb FFI → boot-time `validators.toml`;
- if nothing usable comes back, consensus reaches `EmptyValidatorSet` or one
  of two `todo!("handle non-existent validatorset…")` sites and stops.

Submodule commits `7f88215` (C++, devnet id = 20260402) and `652a02ba` (Rust:
parse the real override file in a test) plus parent commit `3dd2cb1` fix that.
`deploy/config/devnet/chain-config.override.toml` sets `epoch_length = 64` and
`epoch_start_delay = 32` *rounds*. The delay is not cosmetic: the set is read
asynchronously after the boundary block finalizes, so a zero delay would let
the round clock enter the new epoch before the set is installed — precisely the
panic the field exists to avoid. Monad's own 5,000-round delay against a
50,000-block epoch would outlast this entire test.

## Artifacts

| What | Run | Result |
|---|---|---|
| Build Evidence at `3dd2cb1` (incl. the override-parser test) | [48295088926](https://github.com/Goinbit/Meritium/actions/runs/48295088926) | 4/4 jobs green |
| Devnet Smoke at the same commit | [48295003630](https://github.com/Goinbit/Meritium/actions/runs/48295003630) | boot + `verify` + `verify-epoch` all green |

Reproduce the boundary check against a booted devnet:

```bash
sudo prlimit --pid $$ --memlock=unlimited:unlimited
./deploy/scripts/devnet.sh up
./deploy/scripts/devnet.sh verify-epoch
gh run download 48295003630 -n devnet-smoke-logs -R Goinbit/Meritium
```

## What the run printed

```
block 195, balances read at that height
  Agent-1      115.830000 MTC  expected     115.830000  OK
  ...
  Total        585.000000 MTC  expected     585.000000  OK

epoch boundary check
  epoch length       : 64 blocks
  block height       : 195 (195 / 64 = 3 boundaries crossed)
  valset reads       : 3
  boot-time fallback : 3
  processes          : monad-node monad-exec monad-rpc
```

And from `monad-node.log`, the actual boundary events:

```
"message":"schedule epoch start epoch","next_epoch":"2","epoch_start_round":"99","block_round":"67"
"message":"triedb returned no valset; using boot-time fallback (testnet)","block_num":"63","requested_epoch":"2","fallback_len":1
"message":"read next validator set from triedb","seq_num_to_read":"63","validator_set_data":"ValidatorSetData(LimitedVec([ValidatorData { node_id: 0209…, stake: Stake(1), cert_pubkey: ab10… }]))"
```

then the same at blocks 127 and 191 for epochs 3 and 4. `585.000000 = 3 × 195`
means the emission equality survived all three; all three processes were still
running afterwards.

## A failed attempt, recorded

The first registry run ([48441740437](https://github.com/Goinbit/Meritium/actions/runs/48441740437))
proved the chain was still healthy at block 265 (three boundaries crossed,
`verify-epoch` green) and died before changing any state: foundry's `cast` takes
`--gas-limit` for an explicit gas limit; `--gas` is no longer an argument. Fixed
in commit `9d87020`.

The second ([48444975766](https://github.com/Goinbit/Meritium/actions/runs/48444975766))
died at the same point, this time silently: `cast send --json` must deserialise
the receipt into cast's own typed struct, which is stricter than monad-rpc's
response. Commit `6f0251e` computes the CREATE address locally with
`cast compute-address`, submits with `--async`, and polls `eth_getCode` and
`activeOperators(0)` for the on-chain result instead of parsing a receipt.

The third ([48449423695](https://github.com/Goinbit/Meritium/actions/runs/48449423695))
failed in `verify-epoch`, before the registry step: at block 193 only two reads
had completed, and the log showed `next valset not ready, sleeping` for the
third — the boundary block is committed before the reader can read it. The
check now polls for the read count rather than treating a guessed height as
proof (commit `18c7c7a`). None of these three runs is evidence about the
registry path; they are recorded so a red badge has an explanation.

## What this proves, and what it does not

**Proves:** boundary detection at a real block height, the next epoch's
validator set being fetched and installed, the round clock switching into the
new epoch 32 rounds later, and continued block production plus emissions across
three consecutive boundaries. That is the part where `EmptyValidatorSet` and
the `todo!()` panics lived.

**Does not prove:** that the validator set came from the on-chain
`ValidatorRegistry`. This devnet has none, so the reader served the set from the
boot-time `validators.toml` fallback — the log says so in plain text, and
`verify-epoch` prints the same caveat rather than letting a reader mistake this
for registry evidence. The registry half is tracked in
`deploy/MAINNET_BLOCKERS.md` M-06 and is exercised by
`deploy/scripts/devnet-registry.sh`.
