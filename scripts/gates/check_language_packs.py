#!/usr/bin/env python3
"""F-27 §5 item 2 (T-096a), row 2: no words in code. A Swift string literal with a Chinese character (comments
skipped) fails, outside generated files (`*Generated.swift`), `Eval/` folders, tests and the developer screens.

Until the move of F-27 §6 is done (T-096b-f), scripts/gates/language_packs_allow.txt lists the files that may still
have such literals, one `<path>  <count>` per line: the file may have at most `<count>` Chinese literals. The list may
only shrink: a file not listed, or over its count, fails; a file under its count passes with a note to lower it (so
parallel moves do not have to edit the same lines). `--tighten` rewrites the list to the current counts (drops zeros).
T-096f empties the list and the gate is strict.
"""
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from check_app_language import HAN, literals  # noqa: E402  (same literal scanner and Han ranges)

ROOT = pathlib.Path(__file__).resolve().parents[2]
ALLOW = "scripts/gates/language_packs_allow.txt"
SCOPES = ["App/NovaDrive", "App/NovaDriveAssets", "Packages"]
# Developer screens: not shown to the driver in normal use (the debug views of check_app_language's allow-list).
DEV_SCREENS = {"App/NovaDrive/AudioSpikeView.swift", "App/NovaDrive/ComfortEvalView.swift",
               "App/NovaDrive/RecorderView.swift", "App/NovaDrive/UITestDrive.swift"}


def in_scope(rel: str) -> bool:
    parts = rel.split("/")
    if rel in DEV_SCREENS or rel.endswith("Generated.swift") or "Eval" in parts or ".build" in parts:
        return False
    # Packages/<P>/Sources/... only (tests, Package.swift and plugins are not app code).
    return not rel.startswith("Packages/") or (len(parts) > 3 and parts[2] == "Sources")


def counts(root: pathlib.Path = ROOT) -> dict[str, int]:
    out = {}
    for scope in SCOPES:
        for f in sorted((root / scope).rglob("*.swift")):
            rel = f.relative_to(root).as_posix()
            if not in_scope(rel):
                continue
            n = sum(1 for t in literals(f.read_text(encoding="utf-8")) if HAN.search(t))
            if n:
                out[rel] = n
    return out


def allowed(root: pathlib.Path = ROOT) -> tuple[dict[str, int], list[str]]:
    out, problems = {}, []
    path = root / ALLOW
    for i, raw in enumerate(path.read_text(encoding="utf-8").splitlines() if path.exists() else [], 1):
        line = raw.split("#", 1)[0].strip()
        if not line:
            continue
        parts = line.split()
        if len(parts) != 2 or not parts[1].isdigit():
            problems.append(f"{ALLOW}:{i}: expected `<path>  <count>`")
            continue
        out[parts[0]] = int(parts[1])
    return out, problems


def check(root: pathlib.Path = ROOT) -> tuple[list[str], list[str]]:
    """(problems, notes)."""
    allow, problems = allowed(root)
    notes = []
    found = counts(root)
    for rel, n in sorted(found.items()):
        cap = allow.get(rel)
        if cap is None:
            problems.append(f"{rel}: {n} Swift literal(s) with Chinese; words come from the packs "
                            f"(specs/contracts/languages/, F-27 §5 item 2)")
        elif n > cap:
            problems.append(f"{rel}: {n} Swift literal(s) with Chinese, over the {cap} in {ALLOW} (it may only shrink)")
        elif n < cap:
            notes.append(f"{rel}: {n} < {cap}; lower it in {ALLOW} (or run with --tighten)")
    for rel in sorted(set(allow) - set(found)):
        notes.append(f"{rel}: no Chinese literal left; remove it from {ALLOW} (or run with --tighten)")
    return problems, notes


def tighten(root: pathlib.Path = ROOT) -> None:
    allow, _ = allowed(root)
    found = counts(root)
    path = root / ALLOW
    keep = [l for l in path.read_text(encoding="utf-8").splitlines() if l.startswith("#")] if path.exists() else []
    rows = [f"{rel}  {min(n, allow[rel])}" for rel, n in sorted(found.items()) if rel in allow]
    path.write_text("\n".join(keep + rows) + "\n", encoding="utf-8")


def main(argv=None, root: pathlib.Path = ROOT) -> int:
    argv = sys.argv[1:] if argv is None else argv
    if "--tighten" in argv:
        tighten(root)
    problems, notes = check(root)
    for n in notes:
        print(f"check_language_packs: note: {n}")
    for p in problems:
        print(f"check_language_packs: {p}", file=sys.stderr)
    print("check_language_packs: " + ("FAIL" if problems else "OK"))
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
