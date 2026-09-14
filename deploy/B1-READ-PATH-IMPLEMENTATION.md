# B1 Read Path — `eth_call 0x0101` Implementation Plan

> **Status: design + diagnosis complete; implementation deferred.**
> The B1 write path is fully proven on testnet (commits 188823d /
> 4370ee9 / ba62310). The read path (`eth_call 0x0101 verifyAgent`)
> requires a cross-process state-consistency fix described below.
>
> 版本 1.0 · 2026-05-08

---

## 1. Symptom

```bash
cast call 0x0000000000000000000000000000000000000101 \
  "verifyAgent(bytes32,address)(bool)" \
  0x0000000000000000000000000000000000000000000000000000000000000001 \
  0xEF08abD86c983EaD2908663d1115fb8Abe4eF176 \
  --rpc-url http://43.103.2.62:8545
# Error: server returned an error response: error code -32603:
#        execution reverted, data: "0x"
```

`cast call` to the 0x0101 precompile reverts — but raw `eth_call` via
JSON-RPC returns `0x000...000` (32 bytes of zeros). The discrepancy is
ABI decoding: `cast` interprets a 32-byte zero return as
"function with bool return type emitted no data → revert"; raw
`eth_call` shows the underlying zeros.

The precompile is being **invoked**, but it returns `false` for every
query — even though the user successfully registered Agent-1 at
testnet block 9282 and the C++ daemon has been processing 0x1004
system txs since then.

## 2. Root cause: two stacked issues

### 2.1 Stale `/usr/local/lib/libmonad_execution.so`

`monad-rpc` (Rust) handles `eth_call` by routing to `monad-ethcall`
(Rust FFI wrapper) which dynamically links against
`/usr/local/lib/libmonad_execution.so`. On 43 today this file is
timestamped 2026-04-17, predating the Apr 29 `precompiles.cpp` change
that added:

```cpp
// Meritium Agent precompile (M4).
// Always active — Agent identity lookup is a Meritium-native feature,
// not a hard fork.
CASE(0x0101, meritium::agent_gas_cost, meritium::agent_execute);
```

So when the eth_call EVM calls `resolve_precompile<traits>(0x0101)`,
the OLD `.so` returns `std::nullopt`, the EVM treats `0x0101` as a
code-less EOA, and the call reverts.

**Verification on 43**:
```
ldd /root/Meritium/monad-fork/monad-bft/target/release/monad-rpc
# libmonad_execution.so => /usr/local/lib/libmonad_execution.so

ls -la /usr/local/lib/libmonad_execution.so
# -rwxr-xr-x ... 218820824 Apr 17 15:31 /usr/local/lib/libmonad_execution.so

ls -la /root/Meritium/monad-fork/monad/category/execution/ethereum/precompiles.cpp
# -rw-r--r-- ... 6831 Apr 15 05:14 ... (mtime preserved from rsync; actual edit Apr 29)

grep "0x0101" /root/Meritium/monad-fork/monad/category/execution/ethereum/precompiles.cpp
# CASE(0x0101, meritium::agent_gas_cost, meritium::agent_execute);
```

### 2.2 `agent_execute` reads from process-local singleton

Even if the `.so` is rebuilt and 0x0101 precompile registration takes
effect, **the precompile's read path is not cross-process**.

```cpp
// precompiles_agent.cpp
PrecompileResult agent_execute(byte_string_view input) {
    auto const &table = AgentStateTable::instance();   // ← per-process
    switch (selector) {
        case SELECTOR_VERIFY_AGENT:
            return make_bool_result(
                table.verify_binding(agent_id, wallet)
            );
        ...
    }
}
```

`AgentStateTable::instance()` is a function-local static — one
instance per process. Two processes have completely independent
`AgentStateTable` instances:

| Process | What populates its `AgentStateTable` |
|---|---|
| C++ daemon (`cmd/monad`) | 0x1004 system tx execution → `register_agent(...)` writes |
| `monad-rpc` (eth_call EVM) | Nothing — singleton stays empty for the entire process lifetime |

