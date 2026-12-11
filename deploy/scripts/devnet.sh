#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Meritium single-validator devnet, one command.
#
#   ./deploy/scripts/devnet.sh up        start a 1-validator chain with RPC
#   ./deploy/scripts/devnet.sh verify    prove the emission schedule is running
#   ./deploy/scripts/devnet.sh verify-epoch
#                                        wait for 3 epoch boundaries and check
#                                        the node crossed them without dying
#   ./deploy/scripts/devnet.sh status    height + balances right now
#   ./deploy/scripts/devnet.sh logs      tail the three process logs
#   ./deploy/scripts/devnet.sh down      graceful stop
#   ./deploy/scripts/devnet.sh reset     wipe chain data and start over
#   ./deploy/scripts/devnet.sh seed      only write the config, do not start
#
# Why this exists: `setup-devnet.sh` fabricates validator keys with openssl and
# a genesis file with printf'd addresses, then starts containers. Nothing in it
# can ever produce a block. This script does the real thing instead.
#
# Requirements:
#   - Linux x86-64 with AVX2. `keccak_impl.S` will not compile or run otherwise,
#     and Apple Silicon cannot execute the result. There is no macOS path.
#   - Built binaries: `monad`, `monad-mpt`, `monad-node`, `monad-rpc`.
#     Build them with .github/workflows/build-evidence.yml, or:
#       cmake -S monad-fork/monad -B monad-fork/monad/build -G Ninja \
#         -DCMAKE_TOOLCHAIN_FILE=category/core/toolchains/gcc-avx2.cmake \
#         -DCMAKE_C_COMPILER=gcc-15 -DCMAKE_CXX_COMPILER=g++-15 \
#         -DCMAKE_BUILD_TYPE=RelWithDebInfo
#       cmake --build monad-fork/monad/build --parallel 3 -- monad monad-mpt
#       cargo build --release --manifest-path monad-fork/monad-bft/Cargo.toml \
#         -p monad-node -p monad-rpc
#     The Rust build emits libtriedb_driver.so and friends under target/, which
#     the dynamic loader does not search; this script finds them and sets
#     LD_LIBRARY_PATH rather than making you copy files into /usr/local/lib.
#
# The validator keys come from the upstream Monad devnet fixtures that ship in
# monad-fork/monad-bft/docker/devnet/monad/config. They are public test keys in
# a public upstream repository. They are for this devnet and nothing else.
#
# The *system sender* — the account that signs the per-block reward
# transactions — is different: its key for a real network is the operator's and
# is deliberately absent (M-01). Both the Rust node and the C++ engine therefore
# read MERITIUM_SYSTEM_SENDER_ADDRESS, and this script points them at a
# throwaway pair committed under deploy/config/devnet/ so that neither process
# has to be rebuilt to run a local chain.
#
# Consequence worth stating plainly: this chain has **no security of any kind**.
# Anyone who can read this repository can sign as its only validator, and the
# keystores carry no passphrase. That is fine for a local devnet and is exactly
# why it must not be pointed at a public address. For a real node, generate
# keys locally with a non-empty passphrase — see deploy/RUNBOOK-NEW-VALIDATOR.md
# (H-08); `meritium-restart.sh` is the manager for that shape of deployment.
# -----------------------------------------------------------------------------
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
MONAD_FORK="$ROOT/monad-fork/monad"
MONAD_BFT="$ROOT/monad-fork/monad-bft"
FIXTURES="$MONAD_BFT/docker/devnet/monad/config"

DEVNET_DIR="${DEVNET_DIR:-$HOME/.meritium/devnet}"
RUN_DIR="${RUN_DIR:-${TMPDIR:-/tmp}/meritium-devnet-$(id -u)}"
RPC_ADDR="${RPC_ADDR:-127.0.0.1}"
RPC_PORT="${RPC_PORT:-8545}"
CHAIN_ID="${CHAIN_ID:-20260402}"
BENEFICIARY="${BENEFICIARY:-0x2E84Cfb5d55F4C5d223ffD6f40137F6eC82102FA}"
WAIT_SECONDS="${WAIT_SECONDS:-90}"
MIN_BLOCKS="${MIN_BLOCKS:-10}"
SAMPLE_SECONDS="${SAMPLE_SECONDS:-5}"
# `verify-epoch` waits for 3 * epoch_length blocks. With the 64-block epoch in
# the override file that is ~95 s of chain; the deadline is generous because a
# cold CI runner spends its first seconds on huge pages and the C++ engine.
EPOCH_WAIT_SECONDS="${EPOCH_WAIT_SECONDS:-300}"

# Why the devnet has its own chain id: `monad-node --devnet-chain-config-override`
# is only honoured for chain ids 20143 and 20260402, and only the latter is
# Meritium's. Until 2026-12-09 the C++ `monad_devnet` reported 20260401 — the
# same number as the Meritium *testnet* — so a devnet could never take an
# override and its epoch length was stuck at 50,000 blocks. That is why
# `epoch_length=1_000_000` (M-06) had no runtime evidence: waiting for one
# boundary took hours, so nobody ever ran one.
DEVNET_CHAIN_CONFIG="$ROOT/deploy/config/devnet/chain-config.override.toml"

MONAD_BIN="${MONAD_BIN:-$MONAD_FORK/build/cmd/monad}"
MONAD_MPT_BIN="${MONAD_MPT_BIN:-$MONAD_FORK/build/category/mpt/monad-mpt}"
MONAD_NODE_BIN="${MONAD_NODE_BIN:-$MONAD_BFT/target/release/monad-node}"
MONAD_RPC_BIN="${MONAD_RPC_BIN:-$MONAD_BFT/target/release/monad-rpc}"

AGENT_WALLETS=(
  0xEF08abD86c983EaD2908663d1115fb8Abe4eF176
  0xc50DE5Cfda3663BB128c22C5E53242548d8d752D
  0xA0195DD3335B6DACFdB4f424a5A2D1DB4f6B42E1
  0x086726F4C695437D9dA5c6B22EddddFfD06Ca004
  0xB1157CC5c703577d40262370f1FC30C2797f4D58
)
FUND_WALLET=0x3Ca55197a258FBC3ABFDB3F3d870D7Cca8b52DEC

