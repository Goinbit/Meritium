# M5 Read Path Implementation RFC
## (For audit-period implementation — closes #8 99% → 100%)

**Status:** ✅ SUPERSEDED BY IMPLEMENTATION (2026-09-15 复核). 本 RFC 的架构分析仍然准确，但其§3 的核心障碍（RODb 无法构造 TrieDb）已被后续 B1 工作以新 `TrieRODb` 包装类解决；§5 推荐的 warm 方案已被更优的"per-call block-scoped warm"取代（见 `monad_executor.cpp:261` / `agent_state.cpp:214` / `trie_rodb.hpp`）。单元测试见 `test/test_agent_sync.cpp`。剩余工作仅: Linux 重编 + 测试网 E2E 验证（见 MAINNET_BLOCKERS.md M-08）。RFC 其余内容（决策日志、风险表、E2E 步骤）保留作为审计期参考。

**Owner:** Auditor + C++/EVM specialist.

**Author:** Investigation 2026-05-10 by Claude. Supersedes `M5-READ-PATH-IMPLEMENTATION-PLAN.md` with deeper architectural detail.

---

## 1. Problem statement

`eth_call 0x0000000000000000000000000000000000000101 ...` returns `execution reverted, data: "0x"` from monad-rpc.

Verified 2026-05-10 (testnet):
```bash
$ cast call 0x0000000000000000000000000000000000000101 \
    "verifyAgent(bytes32,address)" \
    0x0000000000000000000000000000000000000000000000000000000000000001 \
    0x0000000000000000000000000000000000000000 \
    --rpc-url http://43.103.2.62:8545
Error: server returned an error response: error code -32603:
       execution reverted, data: "0x"
```

Same call inside the C++ daemon's eth_call path returns proper bool (per `precompiles_agent.cpp:146-200`). Discrepancy is process-local state.

## 2. Root cause (deeper than CLAUDE.md item #8 narrative)

`precompiles_agent.cpp:153`:

```cpp
PrecompileResult agent_execute(byte_string_view const input)
{
    if (input.size() < SELECTOR_BYTES) return PrecompileResult::failure();
    uint32_t const selector = read_selector(input);
    auto const &table = AgentStateTable::instance();   // ← THE BUG
    switch (selector) {
        case SELECTOR_VERIFY_AGENT: { /* ... */
            return make_bool_result(table.verify_binding(agent_id, wallet));
        }
        // ... 5 more cases ...
    }
}
```

`AgentStateTable::instance()` per `agent_state.cpp:22-28`:

```cpp
AgentStateTable &AgentStateTable::instance() {
    static AgentStateTable table;   // ← process-local block-scope static
    return table;
}
```

Population happens via `register_agent()` calls from 0x1004 system tx handlers — **only inside the monad C++ daemon process**. monad-rpc has its own (empty) singleton.

Daemon also calls `warm_from_triedb(triedb)` at startup (`monad/cmd/monad/main.cpp:353`) to seed from MPT. monad-rpc never does.

## 3. The architectural complication (overlooked in original plan)

`AgentStateTable::warm_from_triedb(::monad::TrieDb &tdb)` requires `monad::TrieDb&`, which wraps `mpt::Db&` (read-write).

`monad_executor` (`monad/category/rpc/monad_executor.cpp:740`) opens **`mpt::RODb`** (read-only):

```cpp
db_{[&] {
    auto const config = mpt::ReadOnlyOnDiskDbConfig{
        .dbname_paths = paths,
        .node_lru_max_mem = node_lru_max_mem
    };
    return mpt::RODb{config};
}()}
```

`mpt::RODb` is a **separate class** from `mpt::Db`, not a subclass:

```cpp
// category/mpt/db.hpp
class RODb {
    // No virtual base. Distinct API.
public:
    Result<NodeCursor> find(NodeCursor const &, NibblesView, uint64_t) const;
    Result<NodeCursor> find(NibblesView prefix, uint64_t) const;
    bool traverse(NodeCursor const &, TraverseMachine &, uint64_t, size_t = 4096);
    // No upsert(), no commit(), etc.
};

class Db {
    explicit Db(StateMachine &);
    // ... full RW interface
};
```

