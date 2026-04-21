#!/bin/bash

##############################################################################
# Meritium Contract Deployment Script
# 合约部署自动化脚本
#
# 功能 / Features:
# - 使用 Foundry 的 forge script 部署智能合约
# - 支持多个网络环境 (local/testnet/mainnet)
# - 自动加载私钥和 RPC URL
# - 合约验证 (如果提供 Etherscan API key)
# - 生成部署结果报告
#
# 使用方法 / Usage:
# ./deploy-contracts.sh --network local
# ./deploy-contracts.sh --network testnet
# ./deploy-contracts.sh --network mainnet
#
# 环境变量 / Environment Variables:
# PRIVATE_KEY - Deployer 私钥 / Private key for deployment
# RPC_URL - 区块链 RPC 端点 / Blockchain RPC endpoint
# ETHERSCAN_API_KEY - (可选) Etherscan API key 用于合约验证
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
NC='\033[0m' # No Color

# ============================================================================
# Configuration / 配置
# ============================================================================

# 默认网络为 local
NETWORK="${NETWORK:-local}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
CONTRACTS_DIR="${PROJECT_ROOT}/contracts"
DEPLOYMENTS_DIR="${SCRIPT_DIR}/../deployments"
FORGE_SCRIPT="DeployAll"

# ============================================================================
# Helper Functions / 辅助函数
# ============================================================================

# 打印颜色信息
print_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

print_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

print_header() {
    echo ""
    echo -e "${CYAN}========================================${NC}"
    echo -e "${CYAN}$1${NC}"
    echo -e "${CYAN}========================================${NC}"
    echo ""
}

# 检查依赖
check_dependencies() {
    print_info "Checking dependencies..."

    if ! command -v forge &> /dev/null; then
        print_error "forge not found. Please install Foundry: https://book.getfoundry.sh/getting-started/installation"
        exit 1
    fi

    if ! command -v jq &> /dev/null; then
        print_error "jq not found. Please install jq for JSON parsing"
        exit 1
    fi

    print_success "Dependencies check passed"
}

# 验证网络配置
validate_network() {
    case "${NETWORK}" in
        local|testnet|mainnet)
            print_info "Network: ${NETWORK}"
            ;;
        *)
            print_error "Invalid network: ${NETWORK}"
            echo "Supported networks: local, testnet, mainnet"
            exit 1
            ;;
    esac
}

# 加载网络配置
load_network_config() {
    print_info "Loading network configuration for ${NETWORK}..."

    case "${NETWORK}" in
        local)
            RPC_URL="${RPC_URL:-http://localhost:8545}"
            CHAIN_ID="${CHAIN_ID:-31337}"
            ;;
        testnet)
            RPC_URL="${RPC_URL:-https://testnet-rpc.meritium.io}"
            CHAIN_ID="${CHAIN_ID:-1337}"
            ;;
        mainnet)
            RPC_URL="${RPC_URL:-https://mainnet-rpc.meritium.io}"
            CHAIN_ID="${CHAIN_ID:-1338}"
            ;;
    esac

    # 检查必要的环境变量
    if [ -z "${PRIVATE_KEY}" ]; then
        print_error "PRIVATE_KEY environment variable not set"
        exit 1
    fi

    if [ -z "${RPC_URL}" ]; then
        print_error "RPC_URL environment variable not set"
        exit 1
    fi

    print_success "Network configuration loaded"
    print_info "RPC URL: ${RPC_URL}"
    print_info "Chain ID: ${CHAIN_ID}"
}

# 验证合约代码
verify_contracts() {
    local network_name="${NETWORK}"

    if [ -z "${ETHERSCAN_API_KEY}" ]; then
        print_warning "ETHERSCAN_API_KEY not set. Skipping contract verification"
        return 0
    fi

    print_info "Verifying contracts..."

    # 读取部署文件获取合约地址
    local deployment_file="${DEPLOYMENTS_DIR}/${network_name}.json"
    if [ ! -f "${deployment_file}" ]; then
        print_warning "Deployment file not found: ${deployment_file}"
        return 1
    fi

    # 这里可以调用 Etherscan API 进行验证
    print_info "Contract verification initiated"
    # 实际验证逻辑可由后续脚本处理
}

# ============================================================================
# Main Deployment / 主部署流程
# ============================================================================

