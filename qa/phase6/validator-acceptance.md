# Meritium Validator Acceptance Test Procedures

**Document Date:** 2026-04-01
**Target Audience:** Seed Validators & Validator Operations
**Status:** Ready for Implementation

---

## Overview

This document outlines the procedures for validator node setup validation, key generation, staking workflow, and operational readiness verification. All 10 seed validators must complete these acceptance tests before mainnet launch.

**Estimated Time Per Validator:** 4-6 hours
**Prerequisites:**
- Hardware: 16-core CPU, 64 GB RAM, 2 TB NVMe SSD
- Network: 10 Gbps connection, public IP, open port 30303
- OS: Ubuntu 22.04 LTS
- Docker & systemd available

---

## Part 1: Minimum Hardware Requirements Verification

### Test 1.1: CPU Specification Check

**Objective:** Validate CPU meets minimum performance threshold

**Procedure:**

```bash
# Check CPU cores
nproc
# Expected output: >= 16

# Check CPU model and speed
lscpu | grep -E "Model name|CPU max MHz"
# Expected: 3.0+ GHz

# Run single-threaded performance test (30 seconds)
timeout 30 openssl speed sha256 > /tmp/cpu_bench.log 2>&1
tail -5 /tmp/cpu_bench.log
# Expected: > 100,000 ops per second

# Check thermal monitoring
sensors
# Note maximum temperature (should be < 80°C at idle)
```

**Pass Criteria:**
- ✅ 16+ cores detected
- ✅ CPU speed 3.0+ GHz
- ✅ SHA256 performance > 100K ops/s
- ✅ Idle temperature < 80°C

**Test Result:** [ ] PASS [ ] FAIL

---

### Test 1.2: Memory Specification Check

**Objective:** Validate RAM capacity and stability

**Procedure:**

```bash
# Check total memory
free -h
# Expected output: >= 64 GB

# Verify DDR4/DDR5 specifications
dmidecode -t memory | grep -E "Type|Speed|Size"

# Memory stability test (30 minutes, requires stress-ng)
# This is optional but recommended
sudo apt-get install -y stress-ng
stress-ng --vm 8 --vm-bytes 4G --timeout 30m --verbose

# Monitor memory during test
watch -n 1 'free -h | grep Mem'
```

**Pass Criteria:**
- ✅ 64+ GB total memory
- ✅ DDR4/DDR5 RAM (not DDR3)
- ✅ Memory stability test completes without errors
- ✅ No kernel OOM messages in dmesg

**Test Result:** [ ] PASS [ ] FAIL

---

### Test 1.3: Storage Specification Check

**Objective:** Validate SSD performance and capacity

**Procedure:**

```bash
# Check total SSD capacity
lsblk -d -h -o NAME,SIZE
# Expected: >= 2 TB NVMe drive

# Verify SSD type (should be NVMe)
lspci | grep -i nvme
# Expected: NVMe controller present

# Check write speed (create 10 GB test file)
fallocate -l 10G /tmp/test_write.bin
time dd if=/tmp/test_write.bin of=/dev/null bs=1M
# Expected write speed: > 500 MB/s read

# Check I/O operations per second (IOPS)
sudo fio --name=random-read --ioengine=libaio --iodepth=32 \
  --rw=randread --bs=4k --direct=1 --size=1G \
  --numjobs=4 --runtime=60 --group_reporting \
  --filename=/tmp/fio_test_file.bin

# Clean up
rm /tmp/test_write.bin /tmp/fio_test_file.bin
```

**Pass Criteria:**
- ✅ 2+ TB SSD capacity
- ✅ NVMe interface confirmed
- ✅ Read speed > 500 MB/s
- ✅ Random read IOPS > 50,000
- ✅ No I/O errors reported

**Test Result:** [ ] PASS [ ] FAIL

---

### Test 1.4: Network Interface Verification

**Objective:** Validate network connectivity and performance

**Procedure:**

