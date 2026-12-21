#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Meritium multi-validator devnet: N validators, real BFT quorum, one host.
#
#   ./deploy/scripts/devnet-multi.sh up           start N validators + RPC
#   ./deploy/scripts/devnet-multi.sh verify       check emissions + liveness
#   ./deploy/scripts/devnet-multi.sh verify-epoch wait for 3 epoch boundaries and
#                                                 prove all validators signed
#   ./deploy/scripts/devnet-multi.sh status       height + per-node processes
#   ./deploy/scripts/devnet-multi.sh logs         tail every node's logs
#   ./deploy/scripts/devnet-multi.sh down         graceful stop
#   ./deploy/scripts/devnet-multi.sh stop-node N  stop one node, keep chain data
#   ./deploy/scripts/devnet-multi.sh start-node N restart one node, append logs
#   ./deploy/scripts/devnet-multi.sh reset        wipe chain data and start over
#   ./deploy/scripts/devnet-multi.sh seed         write configs/keys, do not start
#
# Why this exists: `devnet.sh` runs a single validator. One validator cannot
# show a multi-validator BFT quorum, leader rotation, or that an epoch boundary
# swaps/installs a set with more than one member (M-06 stays PARTIAL on that).
# This script boots N independent validators (default 3) on loopback, each with
# its own BLS + secp256k1 keystore, its own name-record signature, its own
# triedb/ledger and its own C++ execution engine, and cross-links them through
# [bootstrap] peers. With 3 validators at stake 1 each the quorum threshold is
# 2*3/3 + 1 = 3: every committed block requires a QC signed by all three.
# NODE_COUNT is configurable (2..7); NODE_COUNT=4 is used with
# devnet-multi-registry.sh to stop one active voter while the remaining 3/4
# stake still exceeds the 2/3 threshold.
#
# Requirements (same as devnet.sh plus the key tooling):
#   - Linux x86-64 with AVX2 (keccak_impl.S refuses macOS/ARM)
#   - monad, monad-mpt, monad-node, monad-rpc built for linux/amd64
#   - monad-keystore and the monad-peer-discovery `sign-name-record` example:
#       cargo build --release -p monad-keystore
#       cargo build --release -p monad-peer-discovery --example sign-name-record
#     Point the script at them with MONAD_KEYSTORE_BIN / SIGN_NAME_RECORD_BIN if
#     they live somewhere other than target/release.
#
# The validator keys are deterministic, public, throwaway devnet keys derived
# at runtime from fixed IKM strings (0x0101.. for node 1, 0x0202.. for node 2,
# ...). They are written under $DEVNET_DIR (never inside the repository) and
# carry no passphrase. They have no security value whatsoever: anyone with this
# repository can reproduce them. Do not point this chain at a public address.
#
# The system sender is the same throwaway Anvil key that devnet.sh uses (see
# deploy/config/devnet/README.md); every node's Rust txpool and C++ engine read
# the same MERITIUM_SYSTEM_SENDER_ADDRESS and key.
#
# If $DEVNET_DIR/config/validator-registry-address exists (written by
# deploy/scripts/devnet-multi-registry.sh after it deploys ValidatorRegistry),
# `up` adds [meritium].validator_registry_address to every node.toml and the
# epoch boundary reads its validator set from that contract. `reset` removes
# the file because the chain data (and the contract) are wiped.
# -----------------------------------------------------------------------------
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
MONAD_FORK="$ROOT/monad-fork/monad"
MONAD_BFT="$ROOT/monad-fork/monad-bft"
FIXTURES="$MONAD_BFT/docker/devnet/monad/config"

DEVNET_DIR="${DEVNET_DIR:-$HOME/.meritium/devnet-multi}"
RUN_DIR="${RUN_DIR:-${TMPDIR:-/tmp}/meritium-devnet-multi-$(id -u)}"
NODE_COUNT="${NODE_COUNT:-3}"
RPC_ADDR="${RPC_ADDR:-127.0.0.1}"
RPC_PORT="${RPC_PORT:-8545}"
CHAIN_ID="${CHAIN_ID:-20260402}"
BENEFICIARY="${BENEFICIARY:-0x2E84Cfb5d55F4C5d223ffD6f40137F6eC82102FA}"
WAIT_SECONDS="${WAIT_SECONDS:-420}"
MIN_BLOCKS="${MIN_BLOCKS:-30}"
SAMPLE_SECONDS="${SAMPLE_SECONDS:-5}"
EPOCH_WAIT_SECONDS="${EPOCH_WAIT_SECONDS:-600}"
BASE_P2P_PORT="${BASE_P2P_PORT:-8000}"
RUST_LOG_FILTER="${RUST_LOG:-info,monad_consensus_state=debug}"

DEVNET_CHAIN_CONFIG="$ROOT/deploy/config/devnet/chain-config.override.toml"

MONAD_BIN="${MONAD_BIN:-$MONAD_FORK/build/cmd/monad}"
MONAD_MPT_BIN="${MONAD_MPT_BIN:-$MONAD_FORK/build/category/mpt/monad-mpt}"
MONAD_NODE_BIN="${MONAD_NODE_BIN:-$MONAD_BFT/target/release/monad-node}"
MONAD_RPC_BIN="${MONAD_RPC_BIN:-$MONAD_BFT/target/release/monad-rpc}"
MONAD_KEYSTORE_BIN="${MONAD_KEYSTORE_BIN:-$MONAD_BFT/target/release/monad-keystore}"
SIGN_NAME_RECORD_BIN="${SIGN_NAME_RECORD_BIN:-$MONAD_BFT/target/release/examples/sign-name-record}"

AGENT_WALLETS=(
  0xEF08abD86c983EaD2908663d1115fb8Abe4eF176
  0xc50DE5Cfda3663BB128c22C5E53242548d8d752D
  0xA0195DD3335B6DACFdB4f424a5A2D1DB4f6B42E1
  0x086726F4C695437D9dA5c6B22EddddFfD06Ca004
  0xB1157CC5c703577d40262370f1FC30C2797f4D58
)
FUND_WALLET=0x3Ca55197a258FBC3ABFDB3F3d870D7Cca8b52DEC

DEVNET_SYSTEM_SENDER_KEY_FILE="$ROOT/deploy/config/devnet/system-sender.key"
DEVNET_SYSTEM_SENDER_ADDRESS=0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266

PER_AGENT_WEI=594000000000000000
FUND_WEI=30000000000000000
TOTAL_WEI=3000000000000000000

log()  { printf '[devnet-multi] %s\n' "$*"; }
warn() { printf '[devnet-multi] WARNING: %s\n' "$*" >&2; }
die()  { printf '[devnet-multi] ERROR: %s\n' "$*" >&2; exit 1; }

usage() {
  awk 'NR > 2 { if ($0 ~ /^# Why this exists/) exit; sub(/^# ?/, ""); print }' \
    "${BASH_SOURCE[0]}"
  exit 2
}

