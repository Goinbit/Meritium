#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT_DIR"

pass_count=0
fail_count=0

pass() {
  pass_count=$((pass_count + 1))
  printf '[PASS] %s\n' "$1"
}

fail() {
  fail_count=$((fail_count + 1))
  printf '[FAIL] %s\n' "$1"
}

# rg is used for source-content checks; without it those checks inspect
# nothing and the gate would report a clean run.
for _cmd in rg; do
  command -v "$_cmd" >/dev/null 2>&1 || {
    printf '[FAIL] Missing required command: %s\n' "$_cmd" >&2
    exit 1
  }
done

check_no_match() {
  local label="$1"
  local pattern="$2"
  shift 2
  if rg -n "$pattern" --glob '!deploy/scripts/check-mainnet-blockers.sh' "$@" >/tmp/meritium-blocker-check.out 2>/dev/null; then
    fail "$label"
    sed -n '1,20p' /tmp/meritium-blocker-check.out
  else
    pass "$label"
  fi
}

check_has_match() {
  local label="$1"
  local pattern="$2"
  shift 2
  if rg -n "$pattern" "$@" >/tmp/meritium-blocker-check.out 2>/dev/null; then
    pass "$label"
  else
    fail "$label"
  fi
}

# 1) No production hardcoded system sender key path.
check_no_match \
  "No hardcoded production system sender key constants" \
  "DEV_FALLBACK_SYSTEM_SENDER_PRIV_KEY|const SYSTEM_SENDER_PRIV_KEY" \
  monad-fork/monad-bft/monad-system-calls/src

# 2) Meritium mainnet/testnet must not keep the epoch_length workaround.
# (Devnet/local configs may differ; this gate targets public network configs.)
if python3 - "$ROOT_DIR" <<'PY'
import pathlib, re, sys
root = pathlib.Path(sys.argv[1])
path = root / 'monad-fork/monad-bft/monad-chain-config/src/lib.rs'
text = path.read_text()
bad = []
for name in ('MERITIUM_MAINNET_CHAIN_CONFIG', 'MERITIUM_TESTNET_CHAIN_CONFIG'):
    m = re.search(rf'const\s+{name}\s*:[^=]*=\s*MonadChainConfig\s*\{{(.*?)\n\}};', text, re.S)
    if not m:
        bad.append(f'{name}:not_found')
        continue
    if re.search(r'epoch_length:\s*SeqNum\(1_000_000\)', m.group(1)):
        bad.append(f'{name}:epoch_length_1000000')
if bad:
    print('\n'.join(bad))
    sys.exit(1)
sys.exit(0)
PY
then
  pass "Meritium mainnet/testnet configs have no epoch_length=1_000_000 workaround"
else
  fail "M-06: Meritium mainnet/testnet configs have no epoch_length=1_000_000 workaround"
  python3 - "$ROOT_DIR" <<'PY' 2>/dev/null || true
import pathlib, re, sys
root = pathlib.Path(sys.argv[1])
path = root / 'monad-fork/monad-bft/monad-chain-config/src/lib.rs'
text = path.read_text()
for name in ('MERITIUM_MAINNET_CHAIN_CONFIG', 'MERITIUM_TESTNET_CHAIN_CONFIG'):
    m = re.search(rf'const\s+{name}\s*:[^=]*=\s*MonadChainConfig\s*\{{(.*?)\n\}};', text, re.S)
    if not m:
        print(f'{name}: not found')
        continue
    if re.search(r'epoch_length:\s*SeqNum\(1_000_000\)', m.group(1)):
        print(f'{name}: still contains epoch_length=1_000_000')
PY
fi

# 3) VRF path should contain schnorrkel sign/verify usage.
check_has_match \
  "VRF implementation uses schnorrkel sign/verify path" \
  "vrf_sign|vrf_verify|use schnorrkel" \
  chain/poaw-engine/src/vrf.rs

# 4) Deployment scripts/config should not include restart reset at boot.
check_no_match \
  "No meritium-restart.sh reset in deploy scripts/config" \
  "meritium-restart\\.sh reset" \
  deploy/scripts deploy/config

