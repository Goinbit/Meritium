# Meritium 深度可行性审计总报告（多 Agent 协同）

- **日期**：2026-11-11
- **审计方式**：多 Agent 并行分域审计 + 交叉质询 + 对抗性复核 + 总协调合成（A0-A5）
- **范围**：协议/链（Monad fork + PoAW/oracle）、智能合约与经济、基础设施与安全运维、产品与生态、工程交付
- **证据基线**：`CLAUDE.md`、`AGENTS.md`、`deploy/MAINNET_BLOCKERS.md`、`chain/`、`contracts/`、`deploy/`、`packages/`、`.github/workflows/ci.yml`、`reports/99_final_synthesis.md`、`MULTI_AGENT_WORKFLOW.md`、Git 历史与目录实测
- **限制**：本轮未在本机执行 Rust/C++/Foundry 全量构建与链上 E2E；结论以代码/文档/门禁脚本/历史运行记录为主，E2E 相关项标记为待验证。

## 1. 执行摘要

Meritium 已形成从 Monad fork 到 Agent-native 经济闭环的**工程化原型**：链侧具备 oracle/系统交易抽象与 TaskRewardSignal 索引桥接基础，合约域覆盖注册-任务-声誉-惩罚-治理-钱包-金库-验证者注册，部署与运维资产（脚本/runbook/监控/阻塞门禁）较丰富。

当前**不建议宣称主网就绪**。主要差距集中在三点：
1. **确定性与闭环证据不足**：M-08（0x0101 读路径）代码完成但待 Linux/E2E；奖励从事件到出块注入的全链路需同输入重放一致性证明。
2. **去中心化未达成**：H-05 仍为同 identity 双机 HA，非独立验证者集合；BFT/治理安全边界被高估风险存在。
3. **可恢复性未完全闭环**：H-07 部分完成，缺标准化完整快照、跨机恢复常态化与长期可 blocksync peer 保障。

## 2. 总体可行性评级

| 维度 | 评级 | 结论 |
|---|---:|---|
| 协议/链技术可行性 | 7.5/10 | 路线正确、抽象合理；需 E2E 与确定性回归证据 |
| 合约/经济可行性 | 7.0/10 | 域覆盖完整；需跨层不变量、权限最小化与参数校准 |
| 运维/安全可行性 | 5.5/10 | 可运行但对环境与人工依赖高；韧性不足 |
| 生态/产品可行性 | 6.0/10 | 组件齐但成熟度不均；契约漂移与黄金路径待固化 |
| **主网发布可行性（当前）** | **5.0/10（有条件）** | 适合受控测试网/邀请制试运行，不适合直接主网发布 |

## 3. 跨域共识结论

1. **事实源必须统一**：链上执行、oracle 输入、合约状态、SDK/配置必须绑定同一协议 manifest 与版本。
2. **“完成”必须可复现**：凡涉及共识/资金/状态读取的能力，需链上或自动化 E2E 证据，文档状态与门禁脚本同步。
3. **先韧性后扩张**：优先清零 H-05/H-07/M-08 与发布门禁，再扩大 PoAW 复杂度与生态推广。
4. **Fork 维护是长期成本中心**：`monad-fork`（Rust+C++）补丁需版本化、最小化并建立专门回归流水线。

## 4. P0/P1 优先建议

### P0（主网前）
- 建立共识输入规范与同输入重放一致性测试（奖励/审计/验证 system tx 字节级一致）。
- 完成 M-08 Linux/E2E 并纳入 release gate；冻结 0x0101/Agent 状态读写契约。
- 落地 H-05：≥3 独立验证者身份/主机/密钥/运营方，验证者集切换与故障演练。
- 落地 H-07：标准化完整快照 + 跨机恢复演练 + 常态 blocksync peer，明确 RTO/RPO。

