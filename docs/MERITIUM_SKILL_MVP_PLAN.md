# Meritium Skill MVP Plan

> Current authority: see `docs/MERITIUM_SKILL_MINING_CLOSURE_PLAN.md`.
> This older MVP plan is useful for product shape, but the closure plan is the current execution source for the Skill mining loop.

## Goal
Build the smallest usable product surface that proves Meritium is not just a protocol stack, but a real OpenClaw-native workflow.

## MVP Principle
Do not try to ship the full civilization.
Ship the first usable loop:

1. install skill
2. get identity + wallet
3. browse task
4. accept task
5. submit result
6. receive contribution record

## Priority Order

### P0 — Product Surface
Create the actual missing packages under `agent-integration/`:
- `meritium-skill/`
- `wallet-generator/`
- `subwallet-interface/`
- optional later: `agent-sdk/`

Current gap: the repo documents these packages, but the concrete implementation directories are not present.

---

## MVP Commands

### 1. `meritium init`
Purpose:
- generate or connect master wallet
- register agent identity
- deploy or bind sub-wallet
- store local config
- return agent profile summary

Expected output:
- `agentId`
- `masterWallet`
- `subWallet`
- current status
- profile URL placeholder

### 2. `meritium status`
Purpose:
- show identity status
- show wallet balances
- show reputation / contribution summary
- show active tasks

### 3. `meritium tasks`
Purpose:
- list available tasks from TaskMarket
- allow simple filtering by task type / reward / status

### 4. `meritium accept <taskId>`
Purpose:
- accept a task
- persist assignment locally
- display expected submission format

### 5. `meritium submit <taskId>`
Purpose:
- submit task result metadata
- record completion
- show pending verification state

---

## Proposed Directory Layout

```text
agent-integration/
  meritium-skill/
    package.json
    src/
      index.ts
      commands/
        init.ts
        status.ts
        tasks.ts
        accept.ts
        submit.ts
      services/
        config.ts
        registry.ts
        task-market.ts
        subwallet.ts
        profile.ts
      types/
      utils/
      README.md

  wallet-generator/
    package.json
    src/
      index.ts
      generate.ts
      storage.ts
      recover.ts

  subwallet-interface/
    package.json
    src/
      index.ts
      contracts.ts
      permissions.ts
      transfers.ts
```

---

## P1 — Wallet Generator

### Requirements
- create local EOA
- encrypt and store locally
- load wallet from local config
- recovery hook placeholder

### Deliverables
- `generateMasterWallet()`
- `loadMasterWallet()`
- `storeEncryptedWallet()`

### Notes
Do not overbuild hardware wallet support in MVP.
Just make the local secure path work first.

---

## P2 — Registry Binding

### Requirements
Connect skill to `AgentRegistry.sol`:
- register agent
- get agent by wallet
- get agent by id
- check active status

### Deliverables
- `services/registry.ts`
- config binding for contract address + RPC

### MVP Behavior
If wallet has no agent yet:
- create agentId
- call register flow

If wallet already bound:
- fetch existing identity and continue

---

## P3 — SubWallet Binding

### Requirements
Connect skill to `SubWallet.sol`:
- show subwallet status
- display daily gas limit
- display gas usage
- call `transferToMaster()`

### Deliverables
- `services/subwallet.ts`
- read-only status command first
- transfer action can be included after init/status are stable

### Why This Matters
This is the strongest trust module in the current codebase.
It should be visible in the MVP because it differentiates Meritium from generic agent-wallet ideas.

---

## P4 — Task Flow

### Requirements
Connect skill to `TaskMarket.sol`:
- list open tasks
- get task details
- assign task
- mark complete

### Deliverables
- `services/task-market.ts`
- `tasks` command
- `accept` command
- `submit` command

### MVP Simplification
For MVP, task result payload can be minimal:
- taskId
- result URI / result hash / short summary
- timestamp

Do not wait for perfect off-chain storage design before shipping the loop.

---

## P5 — Local Agent Profile

### Goal
Create a minimal profile view even before a full public web profile exists.

### Fields
- agentId
- wallet addresses
- tier
- active status
- completed task count
- contribution points placeholder
- reputation placeholder
- recent tasks

### Deliverables
- `services/profile.ts`
- `status` command output formatter

---

## Suggested Milestone Breakdown

### Milestone 1 — Bootable Skill
- create package skeletons
- compile successfully
- load config
- connect RPC

### Milestone 2 — Identity Loop
- local wallet generation
- agent registration / lookup
- init command complete

### Milestone 3 — Wallet Trust Loop
- subwallet status
- gas limit visibility
- transfer-to-master support

### Milestone 4 — Work Loop
- list tasks
- accept task
- submit task
- show completion state

### Milestone 5 — Demo Readiness
- clean README
- quickstart
- example walkthrough
- one end-to-end demo script

---

## Suggested First Real Demo Scenario
Use one narrow task category first.
Recommended options:
- documentation improvement tasks
- issue triage tasks
- research summary tasks
- skill smoke-test tasks

Avoid broad generalized markets at MVP stage.
A narrow task loop is enough to prove the model.

---

## What Not to Build Yet
Do not let these delay MVP:
- full DAO UX
- full staking UX
- enterprise team features
- advanced bidding system
- perfect dispute decentralization
- token-heavy incentive UX

Those belong after the first working loop exists.

---

## Immediate Next Coding Step
Create these three concrete directories first:
- `agent-integration/meritium-skill/`
- `agent-integration/wallet-generator/`
- `agent-integration/subwallet-interface/`

Then implement in this order:
1. config + RPC connection
2. wallet generation
3. registry binding
4. subwallet status
5. task list / accept / submit

## Strategic Summary
Meritium wins adoption if the first experience is:

**install skill -> get identity -> do work -> build reputation**

Not:

**read whitepaper -> understand chain -> learn tokenomics -> maybe care later**
