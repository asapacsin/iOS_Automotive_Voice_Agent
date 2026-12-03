#!/usr/bin/env python3
"""F-27 §3, §4 item 1, §5 item 1 (T-096a): language packs → Swift, with the pack check.

Reads every folder `specs/contracts/languages/<code>/` (one pack per language) and writes
`Packages/NovaCore/Sources/NovaKit/LanguagePack+Generated.swift`: one `LanguagePack` value per pack with a typed
property per id (a function when the text has `{placeholders}`). Pure Swift, so NovaCore still builds on Linux.

Pack files (all optional except `pack.json`; each a JSON object `id → entry`):
  screen.json, agent.json, tools.json, results.json, spoken.json  entry: "text" or {"text": "…", "han": "<reason>"}
  phrases.json   entry: ["phrase", …]  (words the driver says; written for the language, lists may differ in length
                 and may be empty where the language has no such words)
  services.json  entry: a string, number, bool or list of strings (service settings; same JSON type in every pack)
  prompts/<name>.txt  the whole prompt, id `prompt.<name>` (a first line `#han: <reason>` marks it as allowed Han;
                      one trailing line feed is dropped, so a prompt can end with blank lines)

Ids are dotted names `<group>.<rest…>`; `pack.<group>.<camelCasedRest>` in Swift. The pack check (exit 1, nothing
written) fails on: ids not the same in every pack, a different placeholder set for one id, an empty entry, a Chinese
character in a non-`zh` pack outside an entry marked `"han"`, an id in two files, or two ids with one Swift name.

T-096e: from the `screen.json` texts it also writes App/NovaDrive/Localizable.xcstrings (every screen id but `core.*`
and `infoPlist.*`; key = the id plus one ` %@` per placeholder, values by the placeholders' alphabetical place),
App/NovaDrive/InfoPlist.xcstrings (`infoPlist.<name>` → `NS<Name>UsageDescription`),
Packages/NovaCore/Sources/NovaKit/Phrasebook+Generated.swift (`core.<name>` → `Phrasebook.<name>`) and
App/NovaDrive/ScreenText+Generated.swift (the zh text → id table for `ScreenText.localized`).

Usage: language_packs.py [--check] [--root DIR] [--out FILE]
  --check  only run the pack check and report whether the generated files are current (exit 1 if stale).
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
# T-096e: the String Catalogs, the NovaCore Phrasebook and the App's Chinese-text → id table, all from `screen.json`.
LOCALIZABLE = "App/NovaDrive/Localizable.xcstrings"
INFOPLIST = "App/NovaDrive/InfoPlist.xcstrings"
PHRASEBOOK = "Packages/NovaCore/Sources/NovaKit/Phrasebook+Generated.swift"
SCREEN_TEXT = "App/NovaDrive/ScreenText+Generated.swift"
PHRASEBOOK_GROUP = "core"  # `core.<name>` → `Phrasebook.<name>` (screen text NovaCore builds), not in the catalog
INFOPLIST_GROUP = "infoPlist"  # `infoPlist.<name>` → InfoPlist.xcstrings key `NS<Name>UsageDescription`
CATALOG_LANGUAGE = {"zh": "zh-Hans"}  # pack code → String Catalog / .lproj language (AppLanguage.lproj)
TEXT_FILES = ["screen.json", "agent.json", "tools.json", "results.json", "spoken.json"]
HAN = re.compile(r"[㐀-䶿一-鿿]")
# T-096f: `source.*` services are words of the data sources (map, weather, event pages: admin suffixes, region names,
# category keywords, date patterns), the same in every pack and marked "han"; `LanguagePack.source` reads them.
SOURCE_GROUP = "source"
# T-096c fix: `record.*` services are words of the conversation record format (scripts/records/read.py reads them;
# older records hold the same words), the same in every pack; `LanguagePack.record` reads them.
RECORD_GROUP = "record"
SHARED_GROUPS = {SOURCE_GROUP: "source data", RECORD_GROUP: "record format"}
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
            texts[i] = (text[:-1] if text.endswith("\n") else text, han, f"prompts/{path.name}")
    phrases: dict[str, list[str]] = {}
    path = folder / "phrases.json"
    if path.exists():
        for i, entry in json.loads(path.read_text(encoding="utf-8")).items():
            claim(i, "phrases.json")
            if not isinstance(entry, list) or not all(isinstance(p, str) for p in entry):
                raise PackError(f"{folder.name}/phrases.json: {i}: not a list of phrases")
            phrases[i] = entry
    services: dict[str, object] = {}
    services_han: set[str] = set()
    path = folder / "services.json"
    if path.exists():
        for i, entry in json.loads(path.read_text(encoding="utf-8")).items():
            claim(i, "services.json")
            han = None
            if isinstance(entry, dict):
                # T-096f: {"value": v, "han": "<reason>"}: a service value with Chinese allowed in any pack (source data).
                if set(entry) != {"value", "han"} or not isinstance(entry["han"], str) or not entry["han"].strip():
                    raise PackError(f"{folder.name}/services.json: {i}: an object is only {{\"value\", \"han\"}}")
                entry, han = entry["value"], entry["han"]
                if isinstance(entry, dict):
                    raise PackError(f"{folder.name}/services.json: {i}: objects are not allowed; use dotted ids")
                services_han.add(i)
            elif i.startswith(SOURCE_GROUP + "."):
                raise PackError(f"{folder.name}/services.json: {i}: a {SOURCE_GROUP}.* value needs \"han\"")
            if isinstance(entry, list) and not all(isinstance(p, str) for p in entry):
                raise PackError(f"{folder.name}/services.json: {i}: lists hold strings only")
            services[i] = entry
    return {"meta": meta, "texts": texts, "phrases": phrases, "services": services, "servicesHan": services_han}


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
            # T-096f: a list may be empty (a word list one language has and another has not; the same ids in every
            # pack, F-27 §3 item 2); a phrase may not.
            if any(not s.strip() for s in items):
                out.append(f"{c}/phrases.json: {i}: empty phrase")
            if forbids_han(p) and any(HAN.search(s) for s in items):
                out.append(f"{c}/phrases.json: {i}: Chinese character in the {c} pack")
        for i, v in p["services"].items():
            if v == "" or v == []:
                out.append(f"{c}/services.json: {i}: empty")
            if forbids_han(p) and HAN.search(json.dumps(v, ensure_ascii=False)) and i not in p["servicesHan"]:
                out.append(f"{c}/services.json: {i}: Chinese character in the {c} pack")
    out += kws_token_problems(packs)
    for i in sorted(set().union(*(packs[c]["texts"] for c in codes))):
        sets = {c: sorted(placeholders(packs[c]["texts"][i][0])) for c in codes if i in packs[c]["texts"]}
        if len({tuple(s) for s in sets.values()}) > 1:
            out.append(f"id {i!r}: placeholders differ: " + "; ".join(f"{c} {s}" for c, s in sets.items()))
    for i in sorted(set().union(*(packs[c]["services"] for c in codes))):
        group = i.split(".", 1)[0]
        if group in SHARED_GROUPS and len({json.dumps(packs[c]["services"].get(i), ensure_ascii=False)
                                           for c in codes}) > 1:
            out.append(f"services {i!r}: a {group}.* value is {SHARED_GROUPS[group]}, the same in every pack")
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


# T-096f (§4 item 1): the KWS token lines stay hand-written in phrases.json: making them needs the model's pinyin
# lexicon (zh) or its BPE model (en), neither of which is in the repository. What can be checked offline is checked:
# every token of `wake.kwsTokens` / `stop.kwsTokens` is in the token list of the pack's `speech.kwsModel`
# (scripts/sherpa/<model>-tokens.txt), so a line the spotter cannot read fails the build.
KWS_TOKEN_LISTS = ("wake.kwsTokens", "stop.kwsTokens")
KWS_TOKENS_DIR = pathlib.Path(__file__).resolve().parents[1] / "sherpa"


def kws_token_problems(packs: dict[str, dict]) -> list[str]:
    out: list[str] = []
    for c in sorted(packs):
        model = packs[c]["services"].get("speech.kwsModel")
        path = KWS_TOKENS_DIR / f"{model}-tokens.txt"
        if not isinstance(model, str):
            out.append(f"{c}/services.json: speech.kwsModel missing: the KWS token lines cannot be checked")
            continue
        if not path.exists():
            out.append(f"{c}: speech.kwsModel {model!r}: token file {path} is missing; the KWS lines cannot be checked")
            continue
        known = {line.split()[0] for line in path.read_text(encoding="utf-8").splitlines() if line.split()}
        for i in KWS_TOKEN_LISTS:
            for line in packs[c]["phrases"].get(i, []):
                missing = [t for t in line.split() if t not in known]
                if missing:
                    out.append(f"{c}/phrases.json: {i}: {line!r}: tokens not in {path.name}: {missing}")
    return out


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
    for g, what in SHARED_GROUPS.items():
        if g in groups:
            w(f"    /// `{g}.*` (services.json): {what}, the same in every pack (T-096f, T-096c fix).")
            w(f"    public static let {g} = LanguagePack.{ident(ref['meta']['code'])}.{g}")
            w("")
    w("    /// Every pack, by code.")
    w("    public static let all: [String: LanguagePack] = [" + ", ".join(f"{lit(c)}: .{ident(c)}" for c in codes) + "]")
    w("}")
    return "\n".join(L) + "\n"


def screen_ids(packs: dict[str, dict]) -> list[str]:
    """T-096e: the `screen.json` ids of the reference pack, in id order."""
    ref = packs["en"] if "en" in packs else packs[sorted(packs)[0]]
    return sorted(i for i, (_, _, file) in ref["texts"].items() if file == "screen.json")


def catalog_key(i: str, text: str) -> str:
    """The String Catalog key of a screen id: the id, then one ` %@` per placeholder, which is what
    `Text("<id> \\(a) \\(b)", bundle:)` / `String(localized: "<id> \\(a)", bundle:)` look up when each argument is a
    String in the placeholders' alphabetical order."""
    return i + " %@" * len(placeholders(text))


