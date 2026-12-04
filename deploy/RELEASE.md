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

## Verified artifacts

Record every artifact that passed the gates, with the evidence needed to
re-check it independently. Never list an artifact that was only built.

### 2026-12-04 — `meritium-monad-release`, run 47262728858 (current)

Built from the **rewritten** history, so every SHA in it resolves on the remote.

| Field | Value |
|---|---|
| Workflow run | [47262728858](https://github.com/Goinbit/Meritium/actions/runs/47262728858) (`f21e33b1145a8be97a10eac37433f80d91328b74`, `monad` submodule `d82ac11`) |
| `monad` sha256 | `d58c3b7771499b6315bb7db109c79501278ffc5a7a0c460fe75076d4ae64f961` |
| `monad` size | 207,610,936 bytes, ELF x86-64, `RelWithDebInfo`, gcc-15 `-march=haswell` |
| `monad-mpt` sha256 | `1f435eaefaf4bef2abb78c0ab2851d94687ad31bd1919916205b7aec25828c92` |
| M-09 selector gate | six real selectors present, six fabricated absent — `all artifacts passed` |
| M-01 address check | revoked `0x6f49…DC9e` raw-byte hits = **0**, rotated `0xc2D0…D915` hits = **6**, revoked *private key* raw-byte hits = **0** |
| Consistency gate | `PASS=10 FAIL=0` |
| `sha256sum -c SHA256SUMS.txt` | both files `OK` |
| C++ execution tests (same run) | **success** — `test_agent_precompile`, `test_agent_sync`, `test_call_trace`, `test_db`, `monad_executor_test`, `test_statesync` all executed |

Reproduce:

```bash
gh run download 47262728858 -n meritium-monad-release -D /tmp/meritium-monad
cd /tmp/meritium-monad && sha256sum -c SHA256SUMS.txt
./deploy/scripts/verify-release-artifact.sh /tmp/meritium-monad/monad
python3 -c "import sys;b=open('/tmp/meritium-monad/monad','rb').read();print(b.count(bytes.fromhex('6f49a8F621353f12378d0046E7d7e4b9B249DC9e')))"   # must print 0
```

### Superseded: run 47239569690 (`a7d9bd0`)

The first artifact to pass the M-09 selector gate. Its bytes still hash exactly
as recorded (`monad` `84e1542b…`), but it was built **before** the 2026-12-04
history rewrite, so the commit its `MANIFEST.json` names no longer exists on the
remote. Never ship it: use the current entry above.

Caveats that still apply to the current artifact: `rust-consensus-check` (the
integrated `monad-node`/`monad-rpc` build) is still red in the same run — the
runner's ~14 GB root volume fills during the `monad-cxx` C++ debug build and the
linker dies with `No space left on device`, which is an environment limit, not a
compile error. Until that job is green, no claim about the Rust node binary
should be taken from this artifact. It also carries the placeholder VRF (M-02)
and the `epoch_length=1_000_000` workaround (M-06). It is suitable for a
devnet/seed-validator trial, **not** for mainnet value.

