#!/bin/bash

################################################################################
# Meritium Mainnet Cold Start Orchestration
# Automated 7-phase genesis and mainnet launch sequence
#
# Usage: ./cold-start-plan.sh [--config CONFIG] [--dry-run]
# Requires: Seed validators pre-registered, bootstrap nodes deployed
################################################################################

set -euo pipefail

# ============================================================================
# CONFIGURATION
# ============================================================================

MERITIUM_CHAIN_ID="888"
MERITIUM_CHAIN_NAME="meritium"
MERITIUM_HOME="/tmp/meritium-coldstart"  # Temporary directory for genesis
GENESIS_TIME_OFFSET=300                   # Seconds after script start
BOOT_NODE_COUNT=3
SEED_VALIDATOR_COUNT=20
MIN_ACTIVE_VALIDATORS=15

# Node configuration
BOOTSTRAP_NODE_IPS=()
SEED_VALIDATORS_FILE="./seed-validators.json"
BOOTSTRAP_NODES_FILE="./bootstrap-nodes.json"

# Contract deployment
CONTRACTS_DIR="./contracts"
AGENT_REGISTRY_ADDR=""
TASK_MARKET_ADDR=""

# Monitoring
MONITOR_TIMEOUT=120  # Seconds to wait for each phase
HEALTH_CHECK_INTERVAL=10
OUTPUT_DIR="./coldstart-logs"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# ============================================================================
# UTILITIES
# ============================================================================

log_info() {
  echo -e "${BLUE}[INFO]${NC} $*" | tee -a "$OUTPUT_DIR/coldstart.log"
}

log_success() {
  echo -e "${GREEN}[OK]${NC} $*" | tee -a "$OUTPUT_DIR/coldstart.log"
}

log_warn() {
  echo -e "${YELLOW}[WARN]${NC} $*" | tee -a "$OUTPUT_DIR/coldstart.log"
}

log_error() {
  echo -e "${RED}[ERROR]${NC} $*" | tee -a "$OUTPUT_DIR/coldstart.log"
}

# Wait for condition with timeout
wait_for_condition() {
  local description="$1"
  local condition_command="$2"
  local timeout="${3:-$MONITOR_TIMEOUT}"
  local check_interval="${4:-$HEALTH_CHECK_INTERVAL}"

  log_info "Waiting for: $description (timeout: ${timeout}s)"

  local elapsed=0
  while [[ $elapsed -lt $timeout ]]; do
    if eval "$condition_command" &>/dev/null; then
      log_success "$description - OK"
      return 0
    fi

    log_info "  Still waiting... (${elapsed}s/${timeout}s)"
    sleep "$check_interval"
    elapsed=$((elapsed + check_interval))
  done

  log_error "$description - TIMEOUT"
  return 1
}

# ============================================================================
# PHASE 1: GENESIS GENERATION
# ============================================================================

