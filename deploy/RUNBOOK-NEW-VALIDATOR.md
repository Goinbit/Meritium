# 新 Validator 注册 / 退出 完整 Runbook

**最后更新:** 2026-05-10 — 基于 V2 (47-standby) 完整 lifecycle 实测经验

**适用对象:** 申请加入 Meritium 验证者集合的种子节点运营者

**前提知识:** 基本 Linux 命令、SSH 操作、Foundry/cast 工具

---

## 第一部分:加入(Register)

### 0. 硬件 + 软件前置

| 项 | 要求 |
|----|------|
| CPU | x86-64 + AVX2(必须) |
| RAM | ≥ 16 GB |
| SSD | ≥ 100 GB(主网建议 500GB+) |
| 网络 | 公网 IP,8000/8001 (TCP+UDP) 端口可达 |
| OS | Ubuntu 22.04 + kernel 6.8 HWE |
| 编译器 | gcc-15 + g++-15(`apt install` PPA: `ubuntu-toolchain-r/test`) |
| Rust | 1.91.1+ |
| Boost | 1.83+(PPA: `mhier/libboost-latest`) |
| MTC 余额 | ≥ **15,000 MTC** + ~0.1 MTC gas(创始人 tier);或 ≥ 5,000 MTC(普通 tier) |

### 1. 装运行时依赖

```bash
# 用我们提供的一键脚本
curl -fsSL https://raw.githubusercontent.com/Goinbit/Meritium/main/deploy/install-meritium.sh | bash
```

或手动按 `deploy/install-meritium.sh` 步骤。

### 2. 编译节点 binary

```bash
git clone --recursive https://github.com/Goinbit/Meritium.git
cd Meritium
git submodule update --init --recursive
# Phase 4.6+ 起需要这些环境变量
export CC=gcc-15 CXX=g++-15
export CFLAGS=-march=haswell CXXFLAGS=-march=haswell
export TRIEDB_TARGET=triedb_driver
export CARGO_PROFILE_RELEASE_DEBUG=false
export CARGO_PROFILE_RELEASE_LTO=off

# C++ 部分
cd monad-fork/monad
mkdir -p build && cd build
cmake .. -DCMAKE_BUILD_TYPE=Release
cmake --build . --target monad monad-mpt -j 1   # ~30-60min

# Rust 部分
cd ../../monad-bft
cargo build --release -p monad-node -p monad-rpc -j 1   # ~10-15min
```

输出 binaries:
- `monad-fork/monad/build/cmd/monad`
- `monad-fork/monad/build/category/mpt/monad-mpt`
- `monad-fork/monad-bft/target/release/monad-node`
- `monad-fork/monad-bft/target/release/monad-rpc`
- `monad-fork/monad-bft/target/release/examples/sign-name-record`(用于步骤 4)
- `monad-fork/monad-bft/target/release/monad-keystore`(用于步骤 3)

### 3. 生成 validator 身份(BLS + secp 密钥)

```bash
NODE=/root/devnet/validator-N    # N 为你的节点编号
mkdir -p $NODE/config $NODE/data $NODE/triedb
umask 077                        # 新建文件默认 0600

# 1) 非空口令。只存在节点本地,不进 git、不进 shell 历史、不跟着 keystore 走。
printf '%s' "$(openssl rand -base64 32)" > $NODE/config/keystore.password
chmod 600 $NODE/config/keystore.password
PW="$(cat $NODE/config/keystore.password)"

# 2) 生成密钥
#    注意:create 会把 IKM 和私钥直接打到 stdout。别在录屏、CI、共享终端里跑,
#    或者按下面取公钥的方式重定向到 0600 临时文件后 shred。
$MONAD_BFT/target/release/monad-keystore create \
    --keystore-path $NODE/config/id-secp \
    --password "$PW" \
    --key-type secp

$MONAD_BFT/target/release/monad-keystore create \
    --keystore-path $NODE/config/id-bls \
    --password "$PW" \
    --key-type bls

# 3) 取公钥(注册到合约 / 写 validators.toml 用)
#    recover 同样会打印私钥和 IKM,所以落在 0600 文件里,只摘公钥行,然后 shred。
$MONAD_BFT/target/release/monad-keystore recover \
    --keystore-path $NODE/config/id-secp --password "$PW" --key-type secp \
    > $NODE/config/.recover.secp 2>&1
$MONAD_BFT/target/release/monad-keystore recover \
    --keystore-path $NODE/config/id-bls --password "$PW" --key-type bls \
    > $NODE/config/.recover.bls 2>&1

SECP_PUB=$(grep -oE 'Secp public key: .*' $NODE/config/.recover.secp | sed -E 's/^Secp public key: //')
BLS_PUB=$(grep -oE  'BLS public key: .*'  $NODE/config/.recover.bls  | sed -E 's/^BLS public key: //')

shred -u $NODE/config/.recover.secp $NODE/config/.recover.bls 2>/dev/null \
  || rm -f $NODE/config/.recover.secp $NODE/config/.recover.bls

echo "secp pubkey:  $SECP_PUB    # 33-byte compressed (0x02... or 0x03...)"
echo "BLS pubkey:   $BLS_PUB     # 48-byte raw"
```