```bash
# Check network interface
ip link show
# Expected: eth0 or similar at 10 Gbps (or 1 Gbps acceptable)

# Check speed
ethtool eth0 | grep Speed
# Expected: >= 1000Mb/s

# Verify public IP reachability
curl -s https://api.ipify.org
# Should return valid IPv4 address

# Check network bandwidth (requires iperf3 on remote host)
# Install iperf3
sudo apt-get install -y iperf3

# Example: Test bandwidth to another host
# (Run on two machines simultaneously)
# Machine 1 (server): iperf3 -s
# Machine 2 (client): iperf3 -c <server_ip> -t 30
# Expected: > 1 Gbps throughput

# Ping test to confirm low latency
ping -c 10 8.8.8.8 | grep "min/avg/max"
# Expected: latency < 50 ms to internet
```

**Pass Criteria:**
- ✅ Network interface operational
- ✅ Speed >= 1 Gbps (10 Gbps preferred)
- ✅ Public IP accessible
- ✅ Latency < 50 ms to internet
- ✅ Can reach other validators (< 5 ms internal)

**Test Result:** [ ] PASS [ ] FAIL

---

## Part 2: Node Installation & Bootup

### Test 2.1: Meritium Node Compilation

**Objective:** Build node from source successfully

**Procedure:**

```bash
# Clone Meritium repository
git clone https://github.com/meritium/meritium.git
cd meritium
git checkout mainnet-v1.0  # Latest stable tag

# Install Rust (if not already present)
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh
source $HOME/.cargo/env

# Verify Rust version (should be >= 1.75)
rustc --version

# Build validator node (this takes 10-20 minutes)
cargo build --release -p meritium-validator

# Verify binary exists
ls -lh target/release/meritium-validator
# Expected: > 100 MB executable

# Test binary runs
./target/release/meritium-validator --version
# Expected output: "meritium-validator 1.0.0-mainnet"
```

**Pass Criteria:**
- ✅ Compilation completes without errors
- ✅ Binary created (>100 MB)
- ✅ --version command works
- ✅ No runtime linking errors

**Test Result:** [ ] PASS [ ] FAIL

---

### Test 2.2: Genesis Block & Configuration

**Objective:** Verify genesis configuration and initialization

**Procedure:**

```bash
# Download genesis configuration
curl -o /tmp/genesis.json https://genesis.meritium.io/mainnet-v1.0-genesis.json

# Verify genesis hash
sha256sum /tmp/genesis.json
# Expected hash: abc123def456... (provided by chain team)

# Create config directory
mkdir -p ~/.meritium/validator
cp /tmp/genesis.json ~/.meritium/validator/

# Initialize validator state
./target/release/meritium-validator init-validator \
  --genesis ~/.meritium/validator/genesis.json \
  --data-dir ~/.meritium/validator/data

# Verify initialization
ls -la ~/.meritium/validator/data/
# Expected: database/, keystore/, and other state directories created
```

**Pass Criteria:**
- ✅ Genesis file downloaded and hash verified
- ✅ Initialization completes successfully
- ✅ State directories created
- ✅ No initialization errors

**Test Result:** [ ] PASS [ ] FAIL

---

### Test 2.3: Network Configuration

**Objective:** Validate P2P network setup

**Procedure:**

```bash
# Edit network configuration
cat > ~/.meritium/validator/config.toml << 'EOF'
[network]
listen_addr = "0.0.0.0:30303"
peer_port = 30303
bootnodes = [
  "enode://abc123@validator-1.meritium.io:30303",
  "enode://def456@validator-2.meritium.io:30303",
  "enode://ghi789@validator-3.meritium.io:30303"
]

[rpc]
http_addr = "127.0.0.1:8545"
http_port = 8545
ws_addr = "127.0.0.1:8546"
ws_port = 8546
EOF

# Verify configuration
cat ~/.meritium/validator/config.toml

# Test port availability
netstat -tuln | grep -E "30303|8545|8546"
# Expected: Ports not in use

# Check firewall rules (example for ufw)
sudo ufw status
# Expected: Rule allowing 30303/tcp and 8545/tcp
```