def catalog_value(text: str) -> str:
    """`{name}` → `%N$@` (N = the name's alphabetical place; plain `%@` for one); a literal `%` → `%%` when the text
    takes arguments (the catalog value is then a format)."""
    names = sorted(placeholders(text))
    if not names:
        return text
    text = text.replace("%", "%%")
    return PLACEHOLDER.sub(lambda m: "%@" if len(names) == 1 else f"%{names.index(m.group(1)) + 1}$@", text)


def render_catalog(packs: dict[str, dict], rows: list[tuple[str, str, str | None]]) -> str:
    """An Xcode String Catalog (source language en) of (key, id, comment)."""
    langs = sorted(((c, CATALOG_LANGUAGE.get(c, c)) for c in packs), key=lambda p: p[1])
    strings = {}
    for key, i, comment in rows:
        entry: dict = {}
        if comment:
            entry["comment"] = comment
        entry["extractionState"] = "manual"
        entry["localizations"] = {lang: {"stringUnit": {"state": "translated",
                                                        "value": catalog_value(packs[c]["texts"][i][0])}}
                                  for c, lang in langs}
        strings[key] = entry
    data = {"sourceLanguage": "en", "strings": dict(sorted(strings.items())), "version": "1.0"}
    return json.dumps(data, ensure_ascii=False, indent=2) + "\n"


