# Static Analysis & Coverage — 审计前置证据包

**生成日期:** 2026-09-15 · 本地全量验证（macOS, forge 1.5.1 / slither 0.11.6）

> **审计公司请注意:** 本文是自动化工具输出 + 人工分诊的诚实记录，随代码持续更新。
> 配套阅读: `SLITHER-TRIAGE-2026-09-15.md`（contracts/ 下，Slither 全量分诊）。

---

## 1. 工具矩阵

| 工具 | 版本 | 范围 | 结果 |
|------|------|------|------|
| forge test | 1.5.1 | 全部 17 测试套件 | **307/307 通过** |
| slither | 0.11.6 | 33 合约 × 102 detectors | 修复后 4 High（全为核实误报）/ 28 Medium |
| aderyn | 0.1.9 | src/ 全量 | 9 High → 分诊后 **1 处真实死代码已删 + 1 处接口重名已改**，其余误报（§4） |
| forge coverage | 1.5.1 | 全部测试驱动 | 见 §2 |

## 2. 测试覆盖率（LCOV, 2026-09-15）

### 2.1 核心生产合约（审计主对象）— 全部 ≥86%

| 合约 | 行覆盖率 | 测试数 |
|------|---------|--------|
| ProtocolFund.sol | **100%** | 22 |
| SubWalletFactory.sol | **100%** | (经 SubWallet 套件) |
| AgentDAO.sol | 99.0% | 31 |
| MTCToken.sol | 98.5% | 31 |
| ValidatorRegistry.sol | 97.3% | 30 |
| ReputationOracle.sol | 97.0% | 32 |
| SlashManager.sol | 94.4% | 21 |
| SubWallet.sol | 93.6% | 33 |
| TaskMarket.sol | 93.1% | 31 |
| AgentRegistry.sol | 92.2% | 41 |
| FounderVesting.sol | 86.4% | 8 |

另有 `CrossContractInvariants.t.sol`（invariant 套件，95.6% 自身覆盖）驱动跨合约状态机。

### 2.2 已知覆盖缺口（请审计重点核查）

> 更新 2026-11-04: `src/upgrades/` 0% 缺口已由 `test/upgrades/UpgradePath.t.sol`（42 tests）关闭——
> MeritiumProxy 91.4% / ProxyAdmin 98.5% / UpgradeGuard 92.6%（行覆盖）。全仓回归 349/349。

| 模块 | 覆盖 | 说明 |
|------|------|------|
| ~~`src/upgrades/`~~ | ~~0%~~ → **91-98%** | 已关闭。测试固化了三个非显而易见行为：代理真函数选择器优先于 fallback（`_fallback` 的 admin 自委托分支为死代码）、`upgradeProxyAndCall` 整笔原子回滚、`UpgradeGuard.rollback` 豁免冷却且不回写历史 |
| `src/libraries/` — AgentLib / MeritiumMath | 0%（LCOV 口径） | internal 库函数被内联进调用方，行归属可能在调用方文件；需审计确认真实执行路径 |
| `src/verification/` — Echidna / Invariants 夹具 | 0% | 需要 echidna runner（未纳入 CI）；夹具本身非生产代码 |
| 13 个 Deploy `.s.sol` 脚本 | 0% | 部署脚本，预期仅人工 + 测试网演练覆盖（Anvil 演练见下） |

### 2.3 ⚠️ 测试驱动的关键修复：MeritiumProxy 构造器初始化 payload 错误（2026-11-04）

写升级路径测试时发现 **Slither 与 Aderyn 均未检出的真实 bug**：

- **位置**: `src/upgrades/MeritiumProxy.sol` 构造器
- **旧实现**: `if (_data.length > 0) { _delegate(_implementation); }`，而 `_delegate` 内部用
  `calldatacopy(0, 0, calldatasize())` 复制 calldata。运行期 fallback 场景下 calldata 就是消息本体，
  没问题；但构造器执行时 calldata 是【构造参数】（impl/admin/_data 的完整 ABI 编码），
  delegatecall 的 payload 因此变成整段构造参数而非 `_data` → **任何带初始化数据的代理部署必然 revert**
- **主网影响**: `MainnetDeploy.s.sol:200` 部署 MTCToken 代理时传 `initialize(address)` ——
  主网部署脚本第一步就会失败。此脚本此前从未被执行过（0% 覆盖），故从未暴露
- **修复**: 构造器改为标准 OZ 模式——显式对 `_data` 做 delegatecall 并透传 revert 数据
- **教训**: 手写代理通过了两个静态扫描器的 "ERC1967 标准模式" 判定，但语义级错误只有执行路径测试能抓到

### 2.4 全量数字说明

全仓库行覆盖率 42.7%（1244/2912）——分母包含 OZ vendor 文件、脚本与夹具。**核心 11 合约加权覆盖率 ≈ 95%**，才是审计对象的正确口径。

## 3. Slither 分诊摘要（详见 SLITHER-TRIAGE-2026-09-15.md）

- **已修复**: ReputationOracle `_owner` 状态遮蔽（High）；ValidatorRegistry 局部变量显式初始化
- **核实误报（High ×4）**: ERC1967 代理 incorrect-return ×2 / AgentRegistry 退款路径（三调用点有守卫）/ Echidna 夹具
- **Medium 主体**: divide-before-multiply ×8（1e18 定点数先乘后除，误差 ≤1e-18）；tautology/incorrect-equality 集中在测试夹具

## 4. Aderyn 分诊摘要（0.1.9，报告全文 `contracts/report.md`）

### 已修复（本轮，回归 307/307）

| 发现 | 位置 | 处置 |
|------|------|------|
| H-7 tautology — `isValidReputation(uint256)` 恒真（`uint256 >= 0`）| `src/libraries/AgentLib.sol:125` | 全仓库零调用点，属无效"校验"死代码 → **删除** |
| H-3 合约重名 — `contract MeritiumProxy`（MeritiumProxy.sol）与 `interface MeritiumProxy`（ProxyAdmin.sol 内部声明）| `src/upgrades/ProxyAdmin.sol:316` | 任何文件同时导入两者即编译冲突的地雷 → 接口改名 **`IMeritiumProxy`**，7 处引用同步 |

### 分诊为误报/设计使然

| 发现 | 位置 | 结论 |
|------|------|------|
| H-1 encodePacked | SlashManager:249（拼接 reason 字符串，不过哈希）；SubWalletFactory:130（CREATE initcode 标准写法）| 无碰撞面 |
| H-2 Unprotected initializer | MTCToken:597 | `internal` 函数仅在构造器调用，非公开 initialize |
| H-4 Uninitialized counters | AgentDAO:57 等 | Solidity 零值初始化计数器惯用法 |
| H-5 Yul `return` | MeritiumProxy:130 | 代理转发 `return(0, returndatasize())` 标准模式 |
| H-6 ETH 发送无守卫 ×4 | 各合约 | 均带鉴权 modifier 或为自助创建（调用方给自己新钱包注资）|
| H-8 Weak randomness | Echidna.sol | 模糊测试夹具 |
| H-9 locks ether | ProtocolFund（有 2-of-3 多签 execute 提款）/ MeritiumProxy（代理转发）| 设计使然 |

### Low ×11

L-2 pragma 宽松 / L-5 事件缺 indexed / L-6 nonReentrant 修饰顺序 / L-7 PUSH0（EVM 兼容性，主网为自有链不受限）等 — 属代码卫生项，列为审计前的 backlog，不阻塞。

## 5. 复现命令

```bash
cd contracts
forge test                      # 307/307
forge coverage --report lcov    # 本文件 §2 数据源
slither . --json report.json    # §3 数据源
```
