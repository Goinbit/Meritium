# Meritium Contracts — 内部自查报告 (Pre-Audit Self-Review)

**版本:** 1.0 · 2026-05-11
**目的:** 在外部审计启动前,内部识别并文档化已知 / 潜在风险,为审计公司节省时间 + 提供 baseline
**适用合约:** `contracts/src/{ValidatorRegistry,AgentRegistry,ProtocolFund,IValidatorRegistry}.sol`
**审查者:** 内部 (Claude 助理 + 创始人)
**评级体系:** 🔴 Critical · 🟠 High · 🟡 Medium · 🔵 Low · ⚪ Info

> **审计公司请注意:** 此文档是内部诚实自查,不是 marketing。所列"已知问题"需要审计公司 confirm/expand/refute。"开放问题"是需要外部专业判断的设计权衡。

---

## 1. ValidatorRegistry.sol (304 lines)

### 1.1 已识别问题

#### 🟡 VR-M-01: `slash()` 销毁路径用 0xdEaD `call{value}`

**位置:** Line 177
```solidity
(bool ok, ) = address(0x000000000000000000000000000000000000dEaD).call{value: actualSlash}("");
require(ok, "VR: burn failed");
```

**风险:** 某些 EVM 实现 / Meritium 自身的 system tx 路径可能把 0xdEaD 视为特殊地址 (e.g. fork 后部署逻辑),`call` 可能 revert,导致整个 `slash()` 失败 → 恶意 validator 即使被发现也无法被 slash。

**已知缓解:** Meritium C++ 执行层目前 `0xdEaD` 是普通 EOA(无 code,无 receive)。但**审计应确认这一假设在主网启动后不变**。

**建议修复方向:** 用 `selfdestruct` 模式(已 deprecated)、专门 BurnVault 合约、或者直接 underflow stake(不发 ETH,只账面记账)。

---

#### 🟡 VR-M-02: `MAX_VALIDATORS = 100` 不可调

**位置:** Line 36

**风险:** 主网起步 ~25 validator (15 founders + 10 seed),100 上限当前够。但 5 年后如果生态扩张到 500+,合约 immutable 无法 upgrade,需 fork / 部署 V2。

**建议:** 审计评估"100 是否真的够",并文档化扩容路径。

---

#### 🟡 VR-M-03: `_isActiveAt` 边界条件:`exitsAtEpoch == epoch` 时 EXCLUDED

**位置:** Line 276
```solidity
return v.secpPubkey != bytes32(0)
    && v.registeredAtEpoch <= epoch
    && (v.exitsAtEpoch == 0 || v.exitsAtEpoch > epoch);
```

**实测验证(2026-05-10):** V2 with `exitsAtEpoch=7`, currentEpoch=7, **excluded** ✓ — 跟设计一致。

**审计点:** `requestExit()` 设 `exitsAtEpoch = currentEpoch + EXIT_NOTICE_EPOCHS`,意味着 validator 在请求时刻起仍 active **EXIT_NOTICE_EPOCHS-1 个 epoch**(请求 epoch + 0, +1 这两个 epoch 内仍在 active set)。**这是反 slash 规避机制的设计要点,审计应 confirm 不被绕过**。

---

#### 🟡 VR-M-04: `claimExit()` 的 transfer 失败导致 stake 永久锁定

**位置:** Line 149
```solidity
(bool ok, ) = msg.sender.call{value: amount}("");
require(ok, "VR: transfer failed");
```

**风险:** 如果 operator 是合约,且 fallback 消耗 > gas stipend 或 revert,transfer 失败 → `require` 触发 → 整个 `claimExit` revert → operator record 已被 `delete` 但 stake 没退回。**WAIT** — `delete` 在 transfer 之前,但 transfer 失败回滚整个 tx,所以 `delete` 也回滚了。实际无害,但 operator 永远 retry 也失败 → stake 卡住。

**已知缓解:** EOAs 没问题。合约 operator 是 edge case。

**建议:** 改 pull-payment 模式(`pendingRefund[msg.sender] += amount` + `withdrawRefund()`)。

---

#### 🔵 VR-L-01: ~~`secpPubkey` 是 32-byte stripped 形式~~ ✅ RESOLVED 2026-12-08

**位置:** Line 90（旧版）

**问题:** 链上只存 32 字节(去掉 0x02/0x03 prefix byte),Rust BFT 需要完整 33 字节做签名验证 → 需要 fallback `validators.toml` lookup(实测 V2 注册流程已确认这一依赖)。

**为什么这不是"设计选择"而是缺陷:** `(x, 02)` 与 `(x, 03)` 是同一私钥的两个点(k 与 n-k)。
去掉 prefix 后,链上数据无法判断某个验证者用的是哪一个;而这个 bit 对**没有私钥**的节点
无法从本地配置补回来——它只能来自验证者本人。等于验证者身份不可独立验证,主网只能靠
本地文件凑合,而本地文件恰恰是主网不能用的东西。

