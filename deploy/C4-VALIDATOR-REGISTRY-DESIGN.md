# C4 ValidatorRegistry — 主网验证者注册设计稿

> 替代 `epoch_length = 1_000_000` workaround 的正式架构方案
>
> 版本 1.1 · 2026-12-08
>
> 状态: **链上路径已接线**（合约 + Rust 解码 + `monad-node` valset 源 +
> 门禁检查）。仍需：epoch 边界运行证据（见 `deploy/MAINNET_BLOCKERS.md` M-06）。

## 0. 实施状态（2026-12-08）

| 层 | 位置 | 状态 |
|----|------|------|
| 合约 | `contracts/src/ValidatorRegistry.sol` | ✅ `bytes secpPubkey`（33 字节），`snapshot()` 返回 `bytes[]` |
| Rust 解码 | `chain/meritium-node/src/validator_registry.rs` | ✅ `read_validator_set()`，`node_id: [u8; 33]` |
| valset 源 | `monad-fork/monad-bft/monad-node/src/meritium_valset.rs` | ✅ `registry_valset_fn()` → `ValsetTriedbAccess`（复用现有 handle） |
| 接线 | `monad-fork/monad-bft/monad-node/src/main.rs` | ✅ 配置了地址就走 `try_new_with_meritium` |
| 主网启动门槛 | `monad-fork/monad-bft/monad-node/src/state.rs` | ✅ 主网缺 `validator_registry_address` 直接拒绝启动 |
| 门禁 | `deploy/scripts/check-mainnet-blockers.sh` | ✅ 6 条 C4 断言（含"函数真的被调用"） |

> 为什么强调 `bytes`：`0x02‖x` 与 `0x03‖x` 是同一私钥的两个点（k 与 n-k）。
> 存 32 字节（去掉 prefix）会让链上无法判断是哪一个，而这个 bit 对没有私钥的
> 节点无法从本地配置补回来 —— 等于验证者身份不可独立验证。合约与 Rust 两侧
> 现在都保留完整 33 字节，`secpToOperator` 以 x 坐标为键防止一人占两席。
>
> 另一个容易踩的坑是 `StorageReader` 不带 `Send + Sync` 超 trait。BFT 的
> `ValsetFn` 拿到的是 `&dyn ValsetTriedbAccess`，它背后的 `TriedbHandle` FFI
> 指针既不是 `Send` 也不是 `Sync`；把 marker 放在 trait 上就必须给那个借用包装
> 写 `unsafe impl Send`，等于让编译器停止检查。现在 marker 写在真正跨线程共享的
> 位置（`Arc<dyn StorageReader + Send + Sync>` 与 oracle bundle），单次借用调用
> 的 reader 直接实现 `StorageReader` 即可。

---

## 1. 问题陈述

### 1.1 当前 workaround

```rust
// monad-fork/monad-bft/monad-chain-config/src/lib.rs:248
epoch_length: SeqNum(1_000_000),  // 永久 workaround,假装临时
```

### 1.2 根因 — `EmptyValidatorSet` panic

**触发路径**(monad-bft `validator_set.rs:198`):

```rust
fn create(validators: Vec<(NodeId, Stake)>) -> Result<ValidatorSet, _> {
    if vmap.is_empty() {
        return Err(ValidatorSetCreationError::EmptyValidatorSet);
    }
    // ...
}
```

monad-bft 在 epoch 边界(`block_num % epoch_length == 0`)调用 `validator_set_at_epoch(next_epoch)`。如果该 epoch 没有任何注册的 validator,返回空 vec,`create()` 报错,节点 panic。

### 1.3 为什么是 `1_000_000`?

每 epoch ~11.6 天(单链 ~2.5 块/秒)。设这么长是为了**长期不触发 epoch 边界**,避开 EmptyValidatorSet 路径。

### 1.4 这造成什么问题(主网)

| 维度 | 11.6 天 epoch 的代价 |
|------|----------------------|
| 新验证者上线 | 等近 2 周才被识别 |
| Slashing 生效 | 同上,惩罚响应慢 |
| DAO 快照 | 治理频率过低 |
| 退出验证者 | 需要 2 周才能取出质押 |
| epoch reward 重新计算(B5 减半) | 减半粒度过粗 |
| 主网信任度 | "动态 validator set" 是 Layer-1 标配,缺失 = 减分 |

