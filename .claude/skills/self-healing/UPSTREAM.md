# Upstream

Copied unchanged from [pskoett/pskoett-ai-skills](https://github.com/pskoett/pskoett-ai-skills) at commit
`d8fab5ed2e820d1ebc2d98132279a7fc768e55b6` (2026-11-29), directory `skills/self-healing/`. MIT licence: `LICENSE`.
Added on the owner's request (2026-12-03, "continue the set up skill evolution"): the self-improvement skill hands
active runtime recovery to this skill, and this skill files verified heals to `.learnings/HEALS.md`.

| File | SHA-256 |
|------|---------|
| SKILL.md | f076ce98f5f8cdfb5eaeeac3a0036d55714c182c8f32684f016967bfa2b6e180 |
| references/examples.md | 74c768a0b412c45a7b3abc43bca1bdc12a03ed2c7030c642726463579b6f51ae |
| references/hooks.md | 4497f9ca927f33e8765c993e749a0352f8888f2e94e8e6f53f4c75671f0a3867 |
| references/interop-with-self-improvement.md | b2d212f3af33bbff13fa631a0024c765fa3e537ee3705e25d75fd789f7ad37d4 |
| references/pipeline-integration.md | e5eb1c2bf0a7bd1338b89a05523b0f9ba999d767221b8a94f311da6d21e751ed |
| scripts/detect-failure.sh | 498b7a34883c34ec6fd732c0f0c3095aa2c10194fb1407b5176075e88cf0259b |
| scripts/find-similar-heals.sh | 7a4fa660090f696544eb4136f94bfdd9e5ad6dc4dec03855d8a13e5ac7d749fe |
| scripts/new-heal.sh | d95f7c6cbfe4e475b61a29d0b6a7982002f94e568ee3fb9a18ea3af6a3e548b1 |

Not copied: `evals/` (upstream benchmark fixtures, including a package.json and a pnpm lockfile).

How it runs here:
- No hook of its own. self-improvement's `error-detector.sh` (`PostToolUseFailure`, Bash) already sends active
  recovery here, and `references/hooks.md` calls a second failure reminder unnecessary. `detect-failure.sh` is kept
  unchanged but is not registered.
- File a heal from the repo root: `.claude/skills/self-healing/scripts/new-heal.sh <name> [trigger]`; search first with
  `.claude/skills/self-healing/scripts/find-similar-heals.sh`. The script creates `.learnings/HEALS.md`; do not create
  a header-only one: upstream `new-heal.sh` line 25 (`grep -c ... || echo 0`) then yields "0\n0" and fails.
- `scripts/hooks/learning_candidates.py` (SessionStart) counts `verified` heals toward promotion candidates.
