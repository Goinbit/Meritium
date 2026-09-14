# B1 Phase 5.2 / 5.5 — monad-bft submodule patches

The B1 implementation requires changes inside the `monad-fork/monad-bft`
git submodule. Because the submodule's authoritative copy lives at
[Goinbit/monad-bft](https://github.com/Goinbit/monad), and is not
checked out in every Meritium worktree, we mirror the changed source
files here so the parent Meritium repo always carries a recoverable
copy.

## Files

| Source path on 43 | Mirror here | Phase |
|---|---|---|
| `monad-fork/monad-bft/monad-system-calls/src/agent_registration_contract.rs` (NEW) | `monad-system-calls/src/agent_registration_contract.rs` | 5.2 |
| `monad-fork/monad-bft/monad-system-calls/src/lib.rs` (modified) | `monad-system-calls/src/lib.rs` | 5.2 |
| `monad-fork/monad-bft/monad-system-calls/src/validator.rs` (modified) | `monad-system-calls/src/validator.rs` | 5.5 |
| `monad-fork/monad-bft/monad-eth-txpool/src/pool/mod.rs` (modified) | `monad-eth-txpool/src/pool/mod.rs` | 5.5 |
| `monad-fork/monad-bft/monad-node/src/state.rs` (modified) | `monad-node/src/state.rs` | 5.5 + 5.4-v2 |
| `monad-fork/monad-bft/monad-node-config/src/meritium.rs` (modified) | `monad-node-config/src/meritium.rs` | 5.4-v2 |

## What each change does

### `monad-system-calls/src/agent_registration_contract.rs` (new, ~280 lines)

`AgentRegistrationCall::Register(AgentRegistrationEntry)` system tx
encoder addressed to `0x1004`. Calldata layout matches the C++ handler
at `category/execution/monad/execute_system_transaction.cpp:204-225`:

```text
bytes 0-3:    selector (0x6605749e = keccak256("syscallAgentRegister(bytes32,address,uint8,uint16)")[..4])
bytes 4-35:   agent_id   (bytes32)
bytes 36-67:  wallet     (address ABI-padded — last 20 bytes carry the value)
bytes 68-99:  tier       (uint8 ABI-padded — last byte carries the value)
bytes 100-131: reputation (uint16 ABI-padded — last 2 bytes carry the value)
```

Total 132 bytes — matches the C++ guard `tx_.data.size() >= 132`.

`tx.value` is always zero — registration carries no MTC.

10 unit tests cover selector matches signature / calldata layout for
sample / max / unregister-sentinel / legacy tx field setters /
into_signed_transaction / is_restricted positive + 2 negatives.

### `monad-system-calls/src/lib.rs` (~40 lines diff)

* Add `pub mod agent_registration_contract;` and the matching `use`.
* Add `SystemCall::AgentRegistrationCall(AgentRegistrationCall)` variant.
* Wire through `is_restricted_system_call`,
  `validate_system_transaction_input`, `into_signed_transaction`.
* Add `SystemTransaction::AgentRegistrationTransaction(...)` variant.
* Wire through `signer`, `nonce`, `length`, `From<SystemTransaction>`.
* Add `fn generate_meritium_agent_registrations(...)` helper.
* `generate_system_transactions_with_meritium_bundle`: add `IReg`
  generic + `agent_registrations: IReg` parameter (10th arg).
* `generate_system_transactions_with_meritium_extras`: thread
  `std::iter::empty()` into the extras→bundle delegate.

### `monad-system-calls/src/validator.rs` (~3 lines diff)

* Add `use crate::agent_registration_contract::AgentRegistrationCall;`.
* Append `AgentRegistrationCall::AGENT_REGISTRATION_CONTRACT_ADDRESS`
  to the `meritium_addresses` whitelist used to partition system txs
  into structurally-validated meritium txs vs. expected-list-validated
  staking txs.

### `monad-eth-txpool/src/pool/mod.rs` (~10 lines diff)

The proposer-side `EthTxPool::generate_system_transactions` callsite
adds the 4th oracle iterator from the bundle:

```rust
self.meritium_oracles
    .registrations
    .registrations_for_block(proposed_seq_num, proposed_epoch, block_author),
```

Comments updated from "9-arg" → "10-arg" / "3 oracle streams" → "4
oracle streams" / mention 0x1004.

### `monad-node/src/state.rs` (~30 lines diff after v2)

After Phase 5.4-v2, the `MeritiumBundleInputs` constructor:
* Reads `cfg.registrations_enabled`, `cfg.agent_registry_address`
  from `MeritiumConfig` (now first-class fields).
* If `registrations_enabled = true`, opens a dedicated
  `TriedbStorageReader` against the validator's `--triedb-path` and
  passes it as `storage_reader`. If the open fails (e.g. fresh
  install with no triedb yet), logs a fallback notice and the bundle
  resolves to `NoopAgentRegistrationOracle`.
* Logs the `registrations` flag alongside rewards/audits/verifications
  in the existing `meritium oracles configured` info line.

### `monad-node-config/src/meritium.rs` (~15 lines diff after v2)

`MeritiumConfig` adds:
* `registrations_enabled: bool` — gates the AgentRegistry → 0x1004
  oracle path.
* `agent_registry_address: Option<String>` — 20-byte hex (with or
  without `0x`); validated by `MeritiumConfig::validate()` for length
  + hex chars when `registrations_enabled = true`. Empty when
  `registrations_enabled = false`.

## Apply order on a fresh checkout

```bash
# 1. Clone the worktree with submodules
git clone --recursive https://github.com/Goinbit/Meritium.git

# 2. Copy the patches into place
cd Meritium
cp deploy/B1-monad-bft-patches/monad-system-calls/src/agent_registration_contract.rs \
   monad-fork/monad-bft/monad-system-calls/src/

cp deploy/B1-monad-bft-patches/monad-system-calls/src/lib.rs \
   monad-fork/monad-bft/monad-system-calls/src/lib.rs

cp deploy/B1-monad-bft-patches/monad-system-calls/src/validator.rs \
   monad-fork/monad-bft/monad-system-calls/src/validator.rs

cp deploy/B1-monad-bft-patches/monad-eth-txpool/src/pool/mod.rs \
   monad-fork/monad-bft/monad-eth-txpool/src/pool/mod.rs

cp deploy/B1-monad-bft-patches/monad-node/src/state.rs \
   monad-fork/monad-bft/monad-node/src/state.rs

# 3. Build
cd monad-fork/monad-bft
TRIEDB_TARGET=triedb_driver \
  CC=gcc-15 CXX=g++-15 \
  CFLAGS="-march=haswell" CXXFLAGS="-march=haswell" \
  CARGO_PROFILE_RELEASE_DEBUG=false \
  CARGO_PROFILE_RELEASE_LTO=off \
  CARGO_PROFILE_RELEASE_CODEGEN_UNITS=16 \
  cargo build --release -p monad-node -j 2

# 4. Run the new tests
cargo test -p monad-system-calls
cargo test -p monad-eth-txpool --tests
cd ../../chain/meritium-node && cargo test --lib --tests
```

Expected results post-B1: 44 monad-system-calls tests + 44+
monad-eth-txpool tests + 58+7+4 = 69 meritium-node tests = **161 tests
green** including the 10 new agent_registration_contract tests.

## Long-term plan

These mirrored patches are a stopgap. The proper fix is to push the
changes to the actual `Goinbit/monad` fork (where monad-bft lives as a
crate) and update the Meritium parent's submodule pointer. That work
is tracked under deploy/B1-M5-IMPLEMENTATION.md §8.