**安全注意:**
- **不要用空口令。** `monad-node` 的 `--keystore-password` 缺省是空串,不传就等于
  明文 keystore——任何人拿到文件就能以该验证者身份签名。旧 runbook 写 `--password ""`
  是错的,已改。
- 启动时口令要再给一次(`--keystore-password "$PW"`)。这个参数在 `argv` 里,
  同机其他用户 `ps` 可见;所以节点必须是单租户、只有 root 能登录的机器。
  `deploy/scripts/meritium-restart.sh` 会自动读 `$NODE/config/keystore.password`
  并在存在时传这个参数(没有该文件就走空口令,兼容旧测试网节点)。
- `id-bls` + `id-secp` 是节点身份核心,**永远不能泄露或复制到第二台机器**(否则 split-brain → slash)
- 把 keystore + 口令存在硬件 vault(HSM / YubiKey / 离线 USB),只在节点上保留 read-only 副本
- `monad-keystore` 自己会打印 "This tool is currently not fit for production use."
  主网前要换成经过审计的密钥生成流程(见 `deploy/MAINNET_BLOCKERS.md` H-02 / H-08)。

### 4. 签 NameRecord

NameRecord 把 secp pubkey 绑定到具体的 IP:Port,让其他节点能找到并验证你。**必须用公网 IP**(不能 `0.0.0.0` 或 `127.0.0.1`)。

下面这条命令要读 `node.toml`,所以**先往下跳到第 5 步的 node.toml 模板,填好最小版本再回来签**。

```bash
PUBLIC_IP=YOUR_PUBLIC_IP    # 例如 47.82.156.191
BFT_PORT=8000
AUTH_PORT=8001
SEQ=0                       # 首次部署用 0;后续 IP 变更或 key roll 时 +1

$MONAD_BFT/target/release/examples/sign-name-record \
    --address ${PUBLIC_IP}:${BFT_PORT} \
    --authenticated-udp-port ${AUTH_PORT} \
    --self-record-seq-num ${SEQ} \
    --node-config $NODE/config/node.toml \
    --keystore-path $NODE/config/id-secp \
    --password "$PW"

# 输出
# self_address = "47.82.156.191:8000"
# self_record_seq_num = 0
# self_auth_port = 8001
# self_name_record_sig = "...64-byte hex...00"     # 65 字节,最后 00 是 recovery byte
```

**注意:** sign-name-record 工具读 node.toml 是为了确认 chain_id / 网络参数。如果遇到 `unknown field meritium.agent_registry_address` 错误,临时复制 `node.toml` 删除 [meritium] 段下的 `agent_registry_address` / `validator_registry_address` 字段再签名。

### 5. 写最小 node.toml + validators.toml

`$NODE/config/node.toml`:

