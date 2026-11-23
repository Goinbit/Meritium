# 02 Contracts & Permissions

## Purpose
Document deployed/configured contract permissions, privileged roles, emergency controls, and verification evidence.

## Populate with
- [ ] Instantiated permissions matrix (per contract/function/role): owner, timelock, multisig, pauser, minter, slasher, verifier, authorized callers
- [ ] `deploy/config/founders.json` review and approved operational ownership
- [ ] `deploy/mainnet/permissions-assertions.example.json` filled with verified deployment addresses/expected values
- [ ] `deploy/scripts/check-permissions-config.sh` results (offline + on-chain with RPC/cast and evidence-backed addresses)
- [ ] ProtocolFund multisig/timelock controls and transfer restrictions evidence
- [ ] Upgrade/pause/emergency procedures and authorization records

## References
- `reports/audit/2026-11-11/P1-02-permissions-matrix-template.md`
- `deploy/scripts/check-permissions-config.sh`
- `deploy/config/founders.json`
