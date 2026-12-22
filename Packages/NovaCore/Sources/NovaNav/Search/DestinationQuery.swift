import Foundation
import NovaKit
import NovaPorts

/// F-16 query building (`A/nav/LiveDestinationCandidateSource.kt`): strip filler and navigation verbs,
/// sort nearby and category queries by distance and named places by Amap weight, and retry once with
/// the verbatim text when the stripped query finds nothing.
///
/// PROPOSED: the verb, filler and category tables (`place.*` in phrases.json, F-27 T-096f); the Android tables (`DestinationQueryTest`)
/// are an EVIDENCE_REQUEST. The spec names 导航去, 带我去 and 附近的.
public struct DestinationQuery: Sendable, Hashable {
    /// The text as the model gave it, trimmed.
    public let verbatim: String
    /// What is searched first.
    public let stripped: String
    public let sort: PlaceSort

    static let verbs = LanguagePack.understood(\.place.verbs)
    static let nearby = LanguagePack.understood(\.place.nearby)
    /// The pack particles (`place.trailing`) and end punctuation.
    static let trailing = Set(LanguagePack.understood(\.place.trailing).compactMap(\.first))
        // T-096i: understanding only; end punctuation stripped from the destination text, never shown.
        .union(["。", "！", "？", "!", "?", ".", "，", ","])
    /// A category search ranks by distance even without 附近 (附近的加油站 and 加油站 mean the same).
    static let categories = LanguagePack.understood(\.place.categories)

    public init(_ text: String) {
        verbatim = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var core = verbatim
        if let verb = Self.verbs.first(where: { core.hasPrefix($0) }) { core.removeFirst(verb.count) }
        var near = false
        if let word = Self.nearby.first(where: { core.hasPrefix($0) }) {
            core.removeFirst(word.count)
            near = true
        }
        while let last = core.last, Self.trailing.contains(last) { core.removeLast() }
        core = core.trimmingCharacters(in: .whitespaces)
        stripped = core.isEmpty ? verbatim : core
        let category = Self.categories.contains { core.contains($0) }
        sort = near || category ? .distance : .weight
    }

    /// The queries to try in order: stripped, then verbatim when it differs.
    public var attempts: [String] { stripped == verbatim ? [verbatim] : [stripped, verbatim] }
}

/// F-16 §3: a fix is fresh for 30 s, usable (provisional) up to 10 min, and only with accuracy ≤ 2000 m.
public enum LocationQuality: Sendable, Hashable {
    case fresh, provisional

    public static func of(_ fix: LocationFix, at now: NovaInstant,
                          tuning: AmapWebTuning = AmapWebTuning()) -> LocationQuality? {
        guard fix.horizontalAccuracyMeters >= 0,
              fix.horizontalAccuracyMeters <= Double(tuning.locationMaxAccuracyMeters) else { return nil }
        let age = now - fix.timestamp
        if age <= tuning.locationFresh { return .fresh }
        if age <= tuning.locationProvisional { return .provisional }
        return nil
    }
}
