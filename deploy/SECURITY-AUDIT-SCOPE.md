# Meritium 主网安全审计 — Scope + 候选审计公司

> 主网清单 #6 — 第三方安全审计准备稿
>
> 版本 1.1 · 2026-05-11(2026-05-10 大量更新)
> 状态: **招标 ready** — RFP 模板 + 内部 self-review 完成,等创始人 fill 占位符发送
>
> **2026-05-10/11 关键更新:**
> - ✅ Phase 4.7 epoch boundary 验证(3 个边界全过,Option B oracle 实跑)
> - ✅ A9 `MERITIUM_STAKING_CONFIG` 真实落地(此前 doc drift,现在 staking_config 独立)
> - ✅ B5 排放减半 binary 部署完成(`HalvingAwareRewardOracle` 在跑着的 binary)
> - ✅ C4 ValidatorRegistry 端到端实测(V2 register → requestExit → claimExit 完整 lifecycle)
> - ✅ C++ idempotent snapshot patch (`staking_contract.cpp:1748`) — testnet 韧性
> - ✅ statesync 失败 RCA 文档化(deletion cache window limit)
> - 📄 新文档:`deploy/AUDIT-FIRM-PACKAGE/` (内部 self-review + RFP 模板)
> - 📄 新文档:`deploy/RUNBOOK-NEW-VALIDATOR.md` (运维实操经验)
> - 📄 新文档:`deploy/RUNBOOK-DISASTER-RECOVERY.md` (灾难恢复)
> - 📄 新文档:`deploy/M5-READ-PATH-RFC.md` (audit-period work 设计稿)

---

## 1. 为什么需要外部审计

Meritium 是 EVM Layer-1,主网上线后:
- 持有真实 MTC 经济价值(创世铸造 ~10% = 1 亿 MTC,后续 PoAW 排放至 10 亿上限)
- 创始人 5 节点(Tier 4)+ 12 个种子验证者掌握共识 stake
- 协议费 1% 进入 ProtocolFund 多签(创始人 + 2 社区委员)
- AgentDAO 二次方投票治理重大参数

任何下列代码缺陷 → **重大经济损失或链分裂**:
- C++ 执行层 system tx 路径误解码 → MTC 凭空铸造
- Rust BFT 共识漏洞 → 双签或停摆
- VRF placeholder → 验证者操控随机抽样
- ValidatorRegistry stake 取回顺序漏洞 → 错过 slash
- 多签 timelock 绕过 → 协议基金被提走

**外部审计是底线,不是 nice-to-have。**

---

## 2. 审计 Scope(优先级排序)

### 🔴 Tier 1 — 必须审(主网阻塞)

| 模块 | 文件 | LOC | 风险 |
|------|------|-----|------|
| **协议费 + Agent reward 系统交易** | `monad-fork/monad/category/execution/monad/{validate,execute}_system_transaction.cpp` | ~600 | C++ 直接 mint MTC,逻辑错误 = 凭空铸造 |
| **Rust 多 reward 验证 oracle** | `monad-fork/monad-bft/monad-system-calls/src/{validator.rs, agent_reward_contract.rs}` | ~800 | 决定每块铸造的合法性 |
| **ProtocolFund 多签** | `contracts/src/ProtocolFund.sol` | 217 | 持 1% 协议费,timelock 绕过 = 资金被盗 |
| **ValidatorRegistry** | `contracts/src/ValidatorRegistry.sol` | 280 | C4 主网 validator 注册中心,slash 路径 |
| **HalvingAwareRewardOracle** | `chain/meritium-node/src/lib.rs` (B5 部分) | ~100 | 排放减半 deterministic,validator 一致性 |
| **VRF schnorrkel 集成** | `chain/poaw-engine/src/vrf.rs` (M-02 后) | ~270 | 随机抽样可信度 |
| **Agent precompile `0x0101`** | `chain/precompile/agent_precompile.rs` | ~500 | EVM 系统合约扩展 |

**Tier 1 总计:** ~2,800 LOC

### 🟠 Tier 2 — 强烈建议(主网启动后追加)

| 模块 | 文件 | LOC | 风险 |
|------|------|-----|------|
| **AgentRegistry / TaskMarket / ReputationOracle** | `contracts/src/{Agent,TaskMarket,Reputation}*.sol` | ~600 | L6 Agent 协议层 |
| **SlashManager** | `contracts/src/SlashManager.sol`(待写) | ~200 | 跟 ValidatorRegistry 配对 |
| **AgentDAO** | `contracts/src/AgentDAO.sol`(待写) | ~400 | 二次方投票治理 |
| **PoAW 评分引擎** | `chain/poaw-engine/src/scoring.rs` | ~600 | 4D 评分公式数学 |
| **EmissionSchedule** | `chain/poaw-engine/src/emission.rs` | ~480 | 七阶段排放生命周期 |