### P1（稳定与规模化前）
- 统一 `protocol-manifest`（chain id、系统地址、precompile、事件 ABI、配置 schema）。
- 建立 L1-L4 CI/CD（含 Linux x86 自托管 3 节点 devnet 冒烟与恢复演练）。
- 协议语义可观测性：system tx 守恒、oracle 缺失/延迟、验证者参与度、状态校验告警。
- 权限/升级/密钥全链路威胁建模与最小权限收敛。

## 5. 30/60/90 天路线图

| 阶段 | 目标 | 退出标准 |
|---|---|---|
| 0-30 天 | 证据闭环与契约统一 | M-08 E2E 通过；manifest v1；3 节点 devnet 自动冒烟；黄金路径 demo 可复现 |
| 31-60 天 | 韧性与安全 | H-05 首批独立验证者上线；H-07 恢复演练通过；CI L3/L4；密钥/权限审计整改 |
| 61-90 天 | 发布候选 | 主网候选配置冻结；外部审计包就绪；公开状态/指标页；邀请制生态验证 |

## 5b. 进展补充（2026-11-11 ~ 2026-11-13 执行窗口）

- **P0-03**：协议 manifest v1 + 校验器 + CI `protocol-check` + blockers 集成 + SDK 派生模块 + 多包源码对齐 + SDK 新鲜度/漂移扫描/产物与 evidence 对账 + `manifest.sha256` 与配置 marker 绑定 + `emit-release-metadata.sh`；当前 manifest 校验 **PASS=33 FAIL=0 WARN=0**，发布门禁 **PASS=6 FAIL=0 WARN=0**（M-06 waiver 已移除，blockers 通过；artifact 本地产物 WARN 文本仍输出）。状态见 `P0-03-consumer-status.md`。
- **P0-04**：`deterministic_replay.rs` / `bundle_replay.rs` / `system_tx_replay.rs`（含 0x1001-0x1003 编码与有序 batch 重放）与计划已就绪，待目标环境运行。
- **M-06/O-007 (D-008, 确认推进)**：执行 **Option B 代码配置恢复**——`MERITIUM_MAINNET/TESTNET_CHAIN_CONFIG.epoch_length` 由 `1_000_000` → `50_000`，移除 M-06 waiver；状态 **CODE UPDATED / PENDING VALIDATION**（需 epoch-boundary/validator-set/多 epoch/重启恢复证据后方可 RESOLVED）。
- **部署证据**：MainnetDeploy 广播归档为 `local-suspected` evidence；仓库内无可信主网部署证据。
- **M-08/O-001**：`47.107.70.183` 不适用于 M-08；需合格 x86 环境。
- **H-05/H-07**：未完成，需独立验证者与恢复/peer 闭环。

## 6. 子报告索引

- `A1_protocol_chain.md` — 协议、共识、PoAW/oracle、M5/M8 可行性
- `A2_contracts_economics.md` — 合约、经济模型、治理与资金安全
- `A3_infra_secops.md` — 部署、运维、监控、恢复、CI/CD、安全
- `A4_product_ecosystem.md` — SDK/Skill/钱包/浏览器/文档与开发者体验
- `A5_redteam.md` — 对抗性复核、失败场景与否决项
- `decision_log.md` — 关键决策与待决事项
- `execution_backlog.md` — 可执行任务清单与验收标准

---
*本报告为当前快照审计结论；任一 P0 状态变化后应更新子报告与 blockers 状态。*

### 新增发现（2026-11-12 窗口）
- **合约产物对账**：`check-contract-artifacts.sh` 发现 `contracts/broadcast/MainnetDeploy.s.sol/888/run-latest.json` 全部合约地址匹配 **Anvil/Hardhat 确定性 CREATE 序列**，高度疑似本地部署产物，**不能作为真实主网部署证据**；该广播链 id=888 与 manifest mainnet 一致，但地址不可信。
- **发布门禁闭环**：`protocol-check.sh` 汇总 manifest/SDK/漂移/产物/blockers+waiver，接入 CI；有 waiver 时 PASS，无 waiver 时正确 FAIL。
