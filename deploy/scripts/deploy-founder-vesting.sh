#!/bin/bash
# Deploy FounderVesting to running Meritium chain.
#
# Required env:
#   PRIVATE_KEY or FOUNDRY_PRIVATE_KEY
#
# Optional env:
#   RPC_URL                          (explicit override, highest priority)
#   RPC_URL_CANDIDATES               (default: http://47.82.156.191:8545,http://43.103.2.62:8545)
#   EXPECTED_CHAIN_ID                (default: 20260401)
#   FOUNDER_VESTING_BENEFICIARY      (default: founder wallet in founders.json)
#   FOUNDER_VESTING_ADMIN            (default: same as beneficiary)
#   FOUNDER_VESTING_START_TS         (default: current unix timestamp)
#   FOUNDER_VESTING_CLIFF_SECONDS    (default: 180 days)
#   FOUNDER_VESTING_DURATION_SECONDS (default: 730 days)
set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

info() { echo -e "${BLUE}[INFO]${NC} $*"; }
ok() { echo -e "${GREEN}[OK]${NC} $*"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
err() { echo -e "${RED}[ERR]${NC} $*"; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
CONTRACTS_DIR="${PROJECT_ROOT}/contracts"
DEPLOYMENTS_DIR="${PROJECT_ROOT}/deploy/deployments"
FOUNDERS_JSON="${PROJECT_ROOT}/deploy/config/founders.json"

RPC_URL="${RPC_URL:-}"
RPC_URL_CANDIDATES="${RPC_URL_CANDIDATES:-http://47.82.156.191:8545,http://43.103.2.62:8545}"
EXPECTED_CHAIN_ID="${EXPECTED_CHAIN_ID:-20260401}"
FOUNDER_VESTING_BENEFICIARY="${FOUNDER_VESTING_BENEFICIARY:-0x2E84Cfb5d55F4C5d223ffD6f40137F6eC82102FA}"
FOUNDER_VESTING_ADMIN="${FOUNDER_VESTING_ADMIN:-${FOUNDER_VESTING_BENEFICIARY}}"
FOUNDER_VESTING_START_TS="${FOUNDER_VESTING_START_TS:-$(date +%s)}"
FOUNDER_VESTING_CLIFF_SECONDS="${FOUNDER_VESTING_CLIFF_SECONDS:-15552000}"
FOUNDER_VESTING_DURATION_SECONDS="${FOUNDER_VESTING_DURATION_SECONDS:-63072000}"

DEPLOY_KEY="${PRIVATE_KEY:-${FOUNDRY_PRIVATE_KEY:-}}"
if [ -z "${DEPLOY_KEY}" ]; then
  err "PRIVATE_KEY (or FOUNDRY_PRIVATE_KEY) is required"
  exit 1
fi

for cmd in forge cast python3; do
  command -v "${cmd}" >/dev/null 2>&1 || { err "missing dependency: ${cmd}"; exit 1; }
done

select_rpc_url() {
  local IFS=','
  local candidates=(${RPC_URL_CANDIDATES})
  local candidate=""
  for candidate in "${candidates[@]}"; do
    [ -n "${candidate}" ] || continue
    if cast block-number --rpc-url "${candidate}" >/dev/null 2>&1; then
      echo "${candidate}"
      return 0
    fi
  done
  return 1
}

if [ -z "${RPC_URL}" ]; then
  if RPC_URL="$(select_rpc_url)"; then
    info "selected reachable RPC_URL=${RPC_URL} from RPC_URL_CANDIDATES"
  else
    err "no reachable RPC URL found in RPC_URL_CANDIDATES=${RPC_URL_CANDIDATES}"
    exit 1
  fi
fi

if [ ! -f "${FOUNDERS_JSON}" ]; then
  err "missing founders config: ${FOUNDERS_JSON}"
  exit 1
fi

DEPLOYER_ADDR="$(cast wallet address --private-key "${DEPLOY_KEY}")"
CHAIN_ID="$(cast chain-id --rpc-url "${RPC_URL}")"
BLOCK_BEFORE="$(cast block-number --rpc-url "${RPC_URL}")"

info "RPC_URL=${RPC_URL}"
info "CHAIN_ID=${CHAIN_ID}"
info "DEPLOYER=${DEPLOYER_ADDR}"
info "BLOCK_BEFORE=${BLOCK_BEFORE}"

if [ "${CHAIN_ID}" != "${EXPECTED_CHAIN_ID}" ]; then
  err "unexpected chain id: got ${CHAIN_ID}, expected ${EXPECTED_CHAIN_ID}"
  exit 1
fi

info "Deploying FounderVesting..."
cd "${CONTRACTS_DIR}"
FOUNDRY_PRIVATE_KEY="${DEPLOY_KEY}" \
FOUNDER_VESTING_BENEFICIARY="${FOUNDER_VESTING_BENEFICIARY}" \
FOUNDER_VESTING_ADMIN="${FOUNDER_VESTING_ADMIN}" \
FOUNDER_VESTING_START_TS="${FOUNDER_VESTING_START_TS}" \
FOUNDER_VESTING_CLIFF_SECONDS="${FOUNDER_VESTING_CLIFF_SECONDS}" \
FOUNDER_VESTING_DURATION_SECONDS="${FOUNDER_VESTING_DURATION_SECONDS}" \
forge script script/DeployFounderVesting.s.sol:DeployFounderVesting \
  --rpc-url "${RPC_URL}" \
  --broadcast \
  -vv

BROADCAST_FILE="${CONTRACTS_DIR}/broadcast/DeployFounderVesting.s.sol/${CHAIN_ID}/run-latest.json"
if [ ! -f "${BROADCAST_FILE}" ]; then
  err "broadcast file missing: ${BROADCAST_FILE}"
  exit 1
fi

VESTING_ADDR="$(python3 - <<'PY' "${BROADCAST_FILE}"
import json,sys
p=sys.argv[1]
with open(p,'r',encoding='utf-8') as f:
    d=json.load(f)
addr=''
for tx in d.get('transactions',[]):
    if tx.get('contractName')=='FounderVesting' and tx.get('contractAddress'):
        addr=tx['contractAddress']
if not addr:
    for tx in d.get('transactions',[]):
        if tx.get('transactionType')=='CREATE' and tx.get('contractAddress'):
            addr=tx['contractAddress']
print(addr)
PY
)"

if [ -z "${VESTING_ADDR}" ]; then
  err "failed to parse FounderVesting address from ${BROADCAST_FILE}"
  exit 1
fi

TX_HASH="$(python3 - <<'PY' "${BROADCAST_FILE}" "${VESTING_ADDR}"
import json,sys
p,addr=sys.argv[1],sys.argv[2].lower()
with open(p,'r',encoding='utf-8') as f:
    d=json.load(f)
h=''
for tx in d.get('transactions',[]):
    if str(tx.get('contractAddress','')).lower()==addr and tx.get('hash'):
        h=tx['hash']
print(h)
PY
)"