**Tier 2 总计:** ~2,280 LOC

### 🟢 Tier 3 — 可选(余量充裕时)

| 模块 | 文件 | LOC | 风险 |
|------|------|-----|------|
| Heartbeat 防女巫 | `chain/poaw-engine/src/heartbeat.rs` | ~250 | 抗 spam |
| Sub-Wallet 智能合约钱包 | `contracts/src/SubWallet.sol`(待写) | ~300 | OpenClaw 持有 |
| 部署脚本 | `contracts/script/*.s.sol` | ~400 | 一次性,但参数错误 = 配置漂移 |

**Tier 3 总计:** ~950 LOC

### **总审计预算: 6,030 LOC**(Tier 1 + 2 + 3)

---

## 3. 审计公司候选(按 EVM L1 经验排序)

### 3.1 顶级(主网级 L1 多次审计 ≥ 5 个)

| 公司 | 优势 | 劣势 | 报价区间(估) |
|------|------|------|---------------|
| **Trail of Bits** | 美国一线,Solana/MakerDAO/Compound/Curve | 慢(8-12 周排期),贵 | $300k-500k |
| **OpenZeppelin Audits** | 跟 OZ contracts 库共生,Solidity 深 | 偏 contracts,Rust 弱 | $250k-450k |
| **Sigma Prime** | Lighthouse(Eth2 共识客户端审计经验) | 偏 Rust 共识,Solidity 一般 | $200k-400k |
| **Halborn** | 链原生(他们也运营节点) | 偏行业平均 | $150k-300k |

### 3.2 中级(EVM L2/L1 各 ≥ 3 次)

| 公司 | 优势 | 劣势 | 报价区间(估) |
|------|------|------|---------------|
| **Quantstamp** | 老牌,流程化 | 报告偏模板,深度一般 | $100k-250k |
| **Certik** | 速度快,有 dashboard | 业内争议(过去有漏审) | $80k-180k |
| **PeckShield** | 中文友好,亚太 | 偏 DeFi 漏洞而非共识 | $60k-150k |
| **SlowMist** | 中文,中国大陆联系便利 | 偏地域品牌 | $50k-130k |

### 3.3 专家级(单一领域)

| 公司/个人 | 领域 | 注 |
|-----------|------|---|
| **Least Authority** | 密码学(VRF / ZKP / signing) | M-02 schnorrkel 后专项审计候选 |
| **Cure53** | 浏览器 / web 攻击面 | Otterscan 前端审计(可选) |
| **Dedaub** | EVM 字节码深度 | C++ 执行层 + Solidity 字节码 |
| **Kudelski** | Hardware / 节点物理安全 | 主网启动后的 ops 审计 |

---

## 4. 推荐策略(分阶段)

### Phase A — 核心审计(主网启动 8-12 周前)

- **主审:** Trail of Bits / OpenZeppelin / Sigma Prime 之一(选最快档期)
- **范围:** Tier 1(~2,800 LOC)
- **预算:** ~$300k(主)+ ~$80k(VRF 专项给 Least Authority)
- **交付:** 完整 audit report + 所有 critical/high 修复 + retest

### Phase B — 全栈审计(主网启动 4-6 周前)

- **副审:** 第二家公司(交叉验证)— 推荐 Halborn / Quantstamp
- **范围:** Tier 1 fix verification + Tier 2(~2,280 LOC)
- **预算:** ~$150k
- **交付:** 二轮 report + 所有差异化 finding + 修复

### Phase C — 上线前 final pass(主网启动 1-2 周前)

- **执行:** 内部 + 1 个主审公司延时维持(retain)
- **范围:** Tier 3 + 任何 Phase A/B 后改动
- **预算:** ~$30k(retain rate)
- **交付:** 上线 sign-off

### **总审计预算: ~$560k USD ≈ ¥4M RMB**

---

## 5. 提前需要做的(给审计公司)

### 5.1 文档准备

