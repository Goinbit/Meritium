#!/bin/bash

################################################################################
# Meritium Development Network Setup Script
################################################################################

set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# Script configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
DEPLOY_DIR="${PROJECT_ROOT}/deploy"
KEYS_DIR="${DEPLOY_DIR}/keys"
CONFIG_DIR="${DEPLOY_DIR}/config"

# Default values
CHAIN_ID=20260401
NUM_VALIDATORS=3
VALIDATOR_STAKE=10000

################################################################################
# Utility Functions
################################################################################

log_info() {
    echo -e "${CYAN}[INFO]${NC} $1"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

log_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

check_requirements() {
    log_info "Checking requirements..."

    # Check if Docker is installed
    if ! command -v docker &> /dev/null; then
        log_error "Docker is not installed. Please install Docker first."
        exit 1
    fi
    log_success "Docker found"

    # Check if Docker daemon is running
    if ! docker ps &> /dev/null; then
        log_error "Docker daemon is not running. Please start Docker."
        exit 1
    fi
    log_success "Docker daemon is running"

    # Check if OpenSSL is available (for key generation)
    if ! command -v openssl &> /dev/null; then
        log_error "OpenSSL is not installed. Please install OpenSSL first."
        exit 1
    fi
    log_success "OpenSSL found"
}

setup_directories() {
    log_info "Setting up directories..."

    mkdir -p "${KEYS_DIR}"
    mkdir -p "${CONFIG_DIR}"
    mkdir -p "${DEPLOY_DIR}/data"

    log_success "Directories created"
}

generate_validator_keys() {
    log_info "Generating validator keys..."

    # Clean up existing keys
    rm -f "${KEYS_DIR}"/*.key

    for i in $(seq 1 "${NUM_VALIDATORS}"); do
        local key_file="${KEYS_DIR}/validator-${i}.key"

        # Generate a random 32-byte hex string for the validator key
        # In production, this should use a proper key derivation scheme
        local random_key=$(openssl rand -hex 32)

        echo "${random_key}" > "${key_file}"
        chmod 600 "${key_file}"

        log_success "Generated validator key ${i}: ${key_file}"
    done
}

generate_genesis_config() {
    log_info "Generating genesis configuration..."

    local genesis_file="${CONFIG_DIR}/genesis.json"

    # Create a basic genesis configuration
    # This is a simplified version - production should include full state
    cat > "${genesis_file}" << EOF
{
  "config": {
    "chainId": ${CHAIN_ID},
    "homesteadBlock": 0,
    "eip150Block": 0,
    "eip155Block": 0,
    "eip158Block": 0,
    "byzantiumBlock": 0,
    "constantinopleBlock": 0,
    "petersburgBlock": 0,
    "istanbulBlock": 0,
    "muirGlacierBlock": 0,
    "londonBlock": 0,
    "arrowGlacierBlock": 0,
    "grayGlacierBlock": 0
  },
  "nonce": "0x0",
  "timestamp": "0x$(date +%s)",
  "gasLimit": "0x8000000",
  "difficulty": "0x1",
  "mixHash": "0x0000000000000000000000000000000000000000000000000000000000000000",
  "coinbase": "0x0000000000000000000000000000000000000000",
  "alloc": {
    "0x1234567890123456789012345678901234567890": {
      "balance": "0x$(printf '10000000%0.0s' {1..18})"
    }
  },
  "validators": [
EOF

    # Add validators to genesis
    for i in $(seq 1 "${NUM_VALIDATORS}"); do
        local key_file="${KEYS_DIR}/validator-${i}.key"
        local validator_address="0x$(printf '%040d' ${i})"

        if [ "${i}" -gt 1 ]; then
            echo "," >> "${genesis_file}"
        fi

        cat >> "${genesis_file}" << EOF
    {
      "address": "${validator_address}",
      "balance": "0x$(printf '10000000%0.0s' {1..18})",
      "stake": "${VALIDATOR_STAKE}"
    }
EOF
    done

    cat >> "${genesis_file}" << EOF

  ]
}
EOF

    log_success "Genesis configuration generated: ${genesis_file}"
}

setup_docker_environment() {
    log_info "Setting up Docker environment..."

    # Copy necessary files to deploy directory for Docker build context
    # This is handled by docker-compose.yml mounts

    log_success "Docker environment configured"
}

start_dev_cluster() {
    log_info "Starting development cluster..."

    cd "${DEPLOY_DIR}"

    # Check if containers are already running
    if docker-compose ps | grep -q meritium-node-1; then
        log_warning "Development cluster appears to be already running"
        log_info "Run 'make dev-down' to stop existing containers"
        return 1
    fi

    # Build and start containers
    docker-compose up -d

    # Wait for services to be healthy
    log_info "Waiting for services to be healthy..."
    local max_attempts=30
    local attempt=0

    while [ ${attempt} -lt ${max_attempts} ]; do
        if docker-compose ps | grep -q "meritium-node-1.*Up"; then
            log_success "Services are starting up"
            break
        fi
        attempt=$((attempt + 1))
        sleep 2
    done

    if [ ${attempt} -eq ${max_attempts} ]; then
        log_warning "Services did not start within expected time. Check logs with 'make dev-logs'"
    fi
}

display_startup_info() {
    log_success "Development network setup complete!"
    echo ""
    echo -e "${CYAN}=== Meritium Development Network ===${NC}"
    echo -e "${GREEN}Configuration:${NC}"
    echo "  Chain ID:        ${CHAIN_ID}"
    echo "  Validators:      ${NUM_VALIDATORS}"
    echo "  Validator Stake: ${VALIDATOR_STAKE} MTC"
    echo ""
    echo -e "${GREEN}Services:${NC}"
    echo "  Meritium Node 1 (RPC): http://localhost:8545"
    echo "  Meritium Node 1 (WS):  ws://localhost:8546"
    echo "  Meritium Node 1 (P2P): localhost:30303"
    echo ""
    echo "  Anvil (Dev EVM):       http://localhost:8547"
    echo ""
    echo "  Prometheus:            http://localhost:9090"
    echo "  Grafana:               http://localhost:3000"
    echo "  Grafana Credentials:   admin / admin"
    echo ""
    echo -e "${GREEN}Generated Files:${NC}"
    echo "  Validator Keys: ${KEYS_DIR}/validator-*.key"
    echo "  Genesis Config: ${CONFIG_DIR}/genesis.json"
    echo ""
    echo -e "${GREEN}Useful Commands:${NC}"
    echo "  View logs:      make dev-logs"
    echo "  Stop cluster:   make dev-down"
    echo "  Reset cluster:  make dev-reset"
    echo ""
}

################################################################################
# Main Execution
################################################################################

main() {
    log_info "Starting Meritium development network setup..."
    echo ""

    check_requirements
    setup_directories
    generate_validator_keys
    generate_genesis_config
    setup_docker_environment

    echo ""
    start_dev_cluster

    echo ""
    display_startup_info
}

# Run main function
main "$@"
