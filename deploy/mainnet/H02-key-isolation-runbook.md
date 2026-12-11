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

### Step 0: Rotate the system sender pair (M-01 close-out)

The address is a public network parameter compiled into both layers; the private
key must exist only on the operator side. The pre-2026-12-04 pair was committed
to this repository and is revoked, so **every** deployment must rotate.

```bash
# 1. Generate a fresh pair. The key is written to a 0600 file outside the repo
#    and is never printed.
./deploy/scripts/rotate-system-sender.sh generate

# 2. Apply the printed address to Rust + C++ + fixtures in one atomic rewrite.
./deploy/scripts/rotate-system-sender.sh apply 0x<printed_address>

# 3. Prove C++ and Rust agree and that the revoked pair cannot come back.
./deploy/scripts/rotate-system-sender.sh verify
```

Record the new address in `deploy/mainnet/system-sender-history.txt` (append a
`live` line, keep the old one as `revoked`).

Then **rebuild both layers**. A Rust node built with the new address talking to
a C++ engine built with the old one is a consensus split, not a recoverable
config error.

The first system-transaction signing fails closed on a bad key, with one of
(block-producing nodes hit this in their first block; a plain validator, which
never signs system transactions, can run without the key at all):

| Message | Meaning |
|---|---|
| `... derives the revoked system-sender address published in this repository's git history (M-01)` | You are running with the revoked upstream devnet pair. Generate a new one. |
| `... derives 0x…, but this build's system sender address is 0x…` | Key and compiled address disagree. Rebuild after rotating, or fix the env file. |
| `MERITIUM_SYSTEM_SENDER_PRIV_KEY is required in non-test builds` | Release build with no key. Expected for validators that only validate (they still need the *address*, which is compiled in). |

> Validators that never propose blocks still accept blocks signed by this
> address, so they only need the compiled address — not the key. Only the
> block-producing operator needs `/etc/meritium/system-sender.env`.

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
   Without `TARGET_HOSTS` it prints two WARNs and exits 0 — that is a
   **local-only** result, not proof of H-02 readiness.
2. Run the same script against every active validator with an explicit target
   list and key-based SSH (the retired 43/47 hosts are no longer a default):

   ```bash
   TARGET_HOSTS=<validator-1-ip>,<validator-2-ip> \
     SSH_KEY="$HOME/.ssh/meritium_ops_ed25519" SSH_USER=root \
     ./deploy/scripts/check-key-isolation-readiness.sh
   ```

   It must report PASS for the remote check. A failed host is now a **FAIL**,
   not a WARN — the old script could report green for a dead host.
   `SSH_PASSWORD`/`sshpass` is still accepted for legacy hosts but is
   discouraged because the password appears in argv.
3. Remote check confirms `/etc/meritium/system-sender.env` exists on each active validator with mode `600`.
4. `systemctl cat` for active validator services shows `EnvironmentFile=/etc/meritium/system-sender.env`.
5. No plaintext private key values in repo-tracked files (the Anvil devnet
   keys under `deploy/config/devnet/` are public test keys, not production).
6. Founder and ProtocolFund signer keys are not stored on validator hosts.
   This last item is physical isolation: it cannot be proven by this script
   and remains the actual H-02 blocker until hardware/KMS separation is live.

## Rollback
If env-based key load causes startup failure:
1. Restore previous systemd drop-in backup.
2. `systemctl daemon-reload`.
3. Restart validator services.
4. Fix env format and retry.

