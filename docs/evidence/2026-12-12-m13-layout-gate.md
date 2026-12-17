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
cd contracts && forge test --match-contract ReputationSourceTest     # 4/4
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


### 4.2 `AgentInfo.reputation` —— 已决策:注册时刻快照(2026-12-12)

**问题**:注册时写 `0`,而 `ReputationOracle` 对任何未打分 Agent 返回 500。
同一个 Agent 于是有两个链上答案,其中一个是 0:

- `0x1004` 把 registry 的 0 带进 AgentStateTable → `0x0101.getReputation` 永远 0;
- `packages/skill/src/middleware/auth.ts` 的 `requireReputation` 读
  `AgentRegistry.getAgent().reputation` → **所有 Agent 的门禁永远拒绝**;
- `packages/monitor` 读 `ReputationOracle` → 500。两个消费端互相矛盾。

**决策**(放弃的两条路与理由见下):注册时写 `INITIAL_REPUTATION = 500`,与
`ReputationOracle.DEFAULT_REPUTATION` 同值;`0x1004` 携带的语义是**注册时刻快照**;
实时分数仍在 `ReputationOracle`,后续通过"写穿回 registry"变成实时镜像
(单独一项 M-13b,与事件驱动同步一起做)。**2026-12-17 更新**:写穿已落地
(`ReputationOracle` 三条写路径回写 `AgentRegistry.setReputation`),见本文 §8 与
[`2026-12-17-m13b-reputation-write-through.md`](2026-12-17-m13b-reputation-write-through.md);
事件驱动同步仍未做。

**未采纳**:

- *解码器去读 `ReputationOracle`* —— 共识路径要多读一个合约地址,验证者也必须读
  同一份,还要在 Rust 里复制 `!_reputationInitialized → 500` 的语义;而 wallet/tier
  本来就必须从 registry 读,多这个地址只增加表面。
- *评分时直接写 registry(现在就做)* —— 评分热路径多一次跨合约写 + 新角色;
  它不解开 M-13 的真阻塞(验证者侧同源读取),所以留到 M-13b。

**改动**(全部本机可验证):

| 位置 | 改动 |
|---|---|
| `contracts/src/AgentRegistry.sol` | 新增 `INITIAL_REPUTATION = 500`,`registerAgent` 用它替换 `0` |
| `contracts/test/ReputationSource.t.sol` | 从"钉住分裂"翻转为"钉住 t0 一致"(当时 4 个测试;2026-12-17 写穿后扩到 8 个):registry 字 / getter / oracle 三者都 500;`INITIAL_REPUTATION == DEFAULT_REPUTATION`;oracle 布局事实;评分后 registry 仍是快照(说明为什么还需写穿) |
| `contracts/test/AgentRegistry.t.sol` / `AgentRegistryLayout.t.sol` | 相应断言从 0 改为 500 / `INITIAL_REPUTATION()` |
| `chain/meritium-node/src/agent_registration_oracle.rs` | 模块文档把"缺口"改成**语义**:快照,且注明每块全量重发是 `O(agents)`、主网前必须改事件驱动(M-13b) |
| `deploy/scripts/check-mainnet-blockers.sh` | 两条新门禁:registry 常量 = 500、oracle 默认值 = 500(现 **65 PASS / 0 FAIL**) |
| `deploy/scripts/check-agent-registry-layout.sh` | `forge inspect` 遇到"artifact 无 storageLayout"时自动 `forge clean && forge build` 重试一次,而不是把缓存问题甩给读者 |

用测试固定下来的是**为什么它们仍会漂移**:`ReputationOracle` 不把分数写回 registry,
且 `isAuthorizedCaller(AgentRegistry) == false`。写穿落地后这个测试已扩展为 8 项
(2026-12-17),原来的"仍会漂移"一条翻转为"必须写穿、未授权就 revert"。

