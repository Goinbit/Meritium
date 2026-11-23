# Active release waivers

`protocol-check.sh` recognizes an explicit waiver file at:

```
deploy/mainnet/waivers/active.md
```

Format (strict, one entry per line):

```
- M-06: <rationale>; owner: <name>; expires: <date or milestone>
```

Rules:
- Only items that appear as **FAIL** lines in `check-mainnet-blockers.sh` may be waived.
- Each waiver must include rationale, owner, and expiry/milestone.
- Waiving does NOT mark the blocker resolved in `deploy/MAINNET_BLOCKERS.md`; status must remain consistent.
- Prefer removing waivers over renewing them silently.

Example (not an approved waiver):

```
- M-06: temporary epoch-length workaround accepted for candidate window; owner: tech-lead; expires: validator-set boundary mechanism validated
```
