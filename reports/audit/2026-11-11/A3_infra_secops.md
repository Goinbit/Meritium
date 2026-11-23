# A3 基础设施、安全与运维审计（Infra / SecOps / Delivery）

- **Agent**：A3 Infra/SecOps Auditor
- **结论**：**受控环境可运行，主网级韧性不足**；首要补齐去中心化、恢复闭环与可重复发布
- **风险级别**：高（单点/恢复/密钥） / 中高（CI 覆盖与构建可重复性）

## 1. 审计范围与证据

- 部署与运行：`deploy/README.md`, `deploy/install-meritium.sh`, `deploy/docker-compose*.yml`, `deploy/Dockerfile*`, `deploy/scripts/*`, `deploy/config/*`, `deploy/mainnet/*`
- 阻塞与 runbook：`deploy/MAINNET_BLOCKERS.md`, `deploy/RUNBOOK-*.md`, `deploy/SECURITY-AUDIT-SCOPE.md`
- 监控与告警：`deploy/prometheus.yml`, `deploy/prometheus-rules/*`, `deploy/grafana/*`, `deploy/OBSERVABILITY_NOTES.md`
- CI/CD：`.github/workflows/ci.yml`（及仓库中其他 workflow 文件）

## 2. 关键发现

### 2.1 优势
| 证据 | 发现 | 影响 |
|---|---|---|
| 运维资产丰富 | 启停/重置/快照/恢复/校验脚本、runbook、docker 与监控配置齐全 | 降低重复操作错误，具备制度化基础 |
| 阻塞门禁脚本化 | `deploy/scripts/check-mainnet-blockers.sh` 覆盖多项关键条件 | 可作为发布前自动检查入口 |
| 事故经验沉淀 | `AGENTS.md`/blockers 记录 forkpoint、磁盘、构建、密钥、恢复等真实问题与修复 | 具备学习闭环，利于预防复发 |
| 监控基础存在 | Prometheus/Grafana/OTel 方向与告警规则资产 | 可扩展到协议语义指标 |

### 2.2 风险与缺口
| ID | 风险 | 证据/信号 | 严重性 | 建议 |
|---|---|---|---:|---|
| A3-R1 | 验证者未物理去中心化 | H-05：同 identity 双机 HA，unique validator identities=1（blockers 记录） | 高 | 扩容独立验证者（身份/主机/密钥/运营方分离），更新 validator set 与演练 |
| A3-R2 | 恢复链路未完全闭环 | H-07 部分完成；完整快照/portable restore/peer blocksync 要求尚未全部满足 | 高 | 标准化快照格式与校验；定期跨机恢复演练；至少 1 个长期 peer |
| A3-R3 | 密钥与主机信任集中 | 系统私钥、验证者密钥、创始人/多签运维流程对服务器与人工依赖强 | 高 | HSM/KMS/硬件钱包；最小权限与分权；密钥轮换/吊销 runbook 演练 |
| A3-R4 | 构建与环境不可重复 | macOS/arm 与 Linux/x86/AVX2 差异、QEMU 不稳定、C++/Rust 大型依赖 | 中高 | 固化 x86 构建主机/镜像；产物签名与 hash；CI 产出可部署 artifact |
| A3-R5 | CI 未覆盖全栈共识路径 | 当前 CI 主要覆盖 `chain` Rust、`contracts` Foundry、TS 包；monad-fork C++/BFT E2E 缺位 | 中高 | 增加自托管 L3/L4 流水线：3 节点 devnet、system tx、恢复/升级演练 |

## 3. 运维韧性评估

- **可用性**：单机/少机可出块与修复，但抗硬件、密钥、配置、人为事故能力有限。
- **可恢复性**：具备脚本与部分演练，但 RTO/RPO 未作为发布指标固化。
- **可观测性**：基础设施指标优于协议经济指标；需增加奖励守恒、oracle 健康、system tx 语义告警。
- **变更管理**：配置与二进制切换风险高（历史有 cutover 停高/回滚案例），需蓝绿/金丝雀式流程与强制前置检查。

## 4. 架构级建议

1. **发布对象标准化**：节点二进制 + 配置 + genesis/forkpoint + 合约地址 + manifest 组成不可变 release bundle。
2. **环境分级**：devnet / staging(testnet) / mainnet-candidate / mainnet 配置隔离，禁止脚本与密钥跨环境复用。
3. **自动化门禁**：`check-mainnet-blockers.sh` 扩展为 release pipeline 必过步骤；失败即阻断 tag/release。
4. **SRE 基线**：定义 SLO（出块连续性、RPC 可用性、索引延迟、恢复时间），值班与升级窗口制度化。

## 5. 验收标准（A3）

- [ ] ≥3 独立验证者稳定运行并通过故障注入演练
- [ ] 完整快照跨机恢复演练周期性通过（含 ledger/forkpoint/triedb/配置）
- [ ] 密钥托管与分权方案落地（生产路径无明文密钥依赖）
- [ ] L3/L4 CI 在 x86 环境稳定产出发布候选证据
- [ ] 监控覆盖协议语义指标并配置告警与响应手册
