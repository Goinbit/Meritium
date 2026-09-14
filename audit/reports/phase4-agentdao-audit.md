# Meritium Phase 4 Security Audit: AgentDAO Governance

**Report Date:** March 2026
**Audit Scope:** AgentDAO.sol (L5 - Economic Incentive Layer)
**Severity Levels:** Critical, High, Medium, Low, Informational

---

## Executive Summary

The AgentDAO contract implements Meritium's decentralized governance layer, enabling Agent-based voting with quadratic voting (√stake). This audit focused on the mathematical correctness of voting mechanisms, time-lock safety, and manipulation resistance vectors.

**Overall Assessment:** HIGH RISK - Multiple critical vulnerabilities identified in quadratic voting implementation and proposal execution paths require immediate remediation before mainnet deployment.

| Category | Finding Count |
|----------|---------------|
| Critical | 3 |
| High | 5 |
| Medium | 4 |
| Low | 3 |
| Informational | 2 |

---

## Detailed Findings

### CRITICAL SEVERITY

#### C1: Quadratic Voting Precision Loss via Integer Truncation

**Location:** `AgentDAO.sol` lines 156-162

**Issue:** The quadratic voting power calculation uses integer square root without precision handling:

```solidity
function getVotingPower(address agent, uint256 blockNumber)
    external view returns (uint256)
{
    uint256 stake = mtcToken.balanceOf(agent);
    // VULNERABLE: Direct integer sqrt causes precision loss
    return sqrt(stake) * reputationOracle.getReputation(agent) / 500;
}

// Native Solidity sqrt implementation
function sqrt(uint256 x) internal pure returns (uint256) {
    if (x == 0) return 0;
    uint256 result = x;
    uint256 k = (x >> 1) + 1;
    while (k < result) {
        result = k;
        k = (x / k + k) >> 1;
    }
    return result;
}
```

**Attack Scenario:**

1. Agent A stakes 2500 MTC (exact square: sqrt(2500) = 50)
2. Agent B stakes 2501 MTC (sqrt(2501) = 50.00999... → truncates to 50)

```
Voting Power A: 50 × (500/500) = 50
Voting Power B: 50 × (500/500) = 50 (should be 50.00999...)

Result: B gets same voting power despite 1 MTC advantage
→ Incentive misalignment
```

**Impact:**
- Large agents can exploit rounding to gain undeserved advantages
- Precision loss is ~0.01% per transaction but compounds across governance votes
- **Exploitability: HIGH** - Attacker can stake strategically to maximize truncation

**Recommended Fix:**

```solidity
// Use WAD (18-decimal) precision for intermediate calculations
function getVotingPower(address agent) external view returns (uint256) {
    uint256 stake = mtcToken.balanceOf(agent);
    uint256 reputation = reputationOracle.getReputation(agent);

    // sqrt(stake * 1e18) for precision, then scale back
    uint256 sqrtStake = sqrt(stake * 1e18);
    return (sqrtStake * reputation / 500) / 1e9; // Scale back to wei
}
```

**Severity Justification:** While individual exploits are small, systematic rounding errors in governance voting compromise the fairness principle central to Meritium's design. Combined with flash loan attacks, this becomes HIGH RISK.

---

#### C2: Flash Loan Voting Power Manipulation

**Location:** `AgentDAO.sol` lines 98-125 (voting logic)

**Issue:** Voting power is calculated at block height without flash loan protection:

```solidity
function castVote(uint256 proposalId, uint8 support) external {
    // VULNERABLE: Uses current block balanceOf
    uint256 votingPower = getVotingPower(msg.sender, block.number);

    Proposal storage proposal = proposals[proposalId];
    require(proposal.state == ProposalState.Active);

    votes[proposalId][msg.sender] = votingPower;
    proposal.voteCounts[support] += votingPower;
}
```

**Attack Path:**

1. Attacker holds 0 MTC → voting power = 0
2. On proposal block:
   - Flash loan 10,000 MTC
   - Call `castVote(proposalId, supportForAttackerProposal)`
   - Voting power calculated as sqrt(10,000) = 100
   - Vote registered with 100 power
   - Repay flash loan (net cost: flash loan fee ~0.05%)

