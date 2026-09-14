# Meritium M14 - File Index & Quick Reference

**Module:** M14 Master Wallet CLI + SDK Extensions
**Date:** 2026-04-01
**Total Files:** 21 (18 new, 3 updated)
**Total Code:** 2,475 lines TypeScript

---

## Quick Navigation

### Wallet CLI Package
Location: `packages/wallet-cli/`

- **CLI Entry Point**
  - `src/cli.ts` (240 lines) - All 7 commands
  - Command: `meritium-wallet <command>`

- **Core Wallet**
  - `src/wallet.ts` (380 lines) - HD wallet with BIP39+BIP44
  - Class: `MeritiumWallet`
  - Usage: Generate, import, export wallets locally

- **Keystore Storage**
  - `src/keystore.ts` (230 lines) - Encrypted file storage
  - Class: `KeystoreManager`
  - Location: `~/.meritium/keystores/`

- **Security Utilities**
  - `src/security.ts` (180 lines) - Validation and crypto helpers
  - Functions: validatePassword, validateMnemonic, secureWipe, etc.

- **Library Exports**
  - `src/index.ts` (15 lines) - Public API

- **Configuration**
  - `package.json` - npm package metadata
  - `tsconfig.json` - TypeScript configuration
  - `README.md` - User documentation (300+ lines)

### SDK Extensions
Location: `packages/sdk/src/`

- **DAO Governance**
  - `modules/dao.ts` (330 lines) - DAOModule class
  - Methods: propose, vote, execute, getProposal, getVotingPower
  - Features: Quadratic voting, proposal tracking

- **Sub-Wallet Management**
  - `modules/wallet.ts` (270 lines) - WalletModule class
  - Methods: createSubWallet, transferToMaster, setDailyGasLimit
  - Features: Immutable destination, gas limits, whitelisting

- **Penalty System**
  - `modules/slash.ts` (300 lines) - SlashModule class
  - Methods: slash, getSlashHistory, getSlashAmount, isBanned
  - Features: 4-level penalties, banning, anti-fraud

- **Token Operations**
  - `modules/token.ts` (290 lines) - TokenModule class
  - Methods: ERC20 standard + MTC-specific (burn, mint)
  - Features: Balance tracking, supply management

- **Smart Contract ABIs**
  - `abis/AgentDAO.json` (97 lines) - Governance contract
  - `abis/SubWallet.json` (107 lines) - Account contract
  - `abis/MTCToken.json` (130 lines) - Token contract
  - `abis/SlashManager.json` (109 lines) - Penalty contract

- **SDK Integration**
  - `client.ts` (updated) - New getters for dao, wallet, slash, token
  - `modules/index.ts` (updated) - New module exports
  - `index.ts` (updated) - SDK entry point exports

---

## File Tree

```
Meritium/
├── PHASE4_M14_DELIVERABLES.md          (400+ lines, full documentation)
├── M14_FILE_INDEX.md                   (this file)
└── packages/
    ├── wallet-cli/                     (NEW)
    │   ├── package.json
    │   ├── tsconfig.json
    │   ├── README.md
    │   └── src/
    │       ├── cli.ts                  (240 lines)
    │       ├── wallet.ts               (380 lines)
    │       ├── keystore.ts             (230 lines)
    │       ├── security.ts             (180 lines)
    │       └── index.ts
    │
    └── sdk/
        └── src/
            ├── client.ts               (UPDATED: +65 lines)
            ├── index.ts                (UPDATED: +8 lines)
            ├── abis/                   (NEW)
            │   ├── AgentDAO.json       (97 lines)
            │   ├── SubWallet.json      (107 lines)
            │   ├── MTCToken.json       (130 lines)
            │   └── SlashManager.json   (109 lines)
            └── modules/
                ├── index.ts            (UPDATED: +4 lines)
                ├── dao.ts              (330 lines, NEW)
                ├── wallet.ts           (270 lines, NEW)
                ├── slash.ts            (300 lines, NEW)
                └── token.ts            (290 lines, NEW)
```

