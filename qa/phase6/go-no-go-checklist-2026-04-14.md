# Meritium Mainnet Go/No-Go Checklist (One-Page)

**Date:** 2026-04-14  
**Decision Window:** Before launch window on 2026-04-15 06:00 UTC  
**Scope:** Final pre-launch gate for Phase 6 → Mainnet launch execution

## 0) Mandatory Alignment (Blocker)

- [ ] **Validator threshold unified across docs/runbooks**  
  Decision recorded: `MIN_VALIDATORS = ____`, `CONSENSUS_READY = ____`  
  Block if unresolved.

## 1) Security Gate (Must Pass)

- [ ] P0/P1 smart-contract fixes merged and tested in current release branch
- [ ] Governance timelock deployment + ownership transfer scripts verified
- [ ] Cross-contract invariants pass on current code (`forge test`)
- [ ] No unresolved HIGH/CRITICAL findings in active launch scope

**No-Go if any unchecked.**

## 2) Genesis & Config Gate (Must Pass)

- [ ] `genesis.json` regenerated from approved parameters
- [ ] Genesis validation passed (including **zero pre-mine**)
- [ ] 7 system contracts present at fixed addresses
- [ ] Validator key count exactly matches genesis validator set
- [ ] Chain ID fixed to `888 (0x378)`

**No-Go if any mismatch exists.**

## 3) Validator Operations Gate (Must Pass)

- [ ] Validator key ceremony completed; custody evidence archived
- [ ] All validator configs validated by tooling
- [ ] Required online validator count reached (per section 0 decision)
- [ ] Network sync healthy; no critical partition signal
- [ ] On-call roster + emergency contacts confirmed

**No-Go if threshold, custody, or sync is not met.**

## 4) Performance & Reliability Gate (Must Pass)

- [ ] Full benchmark suite executed on release candidate
- [ ] Finality/TPS/latency within launch baseline targets
- [ ] RPC/load test completed (target profile approved)
- [ ] Monitoring + alerts active (consensus, RPC, resource, error-rate)
- [ ] Rollback/runbook rehearsal completed

**No-Go if monitoring or rollback readiness is incomplete.**

## 5) Launch Control Artifacts (Must Exist)

- [ ] Signed launch runbook for 2026-04-15 timeline
- [ ] Public comms draft prepared ("Mainnet Live" + incident fallback)
- [ ] Explorer/RPC endpoint switch plan approved
- [ ] Change freeze declared for launch window

## 6) Final Decision

- [ ] **GO**
- [ ] **NO-GO**

**Decision Time (UTC):** __________  
**Decision Reason (1-3 lines):** ___________________________________________

## 7) Sign-Off

- Security Lead: ____________________  
- Chain/Ops Lead: ___________________  
- Infrastructure Lead: ______________  
- Product/Comms Lead: _______________  
- Incident Commander: _______________