**Pass Criteria:**
- ✅ Configuration file created
- ✅ Ports 30303, 8545, 8546 available
- ✅ Firewall rules permit traffic
- ✅ Bootnode addresses valid

**Test Result:** [ ] PASS [ ] FAIL

---

## Part 3: Key Generation & Security

### Test 3.1: Private Key Generation (HSM Ceremony)

**Objective:** Securely generate validator signing key

**Procedure:**

**Note:** This procedure assumes a hardware security module (HSM) or air-gapped machine.

```bash
# Generate validator key using meritium-keygen tool
./target/release/meritium-keygen --algorithm secp256k1 \
  --output ~/.meritium/validator/keystore/validator.key \
  --hd-path "m/44'/60'/0'/0/0"

# Verify key generation
ls -la ~/.meritium/validator/keystore/
# Expected: validator.key file with restricted permissions (0600)

# Set correct permissions
chmod 600 ~/.meritium/validator/keystore/validator.key

# Generate public key from private key
./target/release/meritium-keygen public \
  --input ~/.meritium/validator/keystore/validator.key \
  --output ~/.meritium/validator/validator.pub

# Display public key (this will be registered on-chain)
cat ~/.meritium/validator/validator.pub
# Expected output: 0x abc123def456... (40 hex characters)

# Backup key to secure location (encrypted)
openssl enc -aes-256-cbc -in ~/.meritium/validator/keystore/validator.key \
  -out ~/.meritium/validator/keystore/validator.key.enc -S -P
# Note passphrase securely (write down or use password manager)

# Verify encrypted backup
file ~/.meritium/validator/keystore/validator.key.enc
# Expected: data file (encrypted)
```

**Pass Criteria:**
- ✅ Key file generated (secp256k1)
- ✅ File permissions 0600 (readable only by owner)
- ✅ Public key extracted successfully
- ✅ Encrypted backup created
- ✅ Key does not appear in shell history

**Test Result:** [ ] PASS [ ] FAIL

**Security Checklist:**
- [ ] Original private key backed up to secure storage (HSM/air-gapped machine)
- [ ] Encrypted copy stored with trusted party
- [ ] Passphrase recorded in secure password manager
- [ ] No key material left in temporary files
- [ ] Shell history cleared: `history -c`

---

### Test 3.2: Key Material Audit

**Objective:** Verify no sensitive keys in insecure locations

**Procedure:**

```bash
# Search for private keys in common locations
find ~ -type f -name "*key*" -o -name "*private*" | \
  grep -v ".meritium/validator/keystore" | \
  grep -v ".ssh" | \
  head -20

# Expected: No meritium keys found outside keystore

# Check shell history for sensitive data
history | grep -i "meritium\|key\|private" | head -20
# Expected: No private key material visible

# Clear shell history
cat /dev/null > ~/.bash_history
history -c

# Verify file permissions on keystore
ls -la ~/.meritium/validator/keystore/
# Expected: validator.key with permissions -rw------- (600)

# Verify SELinux/AppArmor context (if applicable)
ls -la -Z ~/.meritium/validator/keystore/validator.key 2>/dev/null || echo "SELinux not active"
```

**Pass Criteria:**
- ✅ No private keys found in insecure locations
- ✅ Shell history cleared of sensitive data
- ✅ Keystore file permissions 0600
- ✅ No unencrypted backups in standard locations

**Test Result:** [ ] PASS [ ] FAIL

---

## Part 4: Staking Workflow Validation

### Test 4.1: Staking Deposit

**Objective:** Verify validator can deposit stake and register on-chain

**Procedure:**

