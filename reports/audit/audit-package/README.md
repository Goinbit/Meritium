# Audit Package Scaffold (P1-08)

This directory is a **scaffold** for assembling a release-candidate/delta security audit package. Populate with frozen, verified artifacts before sharing with auditors.

## Structure

- `00_scope_and_baseline/` — scope, in/out, commits/submodules, manifest/hash, diff summary
- `01_architecture_threat_model/` — architecture, data flows, trust boundaries, threat model, invariants
- `02_contracts_permissions/` — permissions matrix, deployment config, role/timelock/pause/upgrade details
- `03_chain_fork_changes/` — monad-fork patches (system tx 0x1001-0x1004, 0x0101 precompile, config), provenance
- `04_tests_evidence/` — unit/integration/replay/E2E/runbook evidence, known gaps
- `05_build_release_ops/` — build/toolchain, hashes, gate results, release metadata, known risks

## Key source materials (repo)

- `deploy/MAINNET_BLOCKERS.md`, `reports/audit/2026-11-11/{execution_backlog,decision_log,P0-*.md,index}.md`
- `deploy/protocol/protocol-manifest.v1.json`, `deploy/scripts/{protocol-check,check-release-metadata,release-readiness-snapshot,collect-fork-diff}.sh`
- `deploy/mainnet/{M06-epoch-boundary-validation-runbook.md,M08-e2e-acceptance-runbook.md,permissions-assertions.example.json}`
- `reports/audit/2026-11-14/fork-diff/` (snapshot; refresh/freeze for audit)
- `deploy/deployments/*.json` (verify credibility; local-suspected artifacts are **not** mainnet evidence)

## Rules

- Do **not** include private keys, unredacted credentials, or sensitive operational secrets.
- Prefer reproducible commands and hashes over screenshots.
- Clearly label unverified/pending evidence (M-06, M-08, H-05, H-07, deployment credibility).