**修复:** `Validator.secpPubkey` 改为 `bytes`,强制 33 字节且 prefix 为 `0x02/0x03`;
`secpToOperator` 改以 x 坐标为键(否则同一私钥的两个编码可占两个席位),
`snapshot()` 返回 `bytes[]`。Rust 侧 `node_id` 同步为 `[u8; 33]`,解码时校验长度与前缀,
32 字节旧格式直接报错而不是静默截断。`BootstrapValidators.s.sol` /
`RegisterValidator47.s.sol` 的公钥常量也改为完整 33 字节。
回归钉子:`test_registered_key_is_returned_verbatim`、`test_register_rejects_same_x_other_parity`、
`registry_decode_produces_one_validator_with_full_key`。

---

### 1.2 开放设计问题(留给审计判断)

| 问题 | 影响 |
|------|------|
| `slashManager` immutable — 不能 upgrade slash 逻辑 | 设计意图防滥用,但锁死 slash 升级路径 |
| `activeOperators` swap-and-pop 顺序变化 | 影响 BFT proposer 轮换? Audit 确认 |
| 没有 emergency pause | 主网遇到 critical bug 时无 circuit breaker |

---

### 1.3 已验证良好

- ✅ ReentrancyGuard 用于 `register`, `claimExit` 等 payable / 外部 call
- ✅ CEI (Checks-Effects-Interactions) 顺序在 `claimExit` 中正确
- ✅ `_validators[msg.sender]` 用 `storage` 指针,符合 gas 最佳实践
- ✅ Constructor 检查 `_epochLength > 0` + `_slashManager != address(0)`
- ✅ `receive()` 和 `fallback()` 拒绝任意转账,所有 stake 必经 `register()`
- ✅ 端到端实测过(2026-05-10 V2 register → requestExit → claimExit 全跑通)

---

## 2. AgentRegistry.sol (178 lines)

### 2.1 已识别问题

#### 🔴 AR-C-01: **Stake 永久锁定 — 无 refund 机制**

**位置:** `registerAgent()` (line ~100)
```solidity
function registerAgent(bytes32 agentId) external payable {
    if (msg.value < minStake) revert InsufficientStake();
    // ... 存储 agent ...
    // msg.value 进合约,但合约没有 withdraw 函数!
}
```

**风险:** 用户付 `≥ minStake` MTC 注册 agent,合约余额增加,但:
- 合约里**没有 `unregister + refund stake`**
- 即使 slashManager 调 `unregister(agentId)`,**Agent record 删除但 stake 不退**
- 合约里**没有 withdraw / emergency** 函数

**结果:** 所有 register 的 stake **永久锁定在合约里**。

**审计必查:** 这是否是 intended design (stake 作为永久 burn 的注册费)? 还是 missing refund path?

**修复方向(若是 bug):**
- 在 `Agent` struct 加 `uint256 stake` 字段记录
- 添加 `unregisterSelf()` 函数让用户自行退出 + 退 stake
- 添加 slash 后部分 stake 退回机制

---

#### 🟠 AR-H-01: O(n) wallet binding 检查可能 DoS

**位置:** `registerAgent()` (line ~109-112)
```solidity
for (uint256 i = 0; i < agentIds.length; i++) {
    if (agents[agentIds[i]].wallet == msg.sender) {
        revert WalletAlreadyBound();
    }
}
```

**风险:** 注册 cost 与已注册 agent 数线性。1000 agents 后 gas ~1M。可被恶意"agent spam"放大攻击成本。

**建议修复:** 反向索引 `mapping(address => bytes32) walletToAgentId`。
```solidity
mapping(address => bytes32) public walletToAgentId;
// in register:
if (walletToAgentId[msg.sender] != bytes32(0)) revert WalletAlreadyBound();
walletToAgentId[msg.sender] = agentId;
```

---

#### 🟠 AR-H-02: `unregister()` 不退 stake,且没有事件标示 stake 处置

**位置:** `unregister(bytes32 agentId)` line ~163

**风险:** SlashManager 调 unregister 后,前述 stake 永久卡住。事件只 emit `AgentUnregistered`,审计员/用户无法链上追踪 stake 去向。

---

#### 🟡 AR-M-01: 默认 tier=1 / reputation=100 是 magic number

**位置:** Line ~128
```solidity
agents[agentId] = Agent({ ..., tier: 1, reputation: 100, ... });
```

**建议:** 定义 `uint8 constant INITIAL_TIER = 1; uint16 constant INITIAL_REPUTATION = 100;`,审计员需 cross-check 这些匹配 PoAW 评分引擎里的初始假设。

---

#### 🟡 AR-M-02: `setReputation` 上限 500 是 hard-code

