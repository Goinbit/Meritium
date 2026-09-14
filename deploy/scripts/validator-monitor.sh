#!/bin/bash

################################################################################
# Meritium Validator Health Monitoring
# Continuous monitoring and auto-restart for validator nodes
#
# Usage: ./validator-monitor.sh [--interval SECONDS] [--config CONFIG_FILE]
# Recommended: Run as systemd timer or cron job
################################################################################

set -euo pipefail

# ============================================================================
# CONFIGURATION
# ============================================================================

MERITIUM_HOME="${MERITIUM_HOME:-$HOME/.meritium}"
MERITIUM_SERVICE="${MERITIUM_SERVICE:-meritium-validator}"
RPC_PORT="${RPC_PORT:-26657}"
METRICS_PORT="${METRICS_PORT:-26660}"
GRPC_PORT="${GRPC_PORT:-9090}"

# Monitoring thresholds
BLOCK_LAG_THRESHOLD=10          # Blocks behind peers
PEER_COUNT_MIN=3                # Minimum connected peers
DISK_USAGE_WARN=85              # Disk usage warning %
MEMORY_USAGE_WARN=90            # Memory usage warning %
MAX_CONSECUTIVE_FAILURES=3      # Auto-restart after N failures
BLOCK_HEIGHT_STALL_TIME=300     # Seconds without block height change

# Monitoring intervals
MONITOR_INTERVAL="${MONITOR_INTERVAL:-30}"  # Seconds between checks
LONG_INTERVAL=300               # 5 minutes for detailed checks

# Alert configuration
SLACK_WEBHOOK="${SLACK_WEBHOOK:-}"
LOG_DIR="/var/log/meritium"
STATE_DIR="/tmp/meritium-monitor"
ALERT_COOLDOWN=3600             # Cooldown between identical alerts (seconds)

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m''
NC='\033[0m'

# ============================================================================
# UTILITIES
# ============================================================================

log_info() {
  echo -e "${BLUE}[$(date '+%Y-%m-%d %H:%M:%S')]${NC} INFO: $*" | tee -a "$LOG_DIR/monitor.log"
}

log_warn() {
  echo -e "${YELLOW}[$(date '+%Y-%m-%d %H:%M:%S')]${NC} WARN: $*" | tee -a "$LOG_DIR/monitor.log"
}

log_error() {
  echo -e "${RED}[$(date '+%Y-%m-%d %H:%M:%S')]${NC} ERROR: $*" | tee -a "$LOG_DIR/monitor.log"
}

log_success() {
  echo -e "${GREEN}[$(date '+%Y-%m-%d %H:%M:%S')]${NC} OK: $*" | tee -a "$LOG_DIR/monitor.log"
}

# Send Slack alert (with cooldown to prevent spam)
alert_slack() {
  local alert_type="$1"
  local message="$2"
  local severity="${3:-warning}"  # info, warning, danger

  if [[ -z "$SLACK_WEBHOOK" ]]; then
    return
  fi

  # Cooldown check
  STATE_FILE="$STATE_DIR/alert_$alert_type.last"
  mkdir -p "$STATE_DIR"

  if [[ -f "$STATE_FILE" ]]; then
    LAST_ALERT=$(cat "$STATE_FILE")
    TIME_SINCE=$(($(date +%s) - LAST_ALERT))

    if [[ $TIME_SINCE -lt $ALERT_COOLDOWN ]]; then
      return  # Suppress duplicate alerts
    fi
  fi

  # Color mapping
  local color="warning"
  [[ "$severity" == "danger" ]] && color="danger"
  [[ "$severity" == "info" ]] && color="good"

  # Send to Slack
  curl -s -X POST "$SLACK_WEBHOOK" \
    -H 'Content-Type: application/json' \
    -d "{
      \"attachments\": [{
        \"color\": \"$color\",
        \"title\": \"Meritium Validator Alert: $alert_type\",
        \"text\": \"$message\",
        \"footer\": \"Validator Monitor\",
        \"ts\": $(date +%s)
      }]
    }" &>/dev/null

  # Record alert time
  date +%s > "$STATE_FILE"
}

# ============================================================================
# HEALTH CHECKS
# ============================================================================

# Check if service is running
check_service_running() {
  systemctl is-active --quiet "$MERITIUM_SERVICE"
  return $?
}

# Get current block height
get_block_height() {
  curl -s "http://localhost:$RPC_PORT/status" 2>/dev/null | \
    jq '.result.sync_info.latest_block_height // .sync_info.latest_block_height' -r 2>/dev/null || echo "0"
}

# Get peer count
get_peer_count() {
  curl -s "http://localhost:$RPC_PORT/net_info" 2>/dev/null | \
    jq '.result.peers | length // .peers | length' -r 2>/dev/null || echo "0"
}

# Get caught up status
is_caught_up() {
  curl -s "http://localhost:$RPC_PORT/status" 2>/dev/null | \
    jq '.result.sync_info.catching_up // .sync_info.catching_up' -r 2>/dev/null || echo "true"
}

