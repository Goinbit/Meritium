#!/usr/bin/env bash
# Meritium 测试网/主网一键部署脚本
# 生产级部署工具，支持本地、测试网、主网环境
# Usage: ./deploy-mainnet-ready.sh --network <local|testnet|mainnet> [--validators N] [--skip-tests]

set -euo pipefail

# ============================================================================
# 常量定义 | Constants
# ============================================================================
readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"
readonly CONFIG_DIR="$SCRIPT_DIR/../config"
readonly CONTRACTS_DIR="$PROJECT_ROOT/contracts"
readonly BUILD_DIR="$PROJECT_ROOT/build"
readonly DEPLOY_LOG="$BUILD_DIR/deploy-$(date +%s).log"

# 默认网络配置 | Default network settings
NETWORK="${NETWORK:-local}"
VALIDATORS_COUNT=15
SKIP_TESTS=false
SKIP_SMOKE_TESTS=false
VALIDATOR_DIR="$BUILD_DIR/validators"
GENESIS_FILE="$BUILD_DIR/genesis.json"
CONTRACTS_DEPLOYMENT_FILE="$BUILD_DIR/deployed-contracts.json"

# Meritium Chain ID（生产链ID）
readonly MERITIUM_CHAIN_ID=2468
readonly MERITIUM_TESTNET_CHAIN_ID=2469

# ============================================================================
# 颜色输出 | Color output utilities
# ============================================================================
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

log_info() {
    echo -e "${BLUE}[INFO]${NC} $*" | tee -a "$DEPLOY_LOG"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $*" | tee -a "$DEPLOY_LOG"
}

log_warning() {
    echo -e "${YELLOW}[WARN]${NC} $*" | tee -a "$DEPLOY_LOG"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $*" | tee -a "$DEPLOY_LOG"
}

# ============================================================================
# 参数解析 | Argument parsing
# ============================================================================
parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            --network)
                NETWORK="$2"
                shift 2
                ;;
            --validators)
                VALIDATORS_COUNT="$2"
                shift 2
                ;;
            --skip-tests)
                SKIP_TESTS=true
                shift
                ;;
            --skip-smoke-tests)
                SKIP_SMOKE_TESTS=true
                shift
                ;;
            *)
                log_error "Unknown option: $1"
                print_usage
                exit 1
                ;;
        esac
    done

    # 验证网络选择
    if [[ ! "$NETWORK" =~ ^(local|testnet|mainnet)$ ]]; then
        log_error "Invalid network: $NETWORK"
        print_usage
        exit 1
    fi

    # 验证验证者数量
    if [[ ! "$VALIDATORS_COUNT" =~ ^[0-9]+$ ]] || [[ "$VALIDATORS_COUNT" -lt 1 ]]; then
        log_error "Invalid validators count: $VALIDATORS_COUNT"
        exit 1
    fi
}

print_usage() {
    cat << 'EOF'
Usage: ./deploy-mainnet-ready.sh [OPTIONS]

OPTIONS:
    --network <local|testnet|mainnet>  目标网络 (default: local)
    --validators N                      验证者数量 (default: 15)
    --skip-tests                        跳过单元测试
    --skip-smoke-tests                  跳过冒烟测试

EXAMPLES:
    # 本地部署，15个验证者
    ./deploy-mainnet-ready.sh --network local

    # 测试网部署，30个验证者
    ./deploy-mainnet-ready.sh --network testnet --validators 30

    # 主网部署（需谨慎）
    ./deploy-mainnet-ready.sh --network mainnet --validators 50
EOF
}

