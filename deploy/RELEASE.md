# Producing a release artifact

Short version of a long story: the only release binary in this repository
(`build-artifacts/v1.1-phase-a-2026-04-24/monad`) shipped **six fabricated ABI
selectors** and the **revoked system-sender address**. It must not be deployed.
Replace it with an artifact produced by the pipeline below, and keep the gate
output next to the binary.

## Why the gate is on the artifact, not the source

`M-09` was invisible to every source-level test: the C++ and Rust unit tests built
their calldata from the same wrong constants, so they agreed with the wrong
answers. Scanning the built binary is the only check that cannot be fooled that
way. `deploy/scripts/verify-release-artifact.sh` does exactly that:

- every real selector must be present in the binary (both byte orders);
- every fabricated selector must be absent;
- sha256/md5 of each artifact is printed for the manifest.

## Build it

Native `x86-64` with AVX2 is required — `keccak_impl.S` refuses to compile
otherwise, and Apple Silicon cannot run the result. GitHub Actions
`ubuntu-24.04` is native x86-64 + AVX2 and is free for public repositories.

1. Push the current tree (parent repo, `monad-fork/monad`, `monad-fork/monad-bft`).
2. Actions → **Build Evidence (Linux x86-64 / AVX2)** → Run workflow.
3. Wait for the `monad release artifact + M-09 selector gate` job (~40–60 min
   cold, `cmake --build --parallel 3`).
4. Download the `meritium-monad-release` artifact. It contains `monad`,
   `monad-mpt`, `SHA256SUMS.txt`, `MANIFEST.json`.

## Check it before publishing anything

```bash
# Local re-verification — do not trust the CI log alone.
./deploy/scripts/verify-release-artifact.sh path/to/monad

# Cross-layer system-sender agreement.
./deploy/scripts/check-system-sender-consistency.sh

# Cross-language emission schedule (Rust definition vs the C++ binary's
# execution-layer check). A drift here is a consensus split, not a warning.
./deploy/scripts/check-reward-schedule-consistency.sh

# Checksums must match the shipped SHA256SUMS.txt.
cd path/to/artifact && sha256sum -c SHA256SUMS.txt
```

Expected: six `[PASS]` real selectors, six `[PASS]` absent fabricated ones,
`PASS=7 FAIL=0` from the consistency gate.

## Archive the old artifact honestly

Keep `build-artifacts/v1.1-phase-a-2026-04-24/` for the audit trail, but add a
`DO-NOT-DEPLOY.txt` next to it explaining that the `monad` binary predates the
M-09/M-01 fixes. Deleting it would erase the evidence that the gate catches a
real regression; shipping it would deploy reverted precompiles and a leaked
system sender.

## Manifest hygiene

The v1.1 `MANIFEST.txt` listed its own md5, which cannot be correct
(self-referential hash) — it had been edited after hashing. The pipeline emits
`SHA256SUMS.txt` covering **binaries only** plus a separate `MANIFEST.json`
holding commit/ref/timestamp. Never re-edit a manifest after hashing; regenerate
it instead.

## Verified: a devnet boots and the emission schedule holds

An artifact that *builds* is not an artifact that *runs*. On 2026-12-06 the
one-command devnet booted a chain for the first time, on the same runner class
that builds releases (`ubuntu-24.04`, x86-64, AVX2):

