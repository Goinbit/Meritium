# Meritium Devnet — 快速启动指南

> 3 节点 BFT 共识 devnet，基于 Monad fork。

## 硬件要求

| 资源 | 最低 | 推荐 |
|------|------|------|
| CPU | x86-64 + **AVX2** | 8 核+ |
| RAM | 8 GB | 16 GB |
| SSD | 100 GB | 500 GB NVMe |
| OS | Ubuntu 22.04+ | Ubuntu 24.04 |

> Apple Silicon (M1/M2/M3) **无法运行**节点（keccak_impl.S 硬要求 AVX2）。
> 可用 `docker buildx` 构建镜像，但需在 x86-64 Linux 上运行。

## 一键起链（推荐先试这个）

本文件下面写的是手动版：逐条装依赖、编译、初始化 triedb、按顺序起三个进程。这些
步骤容易漏（顺序错了 socket 就连不上，forkpoint 脏了 BFT 就 panic）。把它们做成一条
命令的是 [`scripts/devnet.sh`](scripts/devnet.sh)：

```bash
./deploy/scripts/devnet.sh up       # 起链（首次建 512GiB 稀疏 triedb + 写 genesis）
./deploy/scripts/devnet.sh verify   # 对账：每块 3 MTC 的 6 笔分账逐笔核对
./deploy/scripts/devnet.sh verify-epoch
                                    # 等 3 个 epoch 边界，验证跨边界后仍出块、仍守恒
./deploy/scripts/devnet.sh status   # 块高 + 7 个钱包余额
./deploy/scripts/devnet.sh logs     # 三个进程的日志
./deploy/scripts/devnet.sh down     # 停止
./deploy/scripts/devnet.sh reset    # 清链数据重来
```

devnet 有自己的 chain id（`20260402`）和一份会把 epoch 缩到 64 块的
[`config/devnet/chain-config.override.toml`](config/devnet/chain-config.override.toml)。
原因不是洁癖：主网/测试网的 epoch 是 50,000 块（约 6.5 小时），
epoch 边界那条路径（读下一 epoch 验证者集、安装、继续出块）因此在真链上从未跑过
（M-06）。`verify-epoch` 就是让它跑三次并断言跨过去。devnet 上没有部署
`ValidatorRegistry`，所以边界读到的验证者集来自 `validators.toml` 兜底——脚本的
输出里会明写这一点，不会把它当成链上注册表的证据。

它要做的事就是下面 1–6 节，只是顺序、等待 socket、pristine forkpoint 恢复这些坑
已经处理好了。数据落在 `~/.meritium/devnet`（仓库之外）。读下面的手动版有助于理解
每一步为什么必须按这个顺序，但日常用脚本。

脚本还会把系统发送者（签每块 6 笔奖励交易的那个地址）指到
`config/devnet/system-sender.key` 里的公开测试密钥，见
[`config/devnet/README.md`](config/devnet/README.md)。真实网络用的是操作者自己保管的
密钥，仓库里没有；`MERITIUM_SYSTEM_SENDER_ADDRESS` 在 chain id 888 上会被拒绝启动。

## 快速启动（远端 x86-64 服务器）

### 1. 安装依赖

```bash
# Rust
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --default-toolchain 1.91.1
source ~/.cargo/env

# C++ 工具链
sudo apt-get update && sudo apt-get install -y \
    gcc-15 g++-15 cmake ninja-build pkg-config \
    libboost1.83-all-dev libarchive-dev libgmp-dev \
    libcrypto++-dev libtbb-dev libhugetlbfs-dev \
    liburing-dev libzstd-dev libbrotli-dev libcap-dev \
    libssl-dev clang-19 llvm-19-dev

# 内核参数
sudo sysctl -w net.core.rmem_max=62500000
sudo sysctl -w vm.nr_hugepages=512
```

### 2. 编译 monad-node

```bash
cd /path/to/Meritium

# C++ 执行层
cd monad-fork/monad
CC=gcc-15 CXX=g++-15 cmake -G Ninja -B build \
    -DCMAKE_TOOLCHAIN_FILE=category/core/toolchains/gcc-avx2.cmake \
    -DCMAKE_BUILD_TYPE=Release
cmake --build build --target monad_execution --parallel $(nproc)

# Rust 共识层 + Meritium oracle 集成
cd ../monad-bft
TRIEDB_TARGET=triedb_driver CC=gcc-15 CXX=g++-15 \
    cargo build --release -p monad-node
```

