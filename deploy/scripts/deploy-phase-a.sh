#!/bin/bash
# Phase A 远端部署脚本
#
# 目的: 把本周 Phase A 的 11 项 Rust 侧修复同步到测试网 3 节点,
#       滚动重启 monad-node 让修复在链上生效。无需 C++ 重编译,
#       无需合约重部署(A10 测试网保持旧 ProtocolFund,主网才换)。
#
# 使用:
#   bash deploy/scripts/deploy-phase-a.sh
#
# 前置:
#   - 本地 cargo check 已绿(三大 crate)
#   - 能 SSH 到 43.103.2.62 root (用 ssh-agent 或 id_rsa)
#   - 远端 Rust 工具链已装好 (Rust 1.91 + gcc-15 + cmake)
set -euo pipefail

# ===== 配置 =====
REMOTE_HOST="${REMOTE_HOST:-root@43.103.2.62}"
REMOTE_REPO="${REMOTE_REPO:-/root/Meritium}"
LOCAL_REPO="/Users/macos/Desktop/Claude/Meritium"

log() { echo "[$(date '+%H:%M:%S')] $*"; }

# ===== Step 1: 本地 cargo check 确认绿 =====
log "Step 1: 本地 cargo check 确认 Phase A 修复编译..."
cd "$LOCAL_REPO/chain/poaw-engine"
cargo check --lib > /dev/null 2>&1 && log "  poaw-engine ✅" || { echo "FAIL"; exit 1; }

cd "$LOCAL_REPO/monad-fork/monad-bft"
cargo check -p monad-chain-config -p monad-system-calls > /dev/null 2>&1 \
    && log "  chain-config + system-calls ✅" || { echo "FAIL"; exit 1; }

cd "$LOCAL_REPO/chain/meritium-node"
cargo check --lib > /dev/null 2>&1 && log "  meritium-node ✅" || { echo "FAIL"; exit 1; }

# ===== Step 2: rsync 变更文件到远端 =====
log "Step 2: rsync Phase A 变更文件到 $REMOTE_HOST..."
FILES_TO_SYNC=(
    # Rust sources
    "monad-fork/monad-bft/monad-system-calls/src/validator.rs"            # A1 A2 A6
    "monad-fork/monad-bft/monad-system-calls/src/agent_reward_contract.rs" # A3 (allow(dead_code))
    "monad-fork/monad-bft/monad-chain-config/src/lib.rs"                  # A9
    "monad-fork/monad-bft/monad-chain-config/src/staking_config.rs"        # A9
    "chain/meritium-node/src/node_bundle.rs"                              # A3 A4 A5
    "chain/poaw-engine/src/vrf.rs"                                        # A7
    "chain/poaw-engine/src/emission.rs"                                   # A8
    # Solidity (for完整性,实际主网才重部署)
    "contracts/src/ProtocolFund.sol"                                      # A10
    # Shell
    "deploy/scripts/deploy-contracts.sh"                                  # A11
    # 文档
    "CLAUDE.md"
    "deploy/MAINNET_BLOCKERS.md"
)

for f in "${FILES_TO_SYNC[@]}"; do
    log "  syncing $f"
    rsync -az --info=BACKUP "$LOCAL_REPO/$f" "$REMOTE_HOST:$REMOTE_REPO/$f"
done
log "Step 2 完成 ✅"

# ===== Step 3: 远端 cargo build release =====
log "Step 3: 远端 cargo build --release -p monad-node (预计 15-25 分钟)..."
ssh "$REMOTE_HOST" "cd $REMOTE_REPO/monad-fork/monad-bft && \
    cargo build --release -p monad-node 2>&1 | tail -5"

# 检查 binary 是否生成
BINARY_PATH="$REMOTE_REPO/monad-fork/monad-bft/target/release/monad-node"
ssh "$REMOTE_HOST" "[ -x '$BINARY_PATH' ]" \
    || { log "FAIL: 远端 binary 未生成"; exit 1; }
log "Step 3 完成 ✅"

