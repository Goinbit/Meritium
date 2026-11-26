# Test & Evidence Matrix (P1-08, Draft)

| Area | Test/Evidence | Command/Runbook | Expected | Result | Artifact/Hash | Date/Env | Status |
|---|---|---|---|---|---|---|---|
| Contracts | Foundry unit/integration | `cd contracts && forge test` | pass | | | | TODO |
| Chain replay | deterministic_replay | `cargo test -p meritium-node --test deterministic_replay` | pass | | | target env | TODO |
| Chain replay | bundle_replay | `cargo test -p meritium-node --test bundle_replay` | pass | | | target env | TODO |
| Chain replay | system_tx_replay | `cargo test -p meritium-node --test system_tx_replay` | pass | | | target env | TODO |
| Indexer | P0-05 T1-T8 | target env + fixtures | pass | | | | TODO |
| E2E | M-08 acceptance | `deploy/mainnet/M08-e2e-acceptance-runbook.md` | pass | | | qualified env | BLOCKED |
| Runtime | M-06 epoch boundary | `deploy/mainnet/M06-epoch-boundary-validation-runbook.md` | pass | | | testnet/devnet | PENDING |
| Ops/Recovery | H-05/H-07 drills | runbooks | pass | | | | TODO |
| Gates | protocol-check | `./deploy/scripts/protocol-check.sh` | exit 0 | PASS=8 FAIL=0 WARN=9 | local | 2026-11-23 | PASS (local) |
| Gates | manifest | `./deploy/scripts/validate-protocol-manifest.sh` | pass | PASS=33 FAIL=0 WARN=0 | local | 2026-11-23 | PASS |
| Gates | strict artifacts | `STRICT_ARTIFACTS=1 ./deploy/scripts/protocol-check.sh` | expected fail until credible evidence | PASS=7 FAIL=2 WARN=9 | local | 2026-11-23 | EXPECTED FAIL |

> Status values: TODO / BLOCKED / PENDING / PASS / FAIL / EXPECTED FAIL. Attach logs and hashes for all non-TODO entries.