def render_localizable(packs: dict[str, dict]) -> str:
    ref = packs["en"] if "en" in packs else packs[sorted(packs)[0]]
    rows = []
    for i in screen_ids(packs):
        if i.split(".")[0] in (PHRASEBOOK_GROUP, INFOPLIST_GROUP):
            continue
        names = sorted(placeholders(ref["texts"][i][0]))
        rows.append((catalog_key(i, ref["texts"][i][0]), i,
                     f"Arguments, in this order: {', '.join(names)}" if names else None))
    return render_catalog(packs, rows)


def infoplist_key(i: str) -> str:
    """`infoPlist.camera` → `NSCameraUsageDescription`."""
    name = camel(i.split(".")[1:])
    return "NS" + name[0].upper() + name[1:] + "UsageDescription"


def render_infoplist(packs: dict[str, dict]) -> str:
    rows = [(infoplist_key(i), i, "Privacy - usage description") for i in screen_ids(packs)
            if i.split(".")[0] == INFOPLIST_GROUP]
    return render_catalog(packs, rows)


def render_phrasebook(packs: dict[str, dict]) -> str:
    ref = packs["en"] if "en" in packs else packs[sorted(packs)[0]]
    L = ["// GENERATED by scripts/codegen/language_packs.py from the `core.*` ids of specs/contracts/languages/*/screen.json.",
         "// Do not edit: change the packs and run the generator (F-27 §4 item 1, T-096e).",
         "",
         "/// F-27 §6 (T-096e): the screen texts NovaCore builds, one `Phrase` per `core.<name>` id (`Phrasebook.<name>`);",
         "/// a text with placeholders is a function of String values, labelled in alphabetical order.",
         "extension Phrasebook {"]
    for i in screen_ids(packs):
        group, *rest = i.split(".")
        if group != PHRASEBOOK_GROUP:
            continue
        name = ident(camel(rest))
        names = sorted(placeholders(ref["texts"][i][0]))
        if names:
            params = ", ".join(f"{n}: String" for n in names)
            values = ", ".join(f"{lit(n)}: {ident(n)}" for n in names)
            L.append(f"    public static func {name}({params}) -> Phrase {{ Phrase(id: {lit(i)}, [{values}]) }}")
        else:
            L.append(f"    public static let {name} = Phrase(id: {lit(i)})")
    L += ["}", ""]
    return "\n".join(L)