node_dir()        { printf '%s/node-%d' "$DEVNET_DIR" "$1"; }
node_cfg()        { printf '%s/config/node.toml' "$(node_dir "$1")"; }
node_log()        { printf '%s/logs/%s.log' "$(node_dir "$1")" "$2"; }
node_p2p_port()   { printf '%d' $(( BASE_P2P_PORT + 1000 * ($1 - 1) )); }
node_auth_port()  { printf '%d' $(( $(node_p2p_port "$1") + 1 )); }
node_pidfile()    { printf '%s/n%s-%s.pid' "$RUN_DIR" "$1" "$2"; }
sock_path()       { printf '%s/%s' "$RUN_DIR" "$1"; }

rpc() {
  local method="$1"; shift
  local params="${1:-[]}"
  curl -s --connect-timeout 5 --max-time 20 -X POST \
    -H 'Content-Type: application/json' \
    --data "{\"jsonrpc\":\"2.0\",\"method\":\"${method}\",\"params\":${params},\"id\":1}" \
    "http://${RPC_ADDR}:${RPC_PORT}"
}

block_number() {
  rpc eth_blockNumber '[]' 2>/dev/null \
    | python3 -c 'import sys,json
try:
    print(int(json.load(sys.stdin)["result"], 16))
except Exception:
    pass' 2>/dev/null || true
}

pid_is_alive() {
  local f pid
  f="$(node_pidfile "$1" "$2")"
  [[ -f "$f" ]] || return 1
  pid="$(cat "$f" 2>/dev/null || true)"
  [[ -n "$pid" ]] || return 1
  kill -0 "$pid" 2>/dev/null || return 1
  printf '%s' "$pid"
}

pid_of() {
  local f pid
  f="$(node_pidfile "$1" "$2")"
  [[ -f "$f" ]] || return 1
  pid="$(cat "$f" 2>/dev/null || true)"
  [[ -n "$pid" ]] || return 1
  kill -0 "$pid" 2>/dev/null || return 1
  if [[ -r "/proc/$pid/cmdline" ]]; then
    tr '\0' '\n' < "/proc/$pid/cmdline" | grep -qF "$DEVNET_DIR" || return 1
  fi
  printf '%s' "$pid"
}

stray_pids() {
  local d pid
  for d in /proc/[0-9]*; do
    pid="${d#/proc/}"
    [[ "$pid" == "$$" || "$pid" == "$PPID" ]] && continue
    [[ -r "$d/cmdline" ]] || continue
    if tr '\0' '\n' < "$d/cmdline" 2>/dev/null | grep -qF "$DEVNET_DIR/node-"; then
      printf '%s\n' "$pid"
    fi
  done
}

require_bin() {
  local name="$1" path="$2"
  if [[ ! -x "$path" ]]; then
    die "$name not found or not executable: $path
Build it first, or point the environment at it:
  MONAD_BIN=... MONAD_MPT_BIN=... MONAD_NODE_BIN=... MONAD_RPC_BIN=...
  MONAD_KEYSTORE_BIN=... SIGN_NAME_RECORD_BIN=..."
  fi
}

ldd_missing() {
  local bin
  for bin in "$@"; do
    ldd "$bin" 2>/dev/null | awk '/not found$/{print $1}'
  done | sort -u | paste -sd' ' -
}

ensure_shared_libs() {
  local missing
  missing="$(ldd_missing "$MONAD_NODE_BIN" "$MONAD_RPC_BIN" "$MONAD_BIN")"
  [[ -n "$missing" ]] || return 0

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
  die "these shared libraries cannot be loaded: $missing"
}

preflight_platform() {
  [[ "$(uname -s)" == "Linux" ]] || die "Linux only (uname -s = $(uname -s))."
  [[ "$(uname -m)" == "x86_64" ]] || die "x86-64 only (uname -m = $(uname -m))."
  if ! grep -qm1 avx2 /proc/cpuinfo 2>/dev/null; then
    die "CPU has no AVX2. The C++ execution engine aborts with SIGILL here."
  fi
  for tool in curl python3; do
    command -v "$tool" >/dev/null 2>&1 || die "$tool is required."
  done
  [[ "$NODE_COUNT" =~ ^[0-9]+$ && "$NODE_COUNT" -ge 2 && "$NODE_COUNT" -le 7 ]] \
    || die "NODE_COUNT must be an integer between 2 and 7 (got '$NODE_COUNT')"
}

preflight() {
  preflight_platform
  require_bin "monad" "$MONAD_BIN"
  require_bin "monad-mpt" "$MONAD_MPT_BIN"
  require_bin "monad-node" "$MONAD_NODE_BIN"
  require_bin "monad-rpc" "$MONAD_RPC_BIN"
  require_bin "monad-keystore" "$MONAD_KEYSTORE_BIN"
  require_bin "sign-name-record" "$SIGN_NAME_RECORD_BIN"

  case "$(readlink -f "$DEVNET_DIR")/" in
    "$(readlink -f "$ROOT")/"*) die "DEVNET_DIR must be outside the repository (got $DEVNET_DIR)." ;;
  esac
  [[ -f "$FIXTURES/node.toml" ]] || die "devnet fixtures missing: $FIXTURES"
  [[ -f "$FIXTURES/forkpoint.genesis.toml" ]] || die "devnet fixtures missing: $FIXTURES"
  [[ -f "$DEVNET_CHAIN_CONFIG" ]] || die "missing $DEVNET_CHAIN_CONFIG"
}

is_running() {
  local i p
  for i in $(seq 1 "$NODE_COUNT"); do
    for p in monad-node monad-exec; do
      pid_of "$i" "$p" >/dev/null && return 0
    done
  done
  pid_of 1 monad-rpc >/dev/null && return 0
  [[ -n "$(stray_pids)" ]]
}

