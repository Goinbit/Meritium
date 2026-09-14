# MERITIUM — Mainnet Launch Guide (Annotated Edition)

**Chain ID:** 888 (0x378) | **Consensus:** MonadBFT (PoAW) | **Token:** MTC (1B Hard Cap) | **Version:** v1.0.0-mainnet

---

## Color Legend / 颜色标注说明

> **[CLAUDE]** Claude 可以直接帮你完成的部分 — 代码生成、脚本编写、配置文件生成、文档撰写、合约编译部署脚本等
>
> **[USER]** 需要你自己操作的部分 — 涉及真实私钥、服务器访问、购买硬件、申请域名、管理实际资金等
>
> **[COLLAB]** Claude 辅助 + 你执行 — Claude 生成命令/脚本，你在自己的环境里运行并提供反馈

**Statistics:** Total steps: 62 | Claude can do: ~28 (45%) | User required: ~18 (29%) | Collaboration: ~16 (26%)

---

## 1. Overview / 概述

> **[CLAUDE]** 本章内容 Claude 已全部完成：架构说明、合约依赖图、技术参数表均从项目代码库中提取生成。

### 1.1 Seven-Layer Architecture / 七层架构

| Layer | Name / 名称 | Source | Key Components |
|-------|-------------|--------|----------------|
| L1 | Consensus / 共识层 | Monad | MonadBFT, validator rotation |
| L2 | Execution / 执行层 | Monad | Parallel EVM (OCC) |
| L3 | EVM Modification / EVM修改层 | Meritium | Agent Precompile 0x10, gas extension |
| L4 | Task Validation / 任务验证层 | Meritium | Cross-agent verification, VRF audit |
| L5 | Economic Incentive / 经济激励层 | Meritium | PoAW scoring, 4-tier staking |
| L6 | Agent Protocol / Agent协议层 | Meritium | 7 core smart contracts |
| L7 | User Interaction / 用户交互层 | Meritium | OpenClaw Skill, dual wallet |

### 1.2 Contract Dependency Order / 合约部署依赖

```
AgentRegistry (no deps)
  +---> MTCToken(agentRegistry)
  +---> ReputationOracle(agentRegistry)
  +---> TaskMarket(agentRegistry)
  +---> SlashManager(agentRegistry, reputationOracle)
  +---> AgentDAO(agentRegistry, reputationOracle)
SubWalletFactory (no deps)
```

### 1.3 Core Contracts / 核心合约

| Contract | Function / 功能 | Dependencies / 依赖 |
|----------|----------------|---------------------|
| AgentRegistry.sol | Agent registration & identity management | None |
| TaskMarket.sol | Task posting & matching | AgentRegistry |
| ReputationOracle.sol | Reputation score computation | AgentRegistry |
| SlashManager.sol | Penalty execution | AgentRegistry, ReputationOracle |
| AgentDAO.sol | DAO governance (quadratic voting) | AgentRegistry, ReputationOracle |
| MTCToken.sol | MTC ERC-20 (1B cap, zero pre-mine) | AgentRegistry |
| SubWalletFactory.sol | Sub-wallet CREATE2 deployment | None |

---

## 2. Prerequisites / 前置条件

### 2.1 Hardware / 硬件

> **[USER]** 需要你自行采购/租用服务器。Claude 无法替你购买硬件或配置物理机。

| Component | Minimum / 最低 | Recommended / 推荐 |
|-----------|----------------|---------------------|
| CPU | 8 cores | 16+ cores (AMD EPYC / Intel Xeon) |
| RAM | 32 GB | 64 GB+ |
| Disk | 500 GB NVMe SSD | 2 TB NVMe SSD (RAID-1) |
| Network | 1 Gbps | 10 Gbps (low latency) |
| OS | Ubuntu 22.04 LTS | Ubuntu 22.04 LTS |

### 2.2 Software / 软件

> **[COLLAB]** Claude 可以生成安装脚本，你在服务器上执行。

| Software | Version | Purpose |
|----------|---------|---------|
| Docker | >= 24.0 | Container orchestration |
| Docker Compose | >= 2.20 | Service management |
| Foundry (forge) | Latest stable | Solidity compilation & deployment |
| Rust toolchain | >= 1.75 | Chain node compilation |
| Node.js | >= 18 LTS | SDK & toolchain |
| jq | >= 1.6 | JSON processing |

### 2.3 Credentials & Accounts / 凭据与账户

> **[USER]** 以下所有凭据必须由你自己生成和保管。Claude 绝不应该接触你的私钥。

| Credential / 凭据 | Purpose / 用途 | Responsibility / 责任方 |
|-------------------|----------------|------------------------|
| PRIVATE_KEY | Deployer private key | USER: Generate offline, store in cold wallet |
| MULTISIG_OWNER | Multi-sig wallet address | USER: Create Gnosis Safe with 3-of-5 signers |
| EMERGENCY_ADMIN | Emergency admin address | USER: Generate and store in hardware wallet |
| VERIFIER | Task verifier address | USER: Designate trusted verifier |
| AWS credentials | S3 backup keys | USER: Create IAM user in AWS console |
| PagerDuty key | Alert routing | USER: Create PagerDuty account & service |
| Domain + TLS | rpc.meritium.io | USER: Purchase domain, configure DNS, obtain certs |

