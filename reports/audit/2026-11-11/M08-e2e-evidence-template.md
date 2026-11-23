# M-08 E2E Evidence Template

- Date:
- Executor:
- Environment (host/IP/provider):
- Repo commit:
- monad-fork/monad commit:
- monad-fork/monad-bft commit:
- Network (devnet/testnet/local):
- Chain ID:
- RPC URL:

## Criteria Checklist

| # | Criterion | Result (PASS/FAIL/N/A) | Evidence |
|---|---|---|---|
| 1 | Linux x86 build completed |  | build.log |
| 2 | Agent sync/read unit tests passed |  | unit-tests.log |
| 3 | Agent registration/write tx confirmed on-chain |  | tx hash, block |
| 4 | 0x0101 read returns expected value for registered agent |  | rpc-calls |
| 5 | New agent queryable without RPC restart (or documented behavior) |  | runtime-steps.md |
| 6 | Persistence/restart behavior verified (if in scope) |  | runtime-steps.md |

## Commands Executed
```bash
# paste exact commands
```

## Key Observations
- 

## Deviations / Risks
- 

## Recommendation
- [ ] Mark M-08 RESOLVED in `deploy/MAINNET_BLOCKERS.md`
- [ ] Keep CODE COMPLETE / TRACKED (explain)

## Attachments
- env.txt
- build.log
- unit-tests.log
- rpc-calls.jsonl
- screenshots (optional)
