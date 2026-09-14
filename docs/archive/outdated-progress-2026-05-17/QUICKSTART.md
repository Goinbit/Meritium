# Meritium Phase 4 — Quick Start Guide

## Overview

This directory contains complete Phase 4 security infrastructure and audits for Meritium (Modules 1-12).

**Files Created:** 7 | **Lines of Code:** 4,313 | **Security Issues:** 46 | **Test Scenarios:** 50+

---

## Running the Security Audit CI

### Setup GitHub Actions

```bash
# The workflow is already in place at:
.github/workflows/security-audit.yml

# To activate:
git add .github/workflows/security-audit.yml
git commit -m "Add Phase 4 security audit CI/CD pipeline"
git push origin develop
```

### Trigger Manual Audit

```bash
# Via GitHub UI: Actions → Security Audit Pipeline → Run workflow

# Or via CLI:
gh workflow run security-audit.yml -f
```

---

## Deploying Testnet v0.3

### Prerequisites

```bash
# Install Foundry
curl -L https://foundry.paradigm.xyz | bash
foundryup

# Install Docker & Docker Compose
# (standard installation)
```

### Deploy All 7 Contracts

```bash
# Option 1: Direct script
cd deploy/scripts
chmod +x testnet-v0.3.sh
./testnet-v0.3.sh --network localhost

# Option 2: Docker Compose (recommended)
cd deploy
docker-compose -f docker-compose.v0.3.yml up -d

# Monitor deployment
docker logs meritium-deployer -f
```

### Outputs

```bash
# State file with all deployed addresses
cat deploy/.testnet-v0.3-state.json

# Deployment report
cat deploy/reports/testnet-v0.3-deployment-*.md

# Access local services
Anvil:     http://localhost:8545 (RPC)
Grafana:   http://localhost:3000 (dashboard)
pgAdmin:   http://localhost:5050 (database)
Prometheus: http://localhost:9090 (metrics)
```

---

## Reading the Audit Reports

### 1. Start with Comprehensive Audit

```bash
cat audit/reports/phase4-comprehensive-security.md

# Sections:
# - Executive Summary (overall 7.2/10 rating)
# - Module-by-module ratings
# - 46 findings across 12 layers
# - Remediation roadmap
```

### 2. Focus on Governance Issues

```bash
cat audit/reports/phase4-agentdao-audit.md

# Key findings:
# - 3 CRITICAL issues in voting mechanism
# - 5 HIGH issues in governance design
# - 4.3/10 overall (MAJOR REWORK REQUIRED)
# - 25+ PoC test functions included
```

### 3. Review Wallet Security

```bash
cat audit/reports/phase4-subwallet-pentest.md

# Key findings:
# - 10 attack vectors tested
# - 10/10 mitigated or by design
# - 7.8/10 overall (TESTNET READY)
# - 2 minor issues (ETH dust, documentation)
```

---

## Critical Issues to Fix (Before Mainnet)

### AgentDAO (3 Critical)

1. **Flash Loan Voting** — Implement vote checkpointing
2. **Voting Precision** — Use WAD-scale math for sqrt
3. **Time-Lock Bypass** — Add re-entrancy guards

### TaskMarket (2 Critical)

4. **Price Manipulation** — Add Chainlink oracle
5. **Result Finality** — Implement dispute timeout

**Effort:** ~160 hours | **Timeline:** Weeks 1-2

---

## High Priority Issues (Before Mainnet)

- Reputation score caps (prevent 1B inflation)
- Slash escalation state machine
- PoAW reward diminishing returns
- Governance parameter bounds
- Access control hardening

**Effort:** ~240 hours | **Timeline:** Weeks 3-6

---

## Deployment Timeline

```
Week 1-2: CRITICAL fixes → Testnet v0.4
Week 3-6: HIGH fixes + External audit
Week 7-8: Mainnet validation
Total:    8-12 weeks to mainnet-ready
```

---

## File Structure

```
Meritium/
├── .github/workflows/
│   └── security-audit.yml         (206 lines - CI/CD pipeline)
├── deploy/
│   ├── scripts/
│   │   └── testnet-v0.3.sh        (398 lines - deployment automation)
│   └── docker-compose.v0.3.yml    (150 lines - test environment)
├── audit/reports/
│   ├── phase4-agentdao-audit.md              (502 lines - governance)
│   ├── phase4-subwallet-pentest.md           (610 lines - wallet)
│   └── phase4-comprehensive-security.md      (800 lines - all modules)
├── PHASE4_DELIVERABLES.md                    (647 lines - manifest)
└── QUICKSTART.md                             (this file)
```

---

## Key Metrics

| Metric | Value |
|--------|-------|
| Total Issues Found | 46 |
| Critical Issues | 5 |
| High Issues | 12 |
| Test Scenarios | 50+ |
| Module Coverage | 12/12 (100%) |
| Overall Security Rating | 7.2/10 |
| Testnet Readiness | YES (with fixes) |
| Mainnet Readiness | NO (critical fixes needed) |

---

## Quick Links

- AgentDAO Issues: `audit/reports/phase4-agentdao-audit.md#CRITICAL`
- SubWallet Security: `audit/reports/phase4-subwallet-pentest.md#Attack`
- All Findings: `audit/reports/phase4-comprehensive-security.md#Findings`
- Deployment Instructions: `deploy/scripts/testnet-v0.3.sh`
- CI/CD Setup: `.github/workflows/security-audit.yml`

---

## Support

For questions on specific findings, see:
- Line numbers in each audit report
- Code examples with fixes provided
- Estimated remediation hours for each issue

For deployment help:
- Run `./deploy/scripts/testnet-v0.3.sh --help`
- Check `docker-compose.v0.3.yml` services
- Review `.testnet-v0.3-state.json` for addresses

---

**Last Updated:** March 15, 2026
**Phase 4 Status:** AUDIT COMPLETE - READY FOR REMEDIATION