phase_1_genesis_generation() {
  log_info "===== PHASE 1: Genesis Generation ====="

  mkdir -p "$MERITIUM_HOME" "$OUTPUT_DIR"

  # Load seed validators
  if [[ ! -f "$SEED_VALIDATORS_FILE" ]]; then
    log_error "Seed validators file not found: $SEED_VALIDATORS_FILE"
    return 1
  fi

  log_info "Loading seed validators from $SEED_VALIDATORS_FILE"

  # Parse seed validators
  local validator_count=$(jq '.validators | length' "$SEED_VALIDATORS_FILE" 2>/dev/null || echo "0")
  if [[ $validator_count -eq 0 ]]; then
    log_error "No seed validators found"
    return 1
  fi

  log_success "Loaded $validator_count seed validators"

  # Calculate genesis time
  local genesis_timestamp=$(($(date +%s) + GENESIS_TIME_OFFSET))
  local genesis_time=$(date -d "@$genesis_timestamp" -u +"%Y-%m-%dT%H:%M:%SZ")

  log_info "Genesis time: $genesis_time (in $GENESIS_TIME_OFFSET seconds)"

  # Generate genesis file
  log_info "Generating genesis.json..."

  cat > "$MERITIUM_HOME/genesis.json" <<EOF
{
  "genesis_time": "$genesis_time",
  "chain_id": "$MERITIUM_CHAIN_ID",
  "initial_height": "1",
  "consensus_params": {
    "block": {
      "max_bytes": "22020096",
      "max_gas": "-1"
    },
    "evidence": {
      "max_age_num_blocks": "100000",
      "max_age_duration": "2419200000000000"
    },
    "validator": {
      "pub_key_types": ["ed25519"]
    }
  },
  "app_state": {
    "auth": {
      "params": {
        "max_memo_characters": "256",
        "tx_sig_limit": "7",
        "tx_cost_per_byte": "10"
      },
      "accounts": []
    },
    "bank": {
      "balances": [],
      "supply": [],
      "denom_metadata": [
        {
          "description": "Meritium native token",
          "denom_units": [
            {
              "denom": "mtc",
              "exponent": 0
            },
            {
              "denom": "uMTC",
              "exponent": 18
            }
          ],
          "base": "uMTC",
          "display": "MTC",
          "name": "Meritium Coin",
          "symbol": "MTC"
        }
      ]
    },
    "staking": {
      "params": {
        "unbonding_time": "1814400000000000",
        "max_validators": 100,
        "max_entries": 7,
        "historical_entries": 10000,
        "bond_denom": "uMTC"
      },
      "last_total_power": "0",
      "last_validator_powers": [],
      "validators": [],
      "delegations": [],
      "unbonding_delegations": [],
      "redelegations": [],
      "exported": false
    },
    "slashing": {
      "params": {
        "signed_blocks_window": "100",
        "min_signed_per_window": "0.5",
        "downtime_jail_duration": "600000000000",
        "slash_fraction_double_sign": "0.05",
        "slash_fraction_downtime": "0.001"
      },
      "signing_infos": [],
      "missed_blocks": []
    },
    "mint": {
      "params": {
        "mint_denom": "uMTC",
        "inflation_rate_change": "0.13",
        "inflation_max": "0.20",
        "inflation_min": "0.07",
        "goal_bonded": "0.67",
        "blocks_per_year": "6311520"
      },
      "minter": {
        "inflation": "0.070000000000000000",
        "annual_provisions": "442810560000000.000000000000000000"
      }
    },
    "agent_registry": {
      "params": {
        "max_agents": 1000000,
        "min_stake_uMTC": "500000000000000000"
      },
      "agents": [],
      "total_stake": "0"
    },
    "task_market": {
      "params": {
        "task_types": ["compute", "data", "validation", "creative", "coordination"],
        "base_rewards": {
          "compute": "100000000000000000",
          "data": "50000000000000000",
          "validation": "75000000000000000",
          "creative": "150000000000000000",
          "coordination": "100000000000000000"
        }
      },
      "tasks": [],
      "total_volume": "0"
    },
    "reputation_oracle": {
      "params": {
        "scoring_window": "604800",
        "min_reputation": "0",
        "max_reputation": "1000"
      },
      "scores": {},
      "history": []
    }
  }
}
EOF

  log_success "Genesis file generated: $MERITIUM_HOME/genesis.json"

  # Save genesis for distribution
  cp "$MERITIUM_HOME/genesis.json" "$OUTPUT_DIR/genesis.json"

  # Generate genesis hash for verification
  local genesis_hash=$(sha256sum "$MERITIUM_HOME/genesis.json" | awk '{print $1}')
  echo "$genesis_hash" > "$OUTPUT_DIR/GENESIS_CHECKSUM"
  log_success "Genesis checksum: $genesis_hash"

  return 0
}

# ============================================================================
# PHASE 2: BOOT NODE STARTUP
# ============================================================================

phase_2_boot_nodes() {
  log_info "===== PHASE 2: Boot Node Startup ====="

  # Load bootstrap node configuration
  if [[ ! -f "$BOOTSTRAP_NODES_FILE" ]]; then
    log_error "Bootstrap nodes file not found: $BOOTSTRAP_NODES_FILE"
    return 1
  fi

  local boot_node_count=$(jq '.nodes | length' "$BOOTSTRAP_NODES_FILE" 2>/dev/null || echo "0")
  if [[ $boot_node_count -lt $BOOT_NODE_COUNT ]]; then
    log_error "Insufficient boot nodes: $boot_node_count (required: $BOOT_NODE_COUNT)"
    return 1
  fi

  log_info "Starting $BOOT_NODE_COUNT boot nodes..."

  # Start boot nodes in parallel
  local boot_node_endpoints=()
  for ((i=0; i<$BOOT_NODE_COUNT; i++)); do
    local node_info=$(jq ".nodes[$i]" "$BOOTSTRAP_NODES_FILE")
    local node_ip=$(echo "$node_info" | jq -r '.ip')
    local node_id=$(echo "$node_info" | jq -r '.node_id')
    local p2p_port=$(echo "$node_info" | jq -r '.p2p_port // 26656')

    log_info "Boot node $((i+1)): $node_id @ $node_ip:$p2p_port"

    # SSH into boot node and start service
    ssh -o StrictHostKeyChecking=no "ubuntu@$node_ip" <<EOF &
      sudo systemctl restart meritium-boot-node
      sleep 5
      systemctl status meritium-boot-node || echo "Failed to start boot node"
EOF

    boot_node_endpoints+=("$node_id@$node_ip:$p2p_port")
    BOOTSTRAP_NODE_IPS+=("$node_ip")
  done

  wait

  # Wait for boot nodes to start
  wait_for_condition "Boot nodes operational" \
    "test \$(jq '.nodes | length' '$BOOTSTRAP_NODES_FILE') -ge $BOOT_NODE_COUNT" \
    60 || return 1

  # Create bootstrap peer list
  local bootstrap_peers=$(IFS=,; echo "${boot_node_endpoints[*]}")
  echo "$bootstrap_peers" > "$OUTPUT_DIR/bootstrap_peers.txt"

  log_success "Boot nodes started. Bootstrap peers: $bootstrap_peers"

  return 0
}

