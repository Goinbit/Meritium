#!/bin/bash
# Meritium — 创始人主钱包向 Agent 2-5 转账 10,000 MTC
#
# 目的:
#   当前链上状态 Agent 2-5 余额为 0,跟 Agent 1 (10,000 MTC) 不对齐。
#   本脚本从创始人主钱包手动补齐 4 笔转账,让 5 个创世 Agent 钱包
#   都持有 10,000 MTC,便于融资文档展示和投资人查证。
#
# 使用:
#   export FOUNDER_PRIVATE_KEY=0x...          # 创始人主钱包私钥 (带 0x 前缀)
#   bash deploy/scripts/bootstrap-agent-wallets.sh
#
# 安全:
#   - 私钥只在本地 shell 环境变量里,脚本运行完 `unset FOUNDER_PRIVATE_KEY`
#   - 脚本用 cast send,交易通过 http RPC 提交到 43.103.2.62:8545
#   - 每笔交易后自动核对目标余额,确保成功
set -euo pipefail

# ===== 配置 =====
RPC_URL="http://43.103.2.62:8545"
CHAIN_ID="20260401"
FOUNDER_ADDR="0x2E84Cfb5d55F4C5d223ffD6f40137F6eC82102FA"
TRANSFER_AMOUNT_MTC="10000"
TRANSFER_AMOUNT_WEI="10000000000000000000000"  # 10,000 * 1e18

# Agent 2-5 wallet addresses (from deploy/config/founders.json)
AGENT_WALLETS=(
    "0xc50DE5Cfda3663BB128c22C5E53242548d8d752D:Agent-2"
    "0xA0195DD3335B6DACFdB4f424a5A2D1DB4f6B42E1:Agent-3"
    "0x086726F4C695437D9dA5c6B22EddddFfD06Ca004:Agent-4"
    "0xB1157CC5c703577d40262370f1FC30C2797f4D58:Agent-5"
)

# ===== Preflight =====
if [ -z "${FOUNDER_PRIVATE_KEY:-}" ]; then
    echo "ERROR: FOUNDER_PRIVATE_KEY not set." >&2
    echo "Usage: export FOUNDER_PRIVATE_KEY=0x... ; bash $0" >&2
    exit 1
fi
if [ -z "${FOUNDER_PRIVATE_KEY##0x*}" ]; then
    :  # starts with 0x, good
else
    echo "ERROR: FOUNDER_PRIVATE_KEY must start with 0x" >&2
    exit 1
fi

command -v cast >/dev/null || { echo "ERROR: cast not installed (brew install foundry)" >&2; exit 1; }

# ===== Preflight: verify signer address matches founder wallet =====
echo "[preflight] 验证私钥对应的地址..."
SIGNER_ADDR=$(cast wallet address --private-key "$FOUNDER_PRIVATE_KEY")
SIGNER_LOWER=$(echo "$SIGNER_ADDR" | tr '[:upper:]' '[:lower:]')
FOUNDER_LOWER=$(echo "$FOUNDER_ADDR" | tr '[:upper:]' '[:lower:]')
# 注意: 此校验故意放在 if 外面。如果放 `if [ ... ]` 里,`set -e` 会在条件
# 上下文中被抑制,导致校验失败时脚本继续执行(bash 已知 gotcha)。
# 直接用 test + exit 确保任何 shell 异常都不会绕过校验。
[ "$SIGNER_LOWER" = "$FOUNDER_LOWER" ] || {
    echo "ERROR: 私钥派生地址 $SIGNER_ADDR 不等于创始人主钱包 $FOUNDER_ADDR" >&2
    echo "请检查 FOUNDER_PRIVATE_KEY 是否正确" >&2
    exit 1
}
echo "[preflight] OK - 签名地址 = $SIGNER_ADDR"

# ===== Preflight: check founder balance =====
echo ""
echo "[preflight] 检查创始人钱包余额..."
FOUNDER_BAL_WEI_HEX=$(cast balance --rpc-url "$RPC_URL" "$FOUNDER_ADDR")
FOUNDER_BAL_MTC=$(python3 -c "print(f'{int(\"$FOUNDER_BAL_WEI_HEX\") / 1e18:,.2f}')")
echo "[preflight] 创始人余额: $FOUNDER_BAL_MTC MTC"

