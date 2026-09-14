# Slither 静态分析分诊报告 — 2026-09-15

> 工具: slither 0.11.6（102 detectors）· 范围: contracts/src 全部 33 个合约
> 修复后统计: **0 真实 High · 4 误报 High · 28 Medium（主要为定点数风格/信息类）· 62 Low**
> 修复前: 5 High / 31 Medium / 212 总发现 → 修复后: 4 High（均为已核实误报）/ 28 Medium / 207 总发现

## 已修复（本轮）

| # | 发现 | 位置 | 修复 |
|---|------|------|------|
| 1 | **shadowing-state [High]** — `ReputationOracle._owner` 遮蔽 OZ `Ownable._owner` 基类槽位。声明的 `_owner` 只在构造器写一次、从不读取；真实权限全走基类。若日后有人以为该变量生效做 transferOwnership 对齐，会造成授权分歧 | `src/ReputationOracle.sol:106,161` | 删除遮蔽声明与赋值，留 NOTE 注释防止回归 |
| 2 | uninitialized-local [Medium] — `ValidatorRegistry.activeValidatorCount()` / `totalStake()` 的 `active` / `sum` 未显式初始化（Solidity 零值初始化，行为无差，属风格） | `src/ValidatorRegistry.sol:196,231,243` | 显式 `= 0` |

## High 分诊为误报/设计使然（留存记录，无需改动）

| 发现 | 位置 | 结论 |
|------|------|------|
| arbitrary-send-eth — `_deactivateAgent` | `src/AgentRegistry.sol:520` | 三个调用点核查：① `deactivateAgent()` 要求 `msg.sender == masterWallet` 且退款给 msg.sender；②③ slash/force 路径 `refundStake=false` 不发 ETH。无法任意转账 |
| incorrect-return ×2 — `constructor` / `_fallback` | `src/upgrades/MeritiumProxy.sol` | 标准 ERC1967 代理模式：构造器 delegatecall 初始化、fallback 委托并透传返回数据。与 OpenZeppelin 参考实现一致 |
| uninitialized-state — `EchidnaHarness.proposalIds` | `src/verification/Echidna.sol` | 模糊测试夹具（fuzz harness），非生产合约 |

## Medium 主要类别（供审计公司参考）

- **divide-before-multiply ×8** — `ReputationOracle.calculatePoAWScore` 及其系数函数。逐段核查为 `(x * coeff) / PRECISION` 先乘后除的 1e18 定点数标准写法，单步舍入误差 ≤1e-18，非缺陷
- **tautological-compare / incorrect-equality ×14** — 集中在 `src/verification/Invariants.sol`、`Echidna.sol` 断言/夹具代码，非生产路径
- **reentrancy-no-eth — SlashManager.slash** — 带 `nonReentrant` + `onlySlasher`，外部调用对象为受信任的 AgentRegistry
- **locked-ether — MeritiumProxy** — payable receive/fallback 是代理转发质押 ETH 的设计要求

## 复现命令

```bash
pip install slither-analyzer   # 或 python3 -m venv
cd contracts && slither . --json report.json
forge test                     # 修复后回归: 307/307 通过
```
