**Applied 2026-12-22** on branch t096i-no-text-in-code (commits 019bf5f and after); the patches are kept for history only.

# Unfinished work (stopped by the owner 2026-12-06)

T-096i (F-27 §5 item 2, no text in code) was split into three parallel parts by package. The owner stopped them
before they finished. Each patch is that part's uncommitted work against base `d4a2104`. None was compiled, tested
or reviewed, and none is applied on this branch. Generated files (`*+Generated.swift`, `*.xcstrings`) are left out:
`python3 scripts/codegen/language_packs.py` rebuilds them from the pack JSON in the patch.

| Patch | Scope (pack_global_baseline.txt lines) |
| --- | --- |
| T-096i-NovaNav-NovaPorts-unfinished.patch | Packages/NovaCore/Sources/NovaNav, NovaPorts |
| T-096i-NovaTools-NovaAgent-NovaKit-unfinished.patch | Packages/NovaCore/Sources/NovaTools, NovaAgent, NovaKit |
| T-096i-Voice-Services-Realtime-App-unfinished.patch | NovaVoice, NovaServices, NovaRealtime, NovaPlatform, NovaAsrSherpa, App |

To resume: `git apply --3way specs/wip/<patch>` on a branch, then regenerate (`scripts/codegen/language_packs.py`
regenerates the pack outputs; conflicts in generated files are resolved by regenerating), shrink the baseline
(`check_pack_global.py --write-baseline`), and run `scripts/gates/run_all.sh` under a timeout. The parts each add pack
entries to the same JSON files, so apply them one at a time.