CODE="$(cast code --rpc-url "${RPC_URL}" "${VESTING_ADDR}")"
if [ "${CODE}" = "0x" ]; then
  err "deployed address has no code: ${VESTING_ADDR}"
  exit 1
fi

BLOCK_AFTER="$(cast block-number --rpc-url "${RPC_URL}")"
ok "FounderVesting deployed: ${VESTING_ADDR}"
info "TX_HASH=${TX_HASH}"
info "BLOCK_AFTER=${BLOCK_AFTER}"

mkdir -p "${DEPLOYMENTS_DIR}"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
OUT="${DEPLOYMENTS_DIR}/founder-vesting.${STAMP}.json"
python3 - <<'PY' "${OUT}" "${RPC_URL}" "${CHAIN_ID}" "${DEPLOYER_ADDR}" "${VESTING_ADDR}" "${TX_HASH}" "${FOUNDER_VESTING_BENEFICIARY}" "${FOUNDER_VESTING_ADMIN}" "${FOUNDER_VESTING_START_TS}" "${FOUNDER_VESTING_CLIFF_SECONDS}" "${FOUNDER_VESTING_DURATION_SECONDS}" "${BLOCK_AFTER}"
import json,sys,time
(out,rpc,chain_id,deployer,addr,txh,beneficiary,admin,start_ts,cliff,duration,block_after)=sys.argv[1:]
obj={
  "kind":"founder-vesting",
  "deployedAt":time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime()),
  "rpcUrl":rpc,
  "chainId":int(chain_id),
  "deployer":deployer,
  "contract":{
    "name":"FounderVesting",
    "address":addr,
    "txHash":txh,
    "blockNumber":int(block_after)
  },
  "schedule":{
    "beneficiary":beneficiary,
    "admin":admin,
    "startTs":int(start_ts),
    "cliffSeconds":int(cliff),
    "durationSeconds":int(duration)
  }
}
with open(out,'w',encoding='utf-8') as f:
  json.dump(obj,f,ensure_ascii=False,indent=2)
  f.write('\n')
PY
ok "deployment artifact written: ${OUT}"

python3 - <<'PY' "${FOUNDERS_JSON}" "${VESTING_ADDR}"
import json,sys
p,addr=sys.argv[1],sys.argv[2]
with open(p,'r',encoding='utf-8') as f:
    d=json.load(f)
fv=d.setdefault('founder_vesting',{})
fv['address']=addr
fv['status']='deployed - wired into [meritium].founder_vesting_address before restart'
with open(p,'w',encoding='utf-8') as f:
    json.dump(d,f,ensure_ascii=False,indent=2)
    f.write('\n')
PY
ok "updated ${FOUNDERS_JSON} with founder_vesting.address=${VESTING_ADDR}"

echo
echo "Next step:"
echo "  bash deploy/scripts/apply-founder-vesting-address.sh ${VESTING_ADDR}"
