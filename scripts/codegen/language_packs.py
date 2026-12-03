#!/usr/bin/env python3
"""F-27 §3, §4 item 1, §5 item 1 (T-096a): language packs → Swift, with the pack check.

Reads every folder `specs/contracts/languages/<code>/` (one pack per language) and writes
`Packages/NovaCore/Sources/NovaKit/LanguagePack+Generated.swift`: one `LanguagePack` value per pack with a typed
property per id (a function when the text has `{placeholders}`). Pure Swift, so NovaCore still builds on Linux.

Pack files (all optional except `pack.json`; each a JSON object `id → entry`):
  screen.json, agent.json, tools.json, results.json, spoken.json  entry: "text" or {"text": "…", "han": "<reason>"}
  phrases.json   entry: ["phrase", …]  (words the driver says; written for the language, lists may differ in length)
  services.json  entry: a string, number, bool or list of strings (service settings; same JSON type in every pack)
  prompts/<name>.txt  the whole prompt, id `prompt.<name>` (a first line `#han: <reason>` marks it as allowed Han)

Ids are dotted names `<group>.<rest…>`; `pack.<group>.<camelCasedRest>` in Swift. The pack check (exit 1, nothing
written) fails on: ids not the same in every pack, a different placeholder set for one id, an empty entry, a Chinese
character in a non-`zh` pack outside an entry marked `"han"`, an id in two files, or two ids with one Swift name.

Usage: language_packs.py [--check] [--root DIR] [--out FILE]
  --check  only run the pack check and report whether the generated file is current (exit 1 if stale).
"""
from __future__ import annotations

import argparse
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
PACKS = "specs/contracts/languages"
OUT = "Packages/NovaCore/Sources/NovaKit/LanguagePack+Generated.swift"
TEXT_FILES = ["screen.json", "agent.json", "tools.json", "results.json", "spoken.json"]
HAN = re.compile(r"[㐀-䶿一-鿿]")
PLACEHOLDER = re.compile(r"\{([A-Za-z_][A-Za-z0-9_]*)\}")
ID = re.compile(r"^[a-z][A-Za-z0-9_]*(\.[A-Za-z_][A-Za-z0-9_]*)+$")
CODE = re.compile(r"^[a-z]{2,3}$")
# Reply languages written with Han characters; every other pack may hold Chinese only in "han" entries.
HAN_SCRIPT = {"zh", "ja"}
# Stored properties of LanguagePack: a group with one of these names would collide.
RESERVED_GROUPS = {"code", "name", "bcp47", "replyLanguage", "alsoUnderstands", "texts", "hanIDs", "phraseLists",
                   "serviceValues", "all", "of", "fill", "understood", "forbidsHan"}
PACK_FIELDS = {"code": str, "name": str, "bcp47": str, "replyLanguage": str, "alsoUnderstands": list}
SWIFT_KEYWORDS = {"default", "return", "if", "else", "for", "in", "while", "switch", "case", "struct", "class", "enum",
                  "func", "let", "var", "import", "public", "private", "internal", "static", "self", "Self", "true",
                  "false", "nil", "do", "try", "catch", "throw", "throws", "where", "is", "as", "init", "deinit",
                  "extension", "protocol", "operator", "repeat", "break", "continue", "fallthrough", "guard", "defer",
                  "subscript", "typealias", "associatedtype", "inout", "any", "some", "Type", "super"}


class PackError(Exception):
    pass


def placeholders(text: str) -> list[str]:
    seen: list[str] = []
    for m in PLACEHOLDER.finditer(text):
        if m.group(1) not in seen:
            seen.append(m.group(1))
    return seen


