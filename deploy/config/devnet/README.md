# Devnet fixtures

Files here are for `deploy/scripts/devnet.sh` and nothing else.

## `system-sender.key`

The private key of the account that signs the six per-block system
transactions (five agent rewards + the 1% protocol-fund entry) on a chain
started by `devnet.sh`. Its address is
`0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266`.

**This is Anvil's first key.** Foundry prints it every time `anvil` starts; it
is in every Foundry tutorial, it is not a secret, and it is already in this
repository's git history (the audit trail records it as a known public value).
It is committed as a *file* rather than generated on the fly so that the key
and the address both sides must agree on are impossible to get out of step:
`devnet.sh` reads this file and exports

```
MERITIUM_SYSTEM_SENDER_PRIV_KEY=<contents of this file>
MERITIUM_SYSTEM_SENDER_ADDRESS=0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266
```

to `monad-node` and to the C++ `monad` process. The node itself refuses to
start if the key does not derive to that address
(`classify_system_sender_address` in `monad-system-calls`), so a mismatch is a
startup error rather than a chain that silently produces nothing.

Why this exists at all: both `monad-system-calls` and the C++ execution layer
hard-code the **network** system-sender address
(`0xc2d01287263ccc540858dbfc5b517fd35833d915`), whose private key is held by
the operator and is deliberately not in this repository (M-01). A freshly
created chain cannot borrow it — so the address is overridable at runtime, and
this devnet overrides it with a key anyone may have.

Running `devnet.sh` therefore tells you nothing about who controls a real
network. Do not copy these files onto a node that matters.

## `registry-deployer.key`

The private key of Anvil's **second** account,
`0x70997970C51812dc3A010C7d01b50e0d17dc79C8`, which is funded in the C++
devnet genesis alloc. It deploys `ValidatorRegistry` and registers the fixture
validator in `deploy/scripts/devnet-registry.sh`.

It cannot be the system sender's key: `monad-eth-txpool` deliberately rejects
every ordinary transaction whose signer is the system sender
(`EthTxPoolDropReason::InvalidSignature`), so `cast send` from key #0 is refused
regardless of nonce or gas. Key #1 is not used by the chain, so there is no
nonce race with the six reward transactions signed by key #0 each block.

**This is also a public Anvil key**, printed by `anvil` on every start and
reproducible from Foundry's standard test mnemonic. It is committed as a file
for the same reason as `system-sender.key`: the key and the address both sides
must agree on cannot drift. It is not a secret and must never be used anywhere
except a local devnet. For a real node see `deploy/RUNBOOK-NEW-VALIDATOR.md`.

## `agent-registry-deployer.key`

The private key of Anvil's **third** account,
`0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC`, also funded in the C++ devnet
genesis alloc. It deploys `AgentRegistry` in
`deploy/scripts/devnet-agent-registry.sh` at the genesis-frozen protocol
address `0x663F3ad617193148711d28f5334eE4Ed07016602` (its CREATE address at
nonce 0), which is also the address the `0x0101` precompile reads storage from
(`precompiles_agent.hpp` `AGENT_REGISTRY_ADDRESS`). It is NOT the
`registry-deployer.key` (key #1), which deploys `ValidatorRegistry`, and NOT
the system sender (key #0).

**This is a public Anvil key**, printed by `anvil` on every start and
reproducible from Foundry's standard test mnemonic. It is committed for the
same reason as `system-sender.key` and `registry-deployer.key`: the key and
the address must agree, because deploying at any other address would miss the
hard-coded precompile target. It is not a secret and must never be used
anywhere except a local devnet.

## `chain-config.override.toml`

The devnet's epoch length. `monad-node` reads it through
`--devnet-chain-config-override`, which is only honoured for the devnet's own
chain id (20260402) — mainnet and testnet ignore the file, so it cannot change a
real network's epoch arithmetic.

It exists because an epoch boundary cannot otherwise be reached in a test:
mainnet/testnet use 50,000-block epochs (~6.5 h), so the boundary path — fetch
the next epoch's validator set, install it, keep proposing — has never run on a
real chain. That path is where `EmptyValidatorSet` and the
`todo!("handle non-existent validatorset…")` live, i.e. a node that stops
producing blocks at the first boundary. `epoch_length = 64` puts a boundary
every ~30 s and `deploy/scripts/devnet.sh verify-epoch` asserts the chain
crosses three of them.

`deploy/scripts/check-devnet-chain-config.sh` keeps the chain id identical
across the C++ engine, the Rust chain config, `devnet.sh` and this file, and
checks that the file's keys still match `MonadChainConfig` (which uses
`deny_unknown_fields`, so a renamed field is a startup error).

## Not here

Validator identity keys are **not** in this directory. The devnet uses the
upstream Monad fixtures under
`monad-fork/monad-bft/docker/devnet/monad/config/` (public upstream test keys,
empty passphrase). For a real node see `deploy/RUNBOOK-NEW-VALIDATOR.md` (H-08).