CI 复核:run
[`48930382407`](https://github.com/Goinbit/Meritium/actions/runs/48930382407) 九个 job
全绿,Solidity job 的 `Check formatting` → `Build contracts` →
`AgentRegistry storage-layout gate` → `Run tests` 全部 success。

## 5. 仍未闭环

- 解码器未接入 `build_oracle_bundle`(模块已声明、未构造);
- 没有一次"部署 AgentRegistry → registerAgent → 节点读取 → 0x0101 可查"的真链 E2E;
- 4.1 未定方案(已有尾部顺序测试,但那只把约束钉住,不是修复);
- 4.2 已决策并改完"注册时一致"这一半;~~评分写穿 registry~~(2026-12-17 已做,
  §8);**仍缺**:每块全量重发改成事件驱动(M-13b part 2),
  `AgentStateTable::update_reputation` 仍无调用者。

主网继续要求 `[meritium].registrations_enabled = false`。

## 6. 同类跨语言绑定:0x1004 calldata(顺带补的)

M-13 的解码器读 slot,0x1004 的 calldata 则是反过来:Rust 按 ABI 编码,C++ 按
**裸字节偏移**解析。一样是"两侧互相看不见"的问题,而且坏掉时不会报错——只会把
错误的 tier / reputation 写进 AgentStateTable,再由 `0x0101.getReputation` 当真理
返回。刚好这轮把 reputation 的语义改了,这条链路的字节位置就更值得钉住。

`deploy/scripts/check-agent-registration-abi.sh`(13 项)不复制字面量,而是从 ABI
形状反推:

```
selector            0 .. 4
bytes32 agent_id    4 .. 36
address wallet     36 .. 68   → 右对齐 48..68
uint8   tier       68 .. 100  → 低字节 99
uint16  reputation 100 .. 132 → 大端 130..132
```

再要求 C++ 的 `parse_agent_registration_update` 与推导逐项一致(`cd + 36 + 12, 20`、
`cd[99]`、`cd[130] << 8 | cd[131]`、`size() < 132`、`0x1004`、tier>4 的哨兵映射、
系统交易白名单),并检查 Rust 编码器的书写顺序与 Rust 测试钉住的偏移。

负向验证(每次改完复原,复原后 13/13):

| 改法 | 结果 |
|---|---|
| `cd[130] << 8 \| cd[131]` → `cd[131] << 8 \| cd[130]`(翻转字节序) | `[FAIL] C++ reputation bytes drifted` |
| `data.size() < 132` → `< 136` | `[FAIL] C++ calldata length floor drifted from the ABI size` |
| 目标地址 `0x1004` → `0x1005` | `[FAIL] destination differs between C++ and Rust` |
| Rust 中 agent_id / wallet 两个 word 调序 | `[FAIL] Rust encoder writes the words out of ABI order` |

Rust 侧另加两个单测(`monad-bft af485694`):

- `calldata_round_trips_through_the_cpp_decode_rules` — tier 1..4 × reputation
  {0, 1, 255, 256, 500, 1000, 65535},按 C++ 的规则解码回相同的值(255/256 跨字节
  边界、65535 是 u16 上限),并断言 payload 以上的填充字节全为 0;
- `out_of_range_tier_encodes_verbatim_and_decodes_to_the_sentinel` — tier > 4
  编码为原值,执行层折成 `AgentTier::Unregistered`。

`check-mainnet-blockers.sh` 把它算作一条(当时 **66 PASS / 0 FAIL**;2026-12-17
M-13b 写穿再加 4 条后为 **70 PASS / 0 FAIL**),
`verify-all.sh` 有自己的具名步骤(现 **17 步**),`cargo test -p monad-system-calls`
**31 passed**。`ci.yml` 的 Protocol job 也给了它一个具名步骤
(`0x1004 calldata ABI binding`),因为 `protocol-check.sh` 会把 blockers 的输出
转存到临时文件,否则 CI 上看不见这 13 项。CI 复核:run
[`48943746339`](https://github.com/Goinbit/Meritium/actions/runs/48943746339)
九个 job 全绿,Protocol job 的步骤 6 即该门禁,结果为 success。

## 7. 复现命令


```bash
./deploy/scripts/check-agent-registry-layout.sh          # 10 PASS / 0 FAIL
cd contracts && forge test --match-contract AgentRegistryLayoutTest   # 4/4
cd contracts && forge test --match-contract ReputationSourceTest     # 8/8
cd contracts && forge fmt --check                        # 必须为空
cd chain/meritium-node && cargo test --lib agent_registration_oracle   # 4/4
cd monad-fork/monad-bft && cargo test -p monad-system-calls --lib   # 31/31
./deploy/scripts/check-agent-registration-abi.sh         # 13 PASS / 0 FAIL
./deploy/scripts/check-mainnet-blockers.sh               # 70 PASS / 0 FAIL
cd contracts && forge test                               # 388 passed / 0 failed
```

## 8. 2026-12-17 更新:M-13b part 1 声誉写穿

- 提交 `4e141fe`(`m13b: mirror ReputationOracle scores into AgentRegistry`)
- 详见独立证据:[`2026-12-17-m13b-reputation-write-through.md`](2026-12-17-m13b-reputation-write-through.md)
- 摘要:`AgentRegistry` 新增 owner 授权的 reputation writer 角色与
  `setReputation`(拒绝未注册 / `> 1000`、不受 pause 影响);`ReputationOracle`
  的 `updateReputation` / `batchUpdateReputation` / `applyReputationDecay` 全部
  回写 `AgentRegistry`;未授权时评分 revert(不静默留旧值);四个部署入口都授权。
- 本机验证:`forge test` **388 passed / 0 failed**(`ReputationSource.t.sol` 8/8,
  `AgentRegistry.t.sol` 新增 8 项);`check-mainnet-blockers.sh` **70 PASS / 0 FAIL**;
  `verify-all.sh` **PASS=17 FAIL=0 SKIP=0**;布局门禁仍 **10/0**(新 mapping 追加在
  `_slashers` 之后,既有 slot 不动)。
- CI:[`49950272086`](https://github.com/Goinbit/Meritium/actions/runs/49950272086)
  (9/9 绿,见新证据文档 §4)。
- 仍未做:M-13b part 2 事件驱动 `0x1004` 同步、M-13 live E2E(验证者侧同源读取)。
