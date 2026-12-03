# Upstream

Copied unchanged from [pskoett/pskoett-ai-skills](https://github.com/pskoett/pskoett-ai-skills) at commit
`d8fab5ed2e820d1ebc2d98132279a7fc768e55b6` (2026-11-29), directory `skills/self-improvement/`. MIT licence: `LICENSE`.
Added on the owner's request (2026-12-02): a community self-improvement skill that runs without being called and
leaves candidates for the owner to approve.

| File | SHA-256 |
|------|---------|
| SKILL.md | 80850c9c6a4ed89514335d9df0b99c7bd33c4dec606b625f21d476b1ab4889bb |
| assets/LEARNINGS.md | 1bdab3d3f6191afef90fc4706ed6479547460c2625dd472e83e9b341295b6a54 |
| assets/ERRORS.md | 1f71d62175f235a424beb10b65d0eebac959a58fbe8654f4993106c9168d94ca |
| assets/FEATURE_REQUESTS.md | bad411d2a5608e2e59f1af8235026a03488d2b2cdc42f0ac4a2d9c32e7d4cdbb |
| references/installation.md | b601acbec94b9f476c48f31b37a26ba50ebd2542cc402164eb34e1d6e36c42ca |
| references/context-maintenance.md | 2dc1da66c4bf9dae972be2445e25f0f617bdfbc61cf7e9113dea310a6e101ee8 |
| references/hooks-setup.md | 41cadeca39c73e997400b1010731e3033a4452d1d6888931b0fdca90a23293b4 |
| scripts/activator.sh | a751d91466c8c966f01ac32795871ceff0d1e177c7c186ca4201f962a5cc9be4 |
| scripts/error-detector.sh | ef038aaa73378b4bc187ca01ab7cb729983ed5769c848f85bf7da9ccd0905219 |

Not copied (read them upstream if needed): `assets/SKILL-TEMPLATE.md` and `scripts/extract-skill.sh` (skill extraction,
which needs the owner's explicit approval anyway), `references/amp-setup.md`, `references/examples.md`,
`assets/claude-hooks.json` (plugin form; the hooks are registered in `.claude/settings.json` instead).

How it runs here (no one calls it):
- `UserPromptSubmit` → `scripts/activator.sh`: a short reminder to log what was learned to `.learnings/`.
- `PostToolUseFailure` (Bash) → `scripts/error-detector.sh claude-code`: a reminder to log an unexpected failure, and
  to run the `self-healing` skill (.claude/skills/self-healing) for active recovery.
- `SessionStart` → `scripts/hooks/learning_candidates.py` (ours, not upstream): lists the `.learnings/` patterns
  (grouped by `Pattern-Key`, including verified heals from HEALS.md) that meet SKILL.md's promotion rule as
  candidates, using the grouping of the `learning-aggregator` skill (.claude/skills/learning-aggregator: the full
  report, on demand). Promotion to `AGENTS.md` or a skill is only proposed as a diff; the owner approves before
  anything is written (SKILL.md "How to Promote" step 3).
