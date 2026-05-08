# B1 — M5 write path + 0x0101 precompile (gap analysis + implementation plan)

> **Status: 70% complete on 43, 30% remaining on Rust BFT side.** The C++
> AgentStateTable + 0x0101 precompile + 0x1004 handler + MPT persistence
> are all implemented and live in the production binary on 43 (built
> 2026-04-30). The break is on the Rust proposer side — nothing emits
> `0x1004 AgentRegistrationCall` system transactions, so the on-chain
> AgentRegistry.sol contract state never propagates into the AGENT_NIBBLE
> MPT partition. Result: the precompile reads from an empty table.
>
> 版本 1.0 · 2026-05-08

---

## 1. Original problem statement (from CLAUDE.md item #8)

> 🚧 Agent 注册/授权/多签单独跑通,但 M5 写路径断链 → 0x0101 预编译返回全 0
> → AgentDAO 二次方投票实际权重=0。B1 修复(~16h)

The above statement is partially obsolete. The C++ side write path was
implemented and committed to the monad submodule between 2026-04-15 and
2026-04-29 (commits including `ce9c4cf B1 M5: AgentStateTable write path
+ persistence hooks`). The remaining gap is narrower than "M5 写路径断链"
implies — see §3 for the exact missing piece.

## 2. What is already implemented

### 2.1 C++ side (production binary on 43, ~600 LOC)

| Component | File | Lines | Status |
|---|---|---|---|
| `AgentStateTable` singleton | `category/execution/ethereum/agent_state.{hpp,cpp}` | 152+204 | ✅ |
| 0x0101 precompile (6 selectors) | `category/execution/ethereum/precompiles_agent.{hpp,cpp}` | 76+221 | ✅ |
| 0x1004 system tx handler | `category/execution/monad/execute_system_transaction.cpp:204-225` | 22 | ✅ |
| 0x1004 validation whitelist | `category/execution/monad/validate_system_transaction.cpp:60-65` | 6 | ✅ |
| MPT integration (AGENT_NIBBLE=10) | `category/execution/ethereum/db/util.hpp:119` | 1 | ✅ |
| `TrieDb::enumerate_agents()` | `category/execution/ethereum/db/trie_db.cpp:351-` | ~50 | ✅ |
| `CommitBuilder::add_agent_state()` | `category/execution/ethereum/db/commit_builder.cpp:340-` | ~25 | ✅ |
| RLP encoding for AgentRecord | `category/execution/ethereum/core/rlp/agent_record_rlp.{hpp,cpp}` | ~80 | ✅ |
| Startup warm-up | `cmd/monad/main.cpp:353` `warm_from_triedb(triedb)` | 1 | ✅ |
| Per-block export | `cmd/monad/runloop_monad.cpp:319` `export_to_commit(builder)` | 1 | ✅ |
| Unit tests | `category/execution/ethereum/test/test_agent_{state,precompile,sync}.cpp` + `db/test/test_trie_db_agent.cpp` | ~600 | ✅ |

**Verification that the running binary contains these symbols**:

```bash
ssh root@43.103.2.62 'nm /root/Meritium/monad-fork/monad/build/cmd/monad \
  | grep AgentStateTable | head -5'
# Output:
# 0x...370bd0 T monad::meritium::AgentStateTable::unregister(bytes32_t)
# 0x...370d20 T monad::meritium::AgentStateTable::register_agent(...)
# 0x...371120 T monad::meritium::AgentStateTable::warm_from_triedb(TrieDb&)
# 0x...370fc0 T monad::meritium::AgentStateTable::export_to_commit(...)
```

The persistence path is fully wired: read at startup → mutate via 0x1004
during block execution → snapshot to MPT in `runloop_monad.cpp` per block
→ block hash includes the AGENT_NIBBLE root. Restart-safe.

### 2.2 0x0101 precompile semantics

The precompile dispatches on a 4-byte selector. All selectors reject if
input is shorter than required.

| Selector | Function | Input | Output | Gas |
|---|---|---|---|---|
| `0x...VERIFY` | `verifyAgent(bytes32 id, address w)` | 4+32+32 | bool | `AGENT_VERIFY_GAS` |
| `0x...GETID` | `getAgentId(address w)` | 4+32 | bytes32 | `AGENT_LOOKUP_GAS` |
| `0x...GETW` | `getWallet(bytes32 id)` | 4+32 | address | `AGENT_LOOKUP_GAS` |
| `0x...REG` | `isRegistered(bytes32 id)` | 4+32 | bool | `AGENT_IS_REGISTERED_GAS` |
| `0x...TIER` | `getAgentTier(bytes32 id)` | 4+32 | uint8 | `AGENT_TIER_GAS` |
| `0x...REP` | `getReputation(bytes32 id)` | 4+32 | uint16 | `AGENT_REPUTATION_GAS` |

