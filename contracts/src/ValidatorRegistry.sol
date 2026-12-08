// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import { IValidatorRegistry } from "./IValidatorRegistry.sol";
import { ReentrancyGuard } from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/**
 * @title ValidatorRegistry
 * @notice Meritium 主网验证者注册中心 — C4 设计稿对应实现
 * @dev 见 deploy/C4-VALIDATOR-REGISTRY-DESIGN.md 完整设计原理
 *
 * 工作流:
 *   1. validator 调 register() + 质押 ≥ MIN_STAKE → 下个 epoch 生效
 *   2. monad-bft 在 epoch 边界(block_num % EPOCH_LENGTH == 0)调用
 *      snapshot() 读取 active validators,代替原 validators.toml
 *   3. validator 申请 requestExit() → 等 EXIT_NOTICE_EPOCHS 个 epoch
 *      → 调 claimExit() 取回质押
 *   4. SlashManager 调用 slash() 扣减质押,跌破 MIN_STAKE 强制退出
 *
 * 关键设计:
 *   - currentEpoch() 由 block.number / EPOCH_LENGTH 派生 — 链运行时
 *     保证 block.number 跟 epoch 数学一致
 *   - secpPubkey 唯一性 — 防止重复注册同一身份
 *   - 退出公告期防 slash 规避 — exitsAtEpoch 提前 EXIT_NOTICE_EPOCHS
 *   - 创世引导:第一笔交易由 BootstrapValidators.s.sol 注册 5 个创始人
 *   - immutable EPOCH_LENGTH — 跟链 chain config 必须一致,否则 snapshot 错位
 */