The C++ daemon executes blocks (including 0x1004 txs), so its
singleton accumulates Agent records. But `monad-rpc` runs `eth_call`
in **its own** process, where `agent_execute` reads from an **empty**
singleton, returning `false`/`0` for every lookup.

`AgentStateTable::export_to_commit(commit_builder)` already persists
state to the AGENT_NIBBLE MPT subtree on every block (via
`runloop_monad.cpp:319`), and `warm_from_triedb(triedb)` warms the
singleton at C++ daemon startup. But these hooks only ever run inside
the C++ daemon — `monad-rpc` doesn't call them and doesn't share
memory with the daemon.

## 3. Fix: read from triedb in the precompile

Refactor `agent_execute` to bypass the singleton and read directly
from the AGENT_NIBBLE partition of the storage trie at the eth_call's
target block.

### 3.1 New function signature

```cpp
PrecompileResult agent_execute(
    byte_string_view input,
    monad::TrieDb const &tdb,
    bytes32_t const &block_root        // root at eth_call's `block_id`
);
```

The EVM precompile dispatcher already has access to `TrieDb` (used
for state reads on `SLOAD`); it just needs to thread it through to
the precompile.

### 3.2 New triedb key layout

`AGENT_NIBBLE = 10` (already defined in `db/util.hpp:119`).

For `find_by_id(agent_id)`: key = `<AGENT_NIBBLE><agent_id 32 bytes>`

The C++ side already encodes records this way via
`CommitBuilder::add_agent_state(agents)` (see
`db/commit_builder.cpp:340`). All the reader needs to do is the
mirror operation:

```cpp
std::optional<AgentRecord>
TrieDb::lookup_agent(bytes32_t const &agent_id) const
{
    auto const id_view = mpt::NibblesView{agent_id.bytes};
    auto const value = db_.find(
        curr_root_,
        concat(prefix_, AGENT_NIBBLE, id_view),
        block_number_
    );
    if (!value) return std::nullopt;
    return decode_agent_record_rlp(*value);
}
```

(`decode_agent_record_rlp` already exists in
`category/execution/ethereum/core/rlp/agent_record_rlp.cpp`.)

### 3.3 Wire through to the precompile

Update `agent_execute` to use the new lookup:

```cpp
PrecompileResult agent_execute(
    byte_string_view input,
    monad::TrieDb const &tdb,
    bytes32_t const &block_root
) {
    auto const selector = read_selector(input);
    switch (selector) {
        case SELECTOR_IS_REGISTERED: {
            auto const agent_id = read_bytes32_abi(input, 4);
            auto const rec = tdb.lookup_agent(agent_id);
            return make_bool_result(rec.has_value());
        }
        ...
    }
}
```

### 3.4 EVM dispatch site

The EVM's precompile dispatcher (in
`category/execution/ethereum/precompiles_impl.cpp` or similar) needs
to pass the active state's `TrieDb` reference into `agent_execute`.
The other Meritium precompile entries (`agent_gas_cost`) don't need
state access — only `agent_execute` does.

## 4. Rebuild + redeploy

After the C++ refactor:

```bash
cd /root/Meritium/monad-fork/monad/build
ninja libmonad_execution.so   # ~1 minute incremental

cp /root/Meritium/monad-fork/monad/build/libmonad_execution.so \
   /usr/local/lib/libmonad_execution.so
ldconfig

systemctl restart meritium.service
# (now uses the patched restart.sh which preserves forkpoint —
# chain state including the 0x230183... contract is preserved)
```

## 5. Verification

