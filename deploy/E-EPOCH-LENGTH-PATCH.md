# E patch — epoch_length 1_000_000 → 50_000

> **Status: documented, NOT applied.** Depends on C4 Phase 3 (Rust oracle)
> being deployed first; otherwise reintroduces EmptyValidatorSet panic.
>
> 版本 1.0 · 2026-05-08

---

## Why this is delayed

`epoch_length = 1_000_000` is the workaround that prevents BFT from hitting
`EmptyValidatorSet` panic at epoch boundaries (because there's no
ValidatorRegistry to query for the next epoch's set).

**C4 Phase 3** (`chain/meritium-node/src/validator_registry.rs`) introduces
the `MeritiumValidatorOracle` that monad-bft's `epoch_manager` will query.
Once that's wired into monad-bft itself (currently lives in chain/, needs
adapter in monad-fork/monad-bft/monad-validator/) AND deployed on 43, then
this patch becomes safe.

Applying this patch BEFORE C4 Phase 3 deploy → next epoch boundary at
block 50_000 → BFT calls `validator_set_at_epoch(2)` → no oracle → empty
set → panic → chain stops.

## The patch (apply at C4 Phase 4)

```diff
--- a/monad-fork/monad-bft/monad-chain-config/src/lib.rs
+++ b/monad-fork/monad-bft/monad-chain-config/src/lib.rs
@@ -245,7 +245,7 @@
 const MERITIUM_DEVNET_CHAIN_CONFIG: MonadChainConfig = MonadChainConfig {
     chain_id: MERITIUM_DEVNET_CHAIN_ID,
-    epoch_length: SeqNum(1_000_000),  // permanent workaround vs EmptyValidatorSet panic
+    epoch_length: SeqNum(50_000),     // C4: matches Monad testnet, validator set sourced from ValidatorRegistry
     epoch_start_delay: Round(5_000),
     ...
 };
```

(Same change for `MERITIUM_TESTNET_CHAIN_CONFIG` and `MERITIUM_MAINNET_CHAIN_CONFIG`.)

## Pre-application checklist

- [ ] C4 Phase 3 — `MeritiumValidatorOracle` deployed in monad-bft binary
- [ ] ValidatorRegistry contract deployed on testnet
- [ ] BootstrapValidators script run, validator-1 registered
- [ ] testnet survives ≥ 3 epoch boundaries with new oracle (no panic)
- [ ] B5 binary rebuild done (libtriedb_driver.a issue resolved)

## Apply (when ready)

```bash
ssh root@43.103.2.62
cd /root/Meritium/monad-fork/monad-bft/monad-chain-config/src
sed -i "s|epoch_length: SeqNum(1_000_000)|epoch_length: SeqNum(50_000)|g" lib.rs

# rebuild monad-node binary
cd /root/Meritium/monad-fork/monad-bft
PATH=/root/.cargo/bin:$PATH \
  CARGO_PROFILE_RELEASE_DEBUG=false \
  CARGO_PROFILE_RELEASE_LTO=off \
  CARGO_PROFILE_RELEASE_CODEGEN_UNITS=16 \
  cargo build --release -p monad-node -j 2

# restart at next 04:05 cron window
# (monitor for 2-3 epoch boundaries; if any panic, revert and investigate)
```

## Rollback (if panic re-appears)

```bash
sed -i "s|epoch_length: SeqNum(50_000)|epoch_length: SeqNum(1_000_000)|g" \
    /root/Meritium/monad-fork/monad-bft/monad-chain-config/src/lib.rs
# rebuild + restart same as above
```

The 1_000_000 workaround returns; chain stops panicking; investigate why
the oracle returned empty (was the snapshot read-path hooked up correctly?).
