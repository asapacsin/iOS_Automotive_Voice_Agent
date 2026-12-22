import Foundation
import NovaKit
/// What a reply claims to have done (`A/voice/ActionClaimGuard.kt`).
public enum ClaimKind: String, Sendable, Hashable {
    /// A vehicle, phone or other action reported as done (「空调已打开」).
    case action
    /// 「导航已开始」: needs the navigation phase NAVIGATING as evidence.
    case navigationStarted
    /// 「正在播放」: needs verified playback.
    case musicPlaying
}

extension ClaimKind {
    /// Navigation and music need stronger evidence than a plain action, so they win.
    static func strongest(_ a: ClaimKind?, _ b: ClaimKind?) -> ClaimKind? {
        let rank: (ClaimKind?) -> Int = { k in
            switch k { case .navigationStarted: 3; case .musicPlaying: 2; case .action: 1; case nil: 0 }
        }
        return rank(a) >= rank(b) ? a : b
    }
}

/// Phrase tables for claims and driver requests. PROPOSED: the spec gives examples only; the Android
/// tables (`ActionClaimGuard.kt:447,671`) are an open EVIDENCE_REQUEST (STATUS.md, T-019).
/// F-27 §6 (T-096f): the words are the `claim.*` lists of phrases.json in every pack. Every pack is checked in either
/// app language (her reply follows the driver's language, F-26 §5 item 5); each pack's `claim.match` says how its
/// words match: `substring` (zh) in the clause as it is, `word` (en) as whole words of the lowercased clause.
public enum ClaimLexicon {
    static let packs = LanguagePack.all.keys.sorted().compactMap { LanguagePack.all[$0] }
    typealias Words = KeyPath<LanguagePack.ClaimTexts, [String]>

    /// Whether `text` has a word of `words`, by `pack`'s matching rule.
    static func has(_ text: String, _ words: [String], in pack: LanguagePack) -> Bool {
        guard !words.isEmpty else { return false }
        if pack.claim.match == "word" { return hasAny(folded(text), words) }
        return words.contains(where: text.contains)
    }

    /// Whether `text` has a word of the list `words` of any pack.
    static func has(_ text: String, _ words: Words) -> Bool {
        packs.contains { has(text, $0.claim[keyPath: words], in: $0) }
    }

    /// Whether `text` matches a pattern of the list `patterns` of any pack (`word` packs: the lowercased text).
    static func matches(_ text: String, _ patterns: Words) -> Bool {
        packs.contains { pack in
            let t = pack.claim.match == "word" ? folded(text) : text
            return pack.claim[keyPath: patterns].contains { t.range(of: $0, options: .regularExpression) != nil }
        }
    }

    /// F-15b §55 item 10 (T-040zh): a reply that says the trip plan is done (`claim.planDone`).
    public static func plansDone(_ text: String) -> Bool { has(text, \.planDone) }

    // MARK: Trip changes (F-15b §58 items 1, 3, T-040zk)

    /// What makes such a clause about the trip: `claim.tripWords`, `claim.tripDayPatterns` (第N天), or a stop's name.
    static func aboutTrip(_ clause: String, stops: [String]) -> Bool {
        if has(clause, \.tripWords) { return true }
        if matches(clause, \.tripDayPatterns) { return true }
        return stops.contains { !$0.isEmpty && clause.contains($0) }
    }

    /// The trip guard's sentences; negated ones dropped by the zh negations only, as before T-096f (the trip words
    /// are zh only).
    private static func tripClauses(_ text: String) -> [String] {
        // T-096i: understanding only: her reply is parsed (the zh negations of the zh-only trip words, T-096f) and split
        // at the marks of every language; nothing here is shown, said or sent.
        let negations = LanguagePack.zh.claim.negations  // T-096i: understanding only (see above)
        return text.split(whereSeparator: { "。！？!?；;\n".contains($0) }).map(String.init)
            .filter { clause in !negations.contains(where: clause.contains) }
    }

    /// §58 item 1: the reply says the plan was changed (a verb of `claim.tripChangeVerbs` with 行程, 第N天 or a stop
    /// name in the same sentence; negated sentences claim nothing). `stops` are names the reply may name (the plan's,
    /// and the names of the request's `set_trip_plan` calls).
    public static func tripChanged(_ text: String, stops: [String] = []) -> Bool {
        tripClauses(text).contains { c in has(c, \.tripChangeVerbs) && aboutTrip(c, stops: stops) }
    }

    /// §58 item 3: the reply says the trip is being updated in the background or will show later (`claim.background`).
    public static func tripInBackground(_ text: String, stops: [String] = []) -> Bool {
        tripClauses(text).contains { c in has(c, \.background) && aboutTrip(c, stops: stops) }
    }