### 1.5 上游 Monad 标杆

```rust
// monad_devnet (我们 fork 的 base)
epoch_length: SeqNum(10_000),   // ~70 分钟 @ 0.4s/块,即 1 小时左右

// monad_testnet
epoch_length: SeqNum(50_000),   // ~5.5 小时
```

**Meritium 主网目标:`epoch_length = 50_000`(5.5 小时)** — 跟 Monad testnet 持平,行业惯例。

---

## 2. 解决方案架构

### 2.1 总体设计

```
                    ┌────────────────────────────┐
                    │  ValidatorRegistry.sol     │
                    │  (链上,所有验证者状态)    │
                    │                            │
                    │  • register(bls,secp,ip)   │
                    │  • exit()                  │
                    │  • snapshot() view         │
                    │  • slash(victim,bps)       │
                    └────────────┬───────────────┘
                                 │
                                 │ epoch boundary
                                 │ (Rust 读链上 storage)
                                 ▼
                    ┌────────────────────────────┐
                    │  monad-bft 共识层          │
                    │                            │
                    │  validator_set_at_epoch =  │
                    │    1. snapshot() 链上      │
                    │    2. 若空 → fallback      │
                    │       to previous epoch    │
                    │    3. 永不 panic           │
                    └────────────────────────────┘
```

### 2.2 三个关键组件

| 组件 | 位置 | 职责 |
|------|------|------|
| `ValidatorRegistry.sol` | `contracts/src/` | 链上注册表 + stake 池 + slashing 接口 |
| `MeritiumValidatorOracle` | `chain/meritium-node/src/validator_registry.rs`(新建) | Rust 端读 contract storage,生成 `Vec<(NodeId, Stake)>` |
| `epoch_manager.rs` 改造 | `monad-bft/monad-validator/` | 在 epoch 边界调用 oracle,**EmptyValidatorSet 时 fallback 而非 panic** |

### 2.3 Fallback 策略 — 永不 panic

```
读 ValidatorRegistry.snapshot() at next epoch:
  ├─ 非空 → 用新集合
  ├─ 空 + previous epoch 非空 → 复用 previous epoch
  ├─ 空 + previous 也空 (创世异常) → 用 validators.toml hardcode 兜底
  └─ 任何情况下都不 panic
```

---

## 3. Solidity 合约规范

### 3.1 存储布局

```solidity
// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

contract ValidatorRegistry {
    // ===== Constants =====
    uint256 public constant MIN_STAKE = 5_000 ether;          // 5,000 MTC 起注册
    uint256 public constant FOUNDER_STAKE = 15_000 ether;     // Tier 4 创始人
    uint256 public constant EXIT_NOTICE_EPOCHS = 2;           // 退出公告期(2 epoch)
    uint256 public constant MAX_VALIDATORS = 100;             // 主网容量上限

    // ===== Storage =====
    /// @dev Solidity 没有 bytes48 / bytes64,> 32 字节的字段用 dynamic `bytes`
    struct Validator {
        // 33 bytes: 0x02/0x03 ‖ x = BFT node_id 本身。
        // 曾经是 `bytes32`(去掉 prefix),那是错的:0x02‖x 与 0x03‖x 是同一
        // 私钥的两个点(k 与 n-k),去掉 prefix 后链上再也无法还原是哪一个,
        // 而没有私钥的节点无法从本地配置补回来。
        bytes secpPubkey;
        bytes blsPubkey;          // 48-byte BLS12-381,dynamic 存
        bytes nameRecordSig;      // 64-byte NameRecord 签名,dynamic 存
        uint128 stake;            // wei
        uint64 registeredAtEpoch; // 注册生效 epoch
        uint64 exitsAtEpoch;      // 0 = active; 否则退出生效 epoch
        address operator;         // EOA 控制者(可执行 exit / claim)
        string ipPort;            // "47.82.156.191:8000" 等
    }

    mapping(address => Validator) internal _validators; // operator → validator
    mapping(bytes32 => address) public secpToOperator;  // x 坐标 → operator(防重复)
    address[] public activeOperators;                   // 主索引,for snapshot()

    // ===== Events =====
    event ValidatorRegistered(address indexed operator, bytes secpPubkey, uint128 stake, uint64 effectiveEpoch);
    event ValidatorExitRequested(address indexed operator, uint64 exitsAtEpoch);
    event ValidatorExited(address indexed operator, uint128 stakeReturned);
    event ValidatorSlashed(address indexed operator, uint128 amount, string reason);
}
```