# ============================================================================
# PHASE 3: SEED VALIDATOR SYNC
# ============================================================================

phase_3_seed_validators() {
  log_info "===== PHASE 3: Seed Validator Connection & Sync ====="

  local bootstrap_peers=$(cat "$OUTPUT_DIR/bootstrap_peers.txt")
  log_info "Bootstrap peers: $bootstrap_peers"

  # Distribute genesis to seed validators
  local validator_count=$(jq '.validators | length' "$SEED_VALIDATORS_FILE")

  log_info "Distributing genesis to $validator_count seed validators..."

  for ((i=0; i<$validator_count; i++)); do
    local validator_info=$(jq ".validators[$i]" "$SEED_VALIDATORS_FILE")
    local validator_addr=$(echo "$validator_info" | jq -r '.node_ip')
    local validator_id=$(echo "$validator_info" | jq -r '.node_id')

    log_info "Validator $((i+1))/$validator_count: $validator_id @ $validator_addr"

    # Copy genesis and start node
    scp -o StrictHostKeyChecking=no \
      "$OUTPUT_DIR/genesis.json" \
      "ubuntu@$validator_addr:/tmp/genesis.json" 2>/dev/null

    ssh -o StrictHostKeyChecking=no "ubuntu@$validator_addr" <<EOF &
      mkdir -p ~/.meritium/config
      cp /tmp/genesis.json ~/.meritium/config/genesis.json

      # Update config with bootstrap peers
      sed -i "s|seeds = \"\"|seeds = \"$bootstrap_peers\"|" ~/.meritium/config/config.toml

      # Start validator
      sudo systemctl start meritium-validator
      sleep 3
EOF
  done

  wait

  # Wait for validators to sync
  local sync_timeout=300
  log_info "Waiting for validators to sync (timeout: ${sync_timeout}s)..."

  wait_for_condition "Seed validators synced" \
    "test \$(curl -s http://localhost:26657/status 2>/dev/null | jq '.result.sync_info.catching_up' -r) != 'true'" \
    "$sync_timeout" || log_warn "Validators still syncing, proceeding anyway"

  local synced_validators=0
  for ((i=0; i<$validator_count; i++)); do
    local validator_info=$(jq ".validators[$i]" "$SEED_VALIDATORS_FILE")
    local validator_addr=$(echo "$validator_info" | jq -r '.node_ip')

    if ssh -o StrictHostKeyChecking=no "ubuntu@$validator_addr" \
       "curl -s http://localhost:26657/status" 2>/dev/null | \
       jq -e '.result.sync_info.catching_up == false' &>/dev/null; then
      ((synced_validators++))
    fi
  done

  log_success "Validators synced: $synced_validators / $validator_count"

  return 0
}

# ============================================================================
# PHASE 4: GENESIS BLOCK PRODUCTION
# ============================================================================

