# Scripts & Tooling

This directory contains scripts, tools, and utilities for building, testing, deploying, and managing the Meritium project.

## 🎯 Purpose

These scripts automate common development, deployment, and operational tasks for the Meritium ecosystem. They provide consistency, reduce human error, and enable reproducible processes across all project phases.

## 📦 Script Categories

### 1. Development Scripts
| Script | Purpose | Language |
|--------|---------|----------|
| **setup-dev-env.sh** | Development environment setup | Bash |
| **clone-monad.sh** | Clone and prepare Monad fork | Bash |
| **build-all.sh** | Build all components | Bash |
| **code-quality.sh** | Run linting and formatting | Bash/Python |

### 2. Testing Scripts
| Script | Purpose | Language |
|--------|---------|----------|
| **run-tests.sh** | Execute all test suites | Bash |
| **coverage-report.sh** | Generate test coverage reports | Bash/Python |
| **load-test.sh** | Performance and load testing | Python/Node.js |
| **security-scan.sh** | Security vulnerability scanning | Bash |

### 3. Deployment Scripts
| Script | Purpose | Language |
|--------|---------|----------|
| **deploy-testnet.sh** | Testnet deployment | Bash |
| **deploy-mainnet.sh** | Mainnet deployment | Bash |
| **upgrade-contracts.sh** | Contract upgrade procedures | Bash/Node.js |
| **genesis-generation.js** | Genesis block generation | Node.js |

### 4. Operational Scripts
| Script | Purpose | Language |
|--------|---------|----------|
| **node-monitor.sh** | Node health monitoring | Bash/Python |
| **validator-rotation.sh** | Validator set management | Bash |
| **backup-restore.sh** | Database backup and restore | Bash |
| **performance-tuning.sh** | System performance optimization | Bash |

### 5. Economic Scripts
| Script | Purpose | Language |
|--------|---------|----------|
| **token-distribution.py** | Token distribution calculations | Python |
| **reward-simulation.js** | PoAW reward simulation | Node.js |
| **economic-analysis.py** | Economic model analysis | Python |
| **governance-simulator.js** | Governance proposal simulation | Node.js |

## 📁 Directory Structure

```
scripts/
├── development/
│   ├── setup-dev-env.sh
│   ├── clone-monad.sh
│   ├── build-all.sh
│   ├── code-quality.sh
│   └── dependencies/
│       ├── install-rust.sh
│       ├── install-solidity.sh
│       └── install-node.sh
├── testing/
│   ├── run-tests.sh
│   ├── coverage-report.sh
│   ├── load-test/
│   │   ├── load-test.py
│   │   └── scenarios/
│   ├── security-scan.sh
│   └── fuzz-testing/
│       ├── fuzz-contracts.py
│       └── fuzz-rpc.py
├── deployment/
│   ├── networks/
│   │   ├── testnet/
│   │   │   ├── deploy-testnet.sh
│   │   │   ├── genesis-testnet.json
│   │   │   └── config-testnet.toml
│   │   └── mainnet/
│   │       ├── deploy-mainnet.sh
│   │       ├── genesis-mainnet.json
│   │       └── config-mainnet.toml
│   ├── contracts/
│   │   ├── deploy-contracts.js
│   │   ├── upgrade-contracts.sh
│   │   └── verify-contracts.sh
│   └── nodes/
│       ├── deploy-validator.sh
│       ├── deploy-rpc-node.sh
│       └── deploy-explorer.sh
├── operations/
│   ├── monitoring/
│   │   ├── node-monitor.sh
│   │   ├── alert-rules.yaml
│   │   └── dashboard-setup.sh
│   ├── maintenance/
│   │   ├── backup-restore.sh
│   │   ├── performance-tuning.sh
│   │   └── log-rotation.sh
│   ├── validators/
│   │   ├── validator-rotation.sh
│   │   ├── slashing-monitor.sh
│   │   └── reward-distribution.sh
│   └── emergency/
│       ├── pause-network.sh
│       ├── emergency-upgrade.sh
│       └── disaster-recovery.sh
├── economics/
│   ├── token-distribution.py
│   ├── reward-simulation.js
│   ├── economic-analysis.py
│   ├── governance-simulator.js
│   └── models/
│       ├── poaw-model.py
│       └── reputation-model.py
├── utilities/
│   ├── key-management/
│   │   ├── generate-keys.sh
│   │   ├── encrypt-keys.sh
│   │   └── backup-keys.sh
│   ├── data-tools/
│   │   ├── export-chaindata.sh
│   │   ├── analyze-blocks.py
│   │   └── metrics-collector.js
│   └── network-tools/
│       ├── peer-discovery.sh
│       ├── network-health.py
│       └── sync-monitor.sh
└── README.md               (this file)
```

## 🔧 Technical Details

### Development Scripts Examples

#### `setup-dev-env.sh`
```bash
#!/bin/bash
# Setup complete Meritium development environment

echo "Setting up Meritium development environment..."

# Install Rust toolchain
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y

# Install Solidity compiler
sudo add-apt-repository ppa:ethereum/ethereum -y
sudo apt-get update
sudo apt-get install solc -y

# Install Node.js
curl -fsSL https://deb.nodesource.com/setup_18.x | sudo -E bash -
sudo apt-get install -y nodejs

# Install OpenClaw
npm install -g openclaw

echo "Development environment setup complete!"
```

#### `build-all.sh`
```bash
#!/bin/bash
# Build all Meritium components

set -e  # Exit on error

echo "Building Meritium Monad fork..."
cd ../monad-fork
cargo build --release

echo "Building smart contracts..."
cd ../contracts
npm run compile

echo "Building Agent integration..."
cd ../agent-integration/meritium-skill
npm run build

echo "All components built successfully!"
```

