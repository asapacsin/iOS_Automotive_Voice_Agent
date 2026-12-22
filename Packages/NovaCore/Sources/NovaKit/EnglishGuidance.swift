import Foundation

/// F-26 §5 item 8 (T-095e): the English turn-by-turn sentence, built by code from 高德 v5's step fields
/// (`navi.action`, `navi.assistant_action`, `road_name`, `step_distance`), never from 高德's own `instruction`:
/// 「In {distance}, {action}{ onto {road_name}}{, then {assistant_action}}.」
/// - an empty action: 「In {distance}, continue{ on {road_name}}.」
/// - assistant 「Arrival at destination」: 「In {distance}, you arrive at your destination.」
/// - a Han character left in a road: the road is spoken as its pinyin; in an action (or assistant action): the action
///   becomes 「continue」 (an assistant action is dropped); each such field is listed in `hanFields` for the record
///   line `guidance-han field=<road|action>`.
public enum EnglishGuidance {
    public struct Sentence: Sendable, Hashable {
        public let text: String
        /// The road as shown on the HUD (pinyin when 高德 gave it in Chinese); nil when the step has none.
        public let road: String?
        /// `road` and/or `action`, in that order, when a Han character was replaced.
        public let hanFields: [String]
    }

    // T-096i: understanding only: 高德's own assistant_action value, matched (lower-cased), never spoken.
    public static let arrival = "arrival at destination"

    /// The words are the pack's `spoken.guidance.*` entries (F-27 §5 item 2, T-096i); the route engine passes the en
    /// pack, the only one this path runs in.
    public static func sentence(distanceMeters: Int, action: String?, assistantAction: String?,
                                road: String?, pack: LanguagePack) -> Sentence {
        var han: [String] = []
        var roadText = clean(road)
        if let r = roadText, Pinyin.hasHan(r) {
            han.append("road")
            roadText = clean(Pinyin.latin(r))
        }
        var actionText = clean(action)
        var assistant = clean(assistantAction)
        var actionHan = false
        if let a = actionText, Pinyin.hasHan(a) { actionHan = true; actionText = nil }
        if let a = assistant, Pinyin.hasHan(a) { actionHan = true; assistant = nil }
        if actionHan { han.append("action") }
        let distance = distanceText(distanceMeters, pack: pack)
        let words = pack.spoken
        let text: String
        if assistant?.lowercased() == arrival {
            text = words.guidanceArrive(distance: distance)
        } else {
            let then = assistant.map { words.guidanceThen(action: lowerFirst($0)) } ?? ""
            if let actionText {
                text = words.guidanceStep(distance: distance, action: lowerFirst(actionText),
                                          road: roadText.map { words.guidanceOnto(road: $0) } ?? "", then: then)
            } else {
                text = words.guidanceStep(distance: distance, action: words.guidanceContinue,
                                          road: roadText.map { words.guidanceOn(road: $0) } ?? "", then: then)
            }
        }
        return Sentence(text: text, road: roadText, hanFields: han)
    }

    /// 「300 metres」 under a kilometre; 「1.4 kilometres」 from a kilometre on (one decimal, 「2 kilometres」 when whole).
    public static func distanceText(_ meters: Int, pack: LanguagePack) -> String {
        let m = max(0, meters), words = pack.spoken
        if m < 1000 { return m == 1 ? words.guidanceMetre : words.guidanceMetres(count: m) }
        let tenths = Int((Double(m) / 100).rounded())
        let km = tenths % 10 == 0 ? "\(tenths / 10)" : "\(tenths / 10).\(tenths % 10)"
        return km == "1" ? words.guidanceKilometre : words.guidanceKilometres(count: km)
    }

    static func lowerFirst(_ s: String) -> String {
        guard let first = s.first else { return s }
        return first.lowercased() + s.dropFirst()
    }

    static func clean(_ s: String?) -> String? {
        let t = (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}

/// F-26 §5 items 8–9 (T-095e): pinyin for text that still has Chinese characters (a road 高德 left in Chinese, a shown
/// name from a source without English). Each Han character goes through Foundation's Mandarin→Latin transform with
/// the tone marks stripped (`applyingTransform(.mandarinToLatin)` + `.stripDiacritics`; works on Darwin and in
/// swift-corelibs-foundation 6.1 on Linux). One capitalised syllable per character, so 人民东路 → 「Ren Min Dong Lu」;
/// Latin, digits and punctuation stay as they are. A character the transform cannot read is dropped.
public enum Pinyin {
    public static func hasHan(_ text: String) -> Bool { text.contains(where: isHan) }

    public static func isHan(_ character: Character) -> Bool {
        character.unicodeScalars.contains { (0x3400...0x9FFF).contains($0.value) || (0xF900...0xFAFF).contains($0.value) }
    }

    public static func latin(_ text: String) -> String {
        var out = ""
        var previousHan = false
        for character in text {
            if isHan(character) {
                let syllable = toneless(String(character))
                guard !syllable.isEmpty else { continue }
                if !out.isEmpty, !(out.last?.isWhitespace ?? true) { out += " " }
                out += syllable.prefix(1).uppercased() + syllable.dropFirst()
                previousHan = true
            } else {
                if previousHan, !character.isWhitespace, !character.isPunctuation { out += " " }
                out.append(character)
                previousHan = false
            }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    /// The pinyin line under a shown name (§5 item 9); nil when the name has no Chinese character.
    public static func subtitle(_ name: String) -> String? { hasHan(name) ? latin(name) : nil }

    /// F-26 §5 item 9 (T-095e review): the line under a shown name in the app language: pinyin in English mode for a
    /// name that still has a Chinese character; nil in Chinese mode or for a name with none.
    public static func subtitle(_ name: String, language: AppLanguage) -> String? {
        language == .en ? subtitle(name) : nil
    }

    static func toneless(_ han: String) -> String {
        let latin = han.applyingTransform(.mandarinToLatin, reverse: false) ?? ""
        let plain = latin.applyingTransform(.stripDiacritics, reverse: false) ?? latin
        let out = plain.lowercased().trimmingCharacters(in: .whitespaces)
        return out.contains(where: isHan) ? "" : out
    }
}