```bash
# Prerequisite: Validator needs 32 ETH (or equivalent MTC) staking deposit
# This is assumed to be held in the validator's master wallet

# Create staking transaction (using meritium-cli tool)
./target/release/meritium-cli staking deposit \
  --validator-key ~/.meritium/validator/validator.pub \
  --amount 32.0 \
  --gas-price 20gwei \
  --network mainnet \
  --output /tmp/staking-deposit-tx.json

# Review transaction
cat /tmp/staking-deposit-tx.json
# Expected output:
# {
#   "to": "0xStakingContractAddress",
#   "value": "32000000000000000000",  (32 ETH in wei)
#   "data": "0xabcd...",
#   "gasLimit": "150000"
# }

# Sign transaction with master wallet (external signer)
# For testing, use MetaMask or similar wallet
# Paste transaction data and sign

# Submit transaction
meritium-cli tx send /tmp/staking-deposit-tx.json \
  --private-key <MASTER_WALLET_KEY> \
  --network mainnet

# Expected output:
# Transaction hash: 0xabc123...
# Wait for 1 confirmation (30-60 seconds)

# Verify staking deposit on-chain
meritium-cli validator info \
  --validator-address <VALIDATOR_ADDRESS> \
  --network mainnet

# Expected output:
# {
#   "validator_address": "0xabc123...",
#   "staked_amount": "32000000000000000000",
#   "status": "pending_activation",
#   "activated_epoch": 1
# }
```

**Pass Criteria:**
- ✅ Staking deposit transaction created
- ✅ Transaction submitted successfully
- ✅ On-chain registration confirmed within 2 blocks
- ✅ Validator status shows "pending_activation"
- ✅ Staked amount matches deposit

**Test Result:** [ ] PASS [ ] FAIL

---

### Test 4.2: Validator Activation

**Objective:** Verify validator is activated and can participate in consensus

**Procedure:**

```bash
# Check activation status
meritium-cli validator info \
  --validator-address <VALIDATOR_ADDRESS> \
  --network testnet | grep status

# Expected progression:
# 1. pending_activation (0-10 blocks)
# 2. active (after 1 epoch ~100 blocks)

# Wait for activation (up to 5 minutes)
sleep 300

# Start validator node and wait for genesis
./target/release/meritium-validator run \
  --config ~/.meritium/validator/config.toml \
  --data-dir ~/.meritium/validator/data &

# Monitor validator logs
tail -f ~/.meritium/validator/logs/validator.log

# Expected log messages:
# "Validator activated in epoch 1"
# "Peer discovery: Found 9 peers"
# "Consensus committee assigned: slot 1"
# "Block 1 produced (validator: 0xabc123...)"

# Verify block production
meritium-cli blocks list \
  --network testnet \
  --limit 10 | grep -i <VALIDATOR_ADDRESS>

# Expected: At least 1-2 blocks produced by this validator in first 10 blocks
```

**Pass Criteria:**
- ✅ Validator status transitions to "active"
- ✅ Node starts and syncs with network
- ✅ Validator finds 9+ peers
- ✅ Validator assigned to consensus committee
- ✅ Validator produces at least 1 block within first 10 blocks
- ✅ No errors in validator logs

**Test Result:** [ ] PASS [ ] FAIL

---

## Part 5: Block Production Verification

### Test 5.1: Block Proposal & Attestation

**Objective:** Verify validator correctly produces blocks and attests to others' blocks

**Procedure:**

```bash
# Monitor validator for 2 epochs (~200 blocks, 6-8 minutes)
meritium-cli validator stats \
  --validator-address <VALIDATOR_ADDRESS> \
  --network testnet \
  --output /tmp/validator_stats.json

# Expected statistics:
# {
#   "total_blocks_proposed": 2,  (likely 2 blocks in 100 slots)
#   "total_blocks_attested": 95,  (attested to 95 other blocks)
#   "attestation_success_rate": 0.95,  (95% or higher)
#   "average_block_latency_ms": 450,  (less than 2 seconds)
#   "missed_slots": 0
# }

# Check block details
meritium-cli block <BLOCK_NUMBER> --network testnet

# Expected output (for block produced by this validator):
# {
#   "hash": "0xabc123...",
#   "proposer": <VALIDATOR_ADDRESS>,
#   "slot": 42,
#   "timestamp": 1649779200,
#   "transactions": 42,
#   "attestations": 87,
#   "state_root": "0xdef456..."
# }

# Verify attestation signing
meritium-cli attestations <VALIDATOR_ADDRESS> \
  --network testnet \
  --limit 10

# Expected: 8-10 attestations signed in last 10 slots
```

