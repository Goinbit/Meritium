# Meritium DevOps Guide - Phase 1 Infrastructure

This guide explains how to use the development infrastructure and deployment tools for the Meritium project.

> ## ⚠️ 2026-12-06 — the docker path below has never produced a block
>
> `make setup-devnet` / `make dev-up` fabricate validator keys with `openssl` and a
> genesis file with `printf`'d addresses, then start containers. It has never
> produced a block: the consensus layer needs real BLS/secp identities with signed
> name records, and the execution layer needs the C++ engine attached to a
> statesync socket. Keep this guide for the compose/monitoring topology, but if you
> want a chain that actually advances blocks and pays the emission schedule, use
> [`deploy/scripts/devnet.sh`](deploy/scripts/devnet.sh) (Linux x86-64 + AVX2
> only). Reproduction steps and expected output: [README → 本地跑一条链](README.md#本地跑一条链唯一能出块的路径).

## Quick Start

### Prerequisites

- Docker & Docker Compose (v1.29+)
- Rust 1.77+ (for local Rust development)
- Node.js 20+ with pnpm (for TypeScript development)
- Foundry (for Solidity development)
- OpenSSL (for key generation)

### Setup Development Environment

```bash
# Initialize development network with 3 validators
make setup-devnet

# Start the local development cluster
make dev-up

# Check service status
docker-compose -f deploy/docker-compose.yml ps

# View logs from all services
make dev-logs

# Stop the development cluster
make dev-down
```

## Project Structure

```
Meritium/
├── .github/workflows/
│   ├── ci.yml                 # Main CI pipeline (Rust, Solidity, TypeScript)
│   └── security.yml           # Security scanning (cargo-audit, slither, npm-audit)
├── deploy/
│   ├── docker-compose.yml     # Local development cluster definition
│   ├── Dockerfile.node        # Meritium node Docker image
│   ├── prometheus.yml         # Prometheus metrics configuration
│   ├── scripts/
│   │   └── setup-devnet.sh    # Development network initialization
│   ├── config/
│   │   ├── genesis.json       # (auto-generated) Network genesis block
│   │   └── genesis.example.json
│   ├── keys/
│   │   └── validator-*.key    # (auto-generated) Validator keys
│   └── grafana/
│       ├── datasources.yml    # Grafana data source configuration
│       └── dashboards/
│           └── meritium.json  # Monitoring dashboard
├── Makefile                   # Development command interface
└── .gitignore                 # Git ignore configuration
```

## Building

Build all components:

```bash
make build
```

Build individual components:

```bash
# Rust chain
make build-rust

# Solidity contracts
make build-solidity

# TypeScript packages
make build-typescript
```

## Testing

Run all tests:

```bash
make test
```

Run component-specific tests:

```bash
make test-rust
make test-solidity
make test-typescript
```

## Code Quality

### Formatting

```bash
make fmt              # Format all code
make fmt-rust         # Format Rust code (cargo fmt)
make fmt-solidity     # Format Solidity code (forge fmt)
make fmt-typescript   # Format TypeScript code (prettier/eslint)
```

### Linting

```bash
make lint             # Lint all code
make lint-rust        # Lint Rust code (cargo clippy)
make lint-solidity    # Lint Solidity code (solhint)
make lint-typescript  # Lint TypeScript code (eslint)
```

## Development Cluster

### Services

The `docker-compose.yml` defines:

| Service | Port | Purpose |
|---------|------|---------|
| meritium-node-1 | 8545 (RPC), 8546 (WS), 30303 (P2P) | Primary validator |
| meritium-node-2 | (internal) | Secondary validator |
| meritium-node-3 | (internal) | Tertiary validator |
| anvil | 8547 | Foundry local EVM for development |
| prometheus | 9090 | Metrics collection |
| grafana | 3000 | Monitoring dashboards |
| explorer-api | (internal) | Block explorer API placeholder |

### Monitoring

**Prometheus** collects metrics from:
- Meritium validators (block rate, transaction throughput, validator count)
- Docker containers (via cAdvisor)

**Grafana** provides visualization:
- Access at http://localhost:3000
- Default credentials: admin / admin
- Pre-configured dashboard: "Meritium DevNet Monitoring"

Key metrics displayed:
- Block production rate
- Active validators count
- Transaction throughput (TPS)
- Average block time
- Registered agents count
- Total MTC supply

### Network Configuration

The development cluster runs on the `meritium-devnet` Docker bridge network with:
- Chain ID: 20260401 (Meritium)
- 3 validators in BFT consensus
- Private networking between validators

## GitHub Actions CI/CD

### CI Pipeline (`ci.yml`)

Triggered on:
- Push to `main` or `develop` branches
- Pull requests to `main` or `develop` branches

Runs three parallel jobs:

1. **rust-check**
   - Format checking (`cargo fmt --check`)
   - Linting (`cargo clippy`)
   - Unit tests (`cargo test`)
   - Release build (`cargo build --release`)

2. **solidity-check**
   - Format checking (`forge fmt --check`)
   - Contract compilation (`forge build`)
   - Contract tests (`forge test -vvv`)
   - Gas snapshots (informational)

3. **typescript-check**
   - Dependency installation (`pnpm install`)
   - Package builds (`pnpm -r build`)
   - Unit tests (`pnpm -r test`)
   - Linting (`pnpm -r lint`)

### Security Pipeline (`security.yml`)

Triggered on:
- Push to `main` or `develop` branches
- Pull requests to `main` or `develop` branches
- Weekly schedule (Monday 00:00 UTC)

Security scans:
- **cargo-audit**: Rust dependency vulnerability scanning
- **slither**: Solidity static analysis
- **npm-audit**: JavaScript/TypeScript dependency vulnerabilities
- **dependency-check**: Project dependency scanning

## Validator Key Generation

The `setup-devnet.sh` script automatically generates validator keys:

```bash
# Keys are stored in deploy/keys/
ls deploy/keys/validator-*.key

# Each file contains a 256-bit hex string
cat deploy/keys/validator-1.key
```

In production, implement proper key derivation using:
- Hardware Security Modules (HSM)
- Key management services (AWS KMS, GCP KMS)
- Formal key derivation standards (BIP-32, BIP-44)

## Troubleshooting

### Docker container won't start

```bash
# Check logs
make dev-logs

# Verify Docker is running
docker ps

# Rebuild images
docker-compose -f deploy/docker-compose.yml build --no-cache
```

### Prometheus not scraping metrics

Verify:
1. Meritium nodes expose metrics endpoint at `/metrics` on port 9100
2. Prometheus configuration matches service names
3. Services are on the same Docker network

```bash
# Test connection
docker exec prometheus curl meritium-node-1:9100/metrics
```

### Grafana dashboard empty

1. Verify Prometheus has collected data (check http://localhost:9090)
2. Check metric names match dashboard queries
3. Reload dashboard or adjust time range

### Build failures in CI

Check logs in GitHub Actions:
1. Navigate to repository Actions tab
2. Select failed workflow run
3. Review job logs for specific errors
4. Common issues:
   - Rust version mismatch: update `rust-toolchain.toml`
   - Missing Solidity contracts: verify Foundry installation
   - Node modules: clear cache with `rm -rf node_modules`

## Cleanup

### Remove development environment

```bash
# Stop and remove containers
make dev-down

# Reset volumes (clean data)
make dev-reset

# Clean build artifacts
make clean
```

### Remove generated files

```bash
# Keys and genesis (these can be regenerated)
rm -rf deploy/keys/ deploy/config/genesis.json

# Prometheus and Grafana data
rm -rf prometheus-data/ grafana-data/
```

## Performance Tuning

### Increase block time

Edit `docker-compose.yml`:
```yaml
environment:
  - BLOCK_TIME=5  # seconds
```

### Adjust gas limits

Edit `deploy/config/genesis.json`:
```json
"config": {
  "consensusConfig": {
    "maxGasLimit": 50000000
  }
}
```

### Add more validators

Edit `setup-devnet.sh`:
```bash
NUM_VALIDATORS=5  # Increase from 3
```

Then re-run `make setup-devnet`.

## Security Best Practices

1. **Never commit private keys**: `.gitignore` excludes `deploy/keys/`
2. **Rotate genesis config**: Use `genesis.example.json` as template
3. **Isolate development network**: Uses Docker bridge, not exposed to internet
4. **Monitor logs**: Check for unusual activity with `make dev-logs`
5. **Update dependencies**: Run security scans regularly

## Next Steps

Phase 1 complete. Phase 2 will add:
- Agent Registry contract deployment
- Task Market contract deployment
- Smart contract test suite
- Reputation Oracle implementation
- Agent DAO governance framework

See `CLAUDE.md` for full architecture details.
