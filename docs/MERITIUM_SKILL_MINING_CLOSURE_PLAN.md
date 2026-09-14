# Meritium Skill Mining Closure Plan

Last updated: 2026-06-12

## Current Truth

Meritium can run blocks and produce protocol rewards, but the user-facing "AI Agent mines through Skills" loop is not closed yet.

Current chain reward mode is still node-side/static reward plumbing. The missing product loop is:

```text
install/use Meritium Skill
  -> create or load Agent identity
  -> browse open work
  -> Agent accepts task
  -> Agent submits result proof
  -> verifier scores work
  -> PoAW reward source records pending reward
  -> node emits Meritium system reward transaction
  -> Agent receives MTC on chain
```

## MVP Rule

Ship the smallest auditable loop first. Do not wait for the full decentralized verifier network, perfect off-chain storage, or DAO-grade work market UX.

The MVP can use:
- existing `packages/skill` as the Skill surface
- `TaskMarket` as the work source
- centralized verifier for the first loop
- result hash or URI as proof metadata
- a simple pending reward bridge before full event indexing

## Workstreams

| ID | Workstream | Current Status | What Must Change | Acceptance Criteria |
|---|---|---:|---|---|
| SMC-01 | Skill client flow | Partial | SDK/Skill call `acceptTask` and `submitTaskResult`; dev-RPC smoke passed through reusable script | A local Skill command can list, accept, and submit a task against a dev RPC |
| SMC-02 | Wallet and Agent identity | Partial | Confirm init/load flow binds wallet to `AgentRegistry` and persists `agentId` | `meritium init/status` shows wallet, agentId, and active state |
| SMC-03 | Agent self-accept | Done | Added `acceptTask(taskId, agentId)` so an Agent can claim open work without creator approval | Registered Agent master wallet can claim an open task; unrelated wallet cannot |
| SMC-04 | Result submission metadata | Done | Added result hash/URI storage and `submitTaskResult` | Task completion stores auditable result metadata retrievable by RPC |
| SMC-05 | Verification loop | Done | Centralized verifier emits a reward signal containing submitted metadata and settlement inputs | Verified task records quality score, final settlement state, and `TaskRewardSignal` |
| SMC-06 | PoAW pending reward source | Done | Added deterministic `TaskRewardSignal -> PendingRewardBatch` bridge | Node reward oracle can consume taskId, agentId, quality, timestamps, and base reward |
| SMC-07 | Reward oracle switch | Partial | Added block-scoped pending source, log decoder, RPC log provider, deterministic indexer tick, config gates, node setup pending-source wiring, and monad-node runtime indexing thread; Linux build/e2e reward proof still pending | Verified Skill task produces Meritium system reward tx for the Agent |
| SMC-08 | End-to-end demo | Partial | Added repeatable local bridge smoke from Skill task flow to node-side PoAW pending reward; still needs live Meritium balance proof | One command/demo proves `init -> task -> accept -> submit -> verify -> reward` |

## Execution Order

1. `SMC-03` + `SMC-04`: fix `TaskMarket` so the Skill has a real accept/submit target.
2. `SMC-01`: update `packages/skill` task commands and SDK expectations to use `acceptTask` and `submitTaskResult`.
3. `SMC-05`: keep verifier simple but make emitted data sufficient for reward accounting.
4. `SMC-06`: implement the pending reward bridge from verified task state into the node-side PoAW input.
5. `SMC-07`: switch runtime reward oracle behind a config flag, preserving static reward mode as fallback.
6. `SMC-08`: build an end-to-end local demo and mark the loop closed only when the Agent wallet receives MTC.

## Immediate Task

`SMC-03` and `SMC-04` are complete as of 2026-06-12.

Contract-level changes:
- keep existing `assignTask` and `completeTask` for backward compatibility
- add `acceptTask(bytes32 taskId, bytes32 agentId)` for Agent self-claim
- add `submitTaskResult(bytes32 taskId, bytes32 resultHash, string calldata resultURI)`
- add result metadata storage and `getTaskResult(bytes32 taskId)`
- emit a result-submission event that downstream reward indexing can consume

Security checks:
- only the registered Agent master wallet can self-accept for its `agentId`
- only the assigned Agent master wallet can submit results
- submitted result must include at least a non-zero hash or non-empty URI
- task deadline and status checks remain unchanged

Verification:
- `forge test --offline` in `contracts/` passes: 277 tests, 0 failures
- new TaskMarket coverage includes Agent self-accept, non-Agent reject, result metadata storage, and empty result rejection
- `npm run build -w packages/sdk` passes after adding SDK task result APIs
- `npm run build -w packages/skill` and `npm test -w packages/skill` pass after switching Skill task commands to self-accept/result-submit
- `node scripts/skill-mining-smoke.mjs` against local Anvil passes and proves `registerAgent -> createTask -> getOpenTasks -> acceptTask -> submitTaskResult -> getTaskResult -> verifyTask`

`SMC-05` is complete as of 2026-06-12.

