# M-06: 4-validator devnet — registry membership change, active-voter crash-stop tolerance (3/4 > 2/3), `slash()` filtering

- **Date**: 2026-12-21
- **Workflow run**: [`50738228491`](https://github.com/Goinbit/Meritium/actions/runs/50738228491)
  (Devnet Smoke, `success`, 2026-12-21T05:50:08Z → 06:20:11Z, 30m03s)
- **Tested commit**: `77d0f125894373f68d5794c52791327748100bac`
  (`devnet: deploy registry only in early-epoch window (M-06)`)
- **Submodules**: `monad-fork/monad` `ba43936b812527378d3a73765f41eaea1aef9d7b`,
  `monad-fork/monad-bft` `139801fa4b762f3834c2a2b3fc1053049e55be55`
- **Artifact**: `devnet-multi-smoke-logs` on that run (configs + logs only, no keystores)
- **Status**: M-06 stays **🟡 PARTIAL** — this run adds one crash-stopped active
  voter tolerated by a 4-member equal-stake set (3/4 still exceeds 2/3) on a
  single-host loopback devnet. It does **not** prove network-partition
  tolerance, Byzantine equivocation, loss of more than one active member,
  multi-machine topology, physical key custody, automatic cross-epoch catch-up
  of a restarted lagging node, a 50,000-block public-network epoch, or an audit.

## What this adds over run 50439433958

Run [`50439433958`](https://github.com/Goinbit/Meritium/actions/runs/50439433958)
(3 validators) could only show a stall when an active member was stopped
(3-of-3 needs all 3 votes). This run boots **4 independent validators**
(`NODE_COUNT=4`, operators/Anvil keys #1..#4, plus an offline spare operator #5
at p2p port 12000), all with `5000 MTC` stake. The BFT threshold for 4 equal
stakes is `> 2/3`, so any 3 of the 4 members (`15000 > 13334`) can keep
producing. The registry script was extended in `467be1b` and `d0ab19e` to:

1. Assert that node-4 actually authored votes as an active member of the
   4-member set before stopping it (`assert_active_voter node-4`).
2. Stop active node-4, verify the chain keeps advancing with the remaining
   3 active members (`3/4 > 2/3`), restart node-4 against existing chain data,
   and then `slash()` node-4 via the registry `slashManager`.
3. Require the registry-sourced 3-member boundary after the slash only in the
   logs of the remaining active members node-1..3; the excluded node-4's own
   log is reported but not authoritative for a set that excludes it.
4. Deploy the registry only in an early-epoch window so deployment and all
   `N+1` registrations finish before the next boundary (`77d0f12`).

## Failed attempts (not used as evidence)

- Run [`50728425237`](https://github.com/Goinbit/Meritium/actions/runs/50728425237)
  (`467be1b`) reached the end of the scenario (grown 5-member boundary at 319,
  shrunk 4-member boundary at 383, active node-4 stop allowed production,
  slash at 575 leaving node-1..3) but timed out because the script still
  required every node, including slashed node-4, to log the 3-member boundary.
  Node-4 had stopped committing after its restart (see cross-epoch limitation
  below). Fixed in `d0ab19e`.
- Run [`50733604314`](https://github.com/Goinbit/Meritium/actions/runs/50733604314)
  (`d0ab19e`) failed waiting for the 5-member grown boundary: registry deploy
  landed at block 248 and only operator 1 registered before boundary 255
  (epoch length 64). The boundary therefore recorded a partial registry; after
  `attach` the oracle replayed that boundary as a 1-member set and consensus
  wedged at round 373. Fixed in `77d0f12` by waiting until the current block's
  epoch remainder leaves room for the deploy + `N+1` register transactions.

## Setup used by the run

| Item | Value |
|---|---|
| Chain id | `20260402` (`0x1352632`) |
| Epoch length | `64` blocks (`epoch_start_delay = 32`) via `deploy/config/devnet/chain-config.override.toml` |
| Registry | `ValidatorRegistry` at `0x8464135c8F25Da09e49BC8782676a84730C318bC` |
| Deployer / slash manager | `0x70997970C51812dc3A010C7d01b50e0d17dc79C8` (public Anvil key #1) |
| Registered operators | 5: Anvil keys #1..#5, `5000 MTC` stake each |
| Live nodes | 4: node-1..4 (p2p 8000/9000/10000/11000, auth 8001/9001/10001/11001) |
| Offline spare | operator #5 `0x9965507D1a55bcC2695C58ba16FB37d819B0A4dc`, registered at `127.0.0.1:12000`, never started |
| RPC | one `monad-rpc` on `127.0.0.1:8545`, attached to node-1 |

Node identity mapping (from `node-*/logs/monad-node.log` and the registry
boundary read events):

| Node / operator | Node id (secp256k1 pubkey) | BLS cert pubkey | Registered at |
|---|---|---|---|
| node-1 / operator #1 | `03b7f48b8c9f688d3643ed0097201cc11118c94c1f380c680f4e24165eef5bf38a` | `820d7b5089c543f5f14bb2a3871183a3eee7cfd0617b3719888725938114a394094b996458d83bbd61462a23978787e4` | `127.0.0.1:8000` |
| node-2 / operator #2 | `03910c10fdf0e1bef2f7c056d302809aa989a0ec9ec9ba7089eba702149549792d` | `91e8cebb37d4551a78556a958ce2eea16c444d2e607ee4da8ee1af5a284d10f21778197633bc838ead37a2d6f983686a` | `127.0.0.1:9000` |
| node-3 / operator #3 | `02e036104e43face830f898b1c347902e3b30ba91bc1dbffefd500e002fd7c0c3e` | `99235bed13a557d04c77b4710f4eb1379611490f213eb778ebe9b876d8744610d3a0d47816055613b1eb7952f30e4783` | `127.0.0.1:10000` |
| node-4 / operator #4 | `03c718164d0420bc7a75dd55ae2c8c3a7a1752ff53c9611f5692c5c27f0ea0cea3` | `856cca32505881745e3be4d9edb62f54b57e156badfe6ae119bdda55d98115a320fc12f61fb6d3e10015cabee4a61479` | `127.0.0.1:11000` |
| spare / operator #5 | `03b8b0b373ccfafbfaf386048a2e6b3e41d12a5681eb708304c3a4c2784695e94f` | `a05ce22242830a9647d1de8d0b7aa3d3225cf482d004a185e75b4f04553e854e1f1bbc00e147971c9a33c6617fed9be2` | `127.0.0.1:12000` (never started) |

All keys are deterministic public devnet throwaway keys. No keystore is
committed or uploaded.

## On-chain transactions

Every transaction below was submitted through the devnet RPC and confirmed with
a successful receipt before the script continued.

| Action | Operator | Transaction | Block |
|---|---|---|---|
| Deploy `ValidatorRegistry(64, deployer)` | `0x7099…79C8` | `0x6d0c8a0edcf747818dd67645aa8a37734b0a94c109c31d23d62ae9ad0ea500ab` | 261 |
| `register(...)` node-1 | `0x7099…79C8` | `0xfad3ff21980c2fd7a5f7e1b1173e18b8502f693f2f6ef30a4fe783c9a47c25b8` | 267 |
| `register(...)` node-2 | `0x3C44…93BC` | `0x4c422a5991443263d0c56d8308357c5e2bd0f47a38172903930307e86f102589` | 273 |
| `register(...)` node-3 | `0x90F7…b906` | `0x2fda605938bbf6af85abe0b8e07911bab10fd2dba9085a19b4fbc46f5d53c3f3` | 278 |
| `register(...)` node-4 | `0x15d3…6A65` | `0xf1d599d2778e65044d7da63011970e3aec1fa1eebdbb838b1b02a83acdcfa32e` | 284 |
| `register(...)` spare | `0x9965…A4dc` | `0x3623a6c02c3680e84a78034bd2f174d9274f2de8f40b5619d60680bd9b760814` | 290 |
| `requestExit()` spare | `0x9965…A4dc` | `0x7a5060dc4dc8b4fb1160c0cb5fc2de247daa826e7cc86897a214bb3f4533def1` | after 383, `exitsAtEpoch=7` |
| `slash(node-4, 1 wei, ...)` | `0x7099…79C8` | `0xe049ca9d16e5c336868cf0aeceb7e09771244201ca0592c0f97e17aab9a31f6b` | after 527, `stake=4999999999999999999999`, `exitsAtEpoch=10`, `totalSlashed=1` |

The deploy was delayed on purpose: the script saw block 239 was at epoch
remainder 47 (need ≤ 20 to fit deploy + 5 registrations before the next
boundary), waited for block 258 (remainder 2), then deployed at 261 and
finished all 5 registrations by block 290 — all before boundary 319.

```text
[multi-registry] block 239 is at epoch remainder 47 (need <= 20 to fit deploy + 5 registrations before the next boundary); waiting for the next early-epoch window
[multi-registry] at block 258 (epoch remainder 2 <= 20): deploying now
```

## Startup: all 4 nodes use the registry

Every `node-*/config/node.toml` contains
`validator_registry_address = "0x8464135c8F25Da09e49BC8782676a84730C318bC"`
and each node's `monad-node.log` logs the registry source on startup:

```text
{"level":"INFO","fields":{"message":"sourcing BFT validator sets from on-chain ValidatorRegistry (C4)","registry":"0x8464135c8F25Da09e49BC8782676a84730C318bC"},"target":"monad_node"}
```

The pre-restart 4-validator devnet also passed `verify-epoch`: at block 193
all 4 nodes had read full 4-member sets at boundaries 63/127/191, all 4
validators proposed and voted, and emission was `579 MTC = 3 × 193` (per Agent
`114.642`, Fund `5.79`). `verify` at block 55 matched `165 MTC = 3 × 55`.

## Boundary evidence

Raw `read next validator set from triedb` events on node-1..3 (node-4 only
reached the first two before its stop) list these member sets, all with stake
`5000000000000000000000` wei:

| Boundary block (epoch) | Member secp prefixes | Count | Event |
|---|---|---|---|
| 319 (6) | `02e03610`, `03910c10`, `03b7f48b`, `03b8b0b3`, `03c71816` | 5 | grown: 4 live + offline spare |
| 383 (7) | `02e03610`, `03910c10`, `03b7f48b`, `03c71816` | 4 | shrunk after spare `requestExit()` / `exitsAtEpoch=7` |
| 447 (8) | same 4 | 4 | no change |
| 511 (9) | same 4 | 4 | no change |
| 575 (10) | `02e03610`, `03910c10`, `03b7f48b` | 3 | after `slash(node-4)` / `exitsAtEpoch=10`; node-4 and spare absent |
| 639 (11) | same 3 | 3 | repeated |
| 703 (12) | same 3 | 3 | repeated |

Verifier output:

```text
[multi-registry] waiting for every node to install a 5-member registry set at a boundary
  node-1: 1 registry-sourced 5-member boundary event(s) at blocks [319]
  node-2: 1 registry-sourced 5-member boundary event(s) at blocks [319]
  node-3: 1 registry-sourced 5-member boundary event(s) at blocks [319]
  node-4: 1 registry-sourced 5-member boundary event(s) at blocks [319]
  common 5-member boundary blocks across active nodes [1, 2, 3, 4]: [319]
...
  node-1: 1 registry-sourced 4-member boundary event(s) at blocks [383]
  node-2: 1 registry-sourced 4-member boundary event(s) at blocks [383]
  node-3: 1 registry-sourced 4-member boundary event(s) at blocks [383]
  node-4: 1 registry-sourced 4-member boundary event(s) at blocks [383]
  common 4-member boundary blocks across active nodes [1, 2, 3, 4]: [383]
...
  node-1: 1 registry-sourced 3-member boundary event(s) at blocks [575]
  node-2: 1 registry-sourced 3-member boundary event(s) at blocks [575]
  node-3: 1 registry-sourced 3-member boundary event(s) at blocks [575]
  node-4: slashed/excluded from the active set; 0 registry-sourced 3-member boundary event(s) in its own log at blocks [] (not required: only active members 1..3 must lock the new set)
  common 3-member boundary blocks across active nodes [1, 2, 3]: [575]
```

With 4 equal-stake members online after boundary 383, the set became active
only after `epoch_start_delay = 32` rounds:

```text
[multi-registry] chain reached block 421 (>= boundary 383 + epoch_start_delay 32): 4-member set is active in consensus
```

At block 435 emission was exact: Agent-1..5 each `258.390000 MTC = 0.594 × 435`,
Fund `13.050000 MTC = 0.03 × 435`, Total `1305.000000 MTC = 3 × 435`.

### Active-voter crash-stop in a 4-member set (3/4 > 2/3)

After confirming node-4 was an active voter of the active 4-member set, the
script stopped node-4 (SIGKILL after the graceful stop timed out on
`monad-exec`, as with other stops in this harness). The remaining 3 equal-stake
members hold `15000 MTC > 13333` (2/3 of `20000`), so production continued:

```text
  node-4 active-voter check: own_log=55 vote(s); peer logs observing author=147/3
[multi-registry] stopping active member node-4 of the 4-member set; remaining 3 equal-stake members still exceed the 2/3 threshold
[multi-registry] chain kept producing with active member node-4 stopped: 486 -> 501 (remaining 3/4 > 2/3 threshold)
[multi-registry] restarting node-4 against its existing chain data
[multi-registry] active member node-4 restarted after the stop fault; chain data kept and chain now at block 514 (was 486 -> 501 while stopped)
```

At block 527 emission was still exact: Agent-1..5 each `313.038000 MTC =
0.594 × 527`, Fund `15.810000 MTC = 0.03 × 527`, Total `1581.000000 MTC =
3 × 527`, all 4 node process pairs + RPC alive (process liveness check only;
see the cross-epoch catch-up limitation below).

### Slash filtering to a 3-member set and excluded-node offline

`slash(node-4 operator 0x15d34AAf54267DB7D7c367839AAf71A00a2C6A65, 1 wei,
reason)` from `slashManager` returned `stake=4999999999999999999999`
(`< MIN_STAKE`), `exitsAtEpoch=10`, `totalSlashed=1`. At boundary block 575
only node-1..3 installed the 3-member set (node-4's `03c71816` and spare's
`03b8b0b3` absent from node-1..3 triedb read events). The verifier waited
until block 612 (≥ 575 + 32) for the 3-member set to be active in consensus,
then checked block 625: each Agent `371.250000 MTC = 0.594 × 625`, Fund
`18.750000 MTC = 0.03 × 625`, Total `1875.000000 MTC = 3 × 625`.

The script then stopped the excluded node-4 while the 3-member set was active:

```text
[multi-registry] stopping slashed/excluded node-4; remaining 3 active members must keep producing
[multi-registry] chain kept producing with slashed node-4 offline: 688 -> 703
[multi-registry] restarting excluded node-4 and confirming all process pairs return
[multi-registry] excluded node-4 restarted (processes alive; still outside the active set)
```

Final emission check at block 740: each Agent `439.560000 MTC = 0.594 × 740`,
Fund `22.200000 MTC = 0.03 × 740`, Total `2220.000000 MTC = 3 × 740`; block
growth 727 → 740 in 5s; all 4 node process pairs + RPC alive.

## Cross-epoch restart catch-up limitation (root cause observed, not fixed here)

Node-4's `monad-node.log` ends at block 436 (`committed block`, 2026-12-21T06:19:18Z)
even after both restarts (after the active-stop test and after being excluded).
When restarted at block ~514 its sync log resumed at `root_info epoch 7,
seq_num 436`; peers were already past boundary 511 (epoch 9). Node-4 kept
issuing local timeouts for epoch 7 rounds and never committed beyond 436.
The same behavior was observed in the 3-validator run `50439433958` when
excluded node-3 restarted at block ~577 and stayed at block 477 while
node-1/node-2 reached 627.

The log/config inspection identifies the mechanism:

1. Node-4 was stopped at 06:17:05Z with its last persisted/committed block at
   436 (epoch 7) and restarted at 06:17:44Z, after live peers had crossed
   boundaries 447 (epoch 8) and 511 (epoch 9):
   `node-4/config/validators.toml` on disk contains only
   `[[validator_sets]] epoch = 7`. Its restart logs show
   `prepared triedb validator-set fallback from validators.toml
   {fallback_len: 4}` and `root_info ... epoch: 7, seq_num: 436`, with no
   registry-sourced set read after restart (the registry reads in its log stop
   at block 383 / epoch 7). Healthy nodes logged `validator set sourced from
   on-chain ValidatorRegistry {block_num: 447, epoch: 8}` at 06:17:10Z and
   `{block_num: 511, epoch: 9}` at 06:17:45Z.
2. On restart node-4's `epoch_validators` map therefore has epoch 7 only.
   It broadcasts epoch-7 `Timeout` messages (`epoch: 7, round: 470`, repeated;
   the round does not advance) which the live epoch-8/9 validators ignore. In
   the other direction, live Raptorcast broadcasts are tagged with the live
   epoch (`GroupId::Primary(epoch)`) and require the per-epoch validator set in
   `epoch_validators` to decode
   (`monad-raptorcast/src/udp.rs`, `handle_broadcast` / `BroadcastGroup::from_group_id`);
   epoch-8/9 chunks cannot be decoded by a node that only knows epoch 7. With
   no decoded proposal/QC messages, no peer blocksync request is triggered;
   node-4's blocksync only processed its own ledger up to root 436
   (`consensus blocksyncing blocks up to root {num_blocks: 1}` and local replay
   of blocks 431–436 on restart).
3. Normal live nodes acquire epoch N+1's set only by committing boundary block
   `(N+1-2)*epoch_length + epoch_length - 1` (here 447 for epoch 8, 511 for
   epoch 9). A lagging node that misses a boundary cannot learn that epoch's
   set from the network, so it cannot decode that epoch's consensus traffic
   to reach the boundary — a catch-22.

This is a pre-existing MonadBFT cross-epoch restart/blocksync limitation,
separate from registry filtering; it is not a registry-oracle defect (the
registry sets were installed and used correctly by the live nodes). Fixing it
needs a protocol-level recovery path (for example peer epoch/status discovery
or an explicit snapshot/blocksync bootstrap that does not require knowing the
live epoch's validator set first), not a registry change. The "restarted"
checks in this harness prove process liveness and chain-data retention,
**not** that the lagging restarted node catches up to the active tip. It is
listed as an explicit remaining M-06 gap. Note also that the active-stop
duration included the harness's 20s wait for a hung `monad-exec` before
`SIGKILL`, so the stopped interval crossed both boundary 447 and boundary 511.

## What this proves

- On a 4-validator loopback devnet every node sourced sets from the deployed
  `ValidatorRegistry`; boundaries 319/383/447/511/575/639/703 installed
  5→4→4→4→3→3→3 members decoded from on-chain storage.
- The offline spare's `requestExit()` removed it at boundary 383; `slash(node-4,
  1 wei)` removed a previously voting active member at boundary 575.
- With 4 equal-stake active members, stopping one active voter (node-4) did
  **not** stall production: the remaining 3 members advanced the chain
  486 → 501 (`3 × 5000 = 15000 > 2/3 × 20000`).
- After the 3-member set became active, stopping the excluded node-4 left the
  3 active members producing 688 → 703.
- Emission conservation stayed exact at blocks 55, 193, 435, 527, 625, 740
  (`Total = 3 × height`, per-Agent `0.594 × height`, Fund `0.03 × height`).

## What this does not prove

- **No network partition / message-split tolerance**: the stopped node was a
  crash stop (process kill), not an isolated-but-running node; no test checks
  behavior under partial connectivity or delayed messages.
- **No loss of more than one active member**: with 4 members, 2 remaining hold
  `10000/20000 = 50%`, below the >2/3 threshold, so that case is expected to
  stall and is not tested.
- **No Byzantine equivocation detection or governance slash**: `slash()` was a
  direct `slashManager` call dropping stake by 1 wei, not evidence of
  equivocation slashing or multi-sig governance.
- **No automatic cross-epoch catch-up**: restarted node-4 did not commit past
  block 436 while peers reached 740; only process liveness and chain-data
  retention were checked on restart.
- **No multi-machine topology (H-05) or physical key isolation (H-02)**: all 5
  operators and all 4 nodes ran on one GitHub Actions runner loopback.
- **No public testnet/mainnet 50,000-block epoch**, no production validator
  count/stake/governance/deployment, no snapshot/restore drill (B-06), no
  third-party audit; all keys are public deterministic devnet keys.

Accordingly M-06 remains **PARTIAL**, not RESOLVED.

## Reproduce

```bash
# On an x86-64 Linux host with AVX2 (or via the workflow below):
gh workflow run devnet-smoke.yml --repo Goinbit/Meritium --ref main -f node_count=4
# Download the artifact of the green run:
gh run download 50738228491 -R Goinbit/Meritium -n devnet-multi-smoke-logs -D /tmp/m06-four-validator
```

Inspect the recorded evidence:

```bash
rg -n '^\[multi-registry\]|^PASS|^block |^  Agent|^  Fund|^  Total|^  node-|^  common|^MAX_BLOCK' \
  /tmp/m06-four-validator/logs/registry-membership.log
rg -n 'validator set sourced from on-chain ValidatorRegistry' \
  /tmp/m06-four-validator/node-1/logs/monad-node.log
rg -n 'read next validator set from triedb' \
  /tmp/m06-four-validator/node-1/logs/monad-node.log
rg -n 'validator_registry_address' /tmp/m06-four-validator/node-*/config/node.toml
```

Artifact checksums from the downloaded copy:

```text
6b7f4c8c8beb34fca1f10604301545320f482d31d4234a9772d19626b0f216e7  logs/registry-membership.log
127c4ccdf92f7448fc1ffeacfd5d1e319919d8a63c3dcc5ec2fd220dfec6a0e9  node-1/logs/monad-node.log
83c53fd51691b7cc353f456d2e65cec5aa4df59b08bdeafbf65054c84b222e0b  node-2/logs/monad-node.log
f8c4873d088ab3e23b41e5e4295814b5d50e97dc0cb21fef016706854718313e  node-3/logs/monad-node.log
efeb2b6220f31a482ba266c6ec0b4a95b56bdd406d66382278ee7db18d9c3ce3  node-4/logs/monad-node.log
```

On an x86-64 Linux host with AVX2, huge pages and the built binaries (as in
`.github/workflows/devnet-smoke.yml`):

```bash
DEVNET_DIR=/tmp/meritium-devnet-multi NODE_COUNT=4 ./deploy/scripts/devnet-multi.sh up
DEVNET_DIR=/tmp/meritium-devnet-multi NODE_COUNT=4 ./deploy/scripts/devnet-multi-registry.sh run
```

`run` is `deploy` + `attach` + `verify`. `DEVNET_DIR` must be outside the repo;
the script refuses keystores inside the checkout and uses only deterministic
public test keys.
