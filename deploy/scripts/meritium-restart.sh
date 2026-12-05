#!/bin/bash
# Meritium single-validator runtime manager
#
# Actions:
#   status             — show processes + block height + balances
#   start              — start monad-node + monad + monad-rpc (pristine forkpoint auto-restored)
#   stop               — graceful stop (SIGTERM → wait 10s → SIGKILL)
#   restart            — graceful stop + start
#   reset              — stop + wipe triedb/ledger/wal + genesis + pristine + start
#   snapshot           — create triedb snapshot archive
#   clean-forkpoints   — delete forkpoint.genesis.{rlp,toml}.N.M historical backups

set -euo pipefail

NODE=/root/devnet/validator-1
MONAD=/root/Meritium/monad-fork/monad/build/cmd/monad
MONAD_MPT=/root/Meritium/monad-fork/monad/build/category/mpt/monad-mpt
MONAD_NODE=/root/Meritium/monad-fork/monad-bft/target/release/monad-node
MONAD_RPC=/root/Meritium/monad-fork/monad-bft/target/release/monad-rpc
PRISTINE=/root/genesis-forkpoint-pristine.toml

ACTION=${1:-status}

restore_pristine_forkpoint() {
    if [ ! -f "$PRISTINE" ]; then
        echo "ERROR: $PRISTINE missing — cannot restore pristine forkpoint" >&2
        exit 2
    fi
    cp -f "$PRISTINE" "$NODE/config/forkpoint.genesis.toml"
    local size
    size=$(stat -c "%s" "$NODE/config/forkpoint.genesis.toml")
    if [ "$size" -ne 485 ]; then
        echo "ERROR: pristine restore failed (size=$size, expected 485)" >&2
        exit 2
    fi
    echo "  pristine forkpoint restored ($size bytes)"
}

do_status() {
    echo "=== Meritium Status ==="
    PROCS=$(pgrep -c monad 2>/dev/null || echo 0)
    echo "Processes: $PROCS (expected 3: monad-node + monad + monad-rpc)"
    pgrep -af monad | awk "{print \"  \" \$1 \" \" \$2}" | head -5
    echo ""
    HEIGHT=$(curl -s --connect-timeout 3 -X POST http://127.0.0.1:8545 \
        -H "Content-Type: application/json" \
        -d "{\"jsonrpc\":\"2.0\",\"method\":\"eth_blockNumber\",\"params\":[],\"id\":1}" 2>/dev/null \
        | python3 -c "import sys,json;print(int(json.load(sys.stdin)[\"result\"],16))" 2>/dev/null || echo "RPC offline")
    echo "Block height: $HEIGHT"
    echo ""
    for entry in "Agent-1:0xEF08abD86c983EaD2908663d1115fb8Abe4eF176" "Fund:0x3Ca55197a258FBC3ABFDB3F3d870D7Cca8b52DEC"; do
        n="${entry%%:*}"
        a="${entry##*:}"
        hex=$(curl -s --connect-timeout 3 -X POST http://127.0.0.1:8545 -H "Content-Type: application/json" \
            -d "{\"jsonrpc\":\"2.0\",\"method\":\"eth_getBalance\",\"params\":[\"$a\",\"latest\"],\"id\":1}" 2>/dev/null \
            | python3 -c "import sys,json;print(json.load(sys.stdin)[\"result\"])" 2>/dev/null || echo "0x0")
        mtc=$(python3 -c "print(round(int(\"$hex\",16)/1e18, 2))" 2>/dev/null || echo "?")
        echo "  $n: $mtc MTC"
    done
    echo ""
    free -h | grep Mem
    df -h / | tail -1
}

do_stop() {
    echo "Gracefully stopping monad processes..."
    local pids
    pids=$(pgrep -d " " -f monad 2>/dev/null || true)
    if [ -z "$pids" ]; then
        echo "  no monad processes found"
        rm -f /tmp/meritium-*.ipc /tmp/meritium-statesync*.sock 2>/dev/null || true
        return
    fi

    # SIGTERM first — allows C++ monad to flush WAL/checkpoint
    echo "  sending SIGTERM to PIDs: $pids"
    kill -15 $pids 2>/dev/null || true

    # Wait up to 10 seconds for graceful shutdown
    for i in $(seq 1 30); do
        pids=$(pgrep -d " " -f monad 2>/dev/null || true)
        [ -z "$pids" ] && { echo "  all processes exited gracefully after ${i}s"; break; }
        sleep 1
    done

    # SIGKILL remaining (if any)
    pids=$(pgrep -d " " -f monad 2>/dev/null || true)
    if [ -n "$pids" ]; then
        echo "  WARNING: $pids still running after 10s, sending SIGKILL"
        kill -9 $pids 2>/dev/null || true
        sleep 2
    fi

    rm -f /tmp/meritium-*.ipc /tmp/meritium-statesync*.sock 2>/dev/null || true
    echo "  stopped"
}