### 3.2 核心函数

```solidity
/// 注册新 validator(任何持有 ≥ MIN_STAKE MTC 的人都可调用)
/// 必须 attach >= MIN_STAKE wei 作为质押
function register(
    bytes calldata secpPubkey,
    bytes calldata blsPubkey,
    bytes calldata nameRecordSig,
    string calldata ipPort
) external payable {
    require(msg.value >= MIN_STAKE, "stake too low");
    require(_validators[msg.sender].secpPubkey.length == 0, "already registered");
    require(secpPubkey.length == 33, "secp pubkey must be 33 bytes");
    require(secpPubkey[0] == 0x02 || secpPubkey[0] == 0x03, "bad prefix");
    require(secpToOperator[xCoord(secpPubkey)] == address(0), "secpPubkey collision");
    require(activeOperators.length < MAX_VALIDATORS, "full");

    uint64 effective = uint64(currentEpoch() + 1); // 下个 epoch 生效

    _validators[msg.sender] = Validator({
        secpPubkey: secpPubkey,
        blsPubkey: blsPubkey,
        nameRecordSig: nameRecordSig,
        stake: uint128(msg.value),
        registeredAtEpoch: effective,
        exitsAtEpoch: 0,
        operator: msg.sender,
        ipPort: ipPort
    });
    secpToOperator[xCoord(secpPubkey)] = msg.sender;
    activeOperators.push(msg.sender);
    emit ValidatorRegistered(msg.sender, secpPubkey, uint128(msg.value), effective);
}

/// 申请退出(2 epoch 公告期后才可 claim)
function requestExit() external {
    Validator storage v = _validators[msg.sender];
    require(v.secpPubkey.length != 0, "not registered");
    require(v.exitsAtEpoch == 0, "already exiting");
    v.exitsAtEpoch = uint64(currentEpoch() + EXIT_NOTICE_EPOCHS);
    emit ValidatorExitRequested(msg.sender, v.exitsAtEpoch);
}

/// 公告期满后取回质押(stake - 任何已 slash 的部分)
function claimExit() external {
    Validator storage v = _validators[msg.sender];
    require(v.exitsAtEpoch > 0 && currentEpoch() >= v.exitsAtEpoch, "not yet");
    uint128 amount = v.stake;
    bytes32 x = xCoord(v.secpPubkey);
    delete _validators[msg.sender];
    delete secpToOperator[x];
    _removeFromActive(msg.sender);
    (bool ok, ) = msg.sender.call{value: amount}("");
    require(ok, "transfer failed");
    emit ValidatorExited(msg.sender, amount);
}

/// 关键:Rust 端在 epoch 边界调用,获取活跃 validator 集合
/// 排除已请求退出且 exitsAtEpoch <= 当前 epoch 的
function snapshot() external view returns (
    bytes[] memory secpPubkeys,
    bytes[] memory blsPubkeys,
    uint128[] memory stakes,
    string[] memory ipPorts
) {
    uint256 cur = currentEpoch();
    uint256 active = 0;
    for (uint256 i = 0; i < activeOperators.length; i++) {
        Validator storage v = _validators[activeOperators[i]];
        if (v.registeredAtEpoch <= cur && (v.exitsAtEpoch == 0 || v.exitsAtEpoch > cur)) {
            active++;
        }
    }
    secpPubkeys = new bytes[](active);
    blsPubkeys = new bytes[](active);
    stakes = new uint128[](active);
    ipPorts = new string[](active);
    uint256 j = 0;
    for (uint256 i = 0; i < activeOperators.length; i++) {
        Validator storage v = _validators[activeOperators[i]];
        if (v.registeredAtEpoch <= cur && (v.exitsAtEpoch == 0 || v.exitsAtEpoch > cur)) {
            secpPubkeys[j] = v.secpPubkey;   // 33 bytes，即 node_id
            blsPubkeys[j] = v.blsPubkey;
            stakes[j] = v.stake;
            ipPorts[j] = v.ipPort;
            j++;
        }
    }
}
```