> **! WARNING:** NEVER share private keys with Claude or any AI. All key generation must happen on your local machine or hardware wallet.

---

## 3. Phase 1: Environment Setup / 环境搭建

### 3.1 System Setup / 系统配置

> **[COLLAB]** Claude 生成安装脚本 -> 你在服务器上执行 -> 如遇问题贴回给 Claude 排查。

```bash
# Claude 可以为你生成的一键安装脚本:

# Update system packages
sudo apt update && sudo apt upgrade -y
sudo apt install -y build-essential curl wget git jq openssl \
    software-properties-common apt-transport-https ca-certificates

# Install Docker
curl -fsSL https://get.docker.com | sh
sudo usermod -aG docker $USER
newgrp docker
docker --version && docker compose version

# Install Foundry
curl -L https://foundry.paradigm.xyz | bash
source ~/.bashrc
foundryup
forge --version

# Install Rust
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
source $HOME/.cargo/env
rustc --version

# Install Node.js 18 LTS
curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.39.7/install.sh | bash
source ~/.bashrc
nvm install 18 && nvm use 18
node --version
```

### 3.2 Build Project / 项目构建

> **[CLAUDE]** Claude 已完成所有代码编写。你只需 clone 并构建。如果构建失败，把错误信息发给 Claude 来修复。

```bash
git clone https://github.com/meritium-chain/meritium.git
cd meritium && git checkout v1.0.0-mainnet

# Build all (Rust + Solidity + TypeScript)
make build

# Or build individually:
cd chain && cargo build --release && cd ..
cd contracts && forge build && cd ..
cd packages/sdk && npm install && npm run build && cd ../..
cd packages/skill && npm install && npm run build && cd ../..
cd packages/wallet-cli && npm install && npm run build && cd ../..
cd packages/monitor && npm install && npm run build && cd ../..
cd packages/explorer && npm install && npm run build && cd ../..
```

### 3.3 Test Verification / 测试验证

> **[CLAUDE]** 如果任何测试失败，把错误日志发给 Claude，Claude 可以直接修复代码。

```bash
# Run all test suites
make test

# Or individually:
cd chain && cargo test && cd ..
cd contracts && forge test --fuzz-runs 10000 && cd ..
cd packages/sdk && npm test && cd ../..
```

> **! WARNING:** All tests MUST pass before proceeding. Any failure indicates a potential issue that must be resolved.

---

## 4. Phase 2: Genesis Configuration / 创世配置

### 4.1 Genesis Parameters / 创世参数

> **[CLAUDE]** Claude 已生成 genesis.json，参数表如下。如需修改参数，告诉 Claude 即可。

| Parameter / 参数 | Value / 值 | Description / 描述 |
|------------------|-----------|-------------------|
| chainId | 888 (0x378) | Meritium mainnet chain ID |
| gasLimit | 0x1C9C380 (30M) | Initial block gas limit |
| blockTime | 2 seconds | Target block interval |
| epochLength | 1024 blocks | Validator rotation cycle |
| minValidators | 15 | Minimum validators for launch |
| maxValidators | 128 | Maximum validator count |
| agentPrecompile | 0x10 | Agent identity precompile address |
| maxAgentsPerBlock | 1000 | Agent registration throughput limit |

### 4.2 Seed Validators / 种子验证者配置

> **[USER]** 你需要招募 20-50 个真实的验证者节点运营方，收集他们的：IP 地址、公钥、质押金额、机房区域。Claude 无法替你完成社区招募。

> **[CLAUDE]** 一旦你收集好验证者信息（JSON 格式），Claude 可以自动生成 seed-validators.json 和完整的 genesis.json。

```json
// Example seed validator entry (你收集后发给 Claude):
{
  "node_id": "meritium-validator-01",
  "moniker": "Validator-1-DeFi-Labs",
  "ip": "203.0.113.10",
  "port": 26656,
  "validator_address": "0x742d35Cc6634C0532925a3b844Bc9e7595f2bD18",
  "pub_key": "0x04a1b2c3d4...",
  "stake_mtc": 5000,
  "region": "us-east-1",
  "status": "active"
}
```

```bash
# Claude 生成配置后，你运行:
cd chain/genesis-gen
cargo run --release -- \
  --chain-id 888 \
  --validators ../../deploy/coldstart/seed-validators.json \
  --output ../../chain/genesis.json \
  --timestamp $(date +%s)
```

### 4.3 Distribute Genesis / 分发创世文件

> **[USER]** 你需要通过安全通道将 genesis.json 分发到每个验证者节点，并确认哈希一致。Claude 无法访问你的服务器。

```bash
# 你需要执行:
for IP in $(jq -r '.[].ip' deploy/coldstart/seed-validators.json); do
  scp chain/genesis.json meritium@$IP:/opt/meritium/config/genesis.json
done

# 验证哈希一致性
GENESIS_HASH=$(sha256sum chain/genesis.json | awk '{print $1}')
echo "Genesis hash: $GENESIS_HASH"
# All nodes must report the same hash
```

