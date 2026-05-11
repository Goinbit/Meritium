# Meritium Mainnet Security Audit — Request for Proposal (RFP)

> Template: fill `[bracketed]` placeholders before sending to candidate audit firms.
>
> **Recommended:** send to ≥3 firms (see `deploy/SECURITY-AUDIT-SCOPE.md §3` for shortlist) for competitive bids.

---

## To: [Audit Firm Name] Team

> Draft date: [YYYY-MM-DD]
> Sender: Meritium Founding Team — [Your Name] · [Your Email] · [Telegram/Signal handle]

### 1. Project Overview

**Project Name:** Meritium
**Project Type:** Web4.0 EVM Layer-1 blockchain (Monad fork + Agent first-class citizen extensions)
**Current Stage:** Testnet running full-feature since 2026-04-17, ~2.5 b/s stable. Mainnet launch target: 2026-12-31
**Token:** MTC, 1 billion hard cap, zero pre-mine, PoAW emission only
**Website:** [TBD / under maintenance]
**Repository:** https://github.com/Goinbit/Meritium (main repo, private — access after NDA)
**Fork base:** Monad (GPL-3.0, https://github.com/Goinbit/monad, public)

### 2. Audit Need

**Phase A (this RFP scope):** Tier 1 modules, ~2,800 LOC. Details in `SECURITY-AUDIT-SCOPE.md §2`.

Covers:
- Rust: `monad-bft` system transactions, Agent reward oracle, PoAW emission, VRF
- C++: `monad-fork/monad` execution layer system tx path, Agent precompile 0x0101
- Solidity: `contracts/src/*.sol` (ValidatorRegistry / ProtocolFund / AgentRegistry / IValidatorRegistry)

### 3. Expected Deliverables

1. ✅ Complete audit report (PDF + Markdown, bilingual EN/CN preferred)
2. ✅ Zero unfixed Critical / High findings
3. ✅ All Medium findings either fixed or explicit not-fix justification
4. ✅ Post-fix re-test sign-off
5. ✅ Slack/email Q&A channel during fix period
6. ✅ Lead auditor signature (not junior auditor)
7. ✅ Static analysis report (Slither + Mythril + Solhint for Solidity, clippy for Rust)
8. ✅ Fuzz testing report (Echidna 100k iter, no invariant break)

### 4. Timeline

| Phase | Window |
|-------|--------|
| RFP response | 5 business days from receipt |
| Negotiation + NDA | 2 weeks from [YYYY-MM-DD] |
| Phase A audit kickoff | [YYYY-MM-DD] (recommended 2026-09-15) |
| Main report delivery | 6-8 weeks after kickoff |
| Fix + retest | 2 weeks after report |
| Sign-off | [YYYY-MM-DD] (recommended 2026-11-01) |

### 5. Budget Guidance

Our budget ceiling: **[$XXX,000 USD]** (please provide precise quote + optimization suggestions).

We understand top-tier firms may exceed this. Please provide:
- Standard quote (full scope)
- Tier-1 only quote (priority scope)
- Time/price trade-off options (split into multiple phases)

### 6. Pre-audit Work Completed

To save audit time (and mutual cost), we have already:

- [x] Internal self-review report (`deploy/AUDIT-FIRM-PACKAGE/01-CONTRACTS-SELF-REVIEW.md`)
- [x] Complete audit scope doc (`deploy/SECURITY-AUDIT-SCOPE.md`)
- [x] Major architecture design docs (`deploy/C4-VALIDATOR-REGISTRY-DESIGN.md`, `M02-VRF-SCHNORRKEL-DESIGN.md`, `M5-READ-PATH-RFC.md`)
- [x] Mainnet blockers checklist (`deploy/MAINNET_BLOCKERS.md`)
- [x] Operational runbooks (`deploy/RUNBOOK-NEW-VALIDATOR.md`)
- [x] Complete testnet end-to-end validation (epoch boundaries, validator register/exit lifecycle)
- [x] CI / CD test pipeline (forge test + cargo test)
- [x] Coverage report (target ≥95% contracts / ≥80% chain)

All above accessible after NDA.

### 7. Known Issues — Transparent Disclosure

We honestly know (and welcome you to confirm / refute / extend):

1. **AgentRegistry stake refund issue** — see self-review §AR-C-01
2. **ProtocolFund cancel single-point DoS** — see §PF-H-01
3. **VRF schnorrkel integration is new code** — needs Least Authority-level specialist audit (we can sub-contract)
4. **C++ execution layer system tx path ≈ 600 LOC modifications** — we deviated from Monad upstream; any deviation requires audit
5. **statesync C++ deletion cache window limit** — already documented (not audit scope, but needs mainnet runbook)

### 8. Team Cooperation Commitments

- 1 weekly sync meeting during main audit (Asia/Beijing TZ-friendly time)
- 24h response to critical finding queries
- Dedicated technical contact: [Your Name/Telegram]
- Full source access + post-NDA testnet RPC access
- Live network env to reproduce audit findings

### 9. Evaluation Criteria (our selection scoring)

| Dimension | Weight |
|-----------|--------|
| EVM L1 consensus audit experience (≥3 mainnet chains) | 30% |
| C++/Rust multi-language capability (Meritium is mixed stack) | 25% |
| Report depth + evidence (past audit samples) | 20% |
| Price + timing flexibility | 15% |
| Lead auditor credentials + team continuity | 10% |

### 10. Next Steps

By [YYYY-MM-DD], please reply with:

1. Interest in this project?
2. NDA template + pre-RFP due diligence requirements list
3. Initial quote range (details can be refined post-NDA)
4. Expected start date + project duration
5. Lead auditor resume (LinkedIn / GitHub OK)
6. ≥2 L1 project audit case studies from past 2 years

Contact:

- Email: [your-email@meritium.network]
- Telegram: [your-handle]
- WeChat (CN): [wechat handle]
- Timezone: [Asia/Beijing GMT+8]

---

### Attachments (provided post-NDA)

A. `deploy/SECURITY-AUDIT-SCOPE.md` — Full audit scope (LOC breakdown + Tier 1/2/3)
B. `deploy/AUDIT-FIRM-PACKAGE/01-CONTRACTS-SELF-REVIEW.md` — Internal self-review
C. On-chain deployed addresses (testnet — mainnet post-audit)
D. CLAUDE.md (project master doc, ~30K tokens)
E. `monad-fork/INTEGRATION_BLUEPRINT.md` — Monad fork modification log

---

**Looking forward to your reply — let's safely launch Meritium to mainnet together.**

Meritium Founder
[Your Name]
[YYYY-MM-DD]