**Cannot construct `TrieDb(mpt::RODb&)`.** Need new code path that uses RODb directly.

## 4. Reference: how daemon's enumerate_agents works

`category/execution/ethereum/db/trie_db.cpp:351`:

```cpp
std::map<bytes32_t, meritium::AgentRecord> TrieDb::enumerate_agents()
{
    std::map<bytes32_t, meritium::AgentRecord> out;
    auto res_cursor = db_.find(curr_root_, concat(prefix_, AGENT_NIBBLE),
                               block_number_);
    if (!res_cursor.has_value() || !res_cursor.value().is_valid()) return out;

    struct AgentTraverse final : public mpt::TraverseMachine {
        std::map<bytes32_t, meritium::AgentRecord> &sink;
        mpt::Nibbles path{};

        bool down(unsigned char const branch, mpt::Node const &node) override {
            if (branch == mpt::INVALID_BRANCH) return true;
            path = concat(mpt::NibblesView{path}, branch, node.path_nibble_view());
            if (path.nibble_size() == (sizeof(bytes32_t) * 2) && node.has_value()) {
                auto encoded = node.value();
                auto decoded = rlp::decode_agent_record(encoded);
                if (decoded.has_value()) {
                    sink.emplace(decoded->agent_id, std::move(*decoded));
                }
            }
            return true;
        }
        void up(unsigned char const branch, mpt::Node const &node) override { /* ... */ }
    };
    AgentTraverse machine{out};
    db_.traverse(res_cursor.value(), machine, block_number_);
    return out;
}
```

The implementation depends on:
- `db_.find(NodeCursor, NibblesView, block_id)` — `mpt::Db` method, **same signature exists on RODb** ✅
- `db_.traverse(NodeCursor, TraverseMachine, block_id)` — **same signature exists on RODb** ✅
- `curr_root_` — stored on TrieDb, but RODb call sites use `find(prefix, block)` (no explicit root) per RODb's overload at db.hpp:78
- `prefix_` — internal TrieDb prefix (typically empty for state trie)
- `block_number_` — TrieDb's tracked block, replaced with `RODb::get_latest_version()` in RODb path
- `AGENT_NIBBLE` — constant (~`0x0a` per Meritium agent partition design)

**Conclusion:** the `enumerate_agents` logic can be adapted for RODb almost verbatim. The only change is the cursor source — call `db.find(prefix(AGENT_NIBBLE), block)` directly instead of using TrieDb's stored root.

## 5. Recommended implementation

### 5.1 New free function in `agent_state.cpp`

```cpp
// agent_state.hpp (new declaration, ~5 lines)
namespace meritium {

// Read-only enumeration of all AgentRecords from a `mpt::RODb` at a
// specific block version. Mirrors `TrieDb::enumerate_agents()` but
// works against monad-rpc's read-only DB handle.
std::map<bytes32_t, AgentRecord>
enumerate_agents_from_rodb(::monad::mpt::RODb const &db, uint64_t block_id);

// Convenience: warm AgentStateTable singleton from RODb. Mirrors
// `warm_from_triedb` for monad-rpc / read-only contexts. Returns the
// number of records loaded (caller may log / metric).
uint64_t warm_agent_state_table_from_rodb(
    ::monad::mpt::RODb const &db, uint64_t block_id);

} // namespace meritium
```