**Pass Criteria:**
- ✅ Validator produces blocks at expected rate (~2 per epoch)
- ✅ Attestation success rate >= 95%
- ✅ Block latency < 2 seconds
- ✅ No missed slots
- ✅ Attestations properly signed with validator key

**Test Result:** [ ] PASS [ ] FAIL

---

### Test 5.2: Consensus Participation

**Objective:** Verify validator participates in BFT consensus

**Procedure:**

```bash
# Monitor consensus view changes
meritium-cli consensus info --network testnet

# Expected output:
# {
#   "current_epoch": 10,
#   "current_slot": 1000,
#   "total_validators": 10,
#   "active_validators": 10,
#   "finalized_epoch": 8,
#   "justified_epoch": 9
# }

# Verify this validator in active set
meritium-cli validator set --epoch 10 --network testnet | \
  grep <VALIDATOR_ADDRESS>

# Expected: Validator appears in active set

# Check no view change proposals (indicates stable consensus)
meritium-cli consensus view-changes --network testnet | wc -l
# Expected: 0 (or minimal if network is unstable)

# Monitor peer opinions on finality
meritium-cli debug consensus-state --network testnet | \
  head -50

# Expected: Consistent finalized_epoch across peers
```

**Pass Criteria:**
- ✅ Validator in active set for current epoch
- ✅ No view change proposals needed (stable consensus)
- ✅ Finalized epochs consistent with peers
- ✅ Epoch progression normal (1 epoch per ~100 blocks)

**Test Result:** [ ] PASS [ ] FAIL

---

## Part 6: Slashing Condition Testing

### Test 6.1: Slashing Prevention

**Objective:** Verify validator does NOT trigger slashing conditions

**Procedure:**

```bash
# Monitor for slashing events
meritium-cli events slashing \
  --validator-address <VALIDATOR_ADDRESS> \
  --network testnet

# Expected output: No slashing events

# Run validator health check
./target/release/meritium-validator health \
  --config ~/.meritium/validator/config.toml

# Expected output:
# {
#   "status": "healthy",
#   "block_production": "normal",
#   "attestations": "normal",
#   "disk_usage": "5.2 GB",
#   "memory_usage": "8.1 GB",
#   "cpu_usage": "35%",
#   "network_peers": 9,
#   "chain_head": 1000,
#   "sync_status": "synced"
# }

# Verify no double proposals (major slashing violation)
meritium-cli validator blocks \
  --validator-address <VALIDATOR_ADDRESS> \
  --network testnet | \
  awk '{print $2}' | sort | uniq -d

# Expected: No duplicate slot numbers (empty output)

# Check reputation/slash status
meritium-cli validator reputation \
  --validator-address <VALIDATOR_ADDRESS> \
  --network testnet

# Expected:
# {
#   "reputation_score": 1000,  (maximum, no slashing)
#   "slash_count": 0,
#   "status": "good_standing"
# }
```

**Pass Criteria:**
- ✅ No slashing events detected
- ✅ Node health check all green
- ✅ No duplicate block proposals
- ✅ Reputation score at maximum (1000)
- ✅ Slash count = 0

**Test Result:** [ ] PASS [ ] FAIL

---

### Test 6.2: Slashing Scenario Simulation (Optional Stress Test)

**Objective:** Verify slashing system works if violations occur

**Procedure (Testnet Only):**