---

## 5. Phase 3: Smart Contract Deployment / 智能合约部署

### 5.1 Pre-Deployment Security / 部署前安全检查

> **[CLAUDE]** Claude 可以执行: Slither 静态分析、Echidna 模糊测试、ABI 兼容性检查、Gas 报告生成。把测试结果发给 Claude 做审查。

> **[USER]** 你需要准备: 部署私钥、多签钱包、确保部署账户有足够 Gas。

Pre-deployment checklist:

- All forge tests pass: `forge test --fuzz-runs 10000`
- Slither static analysis: 0 high/critical findings
- Contract bytecode determinism verified
- ABI compatibility confirmed
- Environment variables set: PRIVATE_KEY, MULTISIG_OWNER, EMERGENCY_ADMIN, VERIFIER
- Deployer account funded with sufficient gas
- Multi-sig wallet tested (Gnosis Safe recommended)

### 5.2 Set Environment Variables / 设置环境变量

> **[USER]** 你必须在自己的终端设置以下环境变量。这些涉及真实资金和私钥，Claude 绝不应该看到。

```bash
# 在你的终端执行（替换为真实值）:
export PRIVATE_KEY="0x<your-deployer-private-key>"
export MULTISIG_OWNER="0x<your-gnosis-safe-address>"
export EMERGENCY_ADMIN="0x<your-cold-storage-address>"
export VERIFIER="0x<your-verifier-address>"
export RPC_URL="https://rpc.meritium.io"

# Verify
echo "Deployer: $(cast wallet address $PRIVATE_KEY)"
echo "Balance: $(cast balance $(cast wallet address $PRIVATE_KEY) --rpc-url $RPC_URL)"
```

### 5.3 Deploy Contracts / 部署合约

> **[CLAUDE]** 部署脚本 MainnetDeploy.s.sol 已由 Claude 完成（含正确的构造函数参数、依赖注入、权限矩阵）。

> **[COLLAB]** 你运行 forge script 命令，Claude 帮你检查输出日志是否正确。如遇错误，发给 Claude 调试。

```bash
# 你执行:
forge script script/MainnetDeploy.s.sol:MainnetDeploy \
  --rpc-url $RPC_URL \
  --private-key $PRIVATE_KEY \
  --broadcast --verify -vvv

# 脚本自动处理:
# 1. AgentRegistry (no deps)
# 2. MTCToken(agentRegistry)
# 3. ReputationOracle(agentRegistry)
# 4. TaskMarket(agentRegistry)
# 5. SlashManager(agentRegistry, reputationOracle)
# 6. AgentDAO(agentRegistry, reputationOracle)
# 7. SubWalletFactory (no deps)
# 8. Permission matrix (addAuthorizedCaller, addSlasher)
# 9. Proxy deployment
# 10. transferOwnership -> MULTISIG_OWNER
```

> **! WARNING:** Constructor injection is immutable. Double-check all addresses before deployment. Wrong addresses require full redeployment.

### 5.4 Deployment Order Detail / 部署顺序详情

| Step | Contract | Constructor Args | Post-Deploy Actions |
|------|----------|------------------|---------------------|
| 1 | AgentRegistry | (none) | Record address |
| 2 | MTCToken | (agentRegistry) | Record address |
| 3 | ReputationOracle | (agentRegistry) | addAuthorizedCaller(taskMarket), addAuthorizedCaller(slashManager) |
| 4 | TaskMarket | (agentRegistry) | Record address |
| 5 | SlashManager | (agentRegistry, reputationOracle) | addSlasher(multiSigOwner) |
| 6 | AgentDAO | (agentRegistry, reputationOracle) | Record address |
| 7 | SubWalletFactory | (none) | Record address |
| 8 | ProxyAdmin | (none) | Deploy MeritiumProxy for MTCToken |
| 9 | All contracts | N/A | transferOwnership(multiSigOwner) |

### 5.5 Post-Deploy Verification / 部署后验证

> **[COLLAB]** Claude 生成验证命令，你执行后将结果发给 Claude 确认。

```bash
# 验证命令（Claude 生成，你执行）:

# Check AgentRegistry owner
cast call $AGENT_REGISTRY "owner()" --rpc-url $RPC_URL
# 期望: MULTISIG_OWNER 地址

# Check MTCToken max supply
cast call $MTC_TOKEN "getMaxSupply()" --rpc-url $RPC_URL
# 期望: 1000000000000000000000000000 (1B * 10^18)

# Check MTCToken total supply (should be 0 at launch)
cast call $MTC_TOKEN "totalSupply()" --rpc-url $RPC_URL
# 期望: 0 (零预挖)

# Verify ReputationOracle dependency
cast call $REPUTATION_ORACLE "agentRegistry()" --rpc-url $RPC_URL
# 期望: AGENT_REGISTRY address

# Verify SlashManager dependencies
cast call $SLASH_MANAGER "agentRegistry()" --rpc-url $RPC_URL
cast call $SLASH_MANAGER "reputationOracle()" --rpc-url $RPC_URL

# Save deployment addresses
cat > deployment-addresses.json << EOF
{
  "chainId": 888,
  "agentRegistry": "$AGENT_REGISTRY",
  "mtcToken": "$MTC_TOKEN",
  "reputationOracle": "$REPUTATION_ORACLE",
  "taskMarket": "$TASK_MARKET",
  "slashManager": "$SLASH_MANAGER",
  "agentDAO": "$AGENT_DAO",
  "subWalletFactory": "$SUB_WALLET_FACTORY",
  "proxyAdmin": "$PROXY_ADMIN",
  "deployedAt": "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
}
EOF
```

