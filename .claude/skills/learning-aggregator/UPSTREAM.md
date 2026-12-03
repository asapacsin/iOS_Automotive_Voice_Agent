# Upstream

Copied unchanged from [pskoett/pskoett-ai-skills](https://github.com/pskoett/pskoett-ai-skills) at commit
`d8fab5ed2e820d1ebc2d98132279a7fc768e55b6` (2026-11-29), directory `skills/learning-aggregator/`. MIT licence:
`LICENSE`. Added on the owner's request (2026-12-03): the outer loop's inspect step, a full gap report over
`.learnings/`.

| File | SHA-256 |
|------|---------|
| SKILL.md | f5fa36ad71ae6e45181b1be05a87d03658033c14c154ba6ec9f18c4134cd4af9 |

Not copied: `evals/`.

How it runs here:
- On demand (`/learning-aggregator`, or Claude may start it itself), read-only: it never writes `.learnings/`,
  AGENTS.md or a skill.
- The automatic part is `scripts/hooks/learning_candidates.py` at SessionStart, which applies the same grouping by
  `Pattern-Key` and the recurrence/30-day threshold and lists candidates. The distinct-task check, the approaching and
  stale lists and the gap classification stay with this skill.
- The `--deep` trace mode needs Entire, which is not installed, so it falls back to `.learnings/` only.
- `scripts/gates/check_secrets.py` skips `SKILL.md` (owner approved 2026-12-03): a YAML example in it sets pattern_key
  to a dotted pattern name (harden.input_validation), a false positive. The SHA-256 above, checked by
  `scripts/gates/tests/test_self_improvement.py`, keeps the skipped file from changing unseen.
