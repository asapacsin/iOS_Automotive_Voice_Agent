import Foundation
import NovaKit
import NovaPorts

/// F-15b §71 (T-040zx): Macau and Hong Kong lookups, the name check and the router of legs that touch them.
public enum TripSar {
    // MARK: Item 1: which lookups are SAR lookups

    /// §71 item 1: the city texts that make a lookup a Macau or Hong Kong one (case-insensitive, contained).
    public static let aliases: [(region: SpecialRegion, words: [String])] = [
        (.macau, LanguagePack.source.macauAliases),
        (.hongKong, LanguagePack.source.hongKongAliases),
    ]

    /// A SAR lookup: the SARs its city text names, and the mainland cities it names beside them (「珠海,澳门」 → 珠海).
    public struct Lookup: Sendable, Hashable {
        public let regions: [SpecialRegion]
        public let mainland: [String]
    }

    /// §71 item 1: nil when the city text names no SAR (a mainland or empty city).
    public static func lookup(city: String?) -> Lookup? {
        guard var text = city?.lowercased(), !text.isEmpty else { return nil }
        var regions: [SpecialRegion] = []
        // Longest words first, so 香港岛 goes before 香港.
        for (region, words) in aliases {
            for w in words.sorted(by: { $0.count > $1.count }) where text.contains(w) {
                if !regions.contains(region) { regions.append(region) }
                text = text.replacingOccurrences(of: w, with: ",")
            }
        }
        guard !regions.isEmpty else { return nil }
        for w in LanguagePack.source.sarSuffixes { text = text.replacingOccurrences(of: w, with: ",") }
        let separators = CharacterSet(charactersIn: LanguagePack.source.listSeparators).union(.whitespacesAndNewlines)
        let mainland = text.components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .map { $0.hasSuffix(LanguagePack.source.citySuffix) && $0.count > 1 ? String($0.dropLast()) : $0 }
            .filter { !$0.isEmpty }
        return Lookup(regions: regions, mainland: mainland)
    }

    /// §71 item 2a: a result kept by a SAR lookup: in one of its SARs (§70's adcode/province rule), or in a mainland
    /// city its text names.
    public static func keeps(_ place: Place, _ lookup: Lookup) -> Bool {
        if let region = SpecialRegion.keptBy(place)?.region { return lookup.regions.contains(region) }
        return inCity(place, lookup.mainland)
    }

    /// The place is in one of `cities` (高德's `cityname` 「珠海市」 against 「珠海」, or its province).
    public static func inCity(_ place: Place, _ cities: [String]) -> Bool {
        let names = [place.city, place.province].compactMap { $0 }.filter { !$0.isEmpty }
        return cities.contains { c in
            let city = c.hasSuffix(LanguagePack.source.citySuffix) && c.count > 1 ? String(c.dropLast()) : c
            return !city.isEmpty && names.contains { $0.contains(city) }
        }
    }

    /// §71 item 3: the result is in one of the trip's cities (a SAR city text keeps that SAR, a mainland one its city).
    public static func inTrip(_ place: Place, cities: [String]) -> Bool {
        cities.contains { c in
            if let sar = lookup(city: c) { return keeps(place, sar) }
            return inCity(place, [c])
        }
    }

    /// §71 item 2b: the name asked again with the SAR's name in front; nil when it already starts with it.
    public static func prefixed(_ name: String, _ region: SpecialRegion) -> String? {
        let starts = region == .macau ? LanguagePack.source.macauPrefixes : [LanguagePack.source.hongKong]
        if starts.contains(where: name.hasPrefix) { return nil }
        return region.shortName + name
    }

    // MARK: Item 2: the name check

    static let prefixes = LanguagePack.source.macauPrefixes + [LanguagePack.source.hongKong]
    static let tails = LanguagePack.source.sarNameTails
    /// A result that names the asked place only as a landmark near it (「Public Toilet near Ruins of St. Paul's」).
    static let nearWords = LanguagePack.source.nearWords

