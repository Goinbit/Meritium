# C4 Phase 4.1 option B — design + AsyncIO blocker

> **Status: code skeleton landed but inactive; activation requires
> ~2h trait/adapter refactor to dodge the triedb AsyncIO per-thread
> singleton.** This doc captures the diagnosis, the partial work
> already shipped, and the remaining design choices for a follow-up
> session.
>
> 版本 1.0 · 2026-05-09

---

## 1. Goal

Replace Phase 4.1 option A (boot-time validators.toml fallback in
`TriedbReader::read_valset_at_block`) with a live read from the
on-chain `ValidatorRegistry.sol` contract via
`MeritiumValidatorOracle`. Mainnet correctness depends on this:
without it, BFT trusts validators.toml as the source of truth, which
means stake updates and registrations through the contract never
take effect.

## 2. Code shipped this session (inactive)

Six surface changes, all behind `validator_registry_address` in
`node.toml [meritium]`. With the field absent (current production
state), the new code paths are dead.

### 2.1 `monad-triedb-utils/src/lib.rs`

Added a public `ValsetFn` type alias:

```rust
pub type ValsetFn = Arc<
    dyn Fn(Epoch) -> Option<Vec<(monad_secp::PubKey, BlsPubKey, Stake)>>
        + Send + Sync,
>;
```

`TriedbReader` gains an optional `valset_fn: Option<ValsetFn>` field.
New constructor `try_new_with_meritium(triedb_path, fallback,
valset_fn)` is a superset of `try_new_with_fallback`.

`read_valset_at_block` now does a 3-tier resolution:

1. If `valset_fn` set, call it. `Some(non-empty)` → return.
2. Else: triedb FFI (existing path).
3. If FFI returns None or empty: `testnet_fallback_valset` (Phase 4.1
   option A).

### 2.2 `monad-node/src/main.rs`

> **实施更正（2026-12-08）**：本节原计划的 `secp_pubkey_lookup`（用
> validators.toml 把链上 32 字节 node_id 补回 33 字节）**已废弃**，原因有两个：
> 一是主网不能读本地文件来补链上数据；二是补回来的那个 bit 无法从本地配置
> 推出。实际做法是把链上字段改成完整 33 字节（见
> `deploy/C4-VALIDATOR-REGISTRY-DESIGN.md` §0），于是不再需要查找表。
> 实际接线：`monad-node/src/meritium_valset.rs::registry_valset_fn()`。
>
> 以下为原始设计，保留以便对照。

* Builds `secp_pubkey_lookup: HashMap<[u8; 32], monad_secp::PubKey>`
  from validators.toml at boot — recovers full secp pubkey from the
  on-chain ValidatorRegistry's prefix-stripped 32-byte node_id.
* If `[meritium] validator_registry_address` is set, parses + creates:
  - `Arc<TriedbStorageReader>` (B1's MPT-backed StorageReader)
  - `Arc<MeritiumValidatorOracle>` wrapping the storage reader
  - `ValsetFn` closure that calls `oracle.validator_set_at_epoch(N)`,
    converts entries via `secp_pubkey_lookup` + `BlsPubKey::from_bytes`,
    returns `Option<Vec<(secp, bls, stake)>>`
* Feeds either `try_new_with_meritium` or `try_new_with_fallback`
  to the StateBackendThreadClient closure.

### 2.3 `monad-node-config/src/meritium.rs`

`MeritiumConfig` adds `validator_registry_address: Option<String>`.
`validate()` checks 40-char hex when set (mirroring
`agent_registry_address` validation logic).

### 2.4 `monad-node/Cargo.toml`

`alloy-primitives = { workspace = true }` added (needed for `Address`
parsing inside the closure).

## 3. The AsyncIO blocker

When `validator_registry_address` was added to `node.toml` and the
binary restarted, monad-node aborted at startup:

```
monad-node: /root/Meritium/monad-fork/monad/category/async/io.cpp:173:
            monad::async::AsyncIO::AsyncIO(monad::async::storage_pool&,
                                            monad::io::Buffers&):
            Assertion 'ts.instance == nullptr' failed.
assertion failure message: currently cannot create more than one
                            AsyncIO per thread at a time
```

Stack trace:
* `monad_triedb::TriedbHandle::try_new` calls C++ `triedb_open`
* Which calls `monad::mpt::Db::Db` (`db.cpp:119`)
* Which constructs `AsyncIO` for the calling thread
* AsyncIO has a thread-local singleton invariant: at most one
  instance per thread

**What hit the assertion**: monad-node's main thread already has the
state-backend's `TriedbReader` AsyncIO instance attached. The new
code in main.rs additionally calls
`TriedbStorageReader::open(&triedb_path)` on the same main thread
(while building the `valset_fn` closure), which tries to construct a
second AsyncIO → trips the assertion → abort.

The state-backend `TriedbReader` actually runs on a dedicated thread
inside `StateBackendThreadClient`, but the construction in the
closure happens at boot on main thread. The `TriedbStorageReader::open`
call itself is what triggers the second AsyncIO allocation on main.

## 4. Path forward (~2h refactor)

The clean fix: **don't open a second triedb handle**. Instead, share
the existing `TriedbHandle` already inside `TriedbReader` with the
valset_fn closure.

### 4.1 New shape for `ValsetFn`

```rust
pub type ValsetFn = Arc<
    dyn Fn(&dyn ValsetTriedbAccess, Epoch)
        -> Option<Vec<(monad_secp::PubKey, BlsPubKey, Stake)>>
        + Send + Sync,
>;

/// Thin trait that monad-triedb-utils exports so closures
/// (defined in monad-node) can read storage via the shared handle
/// without creating a second AsyncIO instance.
pub trait ValsetTriedbAccess: Send + Sync {
    fn read_storage_slot(
        &self,
        block_num: SeqNum,
        address: [u8; 20],
        slot: [u8; 32],
    ) -> Option<[u8; 32]>;
}

impl ValsetTriedbAccess for TriedbReader { ... }
```

`TriedbReader::read_valset_at_block` passes `self` (as `&dyn
ValsetTriedbAccess`) to the closure.

### 4.2 Inline adapter in monad-node

Inside the valset_fn closure, build a `meritium_node::validator_registry::StorageReader` adapter that
delegates to the `&dyn ValsetTriedbAccess`:

```rust
struct AccessAdapter<'a> {
    access: &'a dyn ValsetTriedbAccess,
    block_num: SeqNum,
}
impl StorageReader for AccessAdapter<'_> {
    fn read_storage_slot(&self, address, slot) -> Result<B256, _> {
        self.access
            .read_storage_slot(self.block_num, address.0, slot.0)
            .map(B256::from)
            .ok_or(...)
    }
}
```

`MeritiumValidatorOracle::new(addr, Arc<AccessAdapter>)` — but wait,
`Arc<dyn StorageReader>` can't hold a `&'a` reference. Need to
either:
* Make `AccessAdapter` `'static` by Arc-ing the Triedb access (so
  `Arc<dyn ValsetTriedbAccess>` with internal Arc to TriedbHandle's
  Arc<...>)