### 3. 初始化 TrieDB + 创世块

```bash
# 创建 TrieDB 数据文件
truncate -s 512G /data/meritium/triedb/test.db
./target/release/monad-mpt --create \
    --root-offsets-chunk-count=2 \
    --triedb-path /data/meritium/triedb/test.db

# 初始化创世状态
./monad-fork/monad/build/monad \
    --chain monad_devnet \
    --nblocks 0 \
    --triedb-path /data/meritium/triedb/test.db
```

### 4. 配置文件

节点需要 5 个配置文件（放在 `/etc/meritium/` 下）：

| 文件 | 来源 | 说明 |
|------|------|------|
| `node.toml` | `deploy/config/meritium/node.toml` | 节点配置（chain_id、peers） |
| `id-bls` | **本机生成**（`monad-keystore create`） | BLS 密钥（共识签名），不随仓库分发 |
| `id-secp` | **本机生成**（`monad-keystore create`） | secp256k1 密钥（P2P 身份），不随仓库分发 |
| `forkpoint.genesis.toml` | 上游 devnet fixtures | 创世 forkpoint（零 QC） |
| `validators.toml` | 验证者公钥列表 | BFT 验证者集合 |

上游 devnet fixtures 位于 `monad-fork/monad-bft/docker/devnet/monad/config/`。

> **仓库里没有、也不应该有 keystore。**
> `deploy/config/meritium/` 只放三份配置（`node.toml`、`forkpoint.genesis.toml`、
> `validators.toml`）。`id-bls` / `id-secp` / `deploy/keys/` 全部在 `.gitignore`
> 里，`deploy/scripts/check-no-keystores.sh` 会在 CI 里检查"已跟踪文件里没有
> keystore"（路径 + JSON 结构双重扫描，`git add -f` 也拦得住）。
>
> 也就是说：**新克隆的仓库没有密钥，这是正常的**，`docker compose up` 之前必须
> 先生成（`deploy/RUNBOOK-NEW-VALIDATOR.md` 步骤 3），生成物落在 `deploy/keys/`。
> 曾经的测试网 keystore 用的是空口令，等效明文——不要从任何旧副本里找回它们。

### 5. 启动节点

`monad-node` 的 flag 是 kebab-case(`--bls-identity`,不是 `--bls_identity`;与
`deploy/scripts/meritium-restart.sh` 保持一致)。keystore 有非空口令时必须传
`--keystore-password`。

```bash
./target/release/monad-node \
    --bls-identity       /etc/meritium/id-bls \
    --secp-identity      /etc/meritium/id-secp \
    --keystore-password  "$(cat /etc/meritium/keystore.password)" \
    --node-config        /etc/meritium/node.toml \
    --forkpoint-config   /etc/meritium/forkpoint.genesis.toml \
    --validators-path    /etc/meritium/validators.toml \
    --wal-path           /data/meritium/wal \
    --ledger-path        /data/meritium/ledger \
    --mempool-ipc-path   /tmp/meritium-mempool.ipc \
    --triedb-path        /data/meritium/triedb/test.db \
    --control-panel-ipc-path /tmp/meritium-control.ipc \
    --statesync-ipc-path /tmp/meritium-statesync.ipc \
    --persisted-peers-path /data/meritium/peers.json
```

`--keystore-password` 出现在 `argv` 里,同机其他用户 `ps` 可见——节点必须是
单租户、只有 root 能登录的机器。

### 6. 验证

```bash
# 检查节点进程
ps aux | grep monad-node

# 检查 WAL 增长（共识循环在运行）
ls -la /data/meritium/wal/

# 检查 P2P 监听
ss -tlnp | grep 8000

# JSON-RPC（需 3 节点 quorum 才出块）
curl -s -X POST http://localhost:8545 \
    -H 'Content-Type: application/json' \
    -d '{"jsonrpc":"2.0","method":"eth_chainId","params":[],"id":1}'
# 预期返回: {"result":"0x1353e91"} (20260401 hex)
```

