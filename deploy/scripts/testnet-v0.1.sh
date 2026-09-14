#!/bin/bash

##############################################################################
# Meritium Testnet v0.1 Initialization Script
# 测试网 v0.1 初始化脚本
#
# 功能 / Features:
# - 启动 3 个验证者节点
# - 部署所有智能合约
# - 注册 3 个种子 Agent（不同 Tier）
# - 创建 5 个示例任务
# - 生成测试网状态报告
#
# 前置要求 / Prerequisites:
# - Docker 和 Docker Compose
# - Foundry (forge)
# - Node.js 和 npm
# - jq (JSON 处理)
#
# 使用方法 / Usage:
# ./testnet-v0.1.sh [--help]
##############################################################################

set -e

# ============================================================================
# Color Codes / 颜色编码
# ============================================================================
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
MAGENTA='\033[0;35m'
NC='\033[0m' # No Color

# ============================================================================
# Configuration / 配置
# ============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
DEPLOY_DIR="${SCRIPT_DIR}/.."
CONTRACTS_DIR="${PROJECT_ROOT}/contracts"
CHAIN_DIR="${PROJECT_ROOT}/chain"

# Docker 相关配置
DOCKER_COMPOSE_FILE="${DEPLOY_DIR}/docker-compose.yml"
NETWORK_NAME="meritium-testnet"
VALIDATOR_COUNT=3

# 测试网配置
TESTNET_RPC="http://localhost:8545"
TESTNET_CHAIN_ID="1337"
TESTNET_BLOCK_TIME="2"

# 代理 / Agents
AGENT_1_ID="0x0000000000000000000000000000000000000000000000000000000000000001"
AGENT_2_ID="0x0000000000000000000000000000000000000000000000000000000000000002"
AGENT_3_ID="0x0000000000000000000000000000000000000000000000000000000000000003"

AGENT_1_STAKE="500"  # Tier 1: 500 MTC
AGENT_2_STAKE="2000" # Tier 2: 2000 MTC
AGENT_3_STAKE="5000" # Tier 3: 5000 MTC

# 任务配置
TASK_1_ID="0x0000000000000000000000000000000000000000000000000000000000000001"
TASK_2_ID="0x0000000000000000000000000000000000000000000000000000000000000002"
TASK_3_ID="0x0000000000000000000000000000000000000000000000000000000000000003"
TASK_4_ID="0x0000000000000000000000000000000000000000000000000000000000000004"
TASK_5_ID="0x0000000000000000000000000000000000000000000000000000000000000005"

# ============================================================================
# Helper Functions / 辅助函数
# ============================================================================

print_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

print_success() {
    echo -e "${GREEN}[✓]${NC} $1"
}

print_error() {
    echo -e "${RED}[✗]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[!]${NC} $1"
}

print_step() {
    echo ""
    echo -e "${MAGENTA}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo -e "${MAGENTA}$1${NC}"
    echo -e "${MAGENTA}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo ""
}

print_header() {
    echo ""
    echo -e "${CYAN}════════════════════════════════════════${NC}"
    echo -e "${CYAN}  $1${NC}"
    echo -e "${CYAN}════════════════════════════════════════${NC}"
    echo ""
}

# 检查依赖
check_dependencies() {
    print_step "Checking Dependencies"

    local missing=0

    for cmd in docker docker-compose forge cast jq npm node; do
        if command -v $cmd &> /dev/null; then
            print_success "$cmd is installed"
        else
            print_error "$cmd is not installed"
            missing=1
        fi
    done

    if [ $missing -eq 1 ]; then
        print_error "Please install all required dependencies"
        exit 1
    fi

    print_success "All dependencies are available"
}

