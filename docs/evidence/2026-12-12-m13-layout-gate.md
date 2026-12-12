# M-13 — AgentRegistry 布局从编译器反推并双向锁定（2026-12-12）

三件事:把"Rust 解码器与合约布局一致"从人工注释变成可执行门禁,补一个跑真实
注册流程的 forge 测试,并记录复核中发现的**两个不是解码问题**的缺口。

## 1. 为什么需要门禁

`chain/meritium-node/src/agent_registration_oracle.rs` 直接按裸 slot 读
`AgentRegistry`:

| 常量 | 值 | 来源 |
|---|---|---|
| `SLOT_AGENTS_MAPPING` | 1 | `mapping(bytes32 => AgentInfo) _agents` |
| `SLOT_AGENT_IDS_ARRAY` | 3 | `bytes32[] _agentIds` |
| `AGENT_OFFSET_WALLET_TIER` | base+1 | `masterWallet`(offset 0, 20B) + `tier`(offset 20, 1B) |
| `AGENT_OFFSET_REPUTATION` | base+2 | `uint256 reputation` |
| `AGENT_OFFSET_REGISTRATION` | base+4 | `registeredAt`(offset 0, 8B) + `isActive`(offset 8, 1B) |

这些常量错过一次(旧草稿是 slot 0/1 且把 reputation 当成打包字节),错的时候
不会报错:oracle 读到零 → 零笔 0x1004 → 链上静默不注册。所以需要一道会在编译
期布局变化时立刻红的检查。

## 2. 门禁脚本

`deploy/scripts/check-agent-registry-layout.sh`:

- 跑 `forge inspect src/AgentRegistry.sol:AgentRegistry storageLayout --json`;
- 用编译器给出的 `storage[].slot/offset` 与 `types[struct].members[]` 反推;
- 按 Solidity 的低位打包规则 `32 - offset - width .. 32 - offset` 重新算出
  钱包/等级/注册时间/活跃位的字节位置,再与 Rust 常量比较。

本地运行:

```
$ ./deploy/scripts/check-agent-registry-layout.sh
[PASS] M-13: _agents mapping slot matches the decoder
[PASS] M-13: _agentIds array slot matches the decoder
[PASS] M-13: slot 0 is still OZ _owner/_paused, not an Agent mapping
[PASS] M-13: masterWallet/tier word offset matches the decoder
[PASS] M-13: reputation is a full word at the decoder's base+2
[PASS] M-13: registeredAt/isActive word offset matches the decoder
[PASS] M-13: masterWallet byte range matches the packed layout
[PASS] M-13: tier byte matches the packed layout
[PASS] M-13: registeredAt byte range matches the packed layout
[PASS] M-13: isActive byte matches the packed layout

Summary: PASS=10 FAIL=0
```

反向验证(临时把 `SLOT_AGENTS_MAPPING` 改成 2,随后复原):

```
[FAIL] M-13: _agents mapping slot matches the decoder — contract slot 1 != decoder 2
Summary: PASS=9 FAIL=1
exit=1
```

没有 forge 时脚本显式失败;`SKIP_IF_NO_FORGE=1` 才会输出 `SKIP` 并返回 0,
避免"工具缺失 = 绿"。

## 3. forge 端到端布局测试

`contracts/test/AgentRegistryLayout.t.sol` 跑真实注册(`registerAgent{value: 500 ether}`),
然后用 `vm.load` 读**解码器会读的那几个字**,与 `getAgent()` 逐字段比对:

- `testSlotZeroIsOwnableNotAgentStorage` — slot 0 低 20 字节是 `_owner`;
  旧草稿把 `_agents` 当 slot 0,这条防止它"看起来又能用"。
- `testRegisteredAgentDecodesFromTheOraclesWords` — 钱包(base+1 低 20 字节)、
  等级(base+1 第 160 位起 → 大端 byte 11)、reputation(base+2)、
  `registeredAt`(base+4 低 8 字节)、`isActive`(base+4 byte 23)全部对上。
- `testAgentIdsArrayIsAtSlotThree` — slot 3 是长度,元素在 `keccak256(3)`。
- `testReputationWordIsTheFieldTheContractServes` — 先断言当前永远是 0,再
  `vm.store` 500 证明 base+2 确实是 getter 读取的字段(见下面缺口 2)。

```
$ cd contracts && forge test --match-contract AgentRegistryLayoutTest   # 4/4
cd contracts && forge test --match-contract ReputationSourceTest     # 3/3
[PASS] testAgentIdsArrayIsAtSlotThree() (gas: 8338)
[PASS] testRegisteredAgentDecodesFromTheOraclesWords() (gas: 19171)
[PASS] testReputationWordIsTheFieldTheContractServes() (gas: 21966)
[PASS] testSlotZeroIsOwnableNotAgentStorage() (gas: 5416)
Suite result: ok. 4 passed; 0 failed; 0 skipped
```

顺带修了 `ci.yml` Solidity job 的红灯:`ValidatorRegistry.sol` /
`IValidatorRegistry.sol` / `ValidatorRegistry.t.sol` 自 C4 改动后有纯换行差异,
`forge fmt --check` 一直失败,导致 `forge test` 从那时起被**跳过**。`forge fmt`
修复后本地全量:

```
Ran 23 test suites: 372 tests passed, 0 failed, 0 skipped
```

CI 复核:run
[`48921130223`](https://github.com/Goinbit/Meritium/actions/runs/48921130223) 九个
job 全绿;Solidity job 的步骤顺序现在是 `Check formatting` → `Build contracts`
→ `AgentRegistry storage-layout gate` → `Run tests`,四项均为 success(Solidity
job 自 C4 起第一次完整跑完测试)。

## 4. 两个不能靠"接 bundle"解决的缺口

### 4.1 验证者逐位比对,proposer-only oracle 必被拒

`monad-system-calls/src/validator.rs:222` 用
`generate_expected_system_calls_for_validation` 生成期望列表,注册项来自
`MeritiumSystemCallConfig.registration`(节点本地配置);随后 `:238` 比长度、
`:247` 逐位比内容。只给 proposer 装 live oracle,验证者就少一笔/内容不同 →
`UnexpectedSystemTransaction`,区块永远拿不到 2/3 quorum。

所以 M-13 的真链 E2E 不是"把 oracle 塞进 `build_oracle_bundle`",而是要让
**验证者也在同一个区块读到同一份注册表状态**(或在执行层授权 0x1004,而不是
在系统交易列表层面比对)。这是架构改动,不是接线。

这个约束现在有测试钉住(`monad-bft` `421f2187`):

- `registration_tail_matches_the_bundle_order` — 用同一 seq num 分别生成验证者
  的 expected tail 与 proposer 的 bundle,再逐项跑
  `validate_system_transaction_input`;顺序或编码任一侧改动即失败。
- `registration_on_one_side_only_is_a_length_mismatch` — 断言只走上游的
  proposer 完全没有 0x1004 交易,而验证者的列表正好多一笔,即先撞长度检查。

两个测试跑在 `build-evidence.yml` 的
`cargo test -p monad-node-config -p monad-system-calls -p monad-chain-config --lib`
步骤里,`./deploy/scripts/verify-all.sh` 也会在本地跑一次(29 passed)。
CI 复核:Build Evidence
[`48927445183`](https://github.com/Goinbit/Meritium/actions/runs/48927445183)
四个 job 全绿,"Test Meritium-touched pure-Rust crates" 日志里能看到
`registration_tail_matches_the_bundle_order ... ok` 与
`test result: ok. 29 passed`。


### 4.2 `AgentInfo.reputation` 链上永远是 0

- `AgentRegistry.registerAgent` 写入 `reputation: 0`(`contracts/src/AgentRegistry.sol:155`),
  之后没有任何代码写这个字段;
- 真正的分数在 `ReputationOracle`(`_reputations` + 默认 500 + 30 天 1% 衰减),
  它不回写 registry;
- `AgentStateTable::update_reputation` 没有任何调用者(只出现在声明/定义/测试)。

因此 live 路径即使跑通,写进 AgentStateTable 的 reputation 也是 0,
`0x0101.getReputation` 永远返回 0。需要产品决策:回写 registry、解码时读
`ReputationOracle`、还是注册交易不再携带 reputation。

这个"一个 Agent 两个声誉答案"的分裂现在有测试固定下来,而不是只写在文档里:
`contracts/test/ReputationSource.t.sol`(3 个测试)部署真实的
`AgentRegistry` + `ReputationOracle`,注册一个 Agent,然后断言

```
registry  AgentInfo.reputation (base+2)      = 0    ← 0x1004 会带进 AgentStateTable
oracle    ReputationOracle.getReputation(id) = 500  ← 从未被打分时的默认值
oracle    _reputations 条目                  = 未写入
oracle    isAuthorizedCaller(AgentRegistry)  = false
```

顺带钉住决策会依赖的布局事实:`ReputationOracle` 的 slot 0 是 OZ `_owner`、
slot 1 是 `agentRegistry`、slot 2 是 `_reputations`;`500` **不存在于存储里**,
是 `_getEffectiveReputation` 里的 Solidity 默认值——所以"解码时读
ReputationOracle"这条路线必须同时复刻默认值(还有衰减),不是读一个 slot 就完事。

选定方案后要改的就是这个测试:它现在断言的是分裂,必须改成断言选定的行为,
否则它会在修复后变红——这是有意的。

## 5. 仍未闭环

- 解码器未接入 `build_oracle_bundle`(模块已声明、未构造);
- 没有一次"部署 AgentRegistry → registerAgent → 节点读取 → 0x0101 可查"的真链 E2E;
- 4.1 / 4.2 未定方案(前者已有尾部顺序测试,后者已有双答案测试,但两者都只是把
  现状钉住,不是修复)。

主网继续要求 `[meritium].registrations_enabled = false`。

## 6. 复现命令

```bash
./deploy/scripts/check-agent-registry-layout.sh          # 10 PASS / 0 FAIL
cd contracts && forge test --match-contract AgentRegistryLayoutTest   # 4/4
cd contracts && forge test --match-contract ReputationSourceTest     # 3/3
cd contracts && forge fmt --check                        # 必须为空
cd chain/meritium-node && cargo test --lib agent_registration_oracle   # 4/4
cd monad-fork/monad-bft && cargo test -p monad-system-calls --lib   # 29/29
./deploy/scripts/check-mainnet-blockers.sh               # 63 PASS / 0 FAIL
```
