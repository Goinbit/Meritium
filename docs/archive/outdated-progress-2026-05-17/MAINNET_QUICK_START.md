# Meritium Mainnet Quick Start Guide

## Phase 6 Deliverables Summary

Three production-ready Rust tools for mainnet launch:

1. **meritium-benchmarks** - Performance validation
2. **meritium-genesis-gen** - Genesis block creation
3. **meritium-validator-tools** - Validator key management

---

## Quick Start (5 minutes)

### Option 1: All-in-One Setup (30 validators)

```bash
#!/bin/bash
set -e

mkdir -p mainnet/{keys,configs}

# Step 1: Generate validator keys
echo "Generating validator keys..."
meritium-validator-tools keygen \
  --output mainnet/keys \
  --count 30 \
  --format json

# Step 2: Generate genesis
echo "Generating genesis block..."
meritium-genesis-gen generate \
  --validators 30 \
  --stake 500000000000000000000 \
  --output mainnet/genesis.json

# Step 3: Validate
echo "Validating genesis..."
meritium-genesis-gen validate --input mainnet/genesis.json

# Step 4: Verify keys
echo "Verifying validator keys..."
meritium-validator-tools verify \
  --keys mainnet/keys \
  --verbose

# Step 5: Print summary
echo "Genesis summary:"
meritium-genesis-gen summary --input mainnet/genesis.json

echo "✓ Mainnet setup complete!"
```

### Option 2: Custom Validator Count

```bash
# With 50 validators
meritium-genesis-gen generate --validators 50 --stake 1000000000000000000000

# With 15 validators (minimum)
meritium-genesis-gen generate --validators 15 --stake 500000000000000000000
```

---

## Tool Reference

### Benchmark Suite

**Measure mainnet performance:**

```bash
# Full benchmark suite
meritium-benchmarks all \
  --warmup 100 \
  --iterations 1000 \
  --output results.json

# Individual benchmarks
meritium-benchmarks tps          # Transaction throughput
meritium-benchmarks precompile   # Agent Precompile 0x10
meritium-benchmarks state        # State partition performance
meritium-benchmarks poaw         # PoAW scoring engine
meritium-benchmarks consensus    # MonadBFT consensus
```

**Output:** JSON report with statistics (mean, p50, p95, p99, p99.9, stddev)

### Genesis Generator

**Create genesis.json:**

```bash
# Standard mainnet genesis
meritium-genesis-gen generate \
  --validators 30 \
  --stake 500000000000000000000 \
  --output genesis.json

# Validate existing genesis
meritium-genesis-gen validate --input genesis.json

# Print configuration summary
meritium-genesis-gen summary --input genesis.json
```

**Constraints enforced:**
- Validators: 15-100 required
- Chain ID: 5067843 (hardcoded)
- Pre-mine: 0 MTC (verified)
- All 7 system contracts allocated

### Validator Tools

**Key generation:**

```bash
# Generate keys for all validators
meritium-validator-tools keygen \
  --output ./validator-keys \
  --count 30 \
  --format json

# Supported formats
--format json  # JSON keypairs (default)
--format pem   # PEM-encoded keys
```

**Configuration:**

```bash
# Create validator config
meritium-validator-tools config \
  --pubkey ./validator-keys/validator-000.json \
  --node-id 0 \
  --p2p-port 30303 \
  --rpc-port 8545 \
  --stake 500000000000000000000 \
  --output validator-0.config.json
```

**Verification:**

```bash
# Verify all keys and config
meritium-validator-tools verify \
  --keys ./validator-keys \
  --config validator-0.config.json \
  --verbose

# List validators
meritium-validator-tools list --path ./
```

---

## Generated Files

### Validator Keys
- `validator-000.json` through `validator-029.json`
- Contains: Ed25519 keys, BLS keys, Ethereum address
- Example:
```json
{
  "id": 0,
  "ed25519": {
    "private_key": "0x...",
    "public_key": "0x..."
  },
  "bls": {
    "private_key": "0x...",
    "public_key": "0x..."
  },
  "ethereum_address": "0x1234...",
  "created_at": "2026-04-01T..."
}
```

### Genesis Block
- `genesis.json` - EVM-compatible genesis block
- Contains:
  - Chain ID: 5067843
  - 30 validators with equal voting power
  - 7 system contracts at fixed addresses
  - Zero pre-mine
  - Full state allocation

### Validator Configs
- `validator-0.config.json` through `validator-29.config.json`
- Contains:
  - Node ID, public keys
  - P2P port, RPC port
  - Stake amount
  - Data directory
  - Sync mode

### Benchmark Results
- `benchmark-results.json`
- Contains:
  - TPS measurements
  - Precompile latencies
  - State operation times
  - PoAW throughput
  - Consensus latencies
  - Full statistical breakdown

---

## Performance Targets

| Metric | Target | Status |
|--------|--------|--------|
| TPS | 10,000 tx/s | Benchmarkable |
| Precompile p99 | <100 µs | All functions |
| State read p99 | <50 µs | Per agent |
| Block finality | <2s | 2 BFT rounds |
| Consensus p99 | <500 µs | Per operation |

---

## Validator Deployment Checklist

- [ ] Generate 30 validator keys
- [ ] Create validator configurations
- [ ] Generate genesis block
- [ ] Validate genesis (zero pre-mine)
- [ ] Run benchmark suite
- [ ] Verify all keys and configs
- [ ] Distribute keys securely to validators
- [ ] Start validator nodes
- [ ] Confirm 20+ validators online (consensus threshold)
- [ ] Monitor finality and TPS

---

## Common Commands

```bash
# Full mainnet setup in one script
bash setup-mainnet.sh

# Benchmark mainnet readiness
meritium-benchmarks all --output mainnet-benchmarks.json

# Verify 30-validator genesis is valid
meritium-genesis-gen validate --input genesis.json

# Check all validator keys
meritium-validator-tools verify --keys ./keys --verbose

# Print mainnet config summary
meritium-genesis-gen summary --input genesis.json
```

---

## Constraints & Limits

- **Validator Range:** 15-100 (enforced)
- **Chain ID:** 5067843 (0x4D5443 = "MTC")
- **Pre-mine:** 0 MTC (verified at genesis level)
- **Consensus Threshold:** 2/3 + 1 validators
- **Base Reward:** 1,000 MTC per task
- **Total Supply Cap:** 1 billion MTC

---

## Troubleshooting

**Genesis validation fails:**
```bash
meritium-genesis-gen validate --input genesis.json
# Check: validator count (15-100), no pre-mine, all contracts present
```

**Validator keys missing:**
```bash
meritium-validator-tools verify --keys ./keys --verbose
# Should show: valid key structure, correct addresses, no duplicates
```

**Benchmark results unexpected:**
```bash
meritium-benchmarks all --warmup 200 --iterations 2000
# Increase warmup/iterations for more stable results
```

---

## Next Phase

Once mainnet is stable:
1. Run extended benchmarks (10,000+ iterations)
2. Test validator rotation
3. Simulate network partitions
4. Test slashing mechanisms
5. Stress test at 2x load

---

**For full documentation:** See `PHASE6_MAINNET_PREP.md`
**Repository:** https://github.com/meritium/meritium
**Chain ID:** 5067843
