# Language packs (F-27, specs/features/language-packs.md)

One folder per language (`en`, `zh`). Every word the app uses comes from the active pack; code asks for a text by its
id. Every pack has the same ids and, per id, the same `{placeholders}`. Chinese in a non-`zh` pack only in an entry
marked `{"text": "…", "han": "<reason>"}` (prompts: first line `#han: <reason>`).

After an edit run `python3 scripts/codegen/language_packs.py`; it checks the packs and writes
`Packages/NovaCore/Sources/NovaKit/LanguagePack+Generated.swift`. `run_static.sh` fails when that file is stale.

| File | Holds |
|---|---|
| `pack.json` | code, name, BCP-47 tag, reply language, languages also understood |
| `screen.json` | texts on screen |
| `agent.json` | her base instruction per tone, her name, `[System]` notes, corrections |
| `tools.json` | tool and schema field descriptions |
| `results.json` | texts inside tool results (`next`, advice, `facts` labels, `what`); the `format.*`/`route.*` templates with `{placeholders}` (T-096f: a services.json value has none) |
| `spoken.json` | lines the app speaks itself |
| `prompts/<name>.txt` | whole prompts to other models (id `prompt.<name>`) |
| `phrases.json` | words the driver says (lists, written for the language; a list may be empty where the language has no such words) |
| `services.json` | service settings (speech models, voice, map options, formats) |