def load_pack(folder: pathlib.Path) -> dict:
    """{"meta": {...}, "texts": {id: (text, han_reason|None, file)}, "phrases": {id: [..]}, "services": {id: v}}"""
    meta_path = folder / "pack.json"
    if not meta_path.exists():
        raise PackError(f"{folder.name}: no pack.json")
    meta = json.loads(meta_path.read_text(encoding="utf-8"))
    for field, kind in PACK_FIELDS.items():
        if not isinstance(meta.get(field), kind) or (kind is str and not meta[field].strip()):
            raise PackError(f"{folder.name}/pack.json: field {field!r} missing or not a {kind.__name__}")
    if not CODE.match(folder.name):
        raise PackError(f"{folder.name}: a pack folder is a 2-3 letter lowercase code")
    if meta["code"] != folder.name:
        raise PackError(f"{folder.name}/pack.json: code {meta['code']!r} is not the folder name")
    texts: dict[str, tuple[str, str | None, str]] = {}
    owner: dict[str, str] = {}

    def claim(i: str, file: str):
        if not ID.match(i):
            raise PackError(f"{folder.name}/{file}: id {i!r} is not a dotted name like group.name")
        if camel([i.split(".")[0]]) in RESERVED_GROUPS:
            raise PackError(f"{folder.name}/{file}: id {i!r}: group name is reserved")
        if i in owner:
            raise PackError(f"{folder.name}: id {i!r} is in both {owner[i]} and {file}")
        owner[i] = file

    for file in TEXT_FILES:
        path = folder / file
        if not path.exists():
            continue
        for i, entry in json.loads(path.read_text(encoding="utf-8")).items():
            claim(i, file)
            if isinstance(entry, str):
                text, han = entry, None
            elif isinstance(entry, dict) and isinstance(entry.get("text"), str):
                text, han = entry["text"], entry.get("han")
                if han is not None and (not isinstance(han, str) or not han.strip()):
                    raise PackError(f"{folder.name}/{file}: {i}: \"han\" needs a reason")
            else:
                raise PackError(f"{folder.name}/{file}: {i}: entry is neither a text nor {{\"text\", \"han\"}}")
            texts[i] = (text, han, file)
    prompts = folder / "prompts"
    if prompts.is_dir():
        for path in sorted(prompts.glob("*.txt")):
            name = path.stem.replace("-", "_")
            i = f"prompt.{name}"
            claim(i, f"prompts/{path.name}")
            text = path.read_text(encoding="utf-8")
            han = None
            if text.startswith("#han:"):
                first, _, text = text.partition("\n")
                han = first[len("#han:"):].strip() or None
                if han is None:
                    raise PackError(f"{folder.name}/prompts/{path.name}: #han needs a reason")
            texts[i] = (text.rstrip("\n"), han, f"prompts/{path.name}")
    phrases: dict[str, list[str]] = {}
    path = folder / "phrases.json"
    if path.exists():
        for i, entry in json.loads(path.read_text(encoding="utf-8")).items():
            claim(i, "phrases.json")
            if not isinstance(entry, list) or not all(isinstance(p, str) for p in entry):
                raise PackError(f"{folder.name}/phrases.json: {i}: not a list of phrases")
            phrases[i] = entry
    services: dict[str, object] = {}
    path = folder / "services.json"
    if path.exists():
        for i, entry in json.loads(path.read_text(encoding="utf-8")).items():
            claim(i, "services.json")
            if isinstance(entry, dict):
                raise PackError(f"{folder.name}/services.json: {i}: objects are not allowed; use dotted ids")
            if isinstance(entry, list) and not all(isinstance(p, str) for p in entry):
                raise PackError(f"{folder.name}/services.json: {i}: lists hold strings only")
            services[i] = entry
    return {"meta": meta, "texts": texts, "phrases": phrases, "services": services}


def load_all(root: pathlib.Path) -> dict[str, dict]:
    base = root / PACKS
    folders = sorted(p for p in base.iterdir() if p.is_dir()) if base.is_dir() else []
    if not folders:
        raise PackError(f"{PACKS}: no packs")
    return {f.name: load_pack(f) for f in folders}


def swift_type(value: object) -> str:
    if isinstance(value, bool):
        return "Bool"
    if isinstance(value, int):
        return "Int"
    if isinstance(value, float):
        return "Double"
    if isinstance(value, list):
        return "[String]"
    return "String"


def forbids_han(pack: dict) -> bool:
    return pack["meta"]["replyLanguage"] not in HAN_SCRIPT


def check(packs: dict[str, dict]) -> list[str]:
    """F-27 §5 item 1: the pack check."""
    out: list[str] = []
    codes = sorted(packs)
    for kind in ("texts", "phrases", "services"):
        union = set().union(*(packs[c][kind] for c in codes))
        for c in codes:
            for i in sorted(union - set(packs[c][kind])):
                where = next(packs[o][kind][i][2] if kind == "texts" else f"{kind}.json"
                             for o in codes if i in packs[o][kind])
                out.append(f"{c}: id {i!r} missing (it is in another pack's {where})")
    for c in codes:
        p = packs[c]
        for i, (text, han, file) in p["texts"].items():
            if not text.strip():
                out.append(f"{c}/{file}: {i}: empty")
            if forbids_han(p) and HAN.search(text) and not han:
                out.append(f"{c}/{file}: {i}: Chinese character in the {c} pack without \"han\": {text[:60]!r}")
        for i, items in p["phrases"].items():
            if not items or any(not s.strip() for s in items):
                out.append(f"{c}/phrases.json: {i}: empty list or empty phrase")
            if forbids_han(p) and any(HAN.search(s) for s in items):
                out.append(f"{c}/phrases.json: {i}: Chinese character in the {c} pack")
        for i, v in p["services"].items():
            if v == "" or v == []:
                out.append(f"{c}/services.json: {i}: empty")
            if forbids_han(p) and HAN.search(json.dumps(v, ensure_ascii=False)):
                out.append(f"{c}/services.json: {i}: Chinese character in the {c} pack")
    for i in sorted(set().union(*(packs[c]["texts"] for c in codes))):
        sets = {c: sorted(placeholders(packs[c]["texts"][i][0])) for c in codes if i in packs[c]["texts"]}
        if len({tuple(s) for s in sets.values()}) > 1:
            out.append(f"id {i!r}: placeholders differ: " + "; ".join(f"{c} {s}" for c, s in sets.items()))
    for i in sorted(set().union(*(packs[c]["services"] for c in codes))):
        types = {c: swift_type(packs[c]["services"][i]) for c in codes if i in packs[c]["services"]}
        if len(set(types.values())) > 1:
            out.append(f"services {i!r}: types differ: {types}")
    names: dict[tuple[str, str], str] = {}
    for c in codes:
        for kind in ("texts", "phrases", "services"):
            for i in packs[c][kind]:
                key = swift_path(i)
                if names.setdefault(key, i) != i:
                    out.append(f"ids {names[key]!r} and {i!r} have the same Swift name {'.'.join(key)}")
    return sorted(set(out))