```toml
beneficiary = "0xYourFounderWalletAddress"
node_name = "meritium-validator-N"
network_name = "meritium-mainnet"      # 或 meritium-devnet
chain_id = 888                          # 主网 = 888,devnet = 20260401
ipc_tx_batch_size = 500
ipc_max_queued_batches = 6
ipc_queued_batches_watermark = 3
statesync_threshold = 600
statesync_max_concurrent_requests = 5

[meritium]
rewards_enabled = true
audits_enabled = false
verifications_enabled = false
threshold_m = 1
threshold_n = 1
registrations_enabled = true
agent_registry_address = "0x230183CefA558f41d463aD04a3BeB4315E6A7737"  # mainnet TBD
# C4 option B: 启用链上 ValidatorRegistry oracle
validator_registry_address = "0xf99b129B2732753fD158eE60Ca622448d46Bd10b"  # mainnet TBD

[bootstrap]
[[bootstrap.peers]]
address = "43.103.2.62:8000"           # V1 (founder node)
record_seq_num = 1
secp256k1_pubkey = "0x026fd7084518248779cea9c70c42da20d9f416c1918a519ac37fadb9eadf0175cd"
name_record_sig = "42e8f271bbbd0e8150344d8d53d45131635569630f8a916c419ef099670bab27091a48872f37469a29e74a08f5fea8447dc4e6d951843d5a0505016002bc38b400"
auth_port = 8001
# 后续可以加更多 bootstrap peer(其他已 active 的 validator)

[peer_discovery]
self_address = "47.82.156.191:8000"   # 改成你的 public IP
self_auth_port = 8001
self_record_seq_num = 0
self_name_record_sig = "你在第 4 步生成的 sig (65 字节 hex,带 00 结尾)"
refresh_period = 120
request_timeout = 5
unresponsive_prune_threshold = 5
last_participation_prune_threshold = 5000
min_num_peers = 0
max_num_peers = 200
ping_rate_limit_per_second = 100

[txpool_peer_score]
promotion_threshold = 20000.0

[fullnode_dedicated]
identities = []

[blocksync_override]
peers = []

[statesync]
expand_to_group = true
init_peers = []

[fullnode_raptorcast]
enable_publisher = false
enable_client = false
raptor10_fullnode_redundancy_factor = 3.0
max_group_size = 10
round_span = 240
invite_lookahead = 120
max_invite_wait = 10
deadline_round_dist = 10
init_empty_round_span = 23
max_num_group = 3
invite_future_dist_min = 1
invite_future_dist_max = 600
invite_accept_heartbeat_ms = 10000

[fullnode_raptorcast.full_nodes_prioritized]
identities = []

[network]
bind_address_host = "0.0.0.0"
bind_address_port = 8000
authenticated_bind_address_port = 8001
max_rtt_ms = 300
max_mbps = 1000
```

`$NODE/config/validators.toml`(boot fallback,链上 oracle 是主路径):

```toml
[[validator_sets]]
epoch = 1     # 引导用,实际 oracle 会按 currentEpoch 返回正确 set

[[validator_sets.validators]]
node_id = "0x026fd7084518248779cea9c70c42da20d9f416c1918a519ac37fadb9eadf0175cd"
stake = "0x1"
cert_pubkey = "0x8a8db203d0433654f37aaa845b043e478b249cb7599149648fc9976c0073db2622d407af0d6f351519f024e07c61516c"
# 主网启动后这里只列 founders;新加入的 validator 不需要进 validators.toml,
# Option B oracle 在 epoch 边界自动从 ValidatorRegistry 拉取
```

`$NODE/config/forkpoint.genesis.toml` —— 直接复制现有创始 validator 的 pristine 版本,不要改:

```bash
scp founder-node:/root/genesis-forkpoint-pristine.toml $NODE/config/forkpoint.genesis.toml
```

### 6. 同步链 state 到本机

新 validator 启动前需要 triedb + ledger 数据。**两种路径:**

**路径 A — 用最近 snapshot(推荐,~10min):**

