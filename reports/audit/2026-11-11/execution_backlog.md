# 执行待办清单（Execution Backlog）

- **来源**：`reports/audit/2026-11-11/00_synthesis.md` 及 A1-A5 子报告
- **用法**：按 P0/P1/P2 推进；每项完成必须附证据链接/路径；状态建议 `TODO / DOING / BLOCKED / DONE`
- **角色占位**：Owner 可替换为具体人员或 Agent

## P0 — 主网前必须（正确性 / 去中心化 / 可恢复性）

| ID | 任务 | 关联 | Owner | 依赖 | 验收标准 | 证据 | 状态 |
|---|---|---|---|---|---|---|---|
| P0-01 | 搭建 Linux x86 E2E 验收环境（可复现） | M-08, A1-R1, A3-R4 | A1/A3 | 机器/权限（O-001） | 可一键构建并运行 1/3 节点测试流程 | 构建日志、镜像/二进制 hash | BLOCKED |
| P0-02 | 完成 M-08 读路径 E2E：注册后 0x0101/RPC 可查、重启持久化 | M-08 | A1 | P0-01 | `MAINNET_BLOCKERS.md` M-08 转 ✅，附区块/RPC/测试输出 | `deploy/mainnet/M08-e2e-acceptance-runbook.md`, `reports/audit/2026-11-11/M08-e2e-evidence-template.md` | BLOCKED |
| P0-03 | 定义共识可见输入与 `protocol-manifest` v1 | A1-R2/R3, A4-R1 | A1/A4 | - | chain/contracts/sdk/deploy 引用同一 manifest；CI 校验通过 | manifest/readme/validator + `deploy/protocol/manifest.sha256` hash 绑定 + CI/blockers 集成 + SDK `protocol.ts` 同步 + `packages/explorer`/`validator-cli`/`skill` 源码常量对齐 + validator 漂移扫描/SDK 新鲜度/配置 marker 校验(PASS=33)；`deploy/config` 标记受校验 + `sync-protocol-manifest-configs.sh` 可同步；新增 `P0-03-consumer-status.md`、`protocol-release-candidate-checklist.md`、`protocol-release-bundle-schema.md`、`deployment-evidence-spec.md`；`protocol-check.sh` + `check-contract-artifacts.sh`（含伴随 evidence 校验）接入 CI；`emit-release-metadata.sh` 绑定 manifest hash/commit/submodule/waivers；MainnetDeploy 广播已归档为 `deploy/deployments/mainnet-broadcast-latest.evidence.json` (`local-suspected`)；仍待节点/共识配置层版本化绑定与可信主网部署证据 | DOING |
| P0-04 | 实现奖励/审计/验证 system tx 同输入重放一致性测试 | A1-R2/R3 | A1 | P0-03 | N 块样本字节级/语义级一致；纳入 CI | `chain/meritium-node/tests/deterministic_replay.rs` + `tests/bundle_replay.rs` + `tests/system_tx_replay.rs`；2026-11-26 本地运行通过（deterministic 7、bundle 4、system-tx 4），已修复 alloy/API 漂移，并随 `meritium-node-check` 纳入每次 push/PR CI。2026-12-21 补 `tests/n_block_replay.rs` 8 用例（N 块序列字节级一致、halving 单调性、pending-batch 确定性、重启续传、空块、99:1 费用拆分不变量、halving 边界），meritium-node 124/124 | DONE |
| P0-05 | TaskRewardSignal 索引可靠性加固（确认深度/幂等/重组策略/游标） | A1-R2, A5 | A1 | P0-03 | 漏采/重复/重启场景测试通过；监控指标可见 | `P0-05-indexer-reliability-plan.md` + `P0-05-implementation-gap-analysis.md`；`chain/meritium-node/src/lib.rs` 部分实现：cursor v3、safe-head(+store)、continuity checked(+store + indexer checked-tick scaffold)、block-aware store 去重/索引/裁剪、SeenLogStore 内存/文件(v2, 含 prune_at_or_after reorg hook)、rewind/reset_continuity、pending-batch reorg helpers、`TaskRewardSignalIndexMetrics` 脚手架。2026-11-29 补齐 transactionIndex 解码与稳定排序，新增 T6 失败不推进游标、T7 malformed log 原子失败并计数、T8 乱序规范化测试；修复 seen-store 先持久化键后解码导致失败重试丢奖励的问题，改为 pending batch 提交后再记录 seen keys；修正多区块部分失败时游标与连续性哈希不同步的问题。meritium-node 当前本地 **92/92**，txpool 50/50、txpool-executor 12/12、system-calls 13/13 于 2026-11-26 通过，并随 `meritium-node-check` 纳入 CI。新增 `indexer_runner.rs`（2026-12-01）：生产接线层 `TaskRewardSignalRunner` —— cursor 持久化(v3 JSON atomic)、文件级 seen-log store 跨重启去重、指标累积、reorg 检测钩子、confirmation depth 生产执行。4 个单测覆盖 cursor 恢复/全新启动/run+persist/指标。2026-12-21 本地缺口清零：RPC 重试/backoff（`retry_with_backoff`）、指标 OTLP/Prometheus 导出（`metrics_exporter.rs`）、malformed-log 隔离告警（`TaskRewardSignalRunner` quarantine JSONL + `meritium_indexer_malformed_logs` 指标，3 个新单测）；仅剩目标环境 T1–T8 验证 | BLOCKED（目标环境） |
| P0-06 | H-05 独立验证者扩容至 ≥3（不同身份/主机/密钥/运营） | H-05, A3-R1 | A3 | O-002 | 链上/配置可验证 unique identities；故障演练通过 | 节点信息+演练报告 | TODO |
| P0-07 | H-07 完整快照与跨机恢复闭环（含 peer blocksync） | H-07, A3-R2 | A3 | P0-01 | 标准快照格式、校验、恢复演练通过；RTO/RPO 记录 | 快照元数据+演练记录 | TODO |
| P0-08 | 协议语义监控与告警：system tx 守恒、协议费、oracle 健康 | A1/A3/A5 | A3 | P0-03 | 面板与告警规则上线；异常可触发通知/阻断 | `deploy/prometheus-rules/meritium-protocol-alerts.yml`（draft）+ `meritium-metrics-mapping.md` + `deploy/scripts/check-alert-rules.sh`（promtool best-effort）。2026-12-21 补齐：`meritium_indexer_malformed_logs` 进映射表 + 新增告警规则 `MeritiumIndexerMalformedLogsQuarantined`（isolation 触发即告警）；OTLP 导出已就位（`metrics_exporter.rs`），目标环境埋点校准仍待 | DOING |
| P0-09 | 发布门禁强化：blockers 检查 + 关键 E2E + 产物 hash 绑定 | D-005 | A0/A3 | P0-02~08 | mainnet-candidate tag 前自动门禁全绿 | `P0-09-release-gate-hardening.md`；`protocol-check.sh` 集成 artifact/权限配置/告警规则/部署证据检查（`STRICT_ARTIFACTS=1` 强化）；`release-readiness-snapshot.sh`、`check-release-metadata.sh`、`check-deployment-evidence.sh`、RC workflow best-effort 校验。2026-12-21 证据 hash 绑定闭环完成：`release-readiness-snapshot.sh` 自动对每个 check 日志调 `bind-e2e-evidence.sh` 生成 commit+manifest 绑定并 verify（本地 smoke 10/10 binding PASS）；目标环境 E2E/严格证据仍待 | DOING |
| P0-10 | 解决 M-06 代码/状态漂移：明确 Meritium mainnet/testnet epoch 策略并落地（恢复 50k 或有证据豁免） | M-06, D-006, D-007, D-008, O-007 | A1/A3 | 验证者集切换机制就绪 | `MERITIUM_MAINNET/TESTNET_CHAIN_CONFIG` 与 blockers/M-06 状态一致；无误导性豁免 | Option B 已执行（D-008）：mainnet/testnet `epoch_length=50_000`，M-06 waiver 已移除，`check-mainnet-blockers.sh`/`protocol-check.sh` 通过；`MAINNET_BLOCKERS.md` 标记 **CODE UPDATED / PENDING VALIDATION**；验证 runbook：`deploy/mainnet/M06-epoch-boundary-validation-runbook.md`。**待闭环**：目标环境构建/测试与 epoch-boundary 证据 | DOING |