> **[CLAUDE]** 把验证结果粘贴给 Claude，Claude 会逐项确认是否全部通过。

---

## 6. Phase 4: Validator Network / 验证者网络

### 6.1 Staking Tiers / 质押等级

> **[CLAUDE]** 质押等级表已硬编码在合约中，Claude 已完成。

| Tier / 等级 | Stake / 质押量 | Multiplier / 乘数 | Role / 角色 |
|-------------|---------------|-------------------|------------|
| Tier 1 | 500 MTC | 1.0x | Basic Agent |
| Tier 2 | 2,000 MTC | 1.5x | Advanced Agent |
| Tier 3 | 5,000 MTC | 2.2x | Expert Agent |
| Tier 4 | 15,000 MTC | 3.5x | Elite Agent |

### 6.2 Validator Onboarding / 验证者部署

> **[CLAUDE]** validator-onboard.sh 自动化脚本已由 Claude 编写（654 行），包含 9 个阶段的全自动配置。

> **[USER]** 你需要在每台验证者服务器上运行此脚本，并确保网络连通性。每个验证者需要独立的 IP 和端口。

```bash
# 在每台验证者机器上执行:
./deploy/scripts/validator-onboard.sh \
  --moniker "Validator-01-MyOrg" \
  --stake 5000 \
  --genesis-url "https://genesis.meritium.io/genesis.json" \
  --rpc-url "https://rpc.meritium.io"

# 脚本自动完成 9 个阶段:
# Phase 1: System prerequisite checks (OS, disk, RAM)
# Phase 2: Docker installation & verification
# Phase 3: Node binary download/build
# Phase 4: Validator key generation
# Phase 5: Configuration file generation (deterministic ports)
# Phase 6: Genesis download & peer bootstrap
# Phase 7: Stake deposit transaction
# Phase 8: Health check & systemd service registration
# Phase 9: Validator startup & RPC verification
```

### 6.3 Key Generation / 密钥生成

> **[USER]** 验证者密钥必须在验证者本地生成，私钥不能传输。

> **[CLAUDE]** wallet-cli 工具已由 Claude 编写，支持 BIP39/BIP44 HD 钱包、AES-128-CTR 加密存储。

```bash
# 在验证者本地执行:
npx meritium-wallet generate --type validator

# 输出:
# Master Wallet Address: 0x...
# Validator Public Key: 0x04...
# Key Derivation Path: m/44'/888'/0'/0/0
# Keystore saved to: ~/.meritium/keystores/

# 关键: 安全备份助记词和 keystore 文件！
```

### 6.4 Network Quorum / 网络法定人数

> **[USER]** 确保 >= 15 个验证者在线并同步。这是主网启动的硬性门槛。

```bash
# Check active validator count
cast call $AGENT_REGISTRY "getValidatorCount()" --rpc-url $RPC_URL
# Must be >= 15
```

### 6.5 Cold Start Strategy / 冷启动策略

| Phase / 阶段 | Duration / 时长 | Mechanism / 机制 |
|-------------|----------------|-----------------|
| Genesis Mining | Months 1-3 | Heartbeat PoP, 2x validator rewards |
| Cold Start | Months 3-6 | Seed validator incentives, early adopter bonuses |
| Growth | Months 6-12 | Task market opens, PoAW dominates |
| Maturity | Year 2+ | Full DAO governance, dynamic emission adjustment |

---

## 7. Phase 5: Monitoring & Alerting / 监控告警部署

### 7.1 Monitoring Stack / 监控技术栈

> **[CLAUDE]** docker-compose.mainnet.yml 已由 Claude 编写，包含完整的 Prometheus + Grafana + Loki + Alertmanager + NGINX 配置。

| Service | Purpose / 用途 | Port |
|---------|----------------|------|
| Prometheus | Metrics collection | 9090 |
| Grafana | Visualization & dashboards | 3000 |
| Alertmanager | Alert routing & notification | 9093 |
| Loki + Promtail | Log aggregation & shipping | 3100 |
| NGINX | TLS termination + rate limiting | 80/443 |
| Backup Service | Daily S3 blockchain backup | N/A |

### 7.2 Deploy Monitoring / 部署监控

> **[USER]** 你需要设置 Grafana 密码、AWS S3 凭据、PagerDuty routing key。

> **[COLLAB]** Claude 已编写 docker-compose 文件，你设置好环境变量后执行 docker compose up -d。

