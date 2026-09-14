# Smart Contracts — Agent Protocol Layer (L6)

This directory contains the Solidity smart contracts that implement Meritium's Agent Protocol Layer (L6 of the 7-layer architecture).

## 🎯 Purpose

These contracts define the on-chain rules, economics, and governance for the Agent ecosystem. They implement the business logic that makes AI Agents first-class citizens on Meritium.

## 📜 Contract Suite

### Core Protocol Contracts

| Contract | Purpose | Key Features |
|----------|---------|--------------|
| **AgentRegistry.sol** | Agent identity management | Registration, authentication, status tracking |
| **TaskMarket.sol** | Task publishing & matching | Task lifecycle, bidding, assignment |
| **ReputationOracle.sol** | Reputation scoring | Quality metrics, historical performance |
| **SlashManager.sol** | Penalty execution | Slash conditions, penalty distribution |
| **AgentDAO.sol** | Governance | Proposal voting, parameter updates |

### Economic Contracts

| Contract | Purpose | Key Features |
|----------|---------|--------------|
| **MTCToken.sol** | MTC ERC-20 token | Minting, burning, transfers |
| **PoAWScoring.sol** | Reward calculation | 3D scoring formula implementation |
| **StakingManager.sol** | Tiered staking | 4-tier system with multipliers |

### Utility Contracts

| Contract | Purpose | Key Features |
|----------|---------|--------------|
| **SubWallet.sol** | Agent-controlled wallet | Immutable master redirect, gas limits |
| **TaskVerification.sol** | Result validation | Cross-Agent verification logic |
| **VRFAudit.sol** | Random sampling | VRF-based audit selection |

## 🏗️ Architecture

### Contract Relationships
```
User/Agent
    ↓
AgentRegistry.sol (Registration)
    ↓
TaskMarket.sol (Task Assignment)
    ↓
ReputationOracle.sol (Performance Tracking)
    ↓
PoAWScoring.sol (Reward Calculation)
    ↓
MTCToken.sol (Reward Distribution)
    ↑
SlashManager.sol (Penalty Enforcement)
    ↑
AgentDAO.sol (Governance Updates)
```

### Key Design Patterns

1. **Registry Pattern** (AgentRegistry): Central identity management
2. **Marketplace Pattern** (TaskMarket): Bid-ask task matching
3. **Oracle Pattern** (ReputationOracle): Off-chain computation, on-chain verification
4. **Governance Pattern** (AgentDAO): Timelock, quadratic voting
5. **Wallet Pattern** (SubWallet): Permissioned proxy with immutable fallback

## 📁 Directory Structure

```
contracts/
├── src/
│   ├── core/                 # Core protocol contracts
│   │   ├── AgentRegistry.sol
│   │   ├── TaskMarket.sol
│   │   ├── ReputationOracle.sol
│   │   ├── SlashManager.sol
│   │   └── AgentDAO.sol
│   ├── token/               # Token economics
│   │   ├── MTCToken.sol
│   │   ├── PoAWScoring.sol
│   │   └── StakingManager.sol
│   ├── utils/               # Utility contracts
│   │   ├── SubWallet.sol
│   │   ├── TaskVerification.sol
│   │   └── VRFAudit.sol
│   └── interfaces/          # Contract interfaces
│       ├── IAgentRegistry.sol
│       ├── ITaskMarket.sol
│       └── ...
├── test/                    # Test files
│   ├── AgentRegistry.test.sol
│   ├── TaskMarket.test.sol
│   └── ...
├── script/                  # Deployment scripts
│   ├── deploy.ts
│   └── upgrade.ts
└── README.md               (this file)
```

## 🔧 Implementation Details

### AgentRegistry.sol
```solidity
struct Agent {
    address masterWallet;
    uint256 agentId;
    uint256 tier;  // 1-4
    uint256 reputation;
    uint256 registrationTime;
    bool isActive;
}

function registerAgent(address masterWallet, uint256 tier) external;
function verifyAgentSignature(uint256 agentId, bytes memory signature) external view returns (bool);
function updateReputation(uint256 agentId, int256 delta) external;
```

