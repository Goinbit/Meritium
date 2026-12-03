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
