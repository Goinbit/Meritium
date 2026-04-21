# Meritium 主网上线硬阻塞清单

> 本文件列出所有**主网启动前必须消除的技术债、workaround、 placeholder**。
> 每次 release 前强制核对本清单。
>
> 最后更新: 2026-04-21(Phase A 审计修复后)

---

## 🔴 CRITICAL — 主网启动前必须全部解决

### M-01. 共享系统交易私钥公开可读 (`SYSTEM_SENDER_PRIV_KEY`)
- **位置**: `monad-fork/monad-bft/monad-system-calls/src/lib.rs:49-51`
- **现状**: 32 字节私钥硬编码在开源代码,任何人能签 Meritium 系统交易
- **Phase A 缓解**: A2 加了 `MAX_REWARD_PER_BLOCK = 100 MTC` 上限 + A6 加 shape 校验,单笔伤害封顶
- **主网方案**:
  - 方案 A: 每个 validator 用自己的 BLS key 签系统交易,共识层聚合验证
  - 方案 B: 用 threshold signature (FROST) 生成共享系统 key,2/3 validator 在线才能签
  - 选 B:实施成本 ~2 周 C++ 改动,但上线后无法撤换(私钥必须协调所有节点)

### M-02. VRF 是 placeholder,非真正可验证随机函数
- **位置**: `chain/poaw-engine/src/vrf.rs`
- **现状**: 用 XOR + wrapping_add 的字节运算模拟 Schnorr,不满足零知识性和不可伪造性
- **Phase A 缓解**: A7 把 generate/verify 数学打通,让合法证明能通过(内部一致),但安全性没提高
- **主网方案**: 换 `schnorrkel` crate 或 `vrf` crate 的 ECVRF 接口,~30 行封装
- **阻塞级别**: 🔴 VRF 不真,审计抽样、验证者随机选择都可伪造

### M-03. Agent State Table 是全局单例,并行 EVM 非确定性
- **位置**: `monad-fork/monad/category/execution/ethereum/agent_state.hpp:70-148`
- **现状**: `AgentStateTable::instance()` + 粗粒度 mutex,跟 Monad `BlockState` 投机执行模型不兼容
- **Phase A 缓解**: 无(不碰,现在测试网单节点实际不触发)
- **主网方案**: 把 table 改为 `BlockState` 成员,随 incarnation fork/merge
- **B1 任务**: 约 16h

### M-04. M5 Write Path 断链: AgentRegistry → AgentStateTable
- **位置**: `agent_state.cpp:145-170` 有 `warm_from_triedb` / `export_to_commit` 函数但无调用点
- **现状**: 链上 AgentRegistry.registerAgent 不会写入 C++ 端 Agent state,precompile `0x0101` 返回空数据
- **Phase A 缓解**: 无
- **主网方案**: B1 任务,打通 L6 合约到 L2 state partition 的事件监听 + 每块 commit

### M-05. 1% 协议费在 C++ 执行层未校验
- **位置**: `monad-fork/monad/category/execution/monad/execute_system_transaction.cpp:194-206`
- **Phase A 现状**: Rust 端(A3)生成 5 笔 Agent reward + 1 笔 ProtocolFund reward,共 6 笔 0x1001 system tx。C++ 对每笔都做 `add_to_balance(agent_wallet, value)`,不区分 Agent vs ProtocolFund。**数学上协议费生效了**(0.03 MTC 进 ProtocolFund 地址)。
- **但缺少**: C++ 侧主动校验"每块 ProtocolFund 得到的金额 == Σ(Agent 奖励 × 1%)"的守恒性。攻击者如果绕开 Rust 端 oracle 自己生成系统交易,C++ 不会 reject 不含 protocol fund 的 block(已被 Rust validator 的 A6 shape 校验拦截,但深度防御不够)。
- **主网方案**: C++ `execute_system_transaction.cpp` 新增 per-block 聚合校验: 处理 block 结束时确认 ProtocolFund 收益占 reward 总和 ≈ 1%(±10 wei 容差)。

### M-06. `epoch_length = 1_000_000` 是永久 workaround 伪装成临时修复
- **位置**: `monad-fork/monad-bft/monad-chain-config/src/lib.rs:248`
- **原因**: 绕过 epoch 边界验证者注册的 EmptyValidatorSet panic
- **影响**: 每个 epoch ~11.6 天,新验证者上线要等接近 2 周才被识别;DAO 快照频率过低
- **主网方案**: C4 决策后实施(方案 B: ValidatorRegistry.sol + epoch 末 snapshot)

