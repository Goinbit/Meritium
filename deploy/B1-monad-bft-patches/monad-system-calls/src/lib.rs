// SUPERSEDED — DO NOT APPLY
//
// This file is a stale mirror of `monad-system-calls/src/lib.rs` from the B1
// Phase 5.2 revision (2026-04). The authoritative source is:
//
//     monad-fork/monad-bft/monad-system-calls/src/lib.rs
//
// It was removed from the mirror because it still contained the plaintext
// system-sender private key that M-01 revoked (the B1 revision predates the
// env-var migration and the 2026-12-04 key rotation). Keeping a copy here made
// it possible to reintroduce the leaked key by rsyncing this directory onto a
// build host.
//
// Recovery of the B1 revision, if ever needed, is in git history:
//
//     git log -- deploy/B1-monad-bft-patches/monad-system-calls/src/lib.rs
//
// Nothing in this directory should be copied to a host without first diffing it
// against the authoritative tree; the mirror is no longer maintained.
