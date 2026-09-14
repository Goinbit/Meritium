# H06 Single-Node Ledger Recovery Runbook

Last updated: 2026-06-16

## Scope

This runbook records the 43.103.2.62 ledger/forkpoint incident, the testnet reset resolution, and the safe recovery boundaries for portable full-node recovery.

Do not use this document as a reset authorization. Destructive recovery still requires an explicit user decision.

## Current Runtime Truth

| Item | Value |
|---|---|
| Runtime server | `43.103.2.62` |
| Recovery drill host | `47.239.143.161`; usable for restore/boot drills, not heavy builds |
| Production/build constraint | Do not run heavy builds on 43 or 47 |
| `meritium.service` | active after full reset |
| `meritium-watchdog.service` | active after full reset |
| monad processes | 3 |
| RPC | online |
| Block growth proof | `55 -> 93` in 15s, `166 -> 241` in 30s, latest `415940 -> 415965` in 10s |
| Disk | 43 `/` about 69%, about 31G free; 47 `/` about 90%, about 8.1G free |
| Chain continuity | Fresh genesis reset; previous testnet history and balances are discarded |
| Current full snapshot | `/root/snapshots/meritium-full-node-283327-20260615-123103.tar.zst` |
| Current portable bundle | `/root/snapshots/meritium-portable-node-296064-20260615-140635.tar.zst` |
| Cross-host restore proof | 47 restored triedb via `monad-mpt --restore`, served local RPC reads, and passed a short validator boot drill |

## Root Cause Evidence

`monad-node` startup with the preserved forkpoint stalls in blocksync:

```text
blocksync: payload not found locally, but no peers - retrying later
payload_id="2350..a942"
```

The target body file exists, but it is empty:

```bash
ls -lh /root/devnet/validator-1/data/ledger/bodies/23503c27cd409cf0b309ce52a951a7965b4b62157b02654cdec0c72d42aaa942
```

Observed:

```text
-rw-r--r-- 1 root root 0 Jun 5 04:05 /root/devnet/validator-1/data/ledger/bodies/23503c27cd409cf0b309ce52a951a7965b4b62157b02654cdec0c72d42aaa942
```

The zero-byte body issue appears isolated rather than a full ledger wipe:

```bash
find /root/devnet/validator-1/data/ledger/bodies -maxdepth 1 -type f -size 0 | wc -l
```

Observed:

```text
1
```

The retained WAL files start at 2026-06-12, after the bad body timestamp (`2026-06-05 04:05`), so the missing payload cannot be recovered from local WAL retention.

The forkpoint root header exists and is non-empty:

```bash
ls -lh /root/devnet/validator-1/data/ledger/headers/ec95e8ccba08d14929d96cb081434bd400860a0b1c06ec891ed1d5c46896168c
```

Observed:

```text
-rw-r--r-- 1 root root 1.3K Jun 5 04:05 /root/devnet/validator-1/data/ledger/headers/ec95e8ccba08d14929d96cb081434bd400860a0b1c06ec891ed1d5c46896168c
```

Current triedb is readable and still has high-state history:

```bash
/root/Meritium/monad-fork/monad/build/category/mpt/monad-mpt \
  --storage /root/devnet/validator-1/triedb/test.db \
  --allow-dirty
```

Observed:

```text
MPT database has 1114224 history, earliest is 394504 latest is 1508727.
Latest finalized is 1508725
```

## Testnet Reset Resolution

The user explicitly selected option `3` on 2026-06-14, accepting that current testnet history and balances would be discarded. Before the reset, a recovery evidence bundle was saved at:

```text
/root/recovery-backups/pre-full-reset-20260614-043230
```

The reset command was:

```bash
/root/meritium-restart.sh reset
```

The first post-reset start failed because `config/forkpoint.genesis.toml` was restored to genesis epoch 1, while `validators.toml` still contained the prior epoch 31 validator set. The observed failure was:

```text
no validator set <= block.epoch
```

The fix was to back up the epoch-31 `validators.toml`, then restore the epoch-1 validator file:

```bash
cp -a /root/devnet/validator-1/config/validators.toml \
  /root/devnet/validator-1/config/validators.toml.pre-reset-epoch31.<timestamp>
cp -a /root/devnet/validator-1/config/validators.toml.1 \
  /root/devnet/validator-1/config/validators.toml
systemctl start meritium.service
systemctl start meritium-watchdog.service
```

Post-reset verification:

```text
monad processes: 3
meritium.service: active
meritium-watchdog.service: active
block height: 55 -> 93 in 15s
block height: 166 -> 241 in 30s
latest block height: 705 -> 730 in 10s
disk: / about 41%, about 58G free
```

This restores the current testnet runtime, but it is not a historical recovery of the prior chain.

## Full Snapshot Created After Reset

On 2026-06-15 a first full node recovery snapshot was created after the reset.

```text
Archive: /root/snapshots/meritium-full-node-283327-20260615-123103.tar.zst
Height before stop: 283327
Size: 1.9G
SHA256: a3b194e00bef5e80266a49f77715a535429730e8fb4b841eeb14b1de455a76ef
Proof: /root/snapshots/meritium-full-node-283327-20260615-123103.tar.zst.proof.txt
```