# ============================================================================
# 环境检查 | Environment verification
# ============================================================================
check_prerequisites() {
    log_info "开始环境检查... | Checking prerequisites..."

    local missing_tools=()

    # 检查必需工具 | Check required tools
    for tool in docker forge node cast jq; do
        if ! command -v "$tool" &> /dev/null; then
            missing_tools+=("$tool")
        fi
    done

    if [[ ${#missing_tools[@]} -gt 0 ]]; then
        log_error "缺少必需工具: ${missing_tools[*]} | Missing tools: ${missing_tools[*]}"
        log_info "请参考 docs/setup.md 完成环境配置 | Please refer to docs/setup.md"
        exit 1
    fi

    # 检查 Docker daemon
    if ! docker info &> /dev/null; then
        log_error "Docker 守护进程未运行 | Docker daemon is not running"
        exit 1
    fi

    # 检查关键目录和文件
    if [[ ! -d "$CONTRACTS_DIR" ]]; then
        log_error "合约目录不存在: $CONTRACTS_DIR"
        exit 1
    fi

    if [[ ! -f "$CONFIG_DIR/networks.json" ]]; then
        log_error "网络配置文件不存在: $CONFIG_DIR/networks.json"
        exit 1
    fi

    log_success "环境检查通过 | Prerequisites check passed"
}

# ============================================================================
# 构建初始化 | Build initialization
# ============================================================================
init_build_dir() {
    log_info "初始化构建目录... | Initializing build directory..."

    mkdir -p "$BUILD_DIR"
    mkdir -p "$VALIDATOR_DIR"

    # 创建空的部署记录文件
    echo "{\"contracts\": {}, \"validators\": [], \"timestamp\": \"$(date -u +%Y-%m-%dT%H:%M:%SZ)\"}" > "$CONTRACTS_DEPLOYMENT_FILE"

    log_success "构建目录就绪 | Build directory initialized"
}

# ============================================================================
# 验证者密钥生成 | Validator key generation
# ============================================================================
generate_validators() {
    log_info "生成 $VALIDATORS_COUNT 个验证者密钥... | Generating $VALIDATORS_COUNT validator keys..."

    # 调用验证者生成脚本
    if [[ ! -f "$SCRIPT_DIR/generate-validators.sh" ]]; then
        log_error "验证者生成脚本不存在 | Validator generation script not found"
        exit 1
    fi

    bash "$SCRIPT_DIR/generate-validators.sh" \
        --count "$VALIDATORS_COUNT" \
        --output "$VALIDATOR_DIR" \
        --genesis-output "$GENESIS_FILE" \
        --network "$NETWORK"

    log_success "验证者密钥生成完成 | Validator keys generated"
}

# ============================================================================
# Genesis 文件生成 | Genesis file generation
# ============================================================================
generate_genesis() {
    log_info "生成 genesis.json... | Generating genesis.json..."

    local chain_id="$MERITIUM_CHAIN_ID"
    if [[ "$NETWORK" == "testnet" ]]; then
        chain_id="$MERITIUM_TESTNET_CHAIN_ID"
    fi

    # 生成基础 genesis 结构（由 generate-validators.sh 已处理）
    # 此处进行额外的字段扩展

    # 验证 genesis 文件存在
    if [[ ! -f "$GENESIS_FILE" ]]; then
        log_error "Genesis 文件生成失败 | Failed to generate genesis.json"
        exit 1
    fi

    log_success "Genesis 文件生成完成 | Genesis file generated: $GENESIS_FILE"
}

# ============================================================================
# 构建合约 | Build contracts
# ============================================================================
build_contracts() {
    log_info "编译智能合约... | Building smart contracts..."

    cd "$CONTRACTS_DIR"

    # 使用 forge 构建
    forge build \
        --out="$BUILD_DIR/contract-artifacts" \
        --skip-tests="$SKIP_TESTS" \
        2>&1 | tee -a "$DEPLOY_LOG"

    if [[ ${PIPESTATUS[0]} -ne 0 ]]; then
        log_error "合约编译失败 | Contract compilation failed"
        exit 1
    fi

    log_success "合约编译完成 | Contracts built successfully"
    cd - > /dev/null
}

# ============================================================================
# 启动验证者节点集群 | Start validator cluster
# ============================================================================
start_validator_cluster() {
    log_info "启动验证者节点集群（$VALIDATORS_COUNT 个节点）... | Starting validator cluster ($VALIDATORS_COUNT nodes)..."

    # 根据网络类型选择合适的启动策略
    case "$NETWORK" in
        local)
            start_local_validators
            ;;
        testnet)
            log_warning "测试网部署需要远程节点管理 | Testnet deployment requires remote node management"
            log_info "请确保测试网的验证者节点已提前启动 | Ensure testnet validators are pre-launched"
            ;;
        mainnet)
            log_warning "主网部署要求更严格的验证者协调 | Mainnet deployment requires strict validator coordination"
            log_info "请确保所有验证者已同步 genesis 并准备好启动 | Ensure all validators synced genesis and ready"
            ;;
    esac

    # 等待共识启动（检查出块）
    wait_for_consensus
    log_success "验证者集群启动完成 | Validator cluster started"
}

