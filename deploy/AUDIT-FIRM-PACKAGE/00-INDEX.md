# Audit Firm Package — Index

**目的:** 一键给审计公司的资料包入口。NDA 签订后,把整个 `deploy/AUDIT-FIRM-PACKAGE/` 目录授权访问。

**最后更新:** 2026-05-11

---

## 文档清单

| # | 文档 | 用途 | 给谁 |
|---|------|------|------|
| 00 | `00-INDEX.md` (本文) | 总目录 | All |
| 01 | `01-CONTRACTS-SELF-REVIEW.md` | 内部自查报告(4 合约) | 主审 + Lead auditor |
| 02 | `02-RFP-TEMPLATE-CN.md` | 询价书模板(中) | 招标用 — 创始人填写发送 |
| 02 | `02-RFP-TEMPLATE-EN.md` | RFP template (EN) | International firms |
| 03 | `03-STATIC-ANALYSIS-COVERAGE.md` | 静态分析 + 覆盖率证据(2026-09-15) | Lead auditor |
| 04 | `P1-08-audit-prep-checklist.md` | 审计准备清单:scope 冻结 + 威胁模型 + 已知风险 + 证据矩阵 | Lead auditor + security team |

> 配套: `contracts/SLITHER-TRIAGE-2026-09-15.md` — Slither 全量分诊（High 逐条核实记录）。

## 跟其他文档的关系

```
deploy/SECURITY-AUDIT-SCOPE.md           ← 完整 scope + 候选公司
   │
   ├── deploy/AUDIT-FIRM-PACKAGE/        ← 此目录:NDA 后给审计公司的资料
   │    ├── 00-INDEX.md
   │    ├── 01-CONTRACTS-SELF-REVIEW.md
   │    └── 02-RFP-TEMPLATE-{CN,EN}.md
   │
   ├── deploy/MAINNET_BLOCKERS.md         ← 已知主网阻塞项
   ├── deploy/C4-VALIDATOR-REGISTRY-DESIGN.md
   ├── deploy/M02-VRF-SCHNORRKEL-DESIGN.md
   ├── deploy/M5-READ-PATH-RFC.md         ← C++ precompile 修复设计
   ├── deploy/RUNBOOK-NEW-VALIDATOR.md    ← 实操经验固化
   └── deploy/RUNBOOK-DISASTER-RECOVERY.md ← DR 流程(配套)
```

## 创始人 action checklist

发 RFP 给审计公司前:

- [ ] 把 `02-RFP-TEMPLATE-{CN,EN}.md` 里的 `[占位符]` 全部填写
- [ ] 决定预算 ceiling(参考 `SECURITY-AUDIT-SCOPE.md §3` 报价区间)
- [ ] 准备 NDA 模板(可用 OZ/ToB 提供的标准 NDA)
- [ ] 创建 GitHub audit-only branch + 邀请权限(audit firm 提供 GitHub handles)
- [ ] 选 ≥3 家公司发送(Tier 1: Trail of Bits / OpenZeppelin / Sigma Prime / Halborn,Tier 2: Quantstamp / Certik / PeckShield / SlowMist)

发送后:

- [ ] 5 个工作日跟进未回复方
- [ ] 收齐 ≥2 个 quote 后做横向对比
- [ ] 短名单 final pitch call(技术 + 商务)
- [ ] 签 contract + NDA
- [ ] 创建专属 Slack channel
- [ ] 启动 Phase A kickoff meeting