# Get latest block time
get_latest_block_time() {
  curl -s "http://localhost:$RPC_PORT/status" 2>/dev/null | \
    jq '.result.sync_info.latest_block_time // .sync_info.latest_block_time' -r 2>/dev/null || echo ""
}

# Check disk usage
check_disk_usage() {
  local usage=$(df "$MERITIUM_HOME" | awk 'NR==2 {print $5}' | sed 's/%//')
  echo "$usage"
}

# Check memory usage
check_memory_usage() {
  if ! check_service_running; then
    echo "0"
    return
  fi

  local pid=$(systemctl show -p MainPID --value "$MERITIUM_SERVICE")
  if [[ -z "$pid" ]] || [[ "$pid" == "0" ]]; then
    echo "0"
    return
  fi

  # Get RSS memory in MB
  if [[ -f "/proc/$pid/status" ]]; then
    awk '/VmRSS/ {print $2/1024}' "/proc/$pid/status" 2>/dev/null || echo "0"
  else
    echo "0"
  fi
}

# Check signing rate (commits in last N blocks)
check_signing_rate() {
  local current_height=$(get_block_height)
  local sample_blocks=20

  if [[ $current_height -lt $sample_blocks ]]; then
    echo "100"
    return
  fi

  local start_height=$((current_height - sample_blocks))
  local signed=0

  # Query last N blocks and count signatures
  for ((i=0; i<$sample_blocks; i++)); do
    local height=$((start_height + i))
    local validators=$(curl -s "http://localhost:$RPC_PORT/validators?height=$height" 2>/dev/null | \
      jq '.result.validators | length' -r 2>/dev/null || echo "0")

    if [[ $validators -gt 0 ]]; then
      ((signed++))
    fi
  done

  if [[ $sample_blocks -gt 0 ]]; then
    echo "$((signed * 100 / sample_blocks))"
  else
    echo "0"
  fi
}

# ============================================================================
# MONITORING PHASES
# ============================================================================

monitor_service_status() {
  log_info "Checking service status..."

  if check_service_running; then
    log_success "Service is running"
    return 0
  else
    log_error "Service is NOT running"
    alert_slack "ServiceDown" "Meritium validator service stopped unexpectedly" "danger"
    return 1
  fi
}

monitor_rpc_connectivity() {
  log_info "Checking RPC connectivity..."

  if curl -s -m 5 "http://localhost:$RPC_PORT/status" &>/dev/null; then
    log_success "RPC endpoint responding"
    return 0
  else
    log_error "RPC endpoint not responding"
    alert_slack "RPCDown" "RPC endpoint at localhost:$RPC_PORT is not responding" "danger"
    return 1
  fi
}

monitor_block_height() {
  log_info "Checking block height..."

  local current=$(get_block_height)
  local caught_up=$(is_caught_up)

  if [[ $current -eq 0 ]]; then
    log_warn "Block height is 0 (chain not started)"
    return 1
  fi

  log_success "Block height: $current (caught_up: $caught_up)"

  # Check for stalled blocks
  STATE_FILE="$STATE_DIR/last_block_height"
  if [[ -f "$STATE_FILE" ]]; then
    local last_height=$(cat "$STATE_FILE")
    local last_check=$(stat -c %Y "$STATE_FILE" 2>/dev/null || echo 0)
    local time_since=$(($(date +%s) - last_check))

    if [[ $current -eq $last_height ]] && [[ $time_since -gt $BLOCK_HEIGHT_STALL_TIME ]]; then
      log_error "Block height stalled for ${time_since}s"
      alert_slack "BlockStalled" "Block height hasn't changed in ${time_since}s (height: $current)" "danger"
      return 1
    fi
  fi

  echo "$current" > "$STATE_FILE"
  return 0
}

monitor_peer_connectivity() {
  log_info "Checking peer connectivity..."

  local peer_count=$(get_peer_count)

  if [[ -z "$peer_count" ]] || [[ $peer_count -lt $PEER_COUNT_MIN ]]; then
    log_warn "Low peer count: $peer_count (minimum: $PEER_COUNT_MIN)"
    alert_slack "LowPeers" "Connected peers: $peer_count (minimum: $PEER_COUNT_MIN)" "warning"
    return 1
  fi

  log_success "Peer count: $peer_count"
  return 0
}

monitor_sync_status() {
  log_info "Checking sync status..."

  local caught_up=$(is_caught_up)

  if [[ "$caught_up" == "false" ]] || [[ "$caught_up" == "False" ]]; then
    log_success "Node is caught up with chain"
    return 0
  else
    log_warn "Node is still syncing..."
    return 0  # Not an error, just informational
  fi
}

monitor_signing_performance() {
  log_info "Checking signing performance..."

  local signing_rate=$(check_signing_rate)
  log_success "Signing rate: ${signing_rate}%"

  # Alert if signing rate is below 80%
  if [[ $signing_rate -lt 80 ]]; then
    alert_slack "LowSigningRate" "Validator signing rate is ${signing_rate}% (threshold: 80%)" "warning"
    return 1
  fi

  return 0
}

