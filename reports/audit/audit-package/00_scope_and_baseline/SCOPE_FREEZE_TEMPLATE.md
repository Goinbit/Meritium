# Scope Freeze Template (P1-08, Draft)

> Fill and freeze before external audit engagement. All fields must be evidence-backed.

## Baseline
- Audit target name/version:
- Superproject commit/tag:
- `monad-fork/monad` commit:
- `monad-fork/monad-bft` commit:
- `git status --short` clean: YES/NO (attach output)
- Protocol manifest: `deploy/protocol/protocol-manifest.v1.json` (version/hash)
- Release metadata: path/hash
- Date frozen (UTC):
- Frozen by:

## In Scope
- [ ] Solidity contracts: `contracts/src/*.sol` (list exact files/commit)
- [ ] System transactions: 0x1001 reward, 0x1002 audit, 0x1003 verification, 0x1004 registration
- [ ] Precompile: 0x0101 agent identity
- [ ] Chain config: chain IDs, epoch lengths, activations (note M-06/D-008 status)
- [ ] Node/txpool/oracle bundle wiring relevant to Meritium protocol
- [ ] Deploy/ops gates and release evidence tooling (specify)

## Out of Scope
- [ ] Frontend UX polish / non-security UI
- [ ] External infra/provider availability (except documented interfaces)
- [ ] Third-party Monad upstream code not modified by Meritium (unless dependency risk)
- [ ] Unverified/local-suspected deployment artifacts as production proof

## Delta / Risk Focus
- Baseline reference:
- Key diffs since baseline:
- Consensus/economic critical changes:
- Known open risks/blockers: M-06, M-08, H-05, H-07, P0-05, deployment evidence credibility, ...

## Evidence Index
| Artifact | Path | SHA256/Commit | Notes |
|---|---|---|---|
| Protocol manifest | deploy/protocol/protocol-manifest.v1.json | | |
| Fork diff snapshot | reports/audit/2026-11-15/fork-diff/ | | dirty snapshot, not freeze |
| Gates snapshot | reports/audit/release-readiness-20261115T095846Z/ | | |