```bash
# This test should ONLY be run on testnet, not mainnet

# Simulate double proposal (intentional violation)
# Create two different blocks for same slot
./target/release/meritium-validator propose \
  --slot 500 \
  --transactions <TX_LIST_1> \
  --output /tmp/block1.json

./target/release/meritium-validator propose \
  --slot 500 \
  --transactions <TX_LIST_2> \
  --output /tmp/block2.json

# Submit both blocks to network (through test harness)
# This will trigger slashing detection

# Monitor for slash event
sleep 30
meritium-cli events slashing \
  --validator-address <VALIDATOR_ADDRESS> \
  --network testnet

# Expected output:
# {
#   "validator_address": "0xabc123...",
#   "slash_type": "double_proposal",
#   "slash_amount": "0.32 ETH",  (1% of 32 ETH stake)
#   "timestamp": 1649779230
# }

# Verify reputation decreased
meritium-cli validator reputation \
  --validator-address <VALIDATOR_ADDRESS> \
  --network testnet

# Expected:
# {
#   "reputation_score": 990,  (decreased from 1000)
#   "slash_count": 1,
#   "status": "good_standing"  (still active, minor slash)
# }

# Verify balance decreased by slash amount
meritium-cli account <VALIDATOR_ADDRESS> --network testnet | grep balance
# Expected: Balance reduced by slash amount
```

**Pass Criteria:**
- ✅ Slash event detected within 30 seconds
- ✅ Slash amount correct (1% of stake)
- ✅ Reputation score decreased appropriately
- ✅ Validator remains active (minor slash)
- ✅ Balance reflects slashed amount

**Note:** This test is optional and should only be performed on testnet or with written permission from chain team.

**Test Result:** [ ] PASS [ ] FAIL

---

## Part 7: Recovery Procedure Testing

### Test 7.1: Node Restart Recovery

**Objective:** Verify validator can restart and rejoin network without issues

**Procedure:**

```bash
# Get current block height
meritium-cli block latest --network testnet | grep number
# Expected: ~1000 (example)
BLOCK_HEIGHT=1000

# Stop validator gracefully
pkill -SIGTERM meritium-validator
sleep 10

# Verify stopped
pgrep meritium-validator
# Expected: No output (process terminated)

# Restart validator
./target/release/meritium-validator run \
  --config ~/.meritium/validator/config.toml \
  --data-dir ~/.meritium/validator/data &

# Monitor sync
tail -f ~/.meritium/validator/logs/validator.log | grep -i "sync\|block"

# Wait for full sync (2-5 minutes)
sleep 300

# Verify sync complete
meritium-cli validator info \
  --validator-address <VALIDATOR_ADDRESS> \
  --network testnet | grep sync_status

# Expected: "sync_status": "synced"

# Verify block height matches network
NEW_BLOCK_HEIGHT=$(meritium-cli block latest --network testnet | grep number)
# Expected: $NEW_BLOCK_HEIGHT > $BLOCK_HEIGHT

# Verify validator producing blocks again
meritium-cli validator stats \
  --validator-address <VALIDATOR_ADDRESS> \
  --network testnet | tail -5

# Expected: Block production resumed
```

**Pass Criteria:**
- ✅ Validator shuts down cleanly
- ✅ Restart completes successfully
- ✅ Node syncs to current block height
- ✅ Block production resumes within 2 slots
- ✅ No data corruption detected

**Test Result:** [ ] PASS [ ] FAIL

---

### Test 7.2: Database Recovery

**Objective:** Verify validator can recover from corrupted state

**Procedure:**

