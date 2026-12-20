# P1-05: monad-fork Patch Versioning & Upgrade Handbook

- **Date**: 2026-12-01
- **Purpose**: Document and version all Meritium patches applied to the
  monad-fork submodules, with commit-level provenance and regression steps.
- **Related**: `deploy/B1-monad-bft-patches/`, `collect-fork-diff.sh`,
  `reports/audit/*/fork-diff/`

## 1. Fork Submodule Overview

| Submodule | Path | Upstream | Meritium Branch |
|-----------|------|----------|-----------------|
| monad (C++) | `monad-fork/monad` | category-labs/monad | `meritium/main` |
| monad-bft (Rust) | `monad-fork/monad-bft` | category-labs/monad-bft | `meritium/chain-id-888-rust` |

## 2. Patch Categories

### monad (C++ execution engine)

| Category | Files | Purpose | Status |
|----------|-------|---------|--------|
| **M-03** | `agent_state.cpp/hpp`, `precompiles_agent.cpp` | Agent state table scoped context | ✅ |
| **M-04** | `execute_system_transaction.cpp`, `execute_transaction.cpp` | M5 write path persistence | ✅ |
| **M-05** | `validate_monad_block.cpp`, `validate_system_transaction.cpp` | 1% protocol fee validation | ✅ |
| **Phase A** | `validate_monad_block.cpp` | Multi-reward support (superseded by M-11) | ✅ |
| **M-11** | `validate_monad_block.cpp/hpp`, `validate_monad_block_test.cpp`, `runloop_monad*.cpp` | Execution-layer equality against the emission schedule | ✅ |
| **M-13** | `precompiles*.cpp/hpp`, `execute_system_transaction.cpp`, `monad_precompiles.cpp`, `validate_system_transaction.cpp` | 0x0101 reads AgentRegistry storage (option D); 0x1004 retired; 4700/2600 gas | ✅ |
| **Compat** | `strlcpy_compat.h`, `align.h`, `event_ring*.c` | GCC 15/Ubuntu 22.04 build | ✅ |
| **Chain ID** | `monad_chain.hpp` | Meritium devnet/mainnet chain IDs | ✅ |

### monad-bft (Rust consensus)

| Category | Files | Purpose | Status |
|----------|-------|---------|--------|
| **M-01** | `monad-system-calls/src/lib.rs` | System sender key from env | ✅ |
| **M7** | `monad-node-config/`, `monad-eth-txpool*/`, `monad-node/` | Oracle bundle wiring | ✅ |
| **B1** | `monad-node-config/meritium.rs`, `monad-system-calls/agent_*_contract.rs` | Meritium config + contract modules | ✅ |
| **B5** | `monad-chain-config/`, `monad-node/` | Emission halving integration | ✅ |
| **C4** | `monad-updaters/`, `monad-node/` | Validator registry read path | ✅ |
| **M-12** | `monad-system-calls/`, `monad-node-config/`, `monad-node/` | Halving interval by `chain_id` | ✅ |
| **M-13** | `monad-system-calls/src/lib.rs`, `monad-node-config/meritium.rs` | 0x1004 registration oracle/producer removed (proposer path) | ✅ |
| **Test key** | `monad-system-calls/Cargo.toml` | `test-system-sender-key` feature | ✅ |

## 3. Patch Manifest

See `deploy/P1-05-patch-manifest-draft.json` for machine-readable patch
inventory with commit hashes and file lists.

## 4. Commit-Level Provenance

### Current submodule commits (as of 2026-12-01)

| Submodule | Commit | Branch | Key Changes |
|-----------|--------|--------|-------------|
| monad | `613bc91` | `meritium/main` | M-03/04/05, Phase A, compat fixes |
| monad-bft | `70d9d82` | `meritium/chain-id-888-rust` | M-01, M7, B1, B5, C4, test-key feature |

### 2026-12-04 — M-01 system sender rotation

| Submodule | Commit | Branch | Key Changes |
|-----------|--------|--------|-------------|
| monad | `d82ac11` | `meritium/main` | Rotated `SYSTEM_SENDER` + execution fixtures |
| monad-bft | `cd3ca1a` | `meritium/chain-id-888-rust` | Key↔address fail-closed validation, address-based revoked denylist, test/release address split |

### 2026-12-06 — M-11 (C++) and M-12 (Rust)

| Submodule | Commit | Branch | Key Changes |
|-----------|--------|--------|-------------|
| monad | `b2555b0` | `meritium/main` | Execution layer checks every reward against the schedule (`(chain_id, block_number)` → 5 × 0.594 + 0.030, halved); `static_validate_monad_body` takes `chain_id`/`block_number` |
| monad-bft | `449aeb84` | `meritium/chain-id-888-rust` | Halving interval routed by `chain_id` (mainnet 63,072,000 / testnet+devnet 2,000,000); `MeritiumBundleInputs` lost its `Default` |