do_start() {
    echo "Starting Meritium single-validator..."

    # sysctl + ulimit
    sysctl -w vm.nr_hugepages=512 > /dev/null 2>&1 || true
    sysctl -w net.core.rmem_max=62500000 > /dev/null 2>&1 || true
    sysctl -w net.core.wmem_max=62500000 > /dev/null 2>&1 || true
    swapon /swapfile 2>/dev/null || true
    ulimit -n 65536 || true

    # clean sockets from prior run
    rm -f /tmp/meritium-*.ipc /tmp/meritium-statesync*.sock 2>/dev/null || true

    # B1 fix (2026-05-08): pristine restore is now opt-in. The previous
    # unconditional restore caused BFT/triedb divergence on every regular
    # `restart`: BFT reset to round 0 while C++ triedb retained its
    # height, breaking RPC state queries and Phase A reward credits.
    #
    # Behaviour:
    #   PRESERVE_FORKPOINT=1 (default) — keep saved forkpoint; BFT
    #     resumes from where it left off. Required for regular restarts
    #     where the chain was gracefully stopped.
    #   PRESERVE_FORKPOINT=0 — force pristine restore. Used by `do_reset`
    #     after a triedb wipe so BFT and triedb start aligned at genesis.
    #
    # The original "no nodes to blocksync from" panic the unconditional
    # pristine restore was guarding against only happens when the
    # forkpoint references rounds beyond what's in the local ledger
    # (e.g., crash mid-write). For graceful stop+start this never
    # occurs, so preserving the forkpoint is the correct default.
    if [ "${PRESERVE_FORKPOINT:-1}" = "0" ]; then
        echo "  PRESERVE_FORKPOINT=0 — forcing pristine restore"
        restore_pristine_forkpoint
    else
        echo "  preserving saved forkpoint (BFT resumes from last commit)"
    fi

    # truncate log
    > "$NODE/node.log"
    > "$NODE/exec.log"

    # [1] Rust monad-node
    echo "[1] Rust monad-node"
    # H-08: honour a keystore passphrase if the node has one (see
    # deploy/RUNBOOK-NEW-VALIDATOR.md step 3). No file / empty file = the
    # legacy empty-passphrase behaviour, so existing testnet nodes keep working.
    KEYSTORE_PW_ARGS=()
    if [ -s "$NODE/config/keystore.password" ]; then
        KEYSTORE_PW_ARGS=(--keystore-password "$(cat "$NODE/config/keystore.password")")
    fi

    RUST_LOG=info nohup $MONAD_NODE \
        --bls-identity "$NODE/config/id-bls" \
        --secp-identity "$NODE/config/id-secp" \
        ${KEYSTORE_PW_ARGS[@]+"${KEYSTORE_PW_ARGS[@]}"} \
        --node-config "$NODE/config/node.toml" \
        --forkpoint-config "$NODE/config/forkpoint.genesis.toml" \
        --validators-path "$NODE/config/validators.toml" \
        --wal-path "$NODE/data/wal" \
        --ledger-path "$NODE/data/ledger" \
        --mempool-ipc-path /tmp/meritium-mempool.ipc \
        --triedb-path "$NODE/triedb/" \
        --control-panel-ipc-path /tmp/meritium-control.ipc \
        --statesync-ipc-path /tmp/meritium-statesync.sock \
        --persisted-peers-path "$NODE/data/peers.json" \
        --otel-endpoint http://47.82.156.191:4317 \
        --record-metrics-interval-seconds 10 \
        > "$NODE/node.log" 2>&1 &
    RUST_PID=$!
    echo "  PID: $RUST_PID"

    # [2] wait for statesync socket
    echo "[2] waiting statesync socket..."
    for i in $(seq 1 30); do
        [ -S /tmp/meritium-statesync.sock ] && { echo "  socket ready at ${i}s"; break; }
        sleep 1
    done
    if [ ! -S /tmp/meritium-statesync.sock ]; then
        echo "ERROR: statesync socket not created after 30s — Rust likely crashed" >&2
        tail -10 "$NODE/node.log" >&2
        exit 3
    fi

    # [3] C++ monad
    echo "[3] C++ monad"
    nohup $MONAD --chain monad_devnet --db "$NODE/triedb/test.db" \
        --block-db "$NODE/data/ledger" \
        --statesync /tmp/meritium-statesync.sock --log-level ERROR \
        > "$NODE/exec.log" 2>&1 &
    CPP_PID=$!
    echo "  PID: $CPP_PID"
    sleep 3

    # [4] RPC
    echo "[4] monad-rpc"
    nohup $MONAD_RPC --ipc-path /tmp/meritium-mempool.ipc \
        --triedb-path "$NODE/triedb/" \
        --node-config "$NODE/config/node.toml" \
        --rpc-addr 0.0.0.0 --rpc-port 8545 \
        > "$NODE/rpc.log" 2>&1 &
    RPC_PID=$!
    echo "  PID: $RPC_PID"
    sleep 3

    echo ""
    echo "=== processes ==="
    pgrep -af monad | awk '{print "  " $1 " " $2}' | head -5 || true
}

