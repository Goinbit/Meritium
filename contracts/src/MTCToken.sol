// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.24;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {IMTCToken} from "./interfaces/IMTCToken.sol";
import {IAgentRegistry} from "./interfaces/IAgentRegistry.sol";

/**
 * @title MTCToken
 * @dev MTC (Meritium Coin) 代币完整实现 / Complete implementation of MTC token
 *
 * 核心特性 / Core Features:
 * - ERC20 标准实现（从零实现，非 OpenZeppelin）/ ERC20 standard from scratch
 * - PoAW 铸造机制 / Proof-of-Agent-Work minting mechanism
 * - 代币硬顶 10 亿，零预挖 / Hard cap 1 billion, zero pre-mine
 * - 七阶段生命周期排放 / Seven-phase lifecycle emission
 * - 排放减半机制 / Emission halving mechanism
 * - 手续费销毁机制 / Fee burning mechanism
 * - 完整的授权管理和安全防护 / Complete authorization and security
 *
 * 代币信息 / Token Information:
 * - Name: Meritium Coin
 * - Symbol: MTC
 * - Decimals: 18
 * - MAX_SUPPLY: 1,000,000,000 MTC (1 billion)
 */
contract MTCToken is IMTCToken, Ownable, Pausable, ReentrancyGuard {
    // =========================================================================
    // Constants / 常量
    // =========================================================================

    /// @dev 代币名称 / Token name
    string public constant name = "Meritium Coin";

    /// @dev 代币符号 / Token symbol
    string public constant symbol = "MTC";

    /// @dev 小数位数 / Decimals
    uint8 public constant decimals = 18;

    /// @dev 最大供应量：10 亿 MTC / Maximum supply: 1 billion MTC
    uint256 public constant MAX_SUPPLY = 1_000_000_000 * 10 ** 18;

    /// @dev 一个 epoch 的默认块高度 / Default blocks per epoch
    uint256 public constant DEFAULT_EPOCH_LENGTH = 201_600; // ~7 days on Ethereum

    /// @dev 排放减半间隔（铸造量） / Emission halving interval (total minted)
    uint256 public constant EMISSION_HALVING_INTERVAL = 125_000_000 * 10 ** 18; // 125M MTC

    /// @dev Genesis 阶段最大单次铸造量 / Genesis phase max mint per tx
    uint256 public constant GENESIS_MAX_MINT = 1_000_000 * 10 ** 18; // 1M MTC

    /// @dev 精度因子 / Precision factor for fixed-point arithmetic
    uint256 public constant PRECISION = 1e18;

    // =========================================================================
    // Emission Phases / 排放阶段
    // =========================================================================

    enum EmissionPhase {
        Genesis,     // 0: 创世挖矿期
        ColdStart,   // 1: 冷启动期
        Growth,      // 2: 生长期
        Maturity,    // 3: 成熟期
        Stable,      // 4: 稳定期
        Deflation,   // 5: 通缩期
        Equilibrium  // 6: 均衡期
    }

    // =========================================================================
    // Storage / 存储
    // =========================================================================

    // ------  ERC20 基础存储 / ERC20 Basic Storage  ------

    /// @dev 账户余额映射 / Balance mapping
    mapping(address => uint256) private _balances;

    /// @dev 授权额度映射 / Allowance mapping
    mapping(address => mapping(address => uint256)) private _allowances;

    /// @dev 当前总供应量（净值） / Current total supply (net)
    uint256 private _totalSupply;

    // ------  PoAW 相关存储 / PoAW Related Storage  ------

    /// @dev 授权铸造者 / Authorized minters
    mapping(address => bool) private _minters;

    /// @dev 已铸造总量 / Total amount minted
    uint256 private _totalMinted;

    /// @dev 已销毁总量 / Total amount burned
    uint256 private _totalBurned;

    // ------  排放控制存储 / Emission Control Storage  ------

    /// @dev 当前排放阶段 / Current emission phase
    EmissionPhase private _currentPhase;

    /// @dev Epoch 长度（块高度） / Epoch length in blocks
    uint256 private _epochLength;

    /// @dev 创世块号 / Genesis block number
    uint256 private _genesisBlock;

    /// @dev 各 epoch 已铸造的代币量 / Mapping of epoch to minted amount
    mapping(uint256 => uint256) private _epochMinted;

    /// @dev 各阶段的最大 epoch 排放量 / Max emission per epoch by phase
    mapping(uint8 => uint256) private _phaseMaxEmission;

    // ------  AgentRegistry 接口 / AgentRegistry Interface  ------

    /// @dev AgentRegistry 合约引用 / AgentRegistry contract reference
    IAgentRegistry public agentRegistry;

    // =========================================================================
    // Events / 事件（额外的）
    // =========================================================================

    /// @dev 销毁事件 / Burn event
    event Burn(address indexed from, uint256 amount);

    /// @dev Minter 添加事件 / Minter added event
    event MinterAdded(address indexed minter);

    /// @dev Minter 移除事件 / Minter removed event
    event MinterRemoved(address indexed minter);

    /// @dev 阶段转换事件 / Phase transition event
    event PhaseTransitioned(EmissionPhase indexed newPhase, uint256 timestamp);

    /// @dev 排放减半事件 / Emission halved event
    event EmissionHalved(uint256 newEmissionRate, uint256 timestamp);

    // =========================================================================
    // Constructor / 构造函数
    // =========================================================================

    /**
     * @dev 初始化 MTCToken
     * Initialize MTCToken with AgentRegistry
     *
     * @param agentRegistryAddress AgentRegistry 合约地址 / AgentRegistry contract address
     */
    constructor(address agentRegistryAddress)
        Ownable(msg.sender)
    {
        require(
            agentRegistryAddress != address(0),
            "MTCToken: invalid agentRegistry address"
        );

        agentRegistry = IAgentRegistry(agentRegistryAddress);

        // Initialize state
        _totalSupply = 0;
        _totalMinted = 0;
        _totalBurned = 0;
        _currentPhase = EmissionPhase.Genesis;
        _epochLength = DEFAULT_EPOCH_LENGTH;
        _genesisBlock = block.number;

        // Initialize phase max emissions
        _initializePhaseEmissions();
    }

    // =========================================================================
    // ERC20 标准函数 / ERC20 Standard Functions
    // =========================================================================

    /**
     * @dev 获取代币总供应量（净值）
     * Get total token supply (net = minted - burned)
     *
     * @return uint256 当前总供应量 / Current total supply
     */
    function totalSupply() external view returns (uint256) {
        return _totalSupply;
    }

    /**
     * @dev 获取账户余额
     * Get balance of an account
     *
     * @param account 账户地址 / Account address
     * @return uint256 余额 / Balance
     */
    function balanceOf(address account) external view returns (uint256) {
        return _balances[account];
    }

    /**
     * @dev 转账
     * Transfer tokens to recipient
     *
     * @param to 收款地址 / Recipient address
     * @param amount 转账金额 / Transfer amount
     * @return bool 是否成功 / Success flag
     */
    function transfer(address to, uint256 amount) external returns (bool) {
        _transfer(msg.sender, to, amount);
        return true;
    }

    /**
     * @dev 授权
     * Approve spending
     *
     * @param spender 被授权地址 / Spender address
     * @param amount 授权金额 / Approval amount
     * @return bool 是否成功 / Success flag
     */
    function approve(address spender, uint256 amount) external returns (bool) {
        _approve(msg.sender, spender, amount);
        return true;
    }

    /**
     * @dev 从其他账户转账
     * Transfer tokens on behalf of another account
     *
     * @param from 转出地址 / Source address
     * @param to 收款地址 / Recipient address
     * @param amount 转账金额 / Transfer amount
     * @return bool 是否成功 / Success flag
     */
    function transferFrom(
        address from,
        address to,
        uint256 amount
    ) external returns (bool) {
        uint256 allowed = _allowances[from][msg.sender];
        require(allowed >= amount, "MTCToken: insufficient allowance");

        _allowances[from][msg.sender] = allowed - amount;
        _transfer(from, to, amount);
        return true;
    }

    /**
     * @dev 获取授权额度
     * Get allowance for a spender
     *
     * @param owner 拥有者地址 / Owner address
     * @param spender 被授权地址 / Spender address
     * @return uint256 授权额度 / Allowance amount
     */
    function allowance(address owner, address spender)
        external
        view
        returns (uint256)
    {
        return _allowances[owner][spender];
    }

    // =========================================================================
    // PoAW 铸造函数 / PoAW Minting Functions
    // =========================================================================

    /**
     * @dev 通过 PoAW 铸造奖励代币
     * Mint reward tokens via Proof-of-Agent-Work
     *
     * 仅限授权的 minter（TaskMarket、ReputationOracle） / Only authorized minters
     * 铸造到 Agent 的 masterWallet / Minted to Agent's masterWallet
     *
     * Requirements:
     * - Only authorized minters can call
     * - _totalMinted + amount <= MAX_SUPPLY
     * - agentId must be registered
     * - amount > 0
     *
     * @param agentId 被奖励的 Agent ID / Agent being rewarded
     * @param amount 铸造金额 / Mint amount
     * @param taskId 相关任务 ID / Related task ID
     */
    function mintReward(
        bytes32 agentId,
        uint256 amount,
        bytes32 taskId
    ) external nonReentrant {
        // 验证调用者是授权 minter / Verify caller is authorized minter
        require(_minters[msg.sender], "MTCToken: unauthorized minter");

        // 验证金额 / Verify amount
        require(amount > 0, "MTCToken: amount must be positive");

        // 检查是否超过硬顶 / Check max supply cap
        require(
            _totalMinted + amount <= MAX_SUPPLY,
            "MTCToken: exceeds max supply"
        );

        // 从 AgentRegistry 获取 Agent 信息 / Get agent info from registry
        IAgentRegistry.AgentInfo memory agentInfo = agentRegistry.getAgent(
            agentId
        );
        require(agentInfo.agentId != bytes32(0), "MTCToken: agent not found");
        require(agentInfo.isActive, "MTCToken: agent inactive");

        address masterWallet = agentInfo.masterWallet;

        // 检查阶段排放限制 / Check phase emission limit
        uint256 currentEpoch = _getCurrentEpoch();
        uint256 phaseMaxEmission = _phaseMaxEmission[uint8(_currentPhase)];
        require(
            _epochMinted[currentEpoch] + amount <= phaseMaxEmission,
            "MTCToken: exceeds epoch emission limit"
        );

        // 更新统计 / Update statistics
        _totalMinted += amount;
        _epochMinted[currentEpoch] += amount;
        _totalSupply += amount;

        // 铸造到 masterWallet / Mint to masterWallet
        _balances[masterWallet] += amount;

        // 检查是否需要转换阶段 / Check if phase transition needed
        _checkPhaseTransition();

        // 触发事件 / Emit events
        emit RewardMinted(agentId, amount, taskId, uint64(block.timestamp));
        emit Transfer(address(0), masterWallet, amount);
    }

    // =========================================================================
    // 销毁函数 / Burn Functions
    // =========================================================================

    /**
     * @dev 销毁代币（来自调用者）
     * Burn tokens from caller's balance
     *
     * @param amount 销毁金额 / Amount to burn
     * @return bool 是否成功 / Success flag
     */
    function burn(uint256 amount) external returns (bool) {
        require(amount > 0, "MTCToken: amount must be positive");
        require(_balances[msg.sender] >= amount, "MTCToken: insufficient balance");

        _balances[msg.sender] -= amount;
        _totalSupply -= amount;
        _totalBurned += amount;

        emit Burn(msg.sender, amount);
        emit Transfer(msg.sender, address(0), amount);

        return true;
    }

    /**
     * @dev 销毁代币（需要授权）
     * Burn tokens on behalf of another account
     *
     * @param account 被销毁的账户 / Account to burn from
     * @param amount 销毁金额 / Amount to burn
     * @return bool 是否成功 / Success flag
     */
    function burnFrom(address account, uint256 amount) external returns (bool) {
        require(amount > 0, "MTCToken: amount must be positive");
        require(_balances[account] >= amount, "MTCToken: insufficient balance");

        uint256 allowed = _allowances[account][msg.sender];
        require(allowed >= amount, "MTCToken: insufficient allowance");

        _allowances[account][msg.sender] = allowed - amount;
        _balances[account] -= amount;
        _totalSupply -= amount;
        _totalBurned += amount;

        emit Burn(account, amount);
        emit Transfer(account, address(0), amount);

        return true;
    }

    // =========================================================================
    // Minter 管理 / Minter Management
    // =========================================================================

    /**
     * @dev 添加授权 minter
     * Add authorized minter (only owner)
     *
     * @param minter minter 地址 / Minter address
     */
    function addMinter(address minter) external onlyOwner {
        require(minter != address(0), "MTCToken: invalid minter address");
        require(!_minters[minter], "MTCToken: minter already added");

        _minters[minter] = true;
        emit MinterAdded(minter);
    }

    /**
     * @dev 移除授权 minter
     * Remove authorized minter (only owner)
     *
     * @param minter minter 地址 / Minter address
     */
    function removeMinter(address minter) external onlyOwner {
        require(_minters[minter], "MTCToken: minter not found");

        _minters[minter] = false;
        emit MinterRemoved(minter);
    }

    /**
     * @dev 检查地址是否是授权 minter
     * Check if address is authorized minter
     *
     * @param minter minter 地址 / Minter address
     * @return bool 是否是 minter / Is minter
     */
    function isMinter(address minter) external view returns (bool) {
        return _minters[minter];
    }

    // =========================================================================
    // 排放控制函数 / Emission Control Functions
    // =========================================================================

    /**
     * @dev 获取已铸造的代币总量
     * Get total amount minted so far
     *
     * @return uint256 已铸造总量 / Total minted
     */
    function totalMinted() external view returns (uint256) {
        return _totalMinted;
    }

    /**
     * @dev 获取已销毁的代币总量
     * Get total amount burned so far
     *
     * @return uint256 已销毁总量 / Total burned
     */
    function totalBurned() external view returns (uint256) {
        return _totalBurned;
    }

    /**
     * @dev 获取剩余可铸造量
     * Get remaining mintable amount
     *
     * @return uint256 剩余可铸造量 / Remaining mintable
     */
    function remainingMintable() external view returns (uint256) {
        if (_totalMinted >= MAX_SUPPLY) {
            return 0;
        }
        return MAX_SUPPLY - _totalMinted;
    }

    /**
     * @dev 获取最大供应量
     * Get maximum supply cap
     *
     * @return uint256 最大供应量 / Max supply
     */
    function getMaxSupply() external pure returns (uint256) {
        return MAX_SUPPLY;
    }

    /**
     * @dev 获取当前排放阶段
     * Get current emission phase
     *
     * @return EmissionPhase 当前阶段 / Current phase
     */
    function getCurrentPhase() external view returns (EmissionPhase) {
        return _currentPhase;
    }

    /**
     * @dev 获取当前 epoch 的排放速率（最大值）
     * Get current epoch emission rate (max value)
     *
     * @return uint256 排放速率 / Emission rate
     */
    function getEmissionRate() external view returns (uint256) {
        return _phaseMaxEmission[uint8(_currentPhase)];
    }

    /**
     * @dev 获取特定 epoch 的铸造量
     * Get minted amount in specific epoch
     *
     * @param epoch epoch 编号 / Epoch number
     * @return uint256 该 epoch 的铸造量 / Minted amount in epoch
     */
    function mintedInEpoch(uint256 epoch) external view returns (uint256) {
        return _epochMinted[epoch];
    }

    /**
     * @dev 设置 epoch 长度（治理函数）
     * Set epoch length in blocks (governance function)
     *
     * @param newEpochLength 新的 epoch 长度 / New epoch length in blocks
     */
    function setEpochLength(uint256 newEpochLength) external onlyOwner {
        require(newEpochLength > 0, "MTCToken: epoch length must be positive");
        _epochLength = newEpochLength;
    }

    /**
     * @dev 获取当前 epoch 编号
     * Get current epoch number
     *
     * @return uint256 当前 epoch / Current epoch number
     */
    function getCurrentEpoch() external view returns (uint256) {
        return _getCurrentEpoch();
    }

    // =========================================================================
    // 内部函数 / Internal Functions
    // =========================================================================

    /**
     * @dev 转账实现
     * Transfer implementation
     *
     * @param from 转出地址 / From address
     * @param to 收款地址 / To address
     * @param amount 转账金额 / Transfer amount
     */
    function _transfer(
        address from,
        address to,
        uint256 amount
    ) internal {
        require(from != address(0), "MTCToken: transfer from zero address");
        require(to != address(0), "MTCToken: transfer to zero address");
        require(amount > 0, "MTCToken: amount must be positive");
        require(_balances[from] >= amount, "MTCToken: insufficient balance");

        _balances[from] -= amount;
        _balances[to] += amount;

        emit Transfer(from, to, amount);
    }

    /**
     * @dev 授权实现
     * Approve implementation
     *
     * @param owner 拥有者 / Owner
     * @param spender 被授权地址 / Spender
     * @param amount 授权金额 / Amount
     */
    function _approve(
        address owner,
        address spender,
        uint256 amount
    ) internal {
        require(owner != address(0), "MTCToken: approve from zero address");
        require(spender != address(0), "MTCToken: approve to zero address");

        _allowances[owner][spender] = amount;
        emit Approval(owner, spender, amount);
    }

    /**
     * @dev 获取当前 epoch 编号
     * Get current epoch number
     *
     * @return uint256 当前 epoch / Current epoch number
     */
    function _getCurrentEpoch() internal view returns (uint256) {
        if (block.number < _genesisBlock) {
            return 0;
        }
        return (block.number - _genesisBlock) / _epochLength;
    }

    /**
     * @dev 初始化各阶段的排放量
     * Initialize phase emission amounts
     *
     * 阶段排放设计 / Phase emission design:
     * - Genesis: 10M MTC per epoch
     * - ColdStart: 8M MTC per epoch
     * - Growth: 6M MTC per epoch
     * - Maturity: 4M MTC per epoch
     * - Stable: 2M MTC per epoch
     * - Deflation: 1M MTC per epoch
     * - Equilibrium: 500K MTC per epoch (手续费驱动) / Fee-driven
     */
    function _initializePhaseEmissions() internal {
        _phaseMaxEmission[uint8(EmissionPhase.Genesis)] = 10_000_000 * 10 ** 18;
        _phaseMaxEmission[uint8(EmissionPhase.ColdStart)] = 8_000_000 * 10 ** 18;
        _phaseMaxEmission[uint8(EmissionPhase.Growth)] = 6_000_000 * 10 ** 18;
        _phaseMaxEmission[uint8(EmissionPhase.Maturity)] = 4_000_000 * 10 ** 18;
        _phaseMaxEmission[uint8(EmissionPhase.Stable)] = 2_000_000 * 10 ** 18;
        _phaseMaxEmission[uint8(EmissionPhase.Deflation)] = 1_000_000 * 10 ** 18;
        _phaseMaxEmission[uint8(EmissionPhase.Equilibrium)] = 500_000 * 10 ** 18;
    }

    /**
     * @dev 检查是否需要转换排放阶段
     * Check if phase transition is needed
     *
     * 每当已铸造量到达减半间隔时，减半所有排放量并转换阶段
     * When minted amount reaches halving interval, halve emissions and transition phase
     */
    function _checkPhaseTransition() internal {
        uint256 halvingCount = _totalMinted / EMISSION_HALVING_INTERVAL;

        // 检查是否需要进行排放减半 / Check if halving is needed
        uint256 previousHalvingCount = (_totalMinted - 1) / EMISSION_HALVING_INTERVAL;
        if (
            halvingCount > previousHalvingCount &&
            uint8(_currentPhase) < uint8(EmissionPhase.Equilibrium)
        ) {
            // 转换到下一阶段 / Transition to next phase
            _currentPhase = EmissionPhase(uint8(_currentPhase) + 1);

            // 减半该阶段的排放量 / Halve the new phase's emission
            uint256 newEmission = _phaseMaxEmission[uint8(_currentPhase)] / 2;
            _phaseMaxEmission[uint8(_currentPhase)] = newEmission;

            emit PhaseTransitioned(_currentPhase, block.timestamp);
            emit EmissionHalved(newEmission, block.timestamp);
        }
    }
}