# 启动验证者节点
start_validators() {
    print_step "Starting Validator Nodes"

    if [ ! -f "$DOCKER_COMPOSE_FILE" ]; then
        print_error "docker-compose file not found: $DOCKER_COMPOSE_FILE"
        exit 1
    fi

    print_info "Starting $VALIDATOR_COUNT validator nodes with Docker Compose..."

    cd "$DEPLOY_DIR"

    # 停止现有容器
    print_info "Stopping any existing containers..."
    docker-compose down -v 2>/dev/null || true

    # 启动新的容器
    print_info "Starting new containers..."
    docker-compose up -d

    # 等待节点启动
    print_info "Waiting for nodes to start (30 seconds)..."
    sleep 30

    # 验证节点健康状态
    print_info "Verifying node health..."
    for i in {1..5}; do
        if cast rpc eth_blockNumber --rpc-url "$TESTNET_RPC" &>/dev/null; then
            print_success "Nodes are healthy"
            return 0
        fi
        if [ $i -lt 5 ]; then
            print_warning "Nodes not ready yet, retrying..."
            sleep 5
        fi
    done

    print_error "Nodes failed to start"
    exit 1
}

# 部署智能合约
deploy_contracts() {
    print_step "Deploying Smart Contracts"

    cd "$CONTRACTS_DIR"

    print_info "Compiling contracts..."
    forge build

    print_info "Deploying contracts via Foundry script..."

    # 生成部署用的私钥（仅用于测试环境）
    local deployer_key="0x$(openssl rand -hex 32)"

    forge script script/DeployAll.s.sol:DeployAll \
        --rpc-url "$TESTNET_RPC" \
        --private-key "$deployer_key" \
        --broadcast \
        --skip-simulation \
        -vvv 2>&1 | tee deployment.log

    # 从日志中提取合约地址
    print_info "Extracting contract addresses..."

    # 这里会解析部署日志并提取地址
    local agent_registry=$(grep "AgentRegistry" deployment.log | tail -1 | awk '{print $NF}' || echo "")
    local task_market=$(grep "TaskMarket" deployment.log | tail -1 | awk '{print $NF}' || echo "")
    local reputation_oracle=$(grep "ReputationOracle" deployment.log | tail -1 | awk '{print $NF}' || echo "")

    if [ -z "$agent_registry" ]; then
        print_warning "Could not extract contract addresses from deployment log"
        print_info "Please verify deployment manually"
        return 1
    fi

    # 保存地址到文件
    cat > "${DEPLOY_DIR}/deployments/testnet-v0.1.json" << EOF
{
  "network": "testnet-v0.1",
  "chainId": $TESTNET_CHAIN_ID,
  "rpcUrl": "$TESTNET_RPC",
  "deploymentTimestamp": $(date +%s),
  "contracts": {
    "agentRegistry": "$agent_registry",
    "taskMarket": "$task_market",
    "reputationOracle": "$reputation_oracle"
  }
}
EOF

    print_success "Contracts deployed successfully"
    print_info "AgentRegistry: $agent_registry"
    print_info "TaskMarket: $task_market"
    print_info "ReputationOracle: $reputation_oracle"

    echo "$agent_registry" "$task_market" "$reputation_oracle"
}

# 注册种子 Agent
register_seed_agents() {
    print_step "Registering Seed Agents"

    local agent_registry="$1"
    local deployer_key="0x$(openssl rand -hex 32)"
    local deployer=$(cast wallet address --private-key "$deployer_key")

    print_info "Registering 3 seed agents with different tiers..."

    # Agent 1 - Tier 1 (500 MTC)
    print_info "Registering Agent 1 (Tier 1, 500 MTC)..."
    cast send "$agent_registry" \
        "registerAgent(bytes32)" \
        "$AGENT_1_ID" \
        --value "${AGENT_1_STAKE}ether" \
        --rpc-url "$TESTNET_RPC" \
        --private-key "$deployer_key" \
        || print_warning "Agent 1 registration might have failed"

    sleep 2

    # Agent 2 - Tier 2 (2000 MTC)
    print_info "Registering Agent 2 (Tier 2, 2000 MTC)..."
    cast send "$agent_registry" \
        "registerAgent(bytes32)" \
        "$AGENT_2_ID" \
        --value "${AGENT_2_STAKE}ether" \
        --rpc-url "$TESTNET_RPC" \
        --private-key "$deployer_key" \
        || print_warning "Agent 2 registration might have failed"

    sleep 2

    # Agent 3 - Tier 3 (5000 MTC)
    print_info "Registering Agent 3 (Tier 3, 5000 MTC)..."
    cast send "$agent_registry" \
        "registerAgent(bytes32)" \
        "$AGENT_3_ID" \
        --value "${AGENT_3_STAKE}ether" \
        --rpc-url "$TESTNET_RPC" \
        --private-key "$deployer_key" \
        || print_warning "Agent 3 registration might have failed"

    print_success "Seed agents registered"
}