do_reset() {
    echo "Full reset (wipes all chain data)..."
    do_stop
    rm -f "$NODE/triedb/test.db"
    rm -rf "$NODE/data/ledger" "$NODE/data/wal"
    rm -f "$NODE/data/wal_"* "$NODE/data/peers.json"
    mkdir -p "$NODE/data/ledger" "$NODE/data/wal"
    truncate -s 512G "$NODE/triedb/test.db"
    $MONAD_MPT --storage "$NODE/triedb/test.db" --create --root-offsets-chunk-count=2 2>&1 | tail -1
    $MONAD --chain monad_devnet --nblocks 0 \
        --db "$NODE/triedb/test.db" --block-db "$NODE/data/ledger" --log-level ERROR 2>&1 | tail -2
    # B1 fix: explicitly request pristine forkpoint restore — triedb
    # is now at genesis, so BFT must start at round 0 too.
    PRESERVE_FORKPOINT=0 do_start
}

# B1 (2026-05-08): force-pristine restart variant. Equivalent to the
# pre-B1 `restart` behaviour. Use when the saved forkpoint is known
# to be inconsistent with the ledger (typical after an unclean crash)
# and you accept losing post-snapshot BFT progress.
do_restart_pristine() {
    do_stop
    PRESERVE_FORKPOINT=0 do_start
}

do_snapshot() {
    local blk
    blk=$(curl -s --connect-timeout 3 -X POST http://127.0.0.1:8545 \
        -H "Content-Type: application/json" \
        -d "{\"jsonrpc\":\"2.0\",\"method\":\"eth_blockNumber\",\"params\":[],\"id\":1}" 2>/dev/null \
        | python3 -c "import sys,json;print(int(json.load(sys.stdin)[\"result\"],16))" 2>/dev/null || echo "unknown")
    local ts
    ts=$(date -u +%Y%m%d-%H%M)
    local fname="meritium-blk${blk}-${ts}.tar.zst"
    echo "Creating snapshot at block $blk..."
    tar -I zstd -cf "/root/snapshots/$fname" \
        -C "$NODE" triedb/ data/ config/ 2>&1
    sha256sum "/root/snapshots/$fname" > "/root/snapshots/$fname.sha256"
    ls -lh "/root/snapshots/$fname"
    echo "Snapshot: /root/snapshots/$fname"
}

do_clean_forkpoints() {
    echo "=== forkpoint backup cleanup ==="
    local before
    before=$(ls "$NODE/config/" 2>/dev/null | wc -l)
    local size_before
    size_before=$(du -sh "$NODE/config" 2>/dev/null | awk "{print \$1}")

    find "$NODE/config" -maxdepth 1 -type f \
        \( -name "forkpoint.genesis.*.*.*" \
        -o -name "forkpoint.genesis.rlp.*" \
        -o -name "forkpoint.genesis.toml.*" \) -delete

    local after
    after=$(ls "$NODE/config/" 2>/dev/null | wc -l)
    local size_after
    size_after=$(du -sh "$NODE/config" 2>/dev/null | awk "{print \$1}")
    echo "  files: $before -> $after"
    echo "  size:  $size_before -> $size_after"
    df -h / | tail -1
}

case $ACTION in
    status)            do_status ;;
    start)             do_start ;;
    stop)              do_stop ;;
    restart)           do_stop; do_start ;;                    # preserves forkpoint (B1 fix)
    restart-pristine)  do_restart_pristine ;;                  # forces pristine restore (legacy behaviour)
    reset)             do_reset ;;                             # wipes triedb + pristine forkpoint
    snapshot)          do_snapshot ;;
    clean-forkpoints)  do_clean_forkpoints ;;
    *) echo "Usage: \$0 {status|start|stop|restart|restart-pristine|reset|snapshot|clean-forkpoints}"; exit 1 ;;
esac