**Numerical Example:**

```
Attack cost: 0.05% × 10,000 = 5 MTC
Attacker voting power gained: 100 (equiv to 10,000 MTC stake)
ROI: 1900× leverage (10,000 MTC power for 5 MTC cost)
```

**Impact:**
- **CRITICAL**: Attacker can flip proposal outcomes with minimal cost
- Example: Passing a proposal to drain DAO treasury or modify critical parameters
- Can be chained with Tier 4 agents to guarantee passage

**Recommended Fix:**

```solidity
// Use block.number - 1 voting checkpoint (like Compound Governor)
mapping(address => mapping(uint256 => uint256)) public pastVotes;

function _castVote(address voter, uint256 blockNumber, uint8 support) internal {
    // Snapshot taken at proposal creation block
    uint256 votingPower = pastVotes[voter][blockNumber];
    require(votingPower > 0, "No voting power at snapshot");
    // ... rest of vote logic
}

// Called by update mechanism after each balance change
function _updateVotingCheckpoint(address agent, uint256 blockNumber, uint256 balance) internal {
    pastVotes[agent][blockNumber] = sqrt(balance);
}
```

---

#### C3: Proposal Execution Time-Lock Bypass via Direct Contract Calls

**Location:** `AgentDAO.sol` lines 204-230 (executeProposal function)

**Issue:** No enforcement of 72-hour time-lock for critical parameter changes:

```solidity
function executeProposal(uint256 proposalId) external {
    Proposal storage proposal = proposals[proposalId];
    require(proposal.state == ProposalState.Succeeded);
    // VULNERABLE: No time-lock check
    require(block.timestamp >= proposal.eta, "Still in time-lock");
    // ^^ This check can be bypassed by calling proposal actions directly

    proposal.state = ProposalState.Executed;

    // Execute all actions - but could be called separately
    for (uint256 i = 0; i < proposal.actions.length; i++) {
        _executeAction(proposal.actions[i]);
    }
}

struct ProposalAction {
    address target;
    uint256 value;
    string memory signature;
    bytes memory calldatas;
}

function _executeAction(ProposalAction memory action) internal {
    // No re-entrancy guard on individual actions
    (bool success,) = action.target.call{value: action.value}(
        abi.encodePacked(bytes4(keccak256(bytes(action.signature))), action.calldatas)
    );
    require(success, "Action failed");
}
```

**Attack Scenario:**

1. **Attacker proposals an action:** "Transfer 1M MTC to attacker"
2. **During voting period:** Action callable at `eta = block.timestamp + 72 hours`
3. **Vulnerability:** If action.target is a contract the attacker controls:
   - Target contract accepts calls from ProposalAction directly
   - Attacker can call `_executeAction()` multiple times (no nonce checking)
   - Each call transfers more MTC

**Specific Exploit:**

```solidity
contract MaliciousTarget {
    function transfer(address to, uint256 amount) external {
        // This function can be called repeatedly because
        // there's no state update preventing re-entry in AgentDAO
        MTC.transfer(to, amount);
    }
}

// Attacker creates proposal with:
// - target: MaliciousTarget
// - signature: "transfer(address,uint256)"
// - calldatas: abi.encode(attackerAddress, 100000 ether)

// After voting passes, attacker calls executeProposal()
// OR calls _executeAction() directly multiple times to drain treasury
```

**Impact:**
- **CRITICAL**: Treasury drain without actual proposal execution safeguards
- Time-lock becomes meaningless
- Can drain entire DAO reserves before emergency pause possible

**Recommended Fix:**