def render_screen_text(packs: dict[str, dict]) -> str:
    """App side: the catalog id of each fixed `zh` screen text, so `ScreenText.localized` can show a package's Chinese
    screen text (not moved to the pack yet) in the app language."""
    ref = packs["en"] if "en" in packs else packs[sorted(packs)[0]]
    zh = packs["zh"]["texts"] if "zh" in packs else {}
    rows: dict[str, str] = {}
    for i in screen_ids(packs):
        if i.split(".")[0] in (PHRASEBOOK_GROUP, INFOPLIST_GROUP) or placeholders(ref["texts"][i][0]):
            continue
        if i in zh and HAN.search(zh[i][0]):
            rows.setdefault(zh[i][0], i)
    L = ["// GENERATED by scripts/codegen/language_packs.py from specs/contracts/languages/zh/screen.json. Do not edit",
         "// (F-27 §4 item 1, T-096e).",
         "",
         "extension ScreenText {",
         "    /// The catalog id (`Localizable.xcstrings` key) of each fixed Chinese screen text a package still gives.",
         "    /// (Pairs, not a dictionary literal: a `\"… APIKey\": \"…\"` line reads as a secret to check_secrets.py.)",
         "    static let ids: [String: String] = Dictionary(uniqueKeysWithValues: pairs)",
         "    private static let pairs: [(String, String)] = ["]
    L += [f"        ({lit(z)}, {lit(i)})," for z, i in sorted(rows.items())]
    L += ["    ]", "}", ""]
    return "\n".join(L)


def outputs(packs: dict[str, dict], out: str = OUT) -> dict[str, str]:
    """Every generated file, by its path relative to the root."""
    return {out: generate(packs), LOCALIZABLE: render_localizable(packs), INFOPLIST: render_infoplist(packs),
            PHRASEBOOK: render_phrasebook(packs), SCREEN_TEXT: render_screen_text(packs)}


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
    files = outputs(packs)
    if a.out:
        files[OUT] = files.pop(OUT)
    targets = {(a.out if (rel == OUT and a.out) else a.root / rel): text for rel, text in files.items()}
    if a.check:
        stale = [p for p, text in targets.items() if not p.exists() or p.read_text(encoding="utf-8") != text]
        for p in stale:
            print(f"language_packs: FAIL: {p.relative_to(a.root) if p.is_relative_to(a.root) else p} is stale; "
                  "run scripts/codegen/language_packs.py")
        if stale:
            return 1
        print("language_packs: OK")
        return 0
    for p, text in targets.items():
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text, encoding="utf-8")
        print(f"language_packs: wrote {p}")
    return 0

if __name__ == "__main__":
    sys.exit(main())