# 5) M-01..M-07 status gate — asserted per blocker, not as a bare count.
#    A count-based gate ("7, or 6 with M-06 open") keeps passing while a ✅ is
#    simply left stale. On 2026-12-04 M-01 was closed: the pair was rotated, the
#    key no longer exists anywhere in this tree (the denylist stores the public
#    address), and our own histories were rewritten. The key is also public in
#    the upstream Category Labs repository, which is why no rewrite could ever
#    "remove" it — rotation, not rewriting, is the control. Expectations below
#    are the honest current state; flip an entry to 1 only when the corresponding
#    evidence exists.
blocker_expectations='M-01:1 M-02:1 M-03:1 M-04:1 M-05:1 M-06:0 M-07:1'
blocker_mismatch=""
for spec in $blocker_expectations; do
  id="${spec%%:*}"
  want="${spec##*:}"
  have=0
  if rg -q "^### ${id}\\..*RESOLVED" deploy/MAINNET_BLOCKERS.md; then
    have=1
  fi
  if [[ "$have" != "$want" ]]; then
    blocker_mismatch="${blocker_mismatch}${id}(have=${have} want=${want}) "
  fi
done
if [[ -z "${blocker_mismatch// /}" ]]; then
  pass "MAINNET_BLOCKERS M-01..M-07 status matches per-blocker expectations"
else
  fail "MAINNET_BLOCKERS M-01..M-07 status drift: ${blocker_mismatch}"
fi

# M-01 is closed, but the reason it could not be fixed by rewriting history has
# to stay on the record: the key is upstream-public. Without that sentence the
# next reader will "helpfully" try to purge the fork again.
check_has_match \
  "M-01 header marks the credential exposure resolved" \
  "^### M-01\\..*RESOLVED" \
  deploy/MAINNET_BLOCKERS.md

check_has_match \
  "M-01 records that the revoked key is public upstream, not a Meritium leak" \
  "Category Labs / Monad 上游开源仓库硬编码" \
  deploy/MAINNET_BLOCKERS.md

# 6) H-01 Monte Carlo guardrails should exist in poaw-engine.
check_has_match \
  "H-01 Monte Carlo defines exactly 10 adversarial strategies" \
  "H01_ATTACK_STRATEGY_COUNT:\\s*usize\\s*=\\s*10" \
  chain/poaw-engine/src/simulation.rs

check_has_match \
  "H-01 30% malicious resilience test exists" \
  "test_monte_carlo_resilience_at_30_percent_malicious" \
  chain/poaw-engine/src/simulation.rs

check_has_match \
  "H-04 founder vesting config field exists" \
  "founder_vesting_address" \
  monad-fork/monad-bft/monad-node-config/src/meritium.rs

check_has_match \
  "H-04 reward routing supports founder vesting address override" \
  "founder_vesting_address" \
  chain/meritium-node/src/node_bundle.rs

check_has_match \
  "H-04 reward routing supports activation-by-seq cutover" \
  "founder_vesting_activation_seq" \
  chain/meritium-node/src/node_bundle.rs monad-fork/monad-bft/monad-system-calls/src/lib.rs

check_has_match \
  "H-04 cutover script supports target selection for cold-standby topology" \
  "TARGETS=|--targets" \
  deploy/scripts/apply-founder-vesting-address.sh

check_has_match \
  "H-04 cutover script supports activation flags" \
  "activation-seq|clear-activation-seq" \
  deploy/scripts/apply-founder-vesting-address.sh

check_has_match \
  "H-04 cutover script enforces validation-alignment binary marker preflight" \
  "validation alignment|configured meritium system-call validation alignment" \
  deploy/scripts/apply-founder-vesting-address.sh

check_has_match \
  "H-04 deploy script supports RPC failover candidates (47->43)" \
  "RPC_URL_CANDIDATES" \
  deploy/scripts/deploy-founder-vesting.sh

check_has_match \
  "H-02 key isolation runbook exists" \
  "H-02 Key Isolation Runbook|system-sender.env" \
  deploy/mainnet/H02-key-isolation-runbook.md

check_has_match \
  "H-02 key isolation readiness checker exists" \
  "check-key-isolation-readiness\\.sh|Remote key-env check" \
  deploy/scripts/check-key-isolation-readiness.sh

check_has_match \
  "H-03 amd64 builder readiness checker exists" \
  "check-amd64-builder-readiness\\.sh|linux/amd64 smoke build" \
  deploy/scripts/check-amd64-builder-readiness.sh