Verification-loop changes:
- added `TaskRewardSignal(taskId, agentId, baseReward, qualityScore, createdAt, completedAt, resultHash, resultURI)`
- `verifyTask` now emits reward-bridge-consumable data after quality scoring
- SDK exports `TaskResult` and `TaskRewardSignal`
- SDK `TaskModule` can subscribe to `onTaskRewardSignal(...)`
- local smoke asserts the emitted reward signal matches task state and submitted result metadata

Verification:
- `forge test --offline` in `contracts/` passes: 277 tests, 0 failures
- `npm run build -w packages/sdk` passes
- `npm run build -w packages/skill` passes
- `npm test -w packages/skill` passes
- `node scripts/skill-mining-smoke.mjs` against local Anvil passes and proves `registerAgent -> createTask -> getOpenTasks -> acceptTask -> submitTaskResult -> getTaskResult -> verifyTask -> TaskRewardSignal`

`SMC-06` is complete as of 2026-06-12.

Pending-reward bridge changes:
- added Rust `TaskRewardSignal` event-shape struct
- added `TaskRewardSignalContext` for deterministic MVP defaults not emitted by `TaskMarket`
- added validation errors for invalid quality score, zero reward, oversized reward, invalid timestamps, and zero expected time
- added `pending_reward_item_from_signal(...)`
- added `pending_reward_batch_from_signals(...)`
- proved `TaskRewardSignal -> PendingRewardBatch -> PoawAgentRewardOracle -> AgentRewardEntry`

Verification:
- `cargo test --lib task_reward_signal` in `chain/meritium-node/` passes: 3 tests, 0 failures
- `MERITIUM_SYSTEM_SENDER_PRIV_KEY=0xb035...f8a7 cargo test --lib` in `chain/meritium-node/` passes: 42 tests, 0 failures

Next implementation target:
- `SMC-01`: add an OpenClaw/Skill command-level runner once the package module format is normalized for direct Node execution
- `SMC-07`: verify the runtime indexer hook on Linux x86_64/buildx and prove a real Skill task reward appears as Agent MTC balance

`SMC-07` is partial as of 2026-06-12.

Reward-oracle switch changes:
- added `SharedPendingRewardBatch` so an event indexer can update pending rewards without mutating the oracle trait object
- added `SharedPoawAgentRewardOracle`, which snapshots the shared pending source at block proposal time
- extended `MeritiumOracleBundle` with `pending_rewards: Option<SharedPendingRewardBatch>`
- extended `MeritiumBundleInputs` with `pending_reward_source`
- `build_oracle_bundle(...)` now switches to PoAW scoring when `rewards_enabled=true` and `pending_reward_source` is provided
- pending rewards are block-scoped via `set_for_block(seq_num, batch)`, so the same batch does not repeat across every block
- reads for the same block are repeatable; old batches can be removed with `prune_before(seq_num)`
- added pure ABI log decoding for `TaskRewardSignal` (`topic0` + indexed task/agent + data head)
- added `ingest_task_reward_signal_logs_for_block(...)` to convert fetched logs into a block-scoped pending source
- added `TaskRewardSignalLogProvider` and owned log DTOs so runtime code can plug in RPC/event-log fetching without putting I/O inside the reward oracle
- added `TaskRewardSignalRpcLogProvider`, which builds `eth_getLogs` requests for one source block and parses JSON-RPC log responses into `TaskRewardSignalOwnedLog`
- added `eth_blockNumber` request/parse support to the RPC provider so runtime indexing can advance from the chain head
- added `index_task_reward_signal_logs_for_block(...)`, which fetches source-block logs, indexes them into a chosen reward block, and optionally prunes old pending batches by safe height
- added `TaskRewardSignalIndexPolicy` so production runtime can derive deterministic `source_block -> reward_block` delay and prune height without ad-hoc block arithmetic
- added `TaskRewardSignalIndexer`, a reusable tick component that indexes each source block exactly once up to a latest source block and writes rewards into future reward blocks
- added `[meritium]` config gates for `task_market_address`, `reward_signal_rpc_url`, `reward_signal_delay_blocks`, and `reward_signal_prune_depth_blocks`
- `monad-node` setup now creates a shared pending reward source when reward-signal indexing is explicitly configured, preserving static/system-call-aligned rewards otherwise
- `monad-node` now starts a `meritium-reward-signal-indexer` background thread when reward-signal indexing is configured
- the runtime indexer polls the configured RPC, applies the deterministic source/reward block delay, writes pending rewards into future reward blocks, and logs indexed/pending counts
- the runtime indexer persists `next_source_block` to `meritium-reward-signal-indexer.cursor` next to the ledger path after successful ticks
- when a cursor exists, the runtime indexer resumes from it so offline/restart gaps can be backfilled without replaying already-indexed source blocks
- when no cursor exists or the cursor is invalid, the runtime indexer starts at `latest_source_block + 1` and writes a fresh cursor, preserving the no-duplicate-reward safety default
- default production config still preserves existing static/system-call-aligned reward behavior when no pending source is provided