```bash
# 从已有种子 validator 节点拿 snapshot(他们会发布)
scp founder-node:/root/snapshots/meritium-blkXXX-YYYYMMDD-HHMM.tar.zst /tmp/

# 准备 triedb 文件
truncate -s 600G $NODE/triedb/test.db
$MONAD/build/category/mpt/monad-mpt \
    --storage $NODE/triedb/test.db \
    --restore /tmp/meritium-blkXXX-YYYYMMDD-HHMM.tar.zst \
    --root-offsets-chunk-count=2 \
    --yes

# 同步 ledger(协调 cron 04:05 UTC graceful stop window — 见 deploy/B1-ledger-sync.sh)
bash deploy/B1-ledger-sync.sh

# 注意:不要直接 raw rsync 整个 triedb file —— chunk 配置不兼容会报
# "Storage pool source initialised with a configuration different to this storage pool"
# 必须用 monad-mpt --restore portable snapshot 路径
```

**路径 B — 从 genesis 全量重放(不推荐,慢):**

仅当没有 snapshot 时使用。chain blocksync 需要 hours-to-days,且 statesync 有 cache window 限制(见 `CLAUDE.md` 47 co-validator 失败教训)。

### 7. 注册到 ValidatorRegistry

```bash
# 准备
export FOUNDRY_PRIVATE_KEY=0x...你的私钥...    # 余额必须 ≥ 15K MTC + gas
export REGISTRY_ADDRESS=0xf99b129B2732753fD158eE60Ca622448d46Bd10b
export RPC_URL=http://43.103.2.62:8545         # 或主网 RPC

# secp pubkey —— 直接用完整 33 字节(0x02/0x03 ‖ x),不要去掉 prefix。
# 合约要求 33 字节且首字节必须是 0x02/0x03;去掉 prefix 会被拒
# (`VR: secp pubkey must be 33 bytes`)。完整形式就是 BFT 的 node_id。
SECP_PUB_FULL="0x026fd...75cd"      # 你第 3 步的 secp pubkey

# NameRecord sig 去 recovery byte(65-byte → 64-byte)
SIG_65BYTE="6b6ae144...0900"
SIG_64BYTE="${SIG_65BYTE:0:128}"    # 去掉最后 2 字符 (recovery byte)

# 调用合约 register
cast send --rpc-url $RPC_URL --legacy --private-key $FOUNDRY_PRIVATE_KEY \
    --value 15000ether \
    $REGISTRY_ADDRESS \
    "register(bytes,bytes,bytes,string)" \
    $SECP_PUB_FULL \
    0x${BLS_PUB} \
    0x${SIG_64BYTE} \
    "47.82.156.191:8000"     # 你的 public ip:port

# 验证（注意 secpPubkey 是 bytes，不是 bytes32）
cast call $REGISTRY_ADDRESS "validators(address)((bytes,bytes,bytes,uint128,uint64,uint64,address,string))" \
    $YOUR_OPERATOR_ADDR --rpc-url $RPC_URL
# 应该看到 registeredAtEpoch = currentEpoch() + 1
```

或用 forge script(参考 `contracts/script/RegisterValidator47.s.sol` 模板)。

> **不要设置 `MERITIUM_SYSTEM_SENDER_ADDRESS`。** 这个变量只给 devnet 用
> （`deploy/scripts/devnet.sh` 用它把系统发送者指到仓库里那把公开测试密钥）。
> 真实节点必须用编译进二进制的网络地址；主网（chain id 888）上设置了它会让节点
> **拒绝启动**，测试网/预发上设置了会让你的节点拒收其他节点产出的区块。

### 8. 协调 cutover

**重要:** 在你的 validator 真正可用前,先告诉 founder node 把你加入 fullnode peers,这样它会广播 blocks 给你。

```bash
# 在 founder 节点上(43)管理员操作:
# 编辑 /root/devnet/validator-1/config/node.toml,加 47 到 fullnode_dedicated:
#
# [fullnode_dedicated]
# [[fullnode_dedicated.identities]]
# secp256k1_pubkey = "0x023994a4b7c22fb7761564634d3a5dbcf211119e0da2fd71d11db8fae0743b6c91"
#
# 同时启用 fullnode_raptorcast publisher:
# enable_publisher = true
# enable_client = true
#
# 然后 PRESERVE_FORKPOINT=1 systemctl restart meritium.service
```

你这边的 validator-N node.toml 也要相应配置 `blocksync_override.peers` + `statesync.init_peers` + `fullnode_raptorcast.enable_client = true`,否则收不到 block。