### 3.3 Slashing 接口(预留,M-* 后实施)

```solidity
/// 由 SlashManager.sol 调用,扣减质押
function slash(address operator, uint128 amount, string calldata reason) external onlySlashManager {
    Validator storage v = validators[operator];
    require(v.stake >= amount, "slash exceeds stake");
    v.stake -= amount;
    if (v.stake < MIN_STAKE) {
        // 跌破最低要求 → 强制退出
        v.exitsAtEpoch = uint64(currentEpoch() + 1);
    }
    // 销毁 slashed amount(转 0x0)而非给攻击者
    payable(address(0)).transfer(amount);
    emit ValidatorSlashed(operator, amount, reason);
}
```

### 3.4 创世引导 — 创始人 5 个验证者

部署合约后,**第一笔交易**注册 5 个创始 validator(以及未来 10 个种子验证者):

```solidity
// contracts/script/BootstrapValidators.s.sol
contract BootstrapValidators is Script {
    ValidatorRegistry registry = ValidatorRegistry(REGISTRY_ADDR);

    function run() external {
        // Founder validator-1 (43.103.2.62)
        vm.deal(0x2E84..., FOUNDER_STAKE);
        vm.broadcast(0x2E84...);
        registry.register{value: FOUNDER_STAKE}(
            0x026fd708...,           // secp pubkey from existing validators.toml
            0x8a8db203...,           // BLS cert pubkey
            0x0458f7db...,           // self_name_record_sig
            "43.103.2.62:8000"
        );

        // 4 more founder validators...
    }
}
```

---

## 4. Rust 集成 — `MeritiumValidatorOracle`

### 4.1 新建模块

```rust
// chain/meritium-node/src/validator_registry.rs
use alloy_primitives::{Address, B256, U256};
use monad_chain_config::ValidatorOracle;
use monad_types::{Epoch, Stake};

const REGISTRY_ADDRESS: Address = address!("...");  // ValidatorRegistry.sol 部署地址

pub struct MeritiumValidatorOracle {
    triedb: Arc<TriedbReader>,  // 复用 monad-triedb 读链上 storage
}

impl ValidatorOracle for MeritiumValidatorOracle {
    fn validator_set_at_epoch(&self, epoch: Epoch) -> Vec<(NodeId, Stake)> {
        // 直接读 contract storage(无 RPC,直接 triedb 拉)
        let raw = self.triedb.read_storage(
            REGISTRY_ADDRESS,
            keccak256("snapshot()"),
        );
        let (secp, _bls, stakes, _ip) = abi_decode_snapshot(raw);

        // 构造 Vec<(NodeId, Stake)>
        secp.iter().zip(stakes).map(|(pk, st)| {
            (NodeId::from_secp_pubkey(*pk), Stake::from(*st))
        }).collect()
    }
}
```

### 4.2 修改 `epoch_manager.rs` — fallback 而非 panic

```rust
// monad-bft/monad-validator/src/epoch_manager.rs
fn schedule_epoch_start(&mut self, block_num: SeqNum) -> Result<(), Error> {
    let next_epoch = block_num.to_epoch(self.epoch_length) + Epoch(1);

    let next_set = self.oracle.validator_set_at_epoch(next_epoch);

    // C4: fallback 而非 panic
    let resolved_set = if next_set.is_empty() {
        warn!("ValidatorRegistry empty for epoch {}, falling back", next_epoch);
        self.oracle.validator_set_at_epoch(next_epoch - Epoch(1))
            .ok_or(Error::NoValidatorsEverRegistered)?  // 真创世空才报错
    } else {
        next_set
    };

    self.insert_epoch_validators(next_epoch, resolved_set);
    Ok(())
}
```

