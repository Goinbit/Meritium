# Meritium 审计工件索引（2026-11-11）

- **基线日期**：2026-11-11（后续执行窗口持续更新）
- **入口**：`00_synthesis.md`（总报告）
- **门禁**：`deploy/scripts/protocol-check.sh`（manifest + SDK 新鲜度 + 漂移扫描 + 合约产物对账 + blockers/waiver）

## 报告与结论

| 文件 | 内容 |
|---|---|
| `00_synthesis.md` | 总报告、可行性评级、路线图、进展补充 |
| `A1_protocol_chain.md` | 协议/共识/oracle/M5-M8 审计 |
| `A2_contracts_economics.md` | 合约/经济/治理审计 |
| `A3_infra_secops.md` | 基础设施/安全运维/CI 审计 |
| `A4_product_ecosystem.md` | 产品/生态/DevEx 审计 |
| `A5_redteam.md` | 对抗性复核与发布否决项 |
| `decision_log.md` | 决策 D-001~D-006、待决 O-001~O-007 |
| `execution_backlog.md` | P0/P1/P2 任务与验收标准 |

## 执行计划与规范

| 文件 | 内容 |
|---|---|
| `P0-03-consumer-status.md` | manifest 消费者对齐矩阵与发布门禁行为 |
| `P0-04-replay-consistency-plan.md` | 确定性重放计划与测试向量 |
| `P0-05-indexer-reliability-plan.md` | TaskRewardSignal 索引可靠性计划（确认深度/幂等/重组/游标） |
| `P0-05-implementation-gap-analysis.md` | 索引器实现差距分析（基于 lib.rs 代码定位） |
| `M-06-strategy-options.md` | epoch_length workaround 策略选项（O-007） |
| `M-06-implementation-checklist.md` | M-06 实施清单（A/B/C，D-008 已执行 Option B 代码恢复，待验证闭环） |
| `M06-epoch-boundary-validation-runbook.md` (deploy/mainnet) | M-06 epoch-boundary 验证 runbook（Option B 证据收集） |
| `P0-09-release-gate-hardening.md` | 发布门禁强化计划与已实现增量 |
| `P1-05-fork-patch-versioning.md` | monad-fork 补丁集版本化与升级手册草案 |
| `P1-08-audit-prep-checklist.md` | 发布候选差量安全审计准备清单 |
| `P1-02-permissions-matrix-template.md` | 合约权限矩阵与主网配置清单模板 |
| `deploy/prometheus-rules/meritium-metrics-mapping.md` | P0-08 指标占位与目标映射草案 |
| `M08-e2e-evidence-template.md` | M-08 E2E 证据模板 |
| `O-001-env-assessment-47.107.70.183.md` | 服务器适用性评估 |
| `protocol-release-candidate-checklist.md` | RC 发布核对清单 |
| `protocol-release-bundle-schema.md` | 发布 Bundle 结构规范 |
| `deployment-evidence-spec.md` | 可信部署证据规范（local/testnet/mainnet 分类与验证步骤） |

## 关键脚本（仓库内）