- [x] `CLAUDE.md`(架构总览,本仓库根)
- [x] `deploy/MAINNET_BLOCKERS.md`(已知风险点)
- [x] `deploy/C4-VALIDATOR-REGISTRY-DESIGN.md`(C4 设计)
- [x] `deploy/M02-VRF-SCHNORRKEL-DESIGN.md`(M-02 设计)
- [ ] `docs/architecture-overview.md`(给审计员的 1-pager)
- [ ] `docs/threat-model.md`(STRIDE 自查)
- [ ] `docs/test-coverage-report.html`(forge coverage + cargo llvm-cov)
- [ ] `docs/code-of-conduct.md`(audit feedback 处理流程)

### 5.2 测试基础设施

- [ ] forge test:contracts/ 全过 + ≥95% 覆盖
- [ ] cargo test:chain/ 全过 + ≥80% 覆盖
- [ ] integration test:本地 testnet 跑 7 天无 panic
- [ ] fuzz harness:contracts/ 用 Echidna/Medusa,chain/ 用 cargo-fuzz

### 5.3 招标材料

- [ ] RFP(Request for Proposal)文档:scope + 时间表 + 预算
- [ ] NDA 模板(中英双版本)
- [ ] 已知问题清单(MAINNET_BLOCKERS.md 公开版)
- [ ] 代码访问机制(audit branch,可控可见性)

---

## 6. 风险控制 — 不外泄敏感

审计期间 audit firm 会拿到:
- 完整源码(包括未公开 modules)
- 测试网部署密钥(隔离的 audit-only key)
- 内部架构 doc

**绝不给:**
- 创始人主钱包私钥
- ProtocolFund 多签私钥
- 主网创世密钥(应在 audit 完成后 HSM 内生成)
- 团队个人信息(改用业务身份)

---

## 7. 验收条件 — audit "通过"的硬标准

报告至少包含:
- [ ] **0 个 Critical** 未修复
- [ ] **≤ 2 个 High** 风险接受(必须 documented + 缓解 in place)
- [ ] **所有 Medium** 修复或 explicit not-fix justification
- [ ] **Static analysis:** Slither + Mythril + Solhint 0 critical
- [ ] **Fuzz coverage:** Echidna 100k iter no invariant break
- [ ] **Sign-off** 由审计公司主分析师署名(非 junior)

---

## 8. 时间表(主网 2026-12-31 目标)

```
2026-09-01  开始 RFP / NDA 流程,选定 Phase A 审计公司
2026-09-15  Phase A audit 启动(Tier 1 scope)
2026-11-01  Phase A 主报告 + 修复 retest
2026-11-15  Phase B audit 启动(交叉 + Tier 2)
2026-12-01  Phase B 报告 + final retest
2026-12-15  Phase C 最后 pass + sign-off
2026-12-31  主网启动
```

**最早 RFP 启动: 2026-09-01,即从今天(2026-05-08)算起还有 ~16 周。**

---

## 9. 跟其它 mainnet checklist 项的关系

| 项目 | 状态 | 审计相关性 |
|------|------|-----------|
| #2 PoAW 真实评分 | 🚧 (B1 待) | Tier 2 审计依赖此完成 |
| #4 epoch validator | 🚧 (C4 设计) | Tier 1 审计依赖 C4 实施 |
| #6 第三方审计 | ❌ → 此文档准备阶段 | 本文档 |
| #10 VRF | ✅ schnorrkel 实施 | Least Authority 专审 |
| #11 排放减半 | 🚧 (B5 binary 待部) | Tier 1 audit Phase A |

---

## 10. 行动项(2026-05-11 状态)

| 项 | 状态 | 备注 |
|----|------|------|
| 1. RFP 模板 | ✅ 完成 | `deploy/AUDIT-FIRM-PACKAGE/02-RFP-TEMPLATE-{CN,EN}.md` |
| 2. 内部 self-review | ✅ 完成 | `deploy/AUDIT-FIRM-PACKAGE/01-CONTRACTS-SELF-REVIEW.md` (4 合约 ~20 个 finding) |
| 3. C4 ValidatorRegistry 端到端实测 | ✅ 完成 | V2 lifecycle commit `b583208` |
| 4. Threat model 自查 | ⏳ 部分 | self-review 含 implicit threat model;explicit STRIDE 文档可加 |
| 5. 创建 audit-only branch | ⏳ 待发 RFP 时执行 | `claude/audit-2026-09-baseline` 临时分支 |
| 6. 选 ≥3 家公司发送 | 🔴 阻塞 — 等创始人 | fill RFP 占位符 + 选公司 + 决定预算 |

**下一步:创始人填 RFP 占位符,发送给 ≥3 家公司,1 周内汇总 quotes。**
