# P1-02 Permissions & Mainnet Configuration Matrix (Working Draft)

- **Date**: 2026-11-14 (updated; prior draft 2026-11-13)
- **Status**: Draft based on repository inspection of `contracts/src/*.sol` and `contracts/script/MainnetDeploy.s.sol`; **must be verified** against final ABIs/bytecode, deployed addresses, and governance decisions before mainnet.
- **Goal**: Enumerate privileged roles/actions, ownership/authorization flows, pause/upgrade/timelock controls, and post-deploy verification checks.

## 1. Deployment-time authority flow (observed)

From `contracts/script/MainnetDeploy.s.sol` (inspection, partial):
- Required env: `MULTISIG_OWNER`, `EMERGENCY_ADMIN`, `VERIFIER`, `PRIVATE_KEY` (deployer)
- Deploy order (observed): `AgentRegistry` → `MTCToken(AgentRegistry)` → `ReputationOracle(AgentRegistry)` → `TaskMarket(AgentRegistry)` → `SlashManager(AgentRegistry,ReputationOracle)` → `AgentDAO(AgentRegistry,ReputationOracle)` → `SubWalletFactory`
- Wiring/authorizations (observed): `ReputationOracle.addAuthorizedCaller(TaskMarket|SlashManager)`, `SlashManager.addSlasher(MULTISIG_OWNER|EMERGENCY_ADMIN)`
- Timelock (observed): `TIMELOCK_DURATION = 72 hours`, proposers/executors `[MULTISIG_OWNER]` in constructor args as read; ownership transfers to timelock for `AgentRegistry`, `ReputationOracle`, `TaskMarket`, `SlashManager` (verify full script tail and all contracts)
- **Caveat**: script comments and end-to-end post-deploy state must be revalidated against current source and executed deployment artifacts; no proxy assumptions unless explicitly confirmed.

## 2. Contract permission matrix (observed from source)

| Contract | Access control primitives (observed) | Privileged actions (non-exhaustive, observed) | Intended holder / flow (draft) | Timelock/multisig | Pause/emergency | Verification notes |
|---|---|---|---|---|---|---|
| **AgentRegistry** | `Ownable`, `Pausable`, `ReentrancyGuard`, `_slashers` mapping, `onlySlasher` (`_slashers[msg.sender] || owner`) | `setSlasher`, `pause/unpause`, `forceDeactivateAgent`, owner-only admin paths; user ops gated by `whenNotPaused` (register/deactivate/upgrade) | Owner → timelock (per script intent); slashers authorized separately | Owner ops via timelock if transferred | `pause/unpause` (owner) | Verify all owner/slasher-gated functions and events; confirm slasher set post-deploy |
| **TaskMarket** | `Ownable`, `Pausable`, `ReentrancyGuard`, `verifier` address | `setVerifier`, `pause/unpause`, `withdraw` (owner-gated, per source), dispute/verification paths involving `verifier` and/or owner; `getOpenTasks` etc. views | Owner → timelock (intent); verifier set to authorized address | Owner ops via timelock if transferred | `pause/unpause` (owner) | Verify exact withdraw/dispute authorization conditions and ETH custody behavior |
| **ReputationOracle** | `Ownable`, `Pausable`, `_authorizedCallers`, `onlyAuthorized` (`authorized || owner`) | `add/removeAuthorizedCaller`, owner-only config paths, reputation updates restricted to authorized callers; `pause/unpause` | Owner → timelock (intent); TaskMarket & SlashManager authorized callers | Owner ops via timelock if transferred | `pause/unpause` (owner) | Confirm caller set post-deploy and no unintended update paths |
| **SlashManager** | `Ownable`, `Pausable`, `ReentrancyGuard`, `_slashers`, `onlySlasher` (`_slashers[msg.sender] || owner`) | `addSlasher/removeSlasher`, `withdrawSlashPool`, `pause/unpause`, slashing execution by authorized slashers; tracks bans/slash history/pool | Owner → timelock (intent); slashers include `MULTISIG_OWNER`, `EMERGENCY_ADMIN` (per script intent) | Owner ops via timelock if transferred | `pause/unpause` (owner); slashing is high-impact privileged path | Critical: confirm slash authorization, pool withdrawal, and emergency controls; verify integration with Registry/Oracle |
| **AgentDAO** | `Ownable`, `Pausable`, proposal/voting/queue/execute/cancel with timelock semantics (72h constant referenced in interfaces/comments) | `queue/execute/cancel` subject to proposal state/timelock rules, `setQuorumVotes`, `pause/unpause`; execution flow must be validated against implementation | Governance/timelock-controlled per design; owner role scope to be confirmed | DAO timelock (72h) for queued execution (design) | `pause/unpause` (owner) | Verify proposer thresholds, voting power source, call execution targets/permissions, cancel rights |
| **MTCToken** | `Ownable`, `Pausable`, `ReentrancyGuard`, `AgentRegistry` ref, minter authorization (`_minters`), epoch/emission tracking | `mintReward` restricted to authorized minters, `addMinter/removeMinter`, burn paths, epoch/emission config (`setEpochLength` etc. as observed), owner admin ops | Ownership/admin path must be confirmed from full contract and deploy script; minters must align with protocol/system design | TBD (owner transfer?) | Pausable (confirm scope) | **Critical**: ensure no unauthorized mint paths; align with chain-level/system-tx emission model and manifest economics |
| **SubWallet** | `onlyOperator`, `onlyMaster`, `onlyMasterOrOperator`, whitelist, daily gas limit, `ReentrancyGuard` | `transferToMaster` (operator, constrained), `payGas`/whitelisted targets & limits, `setDailyGasLimit`, whitelist mgmt, `emergencyWithdraw` (master) | Per-user master/operator model; no global timelock | N/A (user contract) | `emergencyWithdraw` (master) | Verify immutable master/target constraints vs implementation and factory deployment params |
| **SubWalletFactory** | No explicit Ownable observed in scan; factory registry/create/getters | `createSubWallet` and view lookups | Deployer/factory as implemented | N/A | N/A | Confirm creation controls, determinism/uniqueness, and upgradeability (expected none) |
| **ValidatorRegistry** | `ReentrancyGuard`, `onlySlashManager` | Validator stake/exit lifecycle, `onlySlashManager`-gated slashing-related actions (verify exact funcs), epoch/validator set views | `slashManager` dependency binding critical | N/A (contract-level) | N/A | Verify registration/exit/slash semantics align with chain config and C4/M-06 validation scope |
| **ProtocolFund** | Member-only multisig (2-of-3), 48h internal timelock, `ReentrancyGuard` | `approve` (starts timelock at threshold), `execute` after timelock, `cancel` per rules, member checks | Members per deployment/config (e.g. founders/community as configured) | 48h contract-level timelock + threshold approvals | No admin backdoor by design (verify) | Confirm member addresses/threshold on-chain match approved config; audit proposal execution targets/value controls |