    /// §71 item 2: the asked name with the SAR prefix and one generic tail removed, in simplified form.
    public static func core(_ asked: String) -> String {
        var s = simplified(asked).trimmingCharacters(in: .whitespaces)
        for p in prefixes.map(simplified) where s.hasPrefix(p) && s.count > p.count {
            s = String(s.dropFirst(p.count))
            break
        }
        for t in tails where s.hasSuffix(t) && s.count > t.count {
            s = String(s.dropLast(t.count))
            break
        }
        return s.trimmingCharacters(in: .whitespaces)
    }

    /// §71 item 2: the result's name contains the asked name's core (simplified, case-insensitive), and does not name
    /// it only as something nearby.
    public static func nameMatches(asked: String, found: String) -> Bool {
        let c = core(asked)
        guard !c.isEmpty else { return true }
        let name = simplified(found)
        guard name.contains(c) else { return false }
        let askedText = simplified(asked)
        return !nearWords.contains { name.contains($0) && !askedText.contains($0) }
    }

    /// F-15b §77 owner decision 2: the result does not name a near word (「附近」…) the asked name lacks.
    public static func nearOK(asked: String, found: String) -> Bool {
        let name = simplified(found), askedText = simplified(asked)
        return !nearWords.contains { name.contains($0) && !askedText.contains($0) }
    }

    /// F-15b §77 item 6 (T-040zzd): the name itself (simplified, lower case) with no spaces or punctuation; no
    /// prefix or tail removed (the score is over the length of `location`, as the PoC measured it).
    static func matchCore(_ name: String) -> String {
        String(simplified(name).unicodeScalars.filter {
            !CharacterSet.whitespacesAndNewlines.contains($0) && !CharacterSet.punctuationCharacters.contains($0)
                && !CharacterSet.symbols.contains($0)
        }.map(Character.init))
    }

    /// §77 item 6: the longest run of characters the two cores share, over the asked core's length (0 when empty).
    public static func score(asked: String, found: String) -> Double {
        let a = Array(matchCore(asked)), b = Array(matchCore(found))
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        var best = 0
        var row = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            var prev = 0
            for j in 1...b.count {
                let keep = row[j]
                row[j] = a[i - 1] == b[j - 1] ? prev + 1 : 0
                best = max(best, row[j])
                prev = keep
            }
        }
        return Double(best) / Double(a.count)
    }

    /// §77 item 6: the highest score; on a tie the core length closest to the asked core's, then the list's order.
    public static func best(asked: String, among names: [String]) -> (index: Int, score: Double)? {
        let n = matchCore(asked).count
        var out: (index: Int, score: Double, gap: Int)?
        for (i, name) in names.enumerated() {
            let s = score(asked: asked, found: name), gap = abs(matchCore(name).count - n)
            if let o = out, s < o.score || (s == o.score && gap >= o.gap) { continue }
            out = (i, s, gap)
        }
        return out.map { ($0.index, $0.score) }
    }

    /// §71 item 2: compared in simplified form (Foundation's Hant-Hans transform; works on Linux too); Latin letters
    /// lower case.
    static func simplified(_ text: String) -> String {
        (text.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? text).lowercased()
    }

    // MARK: Items 5-6: which router, border legs

    /// §71 item 5: a found place is a SAR place when 高德 gives it adcode 82/81 or `pname`/`cityname` 澳门/香港特别行政区.
    public static func isSarPlace(_ place: Place) -> Bool { SpecialRegion.keptBy(place) != nil }

    /// §71 item 6: a leg between a SAR place and a mainland place.
    public static func isBorder(_ a: TripStop, _ b: TripStop) -> Bool {
        a.placed && b.placed && isSarPlace(a.place) != isSarPlace(b.place)
    }

    /// §71 item 6: the card's line and the plan result's sentence (once per plan).
    public static let borderCardText = LanguagePack.zh.core.borderCard
    public static let permitNext = LanguagePack.zh.result.tripPermitNext
}