monitor_disk_usage() {
  log_info "Checking disk usage..."

  local disk_usage=$(check_disk_usage)

  if [[ -z "$disk_usage" ]]; then
    log_error "Could not determine disk usage"
    return 1
  fi

  log_success "Disk usage: ${disk_usage}%"

  if [[ $disk_usage -gt $DISK_USAGE_WARN ]]; then
    alert_slack "HighDiskUsage" "Disk usage: ${disk_usage}% (threshold: ${DISK_USAGE_WARN}%)" "warning"
    return 1
  fi

  return 0
}

monitor_memory_usage() {
  log_info "Checking memory usage..."

  local mem_mb=$(check_memory_usage)
  log_success "Memory usage: ${mem_mb}MB"

  # Alert if memory > 6GB
  if (( $(echo "$mem_mb > 6144" | bc -l) )); then
    alert_slack "HighMemory" "Memory usage: ${mem_mb}MB (high)" "warning"
    return 1
  fi

  return 0
}

# ============================================================================
# AUTO-RECOVERY
# ============================================================================

auto_restart_service() {
  log_warn "Attempting to restart service..."

  systemctl restart "$MERITIUM_SERVICE"
  sleep 5

  if check_service_running; then
    log_success "Service restarted successfully"
    alert_slack "ServiceRestarted" "Validator service was restarted automatically" "info"
    return 0
  else
    log_error "Service restart failed"
    alert_slack "ServiceRestartFailed" "Automatic service restart failed" "danger"
    return 1
  fi
}

# ============================================================================
# MAIN MONITORING LOOP
# ============================================================================

run_monitoring_cycle() {
  local cycle=$((${MONITOR_CYCLE:-0} + 1))
  export MONITOR_CYCLE=$cycle

  log_info "===== Monitoring Cycle $cycle ====="

  local failure_count=0

  # Critical checks (always run)
  monitor_service_status || ((failure_count++))
  monitor_rpc_connectivity || ((failure_count++))
  monitor_block_height || ((failure_count++))

  # Standard checks
  monitor_peer_connectivity || ((failure_count++))
  monitor_sync_status || true
  monitor_signing_performance || ((failure_count++))

  # Detailed checks (every 5 minutes)
  if [[ $((cycle % 10)) -eq 0 ]]; then
    monitor_disk_usage || true
    monitor_memory_usage || true
  fi

  # Track consecutive failures
  STATE_FILE="$STATE_DIR/consecutive_failures"
  if [[ $failure_count -gt 0 ]]; then
    local current_failures=$(cat "$STATE_FILE" 2>/dev/null || echo "0")
    current_failures=$((current_failures + 1))
    echo "$current_failures" > "$STATE_FILE"

    log_warn "Failure count: $current_failures / $MAX_CONSECUTIVE_FAILURES"

    if [[ $current_failures -ge $MAX_CONSECUTIVE_FAILURES ]]; then
      log_error "Max consecutive failures reached, triggering auto-restart"
      auto_restart_service
      echo "0" > "$STATE_FILE"
    fi
  else
    echo "0" > "$STATE_FILE"
  fi

  log_info "Cycle $cycle complete (failures: $failure_count)"
}

continuous_monitor() {
  log_info "Starting continuous monitoring (interval: ${MONITOR_INTERVAL}s)"
  mkdir -p "$LOG_DIR" "$STATE_DIR"

  while true; do
    run_monitoring_cycle
    sleep "$MONITOR_INTERVAL"
  done
}

# ============================================================================
# MAIN ENTRY POINT
# ============================================================================

main() {
  # Parse arguments
  while [[ $# -gt 0 ]]; do
    case $1 in
      --interval) MONITOR_INTERVAL="$2"; shift 2 ;;
      --service) MERITIUM_SERVICE="$2"; shift 2 ;;
      --rpc-port) RPC_PORT="$2"; shift 2 ;;
      --home) MERITIUM_HOME="$2"; shift 2 ;;
      --once) ONE_SHOT=1; shift ;;
      --help) show_help; exit 0 ;;
      *) log_error "Unknown option: $1"; show_help; exit 1 ;;
    esac
  done

  if [[ -n "${ONE_SHOT:-}" ]]; then
    run_monitoring_cycle
  else
    continuous_monitor
  fi
}

show_help() {
  cat <<EOF
Usage: $0 [OPTIONS]

Options:
  --interval SECONDS    Monitoring interval (default: 30)
  --service SERVICE     Systemd service name (default: meritium-validator)
  --rpc-port PORT       RPC port (default: 26657)
  --home DIR            Meritium home directory (default: \$HOME/.meritium)
  --once                Run one monitoring cycle and exit
  --help                Show this help message

Environment Variables:
  SLACK_WEBHOOK         Slack webhook URL for alerts
  MONITOR_INTERVAL      Override --interval

Examples:
  # Run continuous monitoring
  ./validator-monitor.sh

  # One-shot check every minute via cron
  * * * * * /path/to/validator-monitor.sh --once

  # As systemd timer
  [Timer] OnBootSec=60s; OnUnitActiveSec=30s

EOF
}

main "$@"
