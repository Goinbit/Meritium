#!/usr/bin/env bash
# =============================================================================
# Meritium Anvil 部署演练 smoke — 验证 MainnetDeploy.s.sol 全链可执行
#
# 背景（2026-11-04）: 13 个部署脚本此前从未被执行过。本演练已揪出并修复：
#   1. MeritiumProxy 构造器 init-data payload 错误（contracts 侧已修）
#   2. 脚本给 MTCToken 传不存在的 initialize(address)
#   3. 给构造器初始化合约套 proxy 的反模式（proxy 存储全空）
# 本脚本固化演练，防止脚本回归为"从未跑过的代码"。
#
# 用法: bash deploy/scripts/anvil-deploy-smoke.sh
# 依赖: foundry (anvil/forge/cast) 在 PATH
# =============================================================================
set -euo pipefail

cd "$(dirname "$0")/../.."

PORT=8545
RPC="http://127.0.0.1:${PORT}"
ANVIL_PID=""

# Anvil 公开测试私钥（本地演练专用，无真实资产）
DEPLOYER_KEY=0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80
DEPLOYER=0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266
MULTISIG_OWNER=0x70997970C51812dc3A010C7d01b50e0d17dc79C8
EMERGENCY_ADMIN=0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC
VERIFIER=0x90F79bf6EB2c4f870365E785982E1f101E93b906

cleanup() {
    if [ -n "$ANVIL_PID" ]; then kill "$ANVIL_PID" 2>/dev/null || true; fi
}
trap cleanup EXIT

echo "==> 启动 anvil (chain_id 888, 主网链 ID)"
anvil --port "$PORT" --chain-id 888 --block-time 1 > /tmp/anvil-smoke.log 2>&1 &
ANVIL_PID=$!
for i in $(seq 1 30); do
    if cast block-number --rpc-url "$RPC" >/dev/null 2>&1; then break; fi
    sleep 0.5
done
cast block-number --rpc-url "$RPC" >/dev/null

echo "==> 执行 MainnetDeploy.s.sol"
(
    cd contracts
    export PRIVATE_KEY="$DEPLOYER_KEY"
    export MULTISIG_OWNER EMERGENCY_ADMIN VERIFIER
    forge script script/MainnetDeploy.s.sol --rpc-url "$RPC" --broadcast \
        > /tmp/anvil-smoke-deploy.log 2>&1
)
echo "    部署输出见 /tmp/anvil-smoke-deploy.log"

echo "==> 读取部署地址（非确定模式：从 broadcast json 解析）"
BC="contracts/broadcast/MainnetDeploy.s.sol/888/run-latest.json"
REGISTRY=$(jq -r '.transactions[] | select(.contractName=="AgentRegistry") | .contractAddress' "$BC" | head -1)
TOKEN=$(jq -r '.transactions[] | select(.contractName=="MTCToken") | .contractAddress' "$BC" | head -1)
REPU=$(jq -r '.transactions[] | select(.contractName=="ReputationOracle") | .contractAddress' "$BC" | head -1)
TASKM=$(jq -r '.transactions[] | select(.contractName=="TaskMarket") | .contractAddress' "$BC" | head -1)
SLASH=$(jq -r '.transactions[] | select(.contractName=="SlashManager") | .contractAddress' "$BC" | head -1)
DAO=$(jq -r '.transactions[] | select(.contractName=="AgentDAO") | .contractAddress' "$BC" | head -1)
TIMELOCK=$(jq -r '.transactions[] | select(.contractName=="TimelockController") | .contractAddress' "$BC" | head -1)

fail=0
check() {
    local desc="$1" got="$2" want="$3"
    # 地址比较统一小写（cast 返回 EIP-55 校验格式，broadcast json 为小写）
    got=$(echo "$got" | tr 'A-Z' 'a-z')
    want=$(echo "$want" | tr 'A-Z' 'a-z')
    if [ "$got" = "$want" ]; then
        echo "    ✅ $desc = $got"
    else
        echo "    ❌ $desc: got=$got want=$want"; fail=1
    fi
}

echo "==> 链上后验"
check "AgentRegistry.owner = Timelock" \
    "$(cast call "$REGISTRY" 'owner()(address)' --rpc-url "$RPC")" "$TIMELOCK"
check "MTCToken.owner = Timelock" \
    "$(cast call "$TOKEN" 'owner()(address)' --rpc-url "$RPC")" "$TIMELOCK"
check "MTCToken.symbol" \
    "$(cast call "$TOKEN" 'symbol()(string)' --rpc-url "$RPC")" '"MTC"'
check "ReputationOracle 授权 TaskMarket" \
    "$(cast call "$REPU" 'isAuthorizedCaller(address)(bool)' "$TASKM" --rpc-url "$RPC")" "true"
check "ReputationOracle 授权 SlashManager" \
    "$(cast call "$REPU" 'isAuthorizedCaller(address)(bool)' "$SLASH" --rpc-url "$RPC")" "true"
check "SlashManager slasher = MULTISIG_OWNER" \
    "$(cast call "$SLASH" 'isSlasher(address)(bool)' "$MULTISIG_OWNER" --rpc-url "$RPC")" "true"
check "AgentDAO 部署非零" \
    "$(cast code "$DAO" --rpc-url "$RPC" | wc -c | tr -d ' ' | awk '{print ($1>2)?"nonempty":"empty"}')" "nonempty"

if [ "$fail" = "0" ]; then
    echo "==> ✅ ANVIL DEPLOY SMOKE PASS"
else
    echo "==> ❌ ANVIL DEPLOY SMOKE FAIL"; exit 1
fi
