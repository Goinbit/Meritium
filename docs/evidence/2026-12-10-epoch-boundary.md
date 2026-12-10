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

## Registry half — green

| What | Run | Result |
|---|---|---|
| Full devnet-smoke: boot → `verify` → `verify-epoch` → registry deploy/attach/verify | [48464997128](https://github.com/Goinbit/Meritium/actions/runs/48464997128) at `e680ab8` | success, every step green |

What it printed (from the downloaded `registry.log` and `monad-node.log`):

```
[registry] deploying ValidatorRegistry(epoch_length=64, slashManager=0x70997970…) at nonce 0 -> 0x8464135c8F25Da09e49BC8782676a84730C318bC
[registry] deployment tx 0x91fd…; waiting for code at 0x8464…cBC
[registry] deployed (code 19178 hex chars)
[registry] registering the fixture validator (secp 33 bytes, BLS 48 bytes, MIN_STAKE)
[registry] registration tx 0x6c40…; waiting for activeOperators[0] == 0x7099…9C8
[registry] restarting the node with the registry address (chain data is kept)
[registry] node is sourcing validator sets from 0x8464…cBC
[devnet]  block growth: 322 -> 335 over 5s

epoch boundary with on-chain registry
  registry           : 0x8464135c8F25Da09e49BC8782676a84730C318bC
  block height       : 322
  oracle valset reads: 1 (valset came from ValidatorRegistry storage)
  Total       1005.000000 MTC  expected    1005.000000  OK
```

```
"message":"sourcing BFT validator sets from on-chain ValidatorRegistry (C4)","registry":"0x8464…cBC"
"message":"valset sourced from C4 oracle (option B)","block_num":"319","requested_epoch":"6","valset_len":1
```

This is the branch that had never run: `read_validator_set` decoded the
deployed contract's Solidity storage (33-byte compressed secp key, 48-byte BLS
key, stake, ipPort) at finalized block 319, produced one validator entry, and
BFT installed it. The chain then kept producing blocks and paying the exact
schedule up to block 335 (`1005 = 3 × 335`). The `snapshot()` call printed `[]`
at registration time because the contract activates a new validator at
`currentEpoch + 1`; by epoch 6 the oracle saw it. That is contract behaviour,
not a decode failure.

Reproduce the whole thing:

```bash
sudo prlimit --pid $$ --memlock=unlimited:unlimited
./deploy/scripts/devnet.sh up
./deploy/scripts/devnet.sh verify-epoch
./deploy/scripts/devnet-registry.sh run
gh run download 48464997128 -n devnet-smoke-logs -R Goinbit/Meritium
```

## Failed attempts, recorded

The path to green went through six red runs. They are kept here because each
one changed the script in a way a future reader needs to understand, and none
was a protocol failure.

- [48441740437](https://github.com/Goinbit/Meritium/actions/runs/48441740437) —
  `cast send --gas` no longer exists (`--gas-limit`). Fixed in `9d87020`.
- [48444975766](https://github.com/Goinbit/Meritium/actions/runs/48444975766) —
  `cast send --json` must deserialise a receipt into cast's own typed struct,
  stricter than monad-rpc's response; the step died silently. `6f0251e`
  computes the CREATE address with `cast compute-address`, submits `--async`,
  and polls `eth_getCode` / `activeOperators(0)` instead.
- [48449423695](https://github.com/Goinbit/Meritium/actions/runs/48449423695) —
  `verify-epoch` saw only two valset reads at block 193; the third read was
  still waiting for block 191 to finalise. `18c7c7a` polls the log line instead
  of treating a guessed height as proof.
- [48453280251](https://github.com/Goinbit/Meritium/actions/runs/48453280251) —
  txpool rejected the deployment with `Transaction signature is invalid`. Not
  a bad signature: `PoolTx::validate` rejects *any* ordinary tx whose signer is
  the system sender (Anvil key #0). `47f8c91` switched the deployer to the
  public Anvil key #1, which is funded in the same genesis alloc.
- [48457595797](https://github.com/Goinbit/Meritium/actions/runs/48457595797) —
  `Transaction fee too low`: `monad_tfm::base_fee::MIN_BASE_FEE` is 100 gwei
  and the script offered 1. `b6d6451` offers 200 gwei.
- [48460540769](https://github.com/Goinbit/Meritium/actions/runs/48460540769) —
  on restart the C++ engine aborted in `HugeMem::HugeMem` (`mlock` assertion):
  the boot step's `prlimit --memlock=unlimited` applied only to that step's
  shell. `e680ab8` repeats it in the registry step before `devnet.sh up`.

## What this proves, and what it does not

**Proves:** boundary detection at a real block height, the next epoch's
validator set being fetched and installed, the round clock switching into the
new epoch 32 rounds later, and continued block production plus emissions across
three consecutive boundaries (fallback half). Then, in a separate run, the same
path with the set decoded from a **deployed `ValidatorRegistry`** at block 319,
installed into BFT with `valset_len=1`, followed by 16 more blocks of exact
emissions. That is the part where `EmptyValidatorSet` and the `todo!()` panics
lived, and the part where a Solidity storage-layout mismatch would have shown
up as a failed decode or an empty set.

**Does not prove:** anything about a *multi-validator* set change. The devnet
has one validator, so the set has one entry on both sides of the boundary and
no leader rotation or stake-weight transition is exercised. It also does not
exercise slash / exit-notice filtering, a 50,000-block epoch on a public
testnet, or a registry deployed from the mainnet scripts. M-06 stays PARTIAL
until those are covered; see `deploy/MAINNET_BLOCKERS.md`.
