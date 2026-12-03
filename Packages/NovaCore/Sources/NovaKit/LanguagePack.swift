import Foundation

/// F-27 §4 item 2 (T-096a): the pack of the app language. The App picks it once at launch (F-26 §9) and passes it to
/// every part that makes text, in its initialiser; there is no global.
extension LanguagePack {
    /// Looked up by code from the generated packs (F-27 row 12: a new pack folder needs no change here); English when
    /// the code has no pack.
    public static func of(_ language: AppLanguage) -> LanguagePack {
        all[language.rawValue] ?? .en
    }

    /// F-27 §4 item 3: this pack's phrase list for `id` plus the lists of the packs it also understands, so in English
    /// mode 「别说了」 still matches. Order: this pack first.
    public func understood(_ id: String) -> [String] {
        let others = alsoUnderstands.compactMap { LanguagePack.all[$0]?.phraseLists[id] }
        return (phraseLists[id] ?? []) + others.flatMap { $0 }
    }

    /// F-27 §4 item 3 (T-096f): a driver-word list of this pack and of the packs in its `alsoUnderstands`, this pack
    /// first, each word once.
    public func understood(_ list: (LanguagePack) -> [String]) -> [String] {
        LanguagePack.once(([self] + alsoUnderstands.compactMap { LanguagePack.all[$0] }).flatMap(list))
    }

    /// F-27 §4 item 3 (T-096f): a driver-word list for code that runs before a pack is chosen or is shared by every
    /// run: what any pack understands (each pack with its `alsoUnderstands`), in pack-code order, each word once.
    public static func understood(_ list: (LanguagePack) -> [String]) -> [String] {
        once(all.keys.sorted().compactMap { all[$0] }.flatMap { $0.understood(list) })
    }

    static func once(_ words: [String]) -> [String] {
        var seen = Set<String>()
        return words.filter { seen.insert($0).inserted }
    }

    /// A `word=number` list of a pack (`date.weekdayNumbers`, `date.searchRelative`…) as pairs, in list order; an
    /// item without a number after its last `=` is skipped.
    public static func numbered(_ items: [String]) -> [(word: String, value: Int)] {
        items.compactMap { item in
            guard let eq = item.lastIndex(of: "="), let n = Int(item[item.index(after: eq)...]) else { return nil }
            return (String(item[..<eq]), n)
        }
    }

    /// A `key=value` list of a pack (`source.photonTags`, `audioTest.rejectionLabels`…) as pairs, split at the first
    /// `=`, in list order; an item without `=` is skipped (T-096f).
    public static func pairs(_ items: [String]) -> [(key: String, value: String)] {
        items.compactMap { item in
            guard let eq = item.firstIndex(of: "=") else { return nil }
            return (String(item[..<eq]), String(item[item.index(after: eq)...]))
        }
    }

    /// `pairs` as a lookup table (the first item of a key wins).
    public static func table(_ items: [String]) -> [String: String] {
        Dictionary(pairs(items).map { ($0.key, $0.value) }, uniquingKeysWith: { first, _ in first })
    }

    /// `numbered` of one-character words, as a lookup table (later items win).
    public static func numberedCharacters(_ items: [String]) -> [Character: Int] {
        var out: [Character: Int] = [:]
        for (word, n) in numbered(items) where word.count == 1 { out[word.first!] = n }
        return out
    }

    /// The raw text of `id` (placeholders unfilled), or nil; for code that maps a built text back to its id (T-096c).
    public func rawText(_ id: String) -> String? { texts[id] }

    /// The text of `id` with `values` filled in one pass; the id itself when no pack text has it (T-096c: ids keyed by
    /// a closed code table, `may.<code>`).
    func text(_ id: String, _ values: [String: String] = [:]) -> String {
        guard let template = texts[id] else { return id }
        return values.isEmpty ? template : LanguagePack.fill(template, values.map { ($0.key, $0.value) })
    }

    /// True when `template` has a `{name}` placeholder (the generator's placeholder form).
    public static func hasPlaceholders(_ template: String) -> Bool {
        var rest = Substring(template)
        while let open = rest.firstIndex(of: "{") {
            rest = rest[rest.index(after: open)...]
            guard let close = rest.firstIndex(of: "}") else { return false }
            let name = rest[..<close]
            if let first = name.first, first.isASCII, first.isLetter || first == "_",
               name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }) { return true }
        }
        return false
    }

    /// A code-table raw value as an id segment (`search_wider` → `searchWider`), for ids keyed by a closed enum.
    public static func lowerCamel(_ raw: String) -> String {
        let parts = raw.split(separator: "_")
        guard let first = parts.first else { return raw }
        return String(first) + parts.dropFirst().map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
    }

    /// True when this pack's replies are not Chinese, so a Chinese character in what it sends is a leak (F-27 §5 item 4).
    public var forbidsHan: Bool { !["zh", "ja"].contains(replyLanguage) }

    /// F-27 §5 item 4: true when this pack forbids Chinese and `text` (built from a dynamic value) still has Chinese
    /// characters; the caller then records `han-out kind=<kind> id=<id>` (T-096d).
    public func leaksHan(_ text: String) -> Bool { forbidsHan && HanOut.containsHan(text) }
}

/// F-27 §5 item 4 (T-096a): the record line `han-out kind=<screen|model|prompt> id=<id>`, written when a pack that
/// forbids Chinese still sends a Chinese character (from a dynamic value). `scripts/records/read.py` counts them.
public enum HanOut {
    public enum Kind: String, Sendable, CaseIterable {
        case screen, model, prompt
    }

    public static func containsHan(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x3400...0x4DBF).contains($0.value) || (0x4E00...0x9FFF).contains($0.value) }
    }

    /// The record line for `text` sent under `pack`, or nil when there is nothing to report.
    public static func line(_ text: String, pack: LanguagePack, kind: Kind, id: String) -> String? {
        guard pack.forbidsHan, containsHan(text) else { return nil }
        return "han-out kind=\(kind.rawValue) id=\(id)"
    }
}