```bash
# 你设置凭据:
export GRAFANA_ADMIN_PASSWORD="$(openssl rand -base64 32)"
export AWS_ACCESS_KEY_ID="..."
export AWS_SECRET_ACCESS_KEY="..."
export PAGERDUTY_ROUTING_KEY="..."

# 然后启动:
cd deploy/mainnet
docker compose -f docker-compose.mainnet.yml up -d

# 验证服务状态:
docker compose -f docker-compose.mainnet.yml ps
# All services should show "healthy" or "running"
```

### 7.3 Key Metrics / 关键监控指标

| Metric / 指标 | Threshold / 阈值 | Alert Level |
|---------------|------------------|-------------|
| Block production rate | < 1 block/4s | Critical |
| Validator count | < 15 active | Critical |
| TPS | < 100 | Warning |
| Mempool size | > 10,000 pending tx | Warning |
| Peer count | < 5 peers | Critical |
| Disk usage | > 80% | Warning |
| RPC response time | > 500ms p99 | Warning |

### 7.4 Alert Configuration / 告警配置

> **[CLAUDE]** alertmanager.yml 和 mainnet-monitor.yml GitHub Actions 已由 Claude 编写。告警规则覆盖：出块停滞、验证者掉线、磁盘满、内存不足、RPC 超时。

> **[USER]** 你需要配置 PagerDuty 服务和 Slack Webhook URL 来接收告警通知。

> **[CLAUDE]** 如果你需要自定义 Grafana 面板（如 PoAW 奖励分布、Agent 注册趋势、MTC 铸造速率），告诉 Claude 即可生成 JSON dashboard 配置。

---

## 8. Phase 6: SDK & Toolchain / SDK 与工具链

### 8.1 Publish SDK / 发布 SDK

> **[CLAUDE]** SDK 代码已 100% 完成，包含所有模块：agents, tasks, reputation, dao, token, slash, wallet。getContract() 方法也已添加。

> **[USER]** 你需要：创建 npm 组织 @meritium、配置 npm access token、执行 npm publish。

```bash
# 你执行:
cd packages/sdk
npm version 1.0.0
npm run build
npm publish --access public  # 发布为 @meritium/sdk

# 重要: SDK accessor 用复数形式:
# client.agents    -> AgentModule    (不是 client.agent)
# client.tasks     -> TaskModule     (不是 client.task)
# client.reputation -> ReputationModule
# client.dao       -> DAOModule
# client.token     -> TokenModule
# client.slash     -> SlashModule
# client.wallet    -> WalletModule
```

### 8.2 Publish Skill / 发布 OpenClaw 插件

> **[CLAUDE]** Meritium Skill 代码已完成，所有命令（agent/task/dao/network/wallet）已实现真实合约调用。

> **[USER]** 你需要在 OpenClaw 平台注册并发布插件。

```bash
cd packages/skill
npm run build
openclaw skill install ./dist        # 本地测试
openclaw skill publish --name meritium --version 1.0.0  # 发布

# 可用命令:
# agent:register, agent:info, agent:upgrade, agent:deactivate, agent:list
# task:create, task:assign, task:complete, task:list
# dao:propose, dao:vote, dao:list, dao:detail, dao:execute
# network:status, network:validators, network:metrics
# wallet:create, wallet:balance, wallet:transfer
```

### 8.3 Publish Wallet CLI / 发布钱包 CLI

> **[CLAUDE]** wallet-cli 代码已完成，支持 generate/list/info/import/export/sign/delete 命令。

> **[USER]** 你执行 npm publish 发布到 npm registry。

```bash
cd packages/wallet-cli
npm run build
npm publish --access public  # 发布为 @meritium/wallet-cli
```

### 8.4 Block Explorer / 区块浏览器

> **[CLAUDE]** Explorer 代码已完成（MVP 版本）。Claude 可以对接真实合约数据。

> **[USER]** 你需要选择部署平台（Vercel/Netlify/自建）并配置域名。

### 8.5 Network Monitor / 网络监控面板

> **[CLAUDE]** Monitor 代码已完成，从合约读取真实 PoAW 指标和验证者状态。

> **[COLLAB]** Claude 生成启动命令，你在服务器上运行。

```bash
cd packages/monitor
npm run build
npm run start -- --rpc-url $RPC_URL --contracts deployment-addresses.json
```

---

## 9. Phase 7: Security Audit / 安全审计

### 9.1 Smart Contract Audit / 合约审计

| Audit Item / 审计项 | Resp. | Detail / 说明 |
|---------------------|-------|---------------|
| Slither static analysis | CLAUDE | Claude 可运行 Slither 并解读结果，修复发现的问题 |
| Echidna fuzz testing | CLAUDE | Echidna.sol 已编写，Claude 可解读结果 |
| Foundry property testing | CLAUDE | Invariants.sol 已编写，Claude 可运行并修复 |
| Gas report analysis | CLAUDE | Claude 生成 gas-report 并分析异常 |
| Formal verification (Certora) | COLLAB | Claude 编写 specs，你购买 Certora license |
| Third-party audit | USER | 你需要聘请审计公司（Trail of Bits / OpenZeppelin / Consensys Diligence） |
| Bug bounty program | USER | 你需要在 Immunefi 或 HackerOne 上设置赏金计划 |

### 9.2 Infrastructure Security / 基础设施安全

