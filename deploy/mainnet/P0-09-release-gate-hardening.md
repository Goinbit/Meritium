# P0-09: Release Gate Hardening

- **Date**: 2026-12-01
- **Purpose**: Automated release gate that blocks `mainnet-candidate` tags until
  all checks pass with strict evidence binding.
- **Related**: `protocol-check.sh`, `release-readiness-snapshot.sh`,
  `check-release-metadata.sh`, `check-deployment-evidence.sh`

## 1. Release Gate Checklist

Before tagging `mainnet-candidate`, ALL of the following must pass:

| # | Check | Script | Blocking |
|---|-------|--------|----------|
| 1 | Protocol manifest valid | `validate-protocol-manifest.sh` | ✅ |
| 2 | Protocol drift scan | `protocol-check.sh` | ✅ |
| 3 | Contract artifacts reconciled | `check-contract-artifacts.sh` | ✅ |
| 4 | Permissions config valid | `check-permissions-config.sh` | ✅ |
| 5 | Alert rules syntactically valid | `check-alert-rules.sh` | ✅ |
| 6 | Deployment evidence class verified | `check-deployment-evidence.sh` | ✅ |
| 7 | Release metadata complete | `check-release-metadata.sh` | ✅ |
| 8 | All CI jobs green | GitHub Actions | ✅ |
| 9 | Forge tests pass (365+) | `forge test` | ✅ |
| 10 | SDK tests pass (33+) | `npm test --workspace @meritium/sdk` | ✅ |
| 11 | Rust tests pass (124+) | `cargo test --lib --tests` | ✅ |
| 12 | Anvil deploy smoke (7/7) | `anvil-deploy-smoke.sh` | ✅ |
| 13 | **E2E evidence hash-bound** | `bind-e2e-evidence.sh` (wired into `release-readiness-snapshot.sh`) | 🟡 local loop ✅ / target-env E2E WIP |
| 14 | **Zero unwaived blockers** | `protocol-check.sh` + waivers | ⚠️ WIP |

## 2. E2E Evidence Hash Binding

The core gap: evidence files (test logs, deployment artifacts, snapshots)
must be cryptographically bound to the exact source commit and manifest hash.

### Binding format

Each evidence file gets a companion `*.evidence.json`:

```json
{
  "evidence_type": "forge-test|sdk-test|rust-test|anvil-smoke|deployment",
  "artifact_path": "path/to/evidence.log",
  "artifact_sha256": "<sha256 of evidence file>",
  "source_commit": "<git commit hash>",
  "protocol_manifest_sha256": "<manifest hash>",
  "timestamp_utc": "2026-12-01T00:00:00Z",
  "result": "PASS|FAIL",
  "class": "local|devnet|testnet|mainnet|local-suspected"
}
```

### Verification

`bind-e2e-evidence.sh` generates and verifies these bindings. The release
gate fails if any evidence file's hash doesn't match its binding.

## 3. Waiver Policy

Open blockers can be waived with explicit review:

- Waiver file: `deploy/mainnet/waivers/active.md`
- Each entry must name: blocker ID, rationale, owner, expiry
- `protocol-check.sh` honors waivers; `STRICT_ARTIFACTS=1` enforces them

## 4. Current Status (2026-12-01)

| Component | Status |
|-----------|--------|
| Release readiness snapshot | ✅ Script complete |
| Release metadata check | ✅ Script complete |
| Deployment evidence check | ✅ Script complete |
| Protocol check + artifacts | ✅ Integrated in CI |
| E2E evidence hash binding | 🟡 Wired into `release-readiness-snapshot.sh` (local loop 10/10 verified 2026-12-21); CI job added 2026-12-21 |
| Zero unwaived blockers | 🔴 M-06/M-08/H-05/H-07 open (M-06 code merged, target-env evidence pending) |

## 5. Remaining Work

1. ~~**CI integration**: add `bind-e2e-evidence.sh` to CI workflow~~ — done
   2026-12-21: `release-readiness-snapshot` CI job runs the snapshot script
   (auto bind + verify) and uploads the evidence dir as an artifact
2. **Blocker resolution**: M-06 (epoch validation), M-08 (read path E2E),
   H-05 (validator expansion), H-07 (snapshot recovery) — all BLOCKED on servers
3. **RC workflow**: GitHub Actions workflow_dispatch for release candidates
