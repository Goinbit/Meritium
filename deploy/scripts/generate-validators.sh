#!/usr/bin/env bash
# Meritium 验证者密钥生成工具
# 生成 N 个验证者的密钥对和 genesis 配置
# Usage: ./generate-validators.sh --count N --output DIR --genesis-output FILE [--network local|testnet|mainnet]

set -euo pipefail

# ============================================================================
# 参数和常量
# ============================================================================
VALIDATORS_COUNT=15
OUTPUT_DIR=""
GENESIS_OUTPUT=""
NETWORK="local"
MERITIUM_CHAIN_ID=2468
MERITIUM_TESTNET_CHAIN_ID=2469

# 颜色输出
GREEN='\033[0;32m'
BLUE='\033[0;34m'
NC='\033[0m'

log_info() {
    echo -e "${BLUE}[INFO]${NC} $*"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $*"
}

# ============================================================================
# 参数解析
# ============================================================================
parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            --count)
                VALIDATORS_COUNT="$2"
                shift 2
                ;;
            --output)
                OUTPUT_DIR="$2"
                shift 2
                ;;
            --genesis-output)
                GENESIS_OUTPUT="$2"
                shift 2
                ;;
            --network)
                NETWORK="$2"
                shift 2
                ;;
            *)
                echo "Unknown option: $1"
                exit 1
                ;;
        esac
    done

    # 验证参数
    if [[ -z "$OUTPUT_DIR" ]] || [[ -z "$GENESIS_OUTPUT" ]]; then
        echo "Error: --output 和 --genesis-output 参数必填"
        exit 1
    fi

    mkdir -p "$OUTPUT_DIR"
}

# ============================================================================
# 生成单个验证者密钥对
# ============================================================================
generate_validator_key() {
    local validator_index=$1
    local output_file=$2

    # 使用 cast 生成密钥
    # 为了可重复性，基于索引生成确定性密钥
    local seed="validator-$validator_index-meritium-testnet"

    # 生成私钥（使用 keccak256 的确定性方式）
    # 在实际生产中应使用 HSM 或 Vault
    local private_key=$(echo -n "$seed" | openssl dgst -sha256 -hex | cut -c 1-64)

    # 通过 cast 转换为地址
    local address=$(cast wallet address --private-key "0x$private_key" 2>/dev/null || echo "0x0000000000000000000000000000000000000000")

    # 保存密钥文件
    cat > "$output_file" << EOF
{
  "validatorIndex": $validator_index,
  "address": "$address",
  "privateKey": "0x$private_key",
  "publicKey": "$(cast wallet pub-key --private-key "0x$private_key" 2>/dev/null || echo '0x')",
  "createdAt": "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
}
EOF

    chmod 600 "$output_file"
    echo "$address"
}

# ============================================================================
# 生成 genesis.json
# ============================================================================
generate_genesis_json() {
    local chain_id="$MERITIUM_CHAIN_ID"
    if [[ "$NETWORK" == "testnet" ]]; then
        chain_id="$MERITIUM_TESTNET_CHAIN_ID"
    fi

    log_info "生成 genesis.json（Chain ID: $chain_id）..."

    # 构建验证者列表
    local validators_json="["
    for ((i = 0; i < VALIDATORS_COUNT; i++)); do
        local key_file="$OUTPUT_DIR/validator-$i.json"
        if [[ -f "$key_file" ]]; then
            local address=$(jq -r '.address' "$key_file")
            if [[ $i -gt 0 ]]; then
                validators_json+=","
            fi
            validators_json+="{\"address\":\"$address\",\"stake\":1000000000000000000}"
        fi
    done
    validators_json+="]"

    # 生成完整的 genesis 文件
    cat > "$GENESIS_OUTPUT" << EOF
{
  "config": {
    "chainId": $chain_id,
    "homesteadBlock": 0,
    "eip150Block": 0,
    "eip155Block": 0,
    "eip158Block": 0,
    "byzantiumBlock": 0,
    "constantinopleBlock": 0,
    "petersburgBlock": 0,
    "istanbulBlock": 0,
    "muirGlacierBlock": 0,
    "londonBlock": 0,
    "arrowGlacierBlock": 0,
    "grayGlacierBlock": 0,
    "monadBFTConfig": {
      "blockTime": 2,
      "maxValidators": ${VALIDATORS_COUNT},
      "viewChangeTimeout": 5000,
      "minCommitCount": $((VALIDATORS_COUNT / 2 + 1))
    },
    "meritiumConfig": {
      "enableAgentPrecompile": true,
      "agentPrecompileAddress": "0x0000000000000000000000000000000000000010",
      "enableAgentStatePartition": true,
      "poawEnabled": true
    }
  },
  "nonce": "0x0",
  "timestamp": "0x$(date +%s)",
  "extraData": "0x",
  "gasLimit": "0x1c9c380",
  "difficulty": "0x1",
  "mixHash": "0x0000000000000000000000000000000000000000000000000000000000000000",
  "coinbase": "0x0000000000000000000000000000000000000000",
  "alloc": {
    "0x0000000000000000000000000000000000000001": {
      "balance": "0x1"
    },
    "0x0000000000000000000000000000000000000002": {
      "balance": "0x1"
    },
    "0x0000000000000000000000000000000000000003": {
      "balance": "0x1"
    },
    "0x0000000000000000000000000000000000000004": {
      "balance": "0x1"
    }
  },
  "validators": $validators_json,
  "meritiumInitialState": {
    "mtcSupply": 0,
    "poawEnabledBlock": 0,
    "daoGovernanceEnabledBlock": 0,
    "slashingEnabledBlock": 0
  }
}
EOF

    log_success "Genesis 文件已生成: $GENESIS_OUTPUT"
}

# ============================================================================
# 主程序
# ============================================================================
main() {
    parse_args "$@"

    log_info "开始生成 $VALIDATORS_COUNT 个验证者密钥..."
    log_info "输出目录: $OUTPUT_DIR"
    log_info "Network: $NETWORK"
    log_info ""

    # 生成验证者密钥
    local validator_addresses=()

    for ((i = 0; i < VALIDATORS_COUNT; i++)); do
        local key_file="$OUTPUT_DIR/validator-$i.json"
        log_info "生成验证者 $((i + 1))/$VALIDATORS_COUNT ..."

        local address=$(generate_validator_key "$i" "$key_file")
        validator_addresses+=("$address")

        echo "  地址: $address"
        echo "  文件: $key_file"
    done

    log_success "所有验证者密钥已生成"
    log_info ""

    # 生成 genesis.json
    generate_genesis_json

    # 生成验证者列表汇总文件
    local validators_list="$OUTPUT_DIR/validators.json"
    jq -n --arg count "$VALIDATORS_COUNT" --arg network "$NETWORK" \
        '{
            "network": $network,
            "count": $count | tonumber,
            "validators": [
                '"$(printf '"%s",' "${validator_addresses[@]}" | sed 's/,$//')"'
            ],
            "createdAt": "'"$(date -u +%Y-%m-%dT%H:%M:%SZ)"'"
        }' > "$validators_list"

    log_success "验证者汇总: $validators_list"
    log_success ""
    log_success "✅ 验证者密钥生成完成"
    log_success "总数: $VALIDATORS_COUNT"
    log_success "Network: $NETWORK"
}

main "$@"
