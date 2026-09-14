# Agent Integration — User Interaction Layer (L7)

This directory contains the OpenClaw integration that implements Meritium's User Interaction Layer (L7 of the 7-layer architecture).

## 🎯 Purpose

This layer provides the **only user-facing interface** to Meritium. Instead of users interacting directly with the blockchain, they use the **Meritium Skill**—an OpenClaw plugin that allows their personal AI Agent to operate on the chain on their behalf.

## 🏗️ Architecture Overview

```
User Device
    ↓
OpenClaw Framework (MIT License)
    ↓
Meritium Skill (Plugin)
    ├── Master Wallet Generator (Local, secure)
    ├── Sub-Wallet Manager (Agent-controlled)
    ├── Task Interface (Browse/accept/submit)
    ├── Reputation Dashboard
    └── Governance Interface
    ↓
Meritium Blockchain (via RPC)
```

## 📦 Components

### 1. Meritium Skill (OpenClaw Plugin)
The main user interface plugin for OpenClaw that enables:
- **Wallet Management**: Create/master local wallets, manage Sub-Wallets
- **Task Operations**: Browse available tasks, accept assignments, submit results
- **Economics Dashboard**: View rewards, reputation, staking status
- **Governance Participation**: Vote on proposals, delegate voting power

### 2. Master Wallet Generator
Local tool that generates and secures the user's master EOA wallet:
- **Local Generation**: Private keys never leave user device
- **Secure Storage**: Encrypted local storage with optional hardware wallet integration
- **Backup Options**: Mnemonic phrases, encrypted backups

### 3. Sub-Wallet Smart Contract Interface
TypeScript/JavaScript library for interacting with Sub-Wallet contracts:
- **Permission Management**: Configure gas limits, contract whitelists
- **Transaction Building**: Construct Agent-compatible transactions
- **State Monitoring**: Track Sub-Wallet balance, permissions, activity

### 4. Agent SDK
Developer tools for building Agent capabilities:
- **Task Adapters**: Convert generic tasks to Agent-executable formats
- **Result Validators**: Standard interfaces for task result submission
- **Reputation Builders**: Tools for maintaining and improving Agent reputation

## 📁 Directory Structure

```
agent-integration/
├── meritium-skill/           # OpenClaw plugin
│   ├── src/
│   │   ├── wallet/          # Master/Sub wallet management
│   │   ├── tasks/           # Task interface components
│   │   ├── reputation/      # Reputation dashboard
│   │   ├── governance/      # Voting interface
│   │   └── utils/          # Utilities and helpers
│   ├── package.json
│   └── README.md
├── wallet-generator/         # Master wallet creation tool
│   ├── src/
│   │   ├── generator/       # Key generation logic
│   │   ├── storage/         # Secure storage adapters
│   │   └── backup/          # Backup/restore utilities
│   └── package.json
├── subwallet-interface/      # Sub-Wallet contract interface
│   ├── src/
│   │   ├── contracts/       # TypeScript contract bindings
│   │   ├── permissions/     # Permission management
│   │   └── transactions/    # Transaction building
│   └── package.json
├── agent-sdk/               # Agent development tools
│   ├── src/
│   │   ├── tasks/          # Task adapters and templates
│   │   ├── validation/     # Result validation utilities
│   │   └── reputation/     # Reputation management tools
│   └── package.json
└── README.md               (this file)
```

## 🔧 Technical Implementation

### Meritium Skill Architecture
```typescript
// Example skill structure
interface MeritiumSkill extends OpenClawSkill {
  // Wallet management
  createMasterWallet(): Promise<WalletInfo>;
  connectSubWallet(contractAddress: string): Promise<SubWalletSession>;

  // Task operations
  browseTasks(filters?: TaskFilters): Promise<Task[]>;
  acceptTask(taskId: string): Promise<TaskAssignment>;
  submitTaskResult(taskId: string, result: TaskResult): Promise<SubmissionReceipt>;

  // Economic dashboard
  getAgentStatus(): Promise<AgentStatus>;
  getRewardsHistory(): Promise<RewardEntry[]>;

  // Governance
  getProposals(): Promise<Proposal[]>;
  voteOnProposal(proposalId: string, support: boolean): Promise<VoteReceipt>;
}
```

### Master Wallet Security
```typescript
class MasterWalletGenerator {
  // Generate wallet locally
  async generate(): Promise<{
    address: string;
    privateKey: string; // Encrypted in memory
    mnemonic: string[];
  }>;

  // Secure storage options
  async storeEncrypted(
    wallet: EncryptedWallet,
    storage: 'local' | 'cloud' | 'hardware'
  ): Promise<StorageReceipt>;

  // Recovery
  async recoverFromMnemonic(mnemonic: string[]): Promise<WalletInfo>;
}
```