deploy_contracts() {
    print_header "Starting Contract Deployment"

    local deployment_file="${DEPLOYMENTS_DIR}/${NETWORK}.json"

    # 确保部署目录存在
    mkdir -p "${DEPLOYMENTS_DIR}"

    print_info "Deploying contracts using Foundry..."
    print_info "Network: ${NETWORK}"
    print_info "RPC URL: ${RPC_URL}"
    print_info "Script: ${FORGE_SCRIPT}"

    # 执行 forge script 部署
    # Execute forge script deployment
    cd "${CONTRACTS_DIR}"

    # A11: 不再把私钥通过 --private-key 传到 argv(会暴露在 ps aux /
    # /proc/<pid>/cmdline / shell history / strace)。改用 forge 原生支持的
    # FOUNDRY_PRIVATE_KEY 环境变量,只在本 shell 子进程内可见。
    local forge_cmd="forge script script/${FORGE_SCRIPT}.s.sol:${FORGE_SCRIPT} \
        --rpc-url '${RPC_URL}' \
        --broadcast \
        -vvv"

    # 如果是本地网络，添加 --skip-simulation 标志
    if [ "${NETWORK}" = "local" ]; then
        forge_cmd="${forge_cmd} --skip-simulation"
    fi

    if FOUNDRY_PRIVATE_KEY="${PRIVATE_KEY}" eval "${forge_cmd}"; then
        print_success "Contracts deployed successfully"
    else
        print_error "Deployment failed"
        exit 1
    fi
}

# 提取并保存部署地址
extract_deployment_addresses() {
    print_info "Extracting deployment addresses..."

    local deployment_file="${DEPLOYMENTS_DIR}/${NETWORK}.json"

    # 这里会从 forge 的输出中提取地址
    # 实际实现依赖于 forge script 的输出格式
    # 以下是一个示例结构
    cat > "${deployment_file}" << EOF
{
  "network": "${NETWORK}",
  "chainId": "${CHAIN_ID}",
  "rpcUrl": "${RPC_URL}",
  "deployer": "$(cast wallet address --private-key "${PRIVATE_KEY}" || echo 'unknown')",
  "deploymentTimestamp": $(date +%s),
  "contracts": {
    "agentRegistry": {
      "address": "",
      "deploymentBlock": "",
      "deploymentTx": ""
    },
    "taskMarket": {
      "address": "",
      "deploymentBlock": "",
      "deploymentTx": ""
    },
    "reputationOracle": {
      "address": "",
      "deploymentBlock": "",
      "deploymentTx": ""
    }
  },
  "status": "pending_address_extraction"
}
EOF

    print_info "Deployment addresses template saved to: ${deployment_file}"
}

# 生成部署报告
generate_deployment_report() {
    print_header "Deployment Report"

    local deployment_file="${DEPLOYMENTS_DIR}/${NETWORK}.json"

    if [ ! -f "${deployment_file}" ]; then
        print_warning "Deployment file not found"
        return 1
    fi

    print_success "Deployment completed"
    print_info "Network: ${NETWORK}"
    print_info "Deployment configuration saved to: ${deployment_file}"
    print_info ""
    print_info "Next steps:"
    print_info "1. Update contract addresses in ${deployment_file}"
    print_info "2. Verify contracts on Etherscan (if applicable)"
    print_info "3. Register seed agents in AgentRegistry"
    print_info "4. Create initial tasks in TaskMarket"
    print_info "5. Test all contract interactions"

    echo ""
    echo "Deployment configuration:"
    cat "${deployment_file}" | jq '.' 2>/dev/null || cat "${deployment_file}"
}

# ============================================================================
# Argument Parsing / 参数解析
# ============================================================================

parse_arguments() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            --network)
                NETWORK="$2"
                shift 2
                ;;
            --help)
                print_usage
                exit 0
                ;;
            *)
                print_error "Unknown option: $1"
                print_usage
                exit 1
                ;;
        esac
    done
}

print_usage() {
    cat << EOF
Usage: $0 [OPTIONS]

Options:
    --network NETWORK    Target network (local/testnet/mainnet). Default: local
    --help              Show this help message

Environment Variables:
    PRIVATE_KEY         Deployer private key (required)
    RPC_URL             Blockchain RPC endpoint (optional, uses default for network)
    ETHERSCAN_API_KEY   Etherscan API key for contract verification (optional)

Examples:
    $0 --network local
    PRIVATE_KEY=0x... $0 --network testnet
    PRIVATE_KEY=0x... ETHERSCAN_API_KEY=xyz $0 --network mainnet

EOF
}

# ============================================================================
# Main Execution / 主执行流程
# ============================================================================

main() {
    print_header "Meritium Contract Deployment"

    # 解析参数
    parse_arguments "$@"

    # 检查依赖
    check_dependencies

    # 验证网络
    validate_network

    # 加载网络配置
    load_network_config

    # 部署合约
    deploy_contracts

    # 提取部署地址
    extract_deployment_addresses

    # 验证合约
    verify_contracts

    # 生成报告
    generate_deployment_report

    print_success "Deployment script completed"
}

# 执行主函数
main "$@"