contract ValidatorRegistry is IValidatorRegistry, ReentrancyGuard {
    // =========================================================================
    // Constants
    // =========================================================================

    uint256 public constant override MIN_STAKE = 5000 ether;
    uint256 public constant override FOUNDER_STAKE = 15_000 ether;
    uint256 public constant override EXIT_NOTICE_EPOCHS = 2;
    uint256 public constant override MAX_VALIDATORS = 100;

    /// @notice 链 epoch 长度(块数)— 跟 monad-chain-config get_epoch_length() 一致
    /// @dev immutable;部署时设定,链 epoch_length 不改则永远正确
    uint256 public immutable EPOCH_LENGTH;

    /// @notice SlashManager 合约地址 — 唯一可调 slash() 的地址
    /// @dev immutable;主网部署后不可改,防 slash 滥用
    address public immutable slashManager;

    // =========================================================================
    // Storage
    // =========================================================================

    /// @notice operator → validator 状态
    mapping(address => Validator) private _validators;

    /// @notice secp pubkey 的 x 坐标 → operator(防重复注册)
    mapping(bytes32 => address) public override secpToOperator;

    /// @notice 主索引,for snapshot() — 含 active + pending exit
    address[] public activeOperators;

    /// @notice 累计被 slash 销毁的金额(对外可观测,for analytics)
    uint256 public totalSlashed;

    // =========================================================================
    // Modifiers
    // =========================================================================

    modifier onlySlashManager() {
        require(msg.sender == slashManager, "VR: not slash manager");
        _;
    }

    // =========================================================================
    // Constructor
    // =========================================================================

    /// @param _epochLength 链 epoch_length(块数,主网建议 50_000)
    /// @param _slashManager SlashManager 合约地址(可后续部署)
    constructor(uint256 _epochLength, address _slashManager) {
        require(_epochLength > 0, "VR: zero epoch length");
        require(_slashManager != address(0), "VR: zero slash manager");
        EPOCH_LENGTH = _epochLength;
        slashManager = _slashManager;
    }

    // =========================================================================
    // Mutators — register / exit / claim
    // =========================================================================

    /// @inheritdoc IValidatorRegistry
    function register(
        bytes calldata secpPubkey,
        bytes calldata blsPubkey,
        bytes calldata nameRecordSig,
        string calldata ipPort
    ) external payable override nonReentrant {
        require(msg.value >= MIN_STAKE, "VR: stake below min");
        require(_validators[msg.sender].secpPubkey.length == 0, "VR: already registered");
        // 33-byte compressed secp256k1 pubkey: prefix 0x02/0x03 + 32-byte x.
        // Storing all 33 bytes is what lets the chain recover the BFT node_id
        // from the registry alone; a byte dropped here cannot be recovered by
        // any amount of local configuration on a node that does not have it.
        require(secpPubkey.length == 33, "VR: secp pubkey must be 33 bytes");
        require(
            secpPubkey[0] == 0x02 || secpPubkey[0] == 0x03, "VR: secp prefix must be 0x02/0x03"
        );
        bytes32 xCoord = _xCoord(secpPubkey);
        require(secpToOperator[xCoord] == address(0), "VR: secp pubkey collision");
        require(blsPubkey.length == 48, "VR: bls pubkey must be 48 bytes");
        require(nameRecordSig.length == 64, "VR: sig must be 64 bytes");
        require(bytes(ipPort).length > 0 && bytes(ipPort).length <= 64, "VR: bad ipPort");
        require(activeOperators.length < MAX_VALIDATORS, "VR: registry full");

        uint64 effective = uint64(currentEpoch() + 1);

        _validators[msg.sender] = Validator({
            secpPubkey: secpPubkey,
            blsPubkey: blsPubkey,
            nameRecordSig: nameRecordSig,
            stake: uint128(msg.value),
            registeredAtEpoch: effective,
            exitsAtEpoch: 0,
            operator: msg.sender,
            ipPort: ipPort
        });
        secpToOperator[xCoord] = msg.sender;
        activeOperators.push(msg.sender);

        emit ValidatorRegistered(msg.sender, secpPubkey, uint128(msg.value), effective);
    }

    /// @inheritdoc IValidatorRegistry
    function requestExit() external override {
        Validator storage v = _validators[msg.sender];
        require(v.secpPubkey.length != 0, "VR: not registered");
        require(v.exitsAtEpoch == 0, "VR: already exiting");

        v.exitsAtEpoch = uint64(currentEpoch() + EXIT_NOTICE_EPOCHS);
        emit ValidatorExitRequested(msg.sender, v.exitsAtEpoch);
    }

    /// @inheritdoc IValidatorRegistry
    function claimExit() external override nonReentrant {
        Validator storage v = _validators[msg.sender];
        require(v.secpPubkey.length != 0, "VR: not registered");
        require(v.exitsAtEpoch > 0, "VR: not requested exit");
        require(currentEpoch() >= v.exitsAtEpoch, "VR: notice period not over");

        uint128 amount = v.stake;
        bytes32 xCoord = _xCoord(v.secpPubkey);

        // 删除存储 + 索引
        delete _validators[msg.sender];
        delete secpToOperator[xCoord];
        _removeFromActiveOperators(msg.sender);

        // 转 stake 给 operator(可能是 0,如果全被 slash 了)
        if (amount > 0) {
            (bool ok,) = msg.sender.call{ value: amount }("");
            require(ok, "VR: transfer failed");
        }
        emit ValidatorExited(msg.sender, amount);
    }

    /// @inheritdoc IValidatorRegistry
    function slash(address operator, uint128 amount, string calldata reason)
        external
        override
        onlySlashManager
    {
        Validator storage v = _validators[operator];
        require(v.secpPubkey.length != 0, "VR: not registered");
        require(amount > 0, "VR: zero slash");

        // 不允许 slash 超过当前 stake
        uint128 actualSlash = amount > v.stake ? v.stake : amount;
        v.stake -= actualSlash;
        totalSlashed += actualSlash;

        // 跌破 MIN_STAKE 自动退出 — 给 EXIT_NOTICE_EPOCHS 缓冲让链感知
        if (v.stake < MIN_STAKE && v.exitsAtEpoch == 0) {
            v.exitsAtEpoch = uint64(currentEpoch() + EXIT_NOTICE_EPOCHS);
            emit ValidatorExitRequested(operator, v.exitsAtEpoch);
        }

        // 销毁 slashed amount(转 0xdead 而非 0x0,避免某些链 0x0 特殊处理)
        (bool ok,) =
            address(0x000000000000000000000000000000000000dEaD).call{ value: actualSlash }("");
        require(ok, "VR: burn failed");
        emit ValidatorSlashed(operator, actualSlash, reason);
    }

    // =========================================================================
    // View — chain runtime entry points
    // =========================================================================

    /// @inheritdoc IValidatorRegistry
    function snapshot()
        external
        view
        override
        returns (
            bytes[] memory secpPubkeys,
            bytes[] memory blsPubkeys,
            uint128[] memory stakes,
            string[] memory ipPorts
        )
    {
        uint256 cur = currentEpoch();

        // 第一遍:数活跃 validator
        uint256 active = 0;
        for (uint256 i = 0; i < activeOperators.length; i++) {
            Validator storage v = _validators[activeOperators[i]];
            if (_isActiveAt(v, cur)) {
                active++;
            }
        }

        secpPubkeys = new bytes[](active);
        blsPubkeys = new bytes[](active);
        stakes = new uint128[](active);
        ipPorts = new string[](active);

        // 第二遍:填充
        uint256 j;
        for (uint256 i = 0; i < activeOperators.length; i++) {
            Validator storage v = _validators[activeOperators[i]];
            if (_isActiveAt(v, cur)) {
                secpPubkeys[j] = v.secpPubkey;
                blsPubkeys[j] = v.blsPubkey;
                stakes[j] = v.stake;
                ipPorts[j] = v.ipPort;
                j++;
            }
        }
    }

    /// @inheritdoc IValidatorRegistry
    function currentEpoch() public view override returns (uint256) {
        return block.number / EPOCH_LENGTH;
    }

    /// @inheritdoc IValidatorRegistry
    function activeValidatorCount() external view override returns (uint256) {
        uint256 cur = currentEpoch();
        uint256 active = 0;
        for (uint256 i = 0; i < activeOperators.length; i++) {
            if (_isActiveAt(_validators[activeOperators[i]], cur)) {
                active++;
            }
        }
        return active;
    }

    /// @inheritdoc IValidatorRegistry
    function totalStake() external view override returns (uint256) {
        uint256 cur = currentEpoch();
        uint256 sum = 0;
        for (uint256 i = 0; i < activeOperators.length; i++) {
            Validator storage v = _validators[activeOperators[i]];
            if (_isActiveAt(v, cur)) {
                sum += v.stake;
            }
        }
        return sum;
    }

    /// @inheritdoc IValidatorRegistry
    function validators(address operator) external view override returns (Validator memory) {
        return _validators[operator];
    }

    /// @notice operator 当前 stake(0 if not registered)
    function stakeOf(address operator) external view returns (uint128) {
        return _validators[operator].stake;
    }

    /// @notice 全部 operator 列表(含 pending exit,for analytics)
    function getAllOperators() external view returns (address[] memory) {
        return activeOperators;
    }

    // =========================================================================
    // Internal helpers
    // =========================================================================

    /// @dev validator 在指定 epoch 是否活跃(已注册生效 + 未退出)
    function _isActiveAt(Validator storage v, uint256 epoch) private view returns (bool) {
        return v.secpPubkey.length != 0 && v.registeredAtEpoch <= epoch
            && (v.exitsAtEpoch == 0 || v.exitsAtEpoch > epoch);
    }

    /// @dev The 32-byte x coordinate of a 33-byte compressed secp256k1 key.
    ///      Used as the uniqueness key so that `(x, 02)` and `(x, 03)` — the two
    ///      encodings of the same key pair, since knowing k gives you n-k —
    ///      cannot occupy two registry slots.
    function _xCoord(bytes calldata secpPubkey) private pure returns (bytes32 x) {
        assembly {
            x := calldataload(add(secpPubkey.offset, 1))
        }
    }

    /// @dev Same, for a key already copied out of storage.
    function _xCoord(bytes storage secpPubkey) private view returns (bytes32 x) {
        bytes memory key = secpPubkey;
        assembly {
            x := mload(add(key, 33))
        }
    }

    /// @dev 从 activeOperators 数组删除指定 operator(swap-and-pop O(N))
    function _removeFromActiveOperators(address operator) private {
        uint256 len = activeOperators.length;
        for (uint256 i = 0; i < len; i++) {
            if (activeOperators[i] == operator) {
                activeOperators[i] = activeOperators[len - 1];
                activeOperators.pop();
                return;
            }
        }
        // 调用方保证 operator 在数组里;否则是 bug
        revert("VR: operator not in array");
    }

    // =========================================================================
    // Receive — 拒绝直接转账,所有 stake 必须通过 register()
    // =========================================================================

    receive() external payable {
        revert("VR: use register() to stake");
    }

    fallback() external payable {
        revert("VR: invalid call");
    }
}