## P1 — 稳定性、安全性、可扩展交付

| ID | 任务 | 关联 | Owner | 依赖 | 验收标准 | 证据 | 状态 |
|---|---|---|---|---|---|---|---|
| P1-01 | CI 分层：L1 单测/Lint、L2 集成、L3 3节点devnet、L4 恢复升级演练 | A3-R5 | A3/A1 | P0-01 | 各层流水线稳定运行并产出工件 | L1 ✅（7 job CI）、L2 ✅（anvil-deploy-smoke 7/7）、L3/L4 等服务器 | DOING |
| P1-02 | 合约权限矩阵与主网配置清单（角色/多签/时间锁/升级/暂停） | A2-R2 | A2 | - | 配置可审计、部署后自动校验 | `P1-02-permissions-matrix-template.md` + `check-permissions-config.sh`（离线一致性/断言结构+阈值比对 + 可选 on-chain owner/paused/部分role 地址比较脚手架，纳入 protocol-check）+ `permissions-assertions.example.json`；函数级/ABI 级全量枚举与完整链上断言待补 | DOING |
| P1-03 | 跨层经济不变量测试与对账（奖励/协议费/vesting/slash） | A2-R1 | A2/A1 | P0-04,P0-08 | 链端与合约端指标一致；异常用例覆盖 | `contracts/test/EconomicInvariants.t.sol`（2026-12-01）：16 个测试覆盖奖励守恒(5x0.594+0.030=3MTC)、协议费 1%、supply 守恒、cap、slash 守恒、防双铸、vesting ETH 存取/防双释放、跨层对账、奖励公式。全仓 365/365。仍缺链端指标对账 | DOING |
| P1-04 | 密钥管理落地：HSM/KMS/硬件钱包、分权、轮换与吊销演练 | A3-R3, H-02 | A3 | - | 生产路径无明文密钥依赖；演练记录 | runbook+演练 | TODO |
| P1-05 | monad-fork 补丁集版本化与升级手册 | A1-R4 | A1 | - | 补丁清单、依赖版本、回归步骤文档化 | `P1-05-fork-patch-versioning.md` + `P1-05-patch-manifest-draft.json` + `collect-fork-diff.sh` + 快照 `2026-11-14/15 fork-diff` + `deploy/B1-*`；2026-12-21 provenance 更新至 M-13（monad `ba43936` / monad-bft `139801fa`，14+9 补丁），回归基线刷新（meritium-node 124/124、forge 365/365） | DONE |
| P1-06 | 生态黄金路径 E2E：钱包->注册->任务->奖励->浏览器可见 | A4-R2 | A4/A1 | P0-02,P0-03 | 自动化测试在 testnet/candidate 通过 | 脚本/视频/日志 | TODO |
| P1-07 | SDK/配置生成与兼容策略（semver、changelog、网络矩阵） | A4-R1/R4 | A4 | P0-03 | 上层包无硬编码协议常量；发布流程定义 | SDK 发布记录 | TODO |
| P1-08 | 发布候选差量安全审计准备包 | A2-R5, A3 | A2/A3 | P0 完成度高 | 范围、冻结 commit、威胁模型、已知风险清单齐备 | `P1-08-audit-prep-checklist.md` + `audit-package/`（分区README+scope freeze/evidence matrix 模板）+ release-readiness/fork-diff 快照；2026-12-21 重新基线：冻结 commit `776b5c3`（原 `2bfd22f` 被 12 月 rewrite 覆盖），M-13（0x0101 state reads/0x1004 退役/gas 4700/2600）与 M-06 纳入审计范围，known risks 增至 8 项，证据基线 124/124；审计机构签约/报告/整改待外部 | DONE（本地部分） |

