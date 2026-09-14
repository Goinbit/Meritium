#!/usr/bin/env bash
set -euo pipefail

NODE_DIR="${NODE_DIR:-/root/devnet/validator-1}"
SNAPSHOT_DIR="${SNAPSHOT_DIR:-/root/snapshots}"
MONAD_MPT_BIN="${MONAD_MPT_BIN:-/root/Meritium/monad-fork/monad/build/category/mpt/monad-mpt}"
ALLOW_RUNNING="${ALLOW_RUNNING:-0}"
ZSTD_LEVEL="${ZSTD_LEVEL:-3}"

usage() {
  cat <<'EOF'
Usage:
  NODE_DIR=/root/devnet/validator-1 SNAPSHOT_DIR=/root/snapshots \
    MONAD_MPT_BIN=/root/Meritium/monad-fork/monad/build/category/mpt/monad-mpt \
    deploy/scripts/create-portable-node-recovery-bundle.sh

Purpose:
  Create a portable Meritium recovery bundle. Unlike a raw tar of triedb, this
  uses monad-mpt --archive for triedb portability and bundles it with
  data/ledger/ and config/.

Stop Meritium services first for a consistent artifact. Set ALLOW_RUNNING=1
only if you explicitly accept a potentially inconsistent bundle.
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

require_path "$MONAD_MPT_BIN"
require_path "$NODE_DIR/triedb/test.db"
require_path "$NODE_DIR/data/ledger"
require_path "$NODE_DIR/config/forkpoint.genesis.toml"
require_path "$NODE_DIR/config/forkpoint.genesis.rlp"

if [[ "$ALLOW_RUNNING" != "1" ]] &&
   pgrep -f 'monad-node|/build/cmd/monad|monad-rpc|meritium-restart' >/dev/null 2>&1; then
  cat >&2 <<'EOF'
monad processes appear to be running.
Stop meritium.service/watchdog first, or set ALLOW_RUNNING=1 if you explicitly
accept a potentially inconsistent portable bundle.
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
work_dir="$SNAPSHOT_DIR/portable-node-${height}-${stamp}.work"
bundle="$SNAPSHOT_DIR/meritium-portable-node-${height}-${stamp}.tar.zst"
mkdir -p "$work_dir"

printf 'Creating portable node recovery bundle:\n'
printf '  node_dir=%s\n' "$NODE_DIR"
printf '  work_dir=%s\n' "$work_dir"
printf '  bundle=%s\n' "$bundle"

"$MONAD_MPT_BIN" \
  --storage "$NODE_DIR/triedb/test.db" \
  --archive "$work_dir/triedb.monad-mpt.archive.zst" \
  --compression-level "$ZSTD_LEVEL" \
  >"$work_dir/monad-mpt-archive.log" 2>&1

tar --use-compress-program="zstd -T1 -$ZSTD_LEVEL" -cf "$bundle" \
  -C "$work_dir" triedb.monad-mpt.archive.zst monad-mpt-archive.log \
  -C "$NODE_DIR" data/ledger config

sha256sum "$bundle" > "$bundle.sha256"

cat > "$bundle.proof.txt" <<EOF
Meritium Portable Node Recovery Bundle
======================================
Created: $(date -u +%Y-%m-%dT%H:%M:%SZ)
Height: $height
Node dir: $NODE_DIR
Bundle: $(basename "$bundle")
SHA256: $(awk '{print $1}' "$bundle.sha256")
Includes:
  triedb.monad-mpt.archive.zst
  monad-mpt-archive.log
  data/ledger/
  config/
Restore triedb with:
  monad-mpt --storage <restore>/triedb/test.db --restore triedb.monad-mpt.archive.zst --yes
EOF

entries="$(tar -I zstd -tf "$bundle")"
grep -Eq '(^|.*/)triedb\.monad-mpt\.archive\.zst$' <<<"$entries"
grep -Eq '(^|.*/)data/ledger(/|$)' <<<"$entries"
grep -Eq '(^|.*/)config/forkpoint\.genesis\.toml$' <<<"$entries"
grep -Eq '(^|.*/)config/forkpoint\.genesis\.rlp$' <<<"$entries"

printf '\n'
cat "$bundle.proof.txt"
printf '\n'
ls -lh "$bundle" "$bundle.sha256" "$bundle.proof.txt" "$work_dir/triedb.monad-mpt.archive.zst"