# Both the Rust node and the C++ engine validate every system transaction
# against one address: the *network* system sender, whose key belongs to the
# operator (M-01) and is not in this repository. A fresh chain cannot use it
# without that key, so both layers read MERITIUM_SYSTEM_SENDER_ADDRESS and this
# script points them at a throwaway pair. See deploy/config/devnet/README.md.
DEVNET_SYSTEM_SENDER_KEY_FILE="$ROOT/deploy/config/devnet/system-sender.key"
DEVNET_SYSTEM_SENDER_ADDRESS=0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266

# 0.594 MTC per agent slot, 0.03 MTC to the fund, 3 MTC total. These are the
# same numbers the C++ execution layer enforces (M-11 B-1) and the Rust
# validator rebuilds; deploy/scripts/check-reward-schedule-consistency.sh keeps
# the three copies identical. Only used for the human-readable verify report.
PER_AGENT_WEI=594000000000000000
FUND_WEI=30000000000000000
TOTAL_WEI=3000000000000000000

log()  { printf '[devnet] %s\n' "$*"; }
warn() { printf '[devnet] WARNING: %s\n' "$*" >&2; }
die()  { printf '[devnet] ERROR: %s\n' "$*" >&2; exit 1; }

usage() {
  # Print the action list from the header: lines after the opening title up to
  # the "Why this exists" paragraph. Delimited by content rather than a fixed
  # line range so adding an action does not silently drop it from --help.
  awk 'NR > 2 { if ($0 ~ /^# Why this exists/) exit; sub(/^# ?/, ""); print }' \
    "${BASH_SOURCE[0]}"
  exit 2
}

node_cfg()  { printf '%s/config/node.toml' "$DEVNET_DIR"; }
sock_path() { printf '%s/%s' "$RUN_DIR" "$1"; }

rpc() {
  local method="$1"; shift
  local params="${1:-[]}"
  curl -s --connect-timeout 5 --max-time 20 -X POST \
    -H 'Content-Type: application/json' \
    --data "{\"jsonrpc\":\"2.0\",\"method\":\"${method}\",\"params\":${params},\"id\":1}" \
    "http://${RPC_ADDR}:${RPC_PORT}"
}

# Prints the latest block number as a decimal integer, or nothing.
block_number() {
  rpc eth_blockNumber '[]' 2>/dev/null \
    | python3 -c 'import sys,json
try:
    print(int(json.load(sys.stdin)["result"], 16))
except Exception:
    pass' 2>/dev/null || true
}

# Is the pid in this devnet's pidfile still alive?
#
# Deliberately weaker than `pid_of`: no command-line check. The start loop must
# not use the stronger one. `/proc/<pid>/cmdline` is empty between the fork and
# the exec that fills it in, so a check made in the first milliseconds after
# `&` can see "alive but nameless" and report a healthy process as dead. That
# is not hypothetical: the 2026-12-07 scheduled smoke run died with
# "monad-node exited before creating the statesync socket" in the same second
# the node wrote its first log line — the script gave up before the exec had
# landed. A fresh pidfile carries no stale-PID risk, so the name check buys
# nothing here and costs a false negative.
pid_alive() {
  local f pid
  f="$(sock_path "$1.pid")"
  [[ -f "$f" ]] || return 1
  pid="$(cat "$f" 2>/dev/null || true)"
  [[ -n "$pid" ]] || return 1
  kill -0 "$pid" 2>/dev/null || return 1
  printf '%s' "$pid"
}

pid_of() {
  local f pid
  f="$(sock_path "$1.pid")"
  [[ -f "$f" ]] || return 1
  pid="$(cat "$f" 2>/dev/null || true)"
  [[ -n "$pid" ]] || return 1
  kill -0 "$pid" 2>/dev/null || return 1
  # A stale pidfile plus a recycled PID would make `down` SIGTERM an unrelated
  # process. Confirm the command line still names one of this devnet's own paths.
  #
  # Both paths are checked because the processes do not all take the same
  # arguments: monad-node and monad-exec get --ledger-path, monad-rpc gets only
  # --triedb-path. Matching on the ledger alone reported monad-rpc as "not
  # running" while it was answering RPC calls, and left `down` to clean it up
  # with the straggler sweep instead of a graceful SIGTERM.
  [[ -r "/proc/$pid/cmdline" ]] || { printf '%s' "$pid"; return 0; }
  tr '\0' '\n' < "/proc/$pid/cmdline" \
    | grep -qxF -e "$DEVNET_DIR/data/ledger" -e "$DEVNET_DIR/triedb/" \
    || return 1
  printf '%s' "$pid"
}

# Processes belonging to this devnet that have no pidfile (left over from a
# killed terminal, a `nohup` whose output was lost, an OOM kill of the parent).
# Matched on the exact argument values we pass, so nothing else can collide.
stray_pids() {
  local d pid
  for d in /proc/[0-9]*; do
    pid="${d#/proc/}"
    [[ "$pid" == "$$" || "$pid" == "$PPID" ]] && continue
    [[ -r "$d/cmdline" ]] || continue
    if tr '\0' '\n' < "$d/cmdline" 2>/dev/null \
        | grep -qxF -e "$DEVNET_DIR/data/ledger" -e "$DEVNET_DIR/triedb/"; then
      printf '%s\n' "$pid"
    fi
  done
}

require_bin() {
  local name="$1" path="$2"
  if [[ ! -x "$path" ]]; then
    die "$name not found or not executable: $path
Build it first (see the header of this script), or point the environment at it:
  MONAD_BIN=... MONAD_MPT_BIN=... MONAD_NODE_BIN=... MONAD_RPC_BIN=..."
  fi
}

# Prints the sonames the dynamic loader cannot resolve, as one space-separated
# line (empty when every dependency is found).
ldd_missing() {
  local bin
  for bin in "$@"; do
    ldd "$bin" 2>/dev/null | awk '/not found$/{print $1}'
  done | sort -u | paste -sd' ' -
}

