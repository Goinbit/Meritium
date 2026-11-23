# P0-04 重放一致性计划（Deterministic Replay Consistency）

- **日期**：2026-11-11
- **关联**：A1-R2/A1-R3, A5 否证项, `execution_backlog.md` P0-04
- **状态**：进行中（初始测试切片已落地，待环境执行与扩展）

## 1. 目标

确保在相同共识输入下，提案者与验证者派生出**完全一致**的 Meritium system transactions（reward/audit/verification）与相关经济结果，满足：
- **确定性**：同输入 => 同输出（跨实例、跨调用、跨节点）
- **可重放**：可从区块上下文与快照重演并比对
- **守恒性**：奖励拆分与协议费规则与执行层校验一致

## 2. 共识可见输入（待固化为 manifest/规范）

最小集合（建议）：
- `seq_num`, `epoch`, `block_author`
- `chain_config` / protocol manifest 版本哈希
- oracle 配置：`rewards/audits/verifications enabled`、`founder_vesting_address`、`founder_vesting_activation_seq`、阈值与 VRF 参数
- `PendingRewardBatch` 快照（按 `seq_num` 作用域，含任务/评分输入）
- 审计/验证输入集（注册 agent 集合快照、投票/证明集合）
- 确定性规则：排序、去重、零值过滤、halving 计算、fee split

> 任何来自 RPC 的“最新状态”若进入共识路径，必须绑定到明确块高/快照并可验证。

## 3. 已落地初始切片

- `chain/meritium-node/tests/deterministic_replay.rs` (基础确定性)
- `chain/meritium-node/tests/bundle_replay.rs` (bundle 级重放：实例无关性、cutover 边界、noop/启用一致性)
- `chain/meritium-node/tests/system_tx_replay.rs` (system-tx 编码/nonce-ordered batch 重放：0x1001/0x1002/0x1003 selector、calldata/value/dest/signer 稳定性)
  - `HalvingAwareRewardOracle`：同基线跨实例/多次调用一致；不产出零值条目
  - `StaticAgentRewardOracle`：忽略上下文时输出稳定（回归基线）
  - `SharedPendingRewardBatch`：按块快照隔离、确定性读取、prune 行为
  - `reward_entry_from_result`：纯映射稳定性
  - `TaskRewardSignal` 事件日志解码：确定性

## 4. 下一步扩展（按优先级）

1. **PoAW 评分重放**：固定 `PoAWEngine` 配置 + `TaskSubmission` 集合 => `rewards_for_block` 输出字节级等价。
2. **Bundle 级重放**：`build_oracle_bundle(MeritiumBundleInputs)` 在相同输入下产出等价奖励（含 vesting 切换高度边界）。
3. **System tx 编码对拍**：oracle 输出 -> `monad-system-calls` 生成器 -> 交易列表 hash/编码一致（需 monad-bft 环境与依赖）。
4. **索引到奖励 E2E（离线）**：`TaskRewardSignal` logs -> ingest/index -> pending batch -> rewards，固定夹具重放。
5. **验证者/审计重放**：VRF seed、候选集、阈值投票集固定后的确定性输出。
6. **负例/抗漂移**：配置版本变化、快照缺失、乱序输入必须产生可预期失败或被门禁拒绝（不可静默分歧）。

## 5. 执行与证据要求

- 在 Linux x86 + 依赖齐备环境运行：`cargo test --manifest-path chain/meritium-node/Cargo.toml --test deterministic_replay`（及后续新增测试）
- 产出：测试日志、commit hash、manifest/config hash、样本输入输出摘要
- CI 集成：纳入 L2（集成）/L3（devnet 冒烟）流水线；失败阻断发布候选

## 6. 风险与备注

- 当前本机未执行 Rust 测试（依赖/构建成本）；需在 CI 或指定环境验证编译与运行。
- 涉及 `monad-system-calls`/BFT 的编码对拍测试依赖子模块与特性配置，建议在 monad-bft workspace 内增补对应集成测试。
- 真正共识安全依赖“输入快照化”改造，而非仅验证纯函数确定性；需与 A1/O-003 设计联动。


## 7. Concrete Test Vectors (bundle/oracle cutover)

Add these fixtures/vectors once bundle-level replay tests are implemented in a buildable environment:

1. **Founder vesting cutover boundary**
   - Config: `rewards_enabled=true`, `founder_vesting_address=V`, `founder_vesting_activation_seq=S`
   - Cases: `seq=S-1`, `seq=S`, `seq=S+1`
   - Expected: legacy founder routing before S; vesting routing at/after S; validator-side expected set matches proposer bundle.
2. **Halving boundary with mixed entries**
   - Config: mixed high/low reward entries; halving interval known from `EmissionSchedule`
   - Cases: at first and second halving boundaries; entries below minimum unit must be omitted, not emitted as zero.
3. **Empty and partial batches**
   - `PendingRewardBatch` empty; some entries produce scoring errors; verify deterministic omission behavior.
4. **Indexer lag/miss simulation (offline)**
   - Logs present for block N but snapshot requested for N-1; ensure no cross-block leakage.
5. **Config version mismatch rejection (future gate)**
   - Different manifest/config hash must produce detectably different reward context or hard failure (policy decision required).

Each vector should assert: proposer output == validator expected output == canonical serialization hash.