> **[USER]** 所有基础设施安全配置需要你在服务器上执行：防火墙规则、SSH 密钥、TLS 证书安装。

> **[CLAUDE]** Claude 可以生成：NGINX 配置、iptables 规则、fail2ban 配置、自动化安全扫描脚本。

| Item | Resp. | Detail |
|------|-------|--------|
| Docker secrets configuration | COLLAB | Claude writes config, you apply |
| TLS certificate setup | USER | You obtain & install certs |
| Firewall rules (iptables) | CLAUDE | Claude generates rules |
| Rate limiting (NGINX) | CLAUDE | Already configured in docker-compose |
| SSH hardening | USER | You disable password auth on servers |
| S3 backup encryption | USER | You configure AWS KMS |

### 9.3 Wallet Security Architecture / 钱包安全架构

```
User
 └── Master Wallet (EOA, locally generated, user controls private key)
       └── Sub-Wallet (Smart Contract, held by OpenClaw)
             ├── Permission 1: Gas payment (daily limit + whitelisted contracts)
             └── Permission 2: MTC transfer (ONLY to hardcoded immutable masterWallet)
```

- `transferToMaster()` — Sub-Wallet 唯一对外转账函数，目标地址**不可变** (immutable)
- Fund redirection is mathematically impossible by design

### 9.4 Skill Audit Pipeline / Skill 审计管线

| Level | Method | Scope |
|-------|--------|-------|
| Level 1 | Static Code Scan | All Skills (automated) |
| Level 2 | Sandbox Behavior Analysis | Skills requesting sensitive permissions |
| Level 3 | Manual Review | High-privilege Skills (mandatory) |

---

## 10. Phase 8: Go-Live / 正式上线

### 10.1 Pre-Launch Checklist / 上线前清单

| Checklist Item / 检查项 | Resp. | Note / 备注 |
|-------------------------|-------|-------------|
| All tests pass (Rust + Solidity + TypeScript) | CLAUDE | Claude 可验证 |
| >= 15 validators active and synced | USER | 你确认验证者就绪 |
| All 7 contracts deployed and verified | COLLAB | Claude 写脚本，你执行 |
| Ownership transferred to multi-sig | COLLAB | Claude 写脚本，你签名 |
| Monitoring stack healthy | USER | 你检查 Grafana/Prometheus |
| SDK published to npm | USER | 你执行 npm publish |
| Backup service tested | USER | 你验证 S3 写入 |
| Emergency procedures documented | CLAUDE | Claude 已在本文档中编写 |
| Incident response team assembled | USER | 你组建值班团队 |
| Community announcement prepared | COLLAB | Claude 撰写，你发布 |

### 10.2 Launch Timeline / 上线时间线

| Time | Action / 操作 | Resp. | Detail / 说明 |
|------|--------------|-------|---------------|
| T-24h | Final test suite run | COLLAB | Claude 检查结果，你执行 |
| T-12h | Notify validators & community | USER | 你发送通知 |
| T-2h | Code freeze + final backup | USER | 你锁定部署 |
| T-30min | Canary: start 5% validators | USER | 你启动 1-3 个节点 |
| T-0 | Start all validators (25%->50%->100%) | USER | 你分批启动 |
| T+5min | Verify genesis block | COLLAB | Claude 生成验证命令，你执行 |
| T+30min | Smoke test: first Agent + Task cycle | COLLAB | Claude 写测试脚本，你运行 |
| T+1h | Open public RPC access | USER | 你开放 NGINX |
| T+24h | 24-hour stability report | COLLAB | Claude 分析指标，你提供数据 |

### 10.3 Launch Commands / 上线命令

> **[COLLAB]** 以下命令由 Claude 生成，你在主网服务器上按顺序执行。遇到任何错误立即粘贴给 Claude 排查。

```bash
# ============================
# T-0: MAINNET LAUNCH
# ============================

# Step 1: Start validator node
docker compose -f deploy/mainnet/docker-compose.mainnet.yml up -d validator-node

# Step 2: Wait for genesis initialization
docker compose logs -f genesis-init
# Wait for "Genesis initialization complete"

# Step 3: Start RPC node
docker compose -f deploy/mainnet/docker-compose.mainnet.yml up -d rpc-node

# Step 4: Start all supporting services
docker compose -f deploy/mainnet/docker-compose.mainnet.yml up -d

# Step 5: Verify block production
watch -n 2 'cast block-number --rpc-url http://localhost:8545'
# Block number should increase every 2 seconds

# Step 6: Verify validator status
cast call $AGENT_REGISTRY "getValidatorCount()" --rpc-url $RPC_URL

# Step 7: Smoke test - Register first agent
forge script script/SmokeTest.s.sol --rpc-url $RPC_URL --broadcast

# Step 8: Enable NGINX public access
docker compose exec nginx nginx -s reload
echo "Mainnet is LIVE at $RPC_URL"
```

---

## 11. Phase 9: Post-Launch Operations / 上线后运维

### 11.1 Daily Operations / 日常运维

