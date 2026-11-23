# Deployment artifacts

This directory contains deployment records for Meritium environments.

## Files

| File | Class | Notes |
|---|---|---|
| `local.json` | template | Empty-address template for local/dev runs. |
| `founder-vesting.<ts>.json` | devnet/testnet record | Founder vesting deployment (chain 20260401). Verify fields before reuse. |
| `*.evidence.json` | evidence record | Records generated per `reports/audit/2026-11-11/deployment-evidence-spec.md`. |

## Rules

- A forge `broadcast/*/run-latest.json` is **not** proof of a real network deployment.
- For any claimed mainnet/testnet deployment, create an evidence record with `deploy/scripts/record-deployment-evidence.sh` and complete on-chain verification.
- Records with `class=local-suspected` or `rpc.chain_id_verified=false` are **not** acceptable as mainnet evidence.
- Do not commit private keys or unredacted RPC credentials.

## Known findings (2026-11-13)

- `contracts/broadcast/MainnetDeploy.s.sol/888/run-latest.json` was recorded as `mainnet-broadcast-latest.evidence.json` with **`class=local-suspected`** (all addresses match Anvil/Hardhat deterministic CREATE sequence). Treat as **local artifact only**.
