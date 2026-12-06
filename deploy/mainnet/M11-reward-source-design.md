# M-11 — PoAW 动态奖励怎么落链（决策文档）

> 状态：B-1 已落地（2026-12-06，等式），A 暂缓。代码现状 = 守卫仍在
> （`MeritiumConfig::validate()` 拒绝索引器配置），执行层已按排放计划表做等式校验。
> 相关：`deploy/MAINNET_BLOCKERS.md` M-05 / M-11 / M-12。

## 一句话

两条路都能让链跑起来，但只有一条能让"每块该发多少钱"在执行层被独立验证。
**B-1 已做**（把 C++ 的宽松上限收紧成"等于该块应发额"，见 §8），它是 A 的前置，
不是 A 的替代：B-1 之后金额不可伪造，但奖励**来源**仍是静态表，不是 PoAW 结果。

---

## 1. 今天的两条路径（读码，不是设计文档）

| 角色 | 调用链 | 代码位置 |
|---|---|---|
| proposer | `EthTxPool` 组块 → `generate_system_transactions_with_meritium_bundle(rewards, …)` ← `MeritiumOracleBundle.rewards` ← `SystemCallAlignedRewardOracle::rewards_for_block` → `build_meritium_reward_entries_for_seq(seq)` | `monad-eth-txpool/src/pool/mod.rs`、`chain/meritium-node/src/node_bundle.rs:129`、`monad-system-calls/src/lib.rs:512` |
| validator | `validate_system_transactions_input` → `generate_expected_system_calls_for_validation` → `append_meritium_system_calls_for_validation` → **同一个** `build_meritium_reward_entries_for_seq(seq)`，再逐笔比对 `to` / `value` / calldata | `monad-system-calls/src/validator.rs:193`、`monad-system-calls/src/lib.rs:550` |

所以当前不是"没校验"，而是**两边共用同一个纯函数**：`seq_num` 进，6 笔出
（5 × 0.594 + 0.030 = 3 MTC，按 `seq / halving_interval_blocks(chain_id)` 减半；
主网 63,072,000 块，testnet/devnet 2,000,000 块 —— 见 §7 与 M-12）。
静态奖励能一致，靠的就是这一点。

**分歧点在"来源"而不是"数额"。** 索引器模式（`task_market_address` +
`reward_signal_rpc_url`）让 proposer 换成
`SharedPoawAgentRewardOracle` → `rewards_from_pending_batch()`
（`chain/meritium-node/src/lib.rs:2534`，走 `PoAWEngine::calculate_reward`），
输入是本机索引器攒的 `TaskRewardSignal` 事件快照。validator 没有这个快照，
也不需要——它只用 `seq_num`。两套实现算同一件事，必然不同。

新链上批次为空 → proposer 发 0 笔、validator 期望 6 笔 →
`expected_sys_calls.len() != sys_txns.len()` → 每块被拒 → 无 quorum。
回归钉子：`chain/meritium-node/src/node_bundle.rs::pending_reward_source_cannot_reproduce_the_validator_list`
（断言 0 vs 6）。

---

## 2. 执行层今天真正强制了什么（这决定了两个方案的成本）

`monad-fork/monad/category/execution/monad/validate_monad_block.cpp:90-146`：

1. 所有 `value > 0` 的系统交易**累计** ≤ `25 * staking::MON`
2. `0x1001` 的 calldata ≥ 36 字节
3. `0x1001` 中协议基金与 Agent 奖励的 99:1 比例（±10 wei 容差，按 calldata 里的钱包字节分类）

**没强制的东西**（这是重点）：

- 25 MON 是 3 MTC 的 **8.3 倍**，不是应发额；
- 不校验 `0x1001` 的收款地址是否属于 5 个 Agent 或协议基金（只把 fund 单独归类，其余一律算 agent）；
- 不校验笔数（被总额覆盖）；
- 不读 `poaw_score`（只解 wallet + value）。

**结论：今天"每块该发多少"这个不变量，只有 Rust 侧的精确重建在保证。**
一旦允许 proposer 用动态来源，就只剩 C++ 那个 8.3× 的宽松上限。
这是 B 方案必须补的第一件事，也是 A 方案省不掉的。

---

## 3. 方案 A：确定性来源（全链可重建）

把 reward 的输入变成**共识数据**，validator 用同一批输入重算同一批分数。三种子形态：

| 子形态 | 做法 | 代价 |
|---|---|---|
| A1 区块携带 | proposer 把 pending batch 放进区块体，validator 完整重跑 PoAW 引擎 | 区块体变大；validator 必须真算，否则等于没校验 |
| A2 从父状态重建 | 索引器降级为缓存，validator 从 `parent` 状态按事件区间重放 | 需要确定的事件窗口 + 状态快照；RPC 索引器不能是唯一真相 |
| A3 两阶段 | PoAW 结果先上链（单独一笔），下一块按链上结果发奖 | 1 块延迟 + 额外存储 + 两套状态机 |