### 2026-12-21 — M-13 (0x0101 state reads) + 0x1004 retirement

| Submodule | Commit | Branch | Key Changes |
|-----------|--------|--------|-------------|
| monad | `ba43936` | `meritium/main` | 0x0101 reads AgentRegistry storage (option D: primed account, State-backed reads, no `AgentStateTable` precompile fallback); 0x1004 registration path retired; 0x0101 selectors repriced for two cold SLOADs (4700/2600) |
| monad-bft | `139801fa` | `meritium/chain-id-888-rust` | 0x1004 registration oracle + system-call producer removed from the proposer path (net of `4fd958a6`..`139801fa`); C4 registry read path drops zero-stake validators |

The two sides compute the same schedule in different languages, so the pair is
pinned by `deploy/scripts/check-reward-schedule-consistency.sh` (17 assertions,
run by `check-mainnet-blockers.sh`): payees, amounts, both intervals, all three
chain ids, and the 99:1 / 3 MTC arithmetic. Treat an edit to either side as an
edit to both, in the same pair of commits.

Address history: `deploy/mainnet/system-sender-history.txt`.
History note: `meritium/chain-id-888-rust` was rewritten on 2026-12-04 to drop
the leaked key literal (`706879c` -> `2df6fb6`, tip `c0d2806` -> `cd3ca1a`);
parent-repo gitlinks were remapped in the same rewrite. Pre-rewrite SHAs in older
documents no longer resolve on the remote.
Cross-layer gate: `deploy/scripts/check-system-sender-consistency.sh` (CI job
`system-sender-consistency`). Rotation tool: `deploy/scripts/rotate-system-sender.sh`.

Mirror: `deploy/B1-monad-bft-patches/` must stay byte-identical to this submodule
(`deploy/scripts/sync-b1-mirror.sh --check`, run by `check-mainnet-blockers.sh`).
It drifted from 2026-04 to 2026-12 and by then held the pre-rotation system
sender and the pre-M-10 mainnet fallback; treat any mirror edit as a submodule
edit and refresh with `--write` instead of hand-patching.

### How to verify

```bash
# Check submodule status
git submodule status monad-fork/monad monad-fork/monad-bft

# Collect fork diff snapshot
bash deploy/scripts/collect-fork-diff.sh

# View submodule commit log
git -C monad-fork/monad log --oneline -10
git -C monad-fork/monad-bft log --oneline -10
```

## 5. Upgrade Procedure

### When upstream monad/monad-bft releases a new version

1. **Snapshot current state**:
   ```bash
   bash deploy/scripts/collect-fork-diff.sh reports/audit/pre-upgrade/
   ```

2. **Update submodule pointer**:
   ```bash
   cd monad-fork/monad && git fetch upstream && git merge upstream/main
   # Resolve conflicts in Meritium-patched files
   cd ../..
   ```

3. **Run regression tests**:
   ```bash
   # Rust tests
   cd chain/meritium-node && cargo test --lib --tests
   cd chain/poaw-engine && cargo test --lib

   # Contract tests
   cd contracts && forge test

   # Node integration
   cd ../chain/meritium-node && cargo test --lib --tests
   ```

4. **Update patch manifest**:
   ```bash
   bash deploy/scripts/collect-fork-diff.sh reports/audit/post-upgrade/
   ```

5. **Update this document** with new commit hashes and any patch changes.

## 6. Regression Checklist

| Test | Command | Expected |
|------|---------|----------|
| meritium-node | `cargo test --lib --tests` | 124/124 |
| poaw-engine | `cargo test --lib` | 127/127 |
| chain | `cargo test --manifest-path chain/Cargo.toml` | 70/70 |
| forge | `cd contracts && forge test` | 365/365 |
| SDK | `cd packages/sdk && npm test` | 33/33 |
| Protocol check | `./deploy/scripts/protocol-check.sh` | PASS |
| Anvil smoke | `bash deploy/scripts/anvil-deploy-smoke.sh` | 7/7 |

## 7. History

- **2026-12-01**: Initial patch manifest and provenance documentation.
- **2026-12-04**: M-01 system sender rotation provenance.
- **2026-12-06**: M-11 (C++) + M-12 (Rust) schedule-consistency pair.
- **2026-12-21**: M-13 (0x0101 state reads) + 0x1004 retirement; manifest and regression baselines refreshed.
- **2026-11-14/15**: Fork diff snapshots collected (`reports/audit/*/fork-diff/`).
- **2026-11-25**: B1 patch collection (`deploy/B1-monad-bft-patches/`).