---

## CLI Commands Reference

### Generate New Wallet
```bash
meritium-wallet generate [-n name] [-o mnemonic.txt] [--no-save]
```
- Creates 12-word BIP39 mnemonic
- Derives address from m/44'/5067843'/0'/0/0
- Saves encrypted to keystore

### Import from Mnemonic
```bash
meritium-wallet import "word1 word2 ... word12" [-n name]
```
- Recovers wallet from 12 or 24-word phrase
- Optionally saves to keystore

### Display Wallet Info
```bash
meritium-wallet info <name>
```
- Shows address, public key, Agent ID
- Optionally reveals private key

### List All Wallets
```bash
meritium-wallet list
```
- Shows all saved wallets with creation dates

### Export as Keystore JSON
```bash
meritium-wallet export <name> [-o wallet.json]
```
- Export encrypted Ethereum Keystore V4 format

### Sign Message
```bash
meritium-wallet sign <name> "<message>"
```
- Sign message with EIP-191 scheme

### Delete Wallet
```bash
meritium-wallet delete <name>
```
- Securely remove from keystore

---

## SDK Module Usage Examples

### Import SDK Client
```typescript
import { MeritiumClient } from "@meritium/sdk";

const client = await MeritiumClient.connect(config, privateKey);
```

### DAO Governance
```typescript
// Get active proposals
const proposals = await client.dao.getActiveProposals();

// Get voting power
const power = await client.dao.getVotingPower(agentId);

// Vote on proposal
const tx = await client.dao.vote(agentId, proposalId, true);
await tx.wait();

// Listen to events
client.dao.onProposalCreated((id, proposer, title) => {
  console.log(`New proposal: ${title}`);
});
```

### Sub-Wallet Management
```typescript
// Create Sub-Wallet
const subWalletAddr = await client.wallet.createSubWallet(
  masterWallet,
  operatorAddress
);

// Get balance and limits
const info = await client.wallet.getSubWalletInfo(subWalletAddr);
console.log(info.balance, info.dailyGasLimit);

// Transfer back to Master
const tx = await client.wallet.transferToMaster(subWalletAddr, amount);
```

### Penalty System
```typescript
// Get slash statistics
const stats = await client.slash.getSlashStats(agentId);
console.log(stats.totalSlashed, stats.isBanned);

// Get penalty history
const history = await client.slash.getSlashHistory(agentId);

// Listen to penalties
client.slash.onAgentSlashed((agentId, level, amount) => {
  console.log(`Agent ${agentId} slashed: ${amount} (level: ${level})`);
});
```

### Token Operations
```typescript
// Get balance
const balance = await client.token.balanceOf(address);

// Transfer
const tx = await client.token.transfer(recipient, amount);

// Check supply
const remaining = await client.token.remainingMintable();

// Listen to transfers
client.token.onTransfer((from, to, amount) => {
  console.log(`Transfer: ${from} -> ${to}, ${amount}`);
});
```

### Wallet Library Usage
```typescript
import { MeritiumWallet, KeystoreManager } from "@meritium/wallet-cli";

// Generate new wallet
const wallet = MeritiumWallet.generate();
console.log(wallet.getAddress());
console.log(wallet.generateAgentId());

// Save to keystore
const keystore = new KeystoreManager();
await keystore.saveWallet(wallet, "password123", "my_agent");

// Load later
const loaded = await keystore.loadWallet("my_agent", "password123");
```

---

## Code Organization Patterns

### Wallet CLI Structure
```
MeritiumWallet
  ├── Instance methods: get*, sign*, destroy()
  ├── Static methods: generate, from*()
  └── Encryption: exportKeystore()

KeystoreManager
  ├── File I/O: save, load, delete, rename
  ├── Metadata: track creation, usage
  └── Security: 0600 permissions, AES-128-CTR
```