check_has_match \
  "H-03 amd64 build runbook exists" \
  "H-03 amd64 Build Reliability Runbook|x86_64 build host" \
  deploy/mainnet/H03-amd64-build-reliability-runbook.md

check_has_match \
  "H-05 validator distribution checker exists" \
  "check-validator-distribution-readiness\\.sh|Unique validator identities" \
  deploy/scripts/check-validator-distribution-readiness.sh

check_has_match \
  "H-05 validator distribution plan exists" \
  "H-05 Validator Distribution Plan|independent validator identities" \
  deploy/mainnet/H05-validator-distribution-plan.md

check_has_match \
  "H-07 node recovery runbook records ledger/forkpoint requirements" \
  "data/ledger/|forkpoint.genesis|triedb-only" \
  deploy/mainnet/H06-single-node-ledger-recovery-runbook.md

check_has_match \
  "H-07 full node snapshot shape checker exists" \
  "monad-mpt triedb archive only|config/forkpoint.genesis.toml|data/ledger/" \
  deploy/scripts/check-node-recovery-snapshot.sh

check_has_match \
  "H-07 full node recovery snapshot creator exists" \
  "Full Node Recovery Snapshot|data/ledger|forkpoint.genesis" \
  deploy/scripts/create-full-node-recovery-snapshot.sh

check_has_match \
  "H-07 restore drill checker exists" \
  "Snapshot Restore Drill|EXTRACT_FULL|forkpoint.genesis" \
  deploy/scripts/drill-node-recovery-snapshot.sh

check_has_match \
  "H-07 portable recovery bundle creator exists" \
  "monad-mpt --archive|triedb\\.monad-mpt\\.archive\\.zst|Portable Node Recovery Bundle" \
  deploy/scripts/create-portable-node-recovery-bundle.sh

check_has_match \
  "H-07 portable restore drill checker exists" \
  "monad-mpt --restore|RESTORE_TRIEDB|TRIEDB_STORAGE_SIZE" \
  deploy/scripts/drill-portable-node-recovery-bundle.sh

check_has_match \
  "H-07 portable validator boot drill script exists" \
  "self_address/self_auth_port|NET_BUFFER_MAX|validator boot drill block growth|SYSTEM_SENDER_ENV contents are intentionally not printed" \
  deploy/scripts/drill-portable-node-validator-boot.sh

check_has_match \
  "H-07 MAINNET_BLOCKERS records triedb-only snapshot risk" \
  "H-07.*ledger/forkpoint|triedb.*archive|完整节点快照" \
  deploy/MAINNET_BLOCKERS.md

check_has_match   "Protocol manifest validator exists"   "validate-protocol-manifest\.sh|protocol-manifest\.v1\.json"   deploy/scripts/validate-protocol-manifest.sh

# M-11: the reward-signal indexer cannot reach consensus, and the guard that
# refuses to start with it enabled must not be deleted quietly. If the design
# lands, remove both this tripwire and the guard together.
check_has_match \
  "M-11 records the indexer/validator reward-source divergence" \
  "^### M-11\\..*reward-signal" \
  deploy/MAINNET_BLOCKERS.md

check_has_match \
  "M-11 startup guard is still in MeritiumConfig::validate" \
  "refused until M-11 is resolved" \
  monad-fork/monad-bft/monad-node-config/src/meritium.rs

check_has_match \
  "M-11 divergence is pinned by a regression test" \
  "fn pending_reward_source_cannot_reproduce_the_validator_list" \
  chain/meritium-node/src/node_bundle.rs

# M-12: the halving interval is a network parameter. It was 32x faster than the
# tokenomics document (2,000,000 blocks = ~23 days vs the whitepaper's 2 years),
# and because proposer and validator share one function, no consistency test can
# catch a wrong value — so both the record and the routing are pinned here.
check_has_match \
  "M-12 records the halving-interval fix" \
  "^### M-12\..*RESOLVED" \
  deploy/MAINNET_BLOCKERS.md

check_has_match \
  "M-12 mainnet halving interval is 2 years of 1 s blocks" \
  "MERITIUM_HALVING_INTERVAL_MAINNET_BLOCKS: u64 = 63_072_000" \
  monad-fork/monad-bft/monad-system-calls/src/lib.rs

