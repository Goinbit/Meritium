#!/bin/bash

################################################################################
# Meritium Validator Onboarding Automation
# Automated setup for new validators on mainnet (Chain ID 888 / 0x378)
#
# Prerequisites: Ubuntu 20.04+ or Debian 11+
# Usage: ./validator-onboard.sh [--validator-name NAME] [--stake-amount AMOUNT]
################################################################################

set -euo pipefail

# ============================================================================
# CONFIGURATION
# ============================================================================

MERITIUM_CHAIN_ID="888"
MERITIUM_CHAIN_NAME="meritium"
MERITIUM_HOME="${MERITIUM_HOME:-$HOME/.meritium}"
GENESIS_URL="${GENESIS_URL:-https://releases.meritium.io/genesis-mainnet.json}"
GENESIS_CHECKSUM="${GENESIS_CHECKSUM:-}"  # Should be provided or calculated
MIN_STAKE_AMOUNT=500  # MTC
DEFAULT_STAKE_AMOUNT=2000  # MTC (Tier 2)
MERITIUM_BINARY_URL="${MERITIUM_BINARY_URL:-https://releases.meritium.io/meritium-mainnet-latest}"
MERITIUM_VERSION="${MERITIUM_VERSION:-1.0.0}"

# Service and user configuration
MERITIUM_USER="meritium"
MERITIUM_SERVICE="meritium-validator"
LOG_DIR="/var/log/meritium"
SYSTEMD_DIR="/etc/systemd/system"

# Command line defaults
VALIDATOR_NAME="${VALIDATOR_NAME:-Meritium-Validator-$(hostname)}"
STAKE_AMOUNT="${STAKE_AMOUNT:-$DEFAULT_STAKE_AMOUNT}"
MONIKER="${MONIKER:-$VALIDATOR_NAME}"
BOOTSTRAP_PEERS="${BOOTSTRAP_PEERS:-}"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Logging
LOG_FILE="/tmp/meritium-onboard-$(date +%s).log"

################################################################################
# UTILITIES
################################################################################

log_info() {
  echo -e "${BLUE}[INFO]${NC} $*" | tee -a "$LOG_FILE"
}

log_success() {
  echo -e "${GREEN}[OK]${NC} $*" | tee -a "$LOG_FILE"
}

log_warn() {
  echo -e "${YELLOW}[WARN]${NC} $*" | tee -a "$LOG_FILE"
}

log_error() {
  echo -e "${RED}[ERROR]${NC} $*" | tee -a "$LOG_FILE"
}

check_command() {
  if ! command -v "$1" &> /dev/null; then
    return 1
  fi
  return 0
}

check_root() {
  if [[ $EUID -ne 0 ]]; then
    log_error "This script must be run as root"
    exit 1
  fi
}

################################################################################
# PHASE 1: SYSTEM PREREQUISITES
################################################################################

phase_1_prerequisites() {
  log_info "===== PHASE 1: System Prerequisites Check ====="

  # Check OS compatibility
  if [[ ! -f /etc/os-release ]]; then
    log_error "Could not detect OS. Only Ubuntu 20.04+ or Debian 11+ supported."
    exit 1
  fi

  source /etc/os-release
  if [[ "$ID" != "ubuntu" && "$ID" != "debian" ]]; then
    log_error "Unsupported OS: $ID. Only Ubuntu/Debian supported."
    exit 1
  fi
  log_success "OS Compatibility: $ID $VERSION_ID"

  # Update package lists
  log_info "Updating system packages..."
  apt-get update -qq || { log_error "Failed to update packages"; exit 1; }

  # Install essential tools
  REQUIRED_PACKAGES="curl wget git ca-certificates jq htop tmux sudo systemd"
  log_info "Installing essential packages: $REQUIRED_PACKAGES"
  apt-get install -y -qq $REQUIRED_PACKAGES || {
    log_error "Failed to install required packages"
    exit 1
  }
  log_success "Essential packages installed"

  # Check disk space (minimum 100GB free)
  DISK_AVAILABLE=$(df -BG "$MERITIUM_HOME" 2>/dev/null | awk 'NR==2 {print $4}' | sed 's/G//')
  if [[ -z "$DISK_AVAILABLE" ]] || [[ $DISK_AVAILABLE -lt 100 ]]; then
    log_warn "Low disk space available: ${DISK_AVAILABLE}GB (recommended: 100GB+)"
  else
    log_success "Disk space: ${DISK_AVAILABLE}GB available"
  fi

  # Check RAM (minimum 8GB)
  RAM_GB=$(free -g | awk 'NR==2 {print $2}')
  if [[ $RAM_GB -lt 8 ]]; then
    log_warn "Low RAM: ${RAM_GB}GB (recommended: 16GB+)"
  else
    log_success "RAM: ${RAM_GB}GB available"
  fi
}

