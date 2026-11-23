# Deployment Evidence Specification

- **Date**: 2026-11-13
- **Trigger**: `check-contract-artifacts.sh` found that `contracts/broadcast/MainnetDeploy.s.sol/888/run-latest.json` contains only Anvil/Hardhat deterministic CREATE addresses → **not valid mainnet deployment evidence**.
- **Goal**: Define what constitutes *trustworthy* deployment evidence so that local/test/mainnet artifacts cannot be confused, and so reviewers can independently verify claims.

## 1. Artifact classification (mandatory)

Every deployment artifact must declare exactly one class:

| Class | Meaning | Acceptable as mainnet evidence? |
|---|---|---|
| `local` | Anvil/hardhat local chain (deterministic addresses, chain 31337/1337/888-local) | **No** |
| `devnet` | Project devnet (chain 20260401) | No |
| `testnet` | Public/invite testnet (chain 5067844) | No |
| `mainnet` | Production network (chain 888) | Yes, if evidence complete |

> A broadcast file under `broadcast/MainnetDeploy.s.sol/888/` is **not** by itself evidence of a mainnet deployment. Directory naming is not proof.

## 2. Required evidence fields

```json
{
  "class": "mainnet",
  "network": "mainnet",
  "chain_id": 888,
  "deployed_at": "ISO-8601",
  "commit": "<repo commit>",
  "deploy_script": "contracts/script/MainnetDeploy.s.sol",
  "deployer": {
    "address": "0x...",
    "kind": "key|ledger|kms",
    "attestation": "<signature over deployment hash, optional>"
  },
  "rpc": {
    "url_redacted": "https://***",
    "chain_id_verified": 888,
    "verified_at": "ISO-8601"
  },
  "contracts": [
    {
      "name": "AgentRegistry",
      "address": "0x...",
      "tx_hash": "0x...",
      "block_number": 123,
      "deployer_nonce": 0,
      "code_hash": "0x...",
      "constructor_args_hash": "0x...",
      "verified_on_chain": true
    }
  ],
  "post_conditions": {
    "owner": "0x...",
    "pending_admin": "0x...",
    "pause_state": "unpaused",
    "critical_calls_authorized": true
  },
  "evidence_hash": "0x..."
}
```

## 3. Independent verification steps (reviewer)

For each contract in the record:

1. `eth_getCode(address)` non-empty and matches expected runtime bytecode hash.
2. `eth_getTransactionByHash(tx_hash)` → `from == deployer`, `blockNumber` matches, `to == null` (contract creation).
3. `deployer_nonce` at that block equals recorded nonce (proves CREATE address derivation).
4. `eth_chainId` equals recorded chain id.
5. Constructor args decode matches expected configuration (owners, thresholds).
6. For mainnet: deployer address must be a known/attested address; nonce sequence must be plausible.

## 4. Local-artifact detection (automated)

`check-contract-artifacts.sh` flags addresses matching the Anvil/Hardhat deterministic CREATE sequence. Additional heuristics:

- All addresses in one run are sequential CREATE outputs from a single deployer with low nonces (< 30).
- `deployer` equals a well-known test key address (`0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266`, etc.).
- RPC endpoint is localhost/private and chain id is a common local value.
- `broadcast/*/run-latest.json` exists without a matching `deployments/<network>.json` evidence record.

## 5. Recording procedure

1. Deploy with `--broadcast` to a real network.
2. Immediately capture:
   - `forge script ... --json` output OR parse broadcast
   - `eth_getCode` for each address
   - deployer address/nonce
3. Write `deploy/deployments/<network>-<date>.json` per schema in §2.
4. Run `deploy/scripts/check-contract-artifacts.sh` and archive its output.
5. Optionally sign the record hash with a release key.
6. Never commit private keys or full RPC credentials; redact in the committed record.

## 6. Acceptance for "deployment exists" claims

- [ ] Record class matches claimed network
- [ ] All required fields present
- [ ] On-chain verification steps reproducible by a third party
- [ ] Local-artifact detection does not trigger
- [ ] Contract addresses referenced by docs/SDK match the record

## 7. Current status (2026-11-13)

- `contracts/broadcast/MainnetDeploy.s.sol/888/run-latest.json` → **local/anvil artifact** (flagged).
- `deploy/deployments/local.json` → template only (empty addresses).
- `deploy/deployments/founder-vesting.20260523T050822Z.json` → testnet-era artifact; verify class before reuse.
- **No trustworthy mainnet deployment evidence exists in the repository.**