def camel(parts: list[str]) -> str:
    words: list[str] = []
    for p in parts:
        words += [w for w in p.split("_") if w]
    if not words:
        return "value"
    name = words[0][0].lower() + words[0][1:] + "".join(w[0].upper() + w[1:] for w in words[1:])
    return name


def swift_path(i: str) -> tuple[str, str]:
    group, *rest = i.split(".")
    return camel([group]), camel(rest)


def ident(name: str) -> str:
    return f"`{name}`" if name in SWIFT_KEYWORDS else name


def type_name(group: str) -> str:
    """`result` → `ResultTexts`: a suffix, so a group never shadows a Swift or NovaKit type (`Result`, `Phrase`)."""
    return group[0].upper() + group[1:] + "Texts"


def lit(text: str) -> str:
    out = []
    for ch in text:
        if ch == "\\":
            out.append("\\\\")
        elif ch == '"':
            out.append('\\"')
        elif ch == "\n":
            out.append("\\n")
        elif ch == "\t":
            out.append("\\t")
        elif ch == "\r":
            out.append("\\r")
        elif ord(ch) < 0x20:
            out.append(f"\\u{{{ord(ch):x}}}")
        else:
            out.append(ch)
    return '"' + "".join(out) + '"'


def swift_value(v: object) -> str:
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return repr(v)
    if isinstance(v, list):
        return "[" + ", ".join(lit(s) for s in v) + "]"
    return lit(str(v))


