#!/usr/bin/env python3
"""F-27 §5 items 1-2 (T-096a), rows 1-2: the packs are consistent and code has no words.

1. Pack check: `scripts/codegen/language_packs.py --check` (same ids, same placeholders, no empty entry, Chinese in a
   non-`zh` pack only in `"han"` entries) and the generated Swift is current.
2. No words in code: a Swift string literal (comments skipped) with a Chinese character outside generated files
   (`*+Generated.swift`), `Eval/` folders, tests and the developer screens fails, unless its file is on the allow-list
   `scripts/gates/language_packs_allow.txt` (`<path>  <count>`). The list may only shrink (§6): a listed file may not
   hold more such literals than its count, a file whose count fell must have its count lowered, and a file at 0 must
   leave the list. When T-096f is done the list is empty and the gate is strict.
"""
from __future__ import annotations

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts" / "gates"))
sys.path.insert(0, str(ROOT / "scripts" / "codegen"))
import check_app_language  # noqa: E402
import language_packs  # noqa: E402

ALLOW = "scripts/gates/language_packs_allow.txt"
SOURCES = ["Packages/*/Sources/**/*.swift", "App/NovaDrive/**/*.swift"]
DEV_SCREENS = {"App/NovaDrive/AudioSpikeView.swift", "App/NovaDrive/ComfortEvalView.swift",
               "App/NovaDrive/RecorderView.swift", "App/NovaDrive/UITestDrive.swift"}
HAN = re.compile(r"[㐀-䶿一-鿿]")


def exempt(rel: str) -> bool:
    return rel.endswith("+Generated.swift") or "/Eval/" in rel or "/Tests/" in rel or rel in DEV_SCREENS


def counts(root: pathlib.Path) -> dict[str, int]:
    out: dict[str, int] = {}
    files: set[pathlib.Path] = set()
    for pattern in SOURCES:
        files |= set(root.glob(pattern))
    for f in sorted(files):
        rel = f.relative_to(root).as_posix()
        if exempt(rel):
            continue
        n = sum(1 for t in check_app_language.literals(f.read_text(encoding="utf-8")) if HAN.search(t))
        if n:
            out[rel] = n
    return out


def allow_list(root: pathlib.Path) -> dict[str, int]:
    out: dict[str, int] = {}
    path = root / ALLOW
    if not path.exists():
        return out
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.split("#", 1)[0].strip()
        if not line:
            continue
        rel, _, n = line.rpartition(" ")
        out[rel.strip()] = int(n)
    return out


def problems(root: pathlib.Path = ROOT) -> list[str]:
    out: list[str] = []
    try:
        packs = language_packs.load_all(root)
        out += [f"pack check: {p}" for p in language_packs.check(packs)]
        if not out:
            generated = root / language_packs.OUT
            if not generated.exists() or generated.read_text(encoding="utf-8") != language_packs.generate(packs):
                out.append(f"{language_packs.OUT} is stale; run scripts/codegen/language_packs.py")
    except (language_packs.PackError, ValueError) as e:
        out.append(f"pack check: {e}")
    found, allowed = counts(root), allow_list(root)
    for rel, n in sorted(found.items()):
        if rel not in allowed:
            out.append(f"{rel}: {n} Swift literal(s) with Chinese; the words belong in a language pack (F-27 §2)")
        elif n > allowed[rel]:
            out.append(f"{rel}: {n} Chinese literals, allow-list has {allowed[rel]} (the list may only shrink)")
        elif n < allowed[rel]:
            out.append(f"{rel}: {n} Chinese literals, lower its allow-list count from {allowed[rel]} to {n}")
    for rel in sorted(set(allowed) - set(found)):
        out.append(f"{ALLOW}: {rel} has no Chinese literal left; remove it from the list")
    return out


def main(root: pathlib.Path = ROOT) -> int:
    found = problems(root)
    for p in found:
        print(p, file=sys.stderr)
    print("check_language_packs: " + ("FAIL" if found else "OK"))
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
