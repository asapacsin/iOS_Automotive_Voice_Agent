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

## [LRN-20261203-001] knowledge_gap

**Logged**: 2026-12-03T00:00:00Z
**Priority**: medium
**Status**: pending
**Area**: config

### Summary
The ai-native Stop hook reads only the checked-out branch's specs/work.json, so it keeps naming work done on an unmerged branch

### Details
On claude/cool-mccarthy-qq84zr (based on main) the Stop hook named T-095g as NEXT_ACTION at the end of every turn,
although T-095g is implemented on claude/youthful-curie-vuit5r (BLOCKED_EXTERNAL there) and the owner had stopped
that work. The frontier only sees main's registry, where T-095g is still NOT_RUN. The hook stops after
MAX_UNCHANGED_BLOCKS=3 unchanged blocks.

### Suggested Action
Before starting a NEXT_ACTION from the Stop hook, check `git branch -r --contains` / the other open branches for that
task id (`git log --all --oneline --grep <id>`); if it is built elsewhere, say so once and do not rebuild it.

### Metadata
- Source: conversation
- Related Files: .claude/settings.json, tools/ai-native/scripts/frontier.py, specs/work.json
- Tags: stop-hook, work-registry, branches
- Pattern-Key: harness.frontier_unmerged_branch
- Recurrence-Count: 1
- First-Seen: 2026-12-02
- Last-Seen: 2026-12-03

### Context Maintenance
- Decay-Type: reality
- Decay-Rate: medium (holds while frontier.py reads only the checked-out specs/work.json)
- Authority: tools/ai-native/scripts/frontier.py; Owner: repository owner
- Revalidation: invalid once T-095g reaches main or frontier.py looks at other branches; check when either changes
- Validation: verified; Last-Validated: 2026-12-03; Evidence: Stop hook output this session; T-095g commits on youthful-curie-vuit5r
- Disposition: retain; Application: proposed

---

## [LRN-20261203-002] correction

**Logged**: 2026-12-03T00:00:00Z
**Priority**: low
**Status**: pending
**Area**: docs

### Summary
A new AGENTS.md section was inserted above a section's last bullet, which moved that owner rule under the wrong heading

### Details
The self-improvement section was added after the AI-native "PASS" bullet, but the phone-test owner rule (2026-11-13)
was the next bullet of the same section, so it ended up under "## Self-improvement". Caught before commit and moved.

### Suggested Action
Add a new AGENTS.md section at the end of the file (or after the last bullet of the previous section), then read the
diff around the insertion point.

### Metadata
- Source: conversation
- Related Files: AGENTS.md
- Tags: agents-md, editing
- Pattern-Key: docs.section_insert_point
- Recurrence-Count: 1
- First-Seen: 2026-12-03
- Last-Seen: 2026-12-03

### Context Maintenance
- Decay-Type: decision
- Decay-Rate: slow
- Authority: AGENTS.md layout; Owner: repository owner
- Revalidation: none needed while AGENTS.md ends sections with owner-rule bullets
- Validation: verified; Last-Validated: 2026-12-03; Evidence: git diff of AGENTS.md before commit 6a36e59
- Disposition: retain; Application: proposed

---

## [LRN-20261206-001] correction

**Logged**: 2026-12-06
**Priority**: high
**Status**: pending
**Area**: language-packs

### Summary
Moving the words into per-language packs did not make the app bilingual: ~140 call sites still named `LanguagePack.zh`.

### Details
The owner saw 「已查3/11」 on screen in English mode. The packs (T-096a..f) hold every word, and the gates checked that
code holds no Chinese literals, but nothing checked WHICH pack code reads. `LanguagePack.zh.core.eventsProgress(...)`
passes every words-in-code gate. Display-side `ScreenText.localized` (zh text → catalog key) hides most of these on
screen, but only for placeholder-free texts, so any text with a number or name in it (「已查{done}/{total}」, route
rows, enroll sentences shown raw) leaked Chinese.

### Suggested Action
When a feature has two languages, gate the pack choice too: `scripts/gates/check_pack_global.py` (ratchet baseline,
only shrinks). In new code take the run's pack (`pack:` parameter or `L10n.pack` in the app), never `LanguagePack.zh`.
Before saying a language task is done, search the sources for `LanguagePack.zh` and look at every hit that is not
understanding-only.

### Metadata
- Source: user_feedback
- Related Files: scripts/gates/check_pack_global.py, Packages/NovaCore/Sources/NovaTools/Events/FindEventsExecutor.swift
- Tags: i18n, language-packs, gates
- Pattern-Key: i18n.hardcoded_pack
- Recurrence-Count: 1
- First-Seen: 2026-12-06
- Last-Seen: 2026-12-06

---

## [LRN-20261222-001] best_practice

**Logged**: 2026-12-22T23:30:00+08:00
**Priority**: high
**Status**: pending
**Area**: events

### Summary
A swallowed vendor error (`try?`) plus a "drop when not sure" rule turned a used-up free quota into "no events found" for 19 days.

### Details
`TavilyEventRun` read every venue/hour answer with `try?`. When `qwen3.5-omni-flash` began to answer 403 「Free quota
exhausted」, each event counted as "venue not sure" and was dropped. Nothing was logged. The records showed `kept=0` in every
search since 2026-12-03, and nobody looked. English mode added a second silent drop: 「Macau」 was compared with 澳门 as text.

### Suggested Action
A failed check is not a negative answer: count it apart, log it with its reason, and report a failed search when nothing could
be checked. Compare names across languages by one canonical name. After a phone test, read `kept=` in the records.

### Metadata
- Source: user_feedback
- Related Files: Packages/NovaCore/Sources/NovaTools/Events/TavilyEventRun.swift, Packages/NovaRealtime/Sources/NovaRealtime/Search/TavilyEvents.swift
- Tags: events, quota, silent-failure, i18n
- Pattern-Key: errors.swallowed_as_negative
- Recurrence-Count: 1
- First-Seen: 2026-12-22
- Last-Seen: 2026-12-22

---
