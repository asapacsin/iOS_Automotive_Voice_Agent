#!/usr/bin/env python3
"""F-27 §3, §4 item 1, §5 item 1 (T-096a): the language packs → Swift, with the pack check.

Usage: language_packs.py [--check] [--root DIR]
  (no flag)  check every pack, then write Packages/NovaCore/Sources/NovaKit/LanguagePack+Generated.swift
  --check    check every pack and fail when a generated file is not what the packs give (run_static.sh)

T-096e: from `screen.json` it also writes App/NovaDrive/Localizable.xcstrings (every screen id but `core.*` and
`infoPlist.*`; key = the id, plus ` %@` per placeholder), App/NovaDrive/InfoPlist.xcstrings (`infoPlist.*`),
Packages/NovaCore/Sources/NovaKit/Phrasebook+Generated.swift (`core.*`) and App/NovaDrive/ScreenText+Generated.swift.

Pack format (specs/contracts/languages/<code>/, `<code>` two or three lowercase letters; `en` is the reference):
- `pack.json`: {"code", "name", "bcp47", "replyLanguage", "alsoUnderstands": [codes]}.
- One JSON file per area (`screen.json`, `agent.json`, `tools.json`, `results.json`, `spoken.json`, `phrases.json`,
  `services.json`, any other `<area>.json`): an object of id → entry. An entry is a text (string), a list of texts
  (array of strings, e.g. driver phrases), or {"text": <string or array>, "han": "<reason>"}.
- `prompts/<name>.txt`: a whole prompt, id `prompt.<name in lowerCamel>` (`trip-planner.txt` → `prompt.tripPlanner`);
  one trailing line feed is dropped. `prompts/han.json` (optional, T-096d): {"<file name without .txt>": "<reason>"},
  the "han" mark of those prompt files (a text file has no room for it).
- Ids are dotted lowerCamel segments, at least two (`settings.language`, `result.navigation.cancelled.next`). The first
  segment is the namespace; a namespace belongs to one area file (so areas never collide). Placeholders are
  `{name}` (lowerCamel); a literal brace that is not a placeholder is kept as it is.

Pack check (§5 item 1): every pack has the reference pack's ids, of the same shape (text or list), with the same set of
placeholders; no entry is empty; an id is in one file only; a namespace is in one area file; Chinese characters in a pack
whose reply language is not `zh` only in entries marked "han". The Swift: one `LanguagePack` per folder
(`LanguagePack.<code>`, all in `LanguagePack.all`), one namespace struct per first segment, one nested struct per
middle segments joined in camelCase (`result.navigation.cancelled.next` → `pack.result.navigationCancelled.next`), a
property per text or list and a function per text with placeholders, its String parameters in alphabetical order
(`note.tripState` with {start} and {days} → `pack.note.tripState(days:start:)`).
"""
import argparse
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
LANGS = "specs/contracts/languages"
OUT = "Packages/NovaCore/Sources/NovaKit/LanguagePack+Generated.swift"
REFERENCE = "en"
# T-096e: the String Catalogs, the NovaCore Phrasebook and the App's Chinese-text → id table, all from `screen.json`.
LOCALIZABLE = "App/NovaDrive/Localizable.xcstrings"
INFOPLIST = "App/NovaDrive/InfoPlist.xcstrings"
PHRASEBOOK = "Packages/NovaCore/Sources/NovaKit/Phrasebook+Generated.swift"
SCREEN_TEXT = "App/NovaDrive/ScreenText+Generated.swift"
PHRASEBOOK_NS = "core"  # `core.<name>` → `Phrasebook.<name>` (screen text NovaCore builds), not in the catalog
INFOPLIST_NS = "infoPlist"  # `infoPlist.<name>` → InfoPlist.xcstrings key `NS<Name>UsageDescription`
CATALOG_LANGUAGE = {"zh": "zh-Hans"}  # pack code → String Catalog / .lproj language (AppLanguage.lproj)
HAN = re.compile(r"[㐀-䶿一-鿿]")
SEGMENT = r"[a-z][A-Za-z0-9]*"
ID = re.compile(rf"^{SEGMENT}(\.{SEGMENT})+$")
CODE = re.compile(r"^[a-z]{2,3}$")
PLACEHOLDER = re.compile(r"\{([a-z][A-Za-z0-9]*)\}")
PACK_FIELDS = {"code": str, "name": str, "bcp47": str, "replyLanguage": str, "alsoUnderstands": list}
SWIFT_KEYWORDS = {
    "associatedtype", "class", "deinit", "enum", "extension", "fileprivate", "func", "import", "init", "inout",
    "internal", "let", "open", "operator", "private", "protocol", "public", "rethrows", "static", "struct", "subscript",
    "typealias", "var", "break", "case", "continue", "default", "defer", "do", "else", "fallthrough", "for", "guard",
    "if", "in", "repeat", "return", "switch", "where", "while", "as", "catch", "false", "is", "nil", "super", "self",
    "throw", "throws", "true", "try", "any", "some", "Type", "Self", "await", "async", "consume",
}
# LanguagePack's own members; a namespace may not take these names.
RESERVED = {"code", "name", "bcp47", "replyLanguage", "alsoUnderstands", "texts", "lists", "hanIds", "text", "list",
            "all", "of", "named", "textPlaceholders", "listIds", "hasHan", "leaksHan"}