## Docker 方式（推荐生产环境）

### 构建镜像

```bash
cd /path/to/Meritium
deploy/scripts/buildx-build.sh runtime v0.1.0

# 验证
docker images | grep meritium-node
```

### docker-compose 启动

```bash
cd deploy
docker-compose up -d

# 查看状态
docker-compose ps
docker-compose logs -f meritium-node-1
```

## 关键参数

| 参数 | 值 |
|------|-----|
| Chain ID | **20260401** (`0x1353e91`) |
| 出块时间 | 1 秒 |
| 共识 | MonadBFT（2/3 quorum） |
| P2P 端口 | 8000 (TCP+UDP) |
| Auth 端口 | 8001 |
| JSON-RPC | 8545 |
| Meritium 系统合约 | 0x1001 (Reward), 0x1002 (Audit), 0x1003 (Verification) |
| 创始人主钱包 | `0x2E84Cfb5d55F4C5d223ffD6f40137F6eC82102FA` |
| 协议基金 | `0x3Ca55197a258FBC3ABFDB3F3d870D7Cca8b52DEC` |

## 观测性

| 服务 | URL | 说明 |
|------|-----|------|
| Prometheus | http://localhost:9090 | 指标采集 |
| Grafana | http://localhost:3000 | 仪表盘（admin/admin） |
| cAdvisor | http://localhost:8080 | 容器资源监控 |

Grafana 仪表盘：
- `meritium-m7.json` — Block Height / System-Tx Rate / Stall Gauge / Oracle Mode
- `meritium.json` — 通用链指标

告警规则：`BlockProductionStalled` — 30 秒无新块触发 critical 告警。

## 故障排除

| 症状 | 原因 | 解决 |
|------|------|------|
| exit 132 (SIGILL) | CPU 不支持 AVX2 | 必须用原生 x86-64 + AVX2 机器 |
| `UnsupportedChainId` | chain_id 不在白名单 | 用 20260401 (devnet) |
| 不出块 / `no eth_header found, can't propose` | 首个 proposal 被 C++ 拒收，或 forkpoint 脏 | `devnet.sh reset` 后重来；对照 `logs/monad-exec.log` 里的拒收原因 |
| forkpoint 错误 | 上次运行写了 checkpoint | `devnet.sh up` 每次自动恢复 pristine forkpoint,手动版见下方「冷启动重置」 |
| `.so not found` | 缺少运行时共享库 | `ldconfig` 或 COPY 缺失的 .so；用 `scripts/devnet.sh` 时它会自己找到 `target/` 下的库并设 `LD_LIBRARY_PATH` |
| `MERITIUM_SYSTEM_SENDER_PRIV_KEY is required in non-test builds` | 没给链一个能签系统交易的账户 | 不设任何变量 → `devnet.sh` 用仓库里的公开 devnet 密钥；自建链见 [`config/devnet/README.md`](config/devnet/README.md) |
| `validation failed: bad sender` | `MERITIUM_SYSTEM_SENDER_ADDRESS` 与签名密钥不匹配 | 两个变量必须成对：地址必须是该密钥派生出的地址 |
| 自己绑定了 `MERITIUM_SYSTEM_SENDER_ADDRESS` 却收不到别人的区块 | 该变量改了「谁是系统发送者」 | 真实节点不要设这个变量；主网(chain id 888)设了会直接拒绝启动 |

## 冷启动重置

```bash
# 停止所有节点
docker-compose down -v

# 清除数据（保留配置）
rm -rf /data/meritium/wal /data/meritium/ledger /data/meritium/peers.json

# 恢复 genesis forkpoint（重要！）
cp deploy/config/meritium/forkpoint.genesis.toml /etc/meritium/forkpoint.genesis.toml

# 重新初始化 TrieDB
truncate -s 512G /data/meritium/triedb/test.db
monad-mpt --create --root-offsets-chunk-count=2 --triedb-path /data/meritium/triedb/test.db
monad --chain monad_devnet --nblocks 0 --triedb-path /data/meritium/triedb/test.db

# 重新启动
docker-compose up -d
```

---

**Chain ID**: 20260401 | **版本**: v0.1.0 | **更新**: 2026-12-06
