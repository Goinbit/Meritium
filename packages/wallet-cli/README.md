# Meritium Master Wallet CLI

🔐 Command-line tool for generating and managing Meritium Master Wallets locally.

Meritium 主钱包命令行工具 - 完全本地生成和管理

## Features

- **BIP39 + BIP44 HD Wallets** - Industry-standard key derivation
- **Local Key Generation** - All cryptography happens on your machine
- **Encrypted Storage** - AES-128-CTR + scrypt encryption
- **Security First** - No private keys ever leave your device
- **Multi-wallet Support** - Manage multiple wallets from one keystore
- **Agent ID Generation** - Automatic Keccak256-based Agent ID creation

## Installation

```bash
npm install -g @meritium/wallet-cli
```

Or build from source:

```bash
cd packages/wallet-cli
npm install
npm run build
```

## Quick Start

### Generate a New Wallet

```bash
meritium-wallet generate
```

This will:
1. Generate a new 12-word BIP39 mnemonic phrase
2. Derive the address using BIP44 path: `m/44'/888'/0'/0/0`
3. Display your wallet information
4. Ask if you want to save it encrypted to the keystore

**Important**: Write down your mnemonic phrase and store it securely offline!

### View Saved Wallets

```bash
meritium-wallet list
```

Shows all wallets in your keystore with addresses and creation dates.

### Display Wallet Information

```bash
meritium-wallet info <wallet-name>
```

Shows address, public key, and optionally private key (requires password).

### Import from Mnemonic

```bash
meritium-wallet import "word1 word2 word3 ... word12"
```

Recover a wallet from a 12 or 24-word BIP39 mnemonic phrase.

### Export as Keystore JSON

```bash
meritium-wallet export <wallet-name> -o wallet.json
```

Export encrypted keystore for backup or import elsewhere.

### Sign Messages

```bash
meritium-wallet sign <wallet-name> "Message to sign"
```

Sign arbitrary messages for authentication or verification.

### Delete Wallet

```bash
meritium-wallet delete <wallet-name>
```

Securely remove wallet from keystore.

## Architecture

### Master Wallet Model

```
User
 └── Master Wallet (EOA)
       └── Sub-Wallet (Smart Contract)
             ├── Gas spending limit
             └── Whitelisted contracts
```

**Master Wallet:**
- Regular Ethereum EOA (Externally Owned Account)
- Controlled by user's private key
- Never used directly for transactions on-chain
- Full custody and control

**Sub-Wallet:**
- Smart contract account created by OpenClaw
- Holds the actual funds
- Limited permissions (gas limit, contract whitelist)
- Can only transfer back to Master Wallet

### Key Derivation Path

Meritium uses standard BIP44 with custom coin type:

```
m/44'/888'/0'/0/0
           ↑
      Coin Type: 888
      (Meritium mainnet)
```

## Security Practices

### Password Requirements

The CLI enforces strong passwords:
- Minimum 8 characters (12+ recommended)
- Must include uppercase, lowercase, digits, and symbols
- Checked against common weak patterns

### Keystore Location

Wallets are stored in: `~/.meritium/keystores/`

File permissions: `0600` (owner-only read/write)

### Encryption

- Algorithm: AES-128-CTR
- Key derivation: scrypt (N=262144, r=8, p=1)
- Standard: Ethereum Keystore V4 format

### Agent ID

Generated as: `keccak256(address)`

This creates a unique, deterministic identifier for your Agent in the Meritium DAO.

## Common Tasks

### Create and Export Wallet

```bash
# Generate new wallet
meritium-wallet generate -n "my_agent"

# Export as JSON for backup
meritium-wallet export my_agent -o backup.json

# Keep backup in secure location (safe, hardware key, etc.)
```

### Recover Wallet from Mnemonic

```bash
# Recover wallet
meritium-wallet import "your mnemonic phrase here"

# Save to keystore with password
# Follow the prompts
```

### Sign Message for Authentication

```bash
# Sign a challenge message
meritium-wallet sign my_agent "login_challenge_12345"

# Use the signature to authenticate with the network
```

