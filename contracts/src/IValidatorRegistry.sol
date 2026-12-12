// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

/**
 * @title IValidatorRegistry — Meritium Validator Registry interface
 * @notice C4 设计稿 (deploy/C4-VALIDATOR-REGISTRY-DESIGN.md) 对应的 Solidity 接口
 * @dev 主网验证者通过此合约注册/退出。Rust 端 monad-bft 在 epoch
 *      边界调 snapshot() 获取下个 epoch 的 validator set,替代当前
 *      `epoch_length = 1_000_000` workaround。
 *
 *      实施 ETA: 主网启动前 2 周
 *      状态: 接口确定,实现待 Phase 1
 */
interface IValidatorRegistry {
    // =========================================================================
    // Constants (实现时 hardcode 在合约里)
    // =========================================================================

    /// @notice 普通 validator 最低质押 (5,000 MTC = 5,000 ether)
    function MIN_STAKE() external view returns (uint256);

    /// @notice 创始人 Tier 4 质押 (15,000 MTC)
    function FOUNDER_STAKE() external view returns (uint256);

    /// @notice 退出公告期 (epoch 数)
    function EXIT_NOTICE_EPOCHS() external view returns (uint256);

    /// @notice 主网 validator 容量上限
    function MAX_VALIDATORS() external view returns (uint256);

    // =========================================================================
    // Storage (公开 getter)
    // =========================================================================

    /// @notice 单个 validator 的链上状态
    /// @dev Solidity 没有 bytes48 / bytes64 类型,大于 32 字节的只能用 dynamic `bytes`
    ///      代价是每次读多花 ~2k gas,但只在 epoch boundary 读一次,可接受
    struct Validator {
        // 33-byte compressed secp256k1 pubkey: 0x02/0x03 || x
        //
        // 这里曾经是 `bytes32 secpPubkey`(去掉 prefix 的 32 字节)。那是错的:
        // BFT 的 node_id 就是这 33 字节(monad-secp 的序列化形式)。去掉
        // prefix 等于丢掉 y 的奇偶位,链上就再也还原不出某个验证者到底
        // 是谁。恢复它需要外部文件(validators.toml)或从 x 猜 prefix——
        // 主网不允许前者,后者约一半验证者必错。
        bytes secpPubkey;
        bytes blsPubkey; // 48-byte BLS12-381 pubkey
        bytes nameRecordSig; // 64-byte NameRecord signature
        uint128 stake;
        uint64 registeredAtEpoch;
        uint64 exitsAtEpoch;
        address operator;
        string ipPort; // "47.82.156.191:8000"
    }

    /// @notice operator 地址 → validator 状态
    function validators(address operator) external view returns (Validator memory);

    /// @notice secp pubkey 的 x 坐标 → operator(防重复注册)
    /// @dev 以 x 为键而不是整把公钥:(x, 02) 与 (x, 03) 是同一把私钥的两个点
    ///      (k 与 n-k),允许两个都注册等于让一个人占两个席位。
    function secpToOperator(bytes32 xCoord) external view returns (address);

    // =========================================================================
    // Events
    // =========================================================================

    event ValidatorRegistered(
        address indexed operator, bytes secpPubkey, uint128 stake, uint64 effectiveEpoch
    );
    event ValidatorExitRequested(address indexed operator, uint64 exitsAtEpoch);
    event ValidatorExited(address indexed operator, uint128 stakeReturned);
    event ValidatorSlashed(address indexed operator, uint128 amount, string reason);

    // =========================================================================
    // Mutators (state-changing functions)
    // =========================================================================

    /// @notice 注册成为 validator
    /// @dev 必须 attach msg.value >= MIN_STAKE。下个 epoch 生效。
    /// @param secpPubkey 33-byte compressed secp256k1 pubkey(0x02/0x03 || x),即 BFT node_id
    /// @param blsPubkey 48-byte BLS12-381 pubkey
    /// @param nameRecordSig 64-byte NameRecord signature(对 ipPort 签名)
    /// @param ipPort "host:port" 格式,P2P 入口
    function register(
        bytes calldata secpPubkey,
        bytes calldata blsPubkey,
        bytes calldata nameRecordSig,
        string calldata ipPort
    ) external payable;

    /// @notice 申请退出。EXIT_NOTICE_EPOCHS 个 epoch 后可 claimExit
    function requestExit() external;

    /// @notice 公告期满后取回质押 (- 任何已 slash 的部分)
    function claimExit() external;

    /// @notice SlashManager 调用,扣减质押。跌破 MIN_STAKE 强制退出
    /// @dev onlySlashManager modifier
    function slash(address operator, uint128 amount, string calldata reason) external;

    // =========================================================================
    // View — Rust 端 epoch boundary 读取入口
    // =========================================================================

    /// @notice 当前活跃 validator 集合(用于 Rust epoch 边界 snapshot)
    /// @dev gas 消耗与 active validator 数线性。Rust 直接读 storage 不付 gas
    /// @return secpPubkeys 用作 BFT node_id — 33 字节完整压缩公钥,不是 x 坐标
    /// @return blsPubkeys 用作 BFT cert_pubkey
    /// @return stakes 用作 BFT 投票权重
    /// @return ipPorts 用作 P2P bootstrap address
    function snapshot()
        external
        view
        returns (
            bytes[] memory secpPubkeys,
            bytes[] memory blsPubkeys,
            uint128[] memory stakes,
            string[] memory ipPorts
        );

    /// @notice 当前 epoch(由 chain runtime 通过 0x0102 precompile 提供)
    function currentEpoch() external view returns (uint256);

    /// @notice 活跃 validator 数量
    function activeValidatorCount() external view returns (uint256);

    /// @notice 总质押(全网投票权重总和)
    function totalStake() external view returns (uint256);
}