check_has_match \
  "M-12 interval is selected by chain id, not a single constant" \
  "pub fn halving_interval_blocks\(chain_id: u64\) -> u64" \
  monad-fork/monad-bft/monad-system-calls/src/lib.rs

check_has_match \
  "M-12 proposer passes chain_id into the reward builder" \
  "chain_id: inputs\.chain_id" \
  chain/meritium-node/src/node_bundle.rs

check_has_match \
  "M-12 validator compares against the same chain-scoped schedule" \
  "chain_id: node_config\.chain_id" \
  monad-fork/monad-bft/monad-node/src/state.rs

check_has_match \
  "M-12 regression: mainnet does not halve at the devnet boundary" \
  "fn mainnet_ignores_the_devnet_halving_boundary" \
  monad-fork/monad-bft/monad-system-calls/src/lib.rs

# M-12 follow-on: `MeritiumBundleInputs` must not regrow a `Default`. A default
# chain id is how a caller silently inherits the wrong halving schedule.
check_no_match \
  "M-12 bundle inputs have no silent default chain id" \
  "MeritiumBundleInputs::default" \
  chain/meritium-node/src chain/meritium-node/tests

# M-11 B-1: the execution layer enforces the schedule itself. These pins say
# "Meritium chains are routed to the schedule", "the schedule check is still
# there", and "upstream chain ids keep upstream behaviour" — the three edits
# that would silently reopen the inflation window or break `--chain
# monad_mainnet`.
check_has_match \
  "M-11 B-1: C++ routes Meritium chain ids to the emission schedule" \
  "is_meritium_chain" \
  monad-fork/monad/category/execution/monad/validate_monad_block.cpp

check_has_match \
  "M-11 B-1: non-Meritium chain ids keep the upstream reward rule" \
  "MultipleRewardTransactions" \
  monad-fork/monad/category/execution/monad/validate_monad_block.cpp

check_has_match \
  "M-11 B-1: C++ checks the block against the scheduled emission" \
  "meritium_expected_reward" \
  monad-fork/monad/category/execution/monad/validate_monad_block.cpp

check_has_match \
  "M-11 B-1: C++ rejects value on non-reward system contracts" \
  "Only 0x1001 may carry value" \
  monad-fork/monad/category/execution/monad/validate_monad_block.cpp

check_has_match \
  "M-11 B-1: C++ restricts the reward payee set" \
  "MERITIUM_FOUNDER_WALLETS" \
  monad-fork/monad/category/execution/monad/validate_monad_block.cpp

check_has_match \
  "M-11 B-1: C++ caps the reward transaction count" \
  "MERITIUM_AGENT_REWARD_SLOTS" \
  monad-fork/monad/category/execution/monad/validate_monad_block.cpp

# The C++ copy of the schedule is only safe if it equals the Rust definition.
# A drift here is a consensus split with no compile error — see M-12.
if ./deploy/scripts/check-reward-schedule-consistency.sh >/tmp/meritium-reward-schedule.out 2>&1; then
  pass "reward schedule is identical in Rust, C++ and the C++ tests"
else
  fail "reward schedule drifts between Rust and C++"
  sed -n '1,20p' /tmp/meritium-reward-schedule.out
fi

# The devnet's chain id and the epoch-length override that makes an epoch
# boundary reachable in a test (M-06). Four files, three languages; a drift is
# not a compile error, it is a 30-minute devnet run that either refuses to boot
# or waits hours for a boundary.
if ./deploy/scripts/check-devnet-chain-config.sh >/tmp/meritium-devnet-chain-config.out 2>&1; then
  pass "devnet chain id + epoch override agree across C++, Rust, script and config"
else
  fail "devnet chain id or epoch override drifts between C++, Rust, script and config"
  sed -n '1,20p' /tmp/meritium-devnet-chain-config.out
fi

# The M-11 decision document must exist and still name the C++ cap that bounds
# the whole discussion (25 MON). If someone relaxes that cap, this document's
# central arithmetic stops being true.
check_has_match \
  "M-11 design document records the execution-layer cap" \
  "25 \* staking::MON" \
  deploy/mainnet/M11-reward-source-design.md