The archive shape was verified to contain:

```text
triedb/
data/ledger/
config/forkpoint.genesis.toml
config/forkpoint.genesis.rlp
data/ledger/bodies/
```

Post-snapshot runtime verification:

```text
meritium.service: active
meritium-watchdog.service: active
monad-node=1 monad=1 monad-rpc=1
block height: 283807 -> 283832 in 10s
disk: / about 58%, about 41G free
```

Important implementation note: `/root/devnet/validator-1/triedb/test.db` is a sparse file with apparent size `549755813888` bytes but actual block usage around `7.6G`. Snapshot creation must use `tar --sparse`; a plain tar will try to stream sparse holes and can create an unacceptably long outage.

## Non-Destructive Restore Drill

On 2026-06-15 the current full snapshot passed a non-destructive restore drill on 43. This did not overwrite live node data and did not perform a full extract of the sparse triedb. It verified:

```text
checksum: OK
snapshot shape: PASS
critical forkpoint extraction: PASS
extracted forkpoint.genesis.toml: non-empty
extracted forkpoint.genesis.rlp: non-empty
restore drill proof: written
summary: PASS=6 FAIL=0
```

Remote drill directory:

```text
/root/recovery-drills/meritium-full-node-283327-critical-20260615-3
```

Tooling:

```text
/root/recovery-tools/deploy/scripts/check-node-recovery-snapshot.sh
/root/recovery-tools/deploy/scripts/drill-node-recovery-snapshot.sh
```

Local source scripts:

```text
deploy/scripts/check-node-recovery-snapshot.sh
deploy/scripts/drill-node-recovery-snapshot.sh
```

During this drill, the snapshot checker was hardened for GNU tar output and `set -o pipefail`: directory entries may appear with or without trailing `/`, and `grep -q` can trigger SIGPIPE in a `printf | grep` pipeline. The checker now uses here-strings for archive-entry matching.

This drill proves the archive is readable and contains extractable forkpoint files. It does not prove the snapshot can boot a restored node. A full restore drill still needs a standby host or explicit downtime approval.

## Portable Bundle And Cross-Host Restore

The raw full snapshot is useful as a same-host file backup, but it is not sufficient as a portable triedb restore format. On 47.239.143.161, `monad-mpt` refused the raw tar-extracted `triedb/test.db` with:

```text
You should use the monad-mpt tool to copy and move databases around, NOT by copying partition contents!
```

The corrected artifact is a portable bundle created with `monad-mpt --archive` for triedb and a tar of `data/ledger/` plus `config/`.

```text
43 bundle: /root/snapshots/meritium-portable-node-296064-20260615-140635.tar.zst
Height before stop: 296064
Size: 2.0G
SHA256: 3edf20c1716f1753c1d22c6bae049a075456c19224fb857698aa011a9eb15f8f
Includes:
  triedb.monad-mpt.archive.zst
  monad-mpt-archive.log
  data/ledger/
  config/
```

43 post-bundle verification:

```text
meritium.service: active
meritium-watchdog.service: active
monad-node=1 monad=1 monad-rpc=1
block height: 296482 -> 296507 in 10s
```

47 restore drill:

```text
host: 47.239.143.161
bundle sha256: OK
monad-mpt --restore: OK
restored MPT history: earliest 0 latest 296064
latest finalized: 296062
local RPC eth_chainId: 0x1352631
local RPC eth_blockNumber: 0x4847f
evidence: /home/ecs-user/meritium-recovery-drill/PORTABLE_RESTORE_DRILL_20260615.txt
```

47 validator boot drill:

```text
date: 2026-06-16
host: 47.239.143.161
restore dir: /home/ecs-user/meritium-recovery-drill/portable/restore/portable-296064-20260615-142737
system sender env: copied from 43 after explicit user authorization, mode 600 root:root, hash matched
processes: monad-node + monad + monad-rpc all running during drill
local RPC eth_chainId: 0x1352631
local RPC block growth: 296072 -> 296122 in 20s
post-drill cleanup: no drill processes left; temporary sysctl values restored
```

Operational details learned from the restore:

```text
1. Pre-create the target triedb storage as a sparse file.
   Example: truncate -s 600G <restore>/triedb/test.db

2. 512G apparent size was too small for this archive:
   archive uses seq chunks up to 2043, while 512G target had 2030.

3. `monad-mpt --restore` needs hugepage/memlock capacity.
   On 47, temporary `vm.nr_hugepages=512` only allocated 21 hugepages,
   but sudo restore still completed.
```

The restored node was run as a short-lived validator drill on 2026-06-16 after explicit authorization to copy `/etc/meritium/system-sender.env`. This was not installed as a persistent service and does not make 47 a production standby yet.

Validator boot drill details learned:

```text
1. Do not rewrite peer_discovery.self_address or self_auth_port unless a new
   name-record signature is generated. The preserved signature is bound to
   the original address. Rewriting it to 127.0.0.1 caused:
   self name record signature mismatch

2. Remove stale bootstrap peers for an isolated drill:
   [bootstrap]
   peers = []

3. The host must temporarily raise UDP buffers:
   net.core.rmem_max >= 62500000
   net.core.wmem_max >= 62500000
   Otherwise monad-dataplane panics before statesync socket creation.

4. If using sudo wrappers, do not rely only on the wrapper PID for cleanup.
   Verify and kill child monad-node/monad/monad-rpc PIDs by the drill path.

5. Do not print or trace `/etc/meritium/system-sender.env`. If diagnostics
   accidentally write an env value to a temporary log, redact it immediately.
```

## Failed Or Unsafe Recovery Attempts

### Preserved forkpoint restart

Result: fails to create `statesync.sock` because the forkpoint references a zero-byte/missing payload body and there are no peers.

### `restart-pristine`

Result: `monad-node` aborts quickly. This is expected because a genesis forkpoint is inconsistent with a high-block triedb/ledger state.

### 2026-05-31 snapshot restore

File:

```text
/root/snapshots/meritium-blk1278933-20260531-0300.tar.zst
```

The SHA256 check passed, but the file is a triedb archive created by:

```bash
monad-mpt --archive
```

It is not a full node snapshot. Its top-level entries are:

```text
cnv/
seq/
```

It does not contain:

```text
data/ledger/
config/forkpoint.genesis.toml
config/forkpoint.genesis.rlp
```

Do not use this archive alone to recover the running node. It can only restore triedb, not the BFT ledger body or forkpoint needed to resume consensus.

Before any future restore, validate the artifact shape:

```bash
deploy/scripts/check-node-recovery-snapshot.sh <snapshot.tar[.zst]>
```

To create a future full recovery snapshot, stop services first and use:

```bash
NODE_DIR=/root/devnet/validator-1 SNAPSHOT_DIR=/root/snapshots \
  deploy/scripts/create-full-node-recovery-snapshot.sh
```

The script uses `tar --sparse` for triedb sparse-file handling.

For cross-host recovery, prefer the portable bundle:

```bash
MONAD_MPT_BIN=/root/Meritium/monad-fork/monad/build/category/mpt/monad-mpt \
  deploy/scripts/create-portable-node-recovery-bundle.sh
```

On a standby host:

```bash
RESTORE_TRIEDB=1 \
MONAD_MPT_BIN=/path/to/monad-mpt \
TRIEDB_STORAGE_SIZE=600G \
  deploy/scripts/drill-portable-node-recovery-bundle.sh <bundle.tar.zst>
```

After triedb restore completes, run a short validator boot drill from the restored directory:

```bash
RESTORE_DIR=/path/to/portable-restore \
MONAD_NODE_BIN=/path/to/monad-node \
MONAD_EXEC_BIN=/path/to/monad \
MONAD_RPC_BIN=/path/to/monad-rpc \
SYSTEM_SENDER_ENV=/etc/meritium/system-sender.env \
SET_SYSCTL=1 \
SET_HUGEPAGES=1 \
  deploy/scripts/drill-portable-node-validator-boot.sh
```

The boot drill writes `VALIDATOR_BOOT_DRILL_PROOF.txt`, requires RPC height growth, and cleans up drill processes on exit.

## Safe Recovery Options

### Option A: Complete Snapshot Restore

Required artifact set from the same height:

```text
/root/devnet/validator-1/triedb/
/root/devnet/validator-1/data/ledger/
/root/devnet/validator-1/config/forkpoint.genesis.toml
/root/devnet/validator-1/config/forkpoint.genesis.rlp
```

Only after those are available:

1. Stop services.
2. Backup current `config/` and logs.
3. Verify artifact checksums.
4. Replace `triedb`, `data/ledger`, and forkpoint together.
5. Start `meritium.service`.
6. Verify process count, RPC height, and block growth.

### Option B: Add A Peer And Backfill

Bring up a second node with valid ledger/forkpoint data so 43 can blocksync the missing payload. This is preferable if preserving current testnet history matters.

`47.239.143.161` has proven that the portable bundle can boot, but it is not yet a proper long-running peer: it used the original signed identity/address in an isolated drill, has tight disk, and is not installed as a permanent service. For mainnet, prefer a properly provisioned standby or independent validator with a valid name-record signature and persistent monitoring.

### Option C: Full Reset

Only if the user accepts that current testnet history and balances are discarded:

```bash
/root/meritium-restart.sh reset
```

This is a testnet reset, not a recovery of the previous chain.

For a genesis reset, ensure `validators.toml` matches the genesis forkpoint epoch. If startup fails with `no validator set <= block.epoch`, restore the matching epoch-1 validator file before starting `meritium.service`.

## Explicit Non-Actions

- Do not delete current `data/ledger` or `triedb` just to make room for triedb-only restore.
- Do not run `buildx` or full C++/Rust builds on 43.
- Do not assume `*.tar.zst` is a full node archive; check `file` and `tar -tf` first.
- Do not start systemd restart loops while the target body remains zero bytes and no peer exists.