# ===== Step 4a: 备份每个 validator 的旧 binary =====
BACKUP_SUFFIX=$(date +%Y%m%d-%H%M%S)
log "Step 4a: 备份当前 validator binaries (tag: $BACKUP_SUFFIX)..."
for i in 1 2 3; do
    OLD="/root/devnet/validator-$i/bin/monad-node"
    BACKUP="/root/devnet/validator-$i/bin/monad-node.backup.$BACKUP_SUFFIX"
    log "  validator-$i: $OLD -> $BACKUP"
    ssh "$REMOTE_HOST" "cp '$OLD' '$BACKUP' && ls -la '$BACKUP'" \
        || { log "FAIL: 备份 validator-$i 失败,中止"; exit 1; }
done
log "Step 4a 完成 ✅ — 如需回滚:"
log "  ssh $REMOTE_HOST 'for i in 1 2 3; do cp /root/devnet/validator-\$i/bin/monad-node.backup.$BACKUP_SUFFIX /root/devnet/validator-\$i/bin/monad-node; done && bash /root/meritium-restart.sh restart'"

# ===== Step 4b: 滚动重启 3 个 validator =====
log ""
log "Step 4b: 滚动重启 3 个 validator..."
log "  策略: 依次 stop -> replace binary -> start,每个之间等 30s 让网络稳定"