| 脚本 | 作用 |
|---|---|
| `deploy/scripts/validate-protocol-manifest.sh` | manifest 结构与一致性校验 |
| `deploy/scripts/sync-protocol-manifest-sdk.mjs` | 生成 `packages/sdk/src/protocol.ts` |
| `deploy/scripts/protocol-check.sh` | 发布门禁汇总（含 waiver） |
| `deploy/scripts/check-contract-artifacts.sh` | 合约部署产物 vs manifest 对账 |
| `deploy/scripts/record-deployment-evidence.sh` | 按证据规范生成部署证据记录（可选链上验证） |
| `deploy/scripts/emit-release-metadata.sh` | 生成发布元数据（绑定 manifest hash、commit/submodule、waivers） |
| `deploy/scripts/sync-protocol-manifest-configs.sh` | 同步 `deploy/config` 中 protocol-manifest hash/version marker |
| `deploy/scripts/check-release-metadata.sh` | release metadata 结构与 manifest hash 一致性检查（草案） |
| `deploy/scripts/check-alert-rules.sh` | Prometheus 告警规则语法检查（promtool best-effort） |
| `deploy/scripts/check-deployment-evidence.sh` | 部署证据记录基础校验（class/chain/local-suspected 启发式） |
| `deploy/scripts/check-permissions-config.sh` | P1-02 权限/配置离线一致性检查脚手架（可选 on-chain） |
| `deploy/mainnet/permissions-assertions.example.json` | P1-02 链上权限断言配置示例（部署后校验输入） |
| `deploy/scripts/collect-fork-diff.sh` | P1-05 monad-fork 子模块状态/diff 快照采集脚本 |
| `deploy/scripts/release-readiness-snapshot.sh` | P0-09/P1-08 本地门禁/证据快照聚合脚本（非 E2E/运行闭环证明） |
| `reports/audit/2026-11-14/fork-diff/` | P1-05 子模块 diff/status/patch 快照产物（2026-11-14 采集） |
| `reports/audit/audit-package/README.md` | P1-08 审计材料包目录脚手架与打包规则 |
| `reports/audit/audit-package/04_tests_evidence/EVIDENCE_MATRIX_TEMPLATE.md` | P1-08 测试/证据矩阵模板 |
| `reports/audit/audit-package/00_scope_and_baseline/SCOPE_FREEZE_TEMPLATE.md` | P1-08 审计范围冻结模板 |
| `reports/audit/2026-11-11/P1-05-patch-manifest-draft.json` | P1-05 fork patch manifest 草案（待验证/冻结） |
| `.github/workflows/release-candidate.yml` | RC 门禁 workflow 草案（manifest/blockers/artifacts/metadata，E2E 证据占位） |
| `deploy/scripts/check-mainnet-blockers.sh` | 主网阻塞门禁（M-01~H-07 等） |

## 当前状态速览

- **Manifest 校验**：PASS=33 FAIL=0 WARN=0（协议/SDK/漂移/产物/config marker/hash 绑定）
- **发布门禁**：PASS=6 FAIL=0 WARN=0（M-06 waiver 已移除；blockers gate 通过。`protocol-check` 输出仍显示 artifact 相关 WARN 文本但 summary 计数为 0；MainnetDeploy 广播为本地产物/evidence `local-suspected` 仍需治理）
- **未清零阻塞**：M-06（**代码已恢复 50k，PENDING epoch-boundary 验证证据**）、M-08（环境阻塞）、H-05/H-07（运维阻塞）
- **待决/待闭环**：O-001（环境）、O-002（验证者扩容）、O-003（索引形态）、O-004（manifest 生成）、O-005（外部审计）、O-006（网络定位）；O-007 已执行 B/D-008（待验证闭环）

## 重要发现（2026-11-11 ~ 2026-11-13）

1. **M-06 文档/代码漂移**：Meritium mainnet/testnet 仍为 `epoch_length=1_000_000`，原 RESOLVED 表述不实 → 已纠正为 PARTIAL/TRACKED，并提供显式 waiver 机制（CI 门禁可放行但不可静默）。
2. **MainnetDeploy 广播为本地产物（已取证）**：`contracts/broadcast/MainnetDeploy.s.sol/888/run-latest.json` 全部 18 合约地址匹配 Anvil 确定性 CREATE 序列（deployer `0xf39f...`）。已生成 `deploy/deployments/mainnet-broadcast-latest.evidence.json`（`class=local-suspected`）并在 `deploy/deployments/README.md` 归档；`check-contract-artifacts.sh` 现校验伴随证据记录。**当前仓库内无可信主网部署证据。**
3. **协议常量漂移**：SDK/explorer/validator-cli/skill 历史硬编码 `5067843` 与旧预编译 `0x10` → 已对齐 manifest（wallet-cli BIP44 为例外）。
