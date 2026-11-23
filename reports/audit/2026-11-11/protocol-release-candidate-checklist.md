# Protocol Release Candidate Checklist (Manifest-Bound)

- **Date**: 2026-11-11
- **Applies to**: any RC proposing protocol/config/code changes affecting chain, contracts, SDK/ecosystem
- **Owner**: A0 (release coordinator) with A1/A2/A3/A4 sign-off per item

## 0. Traceability
- [ ] Release commit / tag identified
- [ ] `protocol-manifest.v1.json` version + status recorded in release notes
- [ ] Manifest file hash recorded (e.g. `shasum -a 256 deploy/protocol/protocol-manifest.v1.json`)

## 1. Manifest & consistency gates
- [ ] `./deploy/scripts/validate-protocol-manifest.sh` PASS
- [ ] `node deploy/scripts/sync-protocol-manifest-sdk.mjs` rerun if manifest changed; `packages/sdk/src/protocol.ts` fresh
- [ ] `deploy/scripts/check-mainnet-blockers.sh` reviewed; failures understood and waived only with explicit decision (no silent pass)
- [ ] `.github/workflows/ci.yml` `protocol-check` green

## 2. Node & consensus semantics
- [ ] `monad-fork` submodule revisions recorded
- [ ] `MERITIUM_MAINNET/TESTNET_CHAIN_CONFIG` reviewed; **M-06 status consistent with code** (no stale “resolved” docs)
- [ ] System transaction path (`0x1001-0x1004`) behavior unchanged or migration-tested
- [ ] `0x0101` precompile behavior matches documented read contract
- [ ] Deterministic replay tests executed in target environment (`chain/meritium-node/tests/deterministic_replay.rs` or successor) — attach logs

## 3. Contracts
- [ ] `forge build` / `forge test` green (or documented exception)
- [ ] Deployment artifacts (addresses) match manifest/release config expectations
- [ ] Upgrade/proxy/admin roles configuration reviewed (who can upgrade/pause/slash)
- [ ] Founder vesting / protocol fee parameters match intended release config

## 4. Ecosystem (`packages/*`)
- [ ] SDK `dist` rebuilt from aligned src; version bumped/changelog recorded as applicable
- [ ] Explorer/faucet/monitor/wallet-cli/skill/validator-cli configured defaults reviewed for intended network (no accidental mainnet/testnet drift)
- [ ] BIP44/derivation constants unchanged unless explicit migration plan approved
- [ ] Golden path demo (register → task → reward/observation) executed in target network — attach evidence

## 5. Ops readiness
- [ ] Multi-validator identity distribution requirements met or explicitly not met (H-05) with rationale
- [ ] Recovery/restore drill evidence current (H-07) or documented gap
- [ ] Dashboards/alerts for block height, system-tx invariant, rewards/protocol fee conservation, oracle failures are active
- [ ] Secrets/keys handling confirmed (no plaintext keys in repo; env files secured on hosts)

## 6. Sign-off
- [ ] A1 (protocol) sign-off
- [ ] A2 (contracts/economics) sign-off
- [ ] A3 (infra/secops) sign-off
- [ ] A4 (ecosystem) sign-off
- [ ] A5 (red team) go/no-go recorded
- [ ] A0 release decision recorded in `reports/audit/2026-11-11/decision_log.md`
