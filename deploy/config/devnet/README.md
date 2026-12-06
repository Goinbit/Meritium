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

## Not here

Validator identity keys are **not** in this directory. The devnet uses the
upstream Monad fixtures under
`monad-fork/monad-bft/docker/devnet/monad/config/` (public upstream test keys,
empty passphrase). For a real node see `deploy/RUNBOOK-NEW-VALIDATOR.md` (H-08).
