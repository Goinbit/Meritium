# Protocol Release Bundle Schema (draft)

- **Date**: 2026-11-11
- **Purpose**: Define the artifact set that constitutes a reproducible, auditable Meritium release bundle (testnet/mainnet-candidate/mainnet).
- **Companion**: `reports/audit/2026-11-11/protocol-release-candidate-checklist.md`

## Required bundle contents

```
release-<version>/
├── protocol-manifest.v1.json        # canonical constants (with hash)
├── manifest.sha256                  # sha256 of manifest
├── release-metadata.json            # version, commit, submodules, timestamp, status
├── binaries/
│   ├── monad-node                   # + sha256
│   ├── monad                        # + sha256 (if applicable)
│   └── monad-rpc                    # + sha256 (if applicable)
├── config/
│   ├── node.toml                    # per-validator
│   ├── validators.toml
│   ├── forkpoint.genesis.toml/.rlp
│   └── (secrets excluded; env-file paths only)
├── contracts/
│   ├── deployed-addresses.json      # per network/environment
│   └── abis/                        # canonical ABIs
├── sdk/
│   └── packages-sdk-dist/           # rebuilt dist + hash
├── evidence/
│   ├── build.log
│   ├── tests.log
│   ├── e2e-or-smoke.log
│   └── decision-log.md
└── signatures/                      # optional: release authority signatures
```

## `release-metadata.json` (template)

```json
{
  "version": "v0.0.0",
  "status": "draft",
  "created_at": "",
  "repo_commit": "",
  "submodules": {
    "monad-fork/monad": "",
    "monad-fork/monad-bft": ""
  },
  "protocol_manifest_version": "1.0.0",
  "protocol_manifest_sha256": "",
  "networks": {
    "devnet": { "chain_id": 20260401 },
    "testnet": { "chain_id": 5067844 },
    "mainnet": { "chain_id": 888 }
  },
  "artifact_hashes": {},
  "known_open": [],
  "waivers": []
}
```

## Rules

1. **No secrets** in bundle. Reference only file names/env keys.
2. **Manifest hash must be published** alongside release notes and pinned in node config for versioned operations.
3. **Open blockers/waivers must be enumerated** in `known_open` / `waivers` with owner and expiry.
4. **Chain configs must match manifest** for targeted networks (especially M-06 consistency).
5. **SDK dist must be rebuilt** from aligned sources before inclusion.
6. **Evidence must be reproducible** (commands, logs, target environment metadata).

## Tooling

- Generate metadata skeleton: `deploy/scripts/emit-release-metadata.sh [--out <file>] [--status <draft|candidate|released>] [--version <vX.Y.Z>]`
  - Binds `protocol_manifest_sha256`, repo/submodule commits, and active waiver IDs from `deploy/mainnet/waivers/active.md`.

## Acceptance

- Bundle passes `deploy/scripts/protocol-check.sh` (or successor) with no unexplained FAIL.
- Checklist (`protocol-release-candidate-checklist.md`) completed with sign-offs.
- M-08/H-05/H-07/M-06 items either resolved or explicitly waived with rationale.