### Check Wallet Balance

```bash
# Get wallet info including address
meritium-wallet info my_agent

# Use the address with a blockchain explorer or RPC call
curl https://rpc.meritium.io \
  -X POST \
  -H "Content-Type: application/json" \
  -d '{
    "jsonrpc": "2.0",
    "method": "eth_getBalance",
    "params": ["0xYOUR_ADDRESS", "latest"],
    "id": 1
  }'
```

## Library Usage

You can also use the wallet functions programmatically:

```typescript
import {
  MeritiumWallet,
  KeystoreManager,
  validatePassword,
  validateMnemonic,
} from "@meritium/wallet-cli";

// Generate new wallet
const wallet = MeritiumWallet.generate();
console.log(wallet.getAddress());
console.log(wallet.getMnemonic());
console.log(wallet.generateAgentId());

// Import from mnemonic
const imported = MeritiumWallet.fromMnemonic(
  "word1 word2 ... word12"
);

// Encrypt and save
const keystore = new KeystoreManager();
const password = "strong_password_123";
await keystore.saveWallet(wallet, password, "my_wallet");

// Load later
const loaded = await keystore.loadWallet("my_wallet", password);
console.log(loaded.getAddress());

// Clean up
wallet.destroy();
```

## Troubleshooting

### "Invalid password" error

The password you entered doesn't match the one used to encrypt the wallet. Try again with the correct password.

### "Wallet not found" error

The wallet name doesn't exist in your keystore. Check:
```bash
meritium-wallet list
```

### Lost mnemonic phrase

If you exported your keystore JSON, you can recover by:
1. Deleting the broken wallet file
2. Importing from the keystore JSON file

Without a backup, the wallet is lost.

### Permissions error on keystore

Make sure `~/.meritium/keystores/` has correct permissions:
```bash
chmod 700 ~/.meritium/keystores
chmod 600 ~/.meritium/keystores/*.json
```

## Project Structure

```
wallet-cli/
├── src/
│   ├── cli.ts        # Commander CLI commands (200+ lines)
│   ├── wallet.ts     # MeritiumWallet core class (300+ lines)
│   ├── keystore.ts   # KeystoreManager for file storage (150+ lines)
│   ├── security.ts   # Password validation, utilities (100+ lines)
│   └── index.ts      # Library exports
├── tsconfig.json
├── package.json
└── README.md
```

## Integration with Meritium SDK

Use the wallet CLI to generate keys, then use the SDK for on-chain operations:

```typescript
import { MeritiumClient } from "@meritium/sdk";
import { KeystoreManager } from "@meritium/wallet-cli";

// Load wallet from keystore
const keystore = new KeystoreManager();
const wallet = await keystore.loadWallet("my_agent", "password");
const privateKey = wallet.getPrivateKey();

// Use with SDK
const client = await MeritiumClient.connect(
  {
    chainId: 888,
    rpcUrl: "https://testnet-rpc.meritium.io",
    contracts: { /* ... */ },
  },
  privateKey
);

// Now use client.agents, client.tasks, etc.
const agentInfo = await client.agents.getAgent(wallet.generateAgentId());
```

## Warnings

⚠️ **CRITICAL SECURITY WARNINGS:**

1. **NEVER** share your mnemonic phrase
2. **NEVER** share your private key
3. **NEVER** use passwords you've used elsewhere
4. **NEVER** store passwords in plain text
5. **ALWAYS** back up your mnemonic in a secure location
6. **ALWAYS** use strong, unique passwords

If your private key is compromised, an attacker can steal all your funds.

## API Reference

See TypeScript source files for complete API documentation:
- `wallet.ts` - MeritiumWallet class
- `keystore.ts` - KeystoreManager class
- `security.ts` - Validation and security utilities

## License

MIT License - See LICENSE file

## Support

For issues, questions, or contributions:
- GitHub: https://github.com/meritium/meritium-sdk
- Docs: https://meritium.io/docs
- Discord: https://discord.gg/meritium