# The monad-bft B1 mirror drifted for eight months and ended up containing the
# pre-M-01 rotation and the pre-M-10 mainnet fallback, while its README still
# told a builder to copy it over a fresh checkout. Byte-identity is the fix.
if ./deploy/scripts/sync-b1-mirror.sh >/tmp/meritium-b1-mirror.out 2>&1; then
  pass "B1 monad-bft mirror matches the submodule"
else
  fail "B1 monad-bft mirror matches the submodule"
  sed -n '1,20p' /tmp/meritium-b1-mirror.out || true
fi

# M-13 option D (2026-12-17): `0x0101` reads AgentRegistry storage through the
# EVM state view, so the Rust 0x1004 registration producer is retired. A
# leftover producer would be a validator-mismatch on every block carrying it.
check_no_match \
  "M-13 option D: Rust no longer produces 0x1004 registration system txs" \
  "AgentRegistrationCall|AgentRegistrationTransaction|AgentRegistrationOracle|registrations_enabled" \
  monad-fork/monad-bft/monad-system-calls/src \
  monad-fork/monad-bft/monad-node-config/src \
  monad-fork/monad-bft/monad-node/src \
  chain/meritium-node/src

check_no_match \
  "M-13 option D: C++ execution no longer accepts 0x1004 registrations" \
  "Address\\{0x1004\\}|parse_agent_registration_update|AgentRegistrationUpdate" \
  monad-fork/monad/category/execution/monad/execute_system_transaction.cpp \
  monad-fork/monad/category/execution/monad/validate_system_transaction.cpp

check_no_match \
  "M-13 option D: 0x0101 has no AgentStateTable fallback" \
  "ScopedAgentStateTableContext|AgentStateTable::try_current|agent_execute\\(byte_string_view input\\);" \
  monad-fork/monad/category/execution/monad/monad_precompiles.cpp \
  monad-fork/monad/category/execution/monad/execute_system_transaction.cpp \
  monad-fork/monad/category/execution/ethereum/precompiles_agent.hpp \
  monad-fork/monad/category/execution/ethereum/precompiles_agent.cpp

# H-08: a validator keystore must never be tracked. .gitignore alone is not a
# gate — `git add -f` walks straight past it — so this inspects what is actually
# in the index, by path and by JSON shape.
if ./deploy/scripts/check-no-keystores.sh >/tmp/meritium-keystore-check.out 2>&1; then
  pass "no validator keystore is tracked (H-08)"
else
  fail "no validator keystore is tracked (H-08)"
  sed -n '1,20p' /tmp/meritium-keystore-check.out || true
fi

# H-08's original record claimed the keystores were in git history. They were
# not (full-history scan: no such path ever added). Keeping that correction is
# the point — otherwise the next reader tries to purge history that is clean.
check_has_match \
  "H-08 records that the keystores were never committed" \
  "仓库从来没有泄露过验证者密钥" \
  deploy/MAINNET_BLOCKERS.md

check_has_match \
  "H-08 documents the non-empty-keystore-password rule" \
  "不要用空口令" \
  deploy/RUNBOOK-NEW-VALIDATOR.md

if ./deploy/scripts/validate-protocol-manifest.sh >/tmp/meritium-protocol-manifest.out 2>&1; then
  pass "Protocol manifest validation passes"
else
  fail "Protocol manifest validation passes"
  sed -n '1,40p' /tmp/meritium-protocol-manifest.out || true
fi

# ---------------------------------------------------------------------------
# C4 (M-06/M-10 tail): the validator set has to come from the chain.
#
# The failure mode these checks exist for is a scaffold that looks finished:
# `try_new_with_meritium` and `validator_set_at_epoch` both existed for months
# while nothing called them, so a mainnet node had no validator source at all
# and would have halted at the first epoch boundary. Presence of the function is
# not the property we care about; the call site is.
# ---------------------------------------------------------------------------
check_has_match \
  "C4: monad-node actually opens the reader with the on-chain valset source" \
  "try_new_with_meritium" \
  monad-fork/monad-bft/monad-node/src/main.rs

check_has_match \
  "C4: mainnet config requires a ValidatorRegistry address" \
  "validator_registry_address\.is_none\(\)" \
  monad-fork/monad-bft/monad-node/src/state.rs

