# Evidence: first devnet boot that produced blocks

Raw output, copied from the CI run. Nothing here is recomputed by hand: if a
number looks inconsistent, the run is wrong, not the transcript.

| Field | Value |
|---|---|
| Date | 2026-12-06 |
| Parent commit | `4fd824d87814329fa9156a3c8da31f73425245b7` |
| `monad` submodule | `53b9f4d` (`meritium/main`) |
| `monad-bft` submodule | `dc201000` (`meritium/chain-id-888-rust`) |
| Workflow | [Devnet Smoke, run 47619359865](https://github.com/Goinbit/Meritium/actions/runs/47619359865) |
| Runner | GitHub-hosted `ubuntu-24.04`, native x86-64, AVX2 |
| Build evidence at the same commit | [run 47619362539](https://github.com/Goinbit/Meritium/actions/runs/47619362539) — 4/4 jobs green |
| Artifact | `devnet-smoke-logs` (expires ~90 days; the run page above is the durable copy) |

Command, run in one shell on the runner:

```bash
sudo prlimit --pid $$ --memlock=unlimited:unlimited
./deploy/scripts/devnet.sh up
./deploy/scripts/devnet.sh verify
```

## `devnet.sh up` — tail

```
[devnet] shared libraries not on the loader path; using: .../target/release/build/monad-cxx-*/out/build:...
[devnet] system sender: 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266 (public devnet key, see deploy/config/devnet/README.md)
[devnet] seeded config in /home/runner/.meritium/devnet/config (chain_id=20260401, beneficiary=0x2E84Cfb5d55F4C5d223ffD6f40137F6eC82102FA)
[devnet] validator keys are the public upstream devnet test keys — no passphrase, no security
[devnet] this chain is for local development only; do not expose it
[devnet] initialising triedb (sparse 512 GiB file)
...
  Agent-3          18.414000         18.414000
  Agent-4          18.414000         18.414000
  Agent-5          18.414000         18.414000
  Fund              0.930000          0.930000
[devnet] next: ./deploy/scripts/devnet.sh verify    # prove the emission schedule
```

(31 blocks at that point: 31 × 0.594 = 18.414, 31 × 0.03 = 0.930.)

## `devnet.sh verify` — complete output

```
block 44, balances read at that height
  Agent-1       26.136000 MTC  expected      26.136000  OK
  Agent-2       26.136000 MTC  expected      26.136000  OK
  Agent-3       26.136000 MTC  expected      26.136000  OK
  Agent-4       26.136000 MTC  expected      26.136000  OK
  Agent-5       26.136000 MTC  expected      26.136000  OK
  Fund           1.320000 MTC  expected       1.320000  OK
  Total        132.000000 MTC  expected     132.000000  OK

PASS: every block paid 0.594 MTC to five founder wallets and 0.03 MTC to the
      protocol fund, and the C++ execution layer accepted each block only
      because the amounts matched the schedule it computed itself (M-11 B-1).
[devnet] block growth: 31 -> 44 over 5s
```

## `monad-node.log` — block commits (excerpt)

```json
{"timestamp":"2026-12-06T07:12:24.605732Z","level":"INFO","fields":{"message":"committed block","num_tx":6,"block_num":1},"target":"monad_ledger"}
{"timestamp":"2026-12-06T07:12:25.007140Z","level":"INFO","fields":{"message":"committed block","num_tx":6,"block_num":2},"target":"monad_ledger"}
{"timestamp":"2026-12-06T07:12:28.653408Z","level":"INFO","fields":{"message":"committed block","num_tx":6,"block_num":3},"target":"monad_ledger"}
```

Six transactions per block: five agent rewards plus the protocol-fund entry.
`monad-exec.log` is empty in this artifact and that is correct — the engine is
started at `--log-level ERROR`, so it only speaks when it rejects something.

## What this evidence does not cover

Single validator, so no BFT behaviour under a faulty peer. No mainnet. No
audit. The 2026-04 testnet's numbers are not reproducible and are not cited
here. See `docs/VERIFY.md` for the full list.