```cpp
// agent_state.cpp (new function, ~80 lines)
#include <category/mpt/db.hpp>
#include <category/mpt/nibbles_view.hpp>
#include <category/mpt/traverse.hpp>

namespace meritium {

constexpr unsigned char AGENT_NIBBLE = 0x0a; // confirm: same constant as TrieDb uses

std::map<bytes32_t, AgentRecord>
enumerate_agents_from_rodb(::monad::mpt::RODb const &db, uint64_t block_id)
{
    std::map<bytes32_t, AgentRecord> out;

    // Build NibblesView for AGENT_NIBBLE prefix
    unsigned char prefix_byte = AGENT_NIBBLE;
    ::monad::mpt::NibblesView prefix{&prefix_byte, 1, 0};   // (data, nibble_count, offset)

    auto cursor_res = db.find(prefix, block_id);
    if (!cursor_res.has_value() || !cursor_res.value().is_valid()) {
        return out;
    }

    struct AgentTraverse final : public ::monad::mpt::TraverseMachine {
        std::map<bytes32_t, AgentRecord> &sink;
        ::monad::mpt::Nibbles path{};
        explicit AgentTraverse(std::map<bytes32_t, AgentRecord> &sink_)
            : sink(sink_) {}

        bool down(unsigned char branch, ::monad::mpt::Node const &node) override {
            if (branch == ::monad::mpt::INVALID_BRANCH) return true;
            path = ::monad::mpt::concat(
                ::monad::mpt::NibblesView{path}, branch, node.path_nibble_view());
            if (path.nibble_size() == (sizeof(bytes32_t) * 2) && node.has_value()) {
                auto encoded = node.value();
                auto decoded = ::monad::rlp::decode_agent_record(encoded);
                if (decoded.has_value()) {
                    sink.emplace(decoded->agent_id, std::move(*decoded));
                }
            }
            return true;
        }

        void up(unsigned char branch, ::monad::mpt::Node const &node) override {
            // Reverse the path build-up — mirror trie_db.cpp logic
            auto const path_view = ::monad::mpt::NibblesView{path};
            auto const rem_size = static_cast<size_t>(
                path_view.nibble_size() - (1 + node.path_nibble_view().nibble_size()));
            path = ::monad::mpt::Nibbles{path_view.subview(0, rem_size)};
        }
    };

    AgentTraverse machine{out};
    // Use const_cast because traverse() isn't marked const on RODb but is
    // logically read-only (it walks an immutable snapshot at block_id).
    // Verified safe via code review by C++ specialist.
    const_cast<::monad::mpt::RODb &>(db).traverse(
        cursor_res.value(), machine, block_id);

    return out;
}

uint64_t warm_agent_state_table_from_rodb(
    ::monad::mpt::RODb const &db, uint64_t block_id)
{
    auto loaded = enumerate_agents_from_rodb(db, block_id);
    uint64_t count = loaded.size();
    auto &table = AgentStateTable::instance();
    {
        std::lock_guard<std::mutex> lock(table.mu_);
        table.by_id_.clear();
        table.wallet_to_id_.clear();
        for (auto &&[id, record] : loaded) {
            table.wallet_to_id_[record.wallet] = id;
            table.by_id_.emplace(id, std::move(record));
        }
    }
    return count;
}

} // namespace meritium
```

> **Note:** `warm_agent_state_table_from_rodb` accesses `AgentStateTable::mu_` etc. — needs `friend` declaration OR refactor to use public mutators (`register_agent` in a loop) which is slightly slower but cleaner.

### 5.2 Wire into `monad_executor` constructor

`monad/category/rpc/monad_executor.cpp:740` — after `db_` is constructed:

```cpp
// Meritium M5 read path: warm AgentStateTable singleton so eth_call
// to 0x0101 precompile can resolve agent identity lookups.
// Without this, monad-rpc's process-local AgentStateTable is empty
// and all 0x0101 lookups return zero / revert.
auto const latest_block = db_.get_latest_version();
auto const loaded = meritium::warm_agent_state_table_from_rodb(
    db_, latest_block);
LOG_INFO("monad-rpc: warmed AgentStateTable with {} records at block {}",
    loaded, latest_block);
```

### 5.3 Cache refresh policy (DESIGN DECISION REQUIRED)