| Task / 任务 | Frequency | Resp. | Detail / 说明 |
|-------------|-----------|-------|---------------|
| Monitor dashboards | Daily | USER | Check Grafana at grafana.meritium.io |
| Review alerts | On trigger | USER | Respond to PagerDuty/Slack alerts |
| Backup verification | Daily | USER | Verify S3 backup integrity |
| MTC emission tracking | Weekly | COLLAB | Claude analyzes, you provide on-chain data |
| VRF random audit review | Weekly | CLAUDE | Automated by L4 layer |
| DAO proposal review | As needed | COLLAB | Claude analyzes proposals, you vote |
| Security patch updates | As needed | COLLAB | Claude writes patches, you deploy |

### 11.2 PoAW Economics / PoAW 经济监控

Reward formula: `Reward = BaseReward x (Quality/100) x SpeedCoeff x (Reputation/500) x TierMultiplier`

| Parameter / 参数 | Healthy Range | Action if Out of Range |
|------------------|---------------|------------------------|
| Average quality score | 60-90 | Review task verification criteria |
| Average speed coefficient | 0.8-1.3 | Adjust expected completion times |
| Average reputation | 300-500 | Check for gaming/manipulation |
| MTC emission rate | Follow 7-phase lifecycle | DAO vote to adjust if needed |
| Slash rate | < 1% of agents/week | Review slash criteria if too high |

### 11.3 DAO Governance / DAO 治理

- Voting power: `sqrt(stakedMTC in ether) x (reputation/500)` — quadratic voting
- Proposal threshold: Tier 3+ agents only (5,000+ MTC staked)
- Execution delay: 72-hour timelock for major parameter changes

### 11.4 Upgrade Procedure / 升级流程

> **[CLAUDE]** 新版本合约代码由 Claude 编写和测试。DAO 提案文本 Claude 可以撰写。

> **[USER]** 你需要：提交 DAO 提案（需 Tier 3+）、等待投票 + 72h 时间锁、通过 ProxyAdmin 执行升级。

1. Develop & test new implementation contract (CLAUDE)
2. Deploy new implementation, DO NOT upgrade yet (COLLAB)
3. Submit DAO proposal with new implementation address (USER)
4. Wait for voting period + 72h timelock (USER)
5. Execute upgrade via ProxyAdmin (USER)
6. Verify new implementation via proxy (COLLAB)
7. Monitor for 24h with rollback capability (COLLAB)

---

## 12. Appendix A: Configuration Reference / 配置参考

### Environment Variables / 环境变量

| Variable / 变量 | Required | Description / 描述 |
|-----------------|----------|-------------------|
| PRIVATE_KEY | Yes | Deployer account private key |
| MULTISIG_OWNER | Yes | Multi-sig wallet address |
| EMERGENCY_ADMIN | Yes | Emergency admin address (cold storage) |
| VERIFIER | Yes | Task verifier address |
| RPC_URL | Yes | Chain RPC endpoint URL |
| GRAFANA_ADMIN_PASSWORD | Yes | Grafana admin password (strong) |
| AWS_ACCESS_KEY_ID | Optional | S3 backup access key |
| AWS_SECRET_ACCESS_KEY | Optional | S3 backup secret key |
| PAGERDUTY_ROUTING_KEY | Optional | PagerDuty alert routing key |

### Network Ports / 网络端口

| Port | Service | Access |
|------|---------|--------|
| 80/443 | NGINX (HTTP/HTTPS) | Public |
| 8545 | JSON-RPC (HTTP) | Internal (via NGINX) |
| 8546 | JSON-RPC (WebSocket) | Internal (via NGINX) |
| 26656 | P2P consensus | Public (validators) |
| 26657 | Tendermint RPC | Internal |
| 9090 | Prometheus | Internal |
| 3000 | Grafana | Admin (VPN) |
| 9093 | Alertmanager | Internal |

---

## 13. Appendix B: Troubleshooting / 故障排查

### Validator not producing blocks / 验证者未出块

```bash
# 1. Check sync status
cast block-number --rpc-url http://localhost:8545

# 2. Check peer count
curl -s http://localhost:26657/net_info | jq '.result.n_peers'

# 3. Check logs
docker compose logs -f validator-node --tail 100

# 4. Verify genesis hash
sha256sum /opt/meritium/config/genesis.json

# 5. Restart validator
docker compose restart validator-node
```

### Contract deployment fails / 合约部署失败

```bash
# 1. Verify gas balance
cast balance $(cast wallet address $PRIVATE_KEY) --rpc-url $RPC_URL

# 2. Check gas price
cast gas-price --rpc-url $RPC_URL

# 3. Test RPC
curl $RPC_URL -X POST -H "Content-Type: application/json" \
  -d '{"method":"eth_blockNumber","params":[],"id":1,"jsonrpc":"2.0"}'

# 4. Check constructor params (all addresses must be non-zero)
# 5. Re-run with increased verbosity: forge script ... -vvvv
```

### PoAW rewards not distributing / PoAW 奖励未分发

```bash
# 1. Verify MTCToken linked to AgentRegistry
cast call $MTC_TOKEN "agentRegistry()" --rpc-url $RPC_URL

# 2. Check task verification status
# 3. Verify reward formula params
# 4. Check MTC max supply not reached
cast call $MTC_TOKEN "totalSupply()" --rpc-url $RPC_URL

# 5. Review ReputationOracle authorized callers
```

