#!/usr/bin/env bash
set -euo pipefail

NODE_DIR="${NODE_DIR:-/root/devnet/validator-1}"
SNAPSHOT_DIR="${SNAPSHOT_DIR:-/root/snapshots}"
ALLOW_RUNNING="${ALLOW_RUNNING:-0}"
ZSTD_LEVEL="${ZSTD_LEVEL:-3}"

usage() {
  cat <<'EOF'
Usage:
  NODE_DIR=/root/devnet/validator-1 SNAPSHOT_DIR=/root/snapshots \
    deploy/scripts/create-full-node-recovery-snapshot.sh

Environment:
  NODE_DIR        Node directory containing triedb/, data/ledger/, config/
  SNAPSHOT_DIR    Output directory
  ALLOW_RUNNING   Set to 1 to allow snapshot while monad processes are running
  ZSTD_LEVEL      zstd compression level passed to tar

The resulting archive is a full recovery snapshot shape:
  triedb/
  data/ledger/
  config/

It intentionally excludes volatile WAL files. Stop services first for a
consistent recovery artifact. The archive is created with tar --sparse because
triedb/test.db can be a large sparse file.

This raw triedb tar is not guaranteed to be portable across hosts. For
cross-host recovery, use create-portable-node-recovery-bundle.sh so triedb is
archived via monad-mpt --archive.
EOF
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

require_path() {
  local path="$1"
  if [[ ! -e "$path" ]]; then
    printf 'missing required path: %s\n' "$path" >&2
    exit 1
  fi
}

require_path "$NODE_DIR/triedb"
require_path "$NODE_DIR/data/ledger"
require_path "$NODE_DIR/config/forkpoint.genesis.toml"
require_path "$NODE_DIR/config/forkpoint.genesis.rlp"

if [[ "$ALLOW_RUNNING" != "1" ]] &&
   pgrep -f 'monad-node|/build/cmd/monad|monad-rpc|meritium-restart' >/dev/null 2>&1; then
  cat >&2 <<'EOF'
monad processes appear to be running.
Stop meritium.service/watchdog first, or set ALLOW_RUNNING=1 if you explicitly
accept a potentially inconsistent online snapshot.
EOF
  exit 1
fi

mkdir -p "$SNAPSHOT_DIR"

height="unknown"
if command -v curl >/dev/null 2>&1; then
  height="$(
    curl -s --connect-timeout 2 -X POST http://127.0.0.1:8545 \
      -H 'Content-Type: application/json' \
      -d '{"jsonrpc":"2.0","method":"eth_blockNumber","params":[],"id":1}' 2>/dev/null |
      sed -n 's/.*"result":"0x\([0-9a-fA-F]*\)".*/\1/p' |
      awk '{ if ($0 != "") printf "%d", "0x"$0; }'
  )"
  [[ -z "$height" ]] && height="offline"
fi

stamp="$(date -u +%Y%m%d-%H%M%S)"
archive="$SNAPSHOT_DIR/meritium-full-node-${height}-${stamp}.tar.zst"

printf 'Creating full node recovery snapshot:\n'
printf '  node_dir=%s\n' "$NODE_DIR"
printf '  archive=%s\n' "$archive"

tar --sparse --use-compress-program="zstd -T1 -$ZSTD_LEVEL" -cf "$archive" \
  --exclude='data/wal' \
  --exclude='data/wal_*' \
  -C "$NODE_DIR" \
  triedb data/ledger config

sha256sum "$archive" > "$archive.sha256"

cat > "$archive.proof.txt" <<EOF
Meritium Full Node Recovery Snapshot
====================================
Created: $(date -u +%Y-%m-%dT%H:%M:%SZ)
Height: $height
Node dir: $NODE_DIR
Archive: $(basename "$archive")
SHA256: $(awk '{print $1}' "$archive.sha256")
Includes:
  triedb/
  data/ledger/
  config/
Excludes:
  data/wal
  data/wal_*
Sparse handling: tar --sparse
EOF

printf '\n'
cat "$archive.proof.txt"
printf '\n'
ls -lh "$archive" "$archive.sha256" "$archive.proof.txt"
