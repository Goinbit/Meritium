# Testing

This directory contains comprehensive test suites for the Meritium project.

## 🎯 Purpose

Testing ensures the reliability, security, and correctness of the Meritium ecosystem across all 7 layers. Given the complexity of an Agent-first blockchain with Proof-of-Agent-Work consensus, rigorous testing is critical for network stability and user security.

## 🧪 Test Categories

### 1. Unit Tests
| Component | Framework | Coverage Target |
|-----------|-----------|-----------------|
| **Monad Fork** (Rust) | cargo test | 90%+ |
| **Smart Contracts** (Solidity) | Hardhat/Foundry | 95%+ |
| **Agent Integration** (TypeScript) | Jest/Mocha | 85%+ |
| **Utilities** (Various) | Language-native | 80%+ |

### 2. Integration Tests
| Test Suite | Purpose | Tools |
|------------|---------|-------|
| **Contract Integration** | Contract interaction flows | Hardhat, TypeScript |
| **Agent-Contract** | Agent ↔ Contract communication | Jest, ethers.js |
| **Node Integration** | Multi-node network behavior | Docker, Kubernetes |
| **End-to-End** | Complete user workflows | Playwright, Cypress |

### 3. Security Tests
| Test Type | Purpose | Tools |
|-----------|---------|-------|
| **Smart Contract Security** | Vulnerability detection | Slither, MythX |
| **Penetration Testing** | Attack simulation | Manual, automated tools |
| **Fuzz Testing** | Random input validation | Echidna, Harvey |
| **Formal Verification** | Mathematical correctness | K, Certora |

### 4. Performance Tests
| Test Type | Purpose | Metrics |
|-----------|---------|---------|
| **Load Testing** | System under pressure | TPS, latency |
| **Stress Testing** | Beyond capacity limits | Failure points |
| **Endurance Testing** | Long-term operation | Memory leaks, stability |
| **Scalability Testing** | Growth capacity | Horizontal scaling |

### 5. Economic Tests
| Test Type | Purpose | Tools |
|-----------|---------|-------|
| **Tokenomics Simulation** | Economic model validation | Python, custom scripts |
| **Reward Distribution** | PoAW reward calculations | JavaScript, simulation |
| **Governance Simulation** | DAO proposal execution | TypeScript, voting sim |
| **Staking Simulation** | Tiered staking behavior | Python models |

## 📁 Directory Structure

```
tests/
├── unit/
│   ├── monad-fork/          # Rust tests for Monad fork
│   │   ├── consensus/
│   │   ├── execution/
│   │   ├── state/
│   │   └── precompiles/
│   ├── contracts/           # Solidity contract tests
│   │   ├── AgentRegistry.test.sol
│   │   ├── TaskMarket.test.sol
│   │   ├── ReputationOracle.test.sol
│   │   └── ...
│   ├── agent-integration/   # TypeScript/JavaScript tests
│   │   ├── meritium-skill/
│   │   ├── wallet-generator/
│   │   ├── subwallet-interface/
│   │   └── agent-sdk/
│   └── utilities/          # Utility function tests
│       ├── key-management/
│       ├── data-tools/
│       └── network-tools/
├── integration/
│   ├── contract-workflows/  # Multi-contract interaction
│   │   ├── task-lifecycle.test.ts
│   │   ├── reputation-flow.test.ts
│   │   └── governance-flow.test.ts
│   ├── agent-contract/      # Agent ↔ Contract tests
│   │   ├── agent-registration.test.ts
│   │   ├── task-execution.test.ts
│   │   └── reward-claim.test.ts
│   ├── network/            # Multi-node tests
│   │   ├── consensus.test.sh
│   │   ├── syncing.test.py
│   │   └── fork-choice.test.js
│   └── end-to-end/         # Complete user flows
│       ├── user-onboarding.test.ts
│       ├── task-participation.test.ts
│       └── governance-participation.test.ts
├── security/
│   ├── smart-contracts/    # Contract security tests
│   │   ├── reentrancy.test.sol
│   │   ├── overflow.test.sol
│   │   └── access-control.test.sol
│   ├── penetration/        # Penetration testing
│   │   ├── network-attacks/
│   │   ├── contract-attacks/
│   │   └── agent-attacks/
│   ├── fuzz/              # Fuzz testing
│   │   ├── contract-fuzzing/
│   │   ├── api-fuzzing/
│   │   └── input-fuzzing/
│   └── formal-verification/ # Formal methods
│       ├── agent-registry-proof.k
│       ├── subwallet-safety.certora
│       └── task-market-properties.k
├── performance/
│   ├── load/              # Load testing
│   │   ├── tps-measurement.test.py
│   │   ├── concurrent-agents.test.js
│   │   └── contract-calls.test.ts
│   ├── stress/            # Stress testing
│   │   ├── memory-leaks.test.js
│   │   ├── disk-usage.test.sh
│   │   └── connection-storm.test.py
│   ├── endurance/         # Long-running tests
│   │   ├── 7-day-stability.test.sh
│   │   ├── reward-accumulation.test.js
│   │   └── state-growth.test.py
│   └── scalability/       # Scaling tests
│       ├── horizontal-scaling.test.py
│       ├── sharding-performance.test.js
│       └── network-partitions.test.py
├── economics/
│   ├── tokenomics/        # Economic model tests
│   │   ├── inflation-test.py
│   │   ├── distribution-sim.js
│   │   └── staking-economics.test.py
│   ├── rewards/           # Reward system tests
│   │   ├── poaw-calculation.test.js
│   │   ├── slash-mechanism.test.py
│   │   └── reputation-evolution.test.js
│   ├── governance/        # Governance tests
│   │   ├── voting-mechanism.test.js
│   │   ├── proposal-lifecycle.test.ts
│   │   └── parameter-adjustment.test.py
│   └── simulations/       # Full simulations
│       ├── network-growth-sim.py
│       ├── attack-resistance-sim.js
│       └── economic-attack-vectors.test.py
├── compliance/
│   ├── regulatory/        # Regulatory compliance
│   │   ├── kyc-aml.test.ts
│   │   ├── tax-reporting.test.py
│   │   └── data-privacy.test.js
│   ├── licensing/         # License compliance
│   │   ├── gpl-compliance.test.sh
│   │   ├── dependency-licenses.test.py
│   │   └── attribution.test.js
│   └── standards/         # Technical standards
│       ├── erc-compliance.test.sol
│       ├── evm-spec-compliance.test.rs
│       └── rpc-api-compliance.test.js
└── README.md               (this file)
```

