# P1-02: Contract Permissions Matrix & Mainnet Configuration Checklist

- **Date**: 2026-12-01
- **Purpose**: Auditable permission matrix for all Meritium contracts, with
  function-level access control enumeration and post-deployment assertions.
- **Related**: `deploy/scripts/check-permissions-config.sh`,
  `deploy/protocol/protocol-manifest.v1.json`

## 1. Permission Roles Summary

| Role | Contracts | Description |
|------|-----------|-------------|
| **Owner** (via OZ Ownable) | AgentRegistry, MTCToken, AgentDAO, ReputationOracle, SlashManager, TaskMarket, FounderVesting | Contract administration; transferred to Timelock post-deploy |
| **Timelock** | All above | 72h governance delay; final owner after `TransferOwnershipToTimelock` |
| **Minter** | MTCToken | Authorized to call `mintReward`; TaskMarket + ReputationOracle |
| **Slasher** | AgentRegistry, SlashManager | Authorized to slash agents; set via `setSlasher`/`addSlasher` |
| **Reputation Writer** | AgentRegistry | Only address allowed to mirror live scores via `setReputation`; must be `ReputationOracle`, set via `setReputationWriter` |
| **Authorized Caller** | ReputationOracle | Can call scoring functions; TaskMarket + SlashManager |
| **Verifier** | TaskMarket | Task verification authority; set via `setVerifier` |
| **Multisig** | ProtocolFund | 2-of-3 multisig for fund transfers (48h timelock) |
| **Slash Manager** | ValidatorRegistry | Only `slashManager` address can slash validators |
| **Operator** | SubWallet | Per-subwallet operator for gas/transfer limits |
| **Master Wallet** | SubWallet | Immutable owner; only recipient of `transferToMaster` |

## 2. Function-Level Permission Matrix

### AgentRegistry.sol

| Function | Access Control | Post-Deploy Owner |
|----------|---------------|-------------------|
| `registerAgent(agentId)` | `payable`, `whenNotPaused`, `nonReentrant` | Public |
| `deactivateAgent(agentId)` | `msg.sender == masterWallet` | Agent owner |
| `upgradeTier(agentId)` | `msg.sender == masterWallet`, `payable` | Agent owner |
| `setSlasher(slasher, authorized)` | `onlyOwner` | Timelock |
| `setReputationWriter(writer, authorized)` | `onlyOwner` | Timelock (must be granted to ReputationOracle before scoring; scoring reverts otherwise) |
| `setReputation(agentId, reputation)` | `onlyReputationWriter` | ReputationOracle only |
| `slashAgent(...)` | `onlySlasher` | SlashManager contract |
| `pause()` / `unpause()` | `onlyOwner` | Timelock |
| `transferOwnership(newOwner)` | `onlyOwner` (OZ) | Timelock |

### MTCToken.sol

| Function | Access Control | Post-Deploy Owner |
|----------|---------------|-------------------|
| `mintReward(agentId, amount, taskId)` | `onlyMinter` (require `_minters[msg.sender]`) | TaskMarket + ReputationOracle |
| `addMinter(minter)` | `onlyOwner` | Timelock |
| `removeMinter(minter)` | `onlyOwner` | Timelock |
| `setEpochLength(epochLength)` | `onlyOwner` | Timelock |
| `transfer(to, amount)` | Public (ERC20) | — |
| `approve(spender, amount)` | Public (ERC20) | — |

### ProtocolFund.sol

| Function | Access Control | Post-Deploy Owner |
|----------|---------------|-------------------|
| `propose(recipient, amount, reason)` | Multisig member | 3 multisig members |
| `approve(proposalId)` | Multisig member | 3 multisig members |
| `execute(proposalId)` | Multisig member + 48h timelock | 3 multisig members |
| `cancel(proposalId)` | Multisig member | 3 multisig members |
| `receive()` | Public (receives protocol fees) | — |

### ReputationOracle.sol

| Function | Access Control | Post-Deploy Owner |
|----------|---------------|-------------------|
| `addAuthorizedCaller(caller)` | `onlyOwner` | Timelock |
| `removeAuthorizedCaller(caller)` | `onlyOwner` | Timelock |
| `calculatePoAWScore(...)` | `onlyAuthorized` + `onlyValidAgent` | TaskMarket + SlashManager |
| `updateReputation(agentId, score)` / `batchUpdateReputation` | `onlyAuthorized` | TaskMarket + SlashManager |
| `updateScore(...)` | `onlyAuthorized` | TaskMarket + SlashManager |
| `pause()` / `unpause()` | `onlyOwner` (OZ Pausable) | Timelock |