    /// Lowercased with straight apostrophes, so 「I’ve」 and 「I've」 match alike.
    static func folded(_ text: String) -> String { text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'") }

    /// Whole-word match of `phrase` in folded `text` (letters, digits and apostrophes are word characters).
    static func hasWord(_ text: String, _ phrase: String) -> Bool {
        let escaped = NSRegularExpression.escapedPattern(for: phrase)
        return text.range(of: "(?<![a-z0-9'])" + escaped + "(?![a-z0-9'])", options: .regularExpression) != nil
    }

    static func hasAny(_ text: String, _ phrases: [String]) -> Bool { phrases.contains { hasWord(text, $0) } }

    /// An action claim: a `claim.action` phrase, or a `claim.actionPlain` form (「is on」, 「closed」, 「set to」…, which
    /// also describe the world: 「The museum is closed」) in a clause that names a car topic — review 2026-12-02.
    static func claimsAction(_ clause: String) -> Bool {
        has(clause, \.action) || (has(clause, \.actionPlain) && !topics(of: clause).subtracting([.music]).isEmpty)
    }

    /// Clauses of a reply: the Chinese marks, and an English full stop before a space or the end (「22.5度」 stays whole).
    static func clauses(_ text: String) -> [String] {
        let marked = text.replacingOccurrences(of: "\\.(\\s|$)", with: "\n", options: .regularExpression)
        // T-096i: understanding only: her reply is split at the clause marks of every language.
        return marked.split(whereSeparator: { "。！？!?；;\n，,、：:".contains($0) }).map(String.init)
    }

    /// `claim.negations`: failure words (en: not every 「n't」; 「…so you don't overheat」 still claims).
    static func negated(_ clause: String) -> Bool { has(clause, \.negations) }

    /// Every kind of claim in `text`, judged per clause. Negated clauses claim nothing.
    public static func claims(in text: String) -> Set<ClaimKind> {
        // Negation is judged per clause: 「已为您打开空调，如果还没凉下来请告诉我」 still claims.
        var found: Set<ClaimKind> = []
        for clause in clauses(text) where !negated(clause) {
            if has(clause, \.navigation) { found.insert(.navigationStarted) }
            else if has(clause, \.music) { found.insert(.musicPlaying) }
            else if claimsAction(clause) { found.insert(.action) }
        }
        return found
    }

    /// The strongest claim in `text`, or nil.
    public static func claim(in text: String) -> ClaimKind? {
        claims(in: text).reduce(nil) { ClaimKind.strongest($0, $1) }
    }

    // MARK: Claims per tool (F-12 §14 item 12, T-031b)

    /// What an action claim names. Each needs an ok result of the tool that controls it.
    public enum Topic: String, Sendable, Hashable, CaseIterable {
        case windows, climate, fan, music
    }

    /// PROPOSED word lists (`claim.topic.*`); words from comfort-eval failures are added there. zh: compound words
    /// only: a bare 风 or 度 would match 通风, 风格, 高度 or 速度 and disprove honest replies.
    static func topicWords(_ topic: Topic) -> Words {
        switch topic {
        case .windows: \.topicWindows
        case .climate: \.topicClimate
        case .fan: \.topicFan
        case .music: \.topicMusic
        }
    }

    static func topics(of clause: String) -> Set<Topic> {
        var found = Set(Topic.allCases.filter { has(clause, topicWords($0)) })
        // F-26 §5 item 5: 「set to 22 degrees」, 「调到了22度」: a number of degrees is a temperature.
        if matches(clause, \.degreesPatterns) { found.insert(.climate) }
        return found
    }

    /// The topics named by the claiming clauses of `text` (negated clauses claim nothing).
    public static func claimedTopics(in text: String) -> Set<Topic> {
        var found: Set<Topic> = []
        for clause in clauses(text) where !negated(clause) {
            if has(clause, \.music) || claimsAction(clause) {
                found.formUnion(topics(of: clause))
            }
        }
        return found
    }

    /// Whether an ok result of tool `name` (with its `data`) proves a claim about `topic`.
    public static func proves(_ name: String, _ data: [String: JSONValue], _ topic: Topic) -> Bool {
        switch name {
        case "control_window": return topic == .windows
        case "control_climate": return topic == .climate || topic == .fan
        case "control_music", "play_music": return topic == .music
        // F-13a §4 item 5 (T-032g): 「音乐音量已调到 6」 is proven by the media level read back from `set_volume`.
        case "set_volume": return topic == .music && data["target"] == .string("media")
        case "undo_last_change":
            // F-09b §4 item 3 (T-031j): an undo's ok backs the claims for the functions it restored.
            guard case .object(let restored)? = data["restored"] else { return false }
            switch topic {
            case .windows: return restored["windows"] != nil
            case .climate, .fan: return restored["climate"] != nil
            case .music: return false
            }
        default: return false
        }
    }

    /// Topics claimed in `text` that no ok result in `proofs` backs (empty: every named claim is backed).
    public static func unbackedTopics(in text: String, proofs: [(name: String, data: [String: JSONValue])]) -> Set<Topic> {
        claimedTopics(in: text).filter { topic in !proofs.contains { proves($0.name, $0.data, topic) } }
    }

    public static func asksForAction(_ utterance: String) -> Bool {
        has(utterance, \.request)
    }
}