* OR change `MeritiumValidatorOracle` to take `&dyn StorageReader`
  per call instead of holding it in an Arc field.

The second is simpler. Refactor signature:

```rust
impl MeritiumValidatorOracle {
    pub fn validator_set_at_epoch(
        &self,
        storage: &dyn StorageReader,
        current_epoch: u64,
    ) -> Result<Vec<ValidatorEntry>, ValidatorOracleError> { ... }
}
```

This makes the oracle stateless w.r.t. storage and lets the closure
stitch storage at call time.

### 4.3 Add `read_storage_slot` to `TriedbReader`

Use the existing private `self.handle: TriedbHandle` to issue the
read. The handle already exposes `read(key, nibble_count, block_id)`.
Build the EVM storage trie key via `monad_triedb_utils::key::create_triedb_key(version, KeyInput::Storage(addr, slot))` (already exists).
Decode via `rlp_decode_storage_slot` (already exists in
`monad-triedb-utils/src/decode.rs`).

This is identical to what `TriedbStorageReader::read_storage_slot`
does internally, just sourced from the shared handle.

### 4.4 Estimated effort

| Task | LOC | Hours |
|---|---|---|
| `ValsetTriedbAccess` trait + `TriedbReader::read_storage_slot` impl | ~40 | 0.75 |
| `MeritiumValidatorOracle` API: take `&dyn StorageReader` per call | ~30 | 0.5 |
| Update closures in main.rs + drop `TriedbStorageReader::open` | ~50 | 0.5 |
| Compile fixes + smoke test | — | 0.25 |
| **Total** | **~120** | **2** |

## 5. Why this isn't urgent

Phase 4.1 option A (the boot-time toml fallback) is currently in
production on testnet at block 190,448+ and has survived multiple
restarts. The chain produces blocks at 2.5/sec and routes Phase A
rewards correctly. For testnet validation purposes, option A is
sufficient.

Mainnet correctness DOES require option B (or a similar live oracle
read). Mainnet timeline (Sept 2026 audit, Dec 2026 launch) leaves
plenty of room to land this refactor. It's tracked in the mainnet
checklist as a Phase 4.7-blocker stretch goal.

## 6. Inactive code state

After this session, the new `ValsetFn`/`try_new_with_meritium` API,
validator_registry_address config field, and the closure-construction
in main.rs are all in the binary but ONLY fire when
`[meritium] validator_registry_address = "0x..."` is set in
node.toml. With the field unset (current testnet state), behavior
is byte-identical to Phase 4.1 option A — TriedbReader uses the
fallback path, valset_fn is None.

This keeps the testnet stable while the deeper refactor is
designed. To activate, follow-up session needs to:

1. Implement §4.1-§4.3 above
2. Set `validator_registry_address = "0xf99b129B2732753fD158eE60Ca622448d46Bd10b"`
   in `/root/devnet/validator-1/config/node.toml`
3. Rebuild + restart
4. Verify chain boots without AsyncIO assertion
5. Watch valset_fn fire at next epoch boundary (50K blocks ≈ 5.5h)
   — log line "valset sourced from C4 oracle (option B)"