Verification:
- `cargo test --lib factory_uses_poaw_pending_source_when_provided` in `chain/meritium-node/` passes: 1 test, 0 failures
- `cargo test --lib poaw_pending_source_is_block_scoped_and_repeatable` in `chain/meritium-node/` passes: 1 test, 0 failures
- `cargo test --lib task_reward_signal_log` in `chain/meritium-node/` passes: 2 tests, 0 failures
- `cargo test --lib task_reward_signal_logs_ingest_into_block_scoped_source` in `chain/meritium-node/` passes: 1 test, 0 failures
- `cargo test --lib task_reward_signal_log_provider_indexes_reward_block_and_prunes_old_batches` in `chain/meritium-node/` passes: 1 test, 0 failures
- `cargo test --lib task_reward_signal_rpc_provider` in `chain/meritium-node/` passes: 3 tests, 0 failures
- `cargo test --lib task_reward_signal_index_policy_derives_source_reward_and_prune_blocks` in `chain/meritium-node/` passes: 1 test, 0 failures
- `cargo test --lib task_reward_signal_indexer_ticks_source_blocks_once` in `chain/meritium-node/` passes: 1 test, 0 failures
- `cargo test --lib task_reward_signal_cursor_file` in `chain/meritium-node/` passes: 2 tests, 0 failures
- `MERITIUM_SYSTEM_SENDER_PRIV_KEY=0xb035...f8a7 cargo test --lib` in `chain/meritium-node/` passes: 55 tests, 0 failures
- `cargo test -p monad-node-config --lib` in `monad-fork/monad-bft/` passes: 17 tests, 0 failures
- `MERITIUM_SYSTEM_SENDER_PRIV_KEY=0xb035...f8a7 cargo check -p monad-node` reaches known macOS Linux-only dependency failures (`memfd`, `eventfd`, `io_uring`, `TCP_CORK`) and does not expose Meritium field errors before that point
- `cargo check -p monad-node --target x86_64-unknown-linux-gnu` cannot complete on this Apple Silicon host without a Linux x86_64 sysroot/toolchain (`openssl-sys` cannot find target OpenSSL; `secp256k1-sys` cannot find `x86_64-linux-gnu-gcc`)
- `cargo tree -p monad-node -i alloy-primitives --depth 1` confirms `monad-node` now directly declares `alloy-primitives` for runtime TaskMarket address parsing
- remote Linux x86_64 `buildx-build.sh rust smc07-runtime-indexer` on `47.239.143.161` reached Cargo compilation, passed `meritium-node` and `monad-node-config`, then spent an extended period in Monad C++ execution native build (`monad-cxx`/`cc1plus`); full `monad-node` completion was not proven before the foreground SSH was terminated to avoid further pressure on the shared host
- 2026-06-13 update: `47.239.143.161` has expired and is no longer an available build target; do not spend more time debugging SSH/banner timeouts on this host
- 2026-06-13 constraint: only one server remains available, so treat it as production/runtime capacity and do not run heavy buildx/monad C++ builds there

Remaining SMC-07 work:
- provision a replacement native x86_64 Linux build target, or use the project buildx path, then verify that `monad-node` compiles with the runtime indexer hook
- prove the persisted cursor path under a live stop/start recovery drill once a Linux `monad-node` build is available
- connect `prune_before(seq_num)` to finalization/safe-height if the fixed source-block retention window is not sufficient for production

`SMC-08` is partial as of 2026-06-13.

Local bridge demo changes:
- `scripts/skill-mining-smoke.mjs` now exports `formatRewardSignalLog(...)` and includes raw JSON-RPC log fields for the emitted `TaskRewardSignal`
- `scripts/skill-mining-smoke.test.mjs` locks the raw log output shape expected by the node-side indexer
- `chain/meritium-node/examples/task_reward_signal_bridge.rs` reads a smoke JSON file, decodes the real Solidity `TaskRewardSignal` log, ingests it into a block-scoped pending reward source, and runs `SharedPoawAgentRewardOracle`
- `scripts/skill-mining-bridge-smoke.sh` runs the local loop in one command: temporary Anvil -> `skill-mining-smoke.mjs` -> Rust bridge example

Verification:
- `node --test scripts/skill-mining-smoke.test.mjs` passes: 1 test, 0 failures
- `MERITIUM_SYSTEM_SENDER_PRIV_KEY=0xb035...f8a7 cargo check --example task_reward_signal_bridge` in `chain/meritium-node/` passes
- `./scripts/skill-mining-bridge-smoke.sh` passes and outputs `ok=true`, `pendingCount=1`, `sourceBlock=8`, `rewardBlock=10`, `poawScore=95`, `rewardAmount=1140000000000000000`

Remaining SMC-08 work:
- replace the temporary Anvil contract-only chain with a live Meritium node/RPC once Linux `monad-node` build is proven
- prove Agent wallet MTC balance increases on the running Meritium chain after the indexed reward block
- include stop/start recovery in the same demo so the persisted cursor is exercised against real blocks

## Not Closed Until

The loop is not considered complete until all of these are true:
- Skill can perform the flow without manually calling contracts
- Task result metadata is on chain or retrievable from on-chain pointer
- verification produces reward input data
- `PoawAgentRewardOracle` is fed by real task data, not static startup entries
- Agent reward is visible as an MTC balance increase on the running chain