### 4.3 修改 `monad-chain-config/src/lib.rs` — 引用 oracle

```rust
pub trait ChainConfig {
    fn get_epoch_length(&self) -> SeqNum;
    fn validator_oracle(&self) -> Box<dyn ValidatorOracle>;  // 新加,默认实现读 ValidatorRegistry
}
```

---

## 5. 迁移计划(2 周)

### Phase 1: 合约部署 + 单元测试(Day 1-3)

- [ ] 写 `contracts/src/ValidatorRegistry.sol`(基于本设计)
- [ ] 写 `contracts/test/ValidatorRegistry.t.sol`(forge,目标覆盖率 95%)
- [ ] 部署到 testnet:`forge script DeployValidatorRegistry --rpc-url 43.103.2.62:8545`
- [ ] 验证合约地址 + ABI export

### Phase 2: 创世 validator 注册(Day 3-4)

- [ ] 5 个创始人 validator 调 `register()`(用现有 validator-1 的 BLS+secp pubkey)
- [ ] 验证 `snapshot()` 返回 5 个 entries

### Phase 3: Rust oracle 实现(Day 4-8)

- [ ] 写 `chain/meritium-node/src/validator_registry.rs` MeritiumValidatorOracle
- [ ] 写 `chain/meritium-node/tests/validator_registry_test.rs` 集成测试
- [ ] 修改 `epoch_manager.rs` 加 fallback

### Phase 4: 测试网切换(Day 8-12)

- [ ] testnet 重新编译 binary(同时修 B5 留下的 libtriedb_driver.a 缺失问题)
- [ ] 把 `epoch_length` 从 `1_000_000` 改为 `50_000`(跟 Monad testnet 一致)
- [ ] 在 testnet 跑 ≥3 个 epoch boundary 验证 oracle 工作正常 + 无 panic

### Phase 5: 主网启动准备(Day 12-14)

- [ ] 把 `epoch_length` 写到 mainnet chain config
- [ ] mainnet ValidatorRegistry 部署脚本(genesis 阶段)
- [ ] 文档更新(招募信加 register() 调用步骤)

---

## 6. 测试计划

### 6.1 Solidity 单元测试(forge)

```text
contracts/test/ValidatorRegistry.t.sol:
├── test_register_increments_active_count
├── test_register_rejects_below_min_stake
├── test_register_rejects_duplicate_secp
├── test_register_rejects_above_max_validators
├── test_exit_must_wait_notice_period
├── test_claim_returns_correct_stake
├── test_snapshot_excludes_pending_exits
├── test_snapshot_includes_active_in_current_epoch
├── test_snapshot_orders_consistent
├── test_slash_reduces_stake
├── test_slash_force_exits_below_min
├── test_slash_only_callable_by_slash_manager
├── test_bootstrap_5_founders_succeeds
├── test_full_lifecycle_register_serve_exit
└── test_concurrent_register_exit_no_state_corruption
```

### 6.2 Rust 集成测试

```text
chain/meritium-node/tests/validator_registry_test.rs:
├── oracle_returns_empty_for_nonexistent_epoch
├── oracle_returns_correct_entries_after_registration
├── oracle_fallback_to_previous_when_empty
├── oracle_panic_only_on_genesis_empty
├── full_chain_advances_through_3_epoch_boundaries
└── stake_changes_reflected_in_voting_weight
```

### 6.3 Testnet 端到端

跑测试网 24h,验证:
- ≥3 个 epoch boundary 平滑过渡
- 通过 register() 加入新 validator 在下个 epoch 生效
- 通过 requestExit() + claimExit() 退出在 2 epoch 后生效
- BFT 在 validator set 变化时不 panic

---

## 7. 开放问题(待 review 决策)

### Q1: 最低质押额度

**当前提议**: 5,000 MTC = 0.0005% 的总供应

**正方**: 防 spam,但不至于把社区贡献者门槛拉太高。

**反方**: 主网启动初期(总供应小)5,000 MTC 可能门槛过高 → 阻碍生态。

