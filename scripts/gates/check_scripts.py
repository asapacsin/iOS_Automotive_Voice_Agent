#!/usr/bin/env python3
"""F-09b §13 item 8: a tool result never carries a sentence for her to read out.

Scans Swift files in Packages/*/Sources and App for the script phrases. `--strict` makes findings fail; run_static.sh runs it strict from the end of stage 3 (T-031n).

`--root DIR` checks another tree (used by the gate self-tests).
"""
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
PHRASES = ["只说一句：", "只说这一句", "请如实说：", "请用户换个说法", "换个说法"]
# Item 7 allow-list: (path relative to the root, a substring of the allowed line).
ALLOW: list[tuple[str, str]] = [
    # Item 7: the tone confirmation (F-21 §17 item 3, T-034d) stays fixed; it must not promise a different voice.
    ("Packages/NovaCore/Sources/NovaAgent/Persona/SpeakingStyle.swift", 'let reply = "只说这一句：" + style.confirmation'),
    # The same line in the zh pack since T-096c (results.json `result.style.sayOnly`), generated into Swift.
    ("Packages/NovaCore/Sources/NovaKit/LanguagePack+Generated.swift", '"只说这一句：{line}"'),
    # The catalog's working line follows F-15b §50 item 5. It is an owner-facing deviation from F-09b §13 item 8
    # (not in the item 7 allow-list), to be recorded in STATUS (T-031n).
    ("Packages/NovaCore/Sources/NovaTools/Dispatch/ToolCatalog.swift", "public static let tripWorkingLine = "),
    # F-15b §58 item 4 (T-040zk): the edit's working line, exactly as §58 gives it (same deviation as above).
    ("Packages/NovaCore/Sources/NovaTools/Dispatch/ToolCatalog.swift", "public static let tripEditWorkingLine = "),
]


def findings(root: pathlib.Path) -> list[str]:
    files = sorted(root.glob("Packages/*/Sources/**/*.swift")) + sorted(root.glob("App/**/*.swift"))
    out = []
    for path in files:
        rel = path.relative_to(root).as_posix()
        for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            phrase = next((p for p in PHRASES if p in line), None)
            if phrase is None or any(rel == a and s in line for a, s in ALLOW):
                continue
            out.append(f"{rel}:{number}: {phrase}")
    return out


def main(argv: list[str]) -> int:
    root = ROOT
    strict = "--strict" in argv
    if "--root" in argv:
        root = pathlib.Path(argv[argv.index("--root") + 1]).resolve()
    found = findings(root)
    for line in found:
        print(f"check_scripts: {line}")
    mode = "strict" if strict else "report-only"
    print(f"check_scripts: {len(found)} finding(s) ({mode})")
    return 1 if strict and found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