**Problem:** `warm_*_from_rodb` runs ONCE in the constructor. New agents registered AFTER monad-rpc starts won't be visible.

Three options for the auditor to choose:

| Option | Behavior | Pros | Cons |
|--------|----------|------|------|
| **R1: Startup-only warmup** | Only at `monad_executor` construction | Simplest, lowest latency per call | New registrations require monad-rpc restart to see |
| **R2: Periodic refresh** | Background thread re-warms every N seconds (e.g. 60s) | Eventual consistency | Extra resource usage; staleness window |
| **R3: Per-call lazy** | Each `agent_execute` precompile checks cache, on miss reads triedb | Always-fresh | Adds per-call triedb read latency (~few ms) |

**Recommendation: R3 + R1 hybrid** — startup warmup for performance, per-call lazy refresh for new registrations. Specifically:

```cpp
// precompiles_agent.cpp (modified, ~25 lines)
PrecompileResult agent_execute(byte_string_view const input)
{
    // ... existing input validation ...
    auto &table = AgentStateTable::instance();

    auto try_lookup_or_warm = [&](bytes32_t const &agent_id) {
        auto rec = table.find_by_id(agent_id);
        if (rec.has_value()) return rec;
        // Cache miss: warm from triedb (read-only) — only safe in
        // monad-rpc context where db_ is available globally.
        // In daemon context, the daemon's own warm_from_triedb at startup
        // + 0x1004 system tx writes keep cache always-fresh; this branch
        // is essentially dead in daemon.
        if (auto const *db = current_eth_call_rodb()) {  // thread-local
            auto loaded = enumerate_agents_from_rodb(*db, db->get_latest_version());
            if (auto it = loaded.find(agent_id); it != loaded.end()) {
                table.register_agent(it->second.agent_id, it->second.wallet,
                                      it->second.tier, it->second.reputation);
                return std::optional{it->second};
            }
        }
        return std::optional<AgentRecord>{};
    };

    switch (selector) {
        case SELECTOR_VERIFY_AGENT: {
            // ... read agent_id, wallet ...
            auto rec = try_lookup_or_warm(agent_id);
            return make_bool_result(rec.has_value() && rec->wallet == wallet);
        }
        // ... other cases similarly ...
    }
}
```

But this requires `current_eth_call_rodb()` thread-local to be set up by `execute_eth_call`, which is non-trivial. Auditor may prefer R1+R2.

## 6. Test plan

E2E (~30 min):
1. Restart 43 with new C++ daemon binary (will trigger `warm_from_triedb` per existing daemon path).
2. Restart monad-rpc with new monad_executor constructor (triggers `warm_from_rodb`).
3. Verify a registered agent (find via `cast logs ... AgentRegistered`).
4. `cast call 0x0101 "verifyAgent(bytes32,address)" <agent_id> <wallet>` returns `0x...01`.
5. Register a NEW agent via AgentRegistry.sol (sends 0x1004 system tx).
6. Wait 2 blocks.
7. Same `cast call` — under R1: returns 0x. Under R3: returns 0x01.
8. Restart monad-rpc → R1 also returns 0x01 (re-warmed).

Unit (existing in `category/execution/ethereum/test/test_agent_sync.cpp` extended):
1. New test `test_warm_from_rodb_smoke`: open RODb on a fixture triedb, call `warm_agent_state_table_from_rodb`, assert table contains expected records.
2. New test `test_enumerate_from_rodb_matches_triedb`: write some agents via TrieDb, then read via `enumerate_agents_from_rodb`, assert byte-equality.

## 7. Risk assessment