**待定**: 可设为治理参数,初始 5,000,可由 DAO 投票调整(范围 1,000 - 50,000)。

---

### Q2: 退出公告期长度

**当前提议**: 2 epoch(主网 5.5h × 2 = 11h)

**正方**: 防止退出后立即 slash 不到。

**反方**: 11h 退出延迟对正常运维(节点维护)略短;下游应用要适应 11h 内 stake 锁定。

**待定**: 2 epoch 折中,可调。

---

### Q3: Slashing 触发主体

**选项**:
- **A**. 链上自动检测(双签、不响应)→ 触发 slash
- **B**. SlashManager.sol 多签人工触发
- **C**. 混合(轻微违规 A,严重 B)

**当前提议**: B(简单先做),A 留给未来.对 SlashManager 多签设 timelock(48h)防误操作。

---

### Q4: ValidatorRegistry 升级路径

**当前提议**: 不升级,合约 immutable

**反方**: 如果以后 BLS 算法换 schnorrkel,合约要重新部署 + 链需要 migration

**待定**: 不在 Q4 解决,留给主网 V2 通过新合约 + 迁移机制处理

---

### Q5: 链外 stake 与链上 stake 关系

主网 chain config 当前 hardcode `validators.toml` 里的 `stake` 字段(都是 1)。新方案后:

- chain config 是否还需要 `validators.toml`?
- 如果保留 → fallback 来源(创世前/registry empty)
- 如果删除 → 怎么 cold-boot 主网

**当前提议**: 保留 `validators.toml` 作创世引导,主网启动后由 ValidatorRegistry 接管。`validators.toml` 在 mainnet block 1 之后可视为 fallback-only。

---

## 8. 验收标准

C4 落地的衡量(必须全过):

- [ ] `contracts/src/ValidatorRegistry.sol` 通过 forge test(95% 覆盖)
- [ ] `epoch_length` 改回 `50_000`(与 Monad testnet 持平)
- [ ] testnet 跑 ≥10 个 epoch boundary 无 panic
- [ ] 通过 `register()` 加入新 validator + 在 ≤ 2 epoch 内被识别
- [ ] 通过 `requestExit() → claimExit()` 退出 + 在 2 epoch 后取回质押
- [ ] CLAUDE.md 主网清单 #4 切到 ✅
- [ ] `MAINNET_BLOCKERS.md` M-06 关闭

---

## 9. 时间预算

| 阶段 | 工时 | 风险 |
|------|------|------|
| Phase 1: 合约 + 单元测试 | 2-3 天 | 低 |
| Phase 2: 创世引导 | 0.5 天 | 低 |
| Phase 3: Rust oracle | 3-4 天 | 中(triedb storage 读取细节) |
| Phase 4: testnet 切换 + 多 epoch 验证 | 3-4 天 | 中(需修 libtriedb_driver.a 才能重 build) |
| Phase 5: 主网准备 + 文档 | 1-2 天 | 低 |
| **合计** | **9-13 天** | 中 |

---

## 10. 与其它工作的关系

| 关联项 | 关系 |
|--------|------|
| **B5 排放减半** | 共享 epoch boundary 触发点;C4 落地后 B5 binary 重新构建时 epoch_length 也跟着改 |
| **M-02 VRF schnorrkel** | C4 不依赖,但主网启动顺序:M-02 → C4 → 启动 |
| **#6 安全审计** | C4 合约必须进入审计范围 |
| **C5 招募种子验证者** | C4 落地后,招募信里的 "技术步骤" 改为 "调 register() 方法 + 等下个 epoch" |
| **M-build libtriedb_driver.a** | C4 Phase 4 需要重 build,跟修构建基础设施同步做 |

---

## 11. 后续(V2 扩展,主网启动后)

- **委托质押**: validator 接受其他人的质押增强自身权重(类似 ETH staking pool)
- **Slashing 自动检测**: 双签/不响应自动触发(替代多签触发)
- **BLS 算法升级路径**: 通过新合约 + 旧合约迁移 RPC,无需硬分叉
- **Validator 元数据**: 支持自定义 metadata(节点描述、website、社交账号)