无论哪种，必须同时满足四条，缺一条就会变成"看起来能跑、换台机器就分叉"：

1. **可获取**：validator 拿得到同样的输入（不能依赖本机 RPC / 本机磁盘）；
2. **可重算**：`PoAWEngine::calculate_reward` 的所有输入都在链上（quality / speed / reputation / tier 目前并不全在）；
3. **版本锁定**：引擎改动 = 共识规则改动 = 硬分叉，必须显式调度；
4. **测试向量**：一组固定输入 → 固定输出，跨语言/跨版本可复算。

工作量：区块体编码 + 校验路径 + 索引器改为派生 + 重放工具，**约 2–4 周**（含测试）。
不能解决：评分公式本身是否合理（那是 M-05）。A 只是把 PoAW 变成可验证，不是变正确。

**A 的硬前置**：链上得先有 `TaskRewardSignal` 数据。现在没有——`TaskMarket` 还没在跑，
所以 A 的所有子形态目前都只是"把空批次搬进区块"。

---

## 4. 方案 B：分区 + 边界（复用 2026-04 已跑通的实现）

机制：validator 把系统交易分成两类——Monad staking tx 精确比对，
Meritium oracle tx（`0x1001/0x1002/0x1003`）只做结构校验 + 上限。
proposer 因此可以自由选择动态来源，只要不越界。

现成材料：`deploy/archive/phase-a-2026-04/monad-bft-phase-a.patch`
（23 文件 / 1,992 行，`MAX_REWARD_PER_BLOCK = 100 MTC`、calldata ≥ 36、`value > 0`，
已验证可 `git apply` 到上游 `7bff1fc0`）。

**但那份实现单独用是不够的**——它给的是"单笔 ≤ 100 MTC、笔数不限"，
而 C++ 侧只拦到"累计 ≤ 25 MON"。两者相乘就是 25 MON/块的通胀窗口。
B 要真正可用，必须补三条：

| 缺口 | 补法 | 为什么必须 |
|---|---|---|
| 总额是上限而非应发额 | C++ 把 `total_reward ≤ 25 MON` 改成 `total_reward == expected_emission(seq)`（按 halving） | 否则 proposer 可发 8.3 倍 |
| 收款地址集合不校验 | 断言 `0x1001` 的钱包 ∈ {5 个 Agent 或已激活的 vesting} ∪ {协议基金} | 否则 3 MTC 可以发给任意地址 |
| 笔数无上限 | 加 `meritium_tx_count ≤ 8`（5 + 1 + 审计/验证余量） | 防御性；避免用空 tx 撑区块 |

工作量：C++ 一个函数 + Rust 恢复 patch 的分区 + 测试，**约 3–5 天**。
失败模式：必须决定"等于"还是"≤"。**建议"等于"**——否则 proposer 可以选择性欠发
（对自己不利的块就不发），那是一种审查能力，不是"弹性"。

---

## 5. 对照

| 维度 | A 确定性来源 | B 分区 + 边界 |
|---|---|---|
| 共识数据结构 | 要改（区块体或状态） | 不改 |
| 验证者新增假设 | "引擎版本 = 共识规则"，且输入全在链上 | "执行层等式成立" |
| 不改代码时能否上线 | 不能 | 不能（缺 §4 三条） |
| 最坏失败 | 换台机器/换版本就分叉，且难发现 | 边界写错 → 通胀或欠发 |
| 工作量 | 2–4 周 | 3–5 天 |
| 解锁真实 PoAW | 是（前提是链上已有信号） | 是（proposer 可任选来源，但总额被锁） |
| 与 M-05 关系 | 是 M-05 的主体 | 不解决 M-05，只解除"M-05 做完也发不出去"的阻塞 |
| 与 founder vesting 交互 | 需要把 vesting 地址纳入可重算输入 | 地址集合校验天然覆盖 |
| 与 C4 / M-10 交互 | 无 | 无 |

---

## 6. 推荐

**先 B-1，再 A。** 理由：

1. B-1 不碰共识数据结构，出问题最多是参数错，不会分叉；
2. 它产出的"每块应发额"等式，A 最终也需要——A1/A2/A3 无论哪种，
   validator 都要能判断"总额对不对"，而判断依据就是这个等式；
3. 现在做 A 没有输入：链上还没有 `TaskRewardSignal`，等于把空批次搬进区块，
   得到的是"可验证的空"。

反过来，如果先做 A 而不做 B-1，会出现一个更糟的中间态：动态来源通了，
但执行层仍然只拦 25 MON——**看起来 PoAW 上线了，实际上通胀上限是 8.3 倍**。
（B-1 已完成，这个中间态现在不再是选项；见 §8。）

---

