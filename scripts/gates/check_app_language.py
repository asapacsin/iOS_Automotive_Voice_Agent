#!/usr/bin/env python3
"""F-26 §5 item 2 (T-095a), rows 2 and 21: the app's screen text is in both languages.

- Every key of App/NovaDrive/Localizable.xcstrings and InfoPlist.xcstrings has a non-empty `zh-Hans` and `en` value.
- InfoPlist.xcstrings has the four usage descriptions; App/project.yml has none of them.
- No Swift string literal with a Han character is shown on screen outside the catalog and the `Phrasebook`: every such
  literal (comments skipped) in App/NovaDrive and in NovaCore's screen-text files is a catalog key or matches an entry
  of the allow-list (scripts/gates/app_language_allow.txt): `<path>: <literal text>  # why` or `<path>  # why`.
"""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
APP = "App/NovaDrive"
CATALOG = f"{APP}/Localizable.xcstrings"
INFOPLIST = f"{APP}/InfoPlist.xcstrings"
PROJECT = "App/project.yml"
ALLOW = "scripts/gates/app_language_allow.txt"
# NovaCore files whose text goes to the screen; their words come from the Phrasebook.
CORE_SCREEN = [
    "Packages/NovaCore/Sources/NovaNav/Trip/TripScreen.swift",
    "Packages/NovaCore/Sources/NovaKit/WorkProgress.swift",
]
USAGE = ["NSMicrophoneUsageDescription", "NSCameraUsageDescription", "NSContactsUsageDescription",
         "NSLocationWhenInUseUsageDescription"]
HAN = re.compile(r"[㐀-䶿一-鿿]")
PLACEHOLDER = re.compile(r"%(\d+\$)?(lld|ld|d|@|f|\.\d+f|u|llu)")


def literals(source: str) -> list[str]:
    """Every string literal's text (interpolations as `\\(…)`), comments skipped. Raw strings (#"…"#) included."""
    out, i, n = [], 0, len(source)
    while i < n:
        c = source[i]
        if source.startswith("//", i):
            i = source.find("\n", i)
            i = n if i < 0 else i
        elif source.startswith("/*", i):
            j = source.find("*/", i + 2)
            i = n if j < 0 else j + 2
        elif c == '"' or (c == "#" and source.startswith('#"', i)):
            hashes = 0
            while i < n and source[i] == "#":
                hashes += 1
                i += 1
            multi = source.startswith('"""', i)
            quote = '"""' if multi else '"'
            i += len(quote)
            end = quote + "#" * hashes
            start, depth = i, 0
            while i < n:
                if depth == 0 and source.startswith(end, i):
                    break
                if source[i] == "\\" and hashes == 0:
                    if source.startswith("\\(", i):
                        depth += 1
                        i += 2
                        continue
                    i += 2
                    continue
                if depth and source[i] == "(":
                    depth += 1
                elif depth and source[i] == ")":
                    depth -= 1
                i += 1
            out.append(source[start:i])
            i += len(end)
        else:
            i += 1
    return out


def shape(text: str) -> str:
    """Interpolations and format placeholders both become `%`, so `\\(n) 分钟` matches the key `%lld 分钟`."""
    text = re.sub(r"\\\((?:[^()]|\([^()]*\))*\)", "%", text)
    return PLACEHOLDER.sub("%", text)


def catalog_problems(path: pathlib.Path, rel: str) -> tuple[list[str], set[str]]:
    if not path.exists():
        return [f"{rel}: missing"], set()
    data = json.loads(path.read_text(encoding="utf-8"))
    out, keys = [], set()
    for key, entry in data.get("strings", {}).items():
        keys.add(key)
        locs = entry.get("localizations", {})
        for lang in ("zh-Hans", "en"):
            value = locs.get(lang, {}).get("stringUnit", {}).get("value", "")
            if not value.strip():
                out.append(f"{rel}: key {key!r} has no {lang} value")
    return out, keys


def allow_entries(root: pathlib.Path) -> tuple[set[str], set[tuple[str, str]]]:
    files, lines = set(), set()
    path = root / ALLOW
    if not path.exists():
        return files, lines
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.split("  #", 1)[0].rstrip()
        if not line or line.startswith("#"):
            continue
        if ": " in line:
            p, text = line.split(": ", 1)
            lines.add((p.strip(), text))
        else:
            files.add(line.strip())
    return files, lines


def problems(root: pathlib.Path = ROOT) -> list[str]:
    out, keys = catalog_problems(root / CATALOG, CATALOG)
    plist_out, plist_keys = catalog_problems(root / INFOPLIST, INFOPLIST)
    out += plist_out
    out += [f"{INFOPLIST}: no {k}" for k in USAGE if (root / INFOPLIST).exists() and k not in plist_keys]
    project = (root / PROJECT).read_text(encoding="utf-8") if (root / PROJECT).exists() else ""
    out += [f"{PROJECT}: {k} belongs in {INFOPLIST}" for k in USAGE if f"INFOPLIST_KEY_{k}" in project]
    shaped = {shape(k) for k in keys}
    allow_files, allow_lines = allow_entries(root)
    files = sorted((root / APP).glob("*.swift")) + [root / p for p in CORE_SCREEN]
    for f in files:
        rel = f.relative_to(root).as_posix()
        if rel in allow_files or not f.exists():
            continue
        for text in literals(f.read_text(encoding="utf-8")):
            if not HAN.search(text):
                continue
            if text in keys or shape(text) in shaped or (rel, text) in allow_lines:
                continue
            out.append(f"{rel}: Chinese text shown outside the catalog and Phrasebook: {text!r}")
    return out


def main(root: pathlib.Path = ROOT) -> int:
    found = problems(root)
    for p in found:
        print(p, file=sys.stderr)
    print("check_app_language: " + ("FAIL" if found else "OK"))
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