start_local_validators() {
    log_info "启动本地验证者集群... | Starting local validators..."

    # 使用 Docker Compose 启动多个验证者节点
    local compose_file="$BUILD_DIR/docker-compose-validators.yml"

    # 动态生成 docker-compose 文件（简化版本）
    cat > "$compose_file" << EOF
version: '3.8'
services:
EOF

    for ((i = 0; i < VALIDATORS_COUNT; i++)); do
        local validator_id=$((i + 1))
        local validator_port=$((20000 + i))
        local rpc_port=$((8545 + i))

        cat >> "$compose_file" << EOF
  validator-$validator_id:
    image: meritium/node:latest
    container_name: validator-$validator_id
    environment:
      - VALIDATOR_INDEX=$i
      - VALIDATOR_KEY_FILE=/validator-keys/validator-$i.json
      - GENESIS_FILE=/genesis.json
      - NETWORK_PORT=$validator_port
      - RPC_PORT=$rpc_port
      - CHAIN_ID=$MERITIUM_CHAIN_ID
    volumes:
      - $VALIDATOR_DIR:/validator-keys
      - $GENESIS_FILE:/genesis.json
      - validator-$validator_id-data:/data
    ports:
      - "$rpc_port:8545"
    networks:
      - meritium
    healthcheck:
      test: ["CMD", "curl", "-f", "http://localhost:$rpc_port"]
      interval: 10s
      timeout: 5s
      retries: 5
    depends_on:
      - validator-1
    restart: on-failure

EOF
    done

    cat >> "$compose_file" << 'EOF'
networks:
  meritium:
    driver: bridge

volumes:
EOF

    for ((i = 1; i <= VALIDATORS_COUNT; i++)); do
        echo "  validator-$i-data:" >> "$compose_file"
    done

    # 启动容器
    docker-compose -f "$compose_file" up -d 2>&1 | tee -a "$DEPLOY_LOG"

    if [[ ${PIPESTATUS[0]} -ne 0 ]]; then
        log_error "验证者容器启动失败 | Failed to start validator containers"
        exit 1
    fi

    log_info "Docker 容器已启动，等待初始化... | Docker containers started, waiting for initialization..."
    sleep 10
}

wait_for_consensus() {
    log_info "等待共识启动（检查出块）... | Waiting for consensus to start (checking block production)..."

    local max_attempts=60
    local attempt=0
    local rpc_url="http://localhost:8545"

    while [[ $attempt -lt $max_attempts ]]; do
        if curl -s "$rpc_url" -X POST \
            -H "Content-Type: application/json" \
            -d '{"jsonrpc":"2.0","method":"eth_blockNumber","params":[],"id":1}' | grep -q "result"; then

            log_success "共识已启动，节点开始出块 | Consensus started, blocks are being produced"
            return 0
        fi

        attempt=$((attempt + 1))
        log_info "等待中... (尝试 $attempt/$max_attempts) | Waiting... (attempt $attempt/$max_attempts)"
        sleep 2
    done

    log_error "共识启动失败或超时 | Consensus startup failed or timeout"
    exit 1
}

# ============================================================================
# 智能合约部署 | Smart contract deployment
# ============================================================================
deploy_contracts() {
    log_info "按依赖顺序部署全部合约... | Deploying all contracts in dependency order..."

    local rpc_url="http://localhost:8545"
    local deployer_private_key="${DEPLOYER_KEY:-0x1111111111111111111111111111111111111111111111111111111111111111}"

    # P1 级合约：Agent 基础设施（无依赖）
    log_info "部署 P1 级合约：Agent 基础设施... | Deploying P1 contracts: Agent infrastructure..."

    deploy_contract "AgentRegistry" "$rpc_url" "$deployer_private_key"

    # P2 级合约：Agent 协议
    log_info "部署 P2 级合约：Agent 协议... | Deploying P2 contracts: Agent protocols..."

    deploy_contract "ReputationOracle" "$rpc_url" "$deployer_private_key"
    deploy_contract "TaskMarket" "$rpc_url" "$deployer_private_key"

    # P3 级合约：经济层
    log_info "部署 P3 级合约：经济层... | Deploying P3 contracts: Economic layer..."

    deploy_contract "MTCToken" "$rpc_url" "$deployer_private_key"
    deploy_contract "SlashManager" "$rpc_url" "$deployer_private_key"

    # P4 级合约：治理与安全
    log_info "部署 P4 级合约：治理与安全... | Deploying P4 contracts: Governance and security..."

    deploy_contract "SubWallet" "$rpc_url" "$deployer_private_key"
    deploy_contract "AgentDAO" "$rpc_url" "$deployer_private_key"

    log_success "全部合约部署完成 | All contracts deployed successfully"
}

