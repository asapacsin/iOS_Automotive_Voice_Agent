/// F-27 §4 item 2 (T-096a): the hand-written side of `LanguagePack` (the packs themselves are generated into
/// `LanguagePack+Generated.swift` by scripts/codegen/language_packs.py). The App picks one pack at launch and passes it
/// in the initialiser of every part that makes text; there is no global current pack.
extension LanguagePack {
    /// The pack of the app language (F-26 §9); the reference pack `en` when none has that code.
    public static func of(_ language: AppLanguage) -> LanguagePack { named(language.rawValue) ?? .en }

    /// The pack whose folder is `code`, or nil. A new folder needs no code change (F-27 row 12).
    public static func named(_ code: String) -> LanguagePack? { all.first { $0.code == code } }

    /// The raw text of `id` (placeholders unfilled), or nil; for code that maps a built text back to its id.
    public func rawText(_ id: String) -> String? { texts[id] }

    /// A code-table raw value as an id segment (`search_wider` → `searchWider`), for ids keyed by a closed enum.
    public static func lowerCamel(_ raw: String) -> String {
        let parts = raw.split(separator: "_")
        guard let first = parts.first else { return raw }
        return String(first) + parts.dropFirst().map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
    }

    /// The same Han ranges as the gates (U+3400–U+4DBF, U+4E00–U+9FFF).
    public static func hasHan(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x3400...0x4DBF).contains($0.value) || (0x4E00...0x9FFF).contains($0.value) }
    }

    /// F-27 §5 item 4: true when this pack does not reply in Chinese and `text` (built from a dynamic value) still has
    /// Chinese characters; the caller then records `han-out kind=<kind> id=<id>`.
    public func leaksHan(_ text: String) -> Bool { replyLanguage != "zh" && Self.hasHan(text) }
}

/// F-27 §5 item 4: where Chinese left the app in a non-Chinese pack, for the `han-out` record line.
public enum HanOutKind: String, Sendable, Hashable, CaseIterable {
    case screen, model, prompt
}
