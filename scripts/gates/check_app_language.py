#!/usr/bin/env python3
"""F-26 §5 item 2 (T-095a), rows 2 and 21: the app's screen text is in both languages.

- Every key of App/NovaDrive/Localizable.xcstrings and InfoPlist.xcstrings has a non-empty `zh-Hans` and `en` value.
- InfoPlist.xcstrings has the four usage descriptions in both languages; App/project.yml keeps each key (iOS needs it
  in Info.plist) with the zh-Hans text (row 21 as amended 2026-12-02).
- No Swift string literal with a Han character is shown on screen outside the catalog and the `Phrasebook`: every such
  literal (comments skipped) in App/NovaDrive and in NovaCore's screen-text files is a catalog key, the `zh` text of a
  screen id (F-27 T-096e: `ScreenText.localized` maps it to its id), or matches an entry of the allow-list
  (scripts/gates/app_language_allow.txt): `<path>: <literal text>  # why` or `<path>  # why`. Generated files
  (`*Generated.swift`, written from the packs) are skipped.
- F-26 §9 items 5 and 8 (T-095g), row 29: project.yml's development language is `en` and each usage description holds
  the English text; no catalog lookup in App/NovaDrive (`Text("…"`, `Button("…"`, `Label("…"`, `Toggle("…"`,
  `Picker("…"`, `LabeledContent("…"`, `Section("…"`, `.navigationTitle("…"`, `.confirmationDialog("…"`, `.alert("…"`,
  `String(localized: "…"`) whose string is a catalog key lacks `bundle:`.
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
ZH_SCREEN = "specs/contracts/languages/zh/screen.json"  # F-27 (T-096e): the catalog's source
# NovaCore files whose text goes to the screen; their words come from the Phrasebook.
CORE_SCREEN = [
    "Packages/NovaCore/Sources/NovaNav/Trip/TripScreen.swift",
    "Packages/NovaCore/Sources/NovaKit/WorkProgress.swift",
    # Review of T-095a (2026-12-02): the HUD, the background-work caption, and the connection notices
    # texts were shown in Chinese in English mode; their files are checked too. TripPlan.swift's day labels are item
    # 10's (T-095f) and join the list with it.
    "Packages/NovaCore/Sources/NovaNav/HUD/HUDPanelModel.swift",
    "Packages/NovaCore/Sources/NovaKit/BackgroundWork.swift",
    "Packages/NovaCore/Sources/NovaKit/ConnectionNotice.swift",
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
    """Interpolations and format placeholders both become `%`, so `\\(n) 分钟` matches the key `%lld 分钟`; a key's `%%`
    is a literal percent sign."""
    out, i = [], 0
    while i < len(text):
        if text.startswith("\\(", i):
            depth, i = 1, i + 2
            while i < len(text) and depth:
                depth += {"(": 1, ")": -1}.get(text[i], 0)
                i += 1
            out.append("\x00")
        else:
            out.append(text[i])
            i += 1
    text = "".join(out).replace("%%", "\x01")
    return PLACEHOLDER.sub("\x00", text).replace("\x01", "%").replace("\x00", "%@")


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


LOOKUP = re.compile(r'\b(?:Text|NavigationLink|accessibilityLabel|Button|Label|Toggle|Picker|LabeledContent|Section|navigationTitle|confirmationDialog|alert)\("'
                    r'|\bString\(localized: "')


def literal_end(source: str, i: int) -> int:
    """Index just past the literal whose opening quote is at `i`; nested literals inside `\\(…)` are skipped."""
    i, depth = i + 1, 0
    while i < len(source):
        c = source[i]
        if depth == 0 and c == '"':
            return i + 1
        if c == "\\":
            depth += source.startswith("\\(", i)
            i += 2
            continue
        if depth and c == '"':
            i = literal_end(source, i)
            continue
        if depth and c == "(":
            depth += 1
        elif depth and c == ")":
            depth -= 1
        i += 1
    return i


def lookups_without_bundle(root: pathlib.Path, keys: set[str], shaped: set[str]) -> list[str]:
    """§9 item 8: a catalog lookup in App/NovaDrive whose literal is a catalog key and has no `bundle:` right after it
    (or, for a non-`Text` control, is not wrapped in `String(localized: …, bundle:)`)."""
    out = []
    for f in sorted((root / APP).rglob("*.swift")):
        rel = f.relative_to(root).as_posix()
        source = f.read_text(encoding="utf-8")
        for m in LOOKUP.finditer(source):
            line_start = source.rfind("\n", 0, m.start()) + 1
            if source[line_start:m.start()].lstrip().startswith("//"):
                continue
            q = m.end() - 1
            end = literal_end(source, q)
            text = source[q + 1:end - 1]
            if not (text in keys or shape(text) in shaped):
                continue
            if re.match(r"\s*,\s*bundle:", source[end:end + 40]):
                continue
            line = source.count("\n", 0, m.start()) + 1
            out.append(f"{rel}:{line}: catalog lookup without bundle: {text!r} (F-26 §9 item 8)")
    return out


def problems(root: pathlib.Path = ROOT) -> list[str]:
    out, keys = catalog_problems(root / CATALOG, CATALOG)
    plist_out, plist_keys = catalog_problems(root / INFOPLIST, INFOPLIST)
    out += plist_out
    out += [f"{INFOPLIST}: no {k}" for k in USAGE if (root / INFOPLIST).exists() and k not in plist_keys]
    project = (root / PROJECT).read_text(encoding="utf-8") if (root / PROJECT).exists() else ""
    # Row 21 (amended), §9 item 5: iOS needs each key in Info.plist; project.yml's base text equals the catalog's en value.
    plist = json.loads((root / INFOPLIST).read_text(encoding="utf-8")) if (root / INFOPLIST).exists() else {}
    for k in USAGE:
        m = re.search(rf"^\s*INFOPLIST_KEY_{k}:\s*(.+?)\s*$", project, re.M)
        en = plist.get("strings", {}).get(k, {}).get("localizations", {}).get("en", {}).get("stringUnit", {}).get("value")
        if not m:
            out.append(f"{PROJECT}: no INFOPLIST_KEY_{k} (iOS needs the key in Info.plist)")
        elif en is not None and m.group(1) != en:
            out.append(f"{PROJECT}: INFOPLIST_KEY_{k} differs from the en value in {INFOPLIST}")
    if project and not re.search(r"^\s*developmentLanguage:\s*en\s*$", project, re.M):
        out.append(f"{PROJECT}: developmentLanguage is not en (F-26 §9 item 5)")
    shaped = {shape(k) for k in keys}
    out += lookups_without_bundle(root, keys, shaped)
    zh_path = root / ZH_SCREEN
    zh_entries = json.loads(zh_path.read_text(encoding="utf-8")).values() if zh_path.exists() else []
    zh_texts = {t for t in (v.get("text") if isinstance(v, dict) else v for v in zh_entries) if isinstance(t, str)}
    allow_files, allow_lines = allow_entries(root)
    files = sorted((root / APP).rglob("*.swift")) + [root / p for p in CORE_SCREEN]
    for f in files:
        rel = f.relative_to(root).as_posix()
        if rel in allow_files or not f.exists() or rel.endswith("Generated.swift"):
            continue
        for text in literals(f.read_text(encoding="utf-8")):
            if not HAN.search(text):
                continue
            if text in keys or shape(text) in shaped or text in zh_texts or (rel, text) in allow_lines:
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
