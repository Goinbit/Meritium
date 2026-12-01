# @meritium/sdk — Changelog

All notable changes to this package will be documented in this file.
Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)
Versioning: [Semantic Versioning](https://semver.org/)

## [Unreleased]

### Added
- `TaskRewardSignalRunner` — production indexer wiring (cursor persistence,
  seen-log store, metrics, reorg detection) — P0-05
- RPC retry with exponential backoff (`RetryConfig`, `retry_with_backoff`)
- Metrics serialization: `to_prometheus()` and `to_otlp_json()` — P0-08
- `protocol.ts` auto-generated from `deploy/protocol/protocol-manifest.v1.json`
- Full API contract tests (33 tests: construction, module accessors, type
  exports, error handling, resilience)

### Changed
- `getErrorMessage()` now handles `{reason}` fallback (was returning
  `[object Object]` for reason-only errors)
- All `catch(error: any)` → `catch(error: unknown)` with `getErrorMessage()`
- `(contract as any).method()` → `callMethod()` typed dynamic dispatch
- Event listener signatures: `(...args: any[])` → `(...args: unknown[])`
  with typed destructuring casts

### Fixed
- `parseProposal` field types (String/Boolean/BigInt narrowing)
- `setInterval` return type (`NodeJS.Timer` → `ReturnType<typeof setInterval>`)

## [0.1.0] — 2026-11-04

### Added
- Initial SDK: `MeritiumClient` with 8 modules (agents, tasks, reputation,
  DAO, wallet, slash, token, events)
- `MeritiumConfig` / `SDKInitOptions` types
- Error hierarchy: `MeritiumSDKError`, `ContractError`, `InsufficientStakeError`,
  `AgentNotFoundError`, `TaskNotFoundError`
- `getErrorMessage()` utility
- `callMethod()` type-safe dynamic contract dispatch
- Build: `tsc` with declaration output

---

## Semver Policy

### Version Numbers (MAJOR.MINOR.PATCH)

- **MAJOR**: Breaking API changes (removed/renamed methods, changed signatures,
  changed return types)
- **MINOR**: New features (new methods, new optional parameters, new exports)
- **PATCH**: Bug fixes, documentation, internal refactoring

### Pre-1.0 Policy

While version is `0.x.y`, MINOR version bumps may contain breaking changes.
After `1.0.0`, strict semver applies.

### Protocol Constant Changes

Protocol constants (chain IDs, contract addresses, fee rates) are auto-generated
from `deploy/protocol/protocol-manifest.v1.json`. When the manifest changes:

1. Run `node deploy/scripts/sync-protocol-manifest-sdk.mjs`
2. Bump MINOR version (new constants = new feature)
3. Update this CHANGELOG

### Release Process

1. Update `CHANGELOG.md` (move Unreleased → versioned section)
2. Bump `version` in `package.json`
3. Tag: `git tag sdk-v<version>`
4. CI validates: `npm test --workspace @meritium/sdk`