**位置:** Line ~140
```solidity
if (newRep > 500) revert InvalidReputation();
```

**审计点:** 500 跟 CLAUDE.md tokenomics 里的"满分 500"匹配,但 immutable。如果以后扩展评分系统(e.g. 0-1000),需要重新部署。

---

#### 🔵 AR-L-01: `registeredAt = block.number` 而非 timestamp

**位置:** `uint64 now64 = uint64(block.number)`

**审计点:** 用 block_number 是反 timestamp manipulation 攻击的好实践,但跟 ValidatorRegistry 的 epoch 时序模型 differ。一致性 review。

---

### 2.2 已验证良好

- ✅ Custom errors (gas-efficient revert)
- ✅ `onlySlashManager` modifier 集中权限控制
- ✅ Swap-and-pop 删除模式
- ✅ Events emitted on all state changes

---

## 3. ProtocolFund.sol (217 lines)

### 3.1 已识别问题

#### 🟠 PF-H-01: 任一 member 可单方面 cancel,无 cooldown

**位置:** `cancel(uint256 id)` line ~190

**风险:** 3 members,2-of-3 threshold。一个恶意成员可以:
1. Member 2 + Member 3 propose + approve(quorum 达到,timelock 启动)
2. **Member 1 一票 cancel** → 提案永久 cancelled
3. 治理被单点 DoS

**审计建议:**
- 改 cancel 也需 2-of-3 threshold,OR
- 只允许 proposer 自己 cancel,OR
- 给 cancel 加 cooldown (24h),让其他成员有时间反应

---

#### 🟠 PF-H-02: 三个 members immutable,无 emergency 换人

**位置:** Constructor (line ~95)

**风险:** 如果 member1 (founder) 失联(去世/电脑被盗/key 丢失):
- 仍能 2/3 quorum (member2 + member3) — OK
- 但 member2/3 都失联 → 资金永久卡死

**建议:** 加 emergency `replaceMember(uint8 idx, address newAddr)` 函数,要求剩余 members + 时间锁。或者 fund 设计为 "limited life"(N 年后可由 DAO 接管)。

---

#### 🟡 PF-M-01: 没有 max proposal lifetime,过期提案永久占 pendingAmount

**位置:** `propose` line ~104

**风险:** 一个 propose 后无人 approve / cancel,`pendingAmount` 永久占用配额。Edge case:连续创建 N 个 proposal 把 pendingAmount 撑满 → 真实提案无法创建。

**建议:** 加 `expiresAt = block.timestamp + 30 days`,过期自动 cancel(任何人可调用 `purgeExpired(id)`)。

---

#### 🟡 PF-M-02: `getBalance` 包含意外转入

**位置:** Line ~204
```solidity
function getBalance() external view returns (uint256) {
    return address(this).balance;
}
```

**风险:** 通过 `selfdestruct` / `coinbase` 转入的 MTC 计入 balance,但没有 `FundsReceived` 事件 → 链上审计无法追踪来源。

**审计点:** propose 检查 `amount + pendingAmount <= address(this).balance`(包括意外转入),这是好的 — 但应该 emit "UnaccountedFundsDetected" 事件用于警报。

---

#### 🔵 PF-L-01: 空 `reason` 字符串允许

**位置:** `propose` 不校验 `reason`

**建议:** `require(bytes(reason).length > 0 && bytes(reason).length <= 256, "...")` 防匿名 / spam。

---

### 3.2 已验证良好

- ✅ A10 fix 完整 (pendingAmount 跟踪 + 区分 executed/cancelled)
- ✅ ReentrancyGuard + nonReentrant 在 execute
- ✅ CEI 顺序:`pendingAmount -= amount; executed = true; transfer`
- ✅ 48h timelock 在 quorum 达成后启动
- ✅ Duplicate approval 检查
- ✅ Constructor 拒绝 zero / duplicate addresses

---

## 4. IValidatorRegistry.sol (135 lines)

Interface only — 实现在 ValidatorRegistry.sol。审计审查时 cross-check:
- `Validator` struct 字段顺序 vs Rust decoder (`chain/meritium-node/src/validator_registry.rs`)
- bytes32/bytes48/bytes64 长度对应主流密码算法
- Event 字段顺序与索引正确

---

## 5. 跨合约 整体性问题

### 5.1 🟠 CROSS-H-01: 总锁定价值估算

| 合约 | 锁定 MTC | 来源 |
|------|---------|------|
| ValidatorRegistry | (15K founders + 5K seeds) × N validators | register stake |
| AgentRegistry | minStake × N agents (永久无 refund) | **AR-C-01** |
| ProtocolFund | 1% × total emissions | reward 流入 |

**主网 5 年估算:**
- ValidatorRegistry: 15 × 15K + 50 × 5K = ~475K MTC
- AgentRegistry: 假设 1000 agents × 500 MTC = 500K MTC **永久卡住**
- ProtocolFund: 5 × 9461 万 MTC × 1% × 0.5 = ~2.3M MTC(累计净流入)

