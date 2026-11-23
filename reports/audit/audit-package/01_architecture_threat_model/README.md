# 01 Architecture & Threat Model

## Purpose
Describe system architecture, trust boundaries, data flows, and threat assumptions for differential review.

## Populate with
- [ ] Architecture diagram/data flow: proposer/validator, execution, system tx generation/validation, reward/audit/verification/registration, RPC/log ingestion, indexer, contracts
- [ ] Trust boundaries and attacker model (malicious proposer/validator, RPC/provider faults, reorgs, key compromise, ops misuse)
- [ ] Protocol/economic invariants: emission/reward conservation, 1% protocol fee, slash/vesting, epoch/validator-set semantics (M-06/D-008)
- [ ] Indexer correctness assumptions: confirmation depth, idempotency/dedupe, cursor continuity, reorg handling (P0-05)
- [ ] Dependency/supply-chain considerations and known gaps

## References
- `reports/audit/2026-11-11/{A1_*.md,A2_*.md,A3_*.md,A4_*.md,A5_*.md}` (audit reports in 2026-11-11 set)
- `reports/audit/2026-11-11/P0-05-implementation-gap-analysis.md`