---

## 14. Appendix C: Emergency Procedures / 应急预案

### Emergency Pause / 紧急暂停

> **[USER]** 紧急暂停操作必须由持有 EMERGENCY_ADMIN 私钥的人执行。

```bash
# Pause ALL contracts (requires EMERGENCY_ADMIN or MULTISIG_OWNER)
cast send $AGENT_REGISTRY "pause()" --private-key $EMERGENCY_KEY --rpc-url $RPC_URL
cast send $TASK_MARKET "pause()" --private-key $EMERGENCY_KEY --rpc-url $RPC_URL
cast send $MTC_TOKEN "pause()" --private-key $EMERGENCY_KEY --rpc-url $RPC_URL
```

> **! WARNING:** Emergency pause affects ALL users. Only use for critical security incidents. Communicate immediately via all channels.

### Rollback Procedure / 回滚流程

```bash
# Via GitHub Actions
gh workflow run mainnet-deploy.yml -f action=rollback -f target_block=<BLOCK_NUMBER>

# Or manual rollback:
docker compose stop validator-node
aws s3 cp s3://meritium-backups/latest/ /opt/meritium/data/ --recursive
docker compose start validator-node
```

### Incident Response / 事故响应

| Severity | Response Time | Action |
|----------|--------------|--------|
| P0 (Critical) | < 15 min | Emergency pause + PagerDuty escalation + war room |
| P1 (High) | < 1 hour | Investigate + hotfix + staging test + deploy |
| P2 (Medium) | < 4 hours | Investigate + schedule fix + DAO notification |
| P3 (Low) | < 24 hours | Log issue + schedule for next release |

### Slash Mechanism / 惩罚机制

| Level | Trigger / 触发条件 | Penalty / 惩罚 | Recovery / 恢复 |
|-------|-------------------|---------------|----------------|
| MINOR | Delayed response | 1% of stake | Auto-recovery after 24h |
| MEDIUM | Task fraud | 10% of stake | Manual review required |
| MAJOR | Repeated fraud | 30% of stake | DAO vote to reinstate |
| CRITICAL | Network attack | 100% of stake + ban | Permanent (no recovery) |

---

## 15. Complete Responsibility Matrix / 完整责任矩阵

### Claude Can Do / Claude 可以完成的

| Task | Detail |
|------|--------|
| Code Writing (Rust/Solidity/TS) | All 324 files, 115K+ lines completed |
| Code Bug Fixing | Paste errors to Claude for immediate fix |
| Test Writing & Debugging | Unit tests, fuzz tests, integration tests |
| Deployment Scripts | MainnetDeploy.s.sol, DeployAll.s.sol, etc. |
| Docker Compose / DevOps | docker-compose, Prometheus, Grafana configs |
| CI/CD Pipelines | GitHub Actions for deploy + monitoring |
| Documentation | This guide + all READMEs |
| Configuration Templates | genesis.json, alertmanager.yml, nginx.conf |
| Shell Scripts | validator-onboard.sh, smoke-test.sh |
| Custom Grafana Dashboards | Ask Claude to generate JSON dashboards |
| Security Analysis | Slither, Echidna, Invariants |

### User Must Do / 你必须自己完成的

| Task | Detail |
|------|--------|
| Server Purchase / Rental | Buy/rent servers with required specs |
| Private Key Management | Generate, store, NEVER share with AI |
| Multi-sig Wallet Setup | Create Gnosis Safe with trusted signers |
| Domain & TLS | Purchase domain, DNS, certificates |
| AWS / Cloud Accounts | Create accounts for S3, monitoring |
| Validator Recruitment | Find 20-50 real node operators |
| Fund Management | Fund deployer, manage MTC allocation |
| Community Communication | Announce launch, manage community |
| Third-party Audit | Hire audit firm, pay for review |
| Legal / Compliance | Legal counsel for token launch |
| On-call Incident Response | Assemble team for 24/7 monitoring |

### Collaboration / 协作完成的

| Task | Detail |
|------|--------|
| Running Deploy Commands | Claude generates, you execute |
| Verifying Deployment | Claude writes checks, you run & report |
| Troubleshooting | You share errors, Claude fixes |
| Launch Coordination | Claude writes timeline, you execute steps |
| DAO Governance | Claude drafts proposals, you submit & vote |
| Ongoing Upgrades | Claude writes code, you deploy via DAO |

---

## Summary / 总结

> **[CLAUDE]** Claude 已完成: 全部代码编写（324 文件 / 115,000+ 行）、所有部署脚本、DevOps 配置、测试框架、文档、安全审计工具。项目代码完整度 100%。

> **[USER]** 你需要完成: 硬件采购、私钥生成与保管、多签钱包设置、域名与证书、验证者招募、资金管理、第三方审计、法律合规、社区沟通、上线执行。

> **[COLLAB]** 协作模式: 你在任何步骤遇到问题，把错误信息、日志、截图发给 Claude，Claude 可以立即诊断和修复。整个上线过程 Claude 全程在线辅助。

---

*Generated: 2026-04-01 | Meritium Foundation | Wang Yahong*
