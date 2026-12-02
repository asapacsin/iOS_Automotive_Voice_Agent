# Unfinished work (stopped by the owner 2026-12-02)

Both patches apply on 4cc668b (`git apply --3way specs/wip/<file>`). Not gated, not reviewed.

- `T-096bc-unfinished.patch`: review fixes for T-096b ([System] notes into agent.json, gate rule narrowed) and
  T-096c (results/advice/spoken lines from the pack in English mode). Stopped while adding the spoken handoff lines.
- `T-096f-unfinished.patch`: rest of T-096f (claim words, place-query fillers, dates, map/weather language).
  Stopped while moving the voice and speech-model settings.

Status: T-095g, T-096a, T-096e Code PASS. T-096d, T-096g review fixes merged (18f7e33, gates PASS in its
worktree), re-check review not run. T-096b, T-096c, T-096f FAIL (fixes in these patches). T-096h not started.