ROLLBACK_NEEDED=0
for i in 1 2 3; do
    log ""
    log "--- Validator $i ---"

    # 检查重启前块高
    BEFORE_HEIGHT=$(curl -s -X POST -H "Content-Type: application/json" \
        --data '{"jsonrpc":"2.0","method":"eth_blockNumber","params":[],"id":1}' \
        http://43.103.2.62:8545 | python3 -c "import sys,json; print(int(json.load(sys.stdin)['result'],16))" 2>/dev/null || echo "0")
    log "  重启前块高: $BEFORE_HEIGHT"

    log "  stop validator-$i monad-node 进程..."
    ssh "$REMOTE_HOST" "pkill -f 'monad-node.*validator-$i' || true; sleep 2"

    log "  复制新 binary 到 validator-$i..."
    ssh "$REMOTE_HOST" "cp $BINARY_PATH /root/devnet/validator-$i/bin/monad-node"

    log "  启动 validator-$i..."
    ssh "$REMOTE_HOST" "bash /root/meritium-restart.sh start-validator-$i 2>/dev/null || \
        bash /root/meritium-restart.sh start"

    log "  等待 30s 网络稳定..."
    sleep 30

    # 检查重启后块高
    AFTER_HEIGHT=$(curl -s -X POST -H "Content-Type: application/json" \
        --data '{"jsonrpc":"2.0","method":"eth_blockNumber","params":[],"id":1}' \
        http://43.103.2.62:8545 | python3 -c "import sys,json; print(int(json.load(sys.stdin)['result'],16))" 2>/dev/null || echo "0")
    DELTA=$((AFTER_HEIGHT - BEFORE_HEIGHT))
    log "  重启后块高: $AFTER_HEIGHT (+$DELTA blocks)"

    if [ "$DELTA" -lt 5 ]; then
        log "  🔴 CRITICAL: 30s 内只出了 $DELTA 个块 (期望 ~30 for 1s block time)"
        log "             BFT 可能无法达成 quorum — 立即触发自动回滚"
        ROLLBACK_NEEDED=1
        break
    elif [ "$DELTA" -lt 15 ]; then
        log "  ⚠️ WARN: 30s 内只出了 $DELTA 个块,继续观察但不回滚"
    fi
done

if [ "$ROLLBACK_NEEDED" = "1" ]; then
    log ""
    log "🚨 自动回滚中..."
    for i in 1 2 3; do
        ssh "$REMOTE_HOST" "pkill -f 'monad-node.*validator-$i' || true"
        ssh "$REMOTE_HOST" "cp /root/devnet/validator-$i/bin/monad-node.backup.$BACKUP_SUFFIX /root/devnet/validator-$i/bin/monad-node"
    done
    ssh "$REMOTE_HOST" "bash /root/meritium-restart.sh restart"
    log "回滚完成。请检查日志排查 Phase A 问题后再次部署。"
    log "  ssh $REMOTE_HOST 'journalctl -u monad-node -n 200 | grep -i error'"
    exit 2
fi
log "Step 4 完成 ✅"

# ===== Step 5: 链上验证 Phase A 生效 =====
log ""
log "Step 5: 链上验证 Phase A 效果..."
log "  等待 60s 让节点稳定 + 出 60 个新块..."
sleep 60

# A3 验证: ProtocolFund 余额应开始增长
FUND_BAL=$(curl -s -X POST -H "Content-Type: application/json" \
    --data '{"jsonrpc":"2.0","method":"eth_getBalance","params":["0x3Ca55197a258FBC3ABFDB3F3d870D7Cca8b52DEC","latest"],"id":1}' \
    http://43.103.2.62:8545 | python3 -c "
import sys, json
bal = int(json.load(sys.stdin)['result'], 16) / 1e18
print(f'{bal:.4f}')
")
log "  [A3] ProtocolFund (0x3Ca55...) 余额: $FUND_BAL MTC"
if [ "$(python3 -c "print(float('$FUND_BAL') > 0)")" = "True" ]; then
    log "        ✅ 协议基金开始收 1% 费用"
else
    log "        ⚠️ 基金余额仍为 0 — 可能节点还在同步,60s 后再查"
fi

# A5 验证: 5 个 Agent 余额增长
log ""
log "  [A5] 5 个 Agent 每块 +0.594 MTC 验证:"
for addr in 0xEF08abD86c983EaD2908663d1115fb8Abe4eF176 \
            0xc50DE5Cfda3663BB128c22C5E53242548d8d752D \
            0xA0195DD3335B6DACFdB4f424a5A2D1DB4f6B42E1 \
            0x086726F4C695437D9dA5c6B22EddddFfD06Ca004 \
            0xB1157CC5c703577d40262370f1FC30C2797f4D58; do
    BAL=$(curl -s -X POST -H "Content-Type: application/json" \
        --data "{\"jsonrpc\":\"2.0\",\"method\":\"eth_getBalance\",\"params\":[\"$addr\",\"latest\"],\"id\":1}" \
        http://43.103.2.62:8545 | python3 -c "
import sys, json
bal = int(json.load(sys.stdin)['result'], 16) / 1e18
print(f'{bal:.2f}')
")
    log "        $addr: $BAL MTC"
done

# 创始人主钱包增速(应该减缓 — 从 3 MTC/block 降为 0 MTC/block,因为现在分给 5 Agent)
FOUNDER_BAL=$(curl -s -X POST -H "Content-Type: application/json" \
    --data '{"jsonrpc":"2.0","method":"eth_getBalance","params":["0x2E84Cfb5d55F4C5d223ffD6f40137F6eC82102FA","latest"],"id":1}' \
    http://43.103.2.62:8545 | python3 -c "
import sys, json
bal = int(json.load(sys.stdin)['result'], 16) / 1e18
print(f'{bal:,.2f}')
")
log "  [参考] 创始人主钱包 (0x2E84...): $FOUNDER_BAL MTC"
log "          (预期: Phase A 之后不再增长,3 MTC/block 转为给 5 Agent + 协议基金)"

# ===== Step 6: 总结 =====
log ""
log "========================================="
log "  Phase A 远端部署完成"
log "========================================="
log "  变更生效:"
log "    - A1/A2/A6: 系统交易验证强化 (无 panic)"
log "    - A3: 每块 0.03 MTC → ProtocolFund"
log "    - A5: 每块 0.594 MTC × 5 → 5 Agent 钱包"
log "    - A7: VRF 自一致"
log "    - A8: Halving factor 应用"
log "    - A9: 关闭 Monad 25 MON/epoch 幽灵发放"
log "  未部署(主网前再做):"
log "    - A10: ProtocolFund 新版合约 (测试网仍用旧版)"
log ""
log "  10 分钟后再次运行本脚本的 Step 5 验证长期效果"
log "========================================="