Reads are O(log n) on the in-memory `std::map` (the source of truth
during block execution). Persistence happens at block commit; restart
recovery happens at startup.

## 3. The actual gap

**Nothing emits 0x1004 system transactions.**

The `monad-bft/monad-system-calls/src/` directory has three contract
modules — `agent_reward_contract.rs`, `agent_audit_contract.rs`,
`agent_verification_contract.rs` — corresponding to 0x1001 / 0x1002 /
0x1003. There is **no `agent_registration_contract.rs`** for 0x1004. The
proposer-side oracle bundle in `chain/meritium-node/src/lib.rs` has
three traits (`AgentRewardOracle`, `AgentAuditOracle`,
`TaskVerificationOracle`) — there is **no `AgentRegistrationOracle`**.

Concretely the flow that fails:

```
                    ┌─────────────────────────────────────┐
                    │ 1. User sends tx to AgentRegistry.sol│
                    │    .registerAgent(agentId)           │
                    │    [stake = 500 MTC, tier 1]         │
                    └─────────────────┬────────────────────┘
                                      │
                                      ▼
                    ┌─────────────────────────────────────┐
                    │ 2. EVM executes contract             │
                    │    Solidity emits AgentRegistered    │
                    │    event, contract storage updated   │
                    │    (mapping(bytes32 => Agent))       │
                    └─────────────────┬────────────────────┘
                                      │
                                      ▼
              ┌─────────────────────────────────────────────┐
              │ 3. Block commits with the contract storage  │
              │    write in the EVM state trie.             │
              │    BUT: AgentStateTable singleton is empty. │
              │    AGENT_NIBBLE subtree is empty in MPT.    │
              └─────────────────┬───────────────────────────┘
                                │
                                ▼  *** GAP ***
              ┌─────────────────────────────────────────────┐
              │ 4. NO ONE TRANSLATES the AgentRegistered    │
              │    event (or the AgentRegistry storage      │
              │    delta) into a 0x1004 system tx.          │
              └─────────────────┬───────────────────────────┘
                                │
                                ▼
              ┌─────────────────────────────────────────────┐
              │ 5. AgentDAO.castVote() calls 0x0101 to look │
              │    up the voter's tier+reputation.          │
              │    AgentStateTable is empty → returns 0.    │
              │    Quadratic-vote weight = √0 × 0/500 = 0.  │
              └─────────────────────────────────────────────┘
```