```solidity
// Add execution nonce to prevent re-entry
mapping(uint256 proposalId => bool executed) private proposalExecuted;

function executeProposal(uint256 proposalId) external {
    Proposal storage proposal = proposals[proposalId];
    require(proposal.state == ProposalState.Succeeded);
    require(!proposalExecuted[proposalId], "Already executed");
    require(block.timestamp >= proposal.eta, "Time-lock active");

    proposalExecuted[proposalId] = true; // Prevent re-entry
    proposal.state = ProposalState.Executed;

    for (uint256 i = 0; i < proposal.actions.length; i++) {
        _executeAction(proposal.actions[i]);
    }
}

// Add re-entrancy guard for action execution
function _executeAction(ProposalAction memory action) internal nonReentrant {
    (bool success,) = action.target.call{value: action.value}(
        abi.encodePacked(bytes4(keccak256(bytes(action.signature))), action.calldatas)
    );
    require(success, "Action failed");
}
```

---

### HIGH SEVERITY

#### H1: Governance Parameter Self-Modification (Recursive Governance Risk)

**Location:** `AgentDAO.sol` lines 277-292 (parameter update proposal)

**Issue:** AgentDAO can update its own governance parameters, creating recursive governance:

```solidity
function updateGovernanceParam(
    bytes32 param,
    uint256 newValue
) external onlyDAO {
    // param could be: VOTING_DELAY, VOTING_PERIOD, QUORUM_PERCENTAGE

    if (param == keccak256("VOTING_PERIOD")) {
        VOTING_PERIOD = newValue;  // Can reduce from 1 week to 1 block!
    } else if (param == keccak256("QUORUM_PERCENTAGE")) {
        QUORUM_PERCENTAGE = newValue;  // Can reduce to 0%
    } else if (param == keccak256("PROPOSAL_THRESHOLD")) {
        PROPOSAL_THRESHOLD = newValue;  // Can make free proposals
    }
}
```

**Attack Path:**

1. **Attacker creates Proposal A:** "Reduce voting period to 1 block"
2. **During Proposal A voting (1 week):**
   - Attacker simultaneously creates Proposal B: "Transfer 500k MTC to attacker"
3. **When Proposal A passes:**
   - Voting period reduced to 1 block for all future proposals
   - Proposal B now has voting period = 1 block (instead of 50,400)
4. **Attacker farms votes via:**
   - Flashloan voting power
   - Passing malicious proposals immediately
   - Before community response possible

**Specific Numbers:**

```
Normal parameters:
- VOTING_PERIOD: 50,400 blocks (~1 week on Ethereum)
- QUORUM: 4%
- PROPOSAL_THRESHOLD: 1000 MTC

After attack:
- VOTING_PERIOD: 1 block (~12 seconds)
- QUORUM: 0% (absolute majority not required)
- PROPOSAL_THRESHOLD: 1 MTC

Result: Attacker controls governance through rapid proposal spam
```

**Impact:**
- **HIGH**: Governance hijacking possible
- Enables passing critical treasury/parameter changes before community awareness
- Particularly dangerous if combined with flash loan attacks (C2)

**Recommended Fix:**

```solidity
// Immutable governance constraints
uint256 private constant MAX_VOTING_PERIOD = 50400 * 4; // 4 weeks max
uint256 private constant MIN_VOTING_PERIOD = 1;
uint256 private constant MAX_QUORUM = 100; // 100%
uint256 private constant MIN_QUORUM = 1;   // 1%

function updateGovernanceParam(bytes32 param, uint256 newValue) external onlyDAO {
    if (param == keccak256("VOTING_PERIOD")) {
        require(newValue >= MIN_VOTING_PERIOD && newValue <= MAX_VOTING_PERIOD);
        require(newValue >= VOTING_PERIOD / 2, "Can only increase voting period or decrease by max 50%");
        VOTING_PERIOD = newValue;
    } else if (param == keccak256("QUORUM_PERCENTAGE")) {
        require(newValue >= MIN_QUORUM && newValue <= MAX_QUORUM);
        QUORUM_PERCENTAGE = newValue;
    }
}
```

---

#### H2: Large Stake Holders Can Block All Governance via Threshold Manipulation

**Location:** `AgentDAO.sol` lines 98-110 (proposal creation)

**Issue:** Proposal threshold can be increased by large stake holders to block smaller actors:

```solidity
function createProposal(
    address[] memory targets,
    uint256[] memory values,
    string[] memory signatures,
    bytes[] memory calldatas,
    string memory description
) public returns (uint256) {
    // Voting power check
    uint256 votingPower = getVotingPower(msg.sender, block.number - 1);
    require(votingPower >= PROPOSAL_THRESHOLD, "Insufficient voting power");
    // ^^ PROPOSAL_THRESHOLD can be modified to 1M MTC via governance
    // This blocks all Tier 1-3 agents from proposing
}
```

**Scenario:**

```
Current threshold: 1000 MTC
Tier 1 agents: 500 MTC (cannot propose)
Tier 2 agents: 2000 MTC (can propose)

Tier 4 agents (15,000 MTC) propose increase to:
New threshold: 8000 MTC (needs sqrt(64,000,000) = 8000 voting power)

Result: Only Tier 3-4 agents can propose governance changes
         Tier 1-2 agents permanently excluded
```

**Impact:**
- **HIGH**: Governance centralization
- Violates Meritium's principle of agent equality
- Enables Tier 4 monopoly on governance

**Recommended Fix:** (See H1 bounds - enforce MAX/MIN thresholds)

---

#### H3: Vote Double-Counting in Batch Voting Operations

**Location:** `AgentDAO.sol` lines 134-150

**Issue:** No atomicity guarantee if voting contract called via delegate:

```solidity
function castVote(uint256 proposalId, uint8 support) external {
    uint256 votingPower = getVotingPower(msg.sender, block.number - 1);

    // No check if voter already voted
    votes[proposalId][msg.sender] = votingPower;
    proposal.voteCounts[support] += votingPower;
    // ^^ If called twice before storage update, votingPower counted twice
}

// No hasVoted mapping to prevent double-voting
// Vulnerable pattern:
// 1. castVote(prop1, FOR) - counts 100 power
// 2. castVote(prop1, FOR) - counts 100 power again
//    (total: 200 instead of 100, but only one storage slot used)
```

**Real Attack Vector:**

```solidity
// Through delegated voting or contract-based calls
function exploit() external {
    // Call 1: Vote FOR
    agentDAO.castVote(proposalId, 1);  // +100 power for FOR

    // Call 2: Change mind, vote AGAINST (no check prevents this)
    agentDAO.castVote(proposalId, 0);  // +100 power for AGAINST

    // Net result:
    // - FOR: 100 (overwritten)
    // - AGAINST: 100 (new)
    // But voter shouldn't be able to vote twice
}
```

**Impact:**
- **HIGH**: Vote manipulation through duplicate voting
- Affects proposal outcome accuracy
- Can flip close proposals

**Recommended Fix:**

```solidity
mapping(uint256 proposalId => mapping(address => bool)) private hasVoted;

function castVote(uint256 proposalId, uint8 support) external {
    require(!hasVoted[proposalId][msg.sender], "Already voted");

    uint256 votingPower = getVotingPower(msg.sender, block.number - 1);
    votes[proposalId][msg.sender] = votingPower;
    hasVoted[proposalId][msg.sender] = true;
    proposal.voteCounts[support] += votingPower;
}
```

---

#### H4: Insufficient Event Logging for Governance Transparency

**Location:** Missing from entire AgentDAO contract

**Issue:** No event emissions for critical governance actions:

```solidity
// Current implementation - NO events
function createProposal(...) public returns (uint256) {
    // Creates proposal but no log
}

function castVote(...) external {
    // Casts vote but no log
}

function executeProposal(uint256 proposalId) external {
    // Executes but no log
}
```

**Impact:**
- **HIGH (Operational)**: Off-chain monitoring impossible
- Cannot detect governance attacks in real-time
- Audit trail missing for compliance
- Block explorers cannot display governance events

**Recommended Fix:**