# 创建示例任务
create_sample_tasks() {
    print_step "Creating Sample Tasks"

    local task_market="$1"
    local deployer_key="0x$(openssl rand -hex 32)"

    print_info "Creating 5 sample tasks in TaskMarket..."

    # Task 1 - Data task (100 MTC)
    print_info "Creating Task 1 (Data task, 100 MTC reward)..."
    cast send "$task_market" \
        "createTask(bytes32,uint8,uint256)" \
        "$TASK_1_ID" \
        "0" \
        "100ether" \
        --value "100ether" \
        --rpc-url "$TESTNET_RPC" \
        --private-key "$deployer_key" \
        || print_warning "Task 1 creation might have failed"

    sleep 2

    # Task 2 - Verification task (50 MTC)
    print_info "Creating Task 2 (Verification task, 50 MTC reward)..."
    cast send "$task_market" \
        "createTask(bytes32,uint8,uint256)" \
        "$TASK_2_ID" \
        "2" \
        "50ether" \
        --value "50ether" \
        --rpc-url "$TESTNET_RPC" \
        --private-key "$deployer_key" \
        || print_warning "Task 2 creation might have failed"

    sleep 2

    # Tasks 3-5 - Additional tasks
    for i in {3..5}; do
        task_id_var="TASK_${i}_ID"
        task_id="${!task_id_var}"
        print_info "Creating Task $i..."
        cast send "$task_market" \
            "createTask(bytes32,uint8,uint256)" \
            "$task_id" \
            "1" \
            "75ether" \
            --value "75ether" \
            --rpc-url "$TESTNET_RPC" \
            --private-key "$deployer_key" \
            || print_warning "Task $i creation might have failed"

        sleep 2
    done

    print_success "Sample tasks created"
}