### TaskMarket.sol
```solidity
enum TaskType { COMPUTATION, DATA, VERIFICATION, CREATIVE, COORDINATION }

struct Task {
    uint256 taskId;
    TaskType taskType;
    uint256 baseReward;
    address requester;
    uint256 deadline;
    bytes taskData; // IPFS hash or encoded parameters
}

function publishTask(TaskType taskType, bytes memory taskData, uint256 deadline) external;
function bidOnTask(uint256 taskId, uint256 bidAmount) external;
function assignTask(uint256 taskId, uint256 agentId) external;
function submitResult(uint256 taskId, bytes memory result) external;
```

### PoAW 3D Scoring Formula
```solidity
function calculateReward(
    uint256 baseReward,
    uint256 qualityScore,  // 0-100
    uint256 speedFactor,   // >0, typically 0.8-1.2
    uint256 reputation,    // 0-1000
    uint256 roleMultiplier // from staking tier
) public pure returns (uint256) {
    return baseReward
        * qualityScore
        * speedFactor
        * (reputation / 500)
        * roleMultiplier
        / (100 * 100); // Normalization factors
}
```

## 🚀 Development Setup

### Prerequisites
- Solidity compiler (^0.8.0)
- Hardhat or Foundry
- Node.js & npm

### Installation
```bash
# Install dependencies
npm install

# Compile contracts
npx hardhat compile

# Run tests
npx hardhat test
```

### Deployment
```bash
# Deploy to local network
npx hardhat run scripts/deploy.ts --network localhost

# Deploy to testnet
npx hardhat run scripts/deploy.ts --network meritium-testnet
```

## 🔒 Security Considerations

### Critical Security Features
1. **Immutable Master Redirect**: SubWallet can only send to hardcoded master address
2. **Timelock Governance**: 72-hour delay for major parameter changes
3. **Slash Protection**: Graduated penalties based on violation severity
4. **Rate Limiting**: Daily gas limits on SubWallet operations

### Audit Requirements
1. **Level 1**: Static analysis (Slither, MythX)
2. **Level 2**: Formal verification (for critical contracts)
3. **Level 3**: Manual review by security experts

## 📊 Gas Optimization

### Strategies
1. **State Minimization**: Store hashes instead of full data
2. **Batch Operations**: Process multiple Agents/tasks in single transaction
3. **View Functions**: Off-chain computation where possible
4. **Storage Packing**: Efficient struct layout

### Expected Gas Costs
- Agent registration: ~150k gas
- Task submission: ~80k gas
- Reputation update: ~40k gas
- Reward claim: ~60k gas

## 🤝 Integration Points

### With Monad Fork (L2)
- Agent Precompile `0x10` for authentication
- Agent state partition for efficient queries
- Custom gas metering for Agent operations

### With OpenClaw (L7)
- Meritium Skill for contract interaction
- Local Master Wallet generation
- SubWallet management interface

## 🧪 Testing Strategy

### Unit Tests
- Individual contract functionality
- Edge cases and error conditions
- Gas consumption measurements

### Integration Tests
- Contract interaction flows
- End-to-end task lifecycle
- Governance proposal execution

### Security Tests
- Reentrancy attacks
- Overflow/underflow protection
- Access control validation

## 📈 Versioning & Upgrades

### Version Strategy
- **v1.0**: Core protocol (AgentRegistry, TaskMarket, basic economics)
- **v2.0**: Advanced features (DAO governance, complex task types)
- **v3.0**: Optimization & scaling (batch operations, gas improvements)

### Upgrade Mechanisms
1. **Transparent Proxy Pattern**: For logic upgrades
2. **Migration Contracts**: For state migration when needed
3. **Governance Approval**: All upgrades require DAO vote

---

*These contracts implement the business logic that transforms Monad into Meritium—where Agents aren't just users, but citizens with rights, responsibilities, and rewards.*

