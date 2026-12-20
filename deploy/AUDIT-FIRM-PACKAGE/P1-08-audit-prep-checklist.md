# P1-08: Release Candidate Differential Security Audit Prep

- **Date**: 2026-12-21 (re-baselined; original 2026-12-01)
- **Frozen commit**: `776b5c37fe999574db0ce0b1d0ad3fb36d2bfba0`
- **Protocol manifest**: `deploy/protocol/protocol-manifest.v1.json` (sha256=1ac6d30d...)
- **Purpose**: Scope freeze, threat model, known risks, and evidence matrix
  for third-party security audit.

> **Re-baseline note (2026-12-21)**: the original freeze at `2bfd22f` no longer
> resolves (the `meritium/chain-id-888-rust` branch was rewritten in December;
> see `deploy/P1-05-fork-patch-versioning.md` §4). Everything landed since then
> — M-13 (0x0101 state reads, 0x1004 retirement, 4700/2600 gas reprice) and the
> M-06 slash-filtering / registry-restart work — is now **in-scope**:
> - monad submodule `ba43936`, monad-bft submodule `139801fa`
> - 0x1004 system-call path is *removed* (proposer no longer emits registration
>   system txs); registration is sourced from AgentRegistry storage reads
> - 0x0101 gas repriced: 4700 (cold account SLOAD) / 2600 (cold slot SLOAD)
> - meritium-node test baseline moved to 124/124 (malformed-log isolation +
>   replay suites)

## 1. Scope Freeze

### In-scope (audit target)

| Component | Path | LOC | Tests |
|-----------|------|-----|-------|
| **Solidity contracts** | `contracts/src/` | ~5,200 | 365/365 |
| **SDK** | `packages/sdk/src/` | ~3,800 | 33/33 |
| **meritium-node** | `chain/meritium-node/src/` | ~4,900 | 124/124 |
| **poaw-engine** | `chain/poaw-engine/src/` | ~5,600 | 127/127 |
| **monad C++ patches** | `monad-fork/monad/` (14 patches) | ~2,600 diff | N/A (Linux only) |
| **monad-bft Rust patches** | `monad-fork/monad-bft/` (9 patches) | ~1,300 diff | 50/50 |
| **Deploy scripts** | `deploy/scripts/` | ~3,200 | 7/7 smoke |
| **Protocol manifest** | `deploy/protocol/` | — | 8/8 check |

### Out-of-scope

- Frontend/explorer (`packages/explorer/`) — UI only, no on-chain logic
- Monitor (`packages/monitor/`) — read-only observability
- Docs/fundraising — no code
- CI workflows — infrastructure, not protocol

## 2. Threat Model

### Assets to protect

| Asset | Threat | Impact | Mitigation |
|-------|--------|--------|------------|
| **MTC token supply** | Double-mint, inflation bug | Critical | Supply cap + emission schedule + 365 tests |
| **Agent rewards** | Steal/duplicate rewards | Critical | System tx validation + replay consistency |
| **Protocol fund** | Unauthorized withdrawal | High | 2-of-3 multisig + 48h timelock |
| **Validator set** | Sybil/centralization | High | ValidatorRegistry + stake requirements |
| **Agent identity** | Impersonation | High | Agent precompile + registry binding |
| **Vesting funds** | Early release/double-release | Medium | FounderVesting cliff + release logic |
| **Slash mechanism** | False slash/abuse | Medium | OnlySlasher + SlashManager validation |
| **Private keys** | Compromise | Critical | HSM/KMS (P1-04, BLOCKED) |

### Attack vectors

1. **Reentrancy**: All contracts use `nonReentrant` where ETH is sent
2. **Integer overflow**: Solidity 0.8.x checked arithmetic
3. **Access control**: 30+ functions with role-based restrictions
4. **Front-running**: Task market uses commit-reveal where applicable
5. **Oracle manipulation**: PoAW scoring has fixed formula + tier multipliers
6. **System tx forgery**: C++ validation + Rust oracle signing

## 3. Known Risks (for auditors)

| # | Risk | Severity | Status | Notes |
|---|------|----------|--------|-------|
| 1 | `src/upgrades/` 0% test coverage | Medium | 🟡 Partial | 30 tests added (91-98% coverage) |
| 2 | M-08 read path E2E not verified | High | 🔴 BLOCKED | Code complete, needs Linux + testnet |
| 3 | H-05 validator decentralization | High | 🔴 BLOCKED | 15+ validators needed |
| 4 | H-02 key concentration | High | 🔴 BLOCKED | Single server key storage |
| 5 | C++ build not verified on CI | Medium | 🟡 Partial | build-evidence.yml manual trigger |
| 6 | `no-unsafe-*` lint disabled in skill | Low | 🟡 Accepted | ethers.js dynamic API limitation |
| 7 | 69 eslint warnings (no-explicit-any) | Low | 🟡 Accepted | Type safety debt |
| 8 | M-13: 0x0101 gas reprice (4700/2600) + 0x1004 path removal | Medium | ✅ Merged | New precompile cost model + shrunk system-tx surface; verify no dangling 0x1004 references in validator/C++ sides |

## 4. Evidence Matrix

| Evidence | Path | Status |
|----------|------|--------|
| Contract tests | `forge test` | ✅ 365/365 |
| SDK tests | `npm test --workspace @meritium/sdk` | ✅ 33/33 |
| Rust tests | `cargo test --lib --tests` | ✅ 124/124 |
| Static analysis (Slither) | `contracts/SLITHER-TRIAGE-2026-09-15.md` | ✅ |
| Static analysis (Aderyn) | `deploy/AUDIT-FIRM-PACKAGE/03-STATIC-ANALYSIS-COVERAGE.md` | ✅ |
| Coverage report | Same as above | ✅ |
| Protocol check | `./deploy/scripts/protocol-check.sh` | ✅ 8/8 |
| Genesis validation | `python3 scripts/validate-genesis.py` | ✅ 11/11 |
| Anvil deploy smoke | `bash deploy/scripts/anvil-deploy-smoke.sh` | ✅ 7/7 |
| Permissions check | `bash deploy/scripts/check-permissions-config.sh` | ✅ 14/14 |
| Fork patch manifest | `deploy/P1-05-patch-manifest-draft.json` | ✅ |
| Release gate | `deploy/mainnet/P0-09-release-gate-hardening.md` | ✅ |

## 5. Audit Focus Areas (recommended)

1. **Economic invariants**: reward conservation, fee split, supply cap
2. **Access control**: 30+ permission-gated functions across 9 contracts
3. **Upgrade path**: MeritiumProxy + ProxyAdmin + UpgradeGuard
4. **System tx validation**: C++ execution layer + Rust oracle signing
5. **Vesting logic**: FounderVesting cliff + release
6. **Slash mechanism**: SlashManager + ValidatorRegistry

## 6. Deliverables Checklist

- [x] Scope freeze (commit `776b5c3`, re-baselined 2026-12-21)
- [x] Threat model (§2)
- [x] Known risks list (§3)
- [x] Evidence matrix (§4)
- [x] Audit focus areas (§5)
- [ ] Third-party auditor engagement (BLOCKED: RFP not sent)
- [ ] Audit report completion (BLOCKED: auditor engagement)
- [ ] Remediation of findings (BLOCKED: audit report)