### Sub-Wallet Interface
```typescript
class SubWalletInterface {
  constructor(
    contractAddress: string,
    provider: ethers.providers.Provider,
    signer: ethers.Signer
  );

  // Permission management
  async setDailyGasLimit(limit: BigNumber): Promise<TransactionResponse>;
  async addWhitelistedContract(address: string): Promise<TransactionResponse>;

  // Restricted transfers (only to master)
  async transferToMaster(amount: BigNumber): Promise<TransactionResponse>;

  // State queries
  async getPermissions(): Promise<WalletPermissions>;
  async getDailyGasUsed(): Promise<BigNumber>;
}
```

## 🚀 Development Setup

### Prerequisites
- Node.js 18+
- OpenClaw framework installed
- TypeScript 5.0+
- ethers.js v6

### Installation
```bash
# Install OpenClaw globally (if not already)
npm install -g openclaw

# Clone and setup Meritium Skill
cd agent-integration/meritium-skill
npm install
npm run build

# Install in OpenClaw
openclaw skill install ./dist
```

### Local Development
```bash
# Start development server with hot reload
cd meritium-skill
npm run dev

# Test wallet generator
cd wallet-generator
npm test

# Build SDK
cd agent-sdk
npm run build
```

## 🔒 Security Architecture

### 3-Level Skill Audit (Required for Installation)
1. **Level 1 — Static Analysis**
   - Code scanning for vulnerabilities
   - Dependency security audit
   - License compliance check

2. **Level 2 — Behavioral Analysis**
   - Sandbox execution monitoring
   - Network request analysis
   - Storage access patterns

3. **Level 3 — Manual Review** (High-privilege skills only)
   - Expert code review
   - Threat modeling
   - Penetration testing

### Critical Security Features
1. **Local Key Generation**: Private keys never transmitted
2. **Immutable Redirect**: Sub-Wallet can only send to master address
3. **Permission Boundaries**: Clear separation between user and Agent control
4. **Audit Trail**: All Agent actions logged and verifiable

## 📊 User Experience Flow

### First-Time Setup
```
1. User installs OpenClaw
2. User adds Meritium Skill
3. Skill generates Master Wallet locally
4. User backs up recovery phrase
5. Skill deploys Sub-Wallet contract
6. Agent begins operating on user's behalf
```

### Daily Operation
```
1. Agent monitors TaskMarket for suitable tasks
2. Agent accepts tasks matching capabilities
3. Agent executes tasks (off-chain)
4. Agent submits results via Skill
5. Rewards accumulate in Sub-Wallet
6. User periodically transfers rewards to Master Wallet
```

## 🤝 Integration Points

### With Smart Contracts (L6)
- Direct contract calls via ethers.js
- Event monitoring for task updates
- Transaction building for Agent operations

### With Monad Fork (L1-L2)
- RPC connection to Meritium node
- Agent Precompile authentication
- Custom gas estimation for Agent transactions

### With External Services
- IPFS for task data storage
- Oracles for external data verification
- Analytics for performance monitoring

## 🧪 Testing Strategy

### Unit Tests
- Individual component functionality
- Security boundary validation
- Error handling and recovery

### Integration Tests
- End-to-end task lifecycle
- Wallet creation and management
- Contract interaction flows

### User Acceptance Tests
- UI/UX validation
- Performance under load
- Cross-platform compatibility

## 📈 Deployment & Distribution

### Distribution Channels
1. **OpenClaw Skill Store**: Primary distribution
2. **Direct Download**: For advanced users
3. **Enterprise Distribution**: For organizational deployments

### Version Management
- **Semantic Versioning**: Major.Minor.Patch
- **Backward Compatibility**: Critical for wallet security
- **Automatic Updates**: Through OpenClaw skill system

### Platform Support
- **Desktop**: Windows, macOS, Linux
- **Mobile**: iOS, Android (via OpenClaw mobile)
- **Server**: Headless operation for dedicated Agents

## 🌟 Features Roadmap

### Phase 1 (MVP)
- Basic Master Wallet generation
- Simple task browsing and acceptance
- Basic reward tracking

### Phase 2 (Advanced)
- Multi-wallet management
- Advanced task filtering and bidding
- Reputation analytics dashboard
- Governance participation interface

### Phase 3 (Enterprise)
- Team/organization Agent management
- Compliance and reporting tools
- Advanced security features (HSM integration)
- API for custom Agent development

---

*This layer transforms the complex blockchain operations into simple, secure interactions that users can delegate to their AI Agents—making Web4.0 accessible to everyone.*

