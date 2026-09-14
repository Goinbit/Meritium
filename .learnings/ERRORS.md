# Errors

## [ERR-20260612-001] forge_test_macos_proxy_crash

**Logged**: 2026-06-12T17:20:00+08:00
**Priority**: medium
**Status**: pending
**Area**: tests

### Summary
`forge test` can panic on macOS while initializing Foundry/OpenChain signature lookup through system proxy configuration.

### Error
```text
Attempted to create a NULL object.
system-configuration-0.6.1/src/dynamic_store.rs:154
```

### Context
- Command/operation attempted: `forge test --match-contract ...`
- Environment: local macOS Codex desktop workspace
- Compile succeeded, then test runner crashed when Foundry initialized external signature/OpenChain client.

### Suggested Fix
Run Foundry tests in offline mode and clear proxy variables when needed:

```bash
env NO_PROXY='*' HTTP_PROXY='' HTTPS_PROXY='' ALL_PROXY='' forge test --offline
```

### Metadata
- Reproducible: yes
- Related Files: contracts/foundry.toml
- See Also: none

---
## [ERR-20260612-002] ethers_anvil_nonce_too_low

**Logged**: 2026-06-12T17:34:00+08:00
**Priority**: medium
**Status**: resolved
**Area**: tests

### Summary
Sequential ethers v6 deployments/transactions against local Anvil can hit `nonce too low` when using the same raw `Wallet` signer repeatedly.

### Error
```text
nonce has already been used
info={ "error": { "code": -32003, "message": "nonce too low" } }
```

### Context
- Command/operation attempted: `node scripts/skill-mining-smoke.mjs`
- Script deployed `AgentRegistry`, then `TaskMarket`, then sent setup/task transactions.
- The first deployment could succeed, while the next transaction reused a stale nonce.

### Suggested Fix
Wrap each active signer with `ethers.NonceManager` in repeat-transaction smoke scripts.

### Metadata
- Reproducible: yes
- Related Files: scripts/skill-mining-smoke.mjs
- See Also: ERR-20260612-001

### Resolution
- **Resolved**: 2026-06-12T17:35:00+08:00
- **Commit/PR**: local working tree
- **Notes**: `scripts/skill-mining-smoke.mjs` now uses `new ethers.NonceManager(wallet)` for deployer, agent, and verifier signers.

---
