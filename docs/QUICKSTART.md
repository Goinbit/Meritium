# Meritium Developer Quickstart

> Get from zero to interacting with Meritium in under 30 minutes.
> Three levels: L1 (setup), L2 (SDK), L3 (build).

## Prerequisites

- **Node.js** ≥ 20
- **Foundry** (forge, anvil, cast) — [install](https://book.getfoundry.sh/getting-started/installation)
- **Rust** ≥ 1.90 (for chain development)
- **Git**

```bash
# Verify installations
node --version && forge --version && rustc --version
```

---

## L1: Setup & Verify (5 min)

### Clone and build

```bash
git clone https://github.com/Goinbit/Meritium.git
cd Meritium

# Install Node dependencies (npm workspaces)
npm install --ignore-scripts --legacy-peer-deps

# Build SDK (required for monitor/validator-cli)
npm run build --workspace @meritium/sdk

# Build all packages
npm run build --workspaces --if-present
```

### Run the test suite

```bash
# Contract tests (365 tests)
cd contracts && forge test

# SDK tests (33 tests)
cd ../packages/sdk && npm test

# Rust chain tests (101 tests)
cd ../chain/meritium-node && cargo test --lib --tests
```

**Expected**: All tests pass (365 + 33 + 101 = 499 total).

### Deploy locally (Anvil)

```bash
# Start local Anvil (chain_id 888)
anvil --port 8545 --chain-id 888 &

# Deploy all contracts + verify
bash deploy/scripts/anvil-deploy-smoke.sh
```

**Expected**: `ANVIL DEPLOY SMOKE PASS` (7/7 checks).

---

## L2: SDK Usage (10 min)

### Install the SDK

```bash
npm install @meritium/sdk
```

### Connect to a Meritium node

```typescript
import { MeritiumClient } from '@meritium/sdk';

const client = new MeritiumClient({
  config: {
    chainId: 888,
    rpcUrl: 'http://127.0.0.1:8545',
    contracts: {
      agentRegistry: '0x...',   // from deployment
      taskMarket: '0x...',
      reputationOracle: '0x...',
      slashManager: '0x...',
      mtcToken: '0x...',
      agentDAO: '0x...',
      subWallet: '0x...',
    },
  },
  privateKey: '0x...', // optional: for signing transactions
});
```

### Query chain state

```typescript
// Get chain status
const status = await client.getChainStatus();
console.log('Chain ID:', client.getChainId());
console.log('Block:', await client.getBlockNumber());

// Get MTC balance
const balance = await client.getMTCBalance('0xYourAddress');
console.log('Balance:', balance.toString(), 'wei');
```

### Interact with agents

```typescript
// Register an agent (requires staking)
const tx = await client.agents.registerAgent(
  '0xAgentId', // bytes32
  BigInt(500e18) // 500 MTC stake
);
console.log('Registered:', tx.hash);

// Query agent info
const agent = await client.agents.getAgent('0xAgentId');
console.log('Tier:', agent.tier, 'Reputation:', agent.reputation);

// List active agents
const agents = await client.agents.getActiveAgents(10);
console.log(`Found ${agents.length} active agents`);
```

### Work with tasks

```typescript
// Create a task
const taskTx = await client.tasks.createTask(
  '0xTaskId',
  1, // taskType: 1=Compute
  BigInt(10e18) // 10 MTC reward
);

// Query open tasks
const openTasks = await client.tasks.getOpenTasks();
console.log(`${openTasks.length} open tasks`);
```

### Token operations

```typescript
// Check balance
const bal = await client.token.balanceOf('0xAddress');

// Transfer MTC
const tx = await client.token.transfer('0xRecipient', BigInt(1e18));

// Check total minted
const minted = await client.token.totalMinted();
console.log('Total minted:', minted.toString());
```

---

## L3: Build on Meritium (15 min)

### Run a local devnet

```bash
# Terminal 1: Start Anvil
anvil --port 8545 --chain-id 888

# Terminal 2: Deploy contracts
cd contracts
export PRIVATE_KEY=0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80
export MULTISIG_OWNER=0x70997970C51812dc3A010C7d01b50e0d17dc79C8
export EMERGENCY_ADMIN=0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC
export VERIFIER=0x90F79bf6EB2c4f870365E785982E1f101E93b906
forge script script/MainnetDeploy.s.sol --rpc-url http://127.0.0.1:8545 --broadcast
```

### Build the node (Linux x86-64 + AVX2)

```bash
# Requires: x86-64 + AVX2 CPU, GCC 15+, CMake 3.27+, Boost 1.83
# macOS ARM cannot build the C++ execution engine (keccak_impl.S requires AVX2)

# Rust consensus node
cd chain/meritium-node && cargo build --release

# C++ execution engine (requires Linux x86-64)
cd ../../monad-fork/monad
cmake -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_C_COMPILER=gcc-15 -DCMAKE_CXX_COMPILER=g++-15
cmake --build build --target monad -j$(nproc)
```

### Run protocol validation

```bash
# Validate protocol manifest
./deploy/scripts/validate-protocol-manifest.sh

# Full protocol check (manifest + drift + permissions)
./deploy/scripts/protocol-check.sh

# Genesis consistency
python3 scripts/validate-genesis.py
```

### CI integration

Every push/PR triggers 8 CI jobs:
1. **Rust Checks** — fmt, clippy, test, build
2. **PoAW Engine Checks** — poaw-engine tests
3. **Agent Precompile Mirror Checks** — precompile tests
4. **Meritium Node Checks** — node lib + integration tests
5. **Solidity Checks** — forge fmt, build, test
6. **Protocol Manifest Checks** — manifest validation + drift scan
7. **TypeScript Checks** — build + test all packages
8. **Anvil Deploy Smoke** — full deploy + 7 on-chain verifications

---

## Key Addresses (Mainnet, chain_id 888)

| Contract | Address |
|----------|---------|
| AgentRegistry | `0x0000000000000000000000000000000000001000` |
| TaskMarket | `0x0000000000000000000000000000000000001001` |
| ReputationOracle | `0x0000000000000000000000000000000000001002` |
| SlashManager | `0x0000000000000000000000000000000000001003` |
| AgentDAO | `0x0000000000000000000000000000000000001004` |
| MTCToken | `0x0000000000000000000000000000000000001005` |
| SubWalletFactory | `0x0000000000000000000000000000000000001006` |

> These are **system contract precompile addresses** (0x1000-0x1006).
> Deployed contract addresses are in `deploy/config/founders.json`.

---

## Troubleshooting

| Issue | Solution |
|-------|----------|
| `npm install` fails with ERESOLVE | Use `--legacy-peer-deps` (Hardhat peer-dep conflicts) |
| `forge build` can't find OZ | Run `git submodule update --init contracts/lib/openzeppelin-contracts` |
| `cargo test` fails on macOS | Some tests need Linux (triedb driver); use `--lib` for portable tests |
| `anvil-deploy-smoke.sh` fails | Ensure anvil is not already running on port 8545 |
| `vite build` fails with esbuild error | Reinstall: `npm install esbuild --workspace=packages/explorer` |

---

## Next Steps

- **Read the protocol spec**: `deploy/protocol/protocol-manifest.v1.json`
- **Explore the contracts**: `contracts/src/` (24 Solidity files)
- **Run the audit package**: `deploy/AUDIT-FIRM-PACKAGE/`
- **Join the network**: `deploy/mainnet/H05-validator-distribution-plan.md`