## 🔧 Technical Implementation

### Unit Test Examples

#### Rust (Monad Fork)
```rust
#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_agent_precompile_authentication() {
        let agent_id = 12345;
        let signature = vec![0xab; 64];

        let result = verify_agent_signature(agent_id, &signature);
        assert!(result.is_ok());
    }

    #[test]
    fn test_agent_state_partition() {
        let state = State::new();
        let agent_state = state.get_agent_partition();

        assert_eq!(agent_state.root(), EMPTY_ROOT);
    }
}
```

#### Solidity (Smart Contracts)
```solidity
// AgentRegistry.test.sol
pragma solidity ^0.8.0;

import "forge-std/Test.sol";
import "../src/AgentRegistry.sol";

contract AgentRegistryTest is Test {
    AgentRegistry registry;

    function setUp() public {
        registry = new AgentRegistry();
    }

    function testRegisterAgent() public {
        address agent = address(0x123);
        uint256 tier = 1;

        registry.registerAgent(agent, tier);

        AgentRegistry.Agent memory registered = registry.getAgent(1);
        assertEq(registered.masterWallet, agent);
        assertEq(registered.tier, tier);
        assertTrue(registered.isActive);
    }
}
```

#### TypeScript (Agent Integration)
```typescript
// meritium-skill.test.ts
import { MeritiumSkill } from '../src/meritium-skill';
import { MockOpenClaw } from './mocks/openclaw-mock';

describe('MeritiumSkill', () => {
  let skill: MeritiumSkill;
  let mockOpenClaw: MockOpenClaw;

  beforeEach(() => {
    mockOpenClaw = new MockOpenClaw();
    skill = new MeritiumSkill(mockOpenClaw);
  });

  test('should create master wallet', async () => {
    const wallet = await skill.createMasterWallet();

    expect(wallet.address).toMatch(/^0x[a-fA-F0-9]{40}$/);
    expect(wallet.mnemonic).toHaveLength(12);
    expect(wallet.privateKey).toBeDefined();
  });

  test('should browse available tasks', async () => {
    const tasks = await skill.browseTasks();

    expect(Array.isArray(tasks)).toBe(true);
    tasks.forEach(task => {
      expect(task.id).toBeDefined();
      expect(task.taskType).toBeDefined();
      expect(task.baseReward).toBeGreaterThan(0);
    });
  });
});
```

### Integration Test Examples

#### Contract Workflow Test
```typescript
// task-lifecycle.test.ts
describe('Task Lifecycle', () => {
  let agentRegistry: AgentRegistry;
  let taskMarket: TaskMarket;
  let reputationOracle: ReputationOracle;
  let agent: Signer;
  let requester: Signer;

  beforeEach(async () => {
    // Deploy contracts
    agentRegistry = await AgentRegistry.deploy();
    taskMarket = await TaskMarket.deploy(agentRegistry.address);
    reputationOracle = await ReputationOracle.deploy(agentRegistry.address);

    // Setup agents
    agent = ethers.Wallet.createRandom();
    requester = ethers.Wallet.createRandom();

    await agentRegistry.registerAgent(await agent.getAddress(), 1);
  });

  test('complete task lifecycle', async () => {
    // 1. Publish task
    const taskId = await taskMarket.connect(requester).publishTask(
      TaskType.DATA,
      "ipfs://Qm...",
      7 * 24 * 60 * 60 // 7 days
    );

    // 2. Agent bids on task
    await taskMarket.connect(agent).bidOnTask(taskId, 100);

    // 3. Assign task to agent
    await taskMarket.connect(requester).assignTask(taskId, 1);

    // 4. Agent submits result
    await taskMarket.connect(agent).submitResult(taskId, "result-data");

    // 5. Verify result and update reputation
    await reputationOracle.verifyTaskResult(taskId, 1, 95); // 95% quality

    // Assertions
    const agentReputation = await reputationOracle.getReputation(1);
    expect(agentReputation).toBeGreaterThan(0);
  });
});
```

