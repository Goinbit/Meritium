# 2026-12-12 — Agent registration write→read round trip (M-08 closed)

## What changed

The C++ side of `0x1004` already parsed calldata, called
`AgentStateTable::register_agent`, persisted to the AGENT_NIBBLE partition and
made the Agent readable at the `0x0101` precompile. What was missing was any
**producer**: the B1 proposed sketch had never been compiled, and the Rust
oracle bundle had only three streams (reward / audit / verification).

Submodule `monad-bft` commit `4fd958a6` adds the Rust half:

- `monad-system-calls/src/agent_registration_contract.rs` — `AgentRegistrationEntry`
  and `AgentRegistrationCall` in the same struct-with-entry shape as the other
  three contracts; selector `0x6605749e` is checked against a runtime keccak
  (M-09's lesson) and the 132-byte calldata layout is asserted at the exact
  byte offsets the C++ parser reads (tier at byte 99, reputation at 130..132).
- `monad-system-calls/src/lib.rs` — 0x1004 added to `SystemCall`,
  `SystemTransaction`, restricted-call detection, per-call validation, all
  conversion match arms, and a fourth iterator in
  `generate_system_transactions_with_meritium_bundle`. The validator appends
  its registration **last**, the same position as the proposer, because
  expected system calls are compared position-by-position.
- `monad-node/src/state.rs` — one deterministic fixture entry derived from
  `[meritium].registrations_enabled`, used for **both** the proposal oracle and
  the validator config. No C++ change.

Parent commits `2e7d78f` / `0f54e70` enable the devnet flag and extend the E2E
script; `8a66235` fixes a test control (the fixture wallet was used for an
"empty" `getAgentId` lookup, which correctly returned the new id).

## Artifacts

| What | Run | Result |
|---|---|---|
| Build Evidence at the final wiring | [48847143452](https://github.com/Goinbit/Meritium/actions/runs/48847143452) | 4/4 success, incl. `monad-node` integrated build |
| Devnet Smoke, first registration run | [48847079492](https://github.com/Goinbit/Meritium/actions/runs/48847079492) | write→read proved; one control expectation wrong in the test script |
| Devnet Smoke, final | [48907748916](https://github.com/Goinbit/Meritium/actions/runs/48907748916) | **success, every step green** |

Reproduce:

```bash
sudo prlimit --pid $$ --memlock=unlimited:unlimited
./deploy/scripts/devnet.sh up
./deploy/scripts/devnet-agent-precompile.sh
gh run download 48907748916 -n devnet-smoke-logs -R Goinbit/Meritium
```

## Raw output (final run)

```
verifyAgent(bytes32,address) [empty]      0x0000…0000  OK
getAgentId(address) [unregistered wallet] 0x0000…0000  OK
getWallet(bytes32) [empty]                0x0000…0000  OK
isRegistered(bytes32) [empty]             0x0000…0000  OK
getAgentTier(bytes32) [empty]             0x0000…0000  OK
getReputation(bytes32) [empty]            0x0000…0000  OK
M-09 fake verifyAgent selector            ERROR: execution reverted  OK
verifyAgent(bytes32,address) [registered] 0x0000…0001  OK
isRegistered(bytes32) [registered]        0x0000…0001  OK
getAgentTier(bytes32) [registered]        0x0000…0001  OK
```

The same run still produced `588 MTC = 3 × 196` across three epoch boundaries,
`1005 MTC = 3 × 335` with a registry-sourced valset, and all three processes
alive. Local gates after the mirror refresh: check-mainnet-blockers 61 PASS /
0 FAIL, reward schedule 23/0, B1 mirror 13 files / 0 drift.

## Follow-up: registration survives a restart (run `48913647594`)

The `devnet-registry.sh` step restarts `monad-node` and the C++ engine after the
fixture Agent has been registered. A new final CI step runs
`devnet-agent-precompile.sh registered`, which re-queries only the positive
cases. It returned `verifyAgent = isRegistered = getAgentTier = 0x01` again
after the restart, with the fabricated selector still reverting:

```
PASS: after a node restart the fixture Agent is still verifiable,
      registered and tier-1 at 0x0101 — warm_from_triedb restored the
      persisted AgentStateTable without replaying 0x1004.
```

Full run [48913647594](https://github.com/Goinbit/Meritium/actions/runs/48913647594)
was green. This covers M-08's restart semantics and part of M-06's B-06
(snapshot/restore continuity); it does not cover a multi-validator restart or
the 50,000-block epoch case.

## What this proves, and what it does not

**Proves:** a real node emits a 0x1004 system tx, validators accept it as part
of the expected system-call list, C++ applies it to the block-scoped
`AgentStateTable`, and `eth_call` at `0x0101` then returns the registered
Agent's verification/tier — without restarting RPC. Unrelated ids/wallets
still read zero and the fabricated selector still reverts. This closes M-08's
read-path acceptance criteria.

**Does not prove:** a live `AgentRegistry.sol` storage oracle. The devnet uses
a static fixture shared by proposer and validator; the dormant
`chain/meritium-node/src/agent_registration_oracle.rs` still has storage slots
that do not match the real contract (OZ base slots shift `_agents` to slot 2,
`_agentIds` to slot 4, reputation lives at base+2). Mainnet must not enable
`registrations_enabled` until that oracle is fixed and verified. This gap is
tracked as M-13 in `deploy/MAINNET_BLOCKERS.md`.
