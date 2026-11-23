# 03 Chain & Fork Changes

## Purpose
Capture Meritium-specific consensus/execution/config changes in `monad-fork` with provenance and validation evidence.

## Populate with
- [ ] Submodule commit pins and full diff/provenance (see `reports/audit/2026-11-15/fork-diff/` and P1-05 patch manifest when finalized)
- [ ] System transaction changes: 0x1001 reward, 0x1002 audit, 0x1003 verification, 0x1004 registration (generation, validation, execution parity)
- [ ] Precompile/state changes: 0x0101 agent identity and related execution paths
- [ ] Chain config changes: chain IDs, epoch lengths (M-06/D-008: mainnet/testnet 50k restored, pending runtime validation), activations
- [ ] Node/txpool/oracle wiring changes (`[meritium]` config, bundle integration)
- [ ] Determinism/replay evidence and upgrade/rollback notes

## References
- `reports/audit/2026-11-11/P1-05-fork-patch-versioning.md`
- `reports/audit/2026-11-14/fork-diff/`, `reports/audit/2026-11-15/fork-diff/`
- `deploy/B1-*`
- `deploy/mainnet/M06-epoch-boundary-validation-runbook.md`
