# P0-03 Protocol Manifest Consumer Status

- **Date**: 2026-11-11
- **Canonical source**: `deploy/protocol/protocol-manifest.v1.json`
- **Validation**: `deploy/scripts/validate-protocol-manifest.sh` → latest observed **PASS=29 FAIL=0 WARN=0**
- **Sync helper**: `deploy/scripts/sync-protocol-manifest-sdk.mjs` → `packages/sdk/src/protocol.ts`

## Consumer Alignment Matrix

| Consumer | Status | Details |
|---|---|---|
| `monad-fork/*` (node/execution) | Partial / upstream-driven | Protocol constants also enforced by CI/blockers where applicable; full integration requires submodule workflow |
| `chain/meritium-node` | Aligned via manifest direction | Oracle/system-tx path designed around canonical 0x1001-0x1004 / 0x0101; deterministic replay tests added (P0-04) |
| `contracts/deployments` | Partial | Addresses/configs should be validated against manifest at release time; not yet fully automated |
| `deploy/config` | Partial | `deploy/config/meritium/node.toml` chain_id checked against devnet manifest by validator |
| `packages/sdk` | **Aligned (src), dist stale** | `src/protocol.ts` generated; `constants/version/client/index/types` updated; rebuild dist before release |
| `packages/explorer` | **Aligned (src)** | UI chain id updated to devnet `20260401` |
| `packages/validator-cli` | **Aligned (src)** | `CHAIN_ID` updated to `20260401` |
| `packages/skill` | **Aligned (src)** | Defaults/validation updated to `20260401` |
| `packages/faucet` | **Mostly runtime-configured** | Defaults remain localhost; status fallback chainId aligned to devnet `20260401`; MTC token address/env must be deployment-specific |
| `packages/monitor` | Runtime-configured | Metrics mostly chain-agnostic; ensure configured `chainId`/RPC match target network |
| `packages/wallet-cli` | Intentional legacy constant | BIP44 coin type `m/44'/5067843'` is a derivation parameter; do not change without migration plan. README examples should use environment-appropriate chain id (888 mainnet / 20260401 devnet) |

## Known Exceptions

1. **wallet-cli BIP44 coin type `5067843`**
   - Reason: derivation-path compatibility with existing wallets
   - Action: keep unless and until a coordinated migration (new coin type / path standard) is defined and documented
2. **dist artifacts**
   - `packages/sdk/dist/*` not rebuilt in this environment; release pipeline must rebuild before publishing
3. **faucet/monitor deployment configs**
   - `RPC_URL`, token address, keys, and network must be set per environment; validator does not substitute for deployment review

## Required Before `manifest_version` Status → `active`

- [ ] Rebuild/publish SDK dist from aligned src
- [ ] Add automated check of contract deployment artifacts vs manifest (addresses, chain id)
- [ ] Introduce manifest hash/version binding into node config and release bundle
- [ ] Define consensus-visible input snapshot format including manifest version (P0-04)
- [ ] Resolve M-06 drift (P0-10) so config/gates/docs align
- [ ] M-08 E2E evidence captured (P0-01/02)

## Operational Notes

- Use `./deploy/scripts/validate-protocol-manifest.sh` locally and in CI (`protocol-check` job).
- Re-run `node deploy/scripts/sync-protocol-manifest-sdk.mjs` after any manifest change.
- Treat protocol changes as release-affecting: they require evidence and cross-consumer review.

## Release gate behavior (updated 2026-11-13)

- `deploy/scripts/protocol-check.sh` is wired into CI (`protocol-check` job).
- It honors explicit waivers from `deploy/mainnet/waivers/active.md` (format: `- M-XX|H-XX: rationale; owner: ...; expires: ...`). Verified: waiver-aware pass/warn when present; no waiver → fail on open blockers (no silent masking).
- Artifact checker warnings are surfaced and **counted in summary**; `STRICT_ARTIFACTS=1` fails if artifact reconciliation emits warnings (useful for candidate/release policy).
- Current default run (M-06 waiver removed): **PASS=5 FAIL=0 WARN=2** (artifact/local-suspected evidence warnings visible).
- `deploy/scripts/emit-release-metadata.sh` binds `protocol_manifest_sha256`, commits/submodules, and active waiver IDs.
- `deploy/protocol/manifest.sha256` and `deploy/config` protocol-manifest markers are validated by `validate-protocol-manifest.sh`; `sync-protocol-manifest-configs.sh` keeps markers in sync. Runtime node/consensus config binding remains TODO.

## Contract artifact reconciliation

- `deploy/scripts/check-contract-artifacts.sh` validates `deploy/config/founders.json` addresses vs manifest, broadcast chain ids vs manifest networks, flags Anvil-style local deployment artifacts, and checks companion `deploy/deployments/*.evidence.json` records.
- `contracts/broadcast/MainnetDeploy.s.sol/888/run-latest.json` addresses match the Anvil deterministic CREATE sequence (deployer `0xf39f...`). Evidence captured in `deploy/deployments/mainnet-broadcast-latest.evidence.json` as **`class=local-suspected`** (unverified). No trustworthy mainnet deployment evidence exists in-repo. See `deploy/deployments/README.md`.