## 7. 顺带发现（M-12，已修复）：减半间隔与白皮书差 32 倍

修复前 `monad-system-calls/src/lib.rs`：

```rust
const MERITIUM_HALVING_INTERVAL_BLOCKS: u64 = 2_000_000;
```

- 1 秒块 → 2,000,000 块 ≈ **23 天**；实测 2.15 块/秒时约 **10.8 天**；
- 白皮书"减半周期 2 年" → 63,072,000 块；
- 终身排放 = 3 MTC × 2,000,000 × 2 ≈ **1,200 万 MTC**（上限 10 亿的 1.2%）；
- 第一年 ≈ 600 万 MTC，白皮书对应 9,461 万，**约 1/16**。

proposer 与 validator 用的是同一个函数，所以**这不是共识 bug，是经济参数 bug**。
但两个方案都要用到这个数（B 的等式、A 的可重算性），必须先定。

**已定（2026-12-06）**：按 `chain_id` 分流，与 M-10 同一做法。

```rust
pub const MERITIUM_HALVING_INTERVAL_MAINNET_BLOCKS: u64 = 63_072_000;
pub const MERITIUM_HALVING_INTERVAL_DEVNET_BLOCKS: u64 = 2_000_000;

pub fn halving_interval_blocks(chain_id: u64) -> u64 { /* testnet/devnet → 短，其余 → 主网 */ }
```

proposer 侧 `MeritiumBundleInputs.chain_id`、validator 侧
`MeritiumSystemCallConfig.chain_id`，都来自 `node_config.chain_id`。
双方若取自不同来源会在这个点分叉，所以刻意只留一个来源。
细节与残留见 `deploy/MAINNET_BLOCKERS.md` M-12。

---

## 8. 落地顺序与验收

**已完成（2026-12-06）**

1. ✅ **M-12 间隔**：按 `chain_id` 分流（主网 63,072,000 / testnet+devnet 2,000,000），见 §7。
2. ✅ **B-1：C++ 等式化**。`validate_monad_block.cpp` 现在自己按
   `(chain_id, block_number)` 算应发额，判据是**等式**：
   - 目的地址只能是 `0x1001`；金额必须恰好等于该槽位应发额（不是 ≤）；
   - 5 个 Agent 槽 + 1 个基金槽，多一笔即拒；
   - 收款地址集合必须是 5 个创世钱包各一次（或 H-04 归属期的单一地址 ×5）；
   - 零额槽位必须缺席（1% 基金比 per-agent 早 5 次减半归零，两侧必须同步）；
   - 非 Meritium chain id 保持上游规则（单笔 ≤ 25 MON），不静默改别人的链；
   - 跨语言一致性由 `deploy/scripts/check-reward-schedule-consistency.sh` 钉住
     （17 项，Rust / C++ 校验器 / C++ 测试 / `monad_chain.hpp` 四份拷贝），
     `check-mainnet-blockers.sh` 调它（`PASS=54 FAIL=0`）；
   - 测试 `validate_monad_block_test` 覆盖：±1 wei、错地址、错集合、多一笔、缺基金、
     上游链 id、主网/devnet 各自减半点、基金槽先归零。

**A 方案的顺序（尚未开始，等有真实任务量再做）**

3. Rust 侧恢复分区校验（从 patch 摘 `validator.rs` 的 hunk，不用整份 apply）；
4. 删掉 `MeritiumConfig::validate()` 里的 M-11 守卫与门禁钉子（同一个 commit，
   避免"守卫还在但已无意义"）；
5. 加集成测试：启动一个 proposer + 一个 validator，开索引器空批次，
   断言 0 笔奖励的块被**接受**（A 形态下这是合法的"该块不发"）——
   注意这与今天的 0-vs-6 钉子相反，必须同时替换；
6. 更新 `deploy/config/node-config.meritium.example.toml` 的禁用说明。

> 注意：B-1 不改变第 3–6 步的前提。守卫现在仍然正确 —— 放开索引器配置，
> proposer 依然发 0 笔而 validator 依然期望 6 笔。B-1 收紧的是**金额**，不是来源。

---

## 9. 需要你定的三件事（已全部有答案）

1. **B 的等式**：`total_reward == expected_emission(seq)` 还是 `≤`？
   **已定：等式**（2026-12-06），已实现，见 §8 第 2 步。
   代价是两侧公式必须同步改 —— 这正是 `check-reward-schedule-consistency.sh` 存在的理由。
2. **减半间隔**：**已定，已实现**：按 `chain_id` 分流（见 §7）。
3. **要不要现在把 TaskMarket / TaskRewardSignal 跑起来**（A 的前置，也是 M-05 的前置）？
   **已定：先不搭**。主网先用静态排放上线，A 留到有真实任务量之后；
   M-05（PoAW 真实评分未上链）因此保持未完成，且不阻塞主网首发。
