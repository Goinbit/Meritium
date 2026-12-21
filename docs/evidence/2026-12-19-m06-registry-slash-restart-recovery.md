# M-06: registry membership change (3 → 4 → 3 → 2), `slash()` filtering, and live-member restart recovery

- **Date**: 2026-12-19
- **Workflow run**: [`50439433958`](https://github.com/Goinbit/Meritium/actions/runs/50439433958)
  (Devnet Smoke, `success`, 2026-12-19T03:45:48Z → 04:20:14Z, 34m26s)
- **Tested commit**: `23fc22b3efa967d0d7a824b6cf1b4efb7f943d5f`
  (`devnet: wait for locked validator set to activate before node stop (M-06)`)
- **Submodules**: `monad-fork/monad` `ba43936b812527378d3a73765f41eaea1aef9d7b`,
  `monad-fork/monad-bft` `139801fa4b762f3834c2a2b3fc1053049e55be55`
- **Artifact**: `devnet-multi-smoke-logs` on that run (configs + logs only, no keystores)
- **Status**: M-06 stays **🟡 PARTIAL** — this run proves more of the registry
  epoch-boundary path on a single-host 3-validator devnet, not active-voter
  fault tolerance in a >2/3 quorum, a public network, a 50,000-block epoch,
  or an audit.

## What changed since run 50326851428

Run [`50326851428`](https://github.com/Goinbit/Meritium/actions/runs/50326851428)
(2026-12-18) proved registry-sourced membership growth 3→4 and shrink 4→3 via
`requestExit()` while all 3 live nodes stayed up. This pass adds to
`deploy/scripts/devnet-multi-registry.sh` and `deploy/scripts/devnet-multi.sh`:

1. `slash(operator_N, 1 wei, reason)` from the registry's `slashManager`
   (the deployer, public Anvil key #1). The target is a previously voting
   operator (node-3 / Anvil key #3). Stake drops to
   `4999999999999999999999` (< `MIN_STAKE = 5000 MTC`), `slash()` sets
   `exitsAtEpoch`, and `totalSlashed()` becomes `1`.
2. Stop a live member (node-3) of the active 3-member set, observe production
   stalls, restart it against the same chain data, and observe production
   resumes.
3. After the slashed member is filtered out at a later boundary, stop that
   excluded member and observe the remaining 2 active members keep producing,
   then restart the excluded member and re-check all process pairs, RPC, and
   exact emission equality.

A first attempt, run [`50436381156`](https://github.com/Goinbit/Meritium/actions/runs/50436381156)
(`f50c995`), passed the grown/shrunk boundaries, the live-member stop/restart
recovery, and the `slash()` filtering boundary (block 383, 2-member set), but
failed the final excluded-node offline check: node-3 was stopped before the
new epoch had become active in consensus. The validator set locked at a
boundary starts being used `epoch_start_delay = 32` rounds after that boundary
block; stopping node-3 while the chain was still in the previous 3-member
epoch stalled as 3-of-3 requires all 3. Commit `23fc22b` adds
`wait_epoch_active` (wait until height ≥ boundary + `epoch_start_delay + 2`)
before each stop/restart test. The failed run is **not** used as evidence;
run `50439433958` is the green rerun.

## Setup used by the run

| Item | Value |
|---|---|
| Chain id | `20260402` (`0x1352632`) |
| Epoch length | `64` blocks (`epoch_start_delay = 32`) via `deploy/config/devnet/chain-config.override.toml` |
| Registry | `ValidatorRegistry` at `0x8464135c8F25Da09e49BC8782676a84730C318bC` |
| Deployer / slash manager | `0x70997970C51812dc3A010C7d01b50e0d17dc79C8` (public Anvil key #1) |
| Registered operators | 4: Anvil keys #1..#4, `5000 MTC` stake each |
| Live nodes | 3: node-1/2/3 (p2p 8000/9000/10000, auth 8001/9001/10001) |
| Offline spare | operator #4, registered at `127.0.0.1:11000`, never started |
| RPC | one `monad-rpc` on `127.0.0.1:8545`, attached to node-1 |

Node identity mapping read from the artifact's `node-*/config/node.toml`:

| Node / operator | Node id (secp256k1 pubkey) | BLS cert pubkey | Registered at |
|---|---|---|---|
| node-1 / operator #1 | `03b7f48b8c9f688d3643ed0097201cc11118c94c1f380c680f4e24165eef5bf38a` | `820d7b5089c543f5f14bb2a3871183a3eee7cfd0617b3719888725938114a394094b996458d83bbd61462a23978787e4` | `127.0.0.1:8000` |
| node-2 / operator #2 | `03910c10fdf0e1bef2f7c056d302809aa989a0ec9ec9ba7089eba702149549792d` | `91e8cebb37d4551a78556a958ce2eea16c444d2e607ee4da8ee1af5a284d10f21778197633bc838ead37a2d6f983686a` | `127.0.0.1:9000` |
| node-3 / operator #3 | `02e036104e43face830f898b1c347902e3b30ba91bc1dbffefd500e002fd7c0c3e` | `99235bed13a557d04c77b4710f4eb1379611490f213eb778ebe9b876d8744610d3a0d47816055613b1eb7952f30e4783` | `127.0.0.1:10000` |
| spare / operator #4 | `03c718164d0420bc7a75dd55ae2c8c3a7a1752ff53c9611f5692c5c27f0ea0cea3` | `856cca32505881745e3be4d9edb62f54b57e156badfe6ae119bdda55d98115a320fc12f61fb6d3e10015cabee4a61479` | `127.0.0.1:11000` (never started) |

All keys are deterministic public devnet throwaway keys. No keystore is
committed or uploaded.

## On-chain transactions

Every transaction below was submitted through the devnet RPC and confirmed with
a successful receipt before the script continued.

| Action | Operator | Transaction | Block |
|---|---|---|---|
| Deploy `ValidatorRegistry(64, deployer)` | `0x7099…79C8` | `0x6d0c8a0edcf747818dd67645aa8a37734b0a94c109c31d23d62ae9ad0ea500ab` | 263 |
| `register(...)` node-1 | `0x7099…79C8` | `0xfad3ff21980c2fd7a5f7e1b1173e18b8502f693f2f6ef30a4fe783c9a47c25b8` | 269 |
| `register(...)` node-2 | `0x3C44…93BC` | `0x4c422a5991443263d0c56d8308357c5e2bd0f47a38172903930307e86f102589` | 275 |
| `register(...)` node-3 | `0x90F7…b906` | `0x2fda605938bbf6af85abe0b8e07911bab10fd2dba9085a19b4fbc46f5d53c3f3` | 281 |
| `register(...)` spare | `0x15d3…6A65` | `0xf1d599d2778e65044d7da63011970e3aec1fa1eebdbb838b1b02a83acdcfa32e` | 287 |
| `requestExit()` spare | `0x15d3…6A65` | `0xde909d7dc1041399c7c408479b099cf249bd830ef3e486f79e4b4641b67bc042` | after 319 |
| `slash(node-3, 1 wei, ...)` | `0x7099…79C8` | `0x376bd313e61ba3dfd29ffa33cca4091b4ff7be05e8d9dcd14178e53963f51ee9` | after 434 |

The script read `stakeOf(operator)` back after every registration and required
exactly `5000000000000000000000` wei (`5000 MTC`). It also required deployed
code at the registry address before attaching the nodes.

## Startup: all nodes use the registry

Each node logged the registry address on startup and has
`validator_registry_address = "0x8464135c8F25Da09e49BC8782676a84730C318bC"`
in `node-*/config/node.toml`:

```text
{"level":"INFO","fields":{"message":"sourcing BFT validator sets from on-chain ValidatorRegistry (C4)","registry":"0x8464135c8F25Da09e49BC8782676a84730C318bC"},"target":"monad_node"}
```

## Boundary evidence

### Grown boundary: block 319 (epoch 6), 4 members

All three nodes logged the same registry read, and the triedb `seq_num_to_read`
event contained the 4 member secp + BLS keys with `5000 MTC` stake each:

```text
  node-1: 1 registry-sourced 4-member boundary event(s) at blocks [319]
  node-2: 1 registry-sourced 4-member boundary event(s) at blocks [319]
  node-3: 1 registry-sourced 4-member boundary event(s) at blocks [319]
  common 4-member boundary blocks across all nodes: [319]
```

The four members are all four rows in the identity table above. With only 3
nodes online and the spare offline, the 3 online stakes hold `15000 MTC`,
above the 4-member `13334` threshold, so the chain kept committing.

### Shrunk boundary: block 383 (epoch 7), 3 members

After `requestExit()` on the spare (`exitsAtEpoch = 7`), every node installed
the 3-member set at block 383:

```text
  node-1: 1 registry-sourced 3-member boundary event(s) at blocks [383]
  node-2: 1 registry-sourced 3-member boundary event(s) at blocks [383]
  node-3: 1 registry-sourced 3-member boundary event(s) at blocks [383]
  common 3-member boundary blocks across all nodes: [383]
```

Raw triedb reads at block 383 contain node-1, node-2, and node-3; the spare
`03c71816…0ea0cea3` is absent. The verifier then waited until block 418
(≥ boundary 383 + `epoch_start_delay` 32) so this 3-member set was actually
the active consensus epoch:

```text
[multi-registry] chain reached block 418 (>= boundary 383 + epoch_start_delay 32): 3-member set is active in consensus
```

### Exact emission and live-member stop/restart recovery

At block 431 the balances matched the emission equation exactly:

```text
  Agent-1      256.014000 MTC  expected     256.014000  OK  (0.594 × 431)
  Agent-2      256.014000 MTC  expected     256.014000  OK
  Agent-3      256.014000 MTC  expected     256.014000  OK
  Agent-4      256.014000 MTC  expected     256.014000  OK
  Agent-5      256.014000 MTC  expected     256.014000  OK
  Fund          12.930000 MTC  expected      12.930000  OK  (0.03 × 431)
  Total       1293.000000 MTC  expected    1293.000000  OK  (3 × 431)
```

The script then stopped node-3 (an active voting member of the 3-member set).
Production stalled at block 434:

```text
[multi-registry] stopping live node-3; equal-stake 3-member quorum requires all 3 votes
[multi-registry] chain stalled at block 434 with node-3 stopped (expected: 3-of-3 needs every live member)
[multi-registry] restarting node-3 against its existing chain data
[multi-registry] node-3 recovered production after restart: 434 -> 438 (chain data kept)
```

This is the expected stall for a 3-of-3 equal-stake set (`15000` total,
`> 2/3` needs `> 10000`, so 2 votes = exactly `10000` is not enough), followed
by recovery against the same chain data. It is a control/restart check, not
fault tolerance of an active voter inside a wider quorum.

### Slash and filtered boundary: block 447 (epoch 8), 2 members

`slash()` was called on node-3's operator `0x90F79bf6…b906` with 1 wei from
the registry `slashManager` `0x70997970…79C8`. The verifier read back:

```text
[multi-registry] slash tx 0x376bd313e61ba3dfd29ffa33cca4091b4ff7be05e8d9dcd14178e53963f51ee9: stake=4999999999999999999999 (< MIN_STAKE), exitsAtEpoch=8, totalSlashed=1; waiting for boundary > 443
```

At the next boundary block 447 every node installed a 2-member set:

```text
  node-1: 1 registry-sourced 2-member boundary event(s) at blocks [447]
  node-2: 1 registry-sourced 2-member boundary event(s) at blocks [447]
  node-3: 1 registry-sourced 2-member boundary event(s) at blocks [447]
  common 2-member boundary blocks across all nodes: [447]
```

Raw triedb reads at block 447 contain only node-2 `03910c10…9549792d` and node-1
`03b7f48b…ef5bf38a`; the slashed node-3 `02e03610…fd7c0c3e` and the spare
`03c71816…0ea0cea3` are both absent. Node-1 and node-2 logs show the same
2-member set again at boundaries 511 (epoch 9) and 575 (epoch 10).

The script again waited for the new epoch to become active (block 483 ≥
boundary 447 + 32) before measuring emission at block 496:

```text
  Agent-1      294.624000 MTC  expected     294.624000  OK  (0.594 × 496)
  ...
  Fund          14.880000 MTC  expected      14.880000  OK  (0.03 × 496)
  Total       1488.000000 MTC  expected    1488.000000  OK  (3 × 496)
PASS: every block paid 0.594 MTC to five founder wallets and 0.03 MTC to the protocol fund
block growth: 484 -> 496 over 5s; all 3 node process pairs + RPC alive
```

### Excluded member offline and restart

Node-3, now excluded by `slash()`/`exitsAtEpoch`, was stopped. The remaining
active 2-member set (node-1 + node-2, stake `10000 MTC`, threshold `> 6666.67`)
kept producing:

```text
[multi-registry] stopping slashed/excluded node-3; remaining 2 active members must keep producing
[multi-registry] chain kept producing with slashed node-3 offline: 558 -> 574
[multi-registry] restarting excluded node-3 and confirming all process pairs return
[multi-registry] excluded node-3 restarted (processes alive; still outside the active set)
```

The final emission and liveness check at block 617 still matched exactly:
`Total 1851.000 MTC = 3 × 617`, per Agent `366.498 MTC = 0.594 × 617`,
Fund `18.510 MTC = 0.03 × 617`; all 3 node process pairs + RPC were alive,
and the workflow's post-run status step passed.

**Cross-epoch restart limitation (observed):** node-3's restarted process was
confirmed alive, but its `monad-node.log` last committed block stayed at 477
while node-1/node-2 reached 627; it did not catch up across the epoch
boundaries on its own. The follow-up 4-validator run
[`50738228491`](https://github.com/Goinbit/Meritium/actions/runs/50738228491)
shows the same for restarted node-4 (last committed 436 while peers reached
740). So the excluded-node "restart" checks in this run prove process
liveness and chain-data retention only, not re-sync/catch-up of a lagging
node. See
[`docs/evidence/2026-12-21-m06-four-validator-active-voter.md`](2026-12-21-m06-four-validator-active-voter.md).

## What this proves

- A deployed `ValidatorRegistry` was decoded by the BFT validator-set source on
  all 3 live nodes, with `validator_registry_address` in every `node.toml`.
- Across three observed boundaries the same on-chain registry caused real
  membership changes on every node:
  - block 319 (epoch 6): **4 members** (3 live + offline spare), chain kept
    producing with 3 online;
  - block 383 (epoch 7): **3 members** after the spare's `requestExit()` /
    `exitsAtEpoch = 7`;
  - block 447 (epoch 8): **2 members** after `slash()` on a previously voting
    member (`stake` 4999.999999999999999999 MTC, `exitsAtEpoch = 8`,
    `totalSlashed = 1`), with the slashed key and the spare key absent from
    the raw decoder output.
- The new epoch's set only becomes active after `epoch_start_delay = 32`
  rounds; waiting for that activation allowed:
  - stopping an active member of the 3-member set (chain stalled at 434 as
    expected for 3-of-3) and restarting it against the same chain data
    recovered production (434 → 438);
  - stopping the excluded node after the 2-member set was active left the
    chain producing (558 → 574), and restarting it returned all process pairs.
- Emission conservation stayed exact at blocks 431, 496, and 617:
  `1293 = 3×431`, `1488 = 3×496`, `1851 = 3×617`, with per-wallet amounts
  matching the 5 × 0.594 + 0.03 split.

## What this does not prove

- **No automatic catch-up of a restarted lagging node across epoch
  boundaries**: the restarted excluded node-3 (and in the 2026-12-21 4-node
  run, restarted node-4) stayed at its old block while peers advanced; only
  process liveness and chain-data retention were checked on restart.
- **No active-voter fault tolerance in a >2/3 quorum in this run (3-node
  run)**: the 3-member set stalled when one member was stopped (all 3 were
  required). Follow-up 4-validator run
  [`50738228491`](https://github.com/Goinbit/Meritium/actions/runs/50738228491)
  covers a crash-stopped active voter with 3/4 remaining; network partition
  and loss of more than one active member remain unproven.
- **No network partition / equivocation / Byzantine behavior**: all nodes ran
  on one loopback host, and the only stop/restart test was a clean process
  stop. `slash()` was a direct `slashManager` call dropping stake by 1 wei,
  not evidence of equivocation detection or governance multi-sig process.
- **No multi-machine network (H-05)** and **no physical key isolation
  (H-02)**: all four identities and all processes ran on one machine.
- **No public testnet/mainnet 50,000-block epoch**: this is a 64-block
  accelerated devnet on chain id `20260402`, not chain id 888 and not a
  15+ independent-validator network with production governance.
- **No snapshot/restore drill (B-06)** and **no third-party audit**; all
  keys are public deterministic devnet keys.

Accordingly M-06 remains **PARTIAL**, not RESOLVED.

## Reproduce

Download the artifact (logs and configs only; no keystores):

```bash
gh run download 50439433958 -R Goinbit/Meritium -n devnet-multi-smoke-logs -D /tmp/m06-registry-slash
```

Inspect the recorded evidence:

```bash
rg -n '^\[multi-registry\]|^PASS|^block |^  Agent|^  Fund|^  Total|^  node-|^  common|^MAX_BLOCK' \
  /tmp/m06-registry-slash/logs/registry-membership.log
rg -n 'sourcing BFT validator sets|validator set sourced from on-chain ValidatorRegistry|read next validator set from triedb' \
  /tmp/m06-registry-slash/node-1/logs/monad-node.log
rg -n 'validator_registry_address' /tmp/m06-registry-slash/node-*/config/node.toml
```

Artifact checksums from the downloaded copy:

```text
aff71cc179f1c1d20e3a3c53725ab1e5632400d814ef525b2adcabb6c8a3945e  logs/registry-membership.log
dc89a7a5167c2be938c9868c65d788c146573c331c92b57e56a821ec393a0343  node-1/logs/monad-node.log
466b5c65e591bbfc8e5a5bbd972190f4fbb90b326a24aa77614530e0f76746c8  node-2/logs/monad-node.log
931be866a968ac1957bca32f0d1bc2bef3c92542a6119a15c01d79bea1c20439  node-3/logs/monad-node.log
```

On an x86-64 Linux host with AVX2, huge pages and the built binaries (as in
`.github/workflows/devnet-smoke.yml`):

```bash
DEVNET_DIR=/tmp/meritium-devnet-multi ./deploy/scripts/devnet-multi.sh up
DEVNET_DIR=/tmp/meritium-devnet-multi ./deploy/scripts/devnet-multi-registry.sh run
```

`run` is `deploy` + `attach` + `verify`. `DEVNET_DIR` must be outside the repo;
the script refuses keystores inside the checkout and uses only deterministic
public test keys.