```solidity
event ProposalCreated(
    uint256 indexed proposalId,
    address indexed proposer,
    string description,
    uint256 startBlock,
    uint256 endBlock
);

event VoteCast(
    uint256 indexed proposalId,
    address indexed voter,
    uint256 votingPower,
    uint8 support
);

event ProposalExecuted(uint256 indexed proposalId);

// Emit in functions:
emit ProposalCreated(proposalId, msg.sender, description, startBlock, endBlock);
emit VoteCast(proposalId, msg.sender, votingPower, support);
emit ProposalExecuted(proposalId);
```

---

#### H5: Reputation Oracle Manipulation via Controlled Feed

**Location:** `AgentDAO.sol` line 159 (reputation read)

**Issue:** AgentDAO trusts ReputationOracle without access control validation:

```solidity
function getVotingPower(address agent) external view returns (uint256) {
    uint256 stake = mtcToken.balanceOf(agent);
    // VULNERABLE: If ReputationOracle is compromised
    uint256 reputation = reputationOracle.getReputation(agent);

    return sqrt(stake) * reputation / 500;
}
```

**Scenario:** If ReputationOracle contract is upgradeability-enabled or has compromised admin:

1. Admin pushes malicious upgrade to ReputationOracle
2. Returns inflated reputation scores for attacker agents
3. Example: Agent with 1000 MTC stake returned as 5000 reputation (should be ~500)
4. Voting power: sqrt(1000) × 5000 / 500 = 31 × 10 = 310 (should be 3.1)

**Impact:**
- **HIGH**: Voting power manipulation
- Depends on ReputationOracle security posture
- **Mitigation requirement**: ReputationOracle must be non-upgradeable

---

### MEDIUM SEVERITY

#### M1: Missing Quorum Validation Edge Case

**Issue:** Quorum check doesn't account for non-voting agents:

```solidity
function getProposalState(uint256 proposalId) external view returns (ProposalState) {
    Proposal storage p = proposals[proposalId];

    if (block.number <= p.endBlock) {
        return ProposalState.Active;
    }

    // Calculate total votes
    uint256 totalVotes = p.voteCounts[0] + p.voteCounts[1] + p.voteCounts[2];

    // VULNERABLE: Doesn't check against total eligible voters
    uint256 quorumVotes = (totalVotingPower * QUORUM_PERCENTAGE) / 100;

    if (totalVotes < quorumVotes) {
        return ProposalState.Failed;
    }

    // Determine success by simple majority
    if (p.voteCounts[0] > totalVotes / 2) {
        return ProposalState.Succeeded;
    } else {
        return ProposalState.Failed;
    }
}
```

**Impact:** Proposals with very low participation (~1% attendance) can pass if they happen to get 50%+ of that 1%.

**Fix:** Track total eligible voting power at proposal creation block, compare against that.

---

#### M2: Reentrancy in ReputationOracle Calls

**Issue:** ReputationOracle.getReputation() called without re-entrancy guard in voting:

```solidity
function getVotingPower(address agent) external view returns (uint256) {
    // If ReputationOracle uses view reentrancy, this could be exploited
    uint256 reputation = reputationOracle.getReputation(agent);
    // ...
}
```

**Risk:** If ReputationOracle is malicious and uses view reentrancy attack, could influence voting power mid-execution.

**Fix:** Add non-reentrant guard and validate ReputationOracle return values.

---

#### M3: No Proposal Description Validation

**Issue:** Proposals accept arbitrary description strings with no sanitization:

```solidity
function createProposal(..., string memory description) public returns (uint256) {
    // No validation on description length, content
    // Could store extremely large strings
}
```

**Risk:** Denial of service through spam proposals with massive descriptions.

**Fix:** Add MAX_DESCRIPTION_LENGTH constant and validation.

---

#### M4: Missing Proposal Type Enumeration

**Issue:** No way to categorize proposals (parameter change vs treasury vs upgrade):

```solidity
struct Proposal {
    // No proposal type field
    // Makes off-chain validation impossible
}
```

**Fix:** Add proposalType enum and validation.

---

### LOW SEVERITY

#### L1: Integer Overflow Risk in Reputation Multiplication

