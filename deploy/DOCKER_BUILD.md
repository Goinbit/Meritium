# Docker 构建指南 — Meritium Node

本文档说明如何用 `docker buildx` 跨平台构建 Meritium 节点镜像。目标平台：**Linux x86-64 (x86-64-v3 / Haswell+)**。

## 前置要求

- Docker Desktop 4.x+（含 buildx 插件）
- macOS / Linux / Windows WSL2
- 至少 16GB 可用内存（C++ 构建吃内存）
- **首次完整构建空间**：约 20GB（中间层 + 依赖缓存）

## 2026-06-13 构建机状态

- `47.239.143.161` 已到期，不再作为构建目标。
- 当前只剩一台服务器时，不要在唯一生产/运行服务器上跑完整 `runtime` 冷构建。
- 远端 native amd64 构建必须先显式设置 `TARGET_HOSTS=<new-builder-ip>` 并通过：

```bash
TARGET_HOSTS=<new-builder-ip> RUN_REMOTE_SMOKE=1 \
  ./deploy/scripts/check-amd64-builder-readiness.sh
```

## 多阶段构建结构

`deploy/Dockerfile.node` 分 4 个阶段（对应 `INTEGRATION_BLUEPRINT.md §7.2`）：

| 阶段 | 名称 | 内容 | 当前可构建？ |
|------|------|------|--------|
| 1 | `cpp-base` | Ubuntu 25.10 + Monad 的 build deps（gcc-15、boost、libtbb…） | ✅ |
| 2 | `cpp-builder` | 编译 Monad 执行层（`libmonad_execution`, binaries） | ✅ |
| 3 | `rust-builder` | 编译 `meritium-node` + `monad-bft` Rust 层 | ❌ 阻塞于 M7（`meritium-node` binary 未创建） |
| 4 | `runtime` | debian-slim + binary + shared libs | ❌ 阻塞于阶段 3 |

**当前能做的**：构建到 `cpp-builder` 验证 C++ 工具链和 Monad 源码 OK。

**完成 M7 后能做的**：端到端构建 runtime 镜像。

## 快速命令

### 帮助脚本（推荐）
```bash
# 默认：构建 runtime，tag 为 meritium-node:dev-runtime
deploy/scripts/buildx-build.sh

# 只构建到 C++ 层（sanity check，预计 2-4 小时 on Apple Silicon）
deploy/scripts/buildx-build.sh cpp

# Debug 构建类型
CMAKE_BUILD_TYPE=Debug deploy/scripts/buildx-build.sh cpp

# 打正式 tag
deploy/scripts/buildx-build.sh runtime v0.1.0

# 推送到 registry（需要先 `docker login`）
IMAGE_NAME=ghcr.io/meritium/meritium-node PUSH=1 \
  deploy/scripts/buildx-build.sh runtime v0.1.0
```

### 裸 buildx 命令
```bash
docker buildx build \
  --platform linux/amd64 \
  --file deploy/Dockerfile.node \
  --target cpp-builder \
  --tag meritium-node:cpp-sanity \
  --load \
  .
```

## macOS Apple Silicon 上的性能

通过 QEMU 模拟构建 linux/amd64：

| 阶段 | 原生 Linux x86 | macOS ARM + QEMU |
|------|---------------|------------------|
| `cpp-base` | ~5 分钟 | ~15 分钟 |
| `cpp-builder` | 30-60 分钟 | **2-4 小时** |
| `rust-builder` | 15-30 分钟 | 45-90 分钟 |
| `runtime` | <1 分钟 | <1 分钟 |
| **合计冷构建** | **~1 小时** | **~4 小时** |

**强烈建议**：
- 日常开发用 **Linux x86 云机**（Hetzner AX41-NVMe ~€50/月、AWS c7i.2xlarge、Vultr Bare Metal）
- macOS 本地只做**增量验证**（改 Dockerfile 后单阶段测试），别跑完整冷构建
- 用 BuildKit cache mount（`--mount=type=cache`）显著加速 Rust 构建

## 构建缓存最佳实践

### 本地开发：内联缓存
```bash
docker buildx build \
  --platform linux/amd64 \
  --cache-from type=local,src=/tmp/meritium-cache \
  --cache-to   type=local,dest=/tmp/meritium-cache,mode=max \
  --file deploy/Dockerfile.node \
  --target runtime \
  --tag meritium-node:dev \
  --load \
  .
```

### CI：Registry 缓存
```bash
docker buildx build \
  --platform linux/amd64 \
  --cache-from type=registry,ref=ghcr.io/meritium/cache:buildcache \
  --cache-to   type=registry,ref=ghcr.io/meritium/cache:buildcache,mode=max \
  ...
```

## `.dockerignore`

已配置：排除 `node_modules/`、`target/`、`contracts/out/`、`.git/`、`monad-fork/monad/build/` 等。完整列表见根目录 `.dockerignore`。

构建上下文大小验证：
```bash
# 应 < 500MB（不含 submodules 的 .git）
du -sh $(cd $(git rev-parse --show-toplevel) && pwd) --exclude=node_modules --exclude=target
```

## 阻塞项清单（按 INTEGRATION_BLUEPRINT 里程碑对齐）

| 阻塞 | 里程碑 | 解除后可做 |
|------|--------|-----------|
| `chain/meritium-node/` binary crate 不存在 | M7 | Stage 3 能跑通 |
| Meritium patch 尚未嵌入 monad | M3 | Stage 2 产出的 libmonad_execution 含 Agent Precompile |
| `chain/poaw-engine` 编译错误 | M0 | rust-builder 的依赖解析 |

## 故障排查

### `failed to connect to the docker API`
Docker daemon 没跑。打开 Docker Desktop（Applications → Docker）。

### `docker: unknown command: buildx`
buildx 插件没装。Docker Desktop 4.x 默认带；老版本需要：
```bash
# 手动安装 buildx 插件（一次性）
mkdir -p ~/.docker/cli-plugins
curl -sSL -o ~/.docker/cli-plugins/docker-buildx \
  https://github.com/docker/buildx/releases/latest/download/buildx-v0.26.1.darwin-arm64
chmod +x ~/.docker/cli-plugins/docker-buildx
```

### `no space left on device`
清理旧层：
```bash
docker buildx prune -f
docker system prune -af --volumes
```

### 构建某阶段 OOM
C++ 构建尤其是 link 阶段可能吃光内存。在 Docker Desktop 设置里把内存上限调到 12-16GB，或加 `-DCMAKE_BUILD_PARALLEL_LEVEL=4` 限制并发。

## 相关文件

- `deploy/Dockerfile.node` — 主 Dockerfile
- `deploy/Dockerfile.node.bak` — 旧版备份（仅 Rust，无 C++，参考用）
- `deploy/scripts/buildx-build.sh` — 构建帮助脚本
- `.dockerignore` — 上下文排除
- `monad-fork/INTEGRATION_BLUEPRINT.md §7` — 原蓝图说明
- `monad-fork/monad/docker/Dockerfile` — Monad 上游 Dockerfile（参考）

---

*最后更新：2026-04-14*
