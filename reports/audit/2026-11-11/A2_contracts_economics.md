# A2 智能合约与经济模型审计（Contracts / Tokenomics）

- **Agent**：A2 Contract/Economics Auditor
- **结论**：**功能完备度高、经济可行待持续验证**；需强化跨层不变量与权限/升级治理
- **风险级别**：高（资金与权限路径） / 中高（经济博弈与参数漂移）

## 1. 审计范围与证据

- 合约源码：`contracts/src/`（`AgentRegistry.sol`, `TaskMarket.sol`, `ReputationOracle.sol`, `SlashManager.sol`, `AgentDAO.sol`, `SubWallet.sol`, `SubWalletFactory.sol`, `ProtocolFund.sol`, `MTCToken.sol`, `ValidatorRegistry.sol`, `FounderVesting.sol`, upgrades/interfaces/libraries 等）
- 测试与脚本：`contracts/test/*.t.sol`（含 Integration、CrossContractInvariants、各模块测试）、`contracts/script/*.s.sol`、`MainnetDeploy.s.sol`
- 经济与状态：`deploy/MAINNET_BLOCKERS.md`（协议费、vesting、仿真等记录）、`AGENTS.md` tokenomics/排放/质押/惩罚描述、`chain/poaw-engine/src/simulation.rs`（H-01）
- CI：`.github/workflows/ci.yml` Solidity job（fmt/build/test）

## 2. 关键发现

### 2.1 优势
| 证据 | 发现 | 影响 |
|---|---|---|
| 合约域覆盖完整 | 注册/任务/声誉/惩罚/DAO/子钱包/金库/代币/验证者/归属等模块齐备 | 支撑 Agent 经济闭环的主要业务原语已具备 |
| 接口与库分层 | `interfaces/`, `libraries/`, `upgrades/` 存在 | 有利于集成、测试与受控升级（需核实实际使用一致性） |
| 测试资产较丰富 | 多模块测试 + `Integration.t.sol` + `CrossContractInvariants.t.sol` | 为回归提供基础，但需确认覆盖关键经济攻击路径 |
| 运维与修复记录 | blockers 中记录协议费校验、并发/取消、vesting、权限/密钥相关改进与脚本化 | 表明安全问题可被迭代修复 |

### 2.2 风险与缺口
| ID | 风险 | 证据/信号 | 严重性 | 建议 |
|---|---|---|---:|---|
| A2-R1 | 跨层经济不变量分散 | 奖励由系统交易路径产生，协议费/基金/vesting/合约记账多处协同 | 高 | 制定并测试不变量：区块奖励守恒、协议费比例、不可双花/双记、权限边界 |
| A2-R2 | 权限与升级攻击面 | Ownable/角色/多签/时间锁/Proxy 升级组件并存（需逐合约核实最终主网配置） | 高 | 产出权限矩阵与主网配置清单；升级/暂停/紧急路径演练；关键操作事件化 |
| A2-R3 | 早期博弈与参数操纵 | 质量分、速度、声誉、任务价值、slash 阈值在低流动/少验证者阶段可被策略利用 | 中高 | 将 H-01 仿真与真实任务分布联动；参数变更设观察期与回滚预案 |
| A2-R4 | 合约与预编译/系统交易语义耦合 | `0x0101`、0x100x 系统地址、Agent 状态假设跨 Rust/C++/Solidity | 中高 | 版本锁 ABI/地址/行为；在升级测试中包含跨层兼容性 |
| A2-R5 | 审计证据需持续更新 | 仓库有审计/triage 材料但代码持续演进 | 中 | 发布候选冻结后做差量审计；对高危资金路径优先外部复核 |

## 3. 经济模型审计要点

- **排放与分配**：3 MTC/块、减半、99%/1%（Phase A）等规则需在链执行、合约配置、文档三处一致，并可链上观测。
- **质押与惩罚**：Tier/乘数/slash 级别应防止“低成本作恶、高收益退出”；惩罚资金去向与争议处理需透明。
- **声誉与治理**：`√stake × reputation` 等机制需防女巫/共谋放大；投票权快照与执行时间锁需可验证。
- **子钱包安全**：`transferToMaster` 等不可变约束是核心卖点，需保持形式化/高覆盖测试与变更冻结策略。

## 4. 架构级建议

1. **经济不变量注册表**：在 `contracts/test` 与链端监控同时编码同一组不变量（守恒、比例、权限、状态迁移合法性）。
2. **主网部署配置即代码**：地址、角色、费率、阈值、timelock 参数生成可审计工件，部署后自动校验。
3. **协议费与奖励对账面板**：按块聚合 system tx 与基金余额变化，异常自动告警并阻断发布。
4. **治理变更沙箱**：参数变更先在 shadow/sim 环境评估收益分布与攻击收益，再进入链上提案。

## 5. 验收标准（A2）

- [ ] 关键资金路径（奖励、协议费、slash、提现、vesting、升级）均有成功/失败/边界测试
- [ ] 主网权限矩阵与部署参数清单完成审阅并签署
- [ ] 跨层守恒监控上线（块级与日级）
- [ ] 发布候选版本完成差量安全审计/复核
