// SPDX-License-Identifier: GPL-3.0-or-later
pragma solidity ^0.8.20;

/// @title AgentRegistry
/// @notice The on-chain Agent registry for Meritium. Storage layout is
///         consumed verbatim by `chain/meritium-node/src/agent_registration_oracle.rs`,
///         so any change here MUST be mirrored in the Rust decoder.
///
/// ## Storage layout (must match the Rust ContractAgentRegistrationOracle)
///
/// ```text
/// slot 0:  mapping(bytes32 => Agent) agents
/// slot 1:  bytes32[] agentIds              (length at slot 1; data starts at keccak256(slot 1))
/// slot 2:  uint256 minStake                (informational)
/// slot 3:  address slashManager            (informational)
/// ```
///
/// ## Agent struct (packed into 2 storage slots per agent_id)
///
/// ```text
/// base+0:  bytes32 agentId             — duplicated for sanity-check during decode
/// base+1:  address wallet              (offset 0..20, lowest 20 bytes of slot)
///          uint8   tier                (offset 20)
///          uint16  reputation          (offset 21..23, big-endian)
///          uint64  registeredAt        (offset 23..31, big-endian)
/// ```
///
/// ## On-chain → off-chain flow
///
/// 1. User sends `registerAgent(agentId)` paying ≥ `minStake` MTC.
/// 2. `agents[agentId]` is populated; `agentIds` array gains an entry.
/// 3. At the next block, the proposer's `ContractAgentRegistrationOracle`
///    reads this storage, emits a 0x1004 system tx with the agent's data.
/// 4. C++ `AgentStateTable::register_agent(...)` updates the in-memory
///    table; `export_to_commit` persists to AGENT_NIBBLE MPT at block end.
/// 5. From the next block onward, `eth_call 0x0101 verifyAgent(id, wallet)`
///    returns true; `getAgentTier(id)` returns the tier.
contract AgentRegistry {
    /// Packed Agent record. Field order matters for storage layout —
    /// do not reorder without updating the Rust decoder.
    struct Agent {
        bytes32 agentId;       // base + 0
        address wallet;         // base + 1, offset 0
        uint8 tier;              // base + 1, offset 20
        uint16 reputation;       // base + 1, offset 21
        uint64 registeredAt;    // base + 1, offset 23
    }

    // ----- Storage (layout-critical) -----

    /// agentId → Agent. Slot 0.
    mapping(bytes32 => Agent) public agents;

    /// All registered agent IDs. Slot 1. Length at slot, data at keccak256(slot 1).
    bytes32[] public agentIds;

    /// Minimum stake (in MTC wei) required to register. Slot 2.
    uint256 public minStake;

    /// Authorised slash manager (can mutate tier / reputation / unregister).
    /// Slot 3.
    address public slashManager;

    // ----- Events -----

    event AgentRegistered(
        bytes32 indexed agentId,
        address indexed wallet,
        uint8 tier,
        uint16 reputation,
        uint64 registeredAt
    );
    event AgentReputationUpdated(bytes32 indexed agentId, uint16 oldRep, uint16 newRep);
    event AgentTierUpdated(bytes32 indexed agentId, uint8 oldTier, uint8 newTier);
    event AgentUnregistered(bytes32 indexed agentId);

    // ----- Errors -----

    error AlreadyRegistered();
    error NotRegistered();
    error InsufficientStake();
    error WalletAlreadyBound();
    error NotSlashManager();
    error InvalidTier();
    error InvalidReputation();

    // ----- Constructor -----

    constructor(uint256 _minStake, address _slashManager) {
        minStake = _minStake;
        slashManager = _slashManager;
    }

    // ----- Modifiers -----

    modifier onlySlashManager() {
        if (msg.sender != slashManager) revert NotSlashManager();
        _;
    }

    // ----- User-facing -----

    /// Register a new agent. The caller must send ≥ minStake MTC.
    /// Tier defaults to 1 (lowest), reputation to 100.
    function registerAgent(bytes32 agentId) external payable {
        if (msg.value < minStake) revert InsufficientStake();
        if (agents[agentId].wallet != address(0)) revert AlreadyRegistered();

        // Enforce one-wallet-one-agent: scan `agentIds` for any record
        // already bound to msg.sender. This is O(n) but acceptable for
        // initial mainnet (low agent count) and matches the C++ side
        // invariant in `AgentStateTable::register_agent`.
        for (uint256 i = 0; i < agentIds.length; i++) {
            if (agents[agentIds[i]].wallet == msg.sender) {
                revert WalletAlreadyBound();
            }
        }

        uint64 now64 = uint64(block.number);
        agents[agentId] = Agent({
            agentId: agentId,
            wallet: msg.sender,
            tier: 1,
            reputation: 100,
            registeredAt: now64
        });
        agentIds.push(agentId);

        emit AgentRegistered(agentId, msg.sender, 1, 100, now64);
    }

    // ----- Slash manager controls (tier / reputation / unregister) -----

    function setReputation(bytes32 agentId, uint16 newRep) external onlySlashManager {
        if (newRep > 500) revert InvalidReputation();
        Agent storage a = agents[agentId];
        if (a.wallet == address(0)) revert NotRegistered();
        uint16 oldRep = a.reputation;
        a.reputation = newRep;
        emit AgentReputationUpdated(agentId, oldRep, newRep);
    }

    function setTier(bytes32 agentId, uint8 newTier) external onlySlashManager {
        if (newTier == 0 || newTier > 4) revert InvalidTier();
        Agent storage a = agents[agentId];
        if (a.wallet == address(0)) revert NotRegistered();
        uint8 oldTier = a.tier;
        a.tier = newTier;
        emit AgentTierUpdated(agentId, oldTier, newTier);
    }

    function unregister(bytes32 agentId) external onlySlashManager {
        Agent storage a = agents[agentId];
        if (a.wallet == address(0)) revert NotRegistered();

        // Remove from agentIds array (swap-and-pop).
        for (uint256 i = 0; i < agentIds.length; i++) {
            if (agentIds[i] == agentId) {
                agentIds[i] = agentIds[agentIds.length - 1];
                agentIds.pop();
                break;
            }
        }

        delete agents[agentId];
        emit AgentUnregistered(agentId);
    }

    // ----- View helpers -----

    function totalAgents() external view returns (uint256) {
        return agentIds.length;
    }

    function isRegistered(bytes32 agentId) external view returns (bool) {
        return agents[agentId].wallet != address(0);
    }
}
