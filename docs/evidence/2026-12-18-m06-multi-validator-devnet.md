# M-06: 3-validator devnet — BFT quorum, leader rotation and 3 epoch boundaries

- **Date**: 2026-12-18
- **Workflow run**: [`50310480047`](https://github.com/Goinbit/Meritium/actions/runs/50310480047)
  (Devnet Smoke, `success`, 2026-12-18T14:00:14Z → 14:28:34Z)
- **Parent commit**: `b7da177e14621d8b8a888e9e5cfb801872d2fed4`
  (`devnet-multi.sh`, workflow wiring, chain-config gate extension)
- **Submodules**: `monad-fork/monad` `ba43936b812527378d3a73765f41eaea1aef9d7b`,
  `monad-fork/monad-bft` `139801fa4b762f3834c2a2b3fc1053049e55be55`
- **Artifact**: `devnet-multi-smoke-logs` on that run (configs + logs only, no keystores)
- **Status**: M-06 stays **🟡 PARTIAL** — see "What this does not prove".

## What was added

`deploy/scripts/devnet-multi.sh` boots `N` (default 3) independent validators on
one Linux x86-64 host, loopback only. `.github/workflows/devnet-smoke.yml` runs
it after the existing single-validator devnet and after stopping that chain.

Topology for this run:

| Node | secp/name-record address | auth UDP | Own state |
|---|---|---|---|
| node-1 | `127.0.0.1:8000` | 8001 | `id-secp`, `id-bls`, signed name record, triedb, ledger, sockets, C++ `monad` engine |
| node-2 | `127.0.0.1:9000` | 9001 | same, independent keys/files/processes |
| node-3 | `127.0.0.1:10000` | 10001 | same, independent keys/files/processes |

- Keys are deterministic **public throwaway** keys derived at runtime from
  fixed IKM (`01`×32, `02`×32, `03`×32) via `monad-keystore import`; no key
  material is committed or uploaded.
- Each node signs its own name record with `sign-name-record`; every node's
  `[bootstrap]` lists the other two validators with their secp pubkey, signed
  name record and auth port.
- Chain id `20260402`; `epoch_length = 64`, `epoch_start_delay = 32` via
  `deploy/config/devnet/chain-config.override.toml`.
- `validators.toml` has one epoch-1 set with 3 validators, `stake = 1` each.
  The BFT supermajority threshold is `2*3/3 + 1 = 3`, so every committed block
  carries a QC signed by **all three** validators.
- One shared `monad-rpc` on `127.0.0.1:8545`, attached to node-1.

## Evidence from the run

### Boot (`devnet-multi.sh up` + `verify`)

```
[devnet-multi] node-1 (p2p 8000, auth 8001): monad-node=pid24423 monad-exec=pid24540
[devnet-multi] node-2 (p2p 9000, auth 9001): monad-node=pid24465 monad-exec=pid24544
[devnet-multi] node-3 (p2p 10000, auth 10001): monad-node=pid24506 monad-exec=pid24549
[devnet-multi] monad-rpc (RPC :8545): pid24571
[devnet-multi] chain is producing blocks with 3 validators (height=34)

block 49, balances read at that height
  Agent-1..5  29.106000 MTC each  expected 29.106000  OK
  Fund         1.470000 MTC       expected  1.470000  OK
  Total      147.000000 MTC       expected 147.000000  OK
[devnet-multi] block growth: 36 -> 49 over 5s; all 3 validators alive
```

### Three epoch boundaries (`devnet-multi.sh verify-epoch`)

```
  node-1: 3 boundary valset reads, 3/3 fallback reads with fallback_len=3, startup fallback_len=3
          distinct authors in node-1 log: proposals=3 votes=3
  node-2: 3 boundary valset reads, 3/3 fallback reads with fallback_len=3, startup fallback_len=3
          distinct authors in node-2 log: proposals=3 votes=3
  node-3: 3 boundary valset reads, 3/3 fallback reads with fallback_len=3, startup fallback_len=3
          distinct authors in node-3 log: proposals=3 votes=3
  aggregate: proposals from 3/3 validators, votes from 3/3 validators
PASS: every node read a full N-validator set at each boundary, and all validators proposed and voted
  all 3 node process pairs alive after the boundaries
block 195, balances read at that height
  ... Total 585.000000 MTC expected 585.000000 OK
PASS: 3 independent validators crossed 3 epoch boundaries together, kept the exact
      emission equality, rotated proposers and all voted in the QC.
```

The verifier parses each node's JSON log lines (not text regexes) and checks:

- Each of node-1/2/3 logged `read next validator set from triedb` at boundary
  blocks `63`, `127`, `191`, and **each read names all 3 secp pubkeys and all
  3 BLS cert pubkeys** (6/6 keys present in the event's `validator_set_data`).
- Each node logged `triedb returned no valset; using boot-time fallback
  (testnet)` 3 times with `fallback_len: 3`, plus one startup `prepared triedb
  validator-set fallback from validators.toml` with `fallback_len: 3`.
- Across all three node logs, the `author` of `proposal message` and
  `vote message` events covers exactly the 3 validator secp pubkeys in
  `validators.toml` (no unknown author); each node's own log saw all 3
  validators' proposals and votes.
- Events per node from the downloaded artifact:
  - `read next validator set from triedb`: 3/3/3
  - `received validator set data`: 3/3/3
  - `proposal message`: 209 / 210 / 210
  - `vote message`: 318 / 347 / 384
  - `valset sourced from C4 oracle (option B)`: 0/0/0 (no registry configured
    on this devnet; both startup and boundary sets come from the boot-time
    fallback, as intended for this test)
- Node-1 logged two startup errors from `monad_eth_txpool::pool`
  (`txpool create_proposal called before last committed block set`) at
  14:26:21–22Z before the first block; node-2/3 logged none, and no other
  ERROR events appeared through block 195.

## Reproduce

Artifact (includes node configs and logs, never keystores):

```bash
gh run download 50310480047 -R Goinbit/Meritium -n devnet-multi-smoke-logs -D /tmp/m06-multi
```

On an x86-64 Linux machine with AVX2 and the built binaries (`monad`,
`monad-mpt`, `monad-node`, `monad-rpc`, `monad-keystore`,
`sign-name-record`):

```bash
DEVNET_DIR=/tmp/meritium-devnet-multi ./deploy/scripts/devnet-multi.sh up
DEVNET_DIR=/tmp/meritium-devnet-multi ./deploy/scripts/devnet-multi.sh verify
DEVNET_DIR=/tmp/meritium-devnet-multi ./deploy/scripts/devnet-multi.sh verify-epoch
```

The script refuses a `DEVNET_DIR` inside the repository and uses deterministic
throwaway keys under `$DEVNET_DIR`; `check-no-keystores.sh` passes.

## What this proves

- Three validators with **independent BLS + secp256k1 keys, signed name
  records, triedb/ledger/socket sets and C++ execution engines** form a working
  MonadBFT quorum on one host with the threshold at 3-of-3.
- Blocks are committed with all three validators voting; over ~200 blocks each
  validator takes a turn proposing (3 distinct proposal authors per node log)
  and all three vote.
- Three epoch boundaries (blocks 63/127/191) are crossed by every node; each
  node reads and installs a 3-member validator set, then continues producing
  blocks with exact emission (`585 MTC = 3 × 195`) and all six processes plus
  RPC alive.

## What this does not prove

- **No fault tolerance**: with stake 1 each the threshold is 3-of-3, so this
  run had every validator online; no node was stopped/partitioned.
- **No validator-set membership change**: every boundary installs the same
  3-member fallback set; no validator was added, removed, exited or slashed.
- **No slash / exit-notice filtering** (still untested).
- **No on-chain registry-sourced multi-validator boundary in this run**: this
  devnet had no `validator_registry_address` and no deployed
  `ValidatorRegistry`; the fallback path served the sets
  (`valset sourced from C4 oracle` = 0). A follow-up run,
  [`50326851428`](https://github.com/Goinbit/Meritium/actions/runs/50326851428),
  attached a registry and changed membership 3 → 4 → 3; see
  [`2026-12-18-m06-registry-membership-change.md`](2026-12-18-m06-registry-membership-change.md).
- **No 50,000-block epoch** on a public testnet/mainnet, no multi-machine
  network (H-05), no physical key separation (H-02), no third-party audit.

Accordingly M-06 remains **PARTIAL**, not RESOLVED.
