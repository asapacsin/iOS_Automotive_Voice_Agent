#!/usr/bin/env python3
"""F-08 §14, F-01 §14 item 2, F-26 row 9: every token of the wake and stop KWS lines must be in the KWS model's tokens.
F-27 §4 item 1 (T-096f): the lines are the packs' `wake.kwsTokens` and `stop.kwsTokens` (phrases.json), one line per
text of `wake.forms` / `stop.phrases`; each pack is checked against its model's token list (MODELS).

`--root DIR` checks another tree (used by the gate self-tests).
"""
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
LANGS = "specs/contracts/languages"
# Pack code → the bundled KWS model's token list. A pack without a model here fails (a new language needs its model).
MODELS = {"zh": "scripts/sherpa/kws-tokens.txt", "en": "scripts/sherpa/kws-en-tokens.txt"}
LINES = {"wake": ("wake.forms", "wake.kwsTokens"), "stop": ("stop.phrases", "stop.kwsTokens")}


def entry(data: dict, ident: str):
    value = data.get(ident)
    return value.get("text") if isinstance(value, dict) else value


def main(argv: list[str]) -> int:
    root = ROOT
    if argv[:1] == ["--root"]:
        root = pathlib.Path(argv[1]).resolve()
    failed = False
    counts = []
    folders = sorted(p for p in (root / LANGS).iterdir() if p.is_dir()) if (root / LANGS).is_dir() else []
    if not folders:
        print(f"check_kws_tokens: no packs in {LANGS}")
        return 1
    for folder in folders:
        code = folder.name
        rel = f"{LANGS}/{code}/phrases.json"
        if code not in MODELS:
            print(f"check_kws_tokens: {code}: no KWS model token list for this pack (MODELS)")
            failed = True
            continue
        try:
            data = json.loads((folder / "phrases.json").read_text(encoding="utf-8"))
        except (OSError, ValueError) as e:
            print(f"check_kws_tokens: {rel}: {e}")
            failed = True
            continue
        vocab = {line.split()[0] for line in (root / MODELS[code]).read_text(encoding="utf-8").splitlines() if line.strip()}
        for what, (texts_id, tokens_id) in LINES.items():
            texts, lines = entry(data, texts_id), entry(data, tokens_id)
            if not isinstance(texts, list) or not isinstance(lines, list) or not lines:
                print(f"check_kws_tokens: {rel}: no {tokens_id} lines")
                failed = True
                continue
            if len(texts) != len(lines):
                print(f"check_kws_tokens: {rel}: {len(texts)} {texts_id} but {len(lines)} {tokens_id}")
                failed = True
            for text, line in zip(texts, lines):
                for tok in line.split():
                    if tok not in vocab:
                        print(f"check_kws_tokens: {code} {what}: {text}: token {tok!r} not in {MODELS[code]}")
                        failed = True
            counts.append(f"{len(lines)} {code} {what}")
    if failed:
        return 1
    print(f"check_kws_tokens: {', '.join(counts)}, all tokens in KWS vocabulary")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
