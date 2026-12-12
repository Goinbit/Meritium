# 2026-12-11 — `0x0101` Agent precompile, EVM-level evidence

## What changed

Until this run, every check of the Agent precompile was self-attesting: C++
unit tests built their calldata from the same constants they asserted (which is
exactly why M-09's fabricated selectors stayed green for months), and the
M-08 acceptance runbook contained an unexecuted `cast call` placeholder.

[`deploy/scripts/devnet-agent-precompile.sh`](../../deploy/scripts/devnet-agent-precompile.sh)
now posts raw `eth_call` JSON-RPC to `127.0.0.1:8545` for all six real
selectors and asserts the exact 32-byte zero word on an agent-less chain, plus
a negative control with the fabricated M-09 selector. It runs as its own step
in `devnet-smoke.yml`, against binaries built in that same run.

## Artifacts

| What | Run | Result |
|---|---|---|
| Full devnet-smoke at `6450c87` (boot → precompile E2E → `verify` → `verify-epoch` → registry deploy/attach/verify) | [48837588926](https://github.com/Goinbit/Meritium/actions/runs/48837588926) | success, every step green |

Reproduce:

```bash
sudo prlimit --pid $$ --memlock=unlimited:unlimited
./deploy/scripts/devnet.sh up
./deploy/scripts/devnet-agent-precompile.sh
gh run download 48837588926 -n devnet-smoke-logs -R Goinbit/Meritium
```

## Raw output

```
eth_call control (empty call to an EOA): {"result": "0x"}
eth_call control (same calldata to an EOA): {"result": "0x"}
eth_call control (empty call to 0x0101): {"error": {"code": -32603, "message": "execution reverted", "data": "0x"}}

Agent precompile at 0x0000000000000000000000000000000000000101, chain id 20260402
  verifyAgent(bytes32,address)       0x0000…0000  zero word  OK
  getAgentId(address)                0x0000…0000  zero word  OK
  getWallet(bytes32)                 0x0000…0000  zero word  OK
  isRegistered(bytes32)              0x0000…0000  zero word  OK
  getAgentTier(bytes32)              0x0000…0000  zero word  OK
  getReputation(bytes32)             0x0000…0000  zero word  OK
  M-09 fake verifyAgent selector     ERROR: execution reverted  NOT zero word  OK

PASS: all six real selectors reached the C++ Agent precompile through
      monad-rpc and returned the exact zero word; the fabricated M-09
      selector did not.
```

The zero word is the deterministic answer on a fresh chain: no live path emits
the `0x1004` AgentRegistrationCall, so the block-scoped `AgentStateTable` is
empty (`monad-fork/monad-bft/monad-system-calls/src` has no `0x1004` producer;
`deploy/B1-M5-IMPLEMENTATION.md` says so explicitly). The fake selector falls
into the precompile's default gas/execute branches and reverts — an EVM-level
regression gate for M-09.

## Six red runs, one root cause

Runs `48803844070`, `48808312420`, `48815166021`, `48822057301`,
`48826854297` and `48831195623` all returned `-32602 Invalid params`, and
several script rewrites chased the request shape (input vs data, legacy vs
EIP-1559 fees, 1/2/3 params, object params, a cast-identical request). The
control calls in `48826854297` and `48831195623` isolated it:

- empty call to a normal EOA → `0x` (eth_call works);
- same non-empty calldata to a normal EOA → `0x` (calldata works);
- **empty call to `0x0101` → `-32602`** (address is the trigger).

The address literal was `"0x" + "0" * 39 + "101"` — **42 hex digits**, so
alloy's `Address` deserializer rejected it before `eth_call` ran. Ethereum
addresses are 40 hex digits (`"0" * 37 + "101"`). Commit `6450c87` fixes it.
The probe/controls remain in the script: they are cheap and they document why
a `-32602` here is an address-encoding error rather than a precompile failure.

## What this proves, and what it does not

**Proves:** the RPC → FFI → `libmonad_execution.so` → precompile dispatch at
`0x0101` → block-scoped `AgentStateTable` → ABI encoding route executes on a
real chain, with the real M-09 selectors and the real address. The fake
selector is rejected at EVM level, not merely by a source-level gate.

**Does not prove:** a registered Agent can be read. No producer emits `0x1004`,
so `verifyAgent(...) == 0x01` and the restart case were closed on 2026-12-12 by
the 0x1004 producer and run `48907748916` / `48913647594`; M-08 is now RESOLVED.
That evidence still does not cover a live AgentRegistry storage oracle (M-13).
See [`2026-12-12-agent-registration-e2e.md`](2026-12-12-agent-registration-e2e.md).
