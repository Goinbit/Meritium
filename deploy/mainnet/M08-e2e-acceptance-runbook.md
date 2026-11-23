# M-08 E2E Acceptance Runbook (Agent State Read Path / 0x0101)

- **Status**: PREPARED (2026-11-11)
- **Blocker**: `deploy/MAINNET_BLOCKERS.md` — M-08 (CODE COMPLETE, pending Linux x86 build + E2E)
- **Goal**: Produce reproducible evidence that Agent state read path works end-to-end in a running node/RPC context and survives restart semantics as specified.

## 1. Scope & Exit Criteria

M-08 can move to `✅ RESOLVED` only when all are true:

1. **Linux x86 build** of relevant C++/Rust components succeeds in a documented environment.
2. **Unit tests** for agent sync/read path pass (including `test/test_agent_sync.cpp` fixtures referenced by blockers, if present in target revision).
3. **Testnet/devnet E2E** proves:
   - `cast call <AGENT_PRECOMPILE> ... verifyAgent/expected query` returns expected success value (per implementation ABI; blockers note `0x01`).
   - Newly registered Agent becomes queryable via read path **without restarting RPC** (or per accepted design; document actual behavior).
4. Evidence captured: commit hashes, build commands, logs, block heights/tx hashes, RPC request/response samples, environment details.

> Do not mark resolved based on compile-only or local macOS-only checks.

## 2. Prerequisites

- Linux x86_64 host with AVX2 (per deploy requirements), sufficient RAM/disk.
- Toolchain matching repo expectations (Rust 1.91.x known-good in history; gcc/clang/cmake/boost as per `deploy/install-meritium.sh` and monad build docs).
- Access to testnet/devnet deployment or ability to launch local multi-process node (per `deploy/README.md`).
- `cast` (Foundry), `curl`, `jq`.
- Config/keys/forkpoint fixtures appropriate for target network (never commit secrets).

## 3. Environment Capture (mandatory)

Record in evidence report:
```bash
uname -a
lscpu | head -n 40 || true
free -h || true
df -h || true
rustc -Vv
cargo -V
gcc --version | head -n1 || true
cmake --version | head -n1 || true
git -C <repo> rev-parse HEAD
git -C monad-fork/monad rev-parse HEAD
git -C monad-fork/monad-bft rev-parse HEAD
```

## 4. Build & Unit Test Steps (template)

> Adjust paths/targets to actual code layout in checked-out submodule revisions.

```bash
# Example placeholders - verify actual targets before execution
cd monad-fork/monad
# configure/build as per project cmake presets
# cmake --build build -j$(nproc)
# ctest / targeted tests including agent sync tests
```

```bash
cd monad-fork/monad-bft
# cargo test -p <relevant-crates> (if read path has Rust-side coverage)
```

**Pass criteria:** build exits 0; relevant agent sync/read unit tests pass with logs saved.

## 5. Runtime E2E Steps (template)

1. Start/confirm node + RPC healthy (devnet/testnet).
2. Record baseline: `eth_chainId`, `eth_blockNumber`.
3. Register or trigger Agent state write path per current protocol flow (system tx/contract call as applicable). Capture tx hash and block inclusion.
4. Query read path without RPC restart:
```bash
# Placeholder - replace selector/calldata with canonical ABI for 0x0101 verify/query
cast call 0x0000000000000000000000000000000000000101 <calldata> --rpc-url <RPC>
# or curl eth_call
```
5. Verify expected result (e.g. `0x01` for registered/valid agent per implementation contract).
6. (If required) Restart RPC/node process per runbook and confirm persistence/read consistency; document behavior.
7. Capture negative/control case if applicable (unknown agent returns expected failure/zero).

**Pass criteria:** queries reflect on-chain state correctly; no restart required unless explicitly specified and documented.

## 6. Evidence Bundle Template

Create: `reports/audit/<date>/evidence/M08/`
- `env.txt` — environment capture
- `build.log` — build output
- `unit-tests.log` — targeted unit/integration tests
- `runtime-steps.md` — commands executed, tx hashes, block numbers
- `rpc-calls.jsonl` or `.txt` — request/response pairs
- `summary.md` — pass/fail per criterion, deviations, follow-ups

## 7. Backout / Safety

- Use non-production test keys/configs.
- Do not reset production-like state unless explicitly authorized and snapshotted.
- If E2E requires devnet reset, follow `deploy/README.md` cold start/reset procedure and document.

## 8. Open Dependencies

- **O-001**: execution environment (existing server / new x86 CI runner / collaboration host)
- Canonical ABI/calldata for 0x0101 queries (align with `deploy/protocol/protocol-manifest.v1.json` and implementation)
- Submodule revision pinning for reproducibility

---
*Prepared by audit workflow (A1/A3). Update this runbook when ABI/build targets change.*
