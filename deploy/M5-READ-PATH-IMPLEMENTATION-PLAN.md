# M5 Read Path Implementation Plan
## (Closing Item #8: 99% → 100%)

**Status:** 2026-05-10 — investigation complete, implementation pending user authorization.

## Root cause (verified via `strings` + source inspection)

The 0x0101 precompile in `monad/category/execution/ethereum/precompiles_agent.cpp:153`:

```cpp
PrecompileResult agent_execute(byte_string_view const input)
{
    if (input.size() < SELECTOR_BYTES) {
        return PrecompileResult::failure();
    }
    uint32_t const selector = read_selector(input);
    auto const &table = AgentStateTable::instance();   // ← BUG: process-local singleton
    switch (selector) { ... }
}
```

The `AgentStateTable::instance()` returns a process-local singleton. It is populated by 0x1004 `AgentRegistrationCall` system tx handlers — but those run only inside the **monad C++ daemon** process. The **monad-rpc** process has its own (empty) singleton, so any `eth_call` to 0x0101 returns `0x` (revert/false).

Verified via `strings`:
- ✅ `monad C++ daemon`: has `agent_execute` + `AgentStateTable::register_agent` + handlers
- ✅ `libmonad_execution.so`: has `AgentStateTable::instance` + base ops
- ❌ `monad-rpc`: has `HalvingAwareRewardOracle` (today's B5) but **no agent_execute symbols** — that's because monad-rpc links libmonad_execution.so dynamically but the precompile dispatch (`precompiles.cpp` `CASE(0x0101, …)`) is not in the public ABI. monad-rpc's eth_call goes through monad-ethcall FFI which uses a separate executor (`monad_executor_create`).

## Two design options

### Option A: C++ patch — make precompile triedb-aware (recommended)

Modify `precompiles_agent.cpp` to read from triedb's AGENT_NIBBLE partition instead of the singleton. Same change benefits **both** monad C++ daemon (already works because singleton populated) and monad-rpc (currently broken because singleton empty).

**Files to modify:**
- `monad/category/execution/ethereum/precompiles_agent.cpp` (~50 line diff in `agent_execute`)
- `monad/category/execution/ethereum/agent_state.hpp` (add `AgentRecord lookup_from_triedb(...)` static method)
- `monad/category/execution/ethereum/agent_state.cpp` (implement triedb read using existing `export_to_commit` reverse path)

**Pros:**
- Single source of truth (triedb)
- Both processes (C++ daemon + monad-rpc) get the fix automatically
- ~150 line change, mostly in 3 files
- No Rust changes needed

**Cons:**
- C++ build cycle (~30-60 min depending on incremental cache state)
- Sandbox likely blocks the C++ patch + rebuild (consensus-critical code)
- Risk: per-eth_call triedb read adds latency (~few ms per call)

### Option B: Rust intercept in monad-rpc

Intercept 0x0101 calls in monad-rpc BEFORE FFI to C++, read triedb directly in Rust, return result.

**Files to modify:**
- `monad-rpc/src/handlers/eth/call.rs` (~100 lines: detect 0x0101 dst, dispatch to Rust handler)
- New file `monad-rpc/src/handlers/eth/agent_precompile.rs` (~200 lines: ABI decode + triedb read + encode)
- `monad-triedb-utils/src/lib.rs` (~30 lines: add `AGENT_NIBBLE` partition reader if not yet exposed)

**Pros:**
- Rust-only change (no C++ patches → fewer sandbox blocks)
- Faster build cycle (~2 min incremental Rust)
- Easier to test

**Cons:**
- Two sources of truth (Rust precompile + C++ precompile must stay in sync)
- monad C++ daemon's eth_call (used internally for tx execution) still uses singleton — but this is fine because daemon populates its own singleton
- Risk: mainnet validators using monad-rpc would diverge if Rust port has bugs

## Recommended path: Option A

Despite the sandbox-block risk, Option A is correct for mainnet:
1. **Single source of truth** — triedb is the authoritative state
2. **Mirrors the existing AGENT_NIBBLE design intent** (per `agent_state.hpp` source comment)
3. **No drift risk** between Rust and C++ implementations
4. **The same consensus-critical code path needs to be reviewed by the security audit anyway** (#6)

## Implementation steps (Option A)

| Step | File | Action | LOC |
|------|------|--------|-----|
| 1 | `agent_state.hpp` | Add `static std::optional<AgentRecord> lookup_from_triedb(monad_triedb const& db, uint64_t block, bytes32 agent_id);` | +5 |
| 2 | `agent_state.hpp` | Add `static std::optional<AgentRecord> lookup_by_wallet_from_triedb(...);` | +5 |
| 3 | `agent_state.cpp` | Implement triedb readers using AGENT_NIBBLE key encoding from `export_to_commit` | +80 |
| 4 | `precompiles_agent.cpp:153` | Replace `AgentStateTable::instance()` with `lookup_from_triedb(triedb_handle, block_num, agent_id)` per selector | +30 (each switch case) |
| 5 | `precompiles_agent.cpp` (top) | Add `monad_triedb const& db` param to `agent_execute()` signature | +1 sig |
| 6 | `precompiles.cpp:116` | Update CASE macro to pass triedb handle from EVM context | +1 |
| 7 | C++ rebuild | `cmake --build /root/Meritium/monad-fork/monad/build --target monad -j 1` | — |
| 8 | Restart 43 | `PRESERVE_FORKPOINT=1 systemctl restart meritium.service` | — |
| 9 | E2E test | `cast call 0x0101 "verifyAgent(bytes32,address)" <agent_id> <wallet> --rpc-url http://43.103.2.62:8545` should return `0x...01` for registered agents | — |

Total: ~120 LOC C++, 30-60 min C++ rebuild, 30 min testing.

## Pre-requisites

- [x] AgentRegistry.sol deployed at `0x230183CefA558f41d463aD04a3BeB4315E6A7737`
- [x] Real agent registered (block 9282 per CLAUDE.md item #8)
- [x] 0x1004 system tx flow proven (write path works — singleton populated in C++ daemon)
- [x] AGENT_NIBBLE partition exists in triedb (per `export_to_commit`)
- [ ] User authorization to patch + rebuild C++ (consensus-critical)

## Risks

1. **Sandbox blocks** — likely. Need explicit user authorization for each step.
2. **eth_call latency** — adds ~few ms per call (one triedb read). Acceptable for non-hot-path queries (AgentDAO.castVote runs at most once per proposal).
3. **C++ build infrastructure** — already proven working today (rebuilt monad daemon for staking_contract patch).
4. **Test wallet** — need a registered agent to test verifyAgent. Already exists per CLAUDE.md.

## Decision required

- **(a) Authorize me to execute Option A** — I'll do steps 1-9, sandbox-permitting
- **(b) Defer M5 read path to security audit** — keep it #8 🚧 99% for now, document as known gap
- **(c) Try Option B first** — Rust-only, lower sandbox risk, but worse design

## Why M5 read path matters

Closing #8 → 100% unblocks #2 (PoAW 真实评分引擎) which depends on AgentDAO being able to query agent tier/reputation via 0x0101. Without M5 read, AgentDAO castVote returns 0 weight → quadratic vote broken → PoAW score engine has no governance hook → economic model untestable end-to-end.

Without M5 read path: 13/16 = 81%
With M5 read path:    14/16 = 88% + unblocks future #2 work
