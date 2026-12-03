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

    /// True when this pack's replies are not Chinese, so a Chinese character in what it sends is a leak (F-27 §5 item 4).
    public var forbidsHan: Bool { !["zh", "ja"].contains(replyLanguage) }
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