################################################################################
# PHASE 2: DOCKER INSTALLATION & VERIFICATION
################################################################################

phase_2_docker() {
  log_info "===== PHASE 2: Docker Installation & Verification ====="

  # Check if Docker is installed
  if check_command docker; then
    DOCKER_VERSION=$(docker --version)
    log_success "Docker already installed: $DOCKER_VERSION"
    return 0
  fi

  log_info "Installing Docker..."

  # Add Docker repository
  apt-get install -y -qq apt-transport-https curl gnupg lsb-release || {
    log_error "Failed to install Docker prerequisites"
    exit 1
  }

  curl -fsSL https://download.docker.com/linux/${ID}/gpg | gpg --dearmor -o /usr/share/keyrings/docker-archive-keyring.gpg 2>/dev/null || {
    log_error "Failed to add Docker GPG key"
    exit 1
  }

  echo \
    "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/docker-archive-keyring.gpg] https://download.docker.com/linux/${ID} \
    $(lsb_release -cs) stable" | tee /etc/apt/sources.list.d/docker.list > /dev/null

  apt-get update -qq
  apt-get install -y -qq docker-ce docker-ce-cli containerd.io docker-compose-plugin || {
    log_error "Failed to install Docker packages"
    exit 1
  }

  # Start Docker service
  systemctl enable docker
  systemctl start docker

  log_success "Docker installed: $(docker --version)"
}

################################################################################
# PHASE 3: NODE BINARY DOWNLOAD & BUILD
################################################################################

phase_3_binary() {
  log_info "===== PHASE 3: Node Binary Download & Build ====="

  mkdir -p "$MERITIUM_HOME" "$LOG_DIR"
  cd "$MERITIUM_HOME" || exit 1

  # Try pre-built binary first
  BINARY_PATH="/usr/local/bin/meritium"

  if [[ -f "$BINARY_PATH" ]]; then
    log_success "Meritium binary already exists: $BINARY_PATH"
    return 0
  fi

  log_info "Downloading Meritium binary from $MERITIUM_BINARY_URL..."

  if ! curl -fsSL -o "$BINARY_PATH.tmp" "$MERITIUM_BINARY_URL"; then
    log_warn "Pre-built binary download failed, attempting source build..."
    phase_3_build_from_source
    return
  fi

  # Verify binary
  if ! file "$BINARY_PATH.tmp" | grep -q "ELF 64-bit"; then
    log_error "Downloaded file is not a valid ELF binary"
    rm -f "$BINARY_PATH.tmp"
    phase_3_build_from_source
    return
  fi

  mv "$BINARY_PATH.tmp" "$BINARY_PATH"
  chmod +x "$BINARY_PATH"

  # Verify executable
  if ! "$BINARY_PATH" --version &>/dev/null; then
    log_error "Downloaded binary failed version check"
    phase_3_build_from_source
    return
  fi

  log_success "Meritium binary downloaded and verified: $($BINARY_PATH --version)"
}