**审计员必须 confirm:** ValidatorRegistry / ProtocolFund 退出路径都 functional,AgentRegistry 的 500K MTC permanent lock 是 intended 还是 bug。

---

### 5.2 🟡 CROSS-M-01: 缺少 SlashManager.sol 实现

**位置:** `ValidatorRegistry.slashManager` immutable, `AgentRegistry.slashManager`

**风险:** 两个合约都依赖外部 SlashManager 但**SlashManager.sol 还没写**。
- 主网部署前必须实现并通过审计
- 临时部署用 `0x0` 或 owner 钱包占位 → 单点滥用风险

**建议:** 审计公司在 Phase A 同时审计 SlashManager.sol 草案 + 上述两个合约的 slash 调用边界。

---

### 5.3 🟡 CROSS-M-02: ReentrancyGuard 来自 OpenZeppelin

依赖 `@openzeppelin/contracts/utils/ReentrancyGuard.sol`。审计应确认:
- 使用的 OZ 版本是 audited release (5.x stable)
- 没有 fork 篡改
- 跟主网部署时锁定版本一致

---

## 6. 测试覆盖率(自查)

| 合约 | 测试文件 | 覆盖率(forge coverage) |
|------|---------|----------------------|
| ValidatorRegistry | `test/ValidatorRegistry.t.sol` | TBD(需跑 `forge coverage`) |
| AgentRegistry | 无 | **0% — 测试缺失** |
| ProtocolFund | `test/ProtocolFund.t.sol` | TBD |

**审计员请求:** 在开始审计前,内部承诺把每个合约测试覆盖率拉到 ≥95% (statement + branch)。

---

## 7. 给审计公司的优先级建议

按风险/影响,推荐审计顺序:

1. **AgentRegistry stake refund 问题** (🔴 AR-C-01) — 1 day 投入,决定 design 修复
2. **ProtocolFund cancel 单点 DoS** (🟠 PF-H-01) — 2 day,governance 设计
3. **ValidatorRegistry slash burn path** (🟡 VR-M-01) — 1 day,EVM 行为确认
4. **SlashManager.sol 设计 + 实现** (🟡 CROSS-M-02) — 1 week,新合约从零审
5. **跨合约 stake 流向** (🟠 CROSS-H-01) — 0.5 day,economics review

总核心 audit 投入: ~2 周(配合 Tier 1 范围,详见 SECURITY-AUDIT-SCOPE.md §2)。

---

## 8. 自查 vs 外部审计的差异

| 维度 | 自查能找到 | 外部审计能补 |
|------|----------|-------------|
| Syntax / 明显逻辑 bug | ✅ | ✅ |
| OWASP / EVM 已知模式 | ✅ | ✅ + 更系统 |
| 跨合约不变量 | 部分 | ✅ formal verification |
| Gas / 经济攻击向量 | 浅 | ✅ econ 工具 |
| ZK / 密码学 (M-02 VRF) | ❌ | ✅ Least Authority 专审 |
| Fuzzing (Echidna/Medusa) | ❌ | ✅ 必须做 |
| 静态分析 (Slither / Mythril) | ❌ | ✅ 标准 |

**结论:** 自查能识别 ~70% surface-level issues,formal 审计专业判断剩余 30% deeper issues。

---

## 9. 修复进度跟踪(占位 — 审计后填)

| ID | 状态 | 修复 commit | 审计员 verify |
|----|------|------------|---------------|
| AR-C-01 | 🔴 待审计判定 | — | — |
| AR-H-01 | 🟠 待修复 | — | — |
| AR-H-02 | 🟠 待修复 | — | — |
| PF-H-01 | 🟠 待修复 | — | — |
| PF-H-02 | 🟠 待修复 | — | — |
| VR-M-01 | 🟡 待审计判定 | — | — |
| VR-M-02 | 🟡 待审计判定 | — | — |
| VR-M-03 | 🟡 confirmed via testnet | — | — |
| VR-M-04 | 🟡 待修复 (pull-payment) | — | — |
| 其余 | 🔵🟡 待修复 | — | — |

---

## 10. 引用

- `deploy/SECURITY-AUDIT-SCOPE.md` — 完整审计范围
- `deploy/MAINNET_BLOCKERS.md` — 已知阻塞项
- `deploy/M5-READ-PATH-RFC.md` — M5 precompile gap (related to AgentRegistry)
- `deploy/RUNBOOK-NEW-VALIDATOR.md` — ValidatorRegistry 实操经验
- `CLAUDE.md` 项目总览
- Forge tests: `contracts/test/*.t.sol`
- 实测案例: 2026-05-10 V2 register/exit lifecycle (commit `b583208`)