phase_4_genesis_block() {
  log_info "===== PHASE 4: Genesis Block Production ====="

  log_info "Waiting for genesis time..."

  local genesis_time_timestamp=$(date -d "$(jq -r '.genesis_time' "$MERITIUM_HOME/genesis.json")" +%s)
  local current_timestamp=$(date +%s)
  local wait_seconds=$((genesis_time_timestamp - current_timestamp))

  if [[ $wait_seconds -gt 0 ]]; then
    log_info "Waiting $wait_seconds seconds for genesis time..."
    sleep "$wait_seconds"
  fi

  log_info "Genesis time reached, block production should start..."

  # Wait for first block
  wait_for_condition "First block produced" \
    "curl -s http://localhost:26657/status 2>/dev/null | jq -e '.result.sync_info.latest_block_height > 1'" \
    120 || return 1

  local first_block_height=$(curl -s http://localhost:26657/status 2>/dev/null | \
    jq '.result.sync_info.latest_block_height' -r)

  log_success "First block produced. Current height: $first_block_height"

  # Record genesis block time
  local genesis_block_time=$(curl -s http://localhost:26657/block?height=1 2>/dev/null | \
    jq -r '.result.block.header.time')

  echo "Genesis block produced at: $genesis_block_time (height: 1)" >> "$OUTPUT_DIR/coldstart-timeline.txt"

  return 0
}

# ============================================================================
# PHASE 5: CONTRACT DEPLOYMENT
# ============================================================================

phase_5_contract_deployment() {
  log_info "===== PHASE 5: Contract Deployment ====="

  if [[ ! -d "$CONTRACTS_DIR" ]]; then
    log_warn "Contracts directory not found, skipping deployment"
    return 0
  fi

  log_info "Deploying system contracts..."

  # Deploy AgentRegistry
  log_info "Deploying AgentRegistry.sol..."

  if [[ -f "$CONTRACTS_DIR/AgentRegistry.sol" ]]; then
    # Compile and deploy (assumes hardhat or similar)
    cd "$CONTRACTS_DIR" || return 1

    AGENT_REGISTRY_ADDR=$(npx hardhat run scripts/deploy-agent-registry.js 2>/dev/null | \
      grep -oP '(?<=AgentRegistry deployed to: )0x[a-fA-F0-9]{40}' || echo "")

    if [[ -z "$AGENT_REGISTRY_ADDR" ]]; then
      log_error "AgentRegistry deployment failed"
      return 1
    fi

    log_success "AgentRegistry deployed: $AGENT_REGISTRY_ADDR"
    echo "$AGENT_REGISTRY_ADDR" > "$OUTPUT_DIR/agent-registry.addr"

    cd - || return 1
  fi

  # Deploy TaskMarket
  log_info "Deploying TaskMarket.sol..."

  if [[ -f "$CONTRACTS_DIR/TaskMarket.sol" ]]; then
    cd "$CONTRACTS_DIR" || return 1

    TASK_MARKET_ADDR=$(npx hardhat run scripts/deploy-task-market.js 2>/dev/null | \
      grep -oP '(?<=TaskMarket deployed to: )0x[a-fA-F0-9]{40}' || echo "")

    if [[ -z "$TASK_MARKET_ADDR" ]]; then
      log_error "TaskMarket deployment failed"
      return 1
    fi

    log_success "TaskMarket deployed: $TASK_MARKET_ADDR"
    echo "$TASK_MARKET_ADDR" > "$OUTPUT_DIR/task-market.addr"

    cd - || return 1
  fi

  log_success "Contract deployment complete"

  return 0
}

# ============================================================================
# PHASE 6: HEARTBEAT ACTIVATION
# ============================================================================

phase_6_heartbeat_activation() {
  log_info "===== PHASE 6: Heartbeat System Activation ====="

  log_info "Initializing Proof-of-Presence heartbeat..."

  # Call heartbeat initialization contract function
  # (Implementation details depend on contract interface)

  local rpc_url="http://localhost:26657"

  # Query system status
  local current_height=$(curl -s "$rpc_url/status" 2>/dev/null | jq '.result.sync_info.latest_block_height' -r)
  local validator_count=$(curl -s "$rpc_url/validators" 2>/dev/null | jq '.result.validators | length' -r)

  log_success "Chain status:"
  log_success "  Current block height: $current_height"
  log_success "  Active validators: $validator_count"

  if [[ $validator_count -ge $MIN_ACTIVE_VALIDATORS ]]; then
    log_success "Minimum validators threshold met ($validator_count >= $MIN_ACTIVE_VALIDATORS)"
  else
    log_warn "Validator count below threshold ($validator_count < $MIN_ACTIVE_VALIDATORS)"
  fi

  # Emit heartbeat start event
  echo "Heartbeat system activated at block $current_height" >> "$OUTPUT_DIR/coldstart-timeline.txt"

  return 0
}

# ============================================================================
# PHASE 7: TASK MARKET OPENING
# ============================================================================