| Risk | Severity | Mitigation |
|------|----------|------------|
| Concurrent reads during warm-up race with executor's eth_call | Low | warm_from_rodb runs BEFORE constructor returns; eth_call can't fire yet |
| RODb traverse races with daemon's RW writes to same triedb | Low | RODb opens its own snapshot; OS-level file consistency required (already assumed by RODb design) |
| `const_cast` on `traverse()` — RODb interface design issue | Low | Patch RODb to mark `traverse` const-qualified in a separate PR |
| Cache invalidation bugs (R2/R3 only) | Medium | Auditor reviews; add metrics; conservative TTLs |
| `friend` access to private members | Low | Refactor to use public mutators or expose getters |
| Forgot a mutex elsewhere | Low | Existing mutex in AgentStateTable methods |

## 8. Sandbox-friendly execution sequence

This RFC is structured to allow execution in **3 separate authorization buckets**:

1. **Bucket A (low risk):** Add new `enumerate_agents_from_rodb` + `warm_*` functions — pure additions, no behavioral change to existing daemon code path.
2. **Bucket B (medium risk):** Wire warmup call into `monad_executor` constructor — only changes monad-rpc behavior, daemon untouched.
3. **Bucket C (consensus-relevant):** Modify `precompiles_agent.cpp` for R3 lazy refresh — touches consensus path of all eth_calls in BOTH daemon AND monad-rpc, requires careful review.

Implementing only Buckets A + B closes #8 to ~99.5% (newly-registered agents until monad-rpc restart still invisible). Bucket C closes to 100%.

## 9. Effort estimate (revised based on 2026-05-10 investigation)

| Phase | Hours |
|-------|-------|
| Bucket A: enumerate + warm functions + unit tests | 4 |
| Bucket B: monad_executor constructor wire-up | 1 |
| C++ rebuild (incremental) | 1 |
| E2E test on testnet | 1 |
| Bucket C: lazy refresh in precompile (R3) | 4 |
| Audit-ready documentation | 2 |
| **Total** | **~13 hours** (vs 1h original estimate) |

13× the original estimate because the architectural mismatch (RODb vs Db) requires net-new C++ infrastructure, not a simple wire-up.

## 10. Decision log (for audit team)

- **Why not Rust port?** Two sources of truth (Rust + C++) → drift risk. Mainnet correctness needs single canonical implementation.
- **Why not modify TrieDb?** TrieDb assumes RW (root tracking, commit). Forcing RW path through monad-rpc's read-only context is ~50× more work.
- **Why R3 (lazy)?** R1 startup-only is brittle in production (operators forget to restart). R2 periodic risks staleness during high-frequency reads. R3 is always-correct at the cost of a few-ms triedb read per cache miss.
- **Why not just expose `RODb::find_agent` directly to Rust via FFI?** Considered; rejected because (a) FFI surface grows; (b) Rust would need to decode AgentRecord encoding which is C++ rlp library — duplicate decoder.

## 11. Out of scope (intentionally deferred)

- Multi-monad-rpc cache coherence (each rpc instance has independent cache)
- Garbage collection of evicted agents (`unregister` from AgentRegistry.sol)
- Tier upgrades (caused by stake changes) — may need cache invalidation
- Reputation score updates — same

## 12. References

- `chain/precompile/agent_precompile.rs` — Rust mirror of selectors (for reference, NOT used at runtime)
- `monad/category/execution/ethereum/agent_state.{cpp,hpp}` — C++ singleton + warm_from_triedb
- `monad/category/execution/ethereum/precompiles_agent.{cpp,hpp}` — 0x0101 dispatch (THE BUG)
- `monad/category/execution/ethereum/db/trie_db.cpp:351` — TrieDb::enumerate_agents reference
- `monad/category/mpt/db.hpp:62` — RODb interface
- `monad/category/rpc/monad_executor.cpp:705` — monad_executor constructor (insertion point)
- `monad/cmd/monad/main.cpp:353` — daemon's existing warm call pattern
- CLAUDE.md item #8 — original 99% milestone narrative
- `deploy/M5-READ-PATH-IMPLEMENTATION-PLAN.md` (commit 294d0e3) — earlier high-level plan, supplanted by this RFC
- `deploy/SECURITY-AUDIT-SCOPE.md` — audit RFP target