## 3. Mainnet configuration checklist (pre/post-deploy)

- [ ] **Identities**: finalize and separate `MULTISIG_OWNER`, `EMERGENCY_ADMIN`, `VERIFIER` (hardware-backed keys, documented custody)
- [ ] **Timelocks**: confirm AgentDAO 72h and ProtocolFund 48h parameters/behavior; confirm OpenZeppelin TimelockController config if used by deploy flow
- [ ] **Ownership transfers**: verify every Ownable contract’s final owner on-chain (EOA vs timelock vs multisig) matches intended matrix
- [ ] **Authorizations**: verify `_authorizedCallers`, `_slashers`, minters, verifier addresses on-chain
- [ ] **Pause runbook**: who can pause/unpause each contract, under what conditions, and recovery procedure
- [ ] **Economic/issuance controls**: confirm MTCToken mint authority cannot bypass protocol rules; reconcile with system-tx/manifest
- [ ] **Deployment evidence**: record tx hashes, addresses, constructor args, and verification in **verified** evidence (not local-suspected broadcasts) per `deployment-evidence-spec.md`

## 4. Post-deploy verification commands (examples)

- Owners/roles: `cast call <addr> "owner()(address)" --rpc-url <rpc>`; query `isAuthorizedCaller`, `isSlasher`, `isMinter`, `verifier`, DAO/timelock state as applicable
- ProtocolFund: `getBalance`, member checks, proposal state/timelock readiness
- Cross-check results against this matrix, `deploy/config/founders.json`, `deploy/protocol/protocol-manifest.v1.json` (where applicable), and release metadata

## 5. Gaps to close (P1-02)

- [ ] Enumerate **all** external/public privileged functions per contract (ABI-driven) and map to role
- [ ] Resolve script/implementation nuances (full deploy tail, any proxy/admin patterns, token admin/ownership final state)
- [ ] Add machine-checkable assertions (Foundry script or cast checks) for release/deploy gates
- [ ] External review of privileged/emergency paths before mainnet (P1-08 linkage)

*Evidence basis: static source scan on 2026-11-14; function lists above are indicative, not exhaustive.*