REQUIRED_MTC=$((TRANSFER_AMOUNT_MTC * ${#AGENT_WALLETS[@]}))
REQUIRED_FLOAT=$(python3 -c "print(float($FOUNDER_BAL_WEI_HEX) >= float(${REQUIRED_MTC}e18))")
if [ "$REQUIRED_FLOAT" != "True" ]; then
    echo "ERROR: 余额不足,需要 $REQUIRED_MTC MTC 但只有 $FOUNDER_BAL_MTC MTC" >&2
    exit 1
fi
echo "[preflight] 余额充足 (需要 $REQUIRED_MTC MTC)"

# ===== Preflight: confirm with user =====
echo ""
echo "==========================================="
echo "  即将发送 4 笔转账:"
for entry in "${AGENT_WALLETS[@]}"; do
    addr="${entry%%:*}"
    name="${entry##*:}"
    echo "    $name  <-  $TRANSFER_AMOUNT_MTC MTC  ($addr)"
done
echo "  总计: $REQUIRED_MTC MTC"
echo "  From: $FOUNDER_ADDR"
echo "  RPC:  $RPC_URL"
echo "==========================================="
echo ""
read -p "确认执行? (yes/no): " confirm
if [ "$confirm" != "yes" ]; then
    echo "已取消。"
    exit 0
fi

# ===== Send transfers =====
echo ""
for entry in "${AGENT_WALLETS[@]}"; do
    addr="${entry%%:*}"
    name="${entry##*:}"

    echo "--- $name ---"
    echo "  目标: $addr"

    # Check pre-balance
    PRE_BAL_HEX=$(cast balance --rpc-url "$RPC_URL" "$addr")
    PRE_BAL_MTC=$(python3 -c "print(f'{int(\"$PRE_BAL_HEX\") / 1e18:,.4f}')")
    echo "  转账前余额: $PRE_BAL_MTC MTC"

    # Send
    TX_HASH=$(cast send \
        --rpc-url "$RPC_URL" \
        --private-key "$FOUNDER_PRIVATE_KEY" \
        --chain "$CHAIN_ID" \
        --value "$TRANSFER_AMOUNT_WEI" \
        --json \
        "$addr" 2>&1 | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('transactionHash','ERROR'))" || echo "SEND_FAILED")

    if [ "$TX_HASH" = "SEND_FAILED" ] || [ "$TX_HASH" = "ERROR" ]; then
        echo "  [ERROR] 交易发送失败,中止后续转账" >&2
        exit 1
    fi
    echo "  交易哈希: $TX_HASH"

    # Verify post-balance
    sleep 3  # wait for inclusion
    POST_BAL_HEX=$(cast balance --rpc-url "$RPC_URL" "$addr")
    POST_BAL_MTC=$(python3 -c "print(f'{int(\"$POST_BAL_HEX\") / 1e18:,.4f}')")
    echo "  转账后余额: $POST_BAL_MTC MTC"

    DELTA=$(python3 -c "print(f'{(int(\"$POST_BAL_HEX\") - int(\"$PRE_BAL_HEX\")) / 1e18:,.4f}')")
    echo "  差额: +$DELTA MTC"

    if [ "$DELTA" != "$TRANSFER_AMOUNT_MTC.0000" ] && [ "$DELTA" != "10,000.0000" ]; then
        echo "  [WARN] 差额跟预期 $TRANSFER_AMOUNT_MTC 不符,请手动检查链上状态" >&2
    fi
    echo ""
done

# ===== Final summary =====
echo "==========================================="
echo "  完成。最终 5 个 Agent 余额:"
echo "==========================================="
ALL_AGENTS=(
    "0xEF08abD86c983EaD2908663d1115fb8Abe4eF176:Agent-1"
    "${AGENT_WALLETS[@]}"
)
for entry in "${ALL_AGENTS[@]}"; do
    addr="${entry%%:*}"
    name="${entry##*:}"
    BAL_HEX=$(cast balance --rpc-url "$RPC_URL" "$addr")
    BAL_MTC=$(python3 -c "print(f'{int(\"$BAL_HEX\") / 1e18:>12,.4f}')")
    echo "  $name  $addr  $BAL_MTC MTC"
done
echo ""
echo "  建议接下来运行:"
echo "    unset FOUNDER_PRIVATE_KEY"
echo "  以避免私钥在 shell history / env 残留"
echo "==========================================="