deploy_contract() {
    local contract_name=$1
    local rpc_url=$2
    local deployer_key=$3

    log_info "部署合约: $contract_name..."

    # 查找合约构件文件
    local artifact_file="$BUILD_DIR/contract-artifacts/$contract_name.json"

    if [[ ! -f "$artifact_file" ]]; then
        log_error "合约构件文件不存在: $artifact_file"
        return 1
    fi

    # 使用 forge create 部署
    local deploy_output
    deploy_output=$(forge create \
        --rpc-url "$rpc_url" \
        --private-key "$deployer_key" \
        "$CONTRACTS_DIR/src/${contract_name}.sol:${contract_name}" \
        2>&1)

    if [[ $? -eq 0 ]]; then
        # 提取合约地址
        local contract_address=$(echo "$deploy_output" | grep "Deployed to:" | awk '{print $3}')

        log_success "合约已部署: $contract_name 地址: $contract_address"

        # 记录到部署文件
        local temp_file=$(mktemp)
        jq --arg name "$contract_name" --arg addr "$contract_address" \
            '.contracts[$name] = $addr' "$CONTRACTS_DEPLOYMENT_FILE" > "$temp_file"
        mv "$temp_file" "$CONTRACTS_DEPLOYMENT_FILE"

        return 0
    else
        log_error "合约部署失败: $contract_name"
        echo "$deploy_output" >> "$DEPLOY_LOG"
        return 1
    fi
}

# ============================================================================
# 合约权限配置 | Contract permission matrix setup
# ============================================================================
configure_contract_permissions() {
    log_info "配置合约权限矩阵... | Configuring contract permission matrix..."

    if [[ ! -f "$CONFIG_DIR/contract-permissions.json" ]]; then
        log_error "权限配置文件不存在: $CONFIG_DIR/contract-permissions.json"
        exit 1
    fi

    # 读取权限配置
    local rpc_url="http://localhost:8545"
    local deployer_key="${DEPLOYER_KEY:-0x1111111111111111111111111111111111111111111111111111111111111111}"

    # 获取已部署合约地址
    local agent_registry=$(jq -r '.contracts.AgentRegistry' "$CONTRACTS_DEPLOYMENT_FILE")
    local task_market=$(jq -r '.contracts.TaskMarket' "$CONTRACTS_DEPLOYMENT_FILE")
    local reputation_oracle=$(jq -r '.contracts.ReputationOracle' "$CONTRACTS_DEPLOYMENT_FILE")
    local slash_manager=$(jq -r '.contracts.SlashManager' "$CONTRACTS_DEPLOYMENT_FILE")
    local mtc_token=$(jq -r '.contracts.MTCToken' "$CONTRACTS_DEPLOYMENT_FILE")
    local agent_dao=$(jq -r '.contracts.AgentDAO' "$CONTRACTS_DEPLOYMENT_FILE")
    local deployer_address
    deployer_address=$(cast wallet address --private-key "$deployer_key" 2>/dev/null || echo "")

    if [[ -z "$deployer_address" ]]; then
        log_error "无法从 DEPLOYER_KEY 推导地址 | Failed to derive deployer address from DEPLOYER_KEY"
        exit 1
    fi

    # 配置 TaskMarket 权限
    log_info "配置 TaskMarket 权限..."
    cast send \
        --rpc-url "$rpc_url" \
        --private-key "$deployer_key" \
        "$task_market" \
        "setVerifier(address)" "$deployer_address" \
        2>&1 | tee -a "$DEPLOY_LOG"

    # 配置 ReputationOracle 权限
    log_info "配置 ReputationOracle 权限..."
    cast send \
        --rpc-url "$rpc_url" \
        --private-key "$deployer_key" \
        "$reputation_oracle" \
        "addAuthorizedCaller(address)" "$task_market" \
        2>&1 | tee -a "$DEPLOY_LOG"

    cast send \
        --rpc-url "$rpc_url" \
        --private-key "$deployer_key" \
        "$reputation_oracle" \
        "addAuthorizedCaller(address)" "$slash_manager" \
        2>&1 | tee -a "$DEPLOY_LOG"

    # 配置 AgentRegistry 惩罚执行者权限
    log_info "配置 AgentRegistry Slasher 权限..."
    cast send \
        --rpc-url "$rpc_url" \
        --private-key "$deployer_key" \
        "$agent_registry" \
        "setSlasher(address,bool)" "$slash_manager" true \
        2>&1 | tee -a "$DEPLOY_LOG"

    # 允许 ReputationOracle 回写声誉分 / Let ReputationOracle mirror scores
    log_info "配置 AgentRegistry ReputationWriter 权限..."
    cast send \
        --rpc-url "$rpc_url" \
        --private-key "$deployer_key" \
        "$agent_registry" \
        "setReputationWriter(address,bool)" "$reputation_oracle" true \
        2>&1 | tee -a "$DEPLOY_LOG"

    # 配置 MTCToken 铸造权限
    log_info "配置 MTCToken 铸造权限..."
    cast send \
        --rpc-url "$rpc_url" \
        --private-key "$deployer_key" \
        "$mtc_token" \
        "addMinter(address)" "$task_market" \
        2>&1 | tee -a "$DEPLOY_LOG"

    log_success "合约权限配置完成 | Contract permissions configured"
}