phase_3_build_from_source() {
  log_info "Building Meritium from source (this may take 10-15 minutes)..."

  # Check if Rust is installed
  if ! check_command cargo; then
    log_info "Installing Rust..."
    curl -fsSL https://sh.rustup.rs | sh -s -- -y --default-toolchain stable 2>/dev/null
    source "$HOME/.cargo/env"
  fi

  # Clone repository
  GIT_REPO_URL="${MERITIUM_GIT_REPO:-https://github.com/meritium/meritium.git}"
  if [[ ! -d "$MERITIUM_HOME/meritium-source" ]]; then
    log_info "Cloning Meritium repository..."
    git clone --depth 1 --branch mainnet "$GIT_REPO_URL" "$MERITIUM_HOME/meritium-source" || {
      log_error "Failed to clone repository"
      exit 1
    }
  fi

  cd "$MERITIUM_HOME/meritium-source" || exit 1

  # Build
  log_info "Compiling (release mode)..."
  cargo build --release 2>&1 | tail -20

  # Copy binary
  cp target/release/meritium /usr/local/bin/ || {
    log_error "Failed to copy compiled binary"
    exit 1
  }

  log_success "Meritium built from source and installed"
}

################################################################################
# PHASE 4: KEY GENERATION
################################################################################

phase_4_key_generation() {
  log_info "===== PHASE 4: Key Generation ====="

  KEYS_DIR="$MERITIUM_HOME/keys"
  mkdir -p "$KEYS_DIR"

  # Check if keys already exist
  if [[ -f "$KEYS_DIR/validator_key.json" ]]; then
    log_success "Validator keys already exist"
    cat "$KEYS_DIR/validator_key.json" | jq '.address' -r
    return
  fi

  log_info "Generating validator keys..."

  # Generate keys using meritium CLI
  meritium gen-validator-keys \
    --output "$KEYS_DIR/validator_key.json" \
    --seed-phrase "" 2>/dev/null || {

    # Fallback: generate using openssl and meritium
    log_info "Generating keys with alternative method..."
    openssl ecparam -name secp256k1 -genkey -noout -out "$KEYS_DIR/validator_key.pem"

    # Convert to Meritium format (this is simplified; actual implementation may vary)
    meritium key-from-pem "$KEYS_DIR/validator_key.pem" > "$KEYS_DIR/validator_key.json" 2>/dev/null || {
      log_error "Key generation failed"
      exit 1
    }
  }

  chmod 600 "$KEYS_DIR/validator_key.json" "$KEYS_DIR/validator_key.pem" 2>/dev/null

  VALIDATOR_ADDR=$(cat "$KEYS_DIR/validator_key.json" | jq '.address' -r)
  log_success "Keys generated. Validator address: $VALIDATOR_ADDR"

  echo "$VALIDATOR_ADDR" > "$KEYS_DIR/validator_addr.txt"
}

################################################################################
# PHASE 5: CONFIG FILE GENERATION
################################################################################

