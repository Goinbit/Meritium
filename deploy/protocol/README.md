# Protocol Manifest

This directory contains the **canonical protocol manifest** used to align chain, contracts, deployment, and ecosystem packages.

## Files

- `protocol-manifest.v1.json` — current manifest (draft until P0 validation gates pass)
- `manifest.sha256` — SHA-256 binding for the manifest (validated by `validate-protocol-manifest.sh`)
- `README.md` — usage and change policy

## Purpose

Prevent cross-layer drift for:
- chain IDs / network profiles
- system contract addresses (`0x1001`–`0x1003`; `0x1004` retired by M-13 option D)
- precompile addresses (`0x0101`)
- canonical event signatures used by indexers/reward bridge
- economics constants surfaced operationally (block reward, protocol fee)

## Change policy

1. **Every change requires evidence**: PR/test report/block/RPC/config reference.
2. **Version bump**: breaking semantic changes => bump `manifest_version` major/minor and create `protocol-manifest.v2.json` (keep prior file for traceability).
3. **Cross-consumer update**: node config, contract deployment records, SDK/constants, explorer/faucet/wallet/skill must be updated in the same change set or tracked in `decision_log.md`.
4. **Do not silently edit historical network facts**; annotate with status/notes.

## Validation

Run:

```bash
./deploy/scripts/validate-protocol-manifest.sh
```

The validator checks:
- JSON syntax and required top-level keys
- chain ID hex/dec consistency
- address format and normalization expectations
- known system/precompile addresses
- `manifest.sha256` hash binding consistency (when present)
- `deploy/config` `# protocol-manifest: sha256=...` marker consistency (when present)
- TaskRewardSignal signature consistency with codebase references (best-effort grep)
- devnet config alignment and package source drift (best-effort)

## Integration plan (P0)

- [ ] Generate SDK/constants from manifest
- [ ] Validate deploy configs and contract deployment artifacts against manifest
- [ ] Add CI job to run manifest validation
- [ ] Extend manifest with deployment addresses per network/environment as releases stabilize
- [ ] Mark `status: active` only after M-08 E2E and deterministic replay evidence gates pass

## Consumer status (audit)

See `reports/audit/2026-11-11/P0-03-consumer-status.md` for current alignment matrix, known exceptions, and release prerequisites.

## Release checklist

For RC releases, use `reports/audit/2026-11-11/protocol-release-candidate-checklist.md` alongside blockers/CI gates.

## Release helpers

- `./deploy/scripts/protocol-check.sh` — manifest, SDK freshness, drift, contract artifact/evidence reconciliation, blockers gate (honors explicit waivers in `deploy/mainnet/waivers/active.md`)
- `./deploy/scripts/emit-release-metadata.sh` — emit release metadata binding manifest hash, commits/submodules, and active waivers
- `./deploy/scripts/sync-protocol-manifest-configs.sh` — sync `# protocol-manifest: sha256=...` markers in `deploy/config` to current manifest