```bash
# Should now return true (Agent-1 was registered at block 9282)
cast call 0x0000000000000000000000000000000000000101 \
  "isRegistered(bytes32)(bool)" \
  0x0000000000000000000000000000000000000000000000000000000000000001 \
  --rpc-url http://43.103.2.62:8545
# Expected: true

cast call 0x0000000000000000000000000000000000000101 \
  "verifyAgent(bytes32,address)(bool)" \
  0x0000000000000000000000000000000000000000000000000000000000000001 \
  0xEF08abD86c983EaD2908663d1115fb8Abe4eF176 \
  --rpc-url http://43.103.2.62:8545
# Expected: true

cast call 0x0000000000000000000000000000000000000101 \
  "getAgentTier(bytes32)(uint8)" \
  0x0000000000000000000000000000000000000000000000000000000000000001 \
  --rpc-url http://43.103.2.62:8545
# Expected: 1

cast call 0x0000000000000000000000000000000000000101 \
  "getReputation(bytes32)(uint16)" \
  0x0000000000000000000000000000000000000000000000000000000000000001 \
  --rpc-url http://43.103.2.62:8545
# Expected: 100
```

## 6. Effort

| Step | LOC | Hours |
|---|---|---|
| `TrieDb::lookup_agent()` reader | ~30 | 1 |
| `agent_execute` refactor | ~80 | 1 |
| EVM precompile dispatch site (pass TrieDb through) | ~20 | 1 |
| Test fixtures (in-file `test_agent_precompile.cpp`) | ~150 | 2 |
| Rebuild + deploy + smoke test on 43 | — | 1 |
| **Total** | **~280 LOC** | **6 hours** |

## 7. Why the singleton design existed in the first place

The original M5 design (`agent_state.hpp` Apr 15) used the singleton
because:
1. **Simplicity**: in-memory map is trivially fast and correct
2. **MVP path**: `warm_from_triedb` + `export_to_commit` were already
   designed to make singleton ↔ MPT reconciliation straightforward
3. **Within-process consistency**: a single process executing a block
   sees writes immediately, no MPT roundtrip needed

The cross-process gap surfaces only when **read-only RPC processes**
(`monad-rpc`'s eth_call EVM) need to see the same state as the
**writer process** (C++ daemon). Without shared memory, only triedb
provides a consistent view — which is exactly what the AGENT_NIBBLE
partition was designed for.

## 8. Out-of-scope notes

* The new `.so` build at
  `monad-fork/monad-bft/target/release/build/monad-cxx-*/out/build/libmonad_execution.so`
  is built by `monad-cxx`'s build.rs and is **18MB stripped**, vs.
  the canonical 218MB version with debug symbols at
  `/usr/local/lib`. Direct swap caused `monad-rpc` to crash on
  startup — likely missing dynamic symbols that `bindgen` expects.
  The proper rebuild path is:
  - Use the canonical cmake config that produced the original 218MB
    `.so` (look for `add_library(monad_execution SHARED ...)` with
    full symbol export)
  - OR ship debug symbols + run `strip` only after copy, not as
    part of the .so itself
* During this session, the `.so` was successfully reverted from the
  bad swap; chain remains stable (block 21,227+ at write time, Agent-1
  has 12,109 MTC accumulated post-reset).

## 9. Why this is testnet-quality, not a mainnet blocker

The B1 write path is **production-ready**: proposer reads
AgentRegistry.sol storage, emits 0x1004, C++ daemon updates
AgentStateTable + persists to AGENT_NIBBLE MPT. This is the
durability + consensus path.

The read path through `eth_call 0x0101` is a **convenience**: it
lets external tools (cast, Otterscan, Web3.js) verify agent state
via standard Ethereum RPC. Without it, Agent state is queryable via:

* AgentRegistry.sol's storage directly (`eth_getStorageAt` /
  `agents(bytes32)` view function)
* Chain events (`AgentRegistered` log filter)
* AgentDAO contract reading via Solidity `import "agents()"`

So the precompile read path is a UX win, not a chain-correctness
requirement. Ship the chain to mainnet without it; close this in a
follow-up release.

## 10. Mainnet-readiness checklist update

After this fix lands:

```
| 8 | 合约交互测试 | ✅ | M5 全栈 — 写路径 (proposer → 0x1004 →
                       AgentStateTable → MPT) + 读路径 (0x0101 →
                       triedb-backed agent_execute) 在测试网完整
                       验证。 |
```

Until then, leave at 🚧 99% with note: read path requires C++
refactor + .so rebuild, ~6h work, not a mainnet blocker.
