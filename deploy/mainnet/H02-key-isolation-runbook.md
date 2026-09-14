# H-02 Key Isolation Runbook

## Scope
Reduce single-host key concentration risk before mainnet launch by separating validator/system/founder/protocol keys across hosts, devices, and operators.

## Risk Statement
Current blocker H-02: too many sensitive keys are reachable from the same server/operator path.  
Goal: one host compromise must not grant full protocol control.

## Target State
1. Validator identity keys (`id-bls`, `id-secp`) stay per-node and never copied between hosts.
2. System sender private key is injected from host-local env file, not from repo, not from CLI argv.
3. Founder treasury key is held in hardware wallet (Ledger), not present on validator hosts.
4. ProtocolFund multisig signers are physically/operator separated.
5. No automation script stores plaintext deploy keys in repo files.

## Execution Plan

### Step 1: Host-local system sender env files
On each validator host:

```bash
install -d -m 700 /etc/meritium
cat >/etc/meritium/system-sender.env <<'EOF'
MERITIUM_SYSTEM_SENDER_PRIV_KEY=0x<64_hex_private_key>
EOF
chmod 600 /etc/meritium/system-sender.env
chown root:root /etc/meritium/system-sender.env
```

### Step 2: Wire systemd EnvironmentFile
Create service drop-ins:

```bash
systemctl edit meritium.service
systemctl edit meritium-co-validator.service
```

Drop-in content:

```ini
[Service]
EnvironmentFile=/etc/meritium/system-sender.env
```

Apply:

```bash
systemctl daemon-reload
systemctl restart meritium.service meritium-watchdog.service
systemctl restart meritium-co-validator.service meritium-co-watchdog.service
```

### Step 3: Founder key isolation
1. Founder beneficiary/admin migrate to Ledger-backed address.
2. Keep only public addresses in `deploy/config/founders.json`.
3. Remove any server-side deploy key files after cutover.

### Step 4: ProtocolFund signer separation
1. Ensure multisig members use different devices/operators.
2. Keep signer inventories outside validator hosts.
3. Record signer rotation procedure in ops runbook.

## Acceptance Checklist
1. `deploy/scripts/check-key-isolation-readiness.sh` local checks all pass.
2. Remote check confirms `/etc/meritium/system-sender.env` exists on each active validator with mode `600`.
3. `systemctl cat` for active validator services shows `EnvironmentFile=/etc/meritium/system-sender.env`.
4. No plaintext private key values in repo-tracked files.
5. Founder and ProtocolFund signer keys are not stored on validator hosts.

## Rollback
If env-based key load causes startup failure:
1. Restore previous systemd drop-in backup.
2. `systemctl daemon-reload`.
3. Restart validator services.
4. Fix env format and retry.