| Field | Value |
|---|---|
| Workflow run | [47619359865](https://github.com/Goinbit/Meritium/actions/runs/47619359865) (`4fd824d8…`, `monad` submodule `53b9f4d`) |
| Build Evidence at the same commit | [47619362539](https://github.com/Goinbit/Meritium/actions/runs/47619362539) — all four jobs green |
| Chain | single validator, chain id 20260401, `rewards_enabled = true` |
| Blocks produced | 44 (`31 -> 44` in a 5 s sample, ~2.5 blocks/s) |
| `verify` result | every balance equals the scheduled amount, total `132.000000 MTC = 3 × 44` |
| Re-run at `fb53d691` | [47622096400](https://github.com/Goinbit/Meritium/actions/runs/47622096400) — 47 blocks, `141.000000 MTC = 3 × 47`, and `status` reported 3/3 processes |
| Re-run at `e888f63` (C4 wiring) | [48283749210](https://github.com/Goinbit/Meritium/actions/runs/48283749210) — 47 blocks, `141.000000 MTC = 3 × 47`, `status` 3/3; build evidence [48279604770](https://github.com/Goinbit/Meritium/actions/runs/48279604770) 4/4 |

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
```

What this does and does not prove. It proves the producer (Rust) and the
validator (C++) agree on the emission schedule down to the wei on a running
chain, and that the 3 MTC split is paid as designed. It does **not** prove
multi-validator BFT, and it is not an audit: the devnet runs on public upstream
test keys and a throwaway system sender, so it has no security.

Getting there took three runs, and each failure was a real defect rather than
infrastructure noise, which is why the boot is worth recording:

1. `libtriedb_driver.so: cannot open shared object file` — the C++ shared
   libraries live under `target/*/build/`, which is not on the loader path.
   `devnet.sh` now finds them itself and sets `LD_LIBRARY_PATH` (no root).
2. `MERITIUM_SYSTEM_SENDER_PRIV_KEY is required in non-test builds` — a chain
   cannot mint without signing, and the network key is not in the tree (M-01).
   The system-sender address became a deployment parameter in both layers,
   defaulting to the compiled-in network address and **refused on mainnet**.
3. `tx 0 … to=0x…1001 validation failed: bad sender` — three C++ call sites
   still compared against the compile-time constant. The consistency gate now
   scans the execution tree instead of a hand-written file list.

## Verified artifacts

Record every artifact that passed the gates, with the evidence needed to
re-check it independently. Never list an artifact that was only built.

### 2026-12-06 — `meritium-monad-release`, run 47606979944 (current)

This is the first artifact whose execution layer **enforces the emission
schedule** (M-11 B-1). The previous one (`7b8d2acf…`, below) still accepted any
set of reward transactions totalling at most 25 MON — 8.3x what the protocol
emits — and never looked at the recipients. It must not be deployed.

| Field | Value |
|---|---|
| Workflow run | [47606979944](https://github.com/Goinbit/Meritium/actions/runs/47606979944) (`dafab4ac…`, `monad` submodule `d3a1149`) |
| `monad` sha256 | `e84d20a092519298ffc82d91307cc2448688d3a3a49d59827a036967460c322a` |
| `monad` size | 207,843,088 bytes, ELF x86-64, `RelWithDebInfo`, gcc-15 `-march=haswell` |
| `monad-mpt` sha256 | `1f435eaefaf4bef2abb78c0ab2851d94687ad31bd1919916205b7aec25828c92` (unchanged) |
| M-09 selector gate | six real selectors present, six fabricated absent |
| M-11 schedule gate | `meritium_expected_reward` present, `total_reward > MAXIMUM_BLOCK_REWARD` absent (both asserted by the workflow, not by hand) |
| C++ execution tests | 220/220 — `validate_monad_block_test` is 20 typed tests × 11 trait revisions |
| Consistency gate | `PASS=54 FAIL=0` locally (includes the 17-assertion reward-schedule script) |
| Job results | release artifact ✅, C++ execution tests ✅, precompile mirror ✅, integrated `monad-node` build ✅ |

The only code change since `d82ac11` is M-11 (plus the `return` GCC caught).
`monad-mpt` hashes identically to every previous run; `monad` does not, for the
reason already recorded below.

### 2026-12-05 — `meritium-monad-release`, run 47266850088 (superseded)

This artifact covers only the C++ binaries (`monad`, `monad-mpt`) built from the
`monad-fork/monad` submodule (`d82ac11`). Later commits on `main` that touch
`monad-bft` / `monad-node` / docs do not change it: the shipped bytes stay as
recorded below, and `MANIFEST.json` names the parent commit they were built at,
not the current tip.

First artifact from a run where **all four jobs are green** — the release build,
the C++ execution tests, the txpool/precompile crate checks, and the integrated
`monad-node` + `monad-rpc` build against the Meritium C++ fork.

> **Superseded on 2026-12-06 by `e84d20a0…`.** Do not deploy these bytes: this
> build predates M-11, so its execution layer still caps rewards at 25 MON
> instead of checking the schedule.

| Field | Value |
|---|---|
| Workflow run | [47266850088](https://github.com/Goinbit/Meritium/actions/runs/47266850088) (`1525017605cc14551b93d167e03ce42a5c4e90af`, `monad` submodule `d82ac11`) |
| `monad` sha256 | `7b8d2acfe0f93e1bcd0e2f90810903ef9c8d7b3199a1b1436606fdf21e18d062` |
| `monad` size | 207,610,936 bytes, ELF x86-64, `RelWithDebInfo`, gcc-15 `-march=haswell` |
| `monad-mpt` sha256 | `1f435eaefaf4bef2abb78c0ab2851d94687ad31bd1919916205b7aec25828c92` |
| M-09 selector gate | six real selectors present, six fabricated absent — `all artifacts passed` |
| M-01 address check | revoked `0x6f49…DC9e` raw-byte hits = **0**, rotated `0xc2D0…D915` hits = **6**, revoked *private key* raw-byte hits = **0** |
| Consistency gate | `PASS=10 FAIL=0` |
| `sha256sum -c SHA256SUMS.txt` | both files `OK` |
| Job results | `monad release artifact + M-09 selector gate` ✅, `C++ execution tests` ✅, `chain/precompile mirror crate` ✅, `monad-bft Rust crates + integrated node build` ✅ |

Reproduce:

```bash
gh run download 47266850088 -n meritium-monad-release -D /tmp/meritium-monad
cd /tmp/meritium-monad && sha256sum -c SHA256SUMS.txt
./deploy/scripts/verify-release-artifact.sh /tmp/meritium-monad/monad
python3 -c "b=open('/tmp/meritium-monad/monad','rb').read();print(b.count(bytes.fromhex('6f49a8F621353f12378d0046E7d7e4b9B249DC9e')))"   # must print 0
```

**The hash is not reproducible across commits.** `monad-mpt` hashes identically
in every run (`1f435eae…`), but `monad` does not: the previous post-rewrite run
(`f21e33b`, run 47262728858) produced `d58c3b77…` for the same
`monad` submodule (`d82ac11`) and the same compiler flags. Different parent
commit, different bytes — the C++ build embeds non-deterministic content. Treat
a sha256 as *"these exact bytes from this exact run"*, never as a rebuild
assertion, and always verify by downloading the recorded run rather than
rebuilding.

### Earlier verified artifacts

| Run | Commit | `monad` sha256 | Status |
|---|---|---|---|
| [47262728858](https://github.com/Goinbit/Meritium/actions/runs/47262728858) | `f21e33b` | `d58c3b77…4f961` | Verified; superseded by the current entry (same source, different bytes). `rust-consensus-check` was red here — runner disk, not code. |
| [47239569690](https://github.com/Goinbit/Meritium/actions/runs/47239569690) | `a7d9bd0` | `84e1542b…430a` | **Never ship.** Built before the 2026-12-04 history rewrite, so the commit its `MANIFEST.json` names no longer exists on the remote. Its gates did pass, which is why it is listed rather than deleted. |

Caveats that still apply to the current artifact: it carries the placeholder VRF
(M-02) and the `epoch_length=1_000_000` workaround (M-06), it has no third-party
security audit (see `deploy/MAINNET_BLOCKERS.md`), and it was built before C4
wired the on-chain `ValidatorRegistry` into the BFT validator set (`e888f63`,
2026-12-09; compile + devnet evidence in
[`docs/evidence/2026-12-09-c4-wiring.md`](../docs/evidence/2026-12-09-c4-wiring.md)).
The source tree now has that path; these artifact bytes do not. A mainnet
artifact needs a rebuild from a C4 commit, on top of the audit. The
epoch-boundary path (M-06) has since been exercised on a devnet both with the
boot-time fallback and with a deployed on-chain registry — run
[48464997128](https://github.com/Goinbit/Meritium/actions/runs/48464997128),
details in [`docs/evidence/2026-12-10-epoch-boundary.md`](../docs/evidence/2026-12-10-epoch-boundary.md)
— but those bytes also predate that evidence. It is suitable
for a devnet/seed-validator trial, **not** for mainnet value.
