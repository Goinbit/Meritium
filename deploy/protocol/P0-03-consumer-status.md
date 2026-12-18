# P0-03 Consumer Status — Protocol Manifest v1 Binding

- **Date**: 2026-12-01
- **Manifest**: `deploy/protocol/protocol-manifest.v1.json` (sha256=4a7e211e...)
- **Update (2026-12-18)**: current manifest sha256 is
  `1ac6d30dfcdd34e9dfb9d6bc7d0acbca2d63e99d213bae0fa1ccefd3579ce124`
  (devnet chain id 20260402 / `0x1352632`; retired `system_contracts.agent_registration`
  / 0x1004 removed). `validate-protocol-manifest.sh` PASS=37 / FAIL=0; config
  markers and `packages/sdk/src/protocol.ts` regenerated in commit `2c5e6d6`.
- **Purpose**: Track which consumers reference the protocol manifest and
  whether their constants are synchronized.

## 1. Consumer Binding Matrix

| Consumer | File(s) | Binding Method | Status |
|----------|---------|---------------|--------|
| **Node config** | `deploy/config/meritium/node.toml` | `# protocol-manifest: sha256=...` marker | ✅ Bound |
| **Consensus config** | `deploy/config/meritium/forkpoint.genesis.toml` | `# protocol-manifest: sha256=...` marker | ✅ Bound |
| **Validator set** | `deploy/config/meritium/validators.toml` | `# protocol-manifest: sha256=...` marker | ✅ Bound |
| **Example config** | `deploy/config/node-config.meritium.example.toml` | `# protocol-manifest: sha256=...` marker | ✅ Bound |
| **SDK** | `packages/sdk/src/protocol.ts` | Source constants + freshness check | ✅ Bound |
| **Explorer** | `packages/explorer/src/` | Source constants alignment | ✅ Bound |
| **Validator CLI** | `packages/validator-cli/src/` | Source constants alignment | ✅ Bound |
| **Skill** | `packages/skill/src/` | Source constants alignment | ✅ Bound |
| **Genesis** | `chain/genesis.json` | `scripts/validate-genesis.py` cross-check | ✅ Bound |
| **Contracts** | `contracts/script/MainnetDeploy.s.sol` | Address constants cross-check | ✅ Bound |
| **Deploy scripts** | `deploy/scripts/check-permissions-config.sh` | founders.json + manifest | ✅ Bound |
| **CI** | `.github/workflows/ci.yml` | `protocol-check.sh` + `check-contract-artifacts.sh` | ✅ Bound |

## 2. Validation Commands

```bash
# Validate manifest structure
./deploy/scripts/validate-protocol-manifest.sh

# Sync config markers (update sha256 when manifest changes)
./deploy/scripts/sync-protocol-manifest-configs.sh

# Full protocol check (manifest + drift + permissions + artifacts)
./deploy/scripts/protocol-check.sh

# Contract artifacts reconciliation
./deploy/scripts/check-contract-artifacts.sh

# Genesis consistency
python3 scripts/validate-genesis.py
```

## 3. Marker Format

All config files use this comment marker (placed at top of file):

```
# protocol-manifest: sha256=<64-hex-hash> version=<manifest_version>
```

When the manifest changes, run `sync-protocol-manifest-configs.sh` to update
all markers. CI validates marker freshness via `protocol-check.sh`.

## 4. Remaining Gaps

| Gap | Priority | Notes |
|-----|----------|-------|
| Trusted mainnet deployment evidence | BLOCKED | Requires live deployment |
| Node binary version binding | P1 | Bind `monad-node --version` to manifest hash |
| Consensus params in genesis | P0-03 | `chain/genesis.json` epoch_length cross-checked via `validate-genesis.py` |

## 5. History

- **2026-12-01**: Added manifest markers to `validators.toml` + `forkpoint.genesis.toml`.
  All 4 deploy/config TOML files now bound. Sync script confirms 4/4.
- **2026-11-26**: Initial consumer status created (from backlog P0-03).
