# 审计决策日志（Decision Log）

- **项目**：Meritium
- **文档**：`reports/audit/2026-11-11/decision_log.md`
- **用途**：记录审计期间关键决策、取舍、待决项与责任归属；后续每次复审追加条目。

## 1. 已采纳决策（本轮）

| ID | 日期 | 决策 | 背景/证据 | 影响 | 负责人（建议） | 状态 |
|---|---|---|---|---|---|---|
| D-001 | 2026-11-11 | 采用 A0-A5 多 Agent 协同审计框架作为后续复审标准流程 | 单视角易遗漏跨层耦合风险；项目横跨 Rust/C++/Solidity/TS/运维 | 审计可并行、可追责、可复用 | A0 / Tech Lead | 已采纳 |
| D-002 | 2026-11-11 | 主网可行性当前评为“有条件（5/10）”，不宣称主网就绪 | M-08 待 E2E、H-05 单 identity、H-07 部分完成（`MAINNET_BLOCKERS.md`） | 对外口径与发布节奏需保守，优先补证据 | A0 / Founder | 已采纳 |
| D-003 | 2026-11-11 | P0 优先级锁定：确定性重放 + M-08 闭环 + H-05 去中心化 + H-07 可恢复性 | 这些项直接决定共识正确性、网络安全边界与事故恢复能力 | 资源优先投入韧性与正确性而非功能扩张 | A0 + A1/A3 | 已采纳 |
| D-004 | 2026-11-11 | 引入“协议 manifest + 黄金路径 E2E”作为跨层契约与生态验收基线 | 配置/地址/ABI 漂移与生态闭环证据不足 | 降低集成失败率，提升开发者可用性 | A1 + A4 | 已采纳 |
| D-005 | 2026-11-11 | 发布采用证据驱动 Go/No-Go（见 A5 否决项） | 历史存在文档完成度与运行证据脱节风险 | 防止过早发布与信任损耗 | A0 + A5 | 已采纳 |

| D-006 | 2026-11-11 | 纠正 M-06 状态与门禁漂移：Meritium mainnet/testnet 代码仍含 `epoch_length=1_000_000`，将 M-06 回调为 PARTIAL/TRACKED 并使 blocker 检查精确化 | 代码实查 `monad-chain-config/src/lib.rs`（MERITIUM_MAINNET/TESTNET）；原 M-06 RESOLVED 与门禁叙述与现状不符 | 避免“已解决”误判；发布门禁真实反映共识参数风险 | A0/A1 | 已采纳 |
| D-007 | 2026-11-13 | O-007 临时决议（授权推进）：在 M-08/H-05/H-07 未闭环且无 epoch-boundary 验证证据前，采用 **Option A 严格 waiver 治理**；代码保持 `epoch_length=1_000_000`，以显式 waiver + 门禁 WARN/无 waiver FAIL 管控（不宣称主网就绪）。主网前必须完成 Option B/C 并移除 waiver。 | `M-06-strategy-options.md`、`M-06-implementation-checklist.md`；用户明确授权推进；变更 epoch 需验证证据 | 消除模糊状态并保留可审计临时路径；共识参数未冒险变更 | A0/A1 | superseded by D-008 |
| D-008 | 2026-11-13 | O-007 确认推进：执行 **Option B 代码配置恢复**，将 `MERITIUM_MAINNET/TESTNET_CHAIN_CONFIG.epoch_length` 从 `1_000_000` 恢复为 `50_000` 并移除 M-06 waiver；状态置为 **CODE UPDATED / PENDING VALIDATION**（未完成 epoch-boundary 证据前不标记 RESOLVED，不宣称主网就绪）。 | `monad-fork/monad-bft/monad-chain-config/src/lib.rs`；`M-06-implementation-checklist.md`；用户“确认”推进；blockers gate 通过、protocol-check 无 M-06 waiver | 消除 workaround 与治理漂移；将风险转移为“待验证”而非“被 waiver 掩盖” | A0/A1 | 已采纳（待验证证据闭环） |

## 2. 待决事项（Open Decisions）

| ID | 提议日期 | 待决问题 | 选项 | 建议倾向 | 依赖/阻塞 | 截止（建议） | Owner |
|---|---|---|---|---|---|---|---|
| O-001 | 2026-11-11 | M-08 E2E 验收环境与责任人 | A) 现有 x86 服务器分时；B) 新租/自建 x86 CI runner；C) 外部协作环境 | B（稳定、可复现、可纳入 CI） | 服务器/预算/权限；`47.107.70.183` 已评估不适用 M-08（见 `O-001-env-assessment-47.107.70.183.md`） | 2026-11-18 | A1/A3 |
| O-002 | 2026-11-11 | 独立验证者扩容路径（H-05） | A) 邀请受信运营方；B) 社区招募+准入；C) 混合 | C（先受信再开放） | 密钥托管、`ValidatorRegistry` 流程、激励 | 2026-11-25 | A3 + BD |
| O-003 | 2026-11-11 | TaskRewardSignal 索引部署形态 | A) 节点内嵌；B) 独立 indexer 服务；C) 混合（内嵌读+外部校验） | C（短期稳妥，长期演进到 B） | 重组处理、确定性输入定义 | 2026-11-25 | A1 |
| O-004 | 2026-11-11 | 协议 manifest 的权威存放与生成方式 | A) 手维护 JSON/TOML；B) 代码生成+校验；C) 合约/链产物反向导出 | B | CI 集成、各子系统改造 | 2026-11-20 | A1/A4 |
| O-005 | 2026-11-11 | 外部安全审计触发点 | A) P0 完成后立即；B) 主网候选冻结后；C) 分阶段差量审计 | C | 代码冻结窗口、预算 | 2026-12-05 | A2/A3 |
| O-006 | 2026-11-11 | 对外网络定位与命名 | A) 持续 devnet/testnet；B) 邀请制 mainnet-candidate；C) 公开主网 | B（证据达标后） | P0/P1 门禁通过 | 依 P0 进度 | A0 |
| O-007 | 2026-11-11 | M-06 epoch_length 策略选择（Meritium mainnet/testnet） | A) 显式豁免(临时)；B) 验证后恢复目标值(50k)；C) 分阶段降级 | **已执行 B（D-008，授权确认）**：代码恢复 50k、waiver 移除；需 epoch-boundary/validator-set/重启恢复证据闭环后转 RESOLVED（C 作为验证失败时回退路径） | `reports/audit/2026-11-11/M-06-strategy-options.md`, `M-06-implementation-checklist.md`, D-006, D-007, D-008, P0-10 | evidence closure | A0/A1 |

## 3. 风险接受记录（如需）

| ID | 日期 | 接受风险 | 理由 | 补偿控制 | 到期复审 | 批准人 |
|---|---|---|---|---|---|---|
| RA-TEMPLATE | - | - | - | - | - | - |

## 4. 变更规则

- 任何 P0 状态变化、阻塞项转绿/新增、发布计划调整必须更新本日志与 `00_synthesis.md`。
- 决策需关联证据（PR、测试报告、区块高度/RPC 结果、演练记录、会议纪要）。
- “已采纳”决策若被推翻，保留原记录并新增 `superseded by D-xxx` 条目，不删除历史。


> 2026-11-13 补充：M-06 实施清单草案见 `M-06-implementation-checklist.md`；D-008 已按确认推进执行 Option B 代码恢复（`epoch_length=50_000`，waiver 移除），待 epoch-boundary 验证证据闭环。
