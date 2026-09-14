# Meritium 主网安全审计 RFP(询价书)— 中文版

> 模板:复制后填写 `[占位符]` 字段,发给候选审计公司。
>
> **建议同时发给 ≥3 家公司**(详见 `deploy/SECURITY-AUDIT-SCOPE.md §3`)以便价格/档期比较。

---

## 致:[审计公司名称] 团队

> 草拟日期:[YYYY-MM-DD]
> 发件:Meritium 创始团队 — [你的姓名] · [你的联系邮箱] · [Telegram/Signal handle]

### 1. 项目简介

**项目名称:** Meritium
**项目类型:** Web4.0 EVM Layer-1 区块链(Monad fork + Agent 一等公民扩展)
**当前阶段:** Testnet 全功能运行(2026-04-17 启动,~2.5 b/s 稳定),主网启动目标 2026-12-31
**代币:** MTC,10 亿硬顶,零预挖,PoAW 排放
**官网:** [尚未公开 / 维护中]
**仓库:** https://github.com/Goinbit/Meritium (主仓,private — 审计 NDA 后访问)
**Fork base:** Monad (GPL-3.0,https://github.com/Goinbit/monad,public)

### 2. 审计需求

**Phase A(本次招标范围)**:Tier 1 模块,约 2,800 LOC。详见附件 `SECURITY-AUDIT-SCOPE.md §2`。

涵盖:
- Rust:`monad-bft` 系统交易、Agent reward oracle、PoAW emission、VRF
- C++:`monad-fork/monad` 执行层 system tx 路径、Agent precompile 0x0101
- Solidity:`contracts/src/*.sol`(ValidatorRegistry / ProtocolFund / AgentRegistry / IValidatorRegistry)

### 3. 期望交付物

1. ✅ 完整 audit report (PDF + Markdown,中英双语首选)
2. ✅ 0 个 Critical / High 未修复
3. ✅ 所有 Medium 修复或 explicit not-fix justification
4. ✅ 修复后 re-test sign-off
5. ✅ 修复期间 Slack/邮件答疑通道
6. ✅ 主审分析师署名(非 junior auditor)
7. ✅ Static analysis 报告(Slither + Mythril + Solhint,Rust 用 clippy)
8. ✅ Fuzz testing 报告(Echidna 100k iter no invariant break)

### 4. 时间表

| 阶段 | 时间窗口 |
|------|---------|
| RFP 收件回复 | 收到本邮件后 5 个工作日内 |
| 商务谈判 + NDA 签订 | [YYYY-MM-DD] 起 2 周 |
| Phase A audit 启动 | [YYYY-MM-DD](建议 2026-09-15) |
| 主报告交付 | audit 启动后 6-8 周 |
| 修复 + retest | 报告后 2 周 |
| Sign-off | [YYYY-MM-DD](建议 2026-11-01) |

### 5. 预算指引

我方预算上限:**[$XXX,000 USD]**(请给精确报价 + 优化建议)。

我们了解顶级公司可能高于此预算 — 请同时给:
- 标准 quote (full scope)
- Tier-1 only quote (priority scope)
- 时间/价格 trade-off 选项(可分多 phase)

### 6. 我方已完成的 pre-audit 工作

为节省审计时间(也节省双方成本),我们已经:

- [x] 内部 self-review 报告(`deploy/AUDIT-FIRM-PACKAGE/01-CONTRACTS-SELF-REVIEW.md`)
- [x] 完整 audit scope 文档(`deploy/SECURITY-AUDIT-SCOPE.md`)
- [x] 主要架构设计稿(`deploy/C4-VALIDATOR-REGISTRY-DESIGN.md`, `M02-VRF-SCHNORRKEL-DESIGN.md`, `M5-READ-PATH-RFC.md`)
- [x] 主网 blocker 清单(`deploy/MAINNET_BLOCKERS.md`)
- [x] 运维 runbook(`deploy/RUNBOOK-NEW-VALIDATOR.md`)
- [x] 完整 testnet 端到端实测(包括 epoch 边界、validator 注册/退出 lifecycle)
- [x] CI / CD 测试 pipeline (forge test + cargo test)
- [x] Coverage 报告(目标 ≥95% contracts / ≥80% chain)

所有上述材料在 NDA 后授权访问。

### 7. 已知问题透明声明

我们诚实地知道(并欢迎你们 confirm / refute / extend):

1. **AgentRegistry stake refund 问题** — 详见 self-review §AR-C-01
2. **ProtocolFund cancel 单点 DoS** — 详见 §PF-H-01
3. **VRF schnorrkel 集成是新代码** — 需要 Least Authority 级别专审(可推荐 sub-contractor)
4. **C++ 执行层 system tx 路径修改 ≈ 600 LOC** — 我们修改了 Monad upstream,任何 deviation 都要审计
5. **statesync C++ deletion cache window 限制** — 已 documented (不是 audit scope,但需要 mainnet runbook)

### 8. 团队配合承诺

- 主审期间每周 1 次同步会议(Asia/Beijing TZ 友好时间)
- 24h 内回复关键 finding 的质询
- 提供专属技术联系人:[你的姓名/Telegram]
- 完整源码访问 + NDA 后 testnet RPC 访问
- 实测网络环境复现 audit 发现的 issue

### 9. 评估维度(我方选择标准)

| 维度 | 权重 |
|------|------|
| EVM L1 共识审计经验(≥3 个公链项目) | 30% |
| C++/Rust 多语言能力(Meritium 是混合栈) | 25% |
| 报告深度 + 实证(过去 audit 样本) | 20% |
| 价格 + 时间灵活性 | 15% |
| 主审分析师资质 + 团队 continuity | 10% |

### 10. 下一步

请在 [YYYY-MM-DD] 前回复以下信息:

1. 是否对此项目感兴趣?
2. NDA 模板 + 预 RFP 的 due diligence 需求清单
3. 初步报价区间(细节可在 NDA 后细化)
4. 期望启动日期 + 项目周期
5. 主审分析师简历(LinkedIn / GitHub 即可)
6. 过去 2 年 L1 项目审计案例 ≥ 2 个

联系:

- 邮件:[your-email@meritium.network]
- Telegram:[your-handle]
- 中文沟通:[wechat/signal handle]
- 时区:[Asia/Beijing GMT+8]

---

### 附件(NDA 后提供)

A. `deploy/SECURITY-AUDIT-SCOPE.md` — 完整审计范围(LOC breakdown + Tier 1/2/3)
B. `deploy/AUDIT-FIRM-PACKAGE/01-CONTRACTS-SELF-REVIEW.md` — 内部自查
C. 链上部署地址清单(testnet — 主网 audit 后部署)
D. CLAUDE.md(项目总览,~30K tokens)
E. `monad-fork/INTEGRATION_BLUEPRINT.md` — Monad fork 改动清单

---

**期待你们的回复,共同把 Meritium 安全送上主网。**

Meritium 创始人
[你的姓名]
[YYYY-MM-DD]
