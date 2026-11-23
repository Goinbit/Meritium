# P1-08 发布候选差量安全审计准备包（工作清单）

- **Date**: 2026-11-14（更新；初稿 2026-11-13）
- **Status**: Draft / evidence collection pending
- **Scope**: Solidity contracts、`monad-fork`（Rust/C++）系统交易与预编译相关改动、部署/运维关键路径与发布门禁
- **Goal**: 使审计方可在冻结范围内复现构建、理解威胁模型与权限边界、验证关键不变量与已知风险

## 1. 冻结范围与基线

- [ ] 冻结审计 commit/tag（repo + `monad-fork/monad` + `monad-fork/monad-bft` 子模块 commit）并提供 `git status`/差异清单
  - 当前观察（2026-11-14）：子模块存在 dirty 状态，见 `reports/audit/2026-11-11/P1-05-fork-patch-versioning.md`
- [ ] 明确 in-scope / out-of-scope：合约清单、链侧路径（0x1001-0x1004 system tx、0x0101 precompile、reward/audit/verification/registration）、链下组件（indexer/oracle/RPC/gates）
- [ ] 差量说明：相对上次审计或指定基线的变更集与风险分类
- [ ] 协议基线：`deploy/protocol/protocol-manifest.v1.json` + `manifest.sha256`、release metadata（`deploy/scripts/emit-release-metadata.sh`）

## 2. 架构、威胁模型与信任边界

- [ ] 系统架构与数据流：proposer/validator 执行与验证、system tx 生成/校验、oracle/indexer 输入路径、合约交互
- [ ] 信任假设与攻击面：恶意/故障 proposer、RPC/日志源不可信、重组、时钟/区块时间、密钥与运维权限、依赖与供应链
- [ ] 经济与协议不变量：排放/奖励守恒、1% 协议费、slash/vesting、epoch/validator 集语义（含 M-06/D-008 当前状态）
- [ ] 权限矩阵：`reports/audit/2026-11-11/P1-02-permissions-matrix-template.md` 的实例化版本（owner/timelock/multisig/minter/slasher/verifier/authorized callers）

## 3. 构建与可复现性输入

- [ ] 工具链与环境：Linux x86_64（AVX2 等要求）、Rust/C++/CMake/Boost/Foundry 版本、构建命令与依赖来源
- [ ] 可复现产物：二进制/镜像/合约 artifact hashes、生成日志、`check-release-metadata.sh` 结果
- [ ] Fork 补丁清单：`P1-05-fork-patch-versioning.md` + `deploy/B1-*`（含 dirty diff/provenance）
- [ ] CI/门禁快照：`protocol-check.sh`、`check-mainnet-blockers.sh`、`validate-protocol-manifest.sh`、RC workflow（`release-candidate.yml`）

## 4. 测试与证据包

- [ ] 合约测试：Foundry 测试/覆盖/关键场景与结果
- [ ] 链侧测试：`chain/meritium-node` 单测与重放测试（`deterministic_replay`/`bundle_replay`/`system_tx_replay`，当前待目标环境执行）及 T1-T8 索引器场景
- [ ] M-08 E2E：`deploy/mainnet/M08-e2e-acceptance-runbook.md`（**BLOCKED**：合格环境/证据缺失）
- [ ] M-06 epoch-boundary：`deploy/mainnet/M06-epoch-boundary-validation-runbook.md`（**PENDING VALIDATION**，配置已恢复 50k/D-008）
- [ ] 运维/恢复演练：H-05/H-07 证据（当前未闭环）
- [ ] 监控与不变量告警：`deploy/prometheus-rules/*`、指标映射与实测记录（P0-08 draft）

## 5. 已知风险与未闭环项（必须披露）

- [ ] 主网阻塞与状态：`deploy/MAINNET_BLOCKERS.md`（M-06 CODE UPDATED/PENDING VALIDATION；M-08/H-05/H-07 等）
- [ ] 部署证据可信度：`contracts/broadcast/MainnetDeploy.s.sol/888/run-latest.json` 及派生记录为 **local-suspected**，无可信主网部署证据
- [ ] 发布门禁告警：artifact/evidence WARN、`STRICT_ARTIFACTS` 策略、waiver/known_open（见 release metadata 与 `deploy/mainnet/waivers/active.md`）
- [ ] 运行环境与密钥：O-001（`47.107.70.183` 不适用）、密钥隔离/运维差距
- [ ] 索引器可靠性：P0-05 部分实现，持久化去重/重组回滚/指标与验证未完成

## 6. 交付结构建议（audit-package）

- `00_scope_and_baseline/`：范围、commit/submodule、manifest/hash、diff 摘要
- `01_architecture_threat_model/`：架构图/数据流、威胁模型、信任边界、不变量
- `02_contracts_permissions/`：权限矩阵、部署配置、角色与紧急流程
- `03_chain_fork_changes/`：system tx/precompile/配置改动说明与 patch 清单
- `04_tests_evidence/`：测试报告、重放/E2E/runbook 证据、已知失败
- `05_build_release_ops/`：构建说明、hash、门禁结果、release metadata、已知风险与响应计划
- **排除**：私钥、未脱敏凭据、敏感运维访问细节

## 7. 退出标准

- [ ] 审计输入完整、可构建、可复现（在约定环境）
- [ ] 关键 P0 风险具备明确状态（已修复+证据 / 受控缓解 / 经批准接受并记录）
- [ ] 问题分级、修复与复测流程与责任人明确
