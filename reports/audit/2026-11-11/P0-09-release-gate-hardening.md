# P0-09 Release Gate Hardening Plan

- **Date**: 2026-11-13
- **Goal**: Strengthen release gates so mainnet-candidate tags require reproducible evidence, not just doc/check presence.
- **Current baseline**: `protocol-check.sh` aggregates manifest/SDK/drift/artifacts/blockers+waivers; CI runs protocol checks. Artifact warnings are now counted in summary; `STRICT_ARTIFACTS=1` can fail on artifact warnings (e.g. local-suspected/unverified evidence).

## Gaps vs acceptance criteria

| Requirement | Current | Gap |
|---|---|---|
| Blockers check enforced | Yes (`check-mainnet-blockers.sh`, waiver-aware) | Ensure release tags run without unintended waivers except explicitly approved |
| Key E2E in gate | Partial/manual (M-08 runbook/templates exist) | Automated/signed E2E evidence attachment required for candidate (blocked by P0-01/02) |
| Artifact hash binding | Manifest hash + config markers + `emit-release-metadata.sh` | Bind binary/config/contract artifact hashes into release metadata and verify in gate |
| Deployment evidence trust | `check-contract-artifacts.sh` flags local-suspected/unverified; evidence spec exists | Strict mode for release-candidate/mainnet contexts; reject non-credible mainnet evidence |
| Warning transparency | Fixed: artifact WARNs now counted/surfaced; strict mode available | Define policy for which WARNs block release |

## Proposed increments

1. **Gate modes/policy**
   - `STRICT_ARTIFACTS=1` for candidate/mainnet release jobs (CI/release workflow)
   - Waiver policy: candidate allowed only with reviewed waiver file; mainnet requires zero blocker waivers unless explicitly ratified (O-007/D-008 style traceability)
2. **Hash binding**
   - Extend `emit-release-metadata.sh` to accept/populate `artifact_hashes` (binaries, configs, deployed-address records)
   - Add `check-release-metadata.sh` to verify referenced hashes/files exist and match
3. **Evidence requirements**
   - Require M-08 evidence bundle (or approved exception) for mainnet-candidate
   - Require verified deployment evidence records for claimed network deployments (no `local-suspected`, `chain_id_verified=true`)
4. **CI integration**
   - Release/tag workflow: run `protocol-check.sh` (strict) + blockers + manifest + artifact evidence checks
   - Publish gate logs and release metadata as artifacts

## Dependencies

- P0-01/02 (M-08 environment/E2E), P0-03 (manifest/contracts binding), P0-04 (determinism evidence), P0-06/07/08 (ops readiness)

## Acceptance (P0-09)

- [ ] Candidate release workflow fails on unexplained FAIL/WARN per policy
- [ ] Release metadata includes manifest hash, commits, artifact hashes, waiver/open-item state
- [ ] M-08 and deployment evidence attached/verified for candidate claims (or explicit approved exceptions)
- [ ] Gate run is reproducible and archived with tag/commit

## Implemented in this window (partial)

- `protocol-check.sh`: artifact warnings counted in summary; `STRICT_ARTIFACTS=1` option added (default off).