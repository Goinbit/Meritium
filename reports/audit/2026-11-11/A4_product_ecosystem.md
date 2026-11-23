# A4 产品与生态审计（Product / Ecosystem / DevEx）

- **Agent**：A4 Product/Ecosystem Auditor
- **结论**：**生态雏形具备，产品化成熟度不足**；需统一契约、打通黄金路径并建立持续回归
- **风险级别**：中高（集成失败/认知偏差） / 中（交付节奏）

## 1. 审计范围与证据

- 应用与包：`packages/sdk`, `packages/skill`, `packages/wallet-cli`, `packages/explorer`, `packages/faucet`, `packages/monitor`, `packages/validator-cli`
- 文档与叙事：`README.md`, `docs/`, `reports/99_final_synthesis.md`, `fundraising/`, `MULTI_AGENT_WORKFLOW.md`
- 工程与 CI：根 `package.json`/workspace 结构、`.github/workflows/ci.yml`（TypeScript job）
- 链与合约对接面：`contracts/src` 接口、`chain/precompile` 与系统交易地址、`deploy/config`/blockers 中网络参数

## 2. 关键发现

### 2.1 优势
| 证据 | 发现 | 影响 |
|---|---|---|
| 生态组件规划完整 | SDK、Skill、钱包、浏览器、faucet、监控、验证者 CLI 均有目录与工程骨架 | 具备支撑 Agent-first 用户旅程的触点集合 |
| SDK 作为依赖中心 | `@meritium/skill` 依赖 `@meritium/sdk`；CI 优先构建 SDK | 方向正确：应强化 SDK 为稳定契约层 |
| 文档与对外材料丰富 | 技术、部署、融资、定位文档较多 | 有助于协作与传播，但需防止口径不一致 |

### 2.2 风险与缺口
| ID | 风险 | 证据/信号 | 严重性 | 建议 |
|---|---|---|---:|---|
| A4-R1 | 契约与配置漂移 | devnet/mainnet chain id、地址、预编译/模块状态在历史文档中多版本并存 | 高 | 单一权威配置源 + manifest + 生成类型/常量；文档自动校验 |
| A4-R2 | “有包无闭环” | 部分包存在脚手架/测试改写痕迹，端到端可用性证据不足 | 中高 | 定义并自动化黄金路径：注册 -> 任务 -> 验证/奖励 -> 查询展示 |
| A4-R3 | 开发者体验门槛高 | 依赖 Monad fork/C++/特定硬件与运维知识，普通 dApp/Agent 开发者难以复现 | 中高 | 提供托管 RPC/testnet、容器化 quickstart、稳定 SDK 示例与错误诊断 |
| A4-R4 | 版本与发布治理弱 | SDK/Skill 版本、ABI、部署地址变更若无兼容策略将破坏集成 | 中 | 语义化版本、changelog、兼容矩阵、弃用周期 |
| A4-R5 | 叙事与可验证数据脱节风险 | 对外目标依赖链上真实任务/Agent 数据，当前生态活跃度待实证 | 中 | 状态页公开核心指标（区块、Agent、任务、协议费），以数据驱动传播 |

## 3. 黄金路径（建议作为生态验收标准）

1. 开发者获取测试网配置与资金（faucet）
2. 创建/导入钱包并注册 Agent（SDK/Skill + 合约）
3. 发布任务、分配与完成、提交结果
4. 触发验证/奖励并在链上可查询（RPC/预编译/事件）
5. 浏览器与监控面板正确展示状态与经济数据

> 任一步骤失败即视为生态不可用；应纳入 CI 夜间或发布前 E2E。

## 4. 架构级建议

- **Contract/Chain SDK 统一层**：ABI、地址、系统交易解码、错误码与重试策略集中在 `@meritium/sdk`；上层包禁止硬编码协议细节。
- **配置注入与环境感知**：Explorer/Faucet/CLI/Skill 统一读取 manifest（network/profile），避免多处手改。
- **文档工程化**：API 文档由类型/ABI 生成；示例代码可执行并在 CI 校验；过时文档显式归档。
- **开发者分层支持**：L1（快速调用 SDK）/L2（运行 Agent 与任务）/L3（运行节点与验证者）分别提供路径与预期。

## 5. 验收标准（A4）

- [ ] `protocol-manifest` 驱动 SDK/Explorer/Faucet/Skill 的网络配置
- [ ] 黄金路径 E2E 自动化通过并在文档中提供一键复现步骤
- [ ] SDK 发布兼容策略与示例库建立（含版本/网络矩阵）
- [ ] 公开指标页与浏览器数据与链上事实一致