## P2 — 生态规模化与架构演进

| ID | 任务 | 关联 | Owner | 依赖 | 验收标准 | 证据 | 状态 |
|---|---|---|---|---|---|---|---|
| P2-01 | 独立 indexer 服务化（重组处理、查询 API、幂等入库） | A1-R2, A4 | A1/A4 | P0-05 | Explorer/SDK 可依赖稳定查询层 | 服务与文档 | TODO |
| P2-02 | 开发者分层文档与可执行 quickstart（L1/L2/L3） | A4-R3 | A4 | P1-06,P1-07 | 新开发者按文档完成黄金路径 | 文档站点/CI 示例 | TODO |
| P2-03 | 公开状态与指标页（区块/Agent/任务/协议费） | A4-R5, A5 | A4/A3 | P0-08 | 指标与链上事实一致，可审计 | 页面/数据源 | TODO |
| P2-04 | 治理参数变更流程产品化（仿真-提案-灰度-观测） | A2-R3 | A2 | P1-03 | 参数变更有评估报告与回滚预案 | ADR/提案记录 | TODO |
| P2-05 | monad-fork 上游化/补丁最小化评估 | A1-R4 | A1 | P1-05 | 维护成本评估与路线图 | 技术 RFC | TODO |

## 里程碑检查点

- **M30（30天）**：P0-01~P0-05 完成或有明确阻塞解除计划；M-08 E2E 结论明确。
- **M60（60天）**：P0 全部完成，P1-01~P1-06 达成；具备 mainnet-candidate 试运行条件。
- **M90（90天）**：P1 关键项完成，P2 启动；完成外部可验证发布候选评审。

## 维护规则

- 每周更新状态与阻塞原因；P0 阻塞超过 3 天需升级到 A0 决策。
- 完成项必须在“证据”列填入 commit/PR/报告/仪表盘/区块查询。
- 新增任务需标注关联风险 ID（A1-Rx/A2-Rx/...）或 blocker 编号。