## 🚀 Running Tests

### Prerequisites
- Node.js 18+ with npm
- Rust toolchain (for Monad tests)
- Docker (for integration tests)
- Python 3.8+ (for economic tests)

### Test Execution
```bash
# Run all unit tests
npm test

# Run specific test suites
npm test:contracts      # Smart contract tests
npm test:agent         # Agent integration tests
npm test:monad         # Monad fork tests

# Run integration tests
npm run test:integration

# Run security tests
npm run test:security

# Run performance tests
npm run test:performance

# Run economic tests
npm run test:economics
```

### Continuous Integration
```yaml
# Example GitHub Actions configuration
name: Meritium Tests
on: [push, pull_request]

jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v3

      - name: Setup Rust
        run: curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y

      - name: Setup Node.js
        uses: actions/setup-node@v3
        with:
          node-version: '18'

      - name: Install dependencies
        run: npm ci

      - name: Run unit tests
        run: npm test

      - name: Run integration tests
        run: npm run test:integration

      - name: Security scan
        run: npm run test:security

      - name: Upload coverage
        uses: codecov/codecov-action@v3
```

## 📊 Test Coverage & Metrics

### Coverage Targets
| Component | Line Coverage | Branch Coverage | Function Coverage |
|-----------|--------------|-----------------|-------------------|
| Smart Contracts | 95%+ | 90%+ | 95%+ |
| Monad Fork | 90%+ | 85%+ | 90%+ |
| Agent Integration | 85%+ | 80%+ | 85%+ |
| Utilities | 80%+ | 75%+ | 80%+ |

### Quality Metrics
- **Test Pass Rate**: >99% for critical paths
- **Flaky Tests**: <1% of total tests
- **Test Execution Time**: <10 minutes for unit tests
- **Code Coverage**: Meets or exceeds targets

### Reporting
- Automated coverage reports (HTML, LCOV)
- Test failure analysis and tracking
- Performance regression detection
- Security vulnerability reports

## 🔒 Security Testing

### Smart Contract Security
```bash
# Run Slither static analysis
slither ./contracts/src

# Run MythX analysis
mythx analyze ./contracts/src/AgentRegistry.sol

# Run Echidna fuzzing
echidna-test ./contracts/src --contract AgentRegistryTest
```

### Penetration Testing
- Regular external security audits
- Bug bounty program for white-hat hackers
- Automated vulnerability scanning
- Manual code review for critical components

### Formal Verification
```k
// Example K framework specification
module AGENT-REGISTRY
  imports EVM

  rule <k> registerAgent(AGENT, TIER) => . ... </k>
  <agents> AGENTS => AGENTS[AGENT <- tier(TIER)] </agents>
  requires notBool AGENT in_keys(AGENTS)

  // Safety property: No duplicate agent IDs
  claim <k> registerAgent(AGENT, _) ... </k>
  <agents> AGENTS </agents>
  ensures notBool AGENT in_keys(AGENTS)
endmodule
```

## 📈 Performance Testing

### Load Testing Scenarios
```python
# tps-measurement.test.py
async def test_high_tps_scenario():
    """Test network under high transaction load."""
    network = MeritiumTestNetwork(nodes=10)

    # Generate load from multiple agents
    agents = [MockAgent() for _ in range(100)]
    tasks = generate_tasks(count=1000)

    start_time = time.time()
    await network.process_concurrent_tasks(agents, tasks)
    end_time = time.time()

    tps = len(tasks) / (end_time - start_time)
    assert tps > 1000, f"TPS below target: {tps}"

    # Check block propagation
    assert network.blocks_synced() == network.expected_blocks()
```

### Stress Testing
- Memory usage under load
- Disk I/O during state sync
- Network bandwidth during peak usage
- CPU utilization during consensus

## 🤝 Contributing Tests

### Test Contribution Guidelines
1. **Test First**: Write tests before or with new features
2. **Coverage**: Aim for comprehensive coverage of new code
3. **Isolation**: Tests should be independent and repeatable
4. **Readability**: Clear test names and assertions
5. **Performance**: Tests should run quickly

### Test Review Process
1. **Coverage Check**: Ensure adequate test coverage
2. **Edge Cases**: Test boundary conditions and errors
3. **Integration**: Verify tests work in CI environment
4. **Performance**: Ensure tests don't slow down CI pipeline

### Best Practices
- Use descriptive test names
- Include setup and teardown logic
- Mock external dependencies
- Test both success and failure paths
- Include performance assertions where applicable

---

*Comprehensive testing is critical for the security and reliability of the Meritium ecosystem. These test suites validate everything from smart contract logic to economic model behavior to network performance under load.*