def generate(packs: dict[str, dict]) -> str:
    codes = sorted(packs)
    ref = packs["en"] if "en" in packs else packs[codes[0]]
    # group → [(member, id, kind)]
    groups: dict[str, list[tuple[str, str, str]]] = {}
    for kind in ("texts", "phrases", "services"):
        for i in sorted(ref[kind]):
            g, m = swift_path(i)
            groups.setdefault(g, []).append((m, i, kind))
    L: list[str] = []
    w = L.append
    w("// GENERATED by scripts/codegen/language_packs.py from specs/contracts/languages/. Do not edit.")
    w("// F-27 §4 item 1 (T-096a): one LanguagePack per language; every word the app uses comes from the active pack.")
    w("")
    w("// swiftlint:disable all")
    w("")
    w("public struct LanguagePack: Sendable {")
    w("    /// `pack.json`: the folder name (`en`, `zh`).")
    w("    public let code: String")
    w("    /// `pack.json`: the language's own name.")
    w("    public let name: String")
    w("    /// `pack.json`: BCP-47 tag.")
    w("    public let bcp47: String")
    w("    /// `pack.json`: the language she replies in.")
    w("    public let replyLanguage: String")
    w("    /// `pack.json`: other packs whose phrase lists are understood too (F-27 §4 item 3).")
    w("    public let alsoUnderstands: [String]")
    w("    /// Every text id → its template, for the English sweep and `han-out` (F-27 §5 items 3-4).")
    w("    public let texts: [String: String]")
    w("    /// Text ids marked `\"han\"`: Chinese allowed in this pack (F-27 §3 item 3).")
    w("    public let hanIDs: Set<String>")
    w("    /// Every phrase-list id → its phrases (F-27 §4 item 3).")
    w("    public let phraseLists: [String: [String]]")
    for g in sorted(groups):
        w(f"    public let {ident(g)}: {type_name(g)}")
    w("")
    for g in sorted(groups):
        w(f"    public struct {type_name(g)}: Sendable {{")
        for m, i, kind in groups[g]:
            if kind == "texts":
                names = placeholders(ref["texts"][i][0])
                if names:
                    w(f"        let _{m}: String")
                    params = ", ".join(f"{n}: some CustomStringConvertible" for n in names)
                    pairs = ", ".join(f'("{n}", {n}.description)' for n in names)
                    w(f"        /// `{i}`")
                    w(f"        public func {ident(m)}({params}) -> String {{ LanguagePack.fill(_{m}, [{pairs}]) }}")
                else:
                    w(f"        /// `{i}`")
                    w(f"        public let {ident(m)}: String")
            elif kind == "phrases":
                w(f"        /// `{i}` (phrases.json)")
                w(f"        public let {ident(m)}: [String]")
            else:
                w(f"        /// `{i}` (services.json)")
                w(f"        public let {ident(m)}: {swift_type(ref['services'][i])}")
        w("    }")
        w("")
    w("    /// Replaces each `{name}` with its value in one pass (a value is never filled again); an unknown `{…}` stays.")
    w("    static func fill(_ template: String, _ values: [(String, String)]) -> String {")
    w("        let table = Dictionary(values, uniquingKeysWith: { first, _ in first })")
    w("        var out = \"\"")
    w("        var rest = Substring(template)")
    w("        while let open = rest.firstIndex(of: \"{\") {")
    w("            out += rest[..<open]")
    w("            if let close = rest[open...].firstIndex(of: \"}\"),")
    w("               let value = table[String(rest[rest.index(after: open)..<close])] {")
    w("                out += value")
    w("                rest = rest[rest.index(after: close)...]")
    w("            } else {")
    w("                out += \"{\"")
    w("                rest = rest[rest.index(after: open)...]")
    w("            }")
    w("        }")
    w("        return out + rest")
    w("    }")
    w("}")
    w("")
    w("extension LanguagePack {")
    for c in codes:
        p = packs[c]
        meta = p["meta"]
        w(f"    /// The `{c}` pack ({meta['name']}).")
        w(f"    public static let {ident(c)} = LanguagePack(")
        w(f"        code: {lit(meta['code'])}, name: {lit(meta['name'])}, bcp47: {lit(meta['bcp47'])},")
        w(f"        replyLanguage: {lit(meta['replyLanguage'])}, alsoUnderstands: {swift_value(meta['alsoUnderstands'])},")
        texts = ", ".join(f"{lit(i)}: {lit(p['texts'][i][0])}" for i in sorted(p["texts"])) or ":"
        w(f"        texts: [{texts}],")
        han = ", ".join(lit(i) for i in sorted(i for i, t in p["texts"].items() if t[1]))
        w(f"        hanIDs: [{han}],")
        lists = ", ".join(f"{lit(i)}: {swift_value(p['phrases'][i])}" for i in sorted(p["phrases"])) or ":"
        w(f"        phraseLists: [{lists}],")
        for gi, g in enumerate(sorted(groups)):
            args = []
            for m, i, kind in groups[g]:
                if kind == "texts":
                    label = f"_{m}" if placeholders(ref["texts"][i][0]) else m
                    args.append(f"{label}: {lit(p['texts'][i][0])}")
                elif kind == "phrases":
                    args.append(f"{m}: {swift_value(p['phrases'][i])}")
                else:
                    args.append(f"{m}: {swift_value(p['services'][i])}")
            sep = "," if gi < len(groups) - 1 else ""
            w(f"        {ident(g)}: {type_name(g)}(")
            for ai, a in enumerate(args):
                w(f"            {a}{',' if ai < len(args) - 1 else ''}")
            w(f"        ){sep}")
        w("    )")
        w("")
    w("    /// Every pack, by code.")
    w("    public static let all: [String: LanguagePack] = [" + ", ".join(f"{lit(c)}: .{ident(c)}" for c in codes) + "]")
    w("}")
    return "\n".join(L) + "\n"


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--root", type=pathlib.Path, default=ROOT)
    ap.add_argument("--out", type=pathlib.Path)
    a = ap.parse_args(argv)
    try:
        packs = load_all(a.root)
    except (PackError, json.JSONDecodeError) as e:
        print(f"language_packs: FAIL: {e}", file=sys.stderr)
        return 1
    problems = check(packs)
    if problems:
        for p in problems:
            print(f"language_packs: {p}", file=sys.stderr)
        print("language_packs: FAIL")
        return 1
    text = generate(packs)
    out = a.out or (a.root / OUT)
    if a.check:
        current = out.read_text(encoding="utf-8") if out.exists() else ""
        if current != text:
            print(f"language_packs: FAIL: {out.relative_to(a.root) if out.is_relative_to(a.root) else out} is stale; "
                  "run scripts/codegen/language_packs.py")
            return 1
        print("language_packs: OK")
        return 0
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(text, encoding="utf-8")
    print(f"language_packs: wrote {out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