```bash
# Backup current state
cp -r ~/.meritium/validator/data ~/.meritium/validator/data.backup

# Intentionally corrupt validator database (testnet only)
# This should NOT be done on mainnet without explicit procedure

# Get list of database files
ls -la ~/.meritium/validator/data/db/

# Corrupt a small section (testing recovery)
dd if=/dev/zero of=~/.meritium/validator/data/db/blocks.db \
  bs=1M count=1 seek=10 conv=notrunc 2>/dev/null

# Stop validator
pkill -SIGTERM meritium-validator
sleep 5

# Attempt to restart with repair flag
./target/release/meritium-validator run \
  --config ~/.meritium/validator/config.toml \
  --data-dir ~/.meritium/validator/data \
  --repair-db &

# Monitor recovery
tail -f ~/.meritium/validator/logs/validator.log | grep -i "repair\|recover\|error"

# Wait for recovery completion (5-10 minutes)
sleep 600

# Verify recovery successful
meritium-cli validator info \
  --validator-address <VALIDATOR_ADDRESS> \
  --network testnet | grep sync_status

# Expected: "sync_status": "synced"

# Optional: Restore from backup if recovery fails
# cp -r ~/.meritium/validator/data.backup ~/.meritium/validator/data
```

**Pass Criteria:**
- ✅ Database repair initiated on startup
- ✅ Repair completes without errors
- ✅ Node resumes syncing
- ✅ Block production resumes after repair
- ✅ No data loss (or minimal acceptable loss)

**Test Result:** [ ] PASS [ ] FAIL

---

## Part 8: Monitoring Integration

### Test 8.1: Validator Monitoring Setup

**Objective:** Verify monitoring agents are operational

**Procedure:**

```bash
# Install monitoring agent (Prometheus node exporter)
wget https://github.com/prometheus/node_exporter/releases/download/v1.5.0/node_exporter-1.5.0.linux-amd64.tar.gz
tar xzf node_exporter-1.5.0.linux-amd64.tar.gz
sudo mv node_exporter-1.5.0.linux-amd64/node_exporter /usr/local/bin/

# Create systemd service
sudo tee /etc/systemd/system/node_exporter.service > /dev/null << 'EOF'
[Unit]
Description=Prometheus Node Exporter
After=network.target

[Service]
Type=simple
User=nobody
ExecStart=/usr/local/bin/node_exporter
Restart=on-failure

[Install]
WantedBy=multi-user.target
EOF

# Start monitoring
sudo systemctl daemon-reload
sudo systemctl enable node_exporter
sudo systemctl start node_exporter

# Verify metrics endpoint
curl -s http://localhost:9100/metrics | head -20
# Expected: Prometheus metrics in text format

# Install validator metrics exporter
./target/release/meritium-metrics-exporter \
  --validator-socket ~/.meritium/validator/metrics.sock \
  --port 9200 &

# Verify validator metrics
curl -s http://localhost:9200/metrics | grep meritium_validator
# Expected: Custom meritium validator metrics

# Configure Prometheus scrape (example prometheus.yml)
cat >> /tmp/prometheus.yml << 'EOF'
scrape_configs:
  - job_name: 'validator'
    static_configs:
      - targets: ['localhost:9200']
  - job_name: 'node'
    static_configs:
      - targets: ['localhost:9100']
EOF

# Test metrics collection
curl -s http://localhost:9200/metrics | wc -l
# Expected: > 50 metric lines
```

**Pass Criteria:**
- ✅ Node exporter installed and running
- ✅ Prometheus metrics endpoint responds
- ✅ Validator metrics exporter running
- ✅ Custom meritium metrics available
- ✅ Metrics update frequently (< 1 second interval)

**Test Result:** [ ] PASS [ ] FAIL

---

### Test 8.2: Alert Rule Validation

**Objective:** Verify alert rules trigger correctly

**Procedure:**