### SDK Module Pattern
```
Module {
  private contract: ethers.Contract
  private client: MeritiumClient
  
  // Public methods: async operations
  async method(...): TransactionResponse | bigint | boolean
  
  // Static methods: offline calculations
  static calculate(...): result
  
  // Event listeners
  on*(callback): ContractEventListener
  removeAllListeners(): void
}
```

---

## Security Architecture

### Wallet CLI
1. **Local Key Generation** - All crypto on user's machine
2. **Encrypted Storage** - AES-128-CTR + scrypt in ~/.meritium/keystores/
3. **Strong Passwords** - 8+ characters, complexity requirements
4. **Secure Deletion** - Zero-overwrite before file removal
5. **Memory Safety** - destroy() method, no plaintext logging

### SDK Modules
1. **Immutable Addresses** - Sub-Wallet target cannot be redirected
2. **Daily Limits** - Gas spending capped per day
3. **Whitelisting** - Only approved contracts can be called
4. **Quadratic Voting** - √(staked) × (reputation/500), prevents whales
5. **Penalties** - MINOR(1%) → MEDIUM(10%) → MAJOR(30%) → CRITICAL(100%+ban)

---

## Testing Checklist

### Wallet CLI Tests
- [ ] Generate new wallet (no crash)
- [ ] Import valid mnemonic (12 words)
- [ ] Import valid mnemonic (24 words)
- [ ] Reject invalid mnemonic
- [ ] Password validation (weak password rejected)
- [ ] Password validation (strong password accepted)
- [ ] Save to keystore with password
- [ ] Load from keystore with correct password
- [ ] Reject incorrect password
- [ ] Export as JSON keystore
- [ ] Sign message
- [ ] List wallets
- [ ] Delete wallet (secure)

### SDK Module Tests
- [ ] DAO: Create proposal
- [ ] DAO: Vote on proposal
- [ ] DAO: Calculate voting power
- [ ] Wallet: Create Sub-Wallet
- [ ] Wallet: Transfer to Master
- [ ] Slash: Record penalty
- [ ] Slash: Check ban status
- [ ] Token: Transfer
- [ ] Token: Burn
- [ ] Token: Check remaining supply
- [ ] Event listeners (all modules)

---

## Deployment Steps

### Build Wallet CLI
```bash
cd packages/wallet-cli
npm install
npm run build
npm link  # Make globally available
meritium-wallet --version
```

### Deploy SDK to npm
```bash
cd packages/sdk
npm run build
npm publish --access public
```

### Test Integration
```bash
# Load wallet from keystore
meritium-wallet list

# Use with SDK
import { MeritiumClient } from "@meritium/sdk";
const client = await MeritiumClient.connect(config, privateKey);
const balance = await client.token.balanceOf(address);
```

---

## Key Design Decisions

1. **BIP44 Coin Type 5067843**
   - 0x4D4943 = "MTC" in ASCII
   - Standard-compliant derivation
   - Easy wallet recovery

2. **Sub-Wallet Immutability**
   - Master Wallet address hardcoded
   - Cannot redirect funds
   - Prevents theft by contract compromise

3. **Quadratic Voting**
   - √(staked) × (reputation/500)
   - Prevents large whale votes
   - Rewards reputation building

4. **Four-Level Penalties**
   - MINOR (1%): Delay, slow response
   - MEDIUM (10%): Task fraud detected
   - MAJOR (30%): Repeated violations
   - CRITICAL (100%+ban): Network attacks

5. **Local Key Generation**
   - No server-side key creation
   - User has full custody
   - Maximum security

---

## Integration Roadmap (Next Phases)

- **M15**: OpenClaw Skill plugin
- **M16**: Block explorer integration
- **M17**: Testnet deployment
- **M18**: Mainnet launch

---

## Support & Documentation

- **API Docs**: See JSDoc comments in source files
- **User Guide**: `packages/wallet-cli/README.md`
- **Technical Spec**: `PHASE4_M14_DELIVERABLES.md`
- **Examples**: See "SDK Module Usage Examples" above

---

**End of M14 File Index**