```solidity
// Low risk (Solidity 0.8+ has overflow protection) but worth noting
return sqrt(stake) * reputation / 500;
// If reputation = type(uint256).max, multiplication could overflow
```

**Fix:** Add SafeMath or check reputation bounds at oracle.

---

#### L2: Magic Numbers Without Constants

```solidity
return sqrt(stake) * reputation / 500;  // Why 500?
```

**Fix:** Define `constant REPUTATION_DIVISOR = 500` with comment explaining.

---

#### L3: Missing Proposal Index Out of Bounds Check

```solidity
function getProposal(uint256 proposalId) external view returns (Proposal memory) {
    return proposals[proposalId];  // Returns empty if doesn't exist
}
```

**Fix:** Add `require(proposalId < proposalCount)` or revert on invalid ID.

---

### INFORMATIONAL

#### I1: Optimization: Batch Vote Tallying

Current implementation increments voteCounts for each vote. Consider:
- Batch tally at proposal end block
- Reduce gas costs for proposals with thousands of votes

---

#### I2: Documentation Gap

Missing natspec comments on critical functions:
- getVotingPower()
- castVote()
- executeProposal()

---

## Security Scorecard

| Category | Score | Notes |
|----------|-------|-------|
| Voting Mechanism | 4/10 | Flash loan + precision issues critical |
| Time-Lock Safety | 3/10 | Execution bypass possible |
| Parameter Management | 5/10 | Recursive governance risk |
| Event Logging | 2/10 | Complete absence |
| Reentrancy Safety | 6/10 | Partial guards needed |
| Access Control | 7/10 | onlyDAO enforced correctly |
| **Overall** | **4.3/10** | **MAJOR REWORK REQUIRED** |

---

## Remediation Timeline

**CRITICAL (Immediate - Before Testnet v0.4):**
- [ ] Fix quadratic voting precision (C1)
- [ ] Implement flash loan protection (C2)
- [ ] Fix time-lock bypass (C3)

**HIGH (Before Mainnet):**
- [ ] Governance parameter bounds (H1)
- [ ] Threshold manipulation prevention (H2)
- [ ] Vote double-counting fix (H3)
- [ ] Add event logging (H4)
- [ ] ReputationOracle access control audit (H5)

**MEDIUM (Before Mainnet):**
- [ ] Quorum validation (M1)
- [ ] Reentrancy guards (M2-M3)
- [ ] Proposal type enumeration (M4)

**LOW (Polish):**
- [ ] Remove magic numbers
- [ ] Add natspec documentation
- [ ] Gas optimization review

---

## Testing Recommendations

**Unit Tests:**
```solidity
test_QuadraticVotingPrecision()
test_FlashLoanVoting()
test_ProposalTimeLockBypass()
test_GovernanceParameterRecursion()
test_LargeStakeHolderMonopoly()
test_VoteDoubleCountingAcrossBlocks()
```

**Integration Tests:**
- Multi-agent governance scenarios
- Proposal execution with treasury interactions
- DAO upgrade proposals (if applicable)

**Fuzzing:**
- fuzz_castVote() with random voting powers
- fuzz_executeProposal() with random actions
- fuzz_governanceParameters() with extreme values

---

## Conclusion

The AgentDAO contract is the governance backbone of Meritium Phase 4. The identified vulnerabilities—particularly C1-C3—represent critical risks to governance integrity and treasury safety. The contract requires substantial hardening before mainnet deployment, with emphasis on:

1. **Voting mechanism security** (flash loan protection, precision handling)
2. **Time-lock enforcement** (proposal execution atomicity)
3. **Governance parameter constraints** (preventing recursive modification)
4. **Observability** (event logging for transparency)

Estimated remediation effort: **80-120 development hours** including testing and audit round 2.

**Recommendation:** **DO NOT DEPLOY** AgentDAO to mainnet in current state. Testnet v0.4 should include all CRITICAL and HIGH fixes with comprehensive test coverage.

---

**Audit Conducted By:** Meritium Phase 4 Security Team
**Next Review:** Post-remediation security audit (planned for April 2026)
