# 00 Scope & Baseline

## Purpose
Freeze and describe the exact audit target: commits, protocol manifest, component scope, and delta from prior baseline.

## Populate with
- [ ] Repo commit/tag and `git status --short` snapshot (clean/frozen preferred)
- [ ] Submodule commits/status/diff provenance: `monad-fork/monad`, `monad-fork/monad-bft` (see `reports/audit/2026-11-15/fork-diff/` latest snapshot)
- [ ] `deploy/protocol/protocol-manifest.v1.json` + `deploy/protocol/manifest.sha256`
- [ ] In-scope/out-of-scope matrix (contracts, system tx 0x1001-0x1004, 0x0101 precompile, indexer/oracle/RPC, deploy/ops gates)
- [ ] Delta/risk summary vs baseline release or prior audit
- [ ] Release metadata sample/output (`deploy/scripts/emit-release-metadata.sh`, `check-release-metadata.sh`)
- [ ] Known blockers and waiver state (`deploy/MAINNET_BLOCKERS.md`, `deploy/mainnet/waivers/active.md`)

## References
- `reports/audit/2026-11-11/{00_synthesis.md,index.md,execution_backlog.md,decision_log.md}`
- `reports/audit/2026-11-11/P1-05-fork-patch-versioning.md`
- `reports/audit/release-readiness-20261115T095846Z/` (example snapshot)
