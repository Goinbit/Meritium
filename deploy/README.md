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
| `id-bls` | monad-keystore 生成 | BLS 密钥（共识签名） |
| `id-secp` | monad-keystore 生成 | secp256k1 密钥（P2P 身份） |
| `forkpoint.genesis.toml` | 上游 devnet fixtures | 创世 forkpoint（零 QC） |
| `validators.toml` | 验证者公钥列表 | BFT 验证者集合 |

上游 devnet fixtures 位于 `monad-fork/monad-bft/docker/devnet/monad/config/`。

> **不要复用仓库里的 `deploy/config/meritium/id-bls` / `id-secp`。**
> 那两个文件是已下线测试网验证者的 keystore，且用空口令加密（`--password ""`），
> 等效于明文——任何能读到这个仓库的人都能冒充该验证者。新节点必须按
> `deploy/RUNBOOK-NEW-VALIDATOR.md` 用 `monad-keystore create` 生成自己的密钥。

### 5. 启动节点

```bash
./target/release/monad-node \
    --bls_identity       /etc/meritium/id-bls \
    --secp_identity      /etc/meritium/id-secp \
    --node_config        /etc/meritium/node.toml \
    --forkpoint_config   /etc/meritium/forkpoint.genesis.toml \
    --validators_path    /etc/meritium/validators.toml \
    --wal_path           /data/meritium/wal \
    --ledger_path        /data/meritium/ledger \
    --mempool_ipc_path   /tmp/meritium-mempool.ipc \
    --triedb_path        /data/meritium/triedb/test.db \
    --control_panel_ipc_path /tmp/meritium-control.ipc \
    --statesync_ipc_path /tmp/meritium-statesync.ipc \
    --persisted_peers_path /data/meritium/peers.json
```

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
| 单节点不出块 | BFT 需 2/3 quorum | 必须启动 3 个节点 |
| forkpoint 错误 | 上次运行写了 checkpoint | 恢复 genesis 零 QC forkpoint |
| `.so not found` | 缺少运行时共享库 | `ldconfig` 或 COPY 缺失的 .so |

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

**Chain ID**: 20260401 | **版本**: v0.1.0 | **更新**: 2026-04-17
