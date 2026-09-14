# H-05 Validator Distribution Plan

## Scope
Close H-05 by moving from replica-style deployment to independent validator identities on physically separated hosts.

## Current Snapshot (2026-05-26)
- Active hosts: `43.103.2.62`, `47.82.156.191`
- Both hosts currently reference the same validator identity in `validators.toml`:
  - `node_id = 0x026fd7084518248779cea9c70c42da20d9f416c1918a519ac37fadb9eadf0175cd`
- This provides availability replication, but **not** consensus decentralization.

## Target State
1. At least `3` unique validator identities.
2. Each identity runs on a different physical VM/provider zone.
3. Key files remain host-local (no cross-copy of `id-secp` / `id-bls`).

## Required Artifact
- Topology checker: `deploy/scripts/check-validator-distribution-readiness.sh`

## Rollout Plan

### Phase 1: Validator inventory and gap confirmation
Run:

```bash
cd /Users/macos/Desktop/Claude/Meritium
SSH_PASSWORD='***' \
TARGET_HOSTS='43.103.2.62,47.82.156.191' \
MIN_UNIQUE_VALIDATORS=3 \
./deploy/scripts/check-validator-distribution-readiness.sh
```

Expected currently: `FAIL` (unique validators < 3), with per-host identity output.

### Phase 2: Prepare new validator hosts
1. Provision host-C and host-D (or one host if moving from 1 -> 2 first).
2. Install runtime dependencies using project deploy scripts.
3. Generate fresh `id-secp` and `id-bls` per host, never copied from 43/47.

### Phase 3: Expand validator set config
1. Add new `node_id` + `cert_pubkey` entries to `validators.toml`.
2. Ensure all active validators use identical validator-set config and chain parameters.
3. Apply changes in maintenance window and restart services in controlled order.

### Phase 4: Consensus acceptance
1. All validator services are `active`.
2. Block height keeps increasing across all hosts.
3. Logs show multi-signer participation (not single-identity-only path).
4. `check-validator-distribution-readiness.sh` returns `FAIL=0`.

## Risk Controls
- Never rotate all validator identities in one shot.
- Keep previous `validators.toml` backup on each host for fast rollback.
- Do not mix key generation and key distribution in one operator account.

## Exit Criteria for H-05
- Unique validator identities reported by checker are `>= 3`.
- No two active hosts share the same `node_id`.
