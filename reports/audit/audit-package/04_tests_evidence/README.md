# 04 Tests & Evidence

## Purpose
Collect reproducible test and runtime evidence for audited behavior and known gaps.

## Populate with
- [ ] Contract tests (Foundry): commands, results, coverage/critical scenarios
- [ ] `chain/meritium-node` tests/replays in buildable env: unit, `deterministic_replay`, `bundle_replay`, `system_tx_replay`, indexer T1-T8
- [ ] M-08 E2E acceptance evidence (`deploy/mainnet/M08-e2e-acceptance-runbook.md`) — currently blocked pending suitable env
- [ ] M-06 epoch-boundary/runtime validation evidence — pending validation
- [ ] H-05/H-07 recovery, peer, snapshot/rollback drill evidence
- [ ] Gate outputs: `validate-protocol-manifest.sh`, `protocol-check.sh` (default/strict), release-readiness snapshots
- [ ] Known failures/gaps with impact and mitigation status

## Notes
- Label all non-reproducible or local-suspected artifacts clearly; do not present as mainnet proof.
