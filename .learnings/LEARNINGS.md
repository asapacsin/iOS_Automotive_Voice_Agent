# Learnings

Corrections, insights, and knowledge gaps captured during development.

**Categories**: correction | knowledge_gap | best_practice
**Areas**: frontend | backend | infra | tests | docs | config
**Statuses**: pending | in_progress | resolved | wont_fix | promoted | promoted_to_skill

Every saved entry, including a one-off pending learning, includes:

```markdown
### Context Maintenance
- Decay-Type: reality | decision | dependency | relevance | unknown
- Decay-Rate: fast | medium | slow | durable | unknown (brief basis)
- Authority: source or unknown; Owner: known role or unknown
- Revalidation: method; invalidating triggers; when to check; unavailable-source behavior
- Validation: pending | verified | unresolved; Last-Validated: date or none; Evidence: checked source or none
- Disposition: unassessed | retain | revise | externalize | retire; Application: proposed | applied
```

Classify at capture; do not mark a claim verified merely because it was logged.
Review unpromoted entries too. Review alone does not add recurrence or justify
retirement. See `references/context-maintenance.md` in the self-improvement skill.

## Status Definitions

| Status | Meaning |
|--------|---------|
| `pending` | Not yet addressed |
| `in_progress` | Actively being worked on |
| `resolved` | Issue fixed or knowledge integrated |
| `wont_fix` | Decided not to address (reason in Resolution) |
| `promoted` | Elevated to CLAUDE.md, AGENTS.md, or copilot-instructions.md |
| `promoted_to_skill` | Extracted as a reusable skill |

## Skill Extraction Fields

When a learning is promoted to a skill, add these fields:

```markdown
**Status**: promoted_to_skill
**Skill-Path**: skills/skill-name
```

Example:
```markdown
## [LRN-20250115-001] best_practice

**Logged**: 2025-01-15T10:00:00Z
**Priority**: high
**Status**: promoted_to_skill
**Skill-Path**: skills/docker-m1-fixes
**Area**: infra

### Summary
Docker build fails on Apple Silicon due to platform mismatch
...
```

---

## [LRN-20261202-001] knowledge_gap

**Logged**: 2026-12-02T15:00:00Z
**Priority**: high
**Status**: pending
**Area**: tests

### Summary
Green Linux gates say nothing about App/: a changed NovaCore API can break the iOS build unseen

### Details
scripts/gates/run_all.sh builds and tests NovaCore, NovaRealtime and NovaServices only; App/ (SwiftUI) is compiled
only by Codemagic. On claude/youthful-curie-vuit5r the gates passed (NovaCore 1324, NovaRealtime 94, NovaServices 123)
while App/ had two compile errors: `$0` inside a closure with a named parameter (AgentRuntime.swift:293) and a caller
left on the old `PersonaInstruction.build(base:style:)` (ComfortEvalView.swift:92, `pack:` became required).

### Suggested Action
When a NovaCore/NovaServices public signature changes, grep App/ for every caller and update it in the same commit.
For a Swift construct you are unsure of in App/, typecheck a small copy with the Linux swiftc (it gives the same
diagnostic for non-SwiftUI code). Treat "Code PASS" as not covering App/ until Codemagic builds it.

### Metadata
- Source: conversation
- Related Files: scripts/gates/run_all.sh, App/NovaDrive/AgentRuntime.swift, App/NovaDrive/ComfortEvalView.swift
- Tags: gates, app-build, review
- Pattern-Key: gates.app_not_compiled
- Recurrence-Count: 1
- First-Seen: 2026-12-02
- Last-Seen: 2026-12-02

### Context Maintenance
- Decay-Type: reality
- Decay-Rate: medium (holds until the gates compile App/ or a Linux App typecheck is added)
- Authority: scripts/gates/run_all.sh; Owner: repository owner
- Revalidation: read run_all.sh for an App/ build step; invalid once one exists; check when the gate scripts change
- Validation: verified; Last-Validated: 2026-12-02; Evidence: gates log of youthful-curie-vuit5r and swiftc 6.1.2 typecheck
- Disposition: retain; Application: proposed

---