```bash
# Load Prometheus alert rules
cat > /tmp/validator_alerts.yml << 'EOF'
groups:
  - name: validator
    interval: 30s
    rules:
      - alert: ValidatorBlockMiss
        expr: increase(meritium_validator_blocks_missed_total[5m]) > 0
        for: 2m
        annotations:
          summary: "Validator missing blocks"

      - alert: ValidatorHighLatency
        expr: meritium_validator_block_latency_ms > 2000
        for: 5m
        annotations:
          summary: "Validator block latency high"

      - alert: ValidatorLowPeers
        expr: meritium_validator_peer_count < 5
        for: 5m
        annotations:
          summary: "Validator has low peer count"
EOF

# Load rules into Prometheus
# (Assuming Prometheus running on localhost:9090)
# Manual step: Add alert_files to prometheus.yml and reload

# Simulate block miss to test alert
# (Advanced test; optional)

# Verify alert firing
curl -s http://localhost:9090/api/v1/alerts | jq '.data.alerts[] | .labels.alertname'

# Expected alerts should appear within 5-10 minutes if violations exist
```

**Pass Criteria:**
- ✅ Alert rules loaded successfully
- ✅ Alerts fire when conditions triggered
- ✅ Alerts clear when conditions resolve
- ✅ Alert notification routing works (email/Slack/PagerDuty)

**Test Result:** [ ] PASS [ ] FAIL

---

## Final Sign-Off

### Validator Acceptance Certificate

```
VALIDATOR ACCEPTANCE TEST CERTIFICATE
======================================

Validator Address: ___________________________

Validator Operator Name: ___________________________

Test Date: ___________________________

Test Results:

Part 1: Hardware Requirements
  1.1 CPU Specification        [ ] PASS  [ ] FAIL
  1.2 Memory Specification     [ ] PASS  [ ] FAIL
  1.3 Storage Specification    [ ] PASS  [ ] FAIL
  1.4 Network Interface        [ ] PASS  [ ] FAIL

Part 2: Node Installation & Boot
  2.1 Node Compilation         [ ] PASS  [ ] FAIL
  2.2 Genesis Configuration    [ ] PASS  [ ] FAIL
  2.3 Network Configuration    [ ] PASS  [ ] FAIL

Part 3: Key Generation & Security
  3.1 Key Generation           [ ] PASS  [ ] FAIL
  3.2 Key Material Audit       [ ] PASS  [ ] FAIL

Part 4: Staking Workflow
  4.1 Staking Deposit          [ ] PASS  [ ] FAIL
  4.2 Validator Activation     [ ] PASS  [ ] FAIL

Part 5: Block Production
  5.1 Block Proposal           [ ] PASS  [ ] FAIL
  5.2 Consensus Participation  [ ] PASS  [ ] FAIL

Part 6: Slashing Conditions
  6.1 Slashing Prevention      [ ] PASS  [ ] FAIL
  6.2 Slashing Simulation      [ ] PASS  [ ] FAIL (optional)

Part 7: Recovery Procedures
  7.1 Node Restart Recovery    [ ] PASS  [ ] FAIL
  7.2 Database Recovery        [ ] PASS  [ ] FAIL

Part 8: Monitoring Integration
  8.1 Monitoring Setup         [ ] PASS  [ ] FAIL
  8.2 Alert Rule Validation    [ ] PASS  [ ] FAIL

OVERALL RESULT: ___________________________
               (PASS / FAIL / CONDITIONAL)

Conditional Issues (if any):
_________________________________________________________________
_________________________________________________________________

Validator Operator Signature: ________________________  Date: _______

QA Reviewer Signature: ________________________  Date: _______

Notes:
_________________________________________________________________
_________________________________________________________________
```

---

## Sign-Off Criteria

**For PASS:**
- All mandatory tests (Parts 1-6) pass
- Parts 7-8 pass (recovery and monitoring essential for mainnet)
- No conditional issues remain

**For CONDITIONAL PASS:**
- One non-critical test fails
- Validator acknowledges and accepts risk
- Alternative mitigation plan documented

**For FAIL:**
- Any critical test fails (Parts 1-4)
- Validator not approved for mainnet until retest passes

---

**Document Prepared By:** QA Squad
**Approved By:** Chain Team
**Last Updated:** 2026-04-01
**Validator Testing Begins:** 2026-04-05
**Testing Deadline:** 2026-04-12