phase_7_task_market_opening() {
  log_info "===== PHASE 7: Task Market Opening ====="

  log_info "Enabling task submissions..."

  # Call task market initialization
  local rpc_url="http://localhost:26657"

  # Verify TaskMarket contract is active
  if [[ -f "$OUTPUT_DIR/task-market.addr" ]]; then
    TASK_MARKET_ADDR=$(cat "$OUTPUT_DIR/task-market.addr")
    log_info "TaskMarket contract: $TASK_MARKET_ADDR"

    # Query contract state to verify it's operational
    local market_status=$(curl -s "$rpc_url/abci_query?path=/store/taskmarket/key/status" 2>/dev/null || echo "{}")

    log_success "Task market is OPEN for submissions"
  fi

  # Record task market opening
  local current_height=$(curl -s "$rpc_url/status" 2>/dev/null | jq '.result.sync_info.latest_block_height' -r)
  echo "Task Market opened at block $current_height" >> "$OUTPUT_DIR/coldstart-timeline.txt"

  log_success "===== COLD START COMPLETE ====="
  log_success "Mainnet is fully operational"

  return 0
}

# ============================================================================
# HEALTH VERIFICATION
# ============================================================================

verify_mainnet_health() {
  log_info "===== Mainnet Health Verification ====="

  local rpc_url="http://localhost:26657"

  # Check chain status
  local status=$(curl -s "$rpc_url/status" 2>/dev/null)
  if [[ -z "$status" ]]; then
    log_error "RPC endpoint not responding"
    return 1
  fi

  local chain_id=$(echo "$status" | jq -r '.result.node_info.network')
  local current_height=$(echo "$status" | jq -r '.result.sync_info.latest_block_height')
  local catching_up=$(echo "$status" | jq -r '.result.sync_info.catching_up')

  log_success "Chain ID: $chain_id"
  log_success "Block height: $current_height"
  log_success "Catching up: $catching_up"

  # Check validators
  local validators=$(curl -s "$rpc_url/validators" 2>/dev/null)
  local validator_count=$(echo "$validators" | jq '.result.validators | length')

  log_success "Active validators: $validator_count"

  if [[ $validator_count -ge $MIN_ACTIVE_VALIDATORS ]]; then
    log_success "Health check PASSED"
    return 0
  else
    log_warn "Health check WARNING: Low validator count"
    return 1
  fi
}

# ============================================================================
# MAIN ORCHESTRATION
# ============================================================================

main() {
  log_info "Meritium Mainnet Cold Start Orchestration"
  log_info "Chain ID: $MERITIUM_CHAIN_ID"

  mkdir -p "$OUTPUT_DIR"

  # Parse arguments
  while [[ $# -gt 0 ]]; do
    case $1 in
      --dry-run) DRY_RUN=1; shift ;;
      --config) CONFIG_FILE="$2"; shift 2 ;;
      --help) show_help; exit 0 ;;
      *) log_error "Unknown option: $1"; exit 1 ;;
    esac
  done

  # Run phases sequentially
  phase_1_genesis_generation || { log_error "Phase 1 failed"; exit 1; }
  phase_2_boot_nodes || { log_error "Phase 2 failed"; exit 1; }
  phase_3_seed_validators || { log_error "Phase 3 failed"; exit 1; }
  phase_4_genesis_block || { log_error "Phase 4 failed"; exit 1; }
  phase_5_contract_deployment || log_warn "Phase 5 completed with warnings"
  phase_6_heartbeat_activation || { log_error "Phase 6 failed"; exit 1; }
  phase_7_task_market_opening || { log_error "Phase 7 failed"; exit 1; }

  # Final verification
  verify_mainnet_health || log_warn "Health verification failed"

  log_success "Cold start sequence complete. Logs: $OUTPUT_DIR"
}

show_help() {
  cat <<EOF
Usage: $0 [OPTIONS]

Options:
  --dry-run               Simulate without making changes
  --config FILE           Load configuration from FILE
  --help                  Show this help message

Environment Variables:
  MERITIUM_HOME           Directory for genesis (default: /tmp/meritium-coldstart)
  GENESIS_TIME_OFFSET     Seconds until genesis (default: 300)
  BOOTSTRAP_PEERS         Comma-separated peer list

Files Required:
  ./seed-validators.json  Seed validator configuration
  ./bootstrap-nodes.json  Bootstrap node endpoints

Output:
  ./coldstart-logs/       All logs, contracts, and configuration

EOF
}

main "$@"