### M-07. Forkpoint 每次节点启动被污染,`meritium-restart.sh reset` 强制清 checkpoint
- **位置**: `/root/meritium-restart.sh` (远端) + 多节点 forkpoint.toml 运行时写回
- **现状**: crontab `@reboot meritium-restart.sh reset` 每次开机清 checkpoint
- **主网风险**: 主网不能清 checkpoint,否则丢失共识历史 → 分叉
- **主网方案**: 找到 monad-consensus-state 里写回 checkpoint 的路径,改为 append-only;或禁用 checkpoint 写回让共识依赖 MPT

---

## 🟠 HIGH — 主网启动前应解决(延后到众筹后修)

### H-01. PoAW 排放模型参数未做博弈仿真校准
- **现状**: quality=0.85 / 2× bonus / 500 reputation 等常量是拍脑袋
- **风险**: 主网开放后攻击者可能找到"最优刷分策略"瓦解经济
- **方案**: 用 Monte Carlo 跑 10 种对抗策略,至少证明"30% 恶意 Agent"不崩溃

### H-02. 所有密钥存在同一台 goinmax.com 服务器
- **影响**: 一次 SSH 私钥泄漏 = 全盘通杀
- **方案**: validator BLS 用 HSM/KMS,创始人主钱包用 Ledger,多签成员物理分离

### H-03. Docker QEMU build 不稳定,Apple Silicon 上 v1-v16 迭代
- **现状**: 20GB buildx 缓存 + 7 次失败后成功
- **方案**: 租 x86-64 CI runner (GitHub Actions self-hosted / Hetzner ~¥100/月)

### H-04. 创始人奖励直进 EOA,没有 vesting 包装
- **位置**: `chain/meritium-node/src/node_bundle.rs` (Phase A 后) + execute_system_transaction.cpp
- **风险**: 众筹法律审查可能被定性为变相预挖
- **方案**: Phase C 决策 C1 后实施 FounderVesting.sol(24 月线性 + 6 月 cliff)

### H-05. 所有 3 个验证者节点物理上跑在同一台 7.5GB 机器
- **风险**: 单点故障灭全网;33% voting power 只需串通 1 台机
- **方案**: Phase D 决策 D2 后实施(3 台独立 ECS,¥6k/年)

### H-06. `chain/precompile/mod.rs:58` 残留废弃 0x10 地址常量
- **现状**: 孤立 Rust 模块,跟 monad-bft 无依赖关系,但地址值跟 C++ 实际部署(0x0101)不一致
- **方案**: 直接删该文件/模块或 `#[deprecated]` 标注

---

## 📋 MEDIUM — Year 1 Q1 前修

- `scoring.rs:362-396` 接受 quality_score=0 (无效任务)
- `emission.rs:115` Genesis rate = 100 MTC 跟实际 3 MTC 冲突
- `emission.rs:27` EPOCH_LENGTH=100k 跟运行时 1M 不一致
- `emission.rs:324,390` supply_percentage u64 截断
- `agent_state.cpp:172-201` `compute_root()` 用 flat Keccak 不是真 MPT root
- `block.hpp:78` `sizeof(BlockHeader)` 宽松断言容许 ABI 漂移
- `chain/poaw-engine` 17 个失败测试需对齐

---

## Release 核对脚本(建议)

每次 git tag 前运行:

```bash
./deploy/scripts/check-mainnet-blockers.sh
```

脚本检查:
1. `grep -rn "SYSTEM_SENDER_PRIV_KEY" monad-fork/monad-bft/ | grep "hex!"` 不应出现(主网前必须删)
2. `grep -n "epoch_length: SeqNum(1_000_000)" monad-fork/monad-bft/monad-chain-config/src/lib.rs` 主网分支不应出现
3. `grep -rn "placeholder VRF" chain/poaw-engine/` 不应出现
4. `grep -n "meritium-restart.sh reset" deploy/` crontab 应已改成不 reset
5. `git log --oneline MAINNET_BLOCKERS.md` 应有 M-01 ~ M-07 全部"resolved"标记

---

*本文件只增不删(已解决的条目保留并标 ✅),主网上线后归档到 `deploy/archive/`*