### 9. 启动节点 + 等 active set 加入

```bash
# 用 systemd 启动你的 validator
systemctl start meritium-validator.service   # 配置见 47 案例
journalctl -u meritium-validator.service -f

# 关键日志:
# - "C4 option B oracle wired: validator set will be sourced from on-chain ValidatorRegistry"  ← 启动确认
# - "Starting peer discovery as FullNodeClient"  ← 当前是 fullnode 等待 active 加入
# - "received validator set data ... epoch: N+1, validators: [..., your_node_id, ...]"  ← 在下个 epoch boundary 你被加入了
# - "Starting peer discovery as ValidatorPublisher"  ← 你成为 active validator 了!

# 验证已加入:
cast call $REGISTRY_ADDRESS "activeValidatorCount()(uint256)" --rpc-url $RPC_URL
# 应该 +1

# 验证签名:
# 等下个 epoch 边界(block_num % 50000 == 49999)→ +1 round 后,你应该开始
# 出现在 QC signers 中。从 founder node logs 看:
ssh founder-node 'grep "signers:" /root/devnet/validator-1/node.log | tail -3'
# signers 数应该从 [1] 变成 [1, 1] 等
```

### 10. (Mainnet 专属)创世挖矿期 2× 加成

主网 Month 1-12 你享受 2× block reward。这通过 `EmissionSchedule.creator_multiplier` 自动应用,你不用做额外操作。

---

## 第二部分:退出(Exit / Slash)

### 优雅退出 (requestExit + claimExit)

如果你想退役(转让运营、技术升级、退休等),**必须走两步**:

```bash
# 步骤 1: 通知退出
cast send --rpc-url $RPC_URL --legacy --private-key $FOUNDRY_PRIVATE_KEY \
    $REGISTRY_ADDRESS "requestExit()"

# 此时合约设 exitsAtEpoch = currentEpoch + EXIT_NOTICE_EPOCHS (= 2)
# 你在 EXIT_NOTICE_EPOCHS 内仍是 active validator(必须继续签名,否则会被 slash)
# 但 oracle 会在下个 epoch boundary 把你从 active set 排除

# 步骤 2: 等到 currentEpoch >= exitsAtEpoch (= 2 个 epoch ≈ 13 小时 mainnet)
# 验证可以 claim 了:
cast call $REGISTRY_ADDRESS "currentEpoch()(uint256)" --rpc-url $RPC_URL
cast call $REGISTRY_ADDRESS "validators(address)((bytes32,bytes,bytes,uint128,uint64,uint64,address,string))" \
    $YOUR_OPERATOR --rpc-url $RPC_URL
# 找 exitsAtEpoch 字段,确认 currentEpoch >= 那个值

# 步骤 3: 取回 stake
cast send --rpc-url $RPC_URL --legacy --private-key $FOUNDRY_PRIVATE_KEY \
    $REGISTRY_ADDRESS "claimExit()"

# 验证:
cast balance $YOUR_OPERATOR --rpc-url $RPC_URL
# 应该 +15K MTC(创始人)或 +你 register 时存的金额
```

**实测案例(2026-05-10 V2)**:
- register at block 266,394 (epoch 5),stake 15K MTC
- requestExit at block 266,609 → exitsAtEpoch = 7
- claimExit at block 357,520 (epoch 7),回收 15K MTC
- 总耗时 ~12h

### 强制退出(Slash)

如果你违反协议(双签、长期不响应等),`SlashManager` 合约会调 `slash(operator, amount)`:
- 扣减 stake
- 跌破 MIN_STAKE (5K MTC) → 强制 unregister
- 没有 EXIT_NOTICE_EPOCHS 缓冲

**这是 testnet & mainnet 的硬规则,无法绕过。**

---

## 第三部分:常见错误 + 教训

### 错误 1: `Storage pool source initialised with a configuration different to this storage pool`

**原因:** 你试图直接 `rsync` 别人的 `triedb/test.db` 文件。triedb 内部 metadata 跟 chunk 配置绑定,跨节点 raw 拷贝不兼容。