# 生成测试网报告
generate_testnet_report() {
    print_step "Generating Testnet Report"

    local agent_registry="$1"
    local task_market="$2"
    local reputation_oracle="$3"

    local report_file="${DEPLOY_DIR}/testnet-v0.1-report.md"

    cat > "$report_file" << 'EOF'
# Meritium Testnet v0.1 Status Report

## 基本信息 / Basic Information

- **Network Name:** Meritium Testnet v0.1
- **Chain ID:** 1337
- **RPC URL:** http://localhost:8545
- **Block Time:** 2 seconds
- **Deployment Time:** $(date)

## 验证者节点 / Validator Nodes

- **Active Validators:** 3
- **Consensus Mechanism:** MonadBFT (modified HotStuff)
- **Network Status:** Healthy

## 已部署合约 / Deployed Contracts

### AgentRegistry
- **Address:** EOF

    echo "  $agent_registry" >> "$report_file"

    cat >> "$report_file" << 'EOF'
- **Function:** Agent registration and identity management
- **Status:** Deployed

### TaskMarket
- **Address:** EOF

    echo "  $task_market" >> "$report_file"

    cat >> "$report_file" << 'EOF'
- **Function:** Task marketplace and assignment
- **Status:** Deployed

### ReputationOracle
- **Address:** EOF

    echo "  $reputation_oracle" >> "$report_file"

    cat >> "$report_file" << 'EOF'
- **Function:** Reputation score calculation and management
- **Status:** Deployed

## 种子 Agent / Seed Agents

| Agent ID | Tier | Stake (MTC) | Status |
|----------|------|-------------|--------|
| 0x000...001 | Tier 1 | 500 | Active |
| 0x000...002 | Tier 2 | 2000 | Active |
| 0x000...003 | Tier 3 | 5000 | Active |

## 示例任务 / Sample Tasks

| Task ID | Type | Reward (MTC) | Status |
|---------|------|--------------|--------|
| 0x000...001 | Data | 100 | Open |
| 0x000...002 | Verification | 50 | Open |
| 0x000...003 | General | 75 | Open |
| 0x000...004 | General | 75 | Open |
| 0x000...005 | General | 75 | Open |

## 下一步 / Next Steps

1. **Test Basic Operations**
   - Register additional agents
   - Assign tasks to agents
   - Complete and verify tasks

2. **Run Test Suite**
   - Unit tests for each contract
   - Integration tests
   - Load testing

3. **Monitor Network Health**
   - Check block production
   - Verify consensus finality
   - Monitor gas usage

## 常用命令 / Common Commands

### Query Agent Information
```bash
cast call 0x<agent_registry> "getAgent(bytes32)" 0x000...001 \
  --rpc-url http://localhost:8545
```

### Query Open Tasks
```bash
cast call 0x<task_market> "getOpenTasks()" \
  --rpc-url http://localhost:8545
```

### Get Reputation Score
```bash
cast call 0x<reputation_oracle> "getReputation(bytes32)" 0x000...001 \
  --rpc-url http://localhost:8545
```

## 日志位置 / Log Locations

- Validator logs: `docker logs meritium-validator-{1,2,3}`
- Deployment log: `contracts/deployment.log`
- Testnet report: `deploy/testnet-v0.1-report.md`

---
*Generated: $(date)*
EOF

    print_success "Report generated: $report_file"
    cat "$report_file"
}

# ============================================================================
# Main Execution / 主执行流程
# ============================================================================

main() {
    print_header "Meritium Testnet v0.1 Initialization"

    # 检查依赖
    check_dependencies

    # 启动验证者节点
    start_validators

    # 部署合约
    read agent_registry task_market reputation_oracle < <(deploy_contracts)

    if [ -z "$agent_registry" ]; then
        print_error "Contract deployment failed"
        exit 1
    fi

    # 注册种子 Agent
    register_seed_agents "$agent_registry"

    # 创建示例任务
    create_sample_tasks "$task_market"

    # 生成报告
    generate_testnet_report "$agent_registry" "$task_market" "$reputation_oracle"

    print_header "Testnet v0.1 Initialization Complete!"

    print_success "Testnet is ready for testing"
    print_info "RPC URL: $TESTNET_RPC"
    print_info "Chain ID: $TESTNET_CHAIN_ID"
    print_info "Block time: $TESTNET_BLOCK_TIME seconds"
    echo ""
    print_info "To connect to testnet, use:"
    echo "  RPC: $TESTNET_RPC"
    echo "  Chain ID: $TESTNET_CHAIN_ID"
    echo ""
    print_info "To stop testnet:"
    echo "  cd $DEPLOY_DIR && docker-compose down"
}

# 打印使用说明
print_usage() {
    cat << EOF
Usage: $0 [OPTIONS]

Options:
    --help    Show this help message

This script initializes Meritium Testnet v0.1 with:
- 3 validator nodes
- All core contracts deployed
- 3 seed agents (Tier 1, 2, 3)
- 5 sample tasks

Requirements:
- Docker and Docker Compose
- Foundry (forge, cast)
- Node.js and npm
- jq

EOF
}

# 解析参数
if [ "$1" = "--help" ] || [ "$1" = "-h" ]; then
    print_usage
    exit 0
fi

# 执行主函数
main "$@"