# Type names a namespace or group type may not take: the pack's own types and Swift/Foundation names the generated
# code or its readers use (a nested `String` would shadow Swift's).
TYPE_CLASH = {"LanguagePack", "Sendable", "Hashable", "String", "Substring", "Character", "Int", "Double", "Bool",
              "Array", "Dictionary", "Set", "Optional", "Never", "Void", "Any", "AnyObject", "Error", "Swift",
              "Foundation", "Self", "Type", "Protocol"}
# A member, group or placeholder may not be `pack` (each generated type stores `let pack`).
NAME_CLASH = {"pack"}


class PackError(Exception):
    pass


def camel(name: str) -> str:
    parts = re.split(r"[-_\s]+", name)
    return parts[0][:1].lower() + parts[0][1:] + "".join(p[:1].upper() + p[1:] for p in parts[1:])


def upper(name: str) -> str:
    return name[:1].upper() + name[1:]


def member(name: str) -> str:
    return f"`{name}`" if name in SWIFT_KEYWORDS else name


def placeholders(value) -> frozenset:
    texts = value if isinstance(value, list) else [value]
    return frozenset(n for t in texts for n in PLACEHOLDER.findall(t))


def load_pack(folder: pathlib.Path, errors: list[str], root: pathlib.Path = ROOT) -> dict:
    """{"meta": pack.json, "entries": {id: (value, han reason or None, area, file)}}."""
    rel = folder.relative_to(root).as_posix()
    meta_path = folder / "pack.json"
    try:
        meta = json.loads(meta_path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as e:
        errors.append(f"{rel}/pack.json: {e}")
        meta = {}
    for field, kind in PACK_FIELDS.items():
        if not isinstance(meta.get(field), kind) or not meta.get(field) and field != "alsoUnderstands":
            errors.append(f"{rel}/pack.json: `{field}` missing or not a {kind.__name__}")
    if meta.get("code") != folder.name:
        errors.append(f"{rel}/pack.json: code {meta.get('code')!r} is not the folder name {folder.name!r}")
    entries: dict = {}

    def add(ident: str, raw, area: str, file: str):
        han = None
        if isinstance(raw, dict):
            extra = set(raw) - {"text", "han"}
            if extra or "text" not in raw:
                errors.append(f"{file}: {ident}: an object entry has exactly `text` and optional `han`")
                return
            han, raw = raw.get("han"), raw["text"]
            if han is not None and (not isinstance(han, str) or not han.strip()):
                errors.append(f"{file}: {ident}: `han` needs a reason")
        if not ID.match(ident):
            errors.append(f"{file}: {ident!r} is not a dotted lowerCamel id with two or more segments")
            return
        if isinstance(raw, str):
            if not raw.strip():
                errors.append(f"{file}: {ident} is empty")
        elif isinstance(raw, list) and all(isinstance(t, str) for t in raw):
            if not raw or any(not t.strip() for t in raw):
                errors.append(f"{file}: {ident} is empty or has an empty item")
        else:
            errors.append(f"{file}: {ident}: an entry is a string, a list of strings or {{text, han}}")
            return
        if ident in entries:
            errors.append(f"{file}: {ident} is also in {entries[ident][3]}")
            return
        entries[ident] = (raw, han, area, file)

    for path in sorted(folder.glob("*.json")):
        if path.name == "pack.json":
            continue
        file = f"{rel}/{path.name}"
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except ValueError as e:
            errors.append(f"{file}: {e}")
            continue
        if not isinstance(data, dict):
            errors.append(f"{file}: not an object of id → entry")
            continue
        for ident, raw in data.items():
            add(ident, raw, path.stem, file)
    prompts = folder / "prompts"
    han_reasons: dict = {}
    if (prompts / "han.json").is_file():
        try:
            han_reasons = json.loads((prompts / "han.json").read_text(encoding="utf-8"))
        except ValueError as e:
            errors.append(f"{rel}/prompts/han.json: {e}")
        if not isinstance(han_reasons, dict) or not all(isinstance(v, str) for v in han_reasons.values()):
            errors.append(f"{rel}/prompts/han.json: not an object of prompt file name → reason")
            han_reasons = {}
        for stem in sorted(set(han_reasons) - {p.stem for p in prompts.glob("*.txt")}):
            errors.append(f"{rel}/prompts/han.json: {stem!r} has no prompts/{stem}.txt")
    for path in sorted(prompts.glob("*.txt")) if prompts.is_dir() else []:
        text = path.read_text(encoding="utf-8")
        text = text[:-1] if text.endswith("\n") else text
        raw = {"text": text, "han": han_reasons[path.stem]} if path.stem in han_reasons else text
        add(f"prompt.{camel(path.stem)}", raw, "prompts", f"{rel}/prompts/{path.name}")
    return {"meta": meta, "entries": entries}


def load(root: pathlib.Path) -> tuple[dict, list[str]]:
    errors: list[str] = []
    base = root / LANGS
    folders = sorted(p for p in base.iterdir() if p.is_dir()) if base.is_dir() else []
    packs = {}
    for folder in folders:
        if not CODE.match(folder.name):
            errors.append(f"{folder.relative_to(root).as_posix()}: a pack folder is a two- or three-letter lowercase code")
            continue
        packs[folder.name] = load_pack(folder, errors, root)
    if REFERENCE not in packs:
        errors.append(f"{LANGS}/{REFERENCE}: the reference pack is missing")
        return packs, errors
    ref = packs[REFERENCE]["entries"]
    # A namespace belongs to one area (in the reference pack, and the same area in every pack).
    owner: dict = {}
    for ident, (_, _, area, file) in sorted(ref.items()):
        ns = ident.split(".")[0]
        if ns in RESERVED or ns in SWIFT_KEYWORDS:
            errors.append(f"{file}: namespace {ns!r} is a reserved name")
        if owner.setdefault(ns, area) != area:
            errors.append(f"{file}: namespace {ns!r} is already used by {owner[ns]}.json; one area owns a namespace")
    for code, pack in sorted(packs.items()):
        entries = pack["entries"]
        reply = pack["meta"].get("replyLanguage", code)
        for ident in sorted(set(ref) - set(entries)):
            errors.append(f"{LANGS}/{code}: {ident} is missing (it is in {ref[ident][3]})")
        for ident in sorted(set(entries) - set(ref)):
            errors.append(f"{entries[ident][3]}: {ident} is not in the {REFERENCE} pack")
        for ident in sorted(set(entries) & set(ref)):
            value, han, area, file = entries[ident]
            rvalue, _, rarea, _ = ref[ident]
            if area != rarea:
                errors.append(f"{file}: {ident} is in {area}, but in {rarea} in the {REFERENCE} pack")
            if isinstance(value, list) != isinstance(rvalue, list):
                errors.append(f"{file}: {ident} is a {'list' if isinstance(value, list) else 'text'} here, "
                              f"not as in the {REFERENCE} pack")
            elif placeholders(value) != placeholders(rvalue):
                errors.append(f"{file}: {ident} placeholders {sorted(placeholders(value))} differ from the "
                              f"{REFERENCE} pack's {sorted(placeholders(rvalue))}")
            if isinstance(value, list) and placeholders(value):
                errors.append(f"{file}: {ident} is a list; lists take no placeholders")
            if reply != "zh" and han is None and HAN.search(value if isinstance(value, str) else " ".join(value)):
                errors.append(f"{file}: {ident} has Chinese characters but no \"han\" reason (F-27 §3 item 3)")
    # Swift names: within a namespace, members and groups have distinct names, and each Swift path has one id.
    paths: dict = {}
    for ident in sorted(ref):
        parts = ident.split(".")
        path = (parts[0], parts[1]) if len(parts) == 2 else (parts[0], camel("-".join(parts[1:-1])), parts[-1])
        if path in paths:
            errors.append(f"{ident} and {paths[path]} give the same Swift name {'.'.join(path)}")
        paths[path] = ident
    for path, ident in paths.items():
        names = list(path) + sorted(placeholders(ref[ident][0]))
        for name in names:
            if name in SWIFT_KEYWORDS or name in NAME_CLASH and name != path[0]:
                errors.append(f"{ident}: {name!r} is a Swift keyword or a generated member name; it does not compile")
        for name in path[:-1]:
            if upper(name) in TYPE_CLASH or upper(name) in SWIFT_KEYWORDS:
                errors.append(f"{ident}: type name {upper(name)!r} clashes with a Swift or pack type")
        if len(path) == 3 and path[:2] in paths:
            errors.append(f"{ident} and {paths[path[:2]]} give the same Swift name {'.'.join(path[:2])}")
    return packs, errors


def swift_string(text: str) -> str:
    out = []
    for ch in text:
        if ch == "\\":
            out.append("\\\\")
        elif ch == '"':
            out.append('\\"')
        elif ch == "\n":
            out.append("\\n")
        elif ch == "\r":
            out.append("\\r")
        elif ch == "\t":
            out.append("\\t")
        elif ord(ch) < 0x20 or 0x7F <= ord(ch) < 0xA0 or ch in "  ":
            out.append(f"\\u{{{ord(ch):X}}}")
        else:
            out.append(ch)
    return '"' + "".join(out) + '"'


def render(packs: dict) -> str:
    ref = packs[REFERENCE]["entries"]
    codes = [REFERENCE] + sorted(c for c in packs if c != REFERENCE)
    L = ["// Generated by scripts/codegen/language_packs.py from specs/contracts/languages/. Do not edit: change the",
         "// packs and run the generator (F-27 §4 item 1, T-096a).",
         "",
         "/// F-27 §2: one pack per language, every word the app uses in that language, read by id.",
         "public struct LanguagePack: Sendable, Hashable {",
         "    public let code: String",
         "    public let name: String",
         "    public let bcp47: String",
         "    public let replyLanguage: String",
         "    public let alsoUnderstands: [String]",
         "    let texts: [String: String]",
         "    let lists: [String: [String]]",
         "    /// F-27 §3 item 3: the ids marked \"han\" in this pack.",
         "    public let hanIds: Set<String>",
         "",
         f"    public static let all: [LanguagePack] = [{', '.join('.' + c for c in codes)}]",
         "    /// Every text id and its placeholder names (alphabetical), for the English sweep (F-27 §5 item 3).",
         "    public static let textPlaceholders: [String: [String]] = ["]
    for ident in sorted(ref):
        if isinstance(ref[ident][0], str):
            L.append(f"        {swift_string(ident)}: [{', '.join(swift_string(p) for p in sorted(placeholders(ref[ident][0])))}],")
    L.append("    ]")
    lists = [i for i in sorted(ref) if isinstance(ref[i][0], list)]
    L.append(f"    public static let listIds: [String] = [{', '.join(swift_string(i) for i in lists)}]")
    for code in codes:
        meta, entries = packs[code]["meta"], packs[code]["entries"]
        L += ["",
              f"    public static let {code} = LanguagePack(",
              f"        code: {swift_string(meta['code'])}, name: {swift_string(meta['name'])}, "
              f"bcp47: {swift_string(meta['bcp47'])}, replyLanguage: {swift_string(meta['replyLanguage'])},",
              f"        alsoUnderstands: [{', '.join(swift_string(c) for c in meta['alsoUnderstands'])}],",
              "        texts: ["]
        texts = [(i, v) for i, (v, _, _, _) in sorted(entries.items()) if isinstance(v, str)]
        L += [f"            {swift_string(i)}: {swift_string(v)}," for i, v in texts] or ["            :"]
        L.append("        ],")
        L.append("        lists: [")
        rows = [(i, v) for i, (v, _, _, _) in sorted(entries.items()) if isinstance(v, list)]
        L += [f"            {swift_string(i)}: [{', '.join(swift_string(t) for t in v)}]," for i, v in rows] or ["            :"]
        L.append("        ],")
        han = sorted(i for i, (_, h, _, _) in entries.items() if h is not None)
        L.append(f"        hanIds: [{', '.join(swift_string(i) for i in han)}]")
        L.append("    )")
    L.append("}")
    # Namespaces, groups and members.
    tree: dict = {}
    for ident in sorted(ref):
        parts = ident.split(".")
        ns = tree.setdefault(parts[0], {"members": [], "groups": {}})
        if len(parts) == 2:
            ns["members"].append((parts[1], ident))
        else:
            ns["groups"].setdefault(camel("-".join(parts[1:-1])), []).append((parts[-1], ident))

    def members(items, indent):
        out = []
        for name, ident in items:
            value = ref[ident][0]
            if isinstance(value, list):
                out.append(f"{indent}public var {member(name)}: [Swift.String] {{ pack.list({swift_string(ident)}) }}")
            elif placeholders(value):
                ps = sorted(placeholders(value))
                params = ", ".join(f"{p}: Swift.String" for p in ps)
                values = ", ".join(f"{swift_string(p)}: {member(p)}" for p in ps)
                out.append(f"{indent}public func {member(name)}({params}) -> Swift.String {{ pack.text({swift_string(ident)}, [{values}]) }}")
            else:
                out.append(f"{indent}public var {member(name)}: Swift.String {{ pack.text({swift_string(ident)}) }}")
        return out

    for ns, body in tree.items():
        t = upper(ns)
        L += ["", "extension LanguagePack {",
              f"    public var {member(ns)}: {t} {{ {t}(pack: self) }}",
              "",
              f"    public struct {t}: Sendable {{",
              "        let pack: LanguagePack"]
        L += members(body["members"], "        ")
        for group, items in body["groups"].items():
            g = upper(group)
            L += [f"        public var {member(group)}: {g} {{ {g}(pack: pack) }}",
                  f"        public struct {g}: Sendable {{",
                  "            let pack: LanguagePack"]
            L += members(items, "            ")
            L.append("        }")
        L += ["    }", "}"]
    L += ["",
          "extension LanguagePack {",
          "    /// The text of `id` with each `{name}` replaced in one pass (a value's own braces stay as they are).",
          "    func text(_ id: String, _ values: [String: String] = [:]) -> String {",
          "        let template = texts[id] ?? id",
          "        guard !values.isEmpty else { return template }",
          "        var out = \"\"",
          "        var rest = Substring(template)",
          "        while let open = rest.firstIndex(of: \"{\") {",
          "            out += rest[..<open]",
          "            let after = rest[rest.index(after: open)...]",
          "            if let close = after.firstIndex(of: \"}\"), let value = values[String(after[..<close])] {",
          "                out += value",
          "                rest = after[after.index(after: close)...]",
          "            } else {",
          "                out += \"{\"",
          "                rest = after",
          "            }",
          "        }",
          "        return out + rest",
          "    }",
          "",
          "    func list(_ id: String) -> [String] { lists[id] ?? [] }",
          "}",
          ""]
    return "\n".join(L)


def screen_ids(packs: dict) -> list[str]:
    """The `screen` area's ids, in id order."""
    return sorted(i for i, (_, _, area, _) in packs[REFERENCE]["entries"].items() if area == "screen")


def catalog_key(ident: str, value: str) -> str:
    """T-096e: the String Catalog key of a screen id: the id, then one ` %@` per placeholder (alphabetical), which is
    what `Text("<id> \\(a) \\(b)", bundle: .app)` / `String(localized: "<id> \\(a)", bundle: .app)` look up when each
    argument is a String in the placeholders' alphabetical order."""
    return ident + " %@" * len(placeholders(value))


def catalog_value(value: str) -> str:
    """`{name}` → `%N$@` (N = the name's alphabetical place; plain `%@` for one); a literal `%` → `%%` when the text
    takes arguments (the catalog value is then a format)."""
    names = sorted(placeholders(value))
    if not names:
        return value
    value = value.replace("%", "%%")
    return PLACEHOLDER.sub(lambda m: "%@" if len(names) == 1 else f"%{names.index(m.group(1)) + 1}$@", value)


def catalog_languages(packs: dict) -> list[tuple[str, str]]:
    """(pack code, catalog language), reference first."""
    codes = [REFERENCE] + sorted(c for c in packs if c != REFERENCE)
    return [(c, CATALOG_LANGUAGE.get(c, c)) for c in codes]


def render_catalog(packs: dict, entries: list[tuple[str, str, str | None]]) -> str:
    """An Xcode String Catalog (sourceLanguage en) of (key, id, comment)."""
    strings = {}
    for key, ident, comment in entries:
        entry: dict = {}
        if comment:
            entry["comment"] = comment
        entry["extractionState"] = "manual"
        entry["localizations"] = {
            lang: {"stringUnit": {"state": "translated", "value": catalog_value(packs[code]["entries"][ident][0])}}
            for code, lang in sorted(catalog_languages(packs), key=lambda p: p[1])}
        strings[key] = entry
    data = {"sourceLanguage": CATALOG_LANGUAGE.get(REFERENCE, REFERENCE), "strings": dict(sorted(strings.items())),
            "version": "1.0"}
    return json.dumps(data, ensure_ascii=False, indent=2) + "\n"


def render_localizable(packs: dict) -> str:
    ref = packs[REFERENCE]["entries"]
    rows = []
    for ident in screen_ids(packs):
        ns = ident.split(".")[0]
        if ns in (PHRASEBOOK_NS, INFOPLIST_NS) or isinstance(ref[ident][0], list):
            continue
        names = sorted(placeholders(ref[ident][0]))
        rows.append((catalog_key(ident, ref[ident][0]), ident,
                     f"Arguments, in this order: {', '.join(names)}" if names else None))
    return render_catalog(packs, rows)


def render_infoplist(packs: dict) -> str:
    rows = [(infoplist_key(i), i, "Privacy - usage description") for i in screen_ids(packs)
            if i.split(".")[0] == INFOPLIST_NS]
    return render_catalog(packs, rows)


def infoplist_key(ident: str) -> str:
    """`infoPlist.camera` → `NSCameraUsageDescription`."""
    return "NS" + upper(ident.split(".", 1)[1]) + "UsageDescription"


def render_phrasebook(packs: dict) -> str:
    ref = packs[REFERENCE]["entries"]
    L = ["// Generated by scripts/codegen/language_packs.py from the `core.*` ids of specs/contracts/languages/*/screen.json.",
         "// Do not edit: change the packs and run the generator (F-27 §4 item 1, T-096e).",
         "",
         "/// F-27 §6 (T-096e): the screen texts NovaCore builds, one `Phrase` per `core.<name>` id (`Phrasebook.<name>`);",
         "/// a text with placeholders is a function of String values, labelled in alphabetical order.",
         "extension Phrasebook {"]
    for ident in screen_ids(packs):
        ns, rest = ident.split(".", 1)
        if ns != PHRASEBOOK_NS or isinstance(ref[ident][0], list):
            continue
        name = member(camel(rest.replace(".", "-")))
        ps = sorted(placeholders(ref[ident][0]))
        if ps:
            params = ", ".join(f"{p}: String" for p in ps)
            values = ", ".join(f"{swift_string(p)}: {member(p)}" for p in ps)
            L.append(f"    public static func {name}({params}) -> Phrase {{ Phrase(id: {swift_string(ident)}, [{values}]) }}")
        else:
            L.append(f"    public static let {name} = Phrase(id: {swift_string(ident)})")
    L += ["}", ""]
    return "\n".join(L)


def render_screen_text(packs: dict) -> str:
    """App side: the catalog id of each fixed `zh` screen text, so `ScreenText.localized` can show a package's Chinese
    screen text (not moved to the pack yet) in the app language."""
    ref, zh = packs[REFERENCE]["entries"], packs.get("zh", {}).get("entries", {})
    rows = {}
    for ident in screen_ids(packs):
        ns = ident.split(".")[0]
        if ns in (PHRASEBOOK_NS, INFOPLIST_NS) or isinstance(ref[ident][0], list) or placeholders(ref[ident][0]):
            continue
        if ident in zh and HAN.search(zh[ident][0]):
            rows.setdefault(zh[ident][0], ident)
    L = ["// Generated by scripts/codegen/language_packs.py from specs/contracts/languages/zh/screen.json. Do not edit",
         "// (F-27 §4 item 1, T-096e).",
         "",
         "extension ScreenText {",
         "    /// The catalog id (`Localizable.xcstrings` key) of each fixed Chinese screen text a package still gives.",
         "    /// (Pairs, not a dictionary literal: a `\"… APIKey\": \"…\"` line reads as a secret to check_secrets.py.)",
         "    static let ids: [String: String] = Dictionary(uniqueKeysWithValues: pairs)",
         "    private static let pairs: [(String, String)] = ["]
    L += [f"        ({swift_string(t)}, {swift_string(i)})," for t, i in sorted(rows.items())]
    L += ["    ]", "}", ""]
    return "\n".join(L)


def outputs(packs: dict) -> dict[str, str]:
    return {OUT: render(packs), LOCALIZABLE: render_localizable(packs), INFOPLIST: render_infoplist(packs),
            PHRASEBOOK: render_phrasebook(packs), SCREEN_TEXT: render_screen_text(packs)}


def main(argv=None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--root", type=pathlib.Path, default=ROOT)
    args = ap.parse_args(argv)
    packs, errors = load(args.root)
    for e in errors:
        print(f"language_packs: {e}", file=sys.stderr)
    if errors:
        print("language_packs: FAIL (F-27 §5 item 1)")
        return 1
    stale = []
    for rel, text in outputs(packs).items():
        out = args.root / rel
        if args.check:
            if not out.exists() or out.read_text(encoding="utf-8") != text:
                stale.append(rel)
        else:
            out.parent.mkdir(parents=True, exist_ok=True)
            out.write_text(text, encoding="utf-8")
    if stale:
        for rel in stale:
            print(f"language_packs: {rel} is not what the packs give; run scripts/codegen/language_packs.py", file=sys.stderr)
        print("language_packs: FAIL")
        return 1
    print(f"language_packs: OK ({', '.join(sorted(packs))}; {len(packs[REFERENCE]['entries'])} ids)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