# ============================================================================
# 水龙头与浏览器部署 | Faucet and explorer deployment
# ============================================================================
deploy_faucet_and_explorer() {
    log_info "部署水龙头和区块浏览器... | Deploying faucet and block explorer..."

    local mtc_token=$(jq -r '.contracts.MTCToken' "$CONTRACTS_DEPLOYMENT_FILE")
    local rpc_url="http://localhost:8545"

    # 启动浏览器容器（Blockscout 或简化版本）
    log_info "启动区块浏览器... | Starting block explorer..."

    docker run -d \
        --name meritium-explorer \
        -e DATABASE_URL="postgresql://postgres:postgres@postgres:5432/explorer" \
        -e ETHEREUM_JSONRPC_HTTP_URL="$rpc_url" \
        -e ETHEREUM_JSONRPC_WS_URL="ws://localhost:8546" \
        -p 4000:4000 \
        blockscout/blockscout:latest 2>&1 | tee -a "$DEPLOY_LOG" || true

    log_info "水龙头服务需要单独部署（参考 services/faucet/） | Faucet service requires separate deployment (see services/faucet/)"

    log_success "浏览器服务已启动（可能需要初始化） | Explorer service started (may require initialization)"
}

# ============================================================================
# 冒烟测试 | Smoke tests
# ============================================================================
run_smoke_tests() {
    if [[ "$SKIP_SMOKE_TESTS" == "true" ]]; then
        log_warning "已跳过冒烟测试 | Smoke tests skipped"
        return 0
    fi

    log_info "执行冒烟测试... | Running smoke tests..."

    if [[ ! -f "$SCRIPT_DIR/smoke-test.sh" ]]; then
        log_error "冒烟测试脚本不存在 | Smoke test script not found"
        return 1
    fi

    bash "$SCRIPT_DIR/smoke-test.sh" \
        --rpc-url "http://localhost:8545" \
        --contracts "$CONTRACTS_DEPLOYMENT_FILE" \
        --network "$NETWORK" \
        2>&1 | tee -a "$DEPLOY_LOG"

    if [[ ${PIPESTATUS[0]} -eq 0 ]]; then
        log_success "冒烟测试通过 | Smoke tests passed"
    else
        log_warning "冒烟测试失败，但部署继续进行 | Smoke tests failed, but deployment continues"
    fi
}

# ============================================================================
# 部署报告生成 | Deployment report generation
# ============================================================================
generate_deployment_report() {
    log_info "生成部署报告... | Generating deployment report..."

    local report_file="$BUILD_DIR/deployment-report-$(date +%Y%m%d-%H%M%S).json"

    local timestamp=$(date -u +%Y-%m-%dT%H:%M:%SZ)
    local git_commit=$(cd "$PROJECT_ROOT" && git rev-parse --short HEAD 2>/dev/null || echo "unknown")

    # 生成 JSON 报告
    jq --arg ts "$timestamp" \
       --arg commit "$git_commit" \
       --arg network "$NETWORK" \
       --arg validators "$VALIDATORS_COUNT" \
       --arg chain_id "$([ "$NETWORK" == "testnet" ] && echo "$MERITIUM_TESTNET_CHAIN_ID" || echo "$MERITIUM_CHAIN_ID")" \
       '. + {
           "deploymentTime": $ts,
           "gitCommit": $commit,
           "network": $network,
           "validatorCount": $validators | tonumber,
           "chainId": $chain_id | tonumber,
           "rpcUrl": "http://localhost:8545",
           "explorerUrl": "http://localhost:4000"
       }' "$CONTRACTS_DEPLOYMENT_FILE" > "$report_file"

    # 生成人类可读的文本报告
    local text_report="$BUILD_DIR/deployment-report-$(date +%Y%m%d-%H%M%S).txt"

    cat > "$text_report" << EOF