phase_5_config() {
  log_info "===== PHASE 5: Configuration File Generation ====="

  CONFIG_DIR="$MERITIUM_HOME/config"
  mkdir -p "$CONFIG_DIR"

  # Generate node ID (Ed25519 key)
  NODE_ID=$(openssl rand -hex 20)
  echo "$NODE_ID" > "$CONFIG_DIR/node_id.txt"

  # Deterministic port assignment based on node ID hash (prevents collisions)
  NODE_HASH=$(echo -n "$NODE_ID" | sha256sum | head -c 4)
  PORT_OFFSET=$((16#$NODE_HASH % 1000))

  P2P_PORT=$((26656 + PORT_OFFSET))
  RPC_PORT=$((26657 + PORT_OFFSET))
  GRPC_PORT=$((9090 + PORT_OFFSET))

  # Verify ports are available; if not, increment deterministically
  while ss -tlnp 2>/dev/null | grep -q ":$P2P_PORT " || ss -tlnp 2>/dev/null | grep -q ":$RPC_PORT "; do
    PORT_OFFSET=$(( (PORT_OFFSET + 1) % 1000 ))
    P2P_PORT=$((26656 + PORT_OFFSET))
    RPC_PORT=$((26657 + PORT_OFFSET))
    GRPC_PORT=$((9090 + PORT_OFFSET))
  done

  log_info "Assigned ports: P2P=$P2P_PORT, RPC=$RPC_PORT, gRPC=$GRPC_PORT (offset: $PORT_OFFSET)"

  # Generate config.toml
  cat > "$CONFIG_DIR/config.toml" <<EOF
# Meritium Validator Configuration
# Chain ID: $MERITIUM_CHAIN_ID
# Generated: $(date)

[tendermint]
moniker = "$MONIKER"
chain_id = "$MERITIUM_CHAIN_ID"
mode = "validator"

[p2p]
laddr = "tcp://0.0.0.0:$P2P_PORT"
external_address = "$(curl -s https://checkip.amazonaws.com 2>/dev/null || echo '127.0.0.1'):$P2P_PORT"
seeds = "$BOOTSTRAP_PEERS"
persistent_peers = ""
max_num_inbound_peers = 40
max_num_outbound_peers = 32
handshake_timeout = "20s"
dial_timeout = "3s"

[rpc]
laddr = "tcp://127.0.0.1:$RPC_PORT"
cors_allowed_origins = []
cors_allowed_methods = ["HEAD", "GET", "POST"]

[grpc]
laddr = "0.0.0.0:$GRPC_PORT"

[consensus]
timeout_propose = "3s"
timeout_propose_delta = "500ms"
timeout_prevote = "1s"
timeout_prevote_delta = "500ms"
timeout_precommit = "1s"
timeout_precommit_delta = "500ms"
timeout_commit = "1s"

[mempool]
version = "v1"
size = 5000
max_txs_bytes = 1073741824

[instrumentation]
prometheus = true
prometheus_listen_addr = ":26660"
EOF

  log_success "Configuration generated: $CONFIG_DIR/config.toml"

  # Save configuration to state file
  cat > "$MERITIUM_HOME/.validator-config" <<EOF
VALIDATOR_NAME=$VALIDATOR_NAME
MONIKER=$MONIKER
STAKE_AMOUNT=$STAKE_AMOUNT
P2P_PORT=$P2P_PORT
RPC_PORT=$RPC_PORT
GRPC_PORT=$GRPC_PORT
NODE_ID=$NODE_ID
VALIDATOR_ADDR=$(cat "$MERITIUM_HOME/keys/validator_addr.txt")
EOF
}

################################################################################
# PHASE 6: GENESIS & PEER BOOTSTRAP
################################################################################

phase_6_genesis() {
  log_info "===== PHASE 6: Genesis Download & Peer Bootstrap ====="

  CONFIG_DIR="$MERITIUM_HOME/config"
  GENESIS_PATH="$CONFIG_DIR/genesis.json"

  # Download genesis
  log_info "Downloading genesis file from $GENESIS_URL..."

  if ! curl -fsSL -o "$GENESIS_PATH.tmp" "$GENESIS_URL"; then
    log_error "Failed to download genesis file"
    exit 1
  fi

  # Verify checksum if provided
  if [[ -n "$GENESIS_CHECKSUM" ]]; then
    ACTUAL_CHECKSUM=$(sha256sum "$GENESIS_PATH.tmp" | awk '{print $1}')
    if [[ "$ACTUAL_CHECKSUM" != "$GENESIS_CHECKSUM" ]]; then
      log_error "Genesis checksum mismatch. Expected: $GENESIS_CHECKSUM, Got: $ACTUAL_CHECKSUM"
      rm -f "$GENESIS_PATH.tmp"
      exit 1
    fi
    log_success "Genesis file verified (checksum OK)"
  fi

  # Validate JSON
  if ! jq empty "$GENESIS_PATH.tmp" 2>/dev/null; then
    log_error "Genesis file is not valid JSON"
    rm -f "$GENESIS_PATH.tmp"
    exit 1
  fi

  mv "$GENESIS_PATH.tmp" "$GENESIS_PATH"
  log_success "Genesis file downloaded and validated"

  # Extract initial height
  INITIAL_HEIGHT=$(jq '.initial_height' "$GENESIS_PATH")
  log_info "Genesis initial height: $INITIAL_HEIGHT"
}

################################################################################
# PHASE 7: STAKE DEPOSIT TRANSACTION
################################################################################

phase_7_stake_deposit() {
  log_info "===== PHASE 7: Stake Deposit Transaction ====="

  # Validate stake amount
  if (( $(echo "$STAKE_AMOUNT < $MIN_STAKE_AMOUNT" | bc -l) )); then
    log_error "Stake amount ($STAKE_AMOUNT MTC) below minimum ($MIN_STAKE_AMOUNT MTC)"
    exit 1
  fi

  VALIDATOR_ADDR=$(cat "$MERITIUM_HOME/keys/validator_addr.txt")

  log_info "Stake Information:"
  log_info "  Validator Address: $VALIDATOR_ADDR"
  log_info "  Stake Amount: $STAKE_AMOUNT MTC"

  # Determine tier
  if [[ $STAKE_AMOUNT -ge 15000 ]]; then
    TIER="4 (Elite)"
  elif [[ $STAKE_AMOUNT -ge 5000 ]]; then
    TIER="3 (Expert)"
  elif [[ $STAKE_AMOUNT -ge 2000 ]]; then
    TIER="2 (Advanced)"
  else
    TIER="1 (Basic)"
  fi
  log_info "  Tier: $TIER"

  log_warn "Manual action required: Transfer $STAKE_AMOUNT MTC to validator address:"
  log_warn "  $VALIDATOR_ADDR"
  log_warn "  Or use: meritium tx stake-deposit --address $VALIDATOR_ADDR --amount $STAKE_AMOUNT"

  # Wait for stake deposit (with timeout)
  log_info "Waiting for stake deposit (timeout: 300s)..."

  for ((i=0; i<30; i++)); do
    BALANCE=$(meritium query balance "$VALIDATOR_ADDR" 2>/dev/null || echo "0")

    if (( $(echo "$BALANCE >= $STAKE_AMOUNT" | bc -l) )); then
      log_success "Stake deposit confirmed! Balance: $BALANCE MTC"
      return 0
    fi

    log_info "Waiting... ($((i+1))/30, Balance: $BALANCE MTC)"
    sleep 10
  done

  log_warn "Stake deposit timeout. Validator will not be active until stake is transferred."
}

################################################################################
# PHASE 8: HEALTH CHECK & REGISTRATION
################################################################################

phase_8_health_check() {
  log_info "===== PHASE 8: Health Check & Registration ====="

  CONFIG_DIR="$MERITIUM_HOME/config"

  # Create systemd service file
  log_info "Creating systemd service file..."

  cat > "$SYSTEMD_DIR/$MERITIUM_SERVICE.service" <<EOF
[Unit]
Description=Meritium Validator Node
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=$MERITIUM_USER
WorkingDirectory=$MERITIUM_HOME
ExecStart=/usr/local/bin/meritium start \
  --home=$MERITIUM_HOME \
  --moniker=$MONIKER \
  --chain-id=$MERITIUM_CHAIN_ID
Restart=on-failure
RestartSec=5s
StandardOutput=journal
StandardError=journal
SyslogIdentifier=meritium

# Resource limits
LimitNOFILE=65536
LimitNPROC=4096
MemoryMax=8G

[Install]
WantedBy=multi-user.target
EOF

  chmod 644 "$SYSTEMD_DIR/$MERITIUM_SERVICE.service"
  systemctl daemon-reload

  # Create meritium user if not exists
  if ! id "$MERITIUM_USER" &>/dev/null; then
    useradd -r -s /bin/false "$MERITIUM_USER"
    log_success "Created service user: $MERITIUM_USER"
  fi

  # Fix permissions
  chown -R "$MERITIUM_USER:$MERITIUM_USER" "$MERITIUM_HOME" "$LOG_DIR"

  log_success "Systemd service created: $MERITIUM_SERVICE"
}

################################################################################
# PHASE 9: STARTUP & REGISTRATION
################################################################################

phase_9_startup() {
  log_info "===== PHASE 9: Validator Startup ====="

  log_info "Starting validator service..."

  systemctl enable "$MERITIUM_SERVICE"
  systemctl start "$MERITIUM_SERVICE"

  # Wait for service to stabilize
  sleep 5

  if systemctl is-active --quiet "$MERITIUM_SERVICE"; then
    log_success "Validator service started successfully"
  else
    log_error "Validator service failed to start"
    systemctl status "$MERITIUM_SERVICE"
    exit 1
  fi

  # Check RPC connectivity
  log_info "Checking RPC endpoint..."

  CONFIG_FILE="$MERITIUM_HOME/.validator-config"
  if [[ -f "$CONFIG_FILE" ]]; then
    source "$CONFIG_FILE"

    for ((i=0; i<20; i++)); do
      if curl -s "http://localhost:$RPC_PORT/status" &>/dev/null; then
        log_success "RPC endpoint healthy at http://localhost:$RPC_PORT"
        break
      fi
      log_info "RPC startup in progress... ($((i+1))/20)"
      sleep 3
    done
  fi
}

################################################################################
# MAIN EXECUTION
################################################################################

main() {
  log_info "Meritium Validator Onboarding Script"
  log_info "Chain ID: $MERITIUM_CHAIN_ID"
  log_info "Log: $LOG_FILE"

  check_root

  # Parse command line arguments
  while [[ $# -gt 0 ]]; do
    case $1 in
      --validator-name) VALIDATOR_NAME="$2"; MONIKER="$2"; shift 2 ;;
      --stake-amount) STAKE_AMOUNT="$2"; shift 2 ;;
      --help) show_help; exit 0 ;;
      *) log_error "Unknown option: $1"; show_help; exit 1 ;;
    esac
  done

  phase_1_prerequisites
  phase_2_docker
  phase_3_binary
  phase_4_key_generation
  phase_5_config
  phase_6_genesis
  phase_7_stake_deposit
  phase_8_health_check
  phase_9_startup

  log_success "===== Validator Onboarding Complete ====="
  log_info "Configuration saved to: $MERITIUM_HOME/.validator-config"
  log_info "Service: systemctl status $MERITIUM_SERVICE"
  log_info "Logs: journalctl -u $MERITIUM_SERVICE -f"
}

show_help() {
  cat <<EOF
Usage: $0 [OPTIONS]

Options:
  --validator-name NAME   Validator moniker/name (default: Meritium-Validator-\$(hostname))
  --stake-amount AMOUNT   MTC stake amount (default: 2000, min: 500)
  --help                  Show this help message

Environment Variables:
  GENESIS_URL             URL to genesis.json (default: https://releases.meritium.io/genesis-mainnet.json)
  GENESIS_CHECKSUM        SHA256 checksum for genesis verification
  BOOTSTRAP_PEERS         Bootstrap peer addresses (comma-separated)
  MERITIUM_HOME           Home directory (default: \$HOME/.meritium)

Examples:
  # Basic setup with default stake (2000 MTC)
  sudo ./validator-onboard.sh --validator-name "My-Validator"

  # High-tier validator with 5000 MTC stake
  sudo ./validator-onboard.sh --validator-name "Elite-Validator" --stake-amount 5000

EOF
}

main "$@"