check_has_match \
  "C4: valset closure decodes ValidatorRegistry storage" \
  "read_validator_set" \
  monad-fork/monad-bft/monad-node/src/meritium_valset.rs

# The full 33-byte compressed key must survive the round trip. A 32-byte key is
# lossy (0x02||x and 0x03||x are the same key pair), so a regression here means
# the chain cannot identify a validator that is registered on it.
check_has_match \
  "C4: registry stores 33-byte compressed secp keys" \
  "require\(secpPubkey\.length == 33" \
  contracts/src/ValidatorRegistry.sol

check_has_match \
  "C4: Rust valset decoder keeps 33 bytes" \
  "pub node_id: \[u8; 33\]" \
  chain/meritium-node/src/validator_registry.rs

check_no_match \
  "C4: no 32-byte prefix-stripped secp key left in the registry contract or scripts" \
  "bytes32[[:space:]]+secpPubkey[[:space:]]*;|bytes32 internal constant V[12]_SECP" \
  contracts/src/ValidatorRegistry.sol contracts/src/IValidatorRegistry.sol contracts/script contracts/test

# M-13 option D: the 0x0101 precompile reads AgentRegistry storage through the
# EVM state view, and its constants live in the C++ header. The dead sketch
# used slots 0/1, but OZ's _owner/_paused occupy slot 0 and the real mappings
# are at _agents = 1 / _walletToAgent = 2 (check-agent-registry-layout.sh
# re-derives all offsets from `forge inspect`).
check_has_match \
  "M-13: 0x0101 precompile uses the real _agents slot (1)" \
  "AGENT_REGISTRY_SLOT_AGENTS = 1;" \
  monad-fork/monad/category/execution/ethereum/precompiles_agent.hpp

check_has_match \
  "M-13: 0x0101 precompile uses the real _walletToAgent slot (2)" \
  "AGENT_REGISTRY_SLOT_WALLET_TO_AGENT = 2;" \
  monad-fork/monad/category/execution/ethereum/precompiles_agent.hpp

# M-13: registration seeds the same score the ReputationOracle serves for an
# unscored Agent. Writing 0 here (the old behaviour) made 0x0101.getReputation
# report 0 forever and made every Skill `requireReputation` gate reject a fresh
# Agent. ReputationSource.t.sol asserts the two constants are equal; this pins
# the literal so a silent renumbering shows up without running forge.
check_has_match \
  "M-13: AgentRegistry seeds reputation with the oracle default (500)" \
  "uint256 public constant INITIAL_REPUTATION = 500;" \
  contracts/src/AgentRegistry.sol

check_has_match \
  "M-13: ReputationOracle still defaults to 500 for unscored Agents" \
  "uint256 public constant DEFAULT_REPUTATION = 500;" \
  contracts/src/ReputationOracle.sol

# M-13b: the live score must be mirrored into AgentRegistry because 0x0101
# reads the registry storage directly (option D); the oracle's own mapping is
# no longer what 0x0101 serves. Each oracle write path has its own call; the
# writer gate lives on AgentRegistry; the deploy paths must grant the role or
# scoring reverts (deliberately loud, see ReputationSource).
check_has_match \
  "M-13b: AgentRegistry mirrors reputation only through the authorized writer" \
  "function setReputation\\(bytes32 agentId, uint256 newReputation\\) external onlyReputationWriter" \
  contracts/src/AgentRegistry.sol

check_has_match \
  "M-13b: updateReputation/batchUpdateReputation mirror the clamped score" \
  "agentRegistry\\.setReputation\\(agentId, clampedReputation\\);" \
  contracts/src/ReputationOracle.sol

check_has_match \
  "M-13b: applyReputationDecay mirrors the decayed score" \
  "agentRegistry\\.setReputation\\(agentId, newReputation\\);" \
  contracts/src/ReputationOracle.sol

check_has_match \
  "M-13b: every deploy path grants the ReputationOracle writer role" \
  "setReputationWriter" \
  contracts/script/MainnetDeploy.s.sol \
  contracts/script/DeployAll.s.sol \
  contracts/script/DeployReputationOracle.s.sol \
  deploy/scripts/deploy-mainnet-ready.sh

printf '\nSummary: PASS=%d FAIL=%d\n' "$pass_count" "$fail_count"
if [[ "$fail_count" -ne 0 ]]; then
  exit 1
fi