configure_host() {
  local SUDO=()
  if [[ "$(id -u)" != "0" ]]; then
    if sudo -n true 2>/dev/null; then
      SUDO=(sudo -n)
    else
      warn "no passwordless sudo or not root: skipping huge-page / socket-buffer tuning"
    fi
  fi
  if [[ "$(id -u)" == "0" || ${#SUDO[@]} -gt 0 ]]; then
    # Each C++ engine maps ~150 x 2 MiB huge pages for its triedb I/O buffers
    # (256 MiB write + 32 MiB read + read-only contexts), so four engines need
    # ~600 pages. A workflow/host that already reserved a pool keeps it; a bare
    # host gets 1024 pages (2 GiB) so up to four engines have headroom.
    local hp
    hp="$(awk '/^HugePages_Total:/{print $2}' /proc/meminfo 2>/dev/null || echo 0)"
    if [[ "${hp:-0}" -lt 1024 ]]; then
      "${SUDO[@]}" sysctl -w vm.nr_hugepages=1024        >/dev/null 2>&1 || warn "could not reserve huge pages"
      hp="$(awk '/^HugePages_Total:/{print $2}' /proc/meminfo 2>/dev/null || echo 0)"
      if [[ "${hp:-0}" -lt 512 ]]; then
        warn "only ${hp:-0} huge pages available; $NODE_COUNT engines may fail to map buffers"
      fi
    fi
    "${SUDO[@]}" sysctl -w net.core.rmem_max=62500000   >/dev/null 2>&1 || true
    "${SUDO[@]}" sysctl -w net.core.wmem_max=62500000   >/dev/null 2>&1 || true
  fi
  ulimit -n 65536 2>/dev/null || true
}

configure_system_sender() {
  if [[ -n "${MERITIUM_SYSTEM_SENDER_PRIV_KEY:-}" ]]; then
    [[ -n "${MERITIUM_SYSTEM_SENDER_ADDRESS:-}" ]] || die \
"MERITIUM_SYSTEM_SENDER_PRIV_KEY is set but MERITIUM_SYSTEM_SENDER_ADDRESS is not."
    log "system sender: ${MERITIUM_SYSTEM_SENDER_ADDRESS} (from the environment)"
    export MERITIUM_SYSTEM_SENDER_ADDRESS
    return
  fi
  [[ -f "$DEVNET_SYSTEM_SENDER_KEY_FILE" ]] || die \
"devnet system-sender key missing: $DEVNET_SYSTEM_SENDER_KEY_FILE"
  local key
  key="$(tr -d '[:space:]' < "$DEVNET_SYSTEM_SENDER_KEY_FILE")"
  [[ "$key" =~ ^(0[xX])?[0-9a-fA-F]{64}$ ]] || die \
"$DEVNET_SYSTEM_SENDER_KEY_FILE does not contain one 32-byte hex key"
  MERITIUM_SYSTEM_SENDER_PRIV_KEY="$key"
  MERITIUM_SYSTEM_SENDER_ADDRESS="$DEVNET_SYSTEM_SENDER_ADDRESS"
  export MERITIUM_SYSTEM_SENDER_PRIV_KEY MERITIUM_SYSTEM_SENDER_ADDRESS
  log "system sender: $MERITIUM_SYSTEM_SENDER_ADDRESS (public devnet key)"
}

# Parse the public key printed by `monad-keystore ... --key-type <type>`.
parse_keystore_pubkey() {
  local kind="$1" out="$2" hex len
  case "$kind" in
    secp) hex="$(printf '%s\n' "$out" | sed -n 's/^Secp public key: //p' | tail -1)"; len=66 ;;
    bls)  hex="$(printf '%s\n' "$out" | sed -n 's/^BLS public key: //p' | tail -1)"; len=96 ;;
    *) die "parse_keystore_pubkey: bad kind $kind" ;;
  esac
  hex="$(printf '%s' "$hex" | tr -d '[:space:]"')"
  hex="${hex#0x}"
  [[ "$hex" =~ ^[0-9a-fA-F]+$ && ${#hex} -eq $len ]] \
    || die "could not parse a $kind public key (expected $len hex chars, got '$hex')"
  printf '0x%s' "$(printf '%s' "$hex" | tr 'A-F' 'a-f')"
}

ensure_node_keys() {
  local i cfgdir ikm secp_file bls_file out
  for i in $(seq 1 "$NODE_COUNT"); do
    cfgdir="$(node_dir "$i")/config"
    mkdir -p "$cfgdir"
    chmod 700 "$(node_dir "$i")" "$cfgdir"
    secp_file="$cfgdir/id-secp"
    bls_file="$cfgdir/id-bls"
    # Deterministic public test IKM: node 1 = 0x0101..., node 2 = 0x0202...
    ikm="$(python3 -c 'import sys; print(sys.argv[1] * 32)' "$(printf '%02x' "$i")")"
    if [[ ! -f "$secp_file" ]]; then
      "$MONAD_KEYSTORE_BIN" import --ikm "$ikm" --keystore-path "$secp_file" \
        --password "" --key-type secp >/dev/null \
        || die "monad-keystore import (secp) failed for node $i"
    fi
    if [[ ! -f "$bls_file" ]]; then
      "$MONAD_KEYSTORE_BIN" import --ikm "$ikm" --keystore-path "$bls_file" \
        --password "" --key-type bls >/dev/null \
        || die "monad-keystore import (bls) failed for node $i"
    fi
    chmod 600 "$secp_file" "$bls_file"
  done
}

sign_node_name_records() {
  local i cfgdir p2p auth out
  for i in $(seq 1 "$NODE_COUNT"); do
    cfgdir="$(node_dir "$i")/config"
    p2p="$(node_p2p_port "$i")"
    auth="$(node_auth_port "$i")"
    out="$("$SIGN_NAME_RECORD_BIN" \
      --address "127.0.0.1:${p2p}" \
      --authenticated-udp-port "$auth" \
      --self-record-seq-num 0 \
      --keystore-path "$cfgdir/id-secp" \
      --password "")" || die "sign-name-record failed for node $i"
    printf '%s\n' "$out" > "$cfgdir/name-record.txt"
  done
}

# Write validators.toml and every node.toml. Keys/signatures come from the
# keystores and name-record signatures produced above; nothing secret is
# committed to the repository.
write_configs() {
  local i out secp bls sig
  local keys_tsv="$DEVNET_DIR/keys.tsv"
  : > "$keys_tsv"
  for i in $(seq 1 "$NODE_COUNT"); do
    local cfgdir
    cfgdir="$(node_dir "$i")/config"
    out="$("$MONAD_KEYSTORE_BIN" recover --keystore-path "$cfgdir/id-secp" --password "" --key-type secp)"
    secp="$(parse_keystore_pubkey secp "$out")"
    out="$("$MONAD_KEYSTORE_BIN" recover --keystore-path "$cfgdir/id-bls" --password "" --key-type bls)"
    bls="$(parse_keystore_pubkey bls "$out")"
    sig="$(sed -n 's/^self_name_record_sig = "\(.*\)"$/\1/p' "$cfgdir/name-record.txt" | tail -1)"
    sig="${sig#0x}"
    [[ "$sig" =~ ^[0-9a-fA-F]{130}$ ]] \
      || die "could not parse name-record signature for node $i (got '$sig')"
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' \
      "$i" "$secp" "$bls" "0x$sig" "$(node_p2p_port "$i")" "$(node_auth_port "$i")" >> "$keys_tsv"
  done
  chmod 600 "$keys_tsv"

  python3 - "$keys_tsv" "$FIXTURES/node.toml" "$FIXTURES/forkpoint.genesis.toml" \
    "$DEVNET_CHAIN_CONFIG" "$DEVNET_DIR" "$CHAIN_ID" "$BENEFICIARY" <<'PY'
import pathlib, re, sys

keys_tsv, template_node, forkpoint, override, devnet_dir, chain_id, beneficiary = sys.argv[1:8]
nodes = []
for line in open(keys_tsv):
    i, secp, bls, sig, p2p, auth = line.rstrip("\n").split("\t")
    nodes.append({"i": int(i), "secp": secp, "bls": bls, "sig": sig,
                  "p2p": int(p2p), "auth": int(auth)})
nodes.sort(key=lambda n: n["i"])

template = open(template_node).read()

# ---- validators.toml: one epoch-1 set holding all N validators, equal stake.
vlines = ["[[validator_sets]]", "epoch = 1", ""]
for n in nodes:
    vlines += [
        "[[validator_sets.validators]]",
        f'node_id = "{n["secp"]}"',
        "stake = 1",
        f'cert_pubkey = "{n["bls"]}"',
        "",
    ]
validators_toml = "\n".join(vlines)

# ---- per-node node.toml
def set_key(text, key, value):
    pattern = re.compile(r'^' + re.escape(key) + r'\s*=.*$', re.MULTILINE)
    if not pattern.search(text):
        raise SystemExit(f"node.toml has no top-level {key} = ... line")
    return pattern.sub(f'{key} = {value}', text, count=1)

for n in nodes:
    s = template
    s = set_key(s, "chain_id", chain_id)
    s = set_key(s, "beneficiary", f'"{beneficiary}"')
    s = set_key(s, "node_name", f'"devnet-validator-{n["i"]}"')
    s = set_key(s, "network_name", '"meritium-devnet-multi"')

    # [peer_discovery]: this node's own signed name record.
    s = re.sub(r'(?m)^self_address\s*=.*$',
               f'self_address = "127.0.0.1:{n["p2p"]}"', s, count=1)
    s = re.sub(r'(?m)^self_auth_port\s*=.*$',
               f'self_auth_port = {n["auth"]}', s, count=1)
    s = re.sub(r'(?m)^self_name_record_sig\s*=.*$',
               f'self_name_record_sig = "{n["sig"]}"', s, count=1)

    # [network]: bind on all interfaces, distinct ports per node.
    s = re.sub(r'(?m)^bind_address_port\s*=.*$',
               f'bind_address_port = {n["p2p"]}', s, count=1)
    s = re.sub(r'(?m)^authenticated_bind_address_port\s*=.*$',
               f'authenticated_bind_address_port = {n["auth"]}', s, count=1)

    # [bootstrap]: every other validator, with the name record it signed.
    peers = []
    for m in nodes:
        if m["i"] == n["i"]:
            continue
        peers.append(
            "  { address = \"127.0.0.1:%d\", record_seq_num = 0, "
            "secp256k1_pubkey = \"%s\", name_record_sig = \"%s\", auth_port = %d },"
            % (m["p2p"], m["secp"], m["sig"], m["auth"])
        )
    bootstrap_block = "[bootstrap]\npeers = [\n" + "\n".join(peers) + "\n]\n"
    # Replace the whole [bootstrap] section (from its header up to the next
    # top-level table header), keeping the rest of the template untouched.
    pat = re.compile(r'(?ms)^\[bootstrap\]\n.*?(?=^\[)')
    if not pat.search(s):
        raise SystemExit("template has no [bootstrap] section")
    s = pat.sub(bootstrap_block, s, count=1)

    # [meritium] rewards_enabled = true (same rationale as devnet.sh).
    if "[meritium]" not in s:
        s = s.rstrip("\n") + "\n\n[meritium]\nrewards_enabled = true\n"
    else:
        s = re.sub(r'(?m)^rewards_enabled\s*=.*$',
                   'rewards_enabled = true', s, count=1)

    # C4 registry mode: devnet-multi-registry.sh writes the deployed contract
    # address before restarting the nodes. Inject it on every `up` so a normal
    # restart keeps sourcing the validator set from the same registry.
    reg_file = pathlib.Path(devnet_dir) / "config" / "validator-registry-address"
    if reg_file.exists():
        reg = reg_file.read_text().strip()
        if not re.fullmatch(r"0x[0-9a-fA-F]{40}", reg):
            raise SystemExit(f"bad validator-registry-address: {reg!r}")
        if re.search(r'(?m)^validator_registry_address\s*=', s):
            s = re.sub(r'(?m)^validator_registry_address\s*=.*$',
                       f'validator_registry_address = "{reg}"', s, count=1)
        else:
            s = s.replace("[meritium]\n",
                          f'[meritium]\nvalidator_registry_address = "{reg}"\n', 1)

    ndir = pathlib.Path(devnet_dir) / f"node-{n['i']}"
    (ndir / "config").mkdir(parents=True, exist_ok=True)
    (ndir / "config" / "node.toml").write_text(s)
    # Seed validators.toml and the forkpoint only on a fresh node. On a restart
    # with live chain data BFT has rewritten both (validators.toml holds the
    # last two epoch sets, forkpoint.genesis.toml the latest checkpoint);
    # overwriting them with the epoch-1 genesis fixture would make the node
    # panic with InvalidQC or disagree with its own triedb/ledger.
    val_toml = ndir / "config" / "validators.toml"
    if not val_toml.exists():
        val_toml.write_text(validators_toml)
    fp = ndir / "config" / "forkpoint.genesis.toml"
    if not fp.exists():
        fp.write_text(open(forkpoint).read())
    (ndir / "config" / "chain-config.override.toml").write_text(open(override).read())
    (ndir / "triedb").mkdir(exist_ok=True)
    (ndir / "data" / "ledger").mkdir(parents=True, exist_ok=True)
    (ndir / "data" / "wal").mkdir(parents=True, exist_ok=True)
    (ndir / "logs").mkdir(exist_ok=True)
PY

  chmod 600 "$DEVNET_DIR"/node-*/config/node.toml
  if [[ -f "$DEVNET_DIR/config/validator-registry-address" ]]; then
    log "node configs source BFT validator sets from ValidatorRegistry $(cat "$DEVNET_DIR/config/validator-registry-address")"
  fi
  log "wrote $NODE_COUNT validator sets + node configs under $DEVNET_DIR"
}

seed_config() {
  mkdir -p "$DEVNET_DIR" "$RUN_DIR"
  ensure_node_keys
  sign_node_name_records
  write_configs
  log "validator keys are deterministic public test keys — no passphrase, no security"
  log "this chain is for local development only; do not expose it"
}

init_chain() {
  local i db ledger has_db has_ledger
  for i in $(seq 1 "$NODE_COUNT"); do
    db="$(node_dir "$i")/triedb/test.db"
    ledger="$(node_dir "$i")/data/ledger"
    has_db=0; has_ledger=0
    [[ -f "$db" ]] && has_db=1
    [[ -n "$(ls -A "$ledger" 2>/dev/null || true)" ]] && has_ledger=1
    if [[ "$has_db" == "1" && "$has_ledger" == "1" ]]; then
      log "node-$i chain data already initialised"
      continue
    fi
    if [[ "$has_db" != "$has_ledger" ]]; then
      die "node-$i has partial chain data (triedb=${has_db} ledger=${has_ledger}); run '$0 reset'"
    fi
    log "node-$i: initialising triedb (sparse 512 GiB) + genesis"
    rm -f "$db"
    truncate -s 512G "$db"
    "$MONAD_MPT_BIN" --storage "$db" --create --root-offsets-chunk-count=2 2>&1 | tail -1
    "$MONAD_BIN" --chain monad_devnet --nblocks 0 \
      --db "$db" --block-db "$ledger" --log-level ERROR 2>&1 | tail -2
  done
}

# Start one node's consensus process. `append=1` preserves the existing log so
# a restarted node's epoch-boundary events remain in one audit trail; fresh
# boots truncate (append=0).
start_node_consensus() {
  local i="$1" append="${2:-0}" ndir cfg statesync mempool control
  ndir="$(node_dir "$i")"
  cfg="$(node_cfg "$i")"
  statesync="$(sock_path "n${i}-statesync.sock")"
  mempool="$(sock_path "n${i}-mempool.ipc")"
  control="$(sock_path "n${i}-control.ipc")"
  rm -f "$statesync" "$mempool" "$control"

  if [[ "$append" == "1" ]]; then
    printf '\n--- node-%s monad-node restarted at %s ---\n' "$i" "$(date -u +%FT%TZ)" \
      >> "$ndir/logs/monad-node.log"
  else
    : > "$ndir/logs/monad-node.log"
  fi
  log "node-$i: starting monad-node (p2p $(node_p2p_port "$i")/auth $(node_auth_port "$i"))"
  RUST_LOG="$RUST_LOG_FILTER" nohup "$MONAD_NODE_BIN" \
      --bls-identity  "$ndir/config/id-bls" \
      --secp-identity "$ndir/config/id-secp" \
      --node-config   "$cfg" \
      --forkpoint-config "$ndir/config/forkpoint.genesis.toml" \
      --validators-path  "$ndir/config/validators.toml" \
      --wal-path      "$ndir/data/wal" \
      --ledger-path   "$ndir/data/ledger" \
      --mempool-ipc-path "$mempool" \
      --triedb-path   "$ndir/triedb/" \
      --control-panel-ipc-path "$control" \
      --statesync-ipc-path "$statesync" \
      --persisted-peers-path "$ndir/data/peers.json" \
      --devnet-chain-config-override "$ndir/config/chain-config.override.toml" \
      >> "$ndir/logs/monad-node.log" 2>&1 &
  echo $! > "$(node_pidfile "$i" monad-node)"

  local waited=0
  while [[ $waited -lt 60 ]]; do
    [[ -S "$statesync" ]] && break
    if ! pid_is_alive "$i" monad-node >/dev/null; then
      tail -n 60 "$ndir/logs/monad-node.log" >&2 || true
      die "node-$i monad-node exited before creating its statesync socket"
    fi
    sleep 1
    waited=$((waited + 1))
  done
  [[ -S "$statesync" ]] || { tail -n 60 "$ndir/logs/monad-node.log" >&2 || true; die "node-$i statesync socket missing after 60s"; }
}

start_node_exec() {
  local i="$1" append="${2:-0}" ndir statesync
  ndir="$(node_dir "$i")"
  statesync="$(sock_path "n${i}-statesync.sock")"
  if [[ "$append" == "1" ]]; then
    printf '\n--- node-%s monad-exec restarted at %s ---\n' "$i" "$(date -u +%FT%TZ)" \
      >> "$ndir/logs/monad-exec.log"
  else
    : > "$ndir/logs/monad-exec.log"
  fi
  log "node-$i: starting monad (C++ execution)"
  nohup "$MONAD_BIN" --chain monad_devnet \
      --db "$ndir/triedb/test.db" \
      --block-db "$ndir/data/ledger" \
      --statesync "$statesync" \
      --log-level ERROR \
      >> "$ndir/logs/monad-exec.log" 2>&1 &
  echo $! > "$(node_pidfile "$i" monad-exec)"
}

start_all() {
  local i statesync
  for i in $(seq 1 "$NODE_COUNT"); do
    start_node_consensus "$i" 0
  done

  for i in $(seq 1 "$NODE_COUNT"); do
    start_node_exec "$i" 0
  done

  sleep 2
  local cfg1 ndir1
  cfg1="$(node_cfg 1)"
  ndir1="$(node_dir 1)"
  : > "$ndir1/logs/monad-rpc.log"
  log "starting monad-rpc on http://${RPC_ADDR}:${RPC_PORT} (attached to node-1)"
  nohup "$MONAD_RPC_BIN" \
      --ipc-path "$(sock_path n1-mempool.ipc)" \
      --triedb-path "$ndir1/triedb/" \
      --node-config "$cfg1" \
      --rpc-addr "$RPC_ADDR" --rpc-port "$RPC_PORT" \
      > "$ndir1/logs/monad-rpc.log" 2>&1 &
  echo $! > "$(node_pidfile 1 monad-rpc)"
}

check_all_alive() {
  local i p
  for i in $(seq 1 "$NODE_COUNT"); do
    for p in monad-node monad-exec; do
      if ! pid_of "$i" "$p" >/dev/null; then
        echo "$i $p"
        return 1
      fi
    done
  done
  pid_of 1 monad-rpc >/dev/null || { echo "1 monad-rpc"; return 1; }
  return 0
}

wait_for_blocks() {
  local min="$1" deadline height dead
  deadline=$(( $(date +%s) + WAIT_SECONDS ))
  while [[ $(date +%s) -lt $deadline ]]; do
    height="$(block_number)"
    if [[ -n "$height" && "$height" -ge "$min" ]]; then
      if ! check_all_alive >/dev/null; then
        dead="$(check_all_alive || true)"
        local di="${dead%% *}" dp="${dead##* }"
        tail -n 60 "$(node_log "$di" "$dp")" >&2 2>/dev/null || true
        die "node-$di $dp died while waiting for block ${min}"
      fi
      printf '%s' "$height"
      return 0
    fi
    if ! check_all_alive >/dev/null; then
      dead="$(check_all_alive || true)"
      local di="${dead%% *}" dp="${dead##* }"
      tail -n 80 "$(node_log "$di" "$dp")" >&2 2>/dev/null || true
      die "node-$di $dp died while waiting for block ${min}"
    fi
    sleep 2
  done
  for i in $(seq 1 "$NODE_COUNT"); do
    echo "--- node-$i monad-node tail ---" >&2
    tail -n 30 "$(node_log "$i" monad-node)" >&2 2>/dev/null || true
  done
  die "no block #${min} after ${WAIT_SECONDS}s (height=${height:-unknown})"
}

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
    if got != want:
        failures.append(f"Agent-{i}: got {got} wei, schedule says {want} wei")
    print(f"  Agent-{i}  {got/1e18:>14.6f} MTC  expected {want/1e18:>14.6f}  {'OK' if got == want else 'MISMATCH'}")

got_fund = balance(fund_addr)
want_fund = fund * height
if got_fund != want_fund:
    failures.append(f"Fund: got {got_fund} wei, schedule says {want_fund} wei")
print(f"  Fund     {got_fund/1e18:>14.6f} MTC  expected {want_fund/1e18:>14.6f}  {'OK' if got_fund == want_fund else 'MISMATCH'}")

minted = agent_total + got_fund
want_total = total * height
if minted != want_total:
    failures.append(f"total minted {minted} wei != 3 MTC x {height} = {want_total} wei")
print(f"  Total    {minted/1e18:>14.6f} MTC  expected {want_total/1e18:>14.6f}  {'OK' if minted == want_total else 'MISMATCH'}")

if failures:
    for f in failures:
        print(f"  FAIL {f}")
    sys.exit(1)
print("PASS: every block paid 0.594 MTC to five founder wallets and 0.03 MTC to the protocol fund")
PY
}

cmd_up() {
  preflight
  if is_running; then
    local strays
    strays="$(stray_pids | tr '\n' ' ')"
    die "multi-validator devnet is already running (DEVNET_DIR=$DEVNET_DIR).
Stop it first: $0 down
${strays:+Leftover processes (pids $strays) are holding ports/sockets.}"
  fi
  configure_host
  ensure_shared_libs
  configure_system_sender
  seed_config
  init_chain
  start_all
  local height
  height="$(wait_for_blocks "$MIN_BLOCKS")"
  log "chain is producing blocks with $NODE_COUNT validators (height=$height)"
  echo
  cmd_status
  echo
  log "next: $0 verify && $0 verify-epoch"
}

cmd_down() {
  local stopped=0 i p pid
  # RPC first, then executors, then consensus nodes.
  if pid="$(pid_of 1 monad-rpc || true)" && [[ -n "$pid" ]]; then
    kill -TERM "$pid" 2>/dev/null || true; stopped=1
  fi
  for p in monad-exec monad-node; do
    for i in $(seq 1 "$NODE_COUNT"); do
      if pid="$(pid_of "$i" "$p" || true)" && [[ -n "$pid" ]]; then
        kill -TERM "$pid" 2>/dev/null || true; stopped=1
      fi
    done
  done
  if [[ "$stopped" == "0" ]]; then
    log "nothing to stop"
  else
    local w alive
    for w in $(seq 1 30); do
      alive=0
      pid_of 1 monad-rpc >/dev/null && alive=1
      for p in monad-exec monad-node; do
        for i in $(seq 1 "$NODE_COUNT"); do
          pid_of "$i" "$p" >/dev/null && alive=1
        done
      done
      [[ "$alive" == "0" ]] && break
      sleep 1
    done
    for p in monad-exec monad-node; do
      for i in $(seq 1 "$NODE_COUNT"); do
        pid="$(pid_of "$i" "$p" || true)"
        if [[ -n "$pid" ]]; then
          warn "node-$i $p did not exit after 30s, sending SIGKILL"
          kill -KILL "$pid" 2>/dev/null || true
        fi
      done
    done
    log "stopped"
  fi

  local strays
  strays="$(stray_pids | tr '\n' ' ')"
  if [[ -n "${strays// /}" ]]; then
    warn "terminating leftover devnet processes: $strays"
    kill -TERM $strays 2>/dev/null || true
    sleep 2
    strays="$(stray_pids | tr '\n' ' ')"
    [[ -n "${strays// /}" ]] && kill -KILL $strays 2>/dev/null || true
  fi

  for i in $(seq 1 "$NODE_COUNT"); do
    rm -f "$(sock_path "n${i}-statesync.sock")" "$(sock_path "n${i}-mempool.ipc")" \
          "$(sock_path "n${i}-control.ipc")" \
          "$(node_pidfile "$i" monad-node)" "$(node_pidfile "$i" monad-exec)" \
          "$(node_pidfile "$i" monad-rpc)"
  done
}

# Stop one node's execution + consensus processes without touching its chain
# data or the RPC. Used to observe quorum loss and restart recovery.
cmd_stop_node() {
  local i="${1:-}" p pid deadline waited
  [[ "$i" =~ ^[0-9]+$ && "$i" -ge 1 && "$i" -le "$NODE_COUNT" ]] \
    || die "usage: $0 stop-node <1..${NODE_COUNT}>"
  for p in monad-exec monad-node; do
    if pid="$(pid_of "$i" "$p" || true)" && [[ -n "$pid" ]]; then
      kill -TERM "$pid" 2>/dev/null || true
    fi
  done
  for p in monad-exec monad-node; do
    deadline=$(( $(date +%s) + 20 ))
    while [[ $(date +%s) -lt $deadline ]]; do
      pid_of "$i" "$p" >/dev/null || break
      sleep 1
    done
    pid="$(pid_of "$i" "$p" || true)"
    if [[ -n "$pid" ]]; then
      warn "node-$i $p did not exit after 20s, sending SIGKILL"
      kill -KILL "$pid" 2>/dev/null || true
      sleep 1
    fi
    rm -f "$(node_pidfile "$i" "$p")"
  done
  rm -f "$(sock_path "n${i}-statesync.sock")" "$(sock_path "n${i}-mempool.ipc")" \
        "$(sock_path "n${i}-control.ipc")"
  waited=0
  while [[ $waited -lt 10 ]]; do
    pid_of "$i" monad-node >/dev/null || pid_of "$i" monad-exec >/dev/null || break
    sleep 1
    waited=$((waited + 1))
  done
  log "node-$i stopped (chain data and logs kept)"
}

# Restart one stopped node against its existing chain data. Appends to the
# node's logs so earlier epoch-boundary evidence is not lost.
cmd_start_node() {
  local i="${1:-}"
  [[ "$i" =~ ^[0-9]+$ && "$i" -ge 1 && "$i" -le "$NODE_COUNT" ]] \
    || die "usage: $0 start-node <1..${NODE_COUNT}>"
  preflight
  [[ -f "$(node_cfg "$i")" ]] || die "missing config for node-$i; run '$0 up' first"
  configure_host
  ensure_shared_libs
  configure_system_sender
  start_node_consensus "$i" 1
  start_node_exec "$i" 1
  sleep 2
  pid_is_alive "$i" monad-node >/dev/null || die "node-$i monad-node not running after restart"
  pid_is_alive "$i" monad-exec >/dev/null || die "node-$i monad-exec not running after restart"
  log "node-$i restarted (log appended)"
}

cmd_reset() {
  cmd_down
  log "wiping chain data in $DEVNET_DIR"
  # The ValidatorRegistry contract lives in the chain data being wiped; a
  # stale address would make the fresh chain fail to read its set at the next
  # boundary (it would fall through, but the config would be lying).
  rm -f "$DEVNET_DIR/config/validator-registry-address"
  local i
  for i in $(seq 1 "$NODE_COUNT"); do
    rm -rf "$(node_dir "$i")/triedb" "$(node_dir "$i")/data" "$(node_dir "$i")/logs"
    # A wiped triedb means BFT must restart from the genesis forkpoint and the
    # epoch-1 validators.toml fixture. While running the node rewrote both
    # (replacing the forkpoint and keeping only the last two epoch sets in
    # validators.toml); remove them all so write_configs restores the pristine
    # fixtures on the next up.
    find "$(node_dir "$i")/config" -maxdepth 1 -type f \
      \( -name 'forkpoint.genesis.*' -o -name 'validators.toml' -o -name 'validators.toml.*' \) \
      -delete
  done
  cmd_up
}

cmd_status() {
  local height chain_id_hex chain_id i p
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

  echo "Meritium multi-validator devnet"
  echo "  chain id     : $chain_id"
  echo "  validators   : $NODE_COUNT (each stake 1; quorum requires $(( (2 * NODE_COUNT) / 3 + 1 )))"
  echo "  block height : ${height:-unknown}"
  echo "  data dir     : $DEVNET_DIR"
  echo "  RPC          : http://${RPC_ADDR}:${RPC_PORT} (attached to node-1)"
  echo "  system sender: ${MERITIUM_SYSTEM_SENDER_ADDRESS:-$DEVNET_SYSTEM_SENDER_ADDRESS}"
  echo
  for i in $(seq 1 "$NODE_COUNT"); do
    local line="  node-$i (p2p $(node_p2p_port "$i"), auth $(node_auth_port "$i")):"
    for p in monad-node monad-exec; do
      if pid_of "$i" "$p" >/dev/null; then
        line="$line $p=pid$(pid_of "$i" "$p")"
      else
        line="$line $p=STOPPED"
      fi
    done
    echo "$line"
  done
  if pid_of 1 monad-rpc >/dev/null; then
    echo "  monad-rpc (RPC :${RPC_PORT}): pid$(pid_of 1 monad-rpc)"
  else
    echo "  monad-rpc (RPC :${RPC_PORT}): STOPPED"
  fi
}

cmd_verify() {
  preflight_platform
  local height before after
  height="$(block_number)"
  [[ -n "$height" ]] || die "RPC unavailable at http://${RPC_ADDR}:${RPC_PORT}"
  [[ "$height" -ge "$MIN_BLOCKS" ]] || die "only $height blocks so far, need at least ${MIN_BLOCKS} (MIN_BLOCKS)"
  before="$height"
  sleep "$SAMPLE_SECONDS"
  after="$(block_number)"
  [[ -n "$after" && "$after" -gt "$before" ]] \
    || die "block height did not advance in ${SAMPLE_SECONDS}s ($before -> ${after:-unknown})"
  local dead
  if ! dead="$(check_all_alive)"; then
    local di="${dead%% *}" dp="${dead##* }"
    tail -n 60 "$(node_log "$di" "$dp")" >&2 2>/dev/null || true
    die "node-$di $dp is not running"
  fi
  reconcile_emission "$after"
  log "block growth: $before -> $after over ${SAMPLE_SECONDS}s; all $NODE_COUNT node process pairs + RPC alive"
}

cmd_verify_epoch() {
  preflight_platform
  local override epoch wanted height deadline reads fallback i
  override="$(node_dir 1)/config/chain-config.override.toml"
  [[ -f "$override" ]] || die "no epoch override at $override; run '$0 up' first"
  epoch="$(python3 -c 'import sys,tomllib
print(tomllib.load(open(sys.argv[1], "rb"))["epoch_length"])' "$override")"
  [[ "$epoch" =~ ^[0-9]+$ && "$epoch" -gt 0 ]] || die "bad epoch_length in $override: '$epoch'"
  wanted=$(( epoch * 3 ))
  log "waiting for block ${wanted} (3 x epoch_length=${epoch}) — deadline ${EPOCH_WAIT_SECONDS}s"
  deadline=$(( $(date +%s) + EPOCH_WAIT_SECONDS ))
  while [[ $(date +%s) -lt $deadline ]]; do
    height="$(block_number)"
    if [[ -n "$height" && "$height" -ge "$wanted" ]]; then
      break
    fi
    local dead
    if ! dead="$(check_all_alive)"; then
      local di="${dead%% *}" dp="${dead##* }"
      tail -n 80 "$(node_log "$di" "$dp")" >&2 2>/dev/null || true
      die "node-$di $dp died before block ${wanted} (at ${height:-unknown})"
    fi
    sleep 2
  done
  height="$(block_number)"
  [[ -n "$height" && "$height" -ge "$wanted" ]] \
    || die "only reached block ${height:-unknown} in ${EPOCH_WAIT_SECONDS}s, need ${wanted} for 3 boundaries"

  local chain_id_hex
  chain_id_hex="$(rpc eth_chainId '[]' 2>/dev/null \
    | python3 -c 'import sys,json
try:
    print(int(json.load(sys.stdin)["result"], 16))
except Exception:
    pass' 2>/dev/null || true)"
  [[ "$chain_id_hex" == "$CHAIN_ID" ]] \
    || die "chain reports id '${chain_id_hex:-unknown}', expected ${CHAIN_ID}"

  # Wait for the boundary evidence in every node's log, not just a height.
  deadline=$(( $(date +%s) + 120 ))
  while [[ $(date +%s) -lt $deadline ]]; do
    local all_ready=1
    for i in $(seq 1 "$NODE_COUNT"); do
      reads="$(grep -c 'read next validator set from triedb' "$(node_log "$i" monad-node)" 2>/dev/null || true)"
      [[ "${reads:-0}" -ge 3 ]] || all_ready=0
    done
    [[ "$all_ready" == "1" ]] && break
    sleep 2
  done

  # Inspect every node's monad-node log. The node writes JSON lines, so parse
  # them as JSON instead of grepping for human-formatted field names: the
  # fields live under "fields" as {"message": ..., "fallback_len": 3, ...}.
  # The check proves, per node:
  #   * >= 3 boundary validator-set reads, each naming all N validator keys
  #     (the set read from triedb is the full N-validator set, not a singleton
  #     and not an empty set),
  #   * >= 3 boot-time fallback reads with fallback_len == N,
  #   * the startup fallback set has length N,
  #   * across all nodes, every validator appears as a vote author and as a
  #     proposal author (leader rotation), and no unknown author appears.
  local keys_tsv="$DEVNET_DIR/keys.tsv"
  [[ -f "$keys_tsv" ]] || die "missing $keys_tsv (run '$0 seed' first)"
  local -a node_logs=()
  for i in $(seq 1 "$NODE_COUNT"); do
    node_logs+=("$(node_log "$i" monad-node)")
  done
  python3 - "$keys_tsv" "$NODE_COUNT" "${node_logs[@]}" <<'PY'
import json, sys

keys_tsv, n_nodes, log_paths = sys.argv[1], int(sys.argv[2]), sys.argv[3:]
if len(log_paths) != n_nodes:
    raise SystemExit(f"FAIL: expected {n_nodes} node logs, got {len(log_paths)}")

def canon_hex(value):
    value = str(value).strip().lower()
    return value[2:] if value.startswith("0x") else value

validators = {}   # secp hex -> node index
bls_keys = set()
for line in open(keys_tsv):
    parts = line.rstrip("\n").split("\t")
    if len(parts) < 6:
        continue
    idx, secp, bls, _sig, _p2p, _auth = parts
    validators[canon_hex(secp)] = int(idx)
    bls_keys.add(canon_hex(bls))
if len(validators) != n_nodes:
    raise SystemExit(f"FAIL: keys.tsv lists {len(validators)} validators, expected {n_nodes}")
secp_set = set(validators)

def as_int(v):
    try:
        return int(v)
    except (TypeError, ValueError):
        return None

def iter_events(path):
    for raw in open(path, errors="replace"):
        raw = raw.strip()
        if not raw.startswith("{"):
            continue
        try:
            obj = json.loads(raw)
        except Exception:
            continue
        fields = obj.get("fields")
        if not isinstance(fields, dict):
            continue
        yield raw, fields

proposal_authors = set()
vote_authors = set()
proposal_by_node = {}
vote_by_node = {}
failures = []

for idx, path in enumerate(log_paths, start=1):
    reads = 0
    read_bad = 0
    fallback_good = 0
    fallback_all = 0
    startup_fallback = None
    prop_here = set()
    vote_here = set()
    for raw, fields in iter_events(path):
        msg = str(fields.get("message", ""))
        if msg == "read next validator set from triedb":
            reads += 1
            low = raw.lower()
            missing = [k for k in secp_set if k not in low]
            missing += [k for k in bls_keys if k not in low]
            if missing:
                read_bad += 1
                failures.append(
                    f"node-{idx} read #{reads} does not name every validator key "
                    f"(missing {len(missing)} of {n_nodes + len(bls_keys)})"
                )
        elif msg.startswith("triedb returned no valset; using boot-time fallback"):
            fallback_all += 1
            if as_int(fields.get("fallback_len")) == n_nodes:
                fallback_good += 1
        elif msg == "prepared triedb validator-set fallback from validators.toml":
            startup_fallback = as_int(fields.get("fallback_len"))
        elif msg == "proposal message":
            a = canon_hex(fields.get("author", ""))
            prop_here.add(a)
            proposal_authors.add(a)
        elif msg == "vote message":
            a = canon_hex(fields.get("author", ""))
            vote_here.add(a)
            vote_authors.add(a)
    proposal_by_node[idx] = prop_here
    vote_by_node[idx] = vote_here

    if reads < 3:
        failures.append(f"node-{idx}: {reads} epoch-boundary validator-set reads, expected >= 3")
    if fallback_all < 3:
        failures.append(f"node-{idx}: {fallback_all} boot-time fallback reads, expected >= 3")
    if fallback_good < 3:
        failures.append(
            f"node-{idx}: only {fallback_good} fallback reads reported fallback_len={n_nodes} "
            f"(saw {fallback_all} fallback reads)"
        )
    if startup_fallback != n_nodes:
        failures.append(
            f"node-{idx}: startup fallback_len={startup_fallback!r}, expected {n_nodes}"
        )
    # Every node should hear the other validators (and, depending on local
    # delivery, its own) propose and vote. With N=3 that is at least 2 others.
    if len(prop_here) < n_nodes - 1:
        failures.append(
            f"node-{idx}: saw {len(prop_here)} distinct proposal authors, expected >= {n_nodes - 1}"
        )
    if len(vote_here) < n_nodes - 1:
        failures.append(
            f"node-{idx}: saw {len(vote_here)} distinct vote authors, expected >= {n_nodes - 1}"
        )
    print(
        f"  node-{idx}: {reads} boundary valset reads, {fallback_good}/{fallback_all} fallback reads "
        f"with fallback_len={n_nodes}, startup fallback_len={startup_fallback}"
    )
    print(
        f"          distinct authors in node-{idx} log: "
        f"proposals={len(prop_here)} votes={len(vote_here)}"
    )

unknown_prop = proposal_authors - secp_set
unknown_vote = vote_authors - secp_set
if unknown_prop:
    failures.append(f"unknown proposal authors (not in validators.toml): {sorted(unknown_prop)}")
if unknown_vote:
    failures.append(f"unknown vote authors (not in validators.toml): {sorted(unknown_vote)}")
if len(vote_authors) != n_nodes:
    failures.append(
        f"aggregate vote authors = {len(vote_authors)} distinct, expected all {n_nodes}: "
        f"{sorted(vote_authors)}"
    )
if len(proposal_authors) != n_nodes:
    failures.append(
        f"aggregate proposal authors = {len(proposal_authors)} distinct, expected all {n_nodes} "
        f"(leader rotation over equal stakes): {sorted(proposal_authors)}"
    )
print(f"  aggregate: proposals from {len(proposal_authors)}/{n_nodes} validators, "
      f"votes from {len(vote_authors)}/{n_nodes} validators")

if failures:
    for f in failures:
        print(f"  FAIL: {f}")
    sys.exit(1)
print("PASS: every node read a full N-validator set at each boundary, and all validators "
      "proposed and voted")
PY

  for i in $(seq 1 "$NODE_COUNT"); do
    if ! pid_of "$i" monad-node >/dev/null || ! pid_of "$i" monad-exec >/dev/null; then
      die "node-$i processes are not alive after the boundary"
    fi
  done
  echo "  all $NODE_COUNT node process pairs alive after the boundaries"

  reconcile_emission "$height"
  echo
  echo "epoch boundary check (multi-validator)"
  echo "  validators         : $NODE_COUNT (quorum threshold $(( (2 * NODE_COUNT) / 3 + 1 )) of $NODE_COUNT)"
  echo "  epoch length       : ${epoch} blocks"
  echo "  block height       : ${height} ($(( height / epoch )) boundaries crossed)"
  echo "  all nodes alive    : $NODE_COUNT/$NODE_COUNT monad-node + monad-exec, plus monad-rpc"
  echo
  echo "PASS: $NODE_COUNT independent validators crossed 3 epoch boundaries together, kept the exact"
  echo "      emission equality, rotated proposers and all voted in the QC."
  echo
  echo "NOT proven here: slash / exit-notice filtering, a validator set that actually changes"
  echo "      membership at a boundary, the 50,000-block epoch, or a public network."
}

cmd_logs() {
  local i
  for i in $(seq 1 "$NODE_COUNT"); do
    echo "===== node-$i monad-node.log (last 30 lines)"
    tail -n 30 "$(node_log "$i" monad-node)" 2>/dev/null || echo "  (no log yet)"
    echo "===== node-$i monad-exec.log (last 15 lines)"
    tail -n 15 "$(node_log "$i" monad-exec)" 2>/dev/null || echo "  (no log yet)"
  done
  echo "===== monad-rpc.log (last 20 lines)"
  tail -n 20 "$(node_log 1 monad-rpc)" 2>/dev/null || echo "  (no log yet)"
}

case "${1:-}" in
  up)           cmd_up ;;
  down)         cmd_down ;;
  stop-node)    cmd_stop_node "${2:-}" ;;
  start-node)   cmd_start_node "${2:-}" ;;
  status)       cmd_status ;;
  verify)       cmd_verify ;;
  verify-epoch) cmd_verify_epoch ;;
  logs)         cmd_logs ;;
  reset)        cmd_reset ;;
  seed)         preflight; seed_config ;;
  *)            usage ;;
esac