**解决:** 用 `monad-mpt --archive` 在 source 创建 portable snapshot,然后在 dest `monad-mpt --restore`。NEVER raw rsync triedb。

### 错误 2: `received SyncDone with failure` (statesync)

**原因:** Source validator 的 in-memory deletion cache 不覆盖你需要的历史块范围(详见 `CLAUDE.md` 47 co-validator 案例)。

**解决:** 用比 cache window 更新的 snapshot(weekly cron 跑的最新一份),不要从老 snapshot 起步。

### 错误 3: `assertion left == right failed: left: N, right: M` (config_file.rs)

**原因:** 你的链跟测试网 Phase 4.4 一样有 mid-flight epoch_length 变化。BFT 期望 epoch 连续 +1。

**解决:** 主网从 block 0 起 epoch_length 不变,这个 path 不会触发。如果触发了,见 testnet patches `config_file.rs:188` 改 warn-not-panic(committed 2026-05-09)。

### 错误 4: `raptorcast: unknown address for node ...` + `blocksync: header request timed out, but no peers`

**原因:** Founder node 没有把你加入 `[fullnode_dedicated]` + `enable_publisher = false`,所以不会广播 blocks 给你。

**解决:** 见步骤 8 — founder node 要做的配置。

### 错误 5: Validator boot 后 `Starting peer discovery as FullNodeNone` 而不是 `FullNodeClient`

**原因:** 你的 node.toml `[fullnode_raptorcast]` 没设 `enable_client = true`。

**解决:** 改 `enable_client = true` 重启。

### 错误 6: `monad-rpc` 报 `unknown field validator_registry_address`

**原因:** 你的 monad-rpc binary 是老版本(< 2026-05-09),不认识 Phase 4.6 的新字段。

**解决:** 重 build monad-rpc,确保跟 monad-node 同 commit。

### 错误 7: 签 NameRecord 时 `unknown field meritium.agent_registry_address`

**原因:** sign-name-record 例程也是老版本(可能是早期 build)。

**解决:** 临时复制 node.toml,删 [meritium] 下的 agent_registry_address / validator_registry_address 字段,签完 NameRecord 后用原 node.toml。

---

## 第四部分:运维 checklist

### 日常 (每天)

- [ ] 节点 alive 检查: `pgrep -c -f "monad-node|/build/cmd/monad |monad-rpc"` 应该 = 3
- [ ] 出块速率: `curl ... eth_blockNumber` 比上次记录值大,差值符合预期 (~2 b/s)
- [ ] 磁盘空间 < 80%(triedb + ledger 持续增长)
- [ ] Grafana dashboard 上你的 validator metrics 显示正常签名

### 周度

- [ ] 跑一次 weekly snapshot(给后来的 validator 用)
- [ ] 清理 forkpoint history backups: `find $NODE/config -name "forkpoint.genesis.*.*" -delete`
- [ ] 检查 systemd journal 有无 panic / abort

### Epoch boundary 前后(每 ~6.5 小时)

- [ ] 验证 oracle 在 boundary 处 fire 了正确的 valset(包含你)
- [ ] 验证 BFT QC signers 数量符合预期(N validators 应该有 N 签名)

---

## 第五部分:相关文件 / 文档

- `contracts/src/ValidatorRegistry.sol` — 合约源码
- `contracts/script/BootstrapValidators.s.sol` — V1 注册脚本(参考)
- `contracts/script/RegisterValidator47.s.sol` — V2 注册脚本(模板,2026-05-10 实测过 + reverted)
- `deploy/install-meritium.sh` — 一键依赖安装
- `deploy/B1-ledger-sync.sh` — 协调 cron-based ledger 同步
- `deploy/M5-READ-PATH-RFC.md` — 0x0101 precompile read path 限制(audit-period work)
- `deploy/MAINNET_BLOCKERS.md` — 主网上线阻塞项清单
- `CLAUDE.md` 47 co-validator 案例 — 实测经验 + 教训汇总
- `CLAUDE.md` "47 Co-Validator 迁移尝试" 部分 — 完整失败 → 回退 lifecycle