### Deployment Scripts Examples

#### `deploy-testnet.sh`
```bash
#!/bin/bash
# Deploy Meritium testnet

set -e

NETWORK="meritium-testnet"
CHAIN_ID="12345"  # Testnet Chain ID

echo "Deploying Meritium testnet ($NETWORK)..."

# Generate genesis block
node genesis-generation.js --network $NETWORK --chain-id $CHAIN_ID

# Initialize nodes
./scripts/deployment/nodes/deploy-validator.sh $NETWORK
./scripts/deployment/nodes/deploy-rpc-node.sh $NETWORK

# Deploy smart contracts
cd ../contracts
npx hardhat run scripts/deploy.js --network $NETWORK

echo "Testnet deployment complete!"
echo "RPC endpoint: http://localhost:8545"
echo "Explorer: http://localhost:3000"
```

### Economic Scripts Examples

#### `token-distribution.py`
```python
#!/usr/bin/env python3
"""
Calculate token distribution for Meritium economics.
"""

def calculate_poaw_rewards(
    base_reward: float,
    quality_score: float,  # 0-100
    speed_factor: float,   # 0.8-1.2
    reputation: float,     # 0-1000
    role_multiplier: float # from staking tier
) -> float:
    """Calculate PoAW reward using 3D formula."""
    return (
        base_reward
        * quality_score
        * speed_factor
        * (reputation / 500)
        * role_multiplier
        / (100 * 100)  # Normalization
    )

def simulate_weekly_distribution(
    active_agents: int,
    avg_tasks_per_agent: float,
    avg_quality_score: float
) -> dict:
    """Simulate weekly token distribution."""
    # Implementation details...
    pass
```

## 🚀 Usage Guidelines

### Prerequisites
- Bash shell (Linux/macOS/WSL)
- Python 3.8+
- Node.js 18+
- Appropriate permissions for system operations

### Running Scripts
```bash
# Make scripts executable
chmod +x scripts/**/*.sh

# Run development setup
./scripts/development/setup-dev-env.sh

# Run tests
./scripts/testing/run-tests.sh

# Deploy testnet
./scripts/deployment/networks/testnet/deploy-testnet.sh
```

### Environment Variables
Many scripts use environment variables for configuration:

```bash
# Common environment variables
export MERITIUM_HOME=/path/to/meritium
export NETWORK=testnet
export CHAIN_ID=12345
export RPC_URL=http://localhost:8545
export PRIVATE_KEY=0x...  # For contract deployment
```

## 🔒 Security Considerations

### Script Security
1. **No Hardcoded Secrets**: Use environment variables or secure vaults
2. **Input Validation**: Validate all script inputs
3. **Error Handling**: Graceful failure with clear error messages
4. **Audit Trail**: Log all script actions for accountability

### Key Management
- Never commit private keys to repository
- Use hardware security modules (HSM) in production
- Implement key rotation procedures
- Audit key usage regularly

### Network Security
- Use TLS/SSL for all network communications
- Implement firewall rules for node deployment
- Regular security scanning of deployed infrastructure
- Incident response procedures for security breaches

## 📊 Monitoring & Logging

### Script Logging
All scripts should implement structured logging:

```bash
# Example logging in scripts
log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1"
}

log "Starting deployment..."
# Deployment steps...
log "Deployment completed successfully"
```

### Monitoring Integration
- Integrate with Prometheus for metrics
- Send logs to centralized logging system (ELK, Loki)
- Set up alerts for script failures
- Track script execution times and success rates

## 🔄 Maintenance & Updates

### Version Control
- All scripts are versioned with the project
- Document script dependencies and requirements
- Maintain changelog for script updates
- Test scripts after dependency updates

### Testing Scripts
- Unit tests for complex script logic
- Integration tests for deployment scripts
- Security tests for scripts handling sensitive operations
- Performance tests for resource-intensive scripts

### Documentation
- Each script should have header documentation
- Document all parameters and options
- Include examples of usage
- Note any side effects or system changes

## 🤝 Contributing Scripts

### Contribution Guidelines
1. **Purpose**: Clearly document the script's purpose
2. **Safety**: Include safety checks and validations
3. **Portability**: Work across different environments
4. **Maintenance**: Easy to understand and modify

### Review Process
1. **Code Review**: Peer review of script logic
2. **Security Review**: Check for security vulnerabilities
3. **Testing**: Verify functionality in test environment
4. **Documentation**: Ensure complete documentation

### Best Practices
- Use shellcheck for bash script validation
- Include help/usage information (`-h` or `--help`)
- Implement dry-run mode for destructive operations
- Provide progress indicators for long-running scripts

## 🆘 Troubleshooting

### Common Issues
1. **Permission Denied**: Ensure scripts are executable (`chmod +x`)
2. **Missing Dependencies**: Check script prerequisites
3. **Environment Variables**: Verify required variables are set
4. **Network Issues**: Check connectivity for deployment scripts

### Debugging
```bash
# Run script with debug output
bash -x script.sh

# Check script syntax
bash -n script.sh

# Trace specific parts
set -x  # Enable tracing
# script commands...
set +x  # Disable tracing
```

### Getting Help
- Check script documentation and comments
- Review script output and error messages
- Consult project documentation
- File issues for script bugs or improvements

---

*These scripts automate the complex processes required to build, test, deploy, and operate the Meritium ecosystem—ensuring consistency, reliability, and security throughout the project lifecycle.*