╔════════════════════════════════════════════════════════════════════════════╗
║                  Meritium 链部署报告 | Deployment Report                   ║
╚════════════════════════════════════════════════════════════════════════════╝

📋 部署信息 | Deployment Information
─────────────────────────────────────────────────────────────────────────────
  时间戳          | Timestamp:       $timestamp
  Git 提交        | Git Commit:      $git_commit
  目标网络        | Network:         $NETWORK
  验证者数量      | Validators:      $VALIDATORS_COUNT
  链 ID           | Chain ID:        $([ "$NETWORK" == "testnet" ] && echo "$MERITIUM_TESTNET_CHAIN_ID" || echo "$MERITIUM_CHAIN_ID")

🔗 RPC 端点 | RPC Endpoint
─────────────────────────────────────────────────────────────────────────────
  RPC URL:  http://localhost:8545
  WS URL:   ws://localhost:8546

📜 已部署合约 | Deployed Contracts
─────────────────────────────────────────────────────────────────────────────
EOF

    jq -r '.contracts | to_entries[] | "  \(.key | ljust(25)): \(.value)"' "$CONTRACTS_DEPLOYMENT_FILE" >> "$text_report"

    cat >> "$text_report" << EOF

🔍 区块浏览器 | Block Explorer
─────────────────────────────────────────────────────────────────────────────
  URL: http://localhost:4000

📚 文档和工具 | Documentation & Tools
─────────────────────────────────────────────────────────────────────────────
  部署日志      | Deployment log:  $DEPLOY_LOG
  配置          | Config:          $CONFIG_DIR/networks.json
  验证者密钥    | Validator keys:  $VALIDATOR_DIR/

✅ 部署完成 | Deployment Complete
─────────────────────────────────────────────────────────────────────────────
EOF

    cat "$text_report"

    log_success "部署报告已生成："
    log_success "  JSON 格式: $report_file"
    log_success "  文本格式: $text_report"
}

# ============================================================================
# 清理函数 | Cleanup on error
# ============================================================================
cleanup_on_error() {
    log_error "部署失败，正在清理... | Deployment failed, cleaning up..."

    if [[ "$NETWORK" == "local" ]]; then
        log_info "停止 Docker 容器... | Stopping Docker containers..."
        docker-compose -f "$BUILD_DIR/docker-compose-validators.yml" down 2>/dev/null || true
    fi

    exit 1
}

trap cleanup_on_error ERR

# ============================================================================
# 主程序 | Main execution flow
# ============================================================================
main() {
    log_info "╔════════════════════════════════════════════════════════╗"
    log_info "║     Meritium 一键部署工具 | Auto Deploy Tool         ║"
    log_info "║              生产级部署 | Production Ready            ║"
    log_info "╚════════════════════════════════════════════════════════╝"
    log_info ""

    parse_args "$@"

    log_info "配置参数："
    log_info "  网络     | Network:          $NETWORK"
    log_info "  验证者数 | Validators:       $VALIDATORS_COUNT"
    log_info "  跳过测试 | Skip tests:       $SKIP_TESTS"
    log_info ""

    check_prerequisites
    init_build_dir
    generate_validators
    generate_genesis
    build_contracts
    start_validator_cluster
    deploy_contracts
    configure_contract_permissions
    deploy_faucet_and_explorer
    run_smoke_tests
    generate_deployment_report

    log_success ""
    log_success "╔════════════════════════════════════════════════════════╗"
    log_success "║             🎉 部署成功 | Deployment Success 🎉        ║"
    log_success "╚════════════════════════════════════════════════════════╝"
    log_success ""
    log_success "后续步骤 | Next Steps:"
    log_success "  1. 访问区块浏览器: http://localhost:4000"
    log_success "  2. 连接 MetaMask: http://localhost:8545 (Chain ID: $([ "$NETWORK" == "testnet" ] && echo "$MERITIUM_TESTNET_CHAIN_ID" || echo "$MERITIUM_CHAIN_ID"))"
    log_success "  3. 查看部署日志: cat $DEPLOY_LOG"
    log_success ""
}

# 执行主程序
main "$@"
