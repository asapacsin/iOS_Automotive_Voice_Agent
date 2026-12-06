#!/usr/bin/env python3
"""F-27 §5 item 2 (owner 2026-12-06, T-096i): no text in code. Every word the app shows, says or sends to a model is a
pack entry read through the run's pack (F-27 §4 item 2); code holds no text of its own, in either language.

Checked in Swift under App/NovaDrive and Packages/*/Sources (generated files, tests, `Eval/` and the developer screens
are not checked, as in check_language_packs.py). Each finding has a kind:
- `pack`: `LanguagePack.zh` / `LanguagePack.en` named in code (the run's pack comes from `LanguagePack.of(language)`
  or a `pack:` parameter; in the app `L10n.pack`).
- `punct`: a string literal with full-width punctuation or CJK quotes (，。、：；！？（）「」『』《》～… “” ‘’):
  separators and brackets are pack entries too, or English mode shows 「Huadu，150 km」. (A literal with a Chinese
  character fails check_language_packs.py already.)
- `english`: a string literal that reads as an English sentence (three or more words, a space, no `=`), outside log
  and record lines, catalog keys and `name key=value` lines.
Not findings: catalog keys (`drive.km \\(...)`), log and record lines, identifiers, codes, URLs, HTTP headers, date
patterns and product names, and any line marked `// T-096i: <why>` on the line or the line above. The mark is for
understanding-only uses (matching what the driver said or a source returned against every pack, F-27 §4 item 3), the
zh→pack table of `ResultLanguage`, the 中文 label of the language picker and similar; it says why.

Ratchet: the findings present when a kind came in are listed in pack_global_baseline.txt (`kind|path|code`, no line
numbers). They are T-096i's remaining work; T-096i is done when the list is empty. A new finding fails.
`--write-baseline` rewrites the list keeping only entries still found (it never adds one); `--seed` adds the current
findings (only when a new kind comes in, with the spec change that adds it).
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
MARK = "// T-096i:"
BASELINE = ROOT / "scripts" / "gates" / "pack_global_baseline.txt"
DEV_SCREENS = {"App/NovaDrive/AudioSpikeView.swift", "App/NovaDrive/ComfortEvalView.swift",
               "App/NovaDrive/RecorderView.swift", "App/NovaDrive/UITestDrive.swift",
               "Packages/NovaRealtime/Sources/NovaRealtime/Recorder/GeminiRecorder.swift"}

PACK = re.compile(r"\bLanguagePack\.(zh|en)\b")
LITERAL = re.compile(r'"(?:[^"\\]|\\.)*"')
INTERPOLATION = re.compile(r"\\\((?:[^()]|\([^()]*\))*\)")
PUNCT = re.compile("[　-〿！-｠“”‘’…]")
HAN = re.compile("[㐀-䶿一-鿿]")
WORD = re.compile(r"\b[A-Za-z]{2,}\b")
# A catalog key (`drive.km`, `settings.qwenQuotaUsedUp \(...)`) or a log event name (`connNotice show=...`).
KEY = re.compile(r"^[a-z][A-Za-z0-9]*(\.[A-Za-z0-9]+)+(\s|$)")
LOG_LINE = re.compile(r"RuntimeLog|onLine\(|onLog\(|\blog\(|\.notice\(|\.debug\(|\.info\(|\.error\(|\.fault\(|print\("
                      r"|fatalError|precondition|assert|\brecord\b|Diagnostic|\.submit\(|[lL]ine\(|emit\(|URL\(|https?:"
                      # A vendor's own error text matched, never shown: `.contains("session not found")`.
                      r"|\.contains\(|version = ")
# HTTP headers, date patterns and product names that are not text of the app.
NOT_TEXT = re.compile(r"^(Accept|Accept-Encoding|User-Agent|Content-Type|Authorization)(:|$)|^[yMdHhmsaEZ ,.:'-]+$"
                      r"|^(Gemini|Qwen|Tavily|Nova)\b[\w .-]*$")


def files():
    for base in [ROOT / "App" / "NovaDrive", *sorted((ROOT / "Packages").glob("*/Sources"))]:
        for p in sorted(base.rglob("*.swift")):
            rel = p.relative_to(ROOT).as_posix()
            if p.name.endswith("Generated.swift") or "/Eval/" in rel or rel in DEV_SCREENS:
                continue
            yield p, rel


def english(body: str) -> bool:
    text = INTERPOLATION.sub(" ", body)
    if "=" in text or " " not in text.strip() or KEY.match(text) or NOT_TEXT.match(text.strip()):
        return False
    return len(WORD.findall(text)) >= 3


def findings(line: str) -> list[str]:
    code = line.split("//", 1)[0] if '"' not in line else line
    if code.lstrip().startswith("//"):
        return []
    kinds = []
    if PACK.search(code):
        kinds.append("pack")
    literals = [m.group(0)[1:-1] for m in LITERAL.finditer(code)]
    if any(PUNCT.search(s) and not HAN.search(s) for s in literals):
        kinds.append("punct")
    if not LOG_LINE.search(code) and any(english(s) for s in literals):
        kinds.append("english")
    return kinds


def main() -> int:
    known = set()
    if BASELINE.exists():
        known = {l for l in BASELINE.read_text(encoding="utf-8").splitlines() if l and not l.startswith("#")}
    found, bad = set(), []
    for p, rel in files():
        lines = p.read_text(encoding="utf-8").splitlines()
        for i, line in enumerate(lines):
            if MARK in line or (i > 0 and MARK in lines[i - 1]):
                continue
            for kind in findings(line):
                key = f"{kind}|{rel}|{line.strip()}"
                found.add(key)
                if key not in known:
                    bad.append(f"{kind} {rel}:{i + 1}: {line.strip()[:140]}")
    if "--write-baseline" in sys.argv:
        keep = found if "--seed" in sys.argv else found & known
        BASELINE.write_text("# check_pack_global.py baseline (T-096i remaining work; only shrinks; done when empty)\n"
                            + "".join(k + "\n" for k in sorted(keep)), encoding="utf-8", newline="\n")
        print(f"check_pack_global: baseline written ({len(keep)})")
        return 0
    for b in bad:
        print(f"check_pack_global: {b}")
    if bad:
        print(f"check_pack_global: FAIL: {len(bad)} text(s) in code; put the words in the packs and read them through "
              f"the run's pack (F-27 §5 item 2), or add `{MARK} <why>` for an understanding-only use")
        return 1
    counts = {k: sum(1 for x in known if x.startswith(k + "|")) for k in ("pack", "punct", "english")}
    print("check_pack_global: OK (T-096i left: " + ", ".join(f"{k} {n}" for k, n in counts.items()) + ")")
    return 0


if __name__ == "__main__":
    sys.exit(main())
