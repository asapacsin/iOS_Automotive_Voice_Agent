# Errors

Command failures, API errors, and unexpected behavior captured during development.

**Areas**: frontend | backend | infra | tests | docs | config
**Statuses**: pending | in_progress | resolved | wont_fix | promoted | promoted_to_skill

## Status Definitions

| Status | Meaning |
|--------|---------|
| `pending` | Not yet addressed |
| `in_progress` | Actively being worked on |
| `resolved` | Issue fixed (add Resolution block) |
| `wont_fix` | Decided not to address (reason in Resolution) |
| `promoted` | Elevated to CLAUDE.md, AGENTS.md, or copilot-instructions.md |
| `promoted_to_skill` | Extracted as a reusable skill |

Entry format: see the self-improvement skill's "Error Entry" section. IDs use `ERR-YYYYMMDD-XXX`.

---

## [ERR-20261203-001] swift_test_timing_flake

**Logged**: 2026-12-03T00:00:00Z
**Priority**: low
**Status**: pending
**Area**: tests

### Summary
NovaServices PhotonConnectionTests "Failed connections are retried..." failed once in the full run_all.sh, passed 5 of 5 alone

### Error
```
PhotonConnectionTests.swift:102:9: Expectation failed: (c.count → 1) == 2
```

### Context
- Command: scripts/gates/run_all.sh (Linux, Swift 6.1.2), with no Swift change on the branch
- The same filter (`swift test --filter PhotonConnection`) passed 5 times in a row; the next full run passed
- The test counts connections after real-time waits (3 s tries, 0.5 s pauses), so a loaded machine can miss one

### Suggested Fix
Before chasing a Swift failure in a Python-only change, rerun that test alone; if it passes, rerun the gates once and
note the flake. A lasting fix would drive the test with an injected clock instead of wall time.

### Metadata
- Reproducible: no
- Related Files: Packages/NovaServices (PhotonConnectionTests.swift)
- Pattern-Key: tests.timing_flake_full_run
- Recurrence-Count: 2
- First-Seen: 2026-12-03
- Last-Seen: 2026-12-04 (merge of skill-evolution into multi-language; passed 3 of 3 alone, next full run green)

---
