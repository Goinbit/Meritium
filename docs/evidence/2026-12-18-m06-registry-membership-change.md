# M-06: registry-sourced validator-set membership change (3 → 4 → 3)

- **Date**: 2026-12-18
- **Workflow run**: [`50326851428`](https://github.com/Goinbit/Meritium/actions/runs/50326851428)
  (Devnet Smoke, `success`, 2026-12-18T15:28:36Z → 15:55:02Z, 26m22s)
- **Parent commit**: `b59963845dd88f3563e88b8b98804d3b07736a77`
  (`devnet: create shared config dir before writing registry address`)
- **Submodules**: `monad-fork/monad` `ba43936b812527378d3a73765f41eaea1aef9d7b`,
  `monad-fork/monad-bft` `139801fa4b762f3834c2a2b3fc1053049e55be55`
- **Artifact**: `devnet-multi-smoke-logs` on that run (configs + logs only, no keystores)
- **Status**: M-06 stays **🟡 PARTIAL** — this run proves a real membership change,
  not fault tolerance, slash filtering, a public network, or a 50,000-block epoch.

## What changed since the 3-validator run

Run [`50310480047`](https://github.com/Goinbit/Meritium/actions/runs/50310480047)
proved 3-of-3 BFT quorum, leader rotation and three epoch boundaries, but every
boundary installed the same boot-time 3-member set (`validator_registry_address`
was absent). This run adds `deploy/scripts/devnet-multi-registry.sh`:

1. Deploy `ValidatorRegistry(EPOCH_LENGTH = 64, slashManager = deployer)` on the
   running devnet.
2. Register the 3 live node identities plus one **offline spare** identity, each
   with `5000 MTC` stake. Operator accounts are public Anvil keys #1..#4.
3. Publish `$DEVNET_DIR/config/validator-registry-address` only after all four
   registrations succeed, then restart the 3 nodes with
   `[meritium].validator_registry_address` set while keeping chain data.
4. Wait for a boundary where every node installs the 4-member registry set.
   The spare is registered but never started.
5. Call `requestExit()` for the spare, wait for `exitsAtEpoch`, then wait for a
   later boundary where every node installs the 3-member set again.
6. Re-run the exact emission check and process-liveness check after the shrink.

The first attempt, run [`50321706273`](https://github.com/Goinbit/Meritium/actions/runs/50321706273),
deployed the registry and registered all four operators, then failed before the
restart because the multi-validator layout had no shared `$DEVNET_DIR/config`
directory. Commit `b599638` adds `mkdir -p "$DEVNET_DIR/config"` and a gate check;
run `50326851428` is the green rerun. The failed run is **not** used as evidence
for membership change.

## Setup used by the run

| Item | Value |
|---|---|
| Chain id | `20260402` (`0x1352632`) |
| Epoch length | `64` blocks (`epoch_start_delay = 32`) via `deploy/config/devnet/chain-config.override.toml` |
| Registry | `ValidatorRegistry` at `0x8464135c8F25Da09e49BC8782676a84730C318bC` |
| Deployer / slash manager | `0x70997970C51812dc3A010C7d01b50e0d17dc79C8` (public Anvil key #1) |
| Registered operators | 4: Anvil keys #1..#4, `5000 MTC` stake each |
| Live nodes | 3: node-1/2/3, p2p 8000/9000/10000, auth 8001/9001/10001 |
| Offline spare | operator #4, registered at `127.0.0.1:11000`, never started |
| RPC | one `monad-rpc` on `127.0.0.1:8545`, attached to node-1 |

All keys are deterministic public devnet throwaway keys. No keystore is
committed or uploaded.

## On-chain transactions

Every transaction below was submitted through the devnet RPC and confirmed with
a successful receipt before the script continued.

| Action | Operator | Transaction |
|---|---|---|
| Deploy `ValidatorRegistry(64, deployer)` | `0x7099…79C8` | `0x6d0c8a0edcf747818dd67645aa8a37734b0a94c109c31d23d62ae9ad0ea500ab` |
| `register(...)` live node-1 | `0x7099…79C8` | `0xfad3ff21980c2fd7a5f7e1b1173e18b8502f693f2f6ef30a4fe783c9a47c25b8` |
| `register(...)` live node-2 | `0x3C44…93BC` | `0x4c422a5991443263d0c56d8308357c5e2bd0f47a38172903930307e86f102589` |
| `register(...)` live node-3 | `0x90F7…b906` | `0x2fda605938bbf6af85abe0b8e07911bab10fd2dba9085a19b4fbc46f5d53c3f3` |
| `register(...)` offline spare | `0x15d3…6A65` | `0xf1d599d2778e65044d7da63011970e3aec1fa1eebdbb838b1b02a83acdcfa32e` |
| `requestExit()` spare | `0x15d3…6A65` | `0xde909d7dc1041399c7c408479b099cf249bd830ef3e486f79e4b4641b67bc042` |

The script read `stakeOf(operator)` back after every registration and required
exactly `5000000000000000000000` wei (`5000 MTC`). It also required deployed
code at the registry address before attaching the nodes.

## Boundary evidence

### Startup: all nodes use the registry

Each node logged the registry address on startup:

```text
{"level":"INFO","fields":{"message":"sourcing BFT validator sets from on-chain ValidatorRegistry (C4)","registry":"0x8464135c8F25Da09e49BC8782676a84730C318bC"},"target":"monad_node"}
```

The same `validator_registry_address` is present in all three
`node-*/config/node.toml` files in the artifact.

### Grown boundary: block 255, 4 members

All three nodes logged the same three-line sequence at block 255:

```text
validator set sourced from on-chain ValidatorRegistry  block_num=255 epoch=5 valset_len=4
valset sourced from C4 oracle (option B)                block_num="255" requested_epoch="5" valset_len=4
read next validator set from triedb                      seq_num_to_read="255"
```

The verifier required the registry log to be immediately paired with a triedb
read at the same block and required the raw `validator_set_data` to contain all
four secp keys and all four BLS keys. Result:

```text
  node-1: 1 registry-sourced 4-member boundary event(s) at blocks [255]
  node-2: 1 registry-sourced 4-member boundary event(s) at blocks [255]
  node-3: 1 registry-sourced 4-member boundary event(s) at blocks [255]
  common 4-member boundary blocks across all nodes: [255]
```

The four registered members were:

| Member | secp / node id | BLS cert pubkey | Stake |
|---|---|---|---|
| live node-1 | `02e036104e43face830f898b1c347902e3b30ba91bc1dbffefd500e002fd7c0c3e` | `99235bed13a557d04c77b4710f4eb1379611490f213eb778ebe9b876d8744610d3a0d47816055613b1eb7952f30e4783` | 5000 MTC |
| live node-2 | `03910c10fdf0e1bef2f7c056d302809aa989a0ec9ec9ba7089eba702149549792d` | `91e8cebb37d4551a78556a958ce2eea16c444d2e607ee4da8ee1af5a284d10f21778197633bc838ead37a2d6f983686a` | 5000 MTC |
| live node-3 | `03b7f48b8c9f688d3643ed0097201cc11118c94c1f380c680f4e24165eef5bf38a` | `820d7b5089c543f5f14bb2a3871183a3eee7cfd0617b3719888725938114a394094b996458d83bbd61462a23978787e4` | 5000 MTC |
| offline spare | `03c718164d0420bc7a75dd55ae2c8c3a7a1752ff53c9611f5692c5c27f0ea0cea3` | `856cca32505881745e3be4d9edb62f54b57e156badfe6ae119bdda55d98115a320fc12f61fb6d3e10015cabee4a61479` | 5000 MTC |

With four equal stakes the quorum threshold is `floor(20000 × 2 / 3) + 1 =
13334`; the three online members hold `15000`, so the chain could keep
committing while the fourth member was offline. The offline spare was never a
proposal or vote author, and nodes logged repeated
`raptorcast: unknown address for node 03c71816..0ea0cea3` warnings while trying
to reach it. The chain nevertheless advanced from block 255 to the next stage.

### Exit and shrunk boundary: block 319, 3 members

`requestExit()` set the spare's `exitsAtEpoch` to `6`. At the next observed
boundary every node installed a 3-member set:

```text
  node-1: 1 registry-sourced 3-member boundary event(s) at blocks [319]
  node-2: 1 registry-sourced 3-member boundary event(s) at blocks [319]
  node-3: 1 registry-sourced 3-member boundary event(s) at blocks [319]
  common 3-member boundary blocks across all nodes: [319]
```

The verifier required `block_num > 255`, `valset_len = 3`, all three live secp
and BLS keys present, and the spare key **absent** from `validator_set_data`.
The raw read at block 319 contains exactly the three live members listed above;
the spare `03c71816…0ea0cea3` is gone.

### Exact emission and liveness after the shrink

At block 332 the balances still matched the emission equation exactly:

```text
  Agent-1      197.208000 MTC  expected     197.208000  OK
  Agent-2      197.208000 MTC  expected     197.208000  OK
  Agent-3      197.208000 MTC  expected     197.208000  OK
  Agent-4      197.208000 MTC  expected     197.208000  OK
  Agent-5      197.208000 MTC  expected     197.208000  OK
  Fund           9.960000 MTC  expected       9.960000  OK
  Total        996.000000 MTC  expected     996.000000  OK
```

`996 MTC = 3 × 332`, `197.208 = 0.594 × 332`, `9.96 = 0.03 × 332`. The script
then reported `block growth: 325 -> 332 over 5s; all 3 validators alive`; the
workflow's separate status step also required all 3 `monad-node` +
`monad-exec` pairs and the shared `monad-rpc`.

## What this proves

- A real `ValidatorRegistry` deployed on the devnet was decoded by the BFT
  validator-set source; all three nodes sourced sets from it at startup.
- At an epoch boundary every node installed a **4-member set** decoded from
  registry storage, including a member that was registered but never started.
- With only three of those four members online, the live stake still exceeded
  the 4-member quorum threshold and the chain kept committing; the offline
  member never authored a proposal or vote.
- `requestExit()` produced `exitsAtEpoch = 6`, and a later boundary filtered
  that member out: every node installed the **3-member set** again with the
  spare key absent.
- The reward equation and all processes stayed healthy across both transitions:
  `996 MTC = 3 × 332`, exact per-wallet amounts, 3 node pairs + RPC alive.

## What this does not prove

- **No slash filtering**: no `slash()` was executed; only voluntary
  `requestExit()` / `exitsAtEpoch` filtering is observed.
- **No fault injection on a previously voting member**: the spare was never
  online. All three live validators stayed up; no node was killed, partitioned,
  or restarted at a boundary to test loss of an active voter.
- **No multi-machine network (H-05)** and **no physical key isolation (H-02)**:
  all four identities and all processes ran on one loopback host.
- **No 50,000-block epoch**: this is a 64-block accelerated devnet. The public
  testnet/mainnet boundary remains unobserved.
- **No production validator count or stake distribution**: 3 live + 1 spare,
  `5000 MTC` each, not 15+ independent operators.
- **No third-party audit**, and the registry deployer/operators are public
  devnet test keys, not production governance.
- **No snapshot/restore drill** and no full restart-at-boundary matrix; the
  nodes were restarted once to attach the registry, then stayed up.

Accordingly M-06 remains **PARTIAL**, not RESOLVED.

## Reproduce

Download the artifact (logs and configs only; no keystores):

```bash
gh run download 50326851428 -R Goinbit/Meritium -n devnet-multi-smoke-logs -D /tmp/m06-registry
```

Inspect the recorded evidence:

```bash
rg -n '^\[multi-registry\]|PASS' /tmp/m06-registry/logs/registry-membership.log
rg -n 'sourcing BFT validator sets|sourced from on-chain ValidatorRegistry|read next validator set from triedb' \
  /tmp/m06-registry/node-1/logs/monad-node.log
```

Artifact checksums from the downloaded copy:

```text
d8073e1b664da13caf8d1c7b6570c6d154464072ed3321139a6054ba4b4b66b2  logs/registry-membership.log
b937671baeb881cdabecafd5bb2d6817c8e9edbb0a4070728ddbf8d84e3e6aca  node-1/logs/monad-node.log
423be79a38c657d92a3a3579e835087486b654f12ce39cc70bc53f3e9ea33be5  node-2/logs/monad-node.log
bf989e14fee346fe0e27f1cae8f3bcafe75f1f225ae550b8442aeeb54f1272b1  node-3/logs/monad-node.log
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
