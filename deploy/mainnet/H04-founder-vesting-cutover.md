# H-04 FounderVesting Cutover Runbook

## Scope
Switch founder reward routing from founder EOAs to a single `FounderVesting` address via `[meritium].founder_vesting_address` on both validators. Prefer **activation-by-seq** cutover (`founder_vesting_activation_seq`) instead of immediate switch.

## Preconditions
- Both servers healthy: `43.103.2.62`, `47.82.156.191`
- `LimitNOFILE=65535` already applied on both services
- Local dependencies installed: `forge`, `cast`, `python3`, `sshpass`
- Deployer private key available in environment
- Each target host runs a `monad-node` binary that supports `founder_vesting_address`
  - check: `strings /root/Meritium/monad-fork/monad-bft/target/release/monad-node | grep founder_vesting_address`
- Each target host runs a `monad-node` binary that includes validation-side Meritium alignment
  - check: `strings /root/Meritium/monad-fork/monad-bft/target/release/monad-node | grep 'configured meritium system-call validation alignment'`
- If both validators are actively participating, cutover must be atomic across all active validators
  - avoid single-host cutover on a live multi-validator topology (system-tx expectation mismatch risk)

## 1) Deploy FounderVesting

```bash
cd /Users/macos/Desktop/Claude/Meritium
export PRIVATE_KEY=0x...   # deployer key
# Optional explicit RPC override:
# export RPC_URL=http://47.82.156.191:8545
# If unset, script auto-selects first reachable candidate
# from RPC_URL_CANDIDATES (default: 47 first, then 43).

# Optional overrides:
# export FOUNDER_VESTING_BENEFICIARY=0x2E84Cfb5d55F4C5d223ffD6f40137F6eC82102FA
# export FOUNDER_VESTING_ADMIN=0x2E84Cfb5d55F4C5d223ffD6f40137F6eC82102FA
# export FOUNDER_VESTING_START_TS=$(date +%s)
# export FOUNDER_VESTING_CLIFF_SECONDS=15552000
# export FOUNDER_VESTING_DURATION_SECONDS=63072000

bash deploy/scripts/deploy-founder-vesting.sh
```

Outputs:
- Deployment artifact: `deploy/deployments/founder-vesting.<timestamp>.json`
- `deploy/config/founders.json` updated with `founder_vesting.address`

## 2) Apply routing config on both validators

```bash
cd /Users/macos/Desktop/Claude/Meritium
export SSH_PASSWORD='***'
bash deploy/scripts/apply-founder-vesting-address.sh <VESTING_ADDRESS> --activation-seq <FUTURE_SEQ>
```

If one host is intentionally cold standby (for example 43 offline), patch only host B:

```bash
cd /Users/macos/Desktop/Claude/Meritium
export SSH_PASSWORD='***'
TARGETS=b bash deploy/scripts/apply-founder-vesting-address.sh <VESTING_ADDRESS> --activation-seq <FUTURE_SEQ>
```

Note:
- `TARGETS=b` is only for true cold-standby/offline scenarios.
- If 43 and 47 are both live participants, switch both in the same maintenance window.

This script will:
- Patch selected validator `node.toml` targets (`both` by default, configurable via `TARGETS=both|a|b`)
- Optional upsert/clear `founder_vesting_activation_seq` (`--activation-seq` / `--clear-activation-seq`)
- Restart corresponding validator services + watchdog
- Run 3 rounds of block-height sampling (single-host or dual-host with gap)

## 3) Acceptance checks
- Services active on both hosts
- Process count per host: `monad-node/monad/monad-rpc = 1/1/1`
- Block heights keep increasing for both hosts
- Inter-host block gap stays small and recoverable
- `founder_vesting_address` present in both node TOMLs under `[meritium]`

## Historical issue (resolved on 2026-05-26)
- Earlier cutovers stalled at fixed seq (`338113` / `340366`) with `qc.block_id not coherent, not proposing`.
- Root cause was proposer/validator reward-entry generation drift during vesting cutover.
- Final fix:
  - Canonicalized reward-entry generation to `monad-system-calls::build_meritium_reward_entries_for_seq(...)` for both proposer and validator paths.
  - Kept validation-alignment startup injection (`set_meritium_system_call_config`) enabled.
  - Updated launcher filtering so generated `node.rpc.toml` strips both `founder_vesting_address` and `founder_vesting_activation_seq` (prevents `monad-rpc` parse failures).
  - Service hardening retained on 47 (`KillMode=control-group`, `TimeoutStopSec=120s`, launcher trap cleanup).
- Final acceptance:
  - Activated on both hosts with `founder_vesting_activation_seq=365089`.
  - Crossed activation and continued growing (`h43=365132`, `h47=365134`, `gap=2` sample).
  - Post-activation balance sampling on both RPCs showed:
    - vesting address increasing at expected founder-side rate,
    - protocol fund increasing at expected 1% rate,
    - all 5 legacy founder wallets delta = `0`.
- Current rule:
  - H-04 is production-ready with activation-by-seq.
  - Keep binary preflight marker checks in place before every cutover.
  - Keep rollback template below for emergency recovery.

## 4) Rollback
If post-cutover instability appears:
- Restore latest `node.toml.bak.<timestamp>` on each host
- Restart services

Manual rollback template:

```bash
# host 43
cp /root/devnet/validator-1/config/node.toml.bak.<ts> /root/devnet/validator-1/config/node.toml
systemctl restart meritium.service

# host 47
cp /root/devnet/validator-standby/config/node.toml.bak.<ts> /root/devnet/validator-standby/config/node.toml
systemctl restart meritium-co-validator.service
```
