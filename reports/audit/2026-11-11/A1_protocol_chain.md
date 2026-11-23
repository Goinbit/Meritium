# A1 协议与链审计（Protocol / Chain Feasibility）

- **Agent**：A1 Protocol/Chain Auditor
- **结论**：**测试网可行，主网条件可行**（依赖 M-08 闭环、确定性重放证据、H-05/H-07）
- **风险级别**：高（共识/奖励正确性） / 中高（性能与运维耦合）

## 1. 审计范围与证据

- 链与节点集成：`chain/meritium-node/src/lib.rs`, `chain/meritium-node/src/node_bundle.rs`, `chain/meritium-node/src/agent_registration_oracle.rs`, `chain/meritium-node/src/triedb_storage.rs`, `chain/meritium-node/src/validator_registry.rs`
- PoAW/VRF/仿真：`chain/poaw-engine/src/{lib,scoring,vrf,emission,heartbeat,validator,task_values,simulation,integration}.rs`
- 预编译与链配置：`chain/precompile/*`, `chain/src/lib.rs`, `chain/README.md`, `chain/genesis.json`
- 状态与阻塞：`deploy/MAINNET_BLOCKERS.md`（M-01~M-08, H-05/H-07 等）, `deploy/README.md`, `AGENTS.md`
- 现有计划与记录：`MULTI_AGENT_WORKFLOW.md`, `AGENTS.md` 中 M7/M5/部署实录

## 2. 关键发现

### 2.1 优势
| 证据 | 发现 | 影响 |
|---|---|---|
| `chain/meritium-node/src/lib.rs` | 定义 `AgentRewardOracle`/`AgentAuditOracle`/`TaskVerificationOracle`，提供 noop/static/PoAW/halving/VRF/threshold 实现与共享 pending batch | 共识注入点抽象正确，支持渐进启用与测试替身 |
| `chain/meritium-node/src/node_bundle.rs` | `MeritiumOracleBundle` + `MeritiumBundleInputs` 工厂，避免配置依赖循环，支持 founder vesting 地址/激活高度、pending reward source | 节点装配与运维切换具备工程基础 |
| `TaskRewardSignal` 解码/索引逻辑（lib.rs） | 事件 ABI 解码、RPC log 拉取、按块入库、delay/prune 策略、cursor 持久化 | 为“合约事件 -> 出块奖励”提供了可实现桥接路径 |
| `MAINNET_BLOCKERS.md` M-01~M-07 RESOLVED | 系统私钥、VRF、状态表上下文、M5 写路径、协议费校验、epoch workaround、启动 reset 风险等已处理/收敛 | 协议硬伤显著减少，进入集成验证阶段 |
| PoAW 引擎模块完整 | scoring/emission/vrf/heartbeat/validator/task_values/simulation 俱全 | 经济与验证原语具备代码载体 |

### 2.2 风险与缺口
| ID | 风险 | 证据/信号 | 严重性 | 建议 |
|---|---|---|---:|---|
| A1-R1 | M5 读路径 E2E 未闭环 | M-08 标记 `CODE COMPLETE`，待 Linux 构建/单测/测试网 E2E | 高 | 建立固定 Linux x86 验收流水线，产出 RPC/预编译查询与重启持久化证据后转绿 |
| A1-R2 | 奖励确定性依赖 offchain 索引质量 | `SharedPendingRewardBatch` 按块快照、RPC provider/indexer 存在延迟、漏块、重组、游标错误可能 | 高 | 定义共识可见输入；增加重放一致性测试；索引引入确认深度、幂等与回滚处理 |
| A1-R3 | 提案/验证视图可能分叉 | oracle 结果受配置、激活高度、数据源时序影响 | 高 | 版本化配置哈希纳入派生；禁止非确定性外部依赖进入共识路径；验证侧独立重演 |
| A1-R4 | fork 维护复杂度高 | `monad-fork` 子模块修改、Rust+C++ 双栈、AVX2/构建环境约束 | 中高 | 补丁集最小化与文档化；自托管 x86 CI；升级 checklist |
| A1-R5 | 性能与资源边界未充分量化 | 历史记录显示 RAM/磁盘/forkpoint 压力；PoAW/索引增加负载 | 中 | 容量基线测试（TPS/出块稳定性/状态增长/索引延迟）与告警阈值 |

## 3. 确定性与正确性审计要点（必须满足）

1. **输入确定性**：`(seq_num, epoch, chain_config_version, task_set_snapshot, oracle_config)` 相同 => system tx 列表相同。
2. **守恒性**：每块奖励拆分（Agent + ProtocolFund + 其他约束）与 C++/Rust 校验规则一致，可在运行时监控。
3. **可重放性**：任意节点可从同一数据源快照重放并得到相同奖励/审计/验证结果。
4. **状态一致性**：注册/任务完成/声誉/验证结果在写路径、执行层、RPC 读路径三者一致。

## 4. 架构级建议

- **协议 Manifest**：统一 chain id、0x1001-0x1004、0x0101、事件签名、配置字段与默认值；生成校验工件供节点/合约/SDK 共用。
- **Oracle 分层**：将“数据采集”（indexer）与“共识派生”（deterministic scoring/selection）分离；共识只消费已提交且可证明的快照。
- **回归矩阵**：新增跨组件测试集：事件解码 -> pending batch -> rewards_for_block -> system tx 编码 -> validator 预期；覆盖 halving、vesting cutover、空批次、异常输入。
- **发布门禁**：M-08、system tx 守恒、3 节点出块稳定性纳入 `mainnet-candidate` pipeline。

## 5. 验收标准（A1）

- [ ] M-08 在 Linux x86 环境 E2E 通过并附日志/区块/查询证据
- [ ] 奖励/审计/验证 system tx 重放一致性测试通过（≥N 块样本）
- [ ] `protocol-manifest` 被链、合约部署配置、SDK 三方引用
- [ ] 3 节点 BFT + 启用 Meritium oracle 的 24h 稳定性与守恒监控达标
