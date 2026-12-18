# M-08 E2E Acceptance Runbook (Agent State Read Path / 0x0101)

- **Status**: RESOLVED (2026-12-12, runs [48847143452](https://github.com/Goinbit/Meritium/actions/runs/48847143452) + [48907748916](https://github.com/Goinbit/Meritium/actions/runs/48907748916)); live AgentRegistry storage oracle tracked separately as M-13 and closed 2026-12-18 by option D (devnet run [50247631641](https://github.com/Goinbit/Meritium/actions/runs/50247631641))
- **Blocker**: `deploy/MAINNET_BLOCKERS.md` — M-08 RESOLVED 2026-12-12; live registry oracle is M-13
- **Goal**: Produce reproducible evidence that Agent state read path works end-to-end in a running node/RPC context and survives restart semantics as specified.

### 2026-12-11 update — what is now automated

`.github/workflows/devnet-smoke.yml` runs `deploy/scripts/devnet-agent-precompile.sh`
on `ubuntu-24.04` (native x86-64 + AVX2) against the freshly built binaries. It
posts raw `eth_call` JSON-RPC to `0x0101` for all six real selectors and asserts
the exact 32-byte zero word on an agent-less chain, and asserts the old
fabricated M-09 selector does **not** return a zero word. That closes criteria
1, 2 and the negative half of 3 for the empty-state case; it is not a
self-attesting unit test.

**2026-12-12 — registered-agent case closed:** the Rust 0x1004 producer now
exists (monad-bft `4fd958a6`), the devnet enables it with a deterministic
fixture shared by proposer and validator, and run `48907748916` proves
`verifyAgent` / `isRegistered` / `getAgentTier` return `0x01` without an RPC
restart while unregistered controls stay zero. Full record:
[`docs/evidence/2026-12-12-agent-registration-e2e.md`](../../docs/evidence/2026-12-12-agent-registration-e2e.md).
The fixture is static, not a live AgentRegistry storage read; that gap is M-13.

**2026-12-18 — M-13 option D closed:** 0x1004 producer/parser and the
AgentStateTable precompile fallback were deleted (`monad-bft 139801fa`,
`monad 0df5e68`). `0x0101` now always reads `AgentRegistry` contract storage
through `State::get_storage`. Run `50247631641` deploys the real contract to
the genesis-frozen address `0x663F3ad617193148711d28f5334eE4Ed07016602` from
Anvil key #2 nonce 0, registers an Agent (500 MTC Tier 1), asserts tier=1 /
reputation=500 / `verifyAgent=true` / unregistered zero words, writes
reputation 750 and reads it back through `0x0101`, then restarts via
`devnet.sh down/up` and confirms tier 1 / 750 persist. Post-removal
re-verification (state-read priming `monad c71f5f3`/`cc5aa5b`) is Devnet Smoke
`50255917568` (all green) and Build Evidence `50257964636` (4/4 green,
`test_agent_precompile` 38/38). After the gas repricing and manifest sync, the
final re-verification is Devnet Smoke `50262301164` (all green, 13 `0x0101`
assertions after register / after `setReputation(750)` / after restart) and
Build Evidence `50262296105` (4/4 green, `GasConstantsMatchRust`). See
[`docs/evidence/2026-12-17-m13-option-d-precompile-reads-registry.md`](../../docs/evidence/2026-12-17-m13-option-d-precompile-reads-registry.md).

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
4. Query read path without RPC restart. The selectors are the real keccak256
   values fixed in M-09 (`precompiles_agent.hpp:58-63`, Rust mirror
   `chain/precompile/agent_precompile.rs:24-48`):

```bash
# Empty-state case (automated in CI by deploy/scripts/devnet-agent-precompile.sh):
cast call 0x0000000000000000000000000000000000000101 \
  'verifyAgent(bytes32,address)' \
  0x0000000000000000000000000000000000000000000000000000000000000000 \
  0x00000000000000000000000070997970c51812dc3a010c7d01b50e0d17dc79c8 \
  --rpc-url http://127.0.0.1:8545 --gas-price 200gwei
# Expected on an agent-less chain: 32 zero bytes (bool false).
# Raw eth_call form used by the script is in deploy/scripts/devnet-agent-precompile.sh.

# Filled-state case (proven in run 48907748916): after a 0x1004 registration reaches the
# block-scoped AgentStateTable, the same call must return byte 31 = 0x01.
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

- **O-001**: execution environment — resolved: GitHub Actions `ubuntu-24.04` is native x86-64 + AVX2 and builds the binaries in each run.
- **O-002**: registration write path — **closed 2026-12-18 by M-13 option D**: the 0x1004 path was retired instead of wired live; `registerAgent` on the deployed `AgentRegistry` contract is observed through `0x0101` reading contract storage (run `50247631641`).
- **O-003**: selector/address drift — guarded by `validate-protocol-manifest.sh` (C++ ↔ Rust ↔ manifest) and `verify-release-artifact.sh` (binary-level); the E2E check also asserts the fake M-09 selector fails.
- **O-004**: submodule revision pinning — CI checks out by SHA; push both submodules before dispatch.

---
*Prepared by audit workflow (A1/A3). Update this runbook when ABI/build targets change.*