### SlashManager.sol

| Function | Access Control | Post-Deploy Owner |
|----------|---------------|-------------------|
| `slash(agentId, level, reason)` | `onlySlasher` + `whenNotPaused` | AgentRegistry + authorized slashers |
| `addSlasher(slasher)` | `onlyOwner` | Timelock |
| `removeSlasher(slasher)` | `onlyOwner` | Timelock |
| `withdrawSlashPool(to, amount)` | `onlyOwner` + `nonReentrant` | Timelock |

### TaskMarket.sol

| Function | Access Control | Post-Deploy Owner |
|----------|---------------|-------------------|
| `createTask(...)` | Public (payable) | — |
| `assignTask(taskId, agentId)` | `msg.sender == creator` or `owner()` | Task creator |
| `acceptTask(taskId, agentId)` | `msg.sender == masterWallet` | Agent owner |
| `completeTask(taskId)` | `msg.sender == assignee.masterWallet` | Agent owner |
| `submitTaskResult(...)` | `msg.sender == assignee.masterWallet` | Agent owner |
| `verifyTask(...)` | `verifier` or `owner()`, not self-verify | Verifier address |
| `setVerifier(newVerifier)` | `onlyOwner` | Timelock |

### ValidatorRegistry.sol

| Function | Access Control | Post-Deploy Owner |
|----------|---------------|-------------------|
| `register(...)` | `payable`, public | — |
| `requestExit()` | `msg.sender == registered validator` | Validator |
| `claimExit()` | `msg.sender == registered validator` | Validator |
| `slash(operator, amount, reason)` | `msg.sender == slashManager` | SlashManager contract |
| `changeSlashManager(newManager)` | `onlyOwner` | Timelock |

### FounderVesting.sol

| Function | Access Control | Post-Deploy Owner |
|----------|---------------|-------------------|
| `release()` | `beneficiary` or `owner()` | Founder + admin |
| `updateBeneficiary(newBeneficiary)` | `beneficiary` or `owner()` | Founder + admin |
| `receive()` | Public (receives ETH deposits) | — |

### AgentDAO.sol

| Function | Access Control | Post-Deploy Owner |
|----------|---------------|-------------------|
| `propose(...)` | `msg.sender == masterWallet`, Tier 3+ | Agent owner |
| `vote(proposalId, support)` | `msg.sender == masterWallet` | Agent owner |
| `execute(proposalId)` | Timelock delay (72h) | — |
| `setQuorumVotes(newQuorum)` | `onlyOwner` | Timelock |
| `pause()` / `unpause()` | `onlyOwner` | Timelock |

## 3. Post-Deployment Assertions

See `deploy/mainnet/permissions-assertions.example.json` for machine-readable
assertions checked by `check-permissions-config.sh`.

Key assertions:
1. All `owner()` == Timelock address
2. ProtocolFund multisig threshold == 2
3. ProtocolFund multisig members match `founders.json`
4. MTCToken minters = TaskMarket + ReputationOracle
5. SlashManager slashers = AgentRegistry + authorized addresses
6. ReputationOracle authorized callers = TaskMarket + SlashManager
7. AgentRegistry reputation writer = ReputationOracle (`setReputationWriter(oracle, true)`)
8. TaskMarket verifier is set
9. ValidatorRegistry slashManager == SlashManager address

## 4. Configuration Checklist (Mainnet)

- [ ] Timelock deployed with 72h delay
- [ ] All contracts `transferOwnership(timelock)`
- [ ] ProtocolFund multisig configured (2-of-3, 48h timelock)
- [ ] MTCToken minters authorized (TaskMarket + ReputationOracle)
- [ ] SlashManager slashers configured
- [ ] ReputationOracle callers authorized
- [ ] AgentRegistry reputation writer granted to ReputationOracle
- [ ] TaskMarket verifier set
- [ ] FounderVesting funded (ETH deposit)
- [ ] All assertions pass via `check-permissions-config.sh --onchain`