# The C++ engine is built twice: once by cmake (for `monad`/`monad-mpt`) and
# once by the Rust build script, which emits libtriedb_driver.so and friends
# under target/release/build/. Those land nowhere the loader searches, so a
# plain `cargo build` yields a monad-node that dies instantly with
# "error while loading shared libraries". The Docker image solves it by copying
# to /usr/local/lib + ldconfig; here we point the loader at what was built,
# which needs no root.
ensure_shared_libs() {
  local missing
  missing="$(ldd_missing "$MONAD_NODE_BIN" "$MONAD_RPC_BIN" "$MONAD_BIN")"
  [[ -n "$missing" ]] || return 0

  # Resolve the exact sonames that are missing, newest build first so a stale
  # copy elsewhere in target/ cannot shadow the one just built.
  local -a found=()
  local soname so
  for soname in $missing; do
    while IFS= read -r so; do
      [[ -n "$so" ]] && found+=("$so")
    done < <(find "$MONAD_BFT/target" "$MONAD_FORK/build" -type f -name "$soname" \
               -printf '%T@ %p\n' 2>/dev/null | sort -rn | cut -d' ' -f2- || true)
  done

  if [[ ${#found[@]} -gt 0 ]]; then
    local dir_list
    dir_list="$(printf '%s\n' "${found[@]}" \
      | while IFS= read -r so; do dirname "$so"; done \
      | awk '!seen[$0]++' | paste -sd: -)"
    LD_LIBRARY_PATH="$dir_list${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
    export LD_LIBRARY_PATH
    log "shared libraries not on the loader path; using: $dir_list"
  fi

  missing="$(ldd_missing "$MONAD_NODE_BIN" "$MONAD_RPC_BIN" "$MONAD_BIN")"
  [[ -n "$missing" ]] || return 0

  die "these shared libraries cannot be loaded: $missing
They are produced by the C++ build that the Rust build script drives, which only
runs when it is told to use this fork:
  cd monad-fork/monad-bft && TRIEDB_TARGET=triedb_driver cargo build --release -p monad-node -p monad-rpc
If the files exist elsewhere (e.g. a Docker image), install them for the loader:
  sudo cp <lib> /usr/local/lib && sudo ldconfig"
}

preflight_platform() {
  [[ "$(uname -s)" == "Linux" ]] || die "Linux only (uname -s = $(uname -s)). The execution engine is x86-64 + AVX2; macOS cannot run it."
  [[ "$(uname -m)" == "x86_64" ]] || die "x86-64 only (uname -m = $(uname -m)). keccak_impl.S needs AVX2 and will not run under emulation."

  if ! grep -qm1 avx2 /proc/cpuinfo 2>/dev/null; then
    die "CPU has no AVX2. The C++ execution engine aborts with SIGILL on this machine."
  fi

  for tool in curl python3; do
    command -v "$tool" >/dev/null 2>&1 || die "$tool is required."
  done
}

preflight() {
  preflight_platform

  require_bin "monad" "$MONAD_BIN"
  require_bin "monad-mpt" "$MONAD_MPT_BIN"
  require_bin "monad-node" "$MONAD_NODE_BIN"
  require_bin "monad-rpc" "$MONAD_RPC_BIN"

  # Keystores and chain data must never land inside the repository: this tree is
  # public, and `check-no-keystores.sh` fails the build if they do.
  case "$(readlink -f "$DEVNET_DIR")/" in
    "$(readlink -f "$ROOT")/"*) die "DEVNET_DIR must be outside the repository (got $DEVNET_DIR)." ;;
  esac

  [[ -f "$FIXTURES/node.toml" ]] || die "devnet fixtures missing: $FIXTURES"
  [[ -f "$MONAD_BFT/docker/devnet/monad/config/id-secp" ]] || die "fixture keystores missing under $FIXTURES"
}

is_running() {
  pid_of monad-node >/dev/null || pid_of monad-exec >/dev/null || pid_of monad-rpc >/dev/null \
    || [[ -n "$(stray_pids)" ]]
}

seed_config() {
  local cfg
  cfg="$(node_cfg)"
  if [[ -f "$cfg" && -f "$DEVNET_DIR/config/.seeded" ]]; then
    log "config already seeded: $DEVNET_DIR/config"
    return
  fi

  mkdir -p "$DEVNET_DIR/config" "$DEVNET_DIR/triedb" "$DEVNET_DIR/data/ledger" \
           "$DEVNET_DIR/data/wal" "$DEVNET_DIR/logs"
  mkdir -p "$RUN_DIR"
  chmod 700 "$DEVNET_DIR" "$DEVNET_DIR/config"

  cp "$FIXTURES/node.toml" "$cfg"
  cp "$FIXTURES/forkpoint.genesis.toml" "$DEVNET_DIR/config/forkpoint.genesis.toml"
  cp "$FIXTURES/validators.toml" "$DEVNET_DIR/config/validators.toml"
  cp "$FIXTURES/id-secp" "$DEVNET_DIR/config/id-secp"
  cp "$FIXTURES/id-bls" "$DEVNET_DIR/config/id-bls"
  chmod 600 "$DEVNET_DIR/config/id-secp" "$DEVNET_DIR/config/id-bls"

  # The epoch length is the whole point of the devnet's own chain id: mainnet
  # and testnet run 50,000-block epochs (~6.5 h), so the boundary path — the one
  # that asks the execution DB for the next validator set — cannot be exercised
  # in a test. The override shortens it to 64 blocks. `monad-node` refuses the
  # file for any chain id except the devnet's, so this cannot leak into a real
  # network's epoch arithmetic.
  if [[ "$CHAIN_ID" == "20260402" ]]; then
    [[ -f "$DEVNET_CHAIN_CONFIG" ]] \
      || die "missing $DEVNET_CHAIN_CONFIG (the devnet epoch-length override)"
    cp "$DEVNET_CHAIN_CONFIG" "$DEVNET_DIR/config/chain-config.override.toml"
  else
    rm -f "$DEVNET_DIR/config/chain-config.override.toml"
  fi

  # Patch only the fields a devnet needs to differ on. self_address /
  # self_auth_port / self_name_record_sig are left alone on purpose: the
  # signature is bound to the address and port, so editing either invalidates it
  # and the node refuses to start with a name-record error.
  python3 - "$cfg" "$CHAIN_ID" "$BENEFICIARY" <<'PY'
import re, sys
path, chain_id, beneficiary = sys.argv[1], sys.argv[2], sys.argv[3]
s = open(path).read()

def set_key(text, key, value):
    pattern = re.compile(r'^' + re.escape(key) + r'\s*=.*$', re.MULTILINE)
    if pattern.search(text):
        return pattern.sub(f'{key} = {value}', text, count=1)
    raise SystemExit(f'node.toml has no top-level {key} = ... line; refusing to guess')

s = set_key(s, 'chain_id', chain_id)
s = set_key(s, 'beneficiary', f'"{beneficiary}"')
s = set_key(s, 'node_name', '"devnet-validator-1"')
s = set_key(s, 'network_name', '"meritium-devnet"')

# rewards_enabled = true is what makes this a Meritium chain rather than
# upstream Monad: the txpool emits the five founder rewards plus the 1% fund
# entry on every block, and the C++ execution layer validates each amount
# against the schedule it computes itself.
if '[meritium]' not in s:
    s = s.rstrip('\n') + '''

#########################################################
# Meritium oracle emissions (devnet)
#########################################################
[meritium]
rewards_enabled = true
'''
else:
    s = re.sub(r'(?m)^rewards_enabled\s*=.*$', 'rewards_enabled = true', s, count=1)

# M5 write path: emit one deterministic 0x1004 registration per block from
# the static devnet fixture (monad_system_calls::devnet_registration_fixture).
# The validator's expected system-call list uses the same entry, so proposer
# and validator stay aligned. This is devnet-only: mainnet keeps this false
# until a live AgentRegistry storage oracle exists.
if re.search(r'(?m)^registrations_enabled\s*=', s):
    s = re.sub(r'(?m)^registrations_enabled\s*=.*$',
               'registrations_enabled = true', s, count=1)
else:
    s = s.replace('[meritium]\n', '[meritium]\nregistrations_enabled = true\n', 1)

open(path, 'w').write(s)
PY

  printf 'seeded %s from %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$FIXTURES" > "$DEVNET_DIR/config/.seeded"
  rm -f "$DEVNET_DIR/config/keystore.password"   # fixtures use the empty passphrase

  log "seeded config in $DEVNET_DIR/config (chain_id=$CHAIN_ID, beneficiary=$BENEFICIARY)"
  log "validator keys are the public upstream devnet test keys — no passphrase, no security"
  log "this chain is for local development only; do not expose it"
}

init_chain() {
  local db="$DEVNET_DIR/triedb/test.db"
  local has_db=0 has_ledger=0
  [[ -f "$db" ]] && has_db=1
  [[ -n "$(ls -A "$DEVNET_DIR/data/ledger" 2>/dev/null || true)" ]] && has_ledger=1

  if [[ "$has_db" == "1" && "$has_ledger" == "1" ]]; then
    log "chain data already initialised ($db)"
    return
  fi
  # Half-initialised state (triedb without a ledger, or a ledger without its
  # triedb) is not recoverable by guessing: genesis would be rewritten under
  # blocks the ledger already has. That divergence is exactly the bug the
  # runbook calls out, so refuse instead of producing a silently broken chain.
  if [[ "$has_db" != "$has_ledger" ]]; then
    die "partial chain data in $DEVNET_DIR (triedb=${has_db} ledger=${has_ledger}).
Run '$0 reset' to wipe both, or restore a matching pair from a snapshot."
  fi

  log "initialising triedb (sparse 512 GiB file)"
  rm -f "$db"
  truncate -s 512G "$db"
  "$MONAD_MPT_BIN" --storage "$db" --create --root-offsets-chunk-count=2 2>&1 | tail -2

  log "writing genesis"
  "$MONAD_BIN" --chain monad_devnet --nblocks 0 \
    --db "$db" --block-db "$DEVNET_DIR/data/ledger" --log-level ERROR 2>&1 | tail -3
}

configure_host() {
  # Best effort: the C++ side wants huge pages and larger socket buffers. It is
  # not fatal if we cannot set them (no privileges), so failures are warnings.
  local SUDO=()
  if [[ "$(id -u)" != "0" ]]; then
    if sudo -n true 2>/dev/null; then
      SUDO=(sudo -n)
    else
      warn "no passwordless sudo or not root: skipping huge-page / socket-buffer tuning"
      warn "  (the chain usually still runs; huge pages only change C++ memory behaviour)"
    fi
  fi
  if [[ "$(id -u)" == "0" || ${#SUDO[@]} -gt 0 ]]; then
    "${SUDO[@]}" sysctl -w vm.nr_hugepages=512        >/dev/null 2>&1 || warn "could not reserve huge pages"
    "${SUDO[@]}" sysctl -w net.core.rmem_max=62500000 >/dev/null 2>&1 || true
    "${SUDO[@]}" sysctl -w net.core.wmem_max=62500000 >/dev/null 2>&1 || true
  fi
  ulimit -n 65536 2>/dev/null || true
}

start_node() {
  local cfg statesync mempool control
  cfg="$(node_cfg)"
  statesync="$(sock_path statesync.sock)"
  mempool="$(sock_path mempool.ipc)"
  control="$(sock_path control.ipc)"
  rm -f "$statesync" "$mempool" "$control"

  # A data dir seeded for another chain id cannot be rescued by editing one
  # field: the triedb's genesis, the forkpoint and the ledger were written for
  # the old id. Say so here instead of letting `monad-node` fail with a chain-id
  # mismatch three steps later.
  local seeded_chain
  seeded_chain="$(python3 -c 'import sys,tomllib
print(tomllib.load(open(sys.argv[1], "rb"))["chain_id"])' "$cfg")"
  [[ "$seeded_chain" == "$CHAIN_ID" ]] \
    || die "node.toml says chain_id=$seeded_chain but this script is configured for $CHAIN_ID.
The chain data in $DEVNET_DIR was created for the other id. Run '$0 reset' to start over."

  local -a override_args=()
  if [[ -f "$DEVNET_DIR/config/chain-config.override.toml" ]]; then
    override_args=(--devnet-chain-config-override "$DEVNET_DIR/config/chain-config.override.toml")
  fi

  : > "$DEVNET_DIR/logs/monad-node.log"
  : > "$DEVNET_DIR/logs/monad-exec.log"
  : > "$DEVNET_DIR/logs/monad-rpc.log"

  log "starting monad-node (BFT + txpool)"
  RUST_LOG="${RUST_LOG:-info}" nohup "$MONAD_NODE_BIN" \
      --bls-identity  "$DEVNET_DIR/config/id-bls" \
      --secp-identity "$DEVNET_DIR/config/id-secp" \
      --node-config   "$cfg" \
      --forkpoint-config "$DEVNET_DIR/config/forkpoint.genesis.toml" \
      --validators-path  "$DEVNET_DIR/config/validators.toml" \
      --wal-path      "$DEVNET_DIR/data/wal" \
      --ledger-path   "$DEVNET_DIR/data/ledger" \
      --mempool-ipc-path "$mempool" \
      --triedb-path   "$DEVNET_DIR/triedb/" \
      --control-panel-ipc-path "$control" \
      --statesync-ipc-path "$statesync" \
      --persisted-peers-path "$DEVNET_DIR/data/peers.json" \
      "${override_args[@]}" \
      > "$DEVNET_DIR/logs/monad-node.log" 2>&1 &
  echo $! > "$(sock_path monad-node.pid)"

  local i
  for i in $(seq 1 45); do
    [[ -S "$statesync" ]] && break
    if ! pid_alive monad-node >/dev/null; then
      tail -n 40 "$DEVNET_DIR/logs/monad-node.log" >&2 || true
      ps -o pid,ppid,stat,etime,cmd -p "$(cat "$(sock_path monad-node.pid)" 2>/dev/null)" >&2 2>/dev/null || true
      die "monad-node exited before creating the statesync socket"
    fi
    sleep 1
  done
  [[ -S "$statesync" ]] || { tail -n 40 "$DEVNET_DIR/logs/monad-node.log" >&2 || true; die "statesync socket missing after 45s"; }

  log "starting monad (C++ execution)"
  nohup "$MONAD_BIN" --chain monad_devnet \
      --db "$DEVNET_DIR/triedb/test.db" \
      --block-db "$DEVNET_DIR/data/ledger" \
      --statesync "$statesync" \
      --log-level ERROR \
      > "$DEVNET_DIR/logs/monad-exec.log" 2>&1 &
  echo $! > "$(sock_path monad-exec.pid)"

  sleep 2

  log "starting monad-rpc on http://${RPC_ADDR}:${RPC_PORT}"
  nohup "$MONAD_RPC_BIN" \
      --ipc-path "$mempool" \
      --triedb-path "$DEVNET_DIR/triedb/" \
      --node-config "$cfg" \
      --rpc-addr "$RPC_ADDR" --rpc-port "$RPC_PORT" \
      > "$DEVNET_DIR/logs/monad-rpc.log" 2>&1 &
  echo $! > "$(sock_path monad-rpc.pid)"
}

wait_for_blocks() {
  local min="$1" deadline height p
  deadline=$(( $(date +%s) + WAIT_SECONDS ))
  while [[ $(date +%s) -lt $deadline ]]; do
    height="$(block_number)"
    if [[ -n "$height" && "$height" -ge "$min" ]]; then
      printf '%s' "$height"
      return 0
    fi
    for p in monad-node monad-exec; do
      if ! pid_of "$p" >/dev/null; then
        tail -n 40 "$DEVNET_DIR/logs/$p.log" >&2 2>/dev/null || true
        die "$p died while waiting for block ${min}"
      fi
    done
    sleep 2
  done
  tail -n 40 "$DEVNET_DIR/logs/monad-node.log" >&2 2>/dev/null || true
  die "no block #${min} after ${WAIT_SECONDS}s (height=${height:-unknown})"
}

# The system sender signs every reward transaction. Both layers need the same
# address *and* the matching key; the network pair is not available here, so a
# devnet either uses an operator-provided pair or the public fixture.
configure_system_sender() {
  if [[ -n "${MERITIUM_SYSTEM_SENDER_PRIV_KEY:-}" ]]; then
    [[ -n "${MERITIUM_SYSTEM_SENDER_ADDRESS:-}" ]] || die \
"MERITIUM_SYSTEM_SENDER_PRIV_KEY is set but MERITIUM_SYSTEM_SENDER_ADDRESS is not.
Both layers compare against that address; without it the node refuses to sign
(it will not guess from the key, because a wrong guess on a real network splits
consensus). Set it to the address the key derives to, or unset both to use the
devnet fixture."
    log "system sender: ${MERITIUM_SYSTEM_SENDER_ADDRESS} (from the environment)"
    export MERITIUM_SYSTEM_SENDER_ADDRESS
    return
  fi

  [[ -f "$DEVNET_SYSTEM_SENDER_KEY_FILE" ]] || die \
"devnet system-sender key missing: $DEVNET_SYSTEM_SENDER_KEY_FILE
It is committed on purpose (deploy/config/devnet/README.md). Restore it, or set
MERITIUM_SYSTEM_SENDER_PRIV_KEY and MERITIUM_SYSTEM_SENDER_ADDRESS yourself."

  local key
  key="$(tr -d '[:space:]' < "$DEVNET_SYSTEM_SENDER_KEY_FILE")"
  [[ "$key" =~ ^(0[xX])?[0-9a-fA-F]{64}$ ]] || die \
"$DEVNET_SYSTEM_SENDER_KEY_FILE does not contain one 32-byte hex key (${#key} characters after stripping whitespace).
Refusing to start a chain whose system sender cannot sign."

  MERITIUM_SYSTEM_SENDER_PRIV_KEY="$key"
  MERITIUM_SYSTEM_SENDER_ADDRESS="$DEVNET_SYSTEM_SENDER_ADDRESS"
  export MERITIUM_SYSTEM_SENDER_PRIV_KEY MERITIUM_SYSTEM_SENDER_ADDRESS
  log "system sender: $MERITIUM_SYSTEM_SENDER_ADDRESS (public devnet key, see deploy/config/devnet/README.md)"
}

cmd_seed() {
  # Config-only: useful for inspecting what the devnet will run with, and for
  # checking the patch logic on a machine that cannot run the binaries (there
  # is no macOS path for the execution engine, but this part is just text).
  [[ -f "$FIXTURES/node.toml" ]] || die "devnet fixtures missing: $FIXTURES"
  seed_config
  echo
  echo "----- $(node_cfg) (relevant lines)"
  grep -nE '^(chain_id|beneficiary|node_name|network_name)\s*=|^\[meritium\]|^rewards_enabled\s*=' "$(node_cfg)"
  echo
  python3 - "$(node_cfg)" <<'PY'
import sys
try:
    import tomllib
except ModuleNotFoundError:      # python < 3.11
    sys.exit(0)
cfg = tomllib.load(open(sys.argv[1], 'rb'))
print('TOML parses. chain_id =', cfg['chain_id'],
      '| rewards_enabled =', cfg.get('meritium', {}).get('rewards_enabled'))
PY
}

cmd_up() {
  preflight
  if is_running; then
    local strays
    strays="$(stray_pids | tr '\n' ' ')"
    die "devnet is already running (DEVNET_DIR=$DEVNET_DIR).
Stop it first:  $0 down
${strays:+Leftover processes with no pidfile (pids $strays) are holding the ports and sockets.}"
  fi
  configure_host
  ensure_shared_libs
  configure_system_sender
  seed_config
  init_chain
  start_node
  local height
  height="$(wait_for_blocks "$MIN_BLOCKS")"
  log "chain is producing blocks (height=$height)"
  echo
  cmd_status
  echo
  log "next: ./deploy/scripts/devnet.sh verify    # prove the emission schedule"
}

cmd_down() {
  local stopped=0 p pid
  for p in monad-rpc monad-exec monad-node; do
    if pid="$(pid_of "$p")"; then
      kill -TERM "$pid" 2>/dev/null || true
      stopped=1
    fi
  done
  if [[ "$stopped" == "0" ]]; then
    log "nothing to stop"
  else
    local i
    for i in $(seq 1 30); do
      local alive=0
      for p in monad-rpc monad-exec monad-node; do pid_of "$p" >/dev/null && alive=1; done
      [[ "$alive" == "0" ]] && break
      sleep 1
    done
    for p in monad-rpc monad-exec monad-node; do
      if pid="$(pid_of "$p")"; then
        warn "$p did not exit after 30s, sending SIGKILL"
        kill -KILL "$pid" 2>/dev/null || true
      fi
    done
    log "stopped"
  fi

  # Anything left without a pidfile (killed terminal, OOM'd parent) would keep
  # the sockets and ports and make the next `up` fail with a confusing error.
  local strays
  strays="$(stray_pids | tr '\n' ' ')"
  if [[ -n "${strays// /}" ]]; then
    warn "terminating leftover devnet processes: $strays"
    kill -TERM $strays 2>/dev/null || true
    sleep 2
    strays="$(stray_pids | tr '\n' ' ')"
    [[ -n "${strays// /}" ]] && kill -KILL $strays 2>/dev/null || true
  fi

  rm -f "$(sock_path statesync.sock)" "$(sock_path mempool.ipc)" "$(sock_path control.ipc)"
  rm -f "$(sock_path monad-node.pid)" "$(sock_path monad-exec.pid)" "$(sock_path monad-rpc.pid)"
}

cmd_reset() {
  cmd_down
  log "wiping chain data in $DEVNET_DIR"
  rm -rf "$DEVNET_DIR/triedb" "$DEVNET_DIR/data" "$DEVNET_DIR/logs"
  # config/ is kept: it holds the fixture keys. The `.seeded` marker is removed
  # so `seed_config` re-patches node.toml for this script's chain id; a dir
  # seeded before the devnet had its own id would otherwise keep the old one and
  # the node would refuse the epoch override.
  rm -f "$DEVNET_DIR/config/.seeded"
  # A wiped triedb means BFT must restart from the genesis forkpoint, which
  # forkpoint.genesis.toml already is — unless the node rewrote it while
  # running, which is why it is re-copied here.
  mkdir -p "$DEVNET_DIR/config" "$DEVNET_DIR/triedb"
  cp "$FIXTURES/forkpoint.genesis.toml" "$DEVNET_DIR/config/forkpoint.genesis.toml"
  cmd_up
}

cmd_status() {
  local height chain_id_hex chain_id
  height="$(block_number)"
  chain_id_hex="$(rpc eth_chainId '[]' 2>/dev/null \
    | python3 -c 'import sys,json
try:
    print(json.load(sys.stdin)["result"])
except Exception:
    pass' 2>/dev/null || true)"
  if [[ -n "$chain_id_hex" ]]; then
    chain_id="$(( chain_id_hex ))"
  else
    chain_id="$CHAIN_ID (configured; RPC did not answer eth_chainId)"
  fi

  echo "Meritium devnet"
  echo "  chain id     : $chain_id"
  echo "  data dir     : $DEVNET_DIR"
  echo "  RPC          : http://${RPC_ADDR}:${RPC_PORT}"
  echo "  system sender: ${MERITIUM_SYSTEM_SENDER_ADDRESS:-$DEVNET_SYSTEM_SENDER_ADDRESS} (signs the reward txs)"
  echo
  local p
  for p in monad-node monad-exec monad-rpc; do
    if pid_of "$p" >/dev/null; then
      printf '  %-10s: running (pid %s)\n' "$p" "$(pid_of "$p")"
    else
      printf '  %-10s: not running\n' "$p"
    fi
  done
  echo
  if [[ -z "$height" ]]; then
    echo "  block height : RPC unavailable"
    return 1
  fi
  echo "  block height : $height"
  echo
  python3 - "$RPC_ADDR" "$RPC_PORT" "$height" "$PER_AGENT_WEI" "$FUND_WEI" <<'PY'
import json, sys, urllib.request

addr, port, height = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
per_agent, fund = int(sys.argv[4]), int(sys.argv[5])
wallets = [
    ("Agent-1", "0xEF08abD86c983EaD2908663d1115fb8Abe4eF176"),
    ("Agent-2", "0xc50DE5Cfda3663BB128c22C5E53242548d8d752D"),
    ("Agent-3", "0xA0195DD3335B6DACFdB4f424a5A2D1DB4f6B42E1"),
    ("Agent-4", "0x086726F4C695437D9dA5c6B22EddddFfD06Ca004"),
    ("Agent-5", "0xB1157CC5c703577d40262370f1FC30C2797f4D58"),
    ("Fund",    "0x3Ca55197a258FBC3ABFDB3F3d870D7Cca8b52DEC"),
]

def call(method, params):
    body = json.dumps({"jsonrpc": "2.0", "method": method, "params": params, "id": 1}).encode()
    req = urllib.request.Request(
        f"http://{addr}:{port}", data=body,
        headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=20) as r:
        return json.load(r).get("result")

block = hex(height)
print(f"  {'wallet':8}  {'balance (MTC)':>16}  {'scheduled (MTC)':>16}")
for name, account in wallets:
    raw = call("eth_getBalance", [account, block])
    if raw is None:
        print(f"  {name:8}  {'unavailable':>16}")
        continue
    bal = int(raw, 16)
    scheduled = (fund if name == "Fund" else per_agent) * height
    print(f"  {name:8}  {bal/1e18:>16.6f}  {scheduled/1e18:>16.6f}")
PY
}

# Reads every wallet at one fixed height and asserts exact equality with the
# schedule (and the 3 MTC conservation identity). Exits non-zero on any
# mismatch, so callers can use it as a gate.
reconcile_emission() {
  local height="$1"
  python3 - "$RPC_ADDR" "$RPC_PORT" "$height" "$PER_AGENT_WEI" "$FUND_WEI" "$TOTAL_WEI" <<'PY'
import json, sys, urllib.request

addr, port, height = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
per_agent, fund, total = int(sys.argv[4]), int(sys.argv[5]), int(sys.argv[6])
agents = [
    "0xEF08abD86c983EaD2908663d1115fb8Abe4eF176",
    "0xc50DE5Cfda3663BB128c22C5E53242548d8d752D",
    "0xA0195DD3335B6DACFdB4f424a5A2D1DB4f6B42E1",
    "0x086726F4C695437D9dA5c6B22EddddFfD06Ca004",
    "0xB1157CC5c703577d40262370f1FC30C2797f4D58",
]
fund_addr = "0x3Ca55197a258FBC3ABFDB3F3d870D7Cca8b52DEC"

def balance(account):
    body = json.dumps({"jsonrpc": "2.0", "method": "eth_getBalance",
                       "params": [account, hex(height)], "id": 1}).encode()
    req = urllib.request.Request(f"http://{addr}:{port}", data=body,
                                 headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=20) as r:
        return int(json.load(r)["result"], 16)

failures = []
print(f"block {height}, balances read at that height")
agent_total = 0
for i, account in enumerate(agents, start=1):
    got = balance(account)
    want = per_agent * height
    agent_total += got
    ok = got == want
    if not ok:
        failures.append(f"Agent-{i}: got {got} wei, schedule says {want} wei")
    print(f"  Agent-{i}  {got/1e18:>14.6f} MTC  expected {want/1e18:>14.6f}  {'OK' if ok else 'MISMATCH'}")

got_fund = balance(fund_addr)
want_fund = fund * height
ok = got_fund == want_fund
if not ok:
    failures.append(f"Fund: got {got_fund} wei, schedule says {want_fund} wei")
print(f"  Fund     {got_fund/1e18:>14.6f} MTC  expected {want_fund/1e18:>14.6f}  {'OK' if ok else 'MISMATCH'}")

# Conservation: 5 x 0.594 + 0.03 == 3 MTC per block, exactly.
minted = agent_total + got_fund
want_total = total * height
ok = minted == want_total
if not ok:
    failures.append(f"total minted {minted} wei != 3 MTC x {height} = {want_total} wei")
print(f"  Total    {minted/1e18:>14.6f} MTC  expected {want_total/1e18:>14.6f}  {'OK' if ok else 'MISMATCH'}")

if failures:
    print()
    for f in failures:
        print(f"  FAIL {f}")
    # Distinguish "one block was not paid" from "the amount is wrong", because
    # the first is an off-by-one in the check and the second is a protocol bug.
    # Express the shortfall in blocks: exact multiples mean a boundary problem.
    print()
    per_block_total = 5 * per_agent + fund
    delta = minted - want_total
    if per_block_total and delta % per_block_total == 0:
        print(f"  Total is off by exactly {delta // per_block_total:+d} block(s) of 3 MTC:")
        print("  the per-block amounts are right, the block range is not "
              "(e.g. block 1 paid nothing, or the balance was read one block late).")
    else:
        print(f"  Total is off by {delta:+d} wei, which is not a whole number of "
              "3 MTC blocks — the amounts themselves disagree with the schedule.")
    sys.exit(1)
print()
print("PASS: every block paid 0.594 MTC to five founder wallets and 0.03 MTC to the")
print("      protocol fund, and the C++ execution layer accepted each block only")
print("      because the amounts matched the schedule it computed itself (M-11 B-1).")
PY
}

cmd_verify() {
  # Talks to the running chain over RPC only — deliberately not `preflight`,
  # which would demand the four binaries at their default paths. Whoever started
  # the devnet with MONAD_BIN=/elsewhere must still be able to check it.
  preflight_platform
  local height before after
  height="$(block_number)"
  [[ -n "$height" ]] || die "RPC unavailable at http://${RPC_ADDR}:${RPC_PORT} — is the devnet up?"
  [[ "$height" -ge "$MIN_BLOCKS" ]] || die "only $height blocks so far, need at least ${MIN_BLOCKS} for a meaningful check (MIN_BLOCKS)"

  # Prove it is still moving, not just that it moved.
  before="$height"
  sleep "$SAMPLE_SECONDS"
  after="$(block_number)"
  [[ -n "$after" && "$after" -gt "$before" ]] \
    || die "block height did not advance in ${SAMPLE_SECONDS}s ($before -> ${after:-unknown})"

  # Balances are read at one fixed block so the check is not racing the chain.
  reconcile_emission "$after"

  log "block growth: $before -> $after over ${SAMPLE_SECONDS}s"
}

# M-06 evidence, devnet half: make the epoch boundary actually happen and show
# the node survives it.
#
# What this proves: the boundary is detected on a live chain, the next epoch's
# validator set is fetched and installed, and block production plus emissions
# continue across it. That code path is where `EmptyValidatorSet` and
# `todo!("handle non-existent validatorset…")` live, and until the devnet got
# its own chain id no chain had ever executed it (M-06).
#
# What it does NOT prove: that the set came from the on-chain ValidatorRegistry.
# A devnet has no registry deployed, so the read falls through to the boot-time
# set — the log line it asserts is the fallback warning, and the run prints it
# so nobody can mistake this for registry evidence. That half needs a deployed
# registry and is tracked separately in deploy/MAINNET_BLOCKERS.md.
cmd_verify_epoch() {
  preflight_platform
  local override epoch height wanted deadline reads fallback chain_id_hex node_log
  override="$DEVNET_DIR/config/chain-config.override.toml"
  [[ -f "$override" ]] || die "no epoch override at $override — run '$0 seed' (or '$0 up') first.
Without it the chain runs 50,000-block epochs and no boundary can be observed."
  epoch="$(python3 -c 'import sys,tomllib
print(tomllib.load(open(sys.argv[1], "rb"))["epoch_length"])' "$override")"
  [[ "$epoch" =~ ^[0-9]+$ && "$epoch" -gt 0 ]] || die "epoch_length in $override is not a positive integer: '$epoch'"

  # Three boundaries, not one: a single crossing can be a coincidence of timing
  # (e.g. the node happened to restart at the right height). The third shows the
  # mechanism repeats.
  wanted=$(( epoch * 3 ))
  deadline=$(( $(date +%s) + EPOCH_WAIT_SECONDS ))

  log "waiting for block ${wanted} (3 x epoch_length=${epoch}) — deadline ${EPOCH_WAIT_SECONDS}s"
  while [[ $(date +%s) -lt $deadline ]]; do
    height="$(block_number)"
    if [[ -n "$height" && "$height" -ge "$wanted" ]]; then
      break
    fi
    if ! pid_alive monad-node >/dev/null; then
      tail -n 40 "$DEVNET_DIR/logs/monad-node.log" >&2 2>/dev/null || true
      die "monad-node died before block ${wanted} (at ${height:-unknown}) — see the log above"
    fi
    sleep 2
  done
  height="$(block_number)"
  [[ -n "$height" && "$height" -ge "$wanted" ]] \
    || die "only reached block ${height:-unknown} in ${EPOCH_WAIT_SECONDS}s, need ${wanted} for 3 boundaries"

  chain_id_hex="$(rpc eth_chainId '[]' 2>/dev/null \
    | python3 -c 'import sys,json
try:
    print(int(json.load(sys.stdin)["result"], 16))
except Exception:
    pass' 2>/dev/null || true)"
  [[ "$chain_id_hex" == "$CHAIN_ID" ]] \
    || die "chain reports id '${chain_id_hex:-unknown}', expected ${CHAIN_ID}.
The override is only honoured for the devnet id, so the epoch length in force is
not the one this check assumes."

  node_log="$DEVNET_DIR/logs/monad-node.log"

  # The boundary block is committed before the valset reader can read it: the
  # reader first waits for the block to be finalized in triedb ("next valset
  # not ready, sleeping"). At height 3*epoch the third read can therefore still
  # be one or two blocks away — run 48449423695 hit exactly that and died with
  # two reads at height 193. Wait for the *evidence*, not for a guessed height.
  deadline=$(( $(date +%s) + EPOCH_WAIT_SECONDS ))
  while [[ $(date +%s) -lt $deadline ]]; do
    reads="$(grep -c 'read next validator set from triedb' "$node_log" 2>/dev/null || true)"
    [[ "${reads:-0}" -ge 3 ]] && break
    if ! pid_alive monad-node >/dev/null; then
      tail -n 40 "$node_log" >&2 || true
      die "monad-node died while waiting for the third valset read"
    fi
    sleep 2
  done
  height="$(block_number)"
  fallback="$(grep -c 'using boot-time fallback' "$node_log" 2>/dev/null || true)"

  if [[ "${reads:-0}" -lt 3 ]]; then
    echo "--- last 40 lines of monad-node.log ---" >&2
    tail -n 40 "$node_log" >&2 || true
    die "found ${reads:-0} epoch-boundary validator-set reads by block ${height:-unknown}, expected at least 3.
If the log has no INFO lines at all, RUST_LOG was not 'info' (this script sets it by default)."
  fi
  [[ "${fallback:-0}" -ge 3 ]] \
    || die "only ${fallback:-0} boot-time fallback reads — the boundary fetch and the fallback normally log together, so one of them did not happen"

  if grep -q 'fallback_len=0' "$node_log"; then
    die "the fallback validator set was empty (fallback_len=0); the chain will panic at the next boundary"
  fi

  # The boundary must not cost a block's emission: same equality as `verify`,
  # read at the height that is already past three boundaries.
  reconcile_emission "$height"

  echo
  echo "epoch boundary check"
  echo "  epoch length       : ${epoch} blocks (deploy/config/devnet/chain-config.override.toml)"
  echo "  block height       : ${height} (${height} / ${epoch} = $(( height / epoch )) boundaries crossed)"
  echo "  valset reads       : ${reads} (expect >= 3, one per boundary)"
  echo "  boot-time fallback : ${fallback} (devnet has no ValidatorRegistry — see the caveat below)"
  echo "  processes          : $(pid_alive monad-node >/dev/null && printf 'monad-node ')$(pid_alive monad-exec >/dev/null && printf 'monad-exec ')$(pid_alive monad-rpc >/dev/null && printf 'monad-rpc')"
  echo
  echo "PASS: the chain crossed $(( height / epoch )) epoch boundaries and kept producing"
  echo "      blocks with the exact emission equality. Boundary detection, validator-set"
  echo "      fetch, validator-set install and the proposal path after it all executed"
  echo "      without EmptyValidatorSet."
  echo
  echo "NOT proven here: that the set came from the on-chain ValidatorRegistry. This"
  echo "      devnet has no registry deployed, so the read is served by the boot-time"
  echo "      validators.toml fallback, exactly as the log says."
}

cmd_logs() {
  local f
  for f in monad-node monad-exec monad-rpc; do
    echo "===== $f.log (last 40 lines)"
    tail -n 40 "$DEVNET_DIR/logs/$f.log" 2>/dev/null || echo "  (no log yet)"
  done
}

case "${1:-}" in
  up)     cmd_up ;;
  down)   cmd_down ;;
  status) cmd_status ;;
  verify) cmd_verify ;;
  verify-epoch) cmd_verify_epoch ;;
  logs)   cmd_logs ;;
  reset)  cmd_reset ;;
  seed)   cmd_seed ;;
  *)      usage ;;
esac