So the symptom matches what CLAUDE.md says ("0x0101 returns 0, AgentDAO
weight = 0"), but the cause is **proposer-side emission**, not anything
on the C++ persistence side.

## 4. Recommended fix: oracle pattern (mirrors 0x1001)

Add an `AgentRegistrationOracle` and `agent_registration_contract.rs`
that mirror the existing reward/audit/verification triple. Each block,
the proposer:

1. Reads AgentRegistry.sol contract storage (similar to how
   `MeritiumValidatorOracle` reads `ValidatorRegistry` storage in
   `chain/meritium-node/src/validator_registry.rs`).
2. Computes the delta vs. the AGENT_NIBBLE MPT root from the parent
   block (or vs. an in-memory shadow of the previous block's snapshot).
3. For each new/updated/removed agent, emits one 0x1004
   `AgentRegistrationCall` system tx.
4. Validators re-derive the same set of system txs from contract storage
   and refuse to commit a proposal whose 0x1004 set doesn't match.

### 4.1 Why oracle pattern, not direct EVM hook

| Approach | Pros | Cons |
|---|---|---|
| **A. Oracle (recommended)** | Mirrors 0x1001 (already in production). No EVM core changes. Validator agreement enforced via `validate_system_transaction`. | Two sources of truth (contract storage + AGENT_NIBBLE) until fully reconciled. |
| **B. Direct EVM call hook** | Single source of truth. Atomic with user tx. | Tight coupling between EVM and AgentStateTable. Must add custom path for AgentRegistry.sol address. Higher risk of consensus bug. |
| **C. Storage-aware precompile** | No write path needed; 0x0101 reads contract storage directly. | High gas (full SLOAD per query). No MPT-level caching benefit. Defeats the AGENT_NIBBLE design. |

Option A is the lowest-risk path to mainnet because it (a) reuses the
exact pattern already battle-tested in Phase A's 0x1001 reward flow and
(b) leaves the contract layer (AgentRegistry.sol) as the only place
users interact, with the chain layer reflecting that state into the
precompile-readable singleton.

### 4.2 Source of truth choice

We let **AgentRegistry.sol contract storage be authoritative**.
AgentStateTable is the precompile-readable cache that mirrors it. This
matches how validators handle ValidatorRegistry → BFT validator set in
the C4 design (`deploy/C4-VALIDATOR-REGISTRY-DESIGN.md`).

The existing AgentRegistry.sol must expose enough storage layout for
the oracle to read deterministically — see §5 below.

## 5. Concrete implementation plan

### Phase 5.1 — Solidity: expose AgentRegistry storage

**File**: `contracts/src/AgentRegistry.sol`

Required storage layout (must match what the oracle decodes):

```solidity
contract AgentRegistry {
    struct Agent {
        bytes32 agentId;       // slot N+0
        address wallet;        // slot N+1 (lower 20 bytes)
        uint8 tier;            // slot N+1 (byte 20)
        uint16 reputation;     // slot N+1 (bytes 21-22)
        uint64 registeredAt;   // slot N+1 (bytes 23-30)  — packed in 32B
    }

    mapping(bytes32 => Agent) public agents;     // slot 0
    bytes32[] public agentIds;                   // slot 1
    uint256 public nextEpochSnapshot;            // slot 2
    address public slashManager;                 // slot 3
}
```

The oracle decodes:
* `agentIds.length` → array dynamic length at slot 1
* `agentIds[i]` → `keccak256(slot=1) + i` for i in [0, length)
* `agents[agentIds[i]]` → `keccak256(agentIds[i] || slot=0) + offset`

This mirrors the storage decoder in `validator_registry.rs:200-300`.

### Phase 5.2 — Rust: AgentRegistrationCall system transaction

**New file**: `monad-fork/monad-bft/monad-system-calls/src/agent_registration_contract.rs`
(~250 LOC, mirror of `agent_reward_contract.rs`)

```rust
pub struct AgentRegistrationEntry {
    pub agent_id: B256,
    pub wallet: Address,
    pub tier: u8,           // 0..=4
    pub reputation: u16,    // 0..=500
}

pub(crate) enum AgentRegistrationCall {
    Register(AgentRegistrationEntry),
    Update(AgentRegistrationEntry),     // same calldata, different selector
    Unregister { agent_id: B256 },
}

impl AgentRegistrationCall {
    pub const AGENT_REGISTRATION_CONTRACT_ADDRESS: Address =
        Address::new(hex!("0x0000000000000000000000000000000000001004"));

    // keccak256("syscallAgentRegister(bytes32,address,uint8,uint16)")[0..4]
    pub const AGENT_REGISTER_SELECTOR: FixedBytes<4> = FixedBytes::new(/* TBD */);
    pub const AGENT_UPDATE_SELECTOR:   FixedBytes<4> = FixedBytes::new(/* TBD */);
    pub const AGENT_UNREGISTER_SELECTOR: FixedBytes<4> = FixedBytes::new(/* TBD */);

    pub fn as_legacy_transaction(&self, chain_id: u64, nonce: u64) -> TxLegacy { ... }
    pub fn validate_system_transaction_input(&self, system_txn: &ValidatedTx)
        -> Result<(), SystemTransactionError> { ... }
}
```

Selectors generated by `cast keccak '<sig>'`. Calldata layout matches
the existing C++ handler at `execute_system_transaction.cpp:204-225`:

```
bytes 0-3:    selector
bytes 4-35:   agent_id (bytes32)
bytes 36-67:  wallet (address, last 20 bytes)
bytes 68-99:  tier (uint8 in last byte)
bytes 100-131: reputation (uint16 in last 2 bytes)
```

Total: 132 bytes (matches `tx_.data.size() >= 132` guard).

**File update**: `monad-fork/monad-bft/monad-system-calls/src/lib.rs`

Add:
```rust
pub mod agent_registration_contract;
pub use agent_registration_contract::{
    AgentRegistrationCall, AgentRegistrationEntry, AgentRegistrationTransaction,
};
```

**File update**: `monad-fork/monad-bft/monad-system-calls/src/validator.rs`

`validate_system_transactions_input` already separates Meritium txs from
staking. Add 0x1004 to the meritium-tx switch — should accept any
proposer-emitted 0x1004 tx whose calldata matches a current
AgentRegistry storage entry (i.e., re-derive the expected set on the
validator side).

### Phase 5.3 — Rust: AgentRegistrationOracle trait

**File update**: `chain/meritium-node/src/lib.rs`

Add a new trait + Noop impl following the existing pattern (see
`AgentRewardOracle` at line 75, `AgentAuditOracle` at line 341,
`TaskVerificationOracle` at line 505):

```rust
pub trait AgentRegistrationOracle: Send + Sync {
    fn registrations_for_block(
        &self,
        proposed_seq_num: SeqNum,
        proposed_epoch: Epoch,
        block_author: NodeId<CertificateSignaturePubKey<...>>,
    ) -> Vec<AgentRegistrationEntry>;
}

pub struct NoopAgentRegistrationOracle;
impl AgentRegistrationOracle for NoopAgentRegistrationOracle {
    fn registrations_for_block(...) -> Vec<AgentRegistrationEntry> { Vec::new() }
}

pub struct StaticAgentRegistrationOracle { entries: Vec<AgentRegistrationEntry> }
// (for tests + bootstrap)
```

### Phase 5.4 — Rust: ContractAgentRegistrationOracle (the live one)

**New file**: `chain/meritium-node/src/agent_registration_oracle.rs`
(~400 LOC, mirror of `chain/meritium-node/src/validator_registry.rs`)

```rust
pub struct ContractAgentRegistrationOracle {
    registry_address: Address,
    storage: Arc<dyn StorageReader>,  // reuse trait from validator_registry.rs
    last_known_root: Mutex<B256>,     // shadow of last AGENT_NIBBLE root
}

impl AgentRegistrationOracle for ContractAgentRegistrationOracle {
    fn registrations_for_block(...) -> Vec<AgentRegistrationEntry> {
        let current = read_full_registry(&*self.storage, self.registry_address)?;
        let prev = self.last_known_root.lock().unwrap();
        let delta = compute_delta(prev, &current);
        *self.last_known_root.lock().unwrap() = compute_root(&current);
        delta.into_iter().map(|d| match d {
            Delta::New(rec)    => AgentRegistrationEntry::register(rec),
            Delta::Update(rec) => AgentRegistrationEntry::update(rec),
            Delta::Remove(id)  => AgentRegistrationEntry::unregister(id),
        }).collect()
    }
}
```

Key implementation details:
* Reuse the `StorageReader` trait + EVM storage decode helpers from
  `validator_registry.rs` (mapping_slot, dynamic-array data slot,
  packed-word u128/u64 splits).
* Store `last_known_root` as a Mutex to avoid storage re-reads when no
  registration changed (most blocks). On startup, seed it from the
  AGENT_NIBBLE root reported by C++ via a future
  `monad-triedb` Rust FFI call (out of scope for this PR — fall back to
  `B256::ZERO` for v1, accept that the first proposer-block after
  restart will re-emit all current registrations as 0x1004 txs; the C++
  handler is idempotent for re-registration of identical records).

### Phase 5.5 — Wire bundle through txpool

**File update**: `chain/meritium-node/src/node_bundle.rs`

Add a 4th field to `MeritiumOracleBundle`:

```rust
pub struct MeritiumOracleBundle {
    pub rewards:       Arc<dyn AgentRewardOracle>,
    pub audits:        Arc<dyn AgentAuditOracle>,
    pub verifications: Arc<dyn TaskVerificationOracle>,
    pub registrations: Arc<dyn AgentRegistrationOracle>,   // NEW
}
```

`build_oracle_bundle` constructs `Noop` if the relevant flag is
disabled, `Contract*Oracle` if `meritium.registrations_enabled = true`
and `meritium.agent_registry_address` is set in node TOML.

**File update**: `monad-fork/monad-bft/monad-eth-txpool/src/pool/mod.rs`

`generate_system_transactions_with_meritium_bundle` already takes 3
oracle iterators (line ~604). Add a 4th iterator for registrations.

**File update**: `monad-fork/monad-bft/monad-system-calls/src/lib.rs`

`generate_system_transactions_with_meritium_bundle` signature needs an
additional `registrations: impl Iterator<Item = AgentRegistrationEntry>`
parameter.

### Phase 5.6 — Tests

#### 5.6.1 Unit tests in `chain/meritium-node/src/lib.rs`
* `noop_registration_oracle_returns_empty()`
* `static_registration_oracle_returns_provided_entries()`

#### 5.6.2 Storage-decoding integration tests
* `chain/meritium-node/tests/agent_registration_oracle_test.rs`
  (mirror `tests/validator_registry_test.rs` shape, using
  `MockStorageReader` to feed synthetic AgentRegistry storage)

#### 5.6.3 End-to-end test on testnet
1. Deploy AgentRegistry.sol to testnet at known address.
2. Set `[meritium] registrations_enabled = true, agent_registry_address = "0x..."`
   in node TOML on 43.
3. Restart `meritium-node` binary.
4. From a funded wallet, call `AgentRegistry.registerAgent(agent_id_1)`
   with 500 MTC stake.
5. Wait 2 blocks.
6. Query `0x0101` precompile via `eth_call`:
   ```bash
   cast call 0x0000000000000000000000000000000000000101 \
     "verifyAgent(bytes32,address)" \
     0x<agent_id_1> 0x<wallet>
   # Expected: 0x...01 (true)
   ```
7. Restart node.
8. Query `0x0101` again — must still return true (warm_from_triedb
   recovered the AGENT_NIBBLE subtree from MPT).
9. Confirm AgentDAO.castVote at this point gives non-zero weight.

## 6. Effort estimate (revised down from 16h)

| Phase | LOC | Hours | Risk |
|---|---|---|---|
| 5.1 — AgentRegistry storage layout | ~50 | 1 | Low |
| 5.2 — `agent_registration_contract.rs` | ~250 | 3 | Low (mirror exists) |
| 5.3 — `AgentRegistrationOracle` trait + Noop | ~50 | 0.5 | Trivial |
| 5.4 — `ContractAgentRegistrationOracle` | ~400 | 4 | Medium (storage decode) |
| 5.5 — Wire through bundle/txpool/system_calls | ~80 | 2 | Low |
| 5.6 — Tests | ~300 | 3 | Low |
| 5.6.3 — Testnet E2E + binary rebuild | — | 2 | Medium (rebuild on 43) |
| **Total** | **~1,130** | **15.5** | — |

Roughly aligned with original 16h estimate, but 70% of that is
**Rust-side, not C++-side**. The C++ side (which carries highest risk
due to MPT touching) is already done.

## 7. Pre-implementation checklist

- [ ] AgentRegistry.sol deployed on testnet with above storage layout
- [ ] `monad-system-calls` builds clean on 43 (it does today)
- [ ] B5 binary rebuild infrastructure ready (`libtriedb_driver.a` issue
      resolved — currently blocks redeploys)
- [ ] Have a funded test wallet on 43 with > 500 MTC
- [ ] Decide selector hex values (`cast keccak ...`)

## 8. Apply order (when ready)

```bash
# 1. Solidity layout (no chain restart needed)
cd contracts && forge build && forge script DeployAgentRegistry --broadcast

# 2. Rust changes — apply in dependency order
# 2a. system-calls crate (leaf)
ssh root@43.103.2.62 'cd /root/Meritium/monad-fork/monad-bft/monad-system-calls && cargo build'

# 2b. meritium-node lib (depends on system-calls types)
ssh root@43.103.2.62 'cd /root/Meritium/chain/meritium-node && cargo build --lib'

# 2c. monad-eth-txpool (depends on bundle)
ssh root@43.103.2.62 'cd /root/Meritium/monad-fork/monad-bft && cargo build -p monad-eth-txpool'

# 2d. monad-node binary (the deployable)
ssh root@43.103.2.62 'cd /root/Meritium/monad-fork/monad-bft && \
  PATH=/root/.cargo/bin:$PATH \
  CARGO_PROFILE_RELEASE_DEBUG=false \
  CARGO_PROFILE_RELEASE_LTO=off \
  CARGO_PROFILE_RELEASE_CODEGEN_UNITS=16 \
  cargo build --release -p monad-node -j 2'

# 3. Update node TOML, restart, run E2E test
```

## 9. Rollback (if registrations break consensus)

```toml
# /root/devnet/validator-1/config/node.toml
[meritium]
registrations_enabled = false   # disables ContractAgentRegistrationOracle
                                # falls back to NoopAgentRegistrationOracle
                                # → no 0x1004 emission → identical to pre-B1
```

`systemctl restart meritium.service`. C++ side is unaffected — the
0x1004 handler stays in the binary, just sees no traffic.

## 10. Out-of-scope for B1

* AgentRegistry.sol upgrade path (proxy pattern) — defer to post-mainnet
* Reputation/tier mutation flows (only registration covered here)
* Slash → 0x1004 unregister wiring (separate `SlashManager` integration)
* AgentDAO contract integration tests — covered separately by C-track
* `monad-triedb` FFI to read AGENT_NIBBLE root from Rust — v2

## 11. Mapping back to mainnet checklist

After B1 lands, CLAUDE.md item #8 transitions:

```
| 8 | 合约交互测试 | 🚧 → ✅ | M5 写路径接通,0x0101 precompile 链上读取
                              生效。AgentDAO 二次方投票实际权重
                              = √质押 × 声誉/500。 |
```

This brings on-chain-observable mainnet readiness from 9/16 → 10/16.

---

*End of B1 implementation plan.*
