import Foundation
import NovaKit
import NovaPorts
import NovaTools

/// F-09b §14E item 2 (T-031t): one row of the fixed destination table (pack `source.offerDestinations`,
/// `name|lat|lon|region|tag,tag`; GCJ-02; region CN, HK or MO).
public struct DestinationRow: Sendable, Hashable {
    public let name: String
    public let coordinate: GeoCoordinate
    public let region: String
    public let tags: [String]

    public static func parse(_ line: String) -> DestinationRow? {
        let f = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard f.count == 5, let lat = Double(f[1]), let lon = Double(f[2]) else { return nil }
        return DestinationRow(name: f[0], coordinate: GeoCoordinate(latitude: lat, longitude: lon, datum: .gcj02),
                              region: f[3], tags: f[4].split(separator: ",").map(String.init))
    }

    public static var table: [DestinationRow] { LanguagePack.source.offerDestinations.compactMap(parse) }
}

/// F-09b §14E item 2 (T-031t): `suggest_destinations(days, max_drive_hours?, interests?)`. From the `现在` location,
/// the table's places in reach by straight line are asked for real drive times from the route service the trip
/// planner uses (one request: every candidate to the origin; the way back is taken as the way there), cached per origin
/// district for a day; up to 5 within `max_drive_hours` come back, best tag match first, with name, drive minutes and
/// tags and a `place_id` for `offer_choices`. The table covers mainland China, Hong Kong and Macau; from abroad,
/// `NO_CANDIDATES` with `may` [suggest_from_knowledge]. Log: `suggestDestinations n=<count>` (I-8).
public actor DestinationSuggester: ToolExecutor {
    public static let tool = "suggest_destinations"
    /// Farther than this from every table place counts as abroad (outside the table's area).
    static let abroadKm = 1500.0
    /// The origin's own city is no suggestion.
    static let minKm = 10.0

    private let times: any DrivingTimes
    private let places: OfferPlaces
    private let here: @Sendable () async -> GeoCoordinate?
    private let district: @Sendable () async -> String?
    private let today: @Sendable () -> Int
    private let tuning: OfferTuning
    private let onLine: @Sendable (String) -> Void
    private var cache: (key: String, times: [String: DrivingTime], asked: Set<String>) = ("", [:], [])

    /// `district`: the origin's district code (the cache key with `today`); nil keys on the rounded coordinate.
    public init(times: any DrivingTimes, places: OfferPlaces, here: @escaping @Sendable () async -> GeoCoordinate?,
                district: @escaping @Sendable () async -> String? = { nil },
                today: @escaping @Sendable () -> Int = { Int(Date().timeIntervalSince1970 / 86_400) },
                tuning: OfferTuning = OfferTuning(), onLine: @escaping @Sendable (String) -> Void = { _ in }) {
        self.times = times
        self.places = places
        self.here = here
        self.district = district
        self.today = today
        self.tuning = tuning
        self.onLine = onLine
    }

    public func execute(_ call: ToolCall) async -> ToolResult {
        let days = Int(call.arguments["days"]?.intValue ?? 1)
        let hours: Double = switch call.arguments["max_drive_hours"] {
        case .int(let v)?: Double(v)
        case .double(let v)?: v
        default: days <= 3 ? 3 : 6
        }
        var interests: [String] = []
        if case .array(let list)? = call.arguments["interests"] { interests = list.compactMap(\.stringValue) }
        guard let origin = await here() else {
            onLine("suggestDestinations n=0")
            return ToolDispatcher.failure(.noLocation)
        }
        let table = DestinationRow.table
        var kmTo: [String: Double] = [:]
        for row in table { kmTo[row.name] = SelfPosition.distanceMeters(origin, row.coordinate) / 1000 }
        let nearestKm = kmTo.values.min() ?? .infinity
        if CoordinateConverter.outOfChina(origin.latitude, origin.longitude) || nearestKm > Self.abroadKm {
            onLine("suggestDestinations n=0")
            return ToolReply.failure(.noCandidates, facts: ["abroad": true, "drive_time_checked": false],
                                     may: [.suggestFromKnowledge], mustNot: [.claimDone]).result
        }
        let wanted = Self.tags(interests)
        let reach = Self.minKm...max(Self.minKm, hours * tuning.suggestStraightKmh)
        var scored: [Candidate] = []
        for row in table {
            let km = kmTo[row.name] ?? .infinity
            guard reach.contains(km) else { continue }
            scored.append(Candidate(row: row, score: row.tags.filter { wanted.contains($0) }.count, km: km, minutes: 0))
        }
        let candidates = Array(scored.sorted(by: Candidate.byScoreThenKm).prefix(tuning.suggestQueries))
        let key = "\(await district() ?? Self.cell(origin))|\(today())"
        if cache.key != key { cache = (key, [:], []) }
        let missing: [DestinationRow] = candidates.map { $0.row }.filter { !cache.asked.contains($0.name) }
        if !missing.isEmpty {
            do {
                let found = try await times.drivingTimes(origins: missing.map { $0.coordinate }, destination: origin)
                for (row, time) in zip(missing, found) {
                    cache.asked.insert(row.name)
                    if let time { cache.times[row.name] = time }
                }
            } catch {
                if candidates.allSatisfy({ cache.times[$0.row.name] == nil }) {
                    onLine("suggestDestinations n=0")
                    return ToolDispatcher.failure(.routeTimesUnavailable)
                }
            }
        }
        var timed: [Candidate] = []
        for c in candidates {
            guard let t = cache.times[c.row.name] else { continue }
            let minutes = Int((Double(t.seconds) / 60).rounded())
            if Double(minutes) <= hours * 60 { timed.append(Candidate(row: c.row, score: c.score, km: c.km, minutes: minutes)) }
        }
        let within = timed.sorted(by: Candidate.byScoreThenMinutes).prefix(tuning.suggestMax)
        var items: [JSONValue] = []
        for c in within {
            let (row, minutes) = (c.row, c.minutes)
            let place = Place(id: "offer-\(row.name)", name: row.name, address: nil, coordinate: row.coordinate,
                              distanceMeters: nil, city: row.name, countryCode: row.region == "CN" ? nil : row.region)
            let id = await places.add(place, prefix: "d")
            items.append(["place_id": .string(id), "name": .string(row.name), "drive_minutes": .int(Int64(minutes)),
                          "tags": .array(row.tags.map(JSONValue.string))])
        }
        onLine("suggestDestinations n=\(items.count)")
        let facts: [String: JSONValue] = ["places": .array(items), "days": .int(Int64(days)), "max_drive_hours": .double(hours)]
        guard !items.isEmpty else {
            return ToolReply.failure(.noResults, facts: facts, may: [.askWhatKind], mustNot: [.invent]).result
        }
        return ToolReply.success(facts: facts, may: [.offerChoices], mustNot: [.invent, .claimStarted]).result
    }

    /// The table tags the driver's interests name (a tag itself, or a `source.destinationTagAliases` word).
    static func tags(_ interests: [String]) -> Set<String> {
        let aliases = LanguagePack.table(LanguagePack.source.destinationTagAliases)
        let known = Set(DestinationRow.table.flatMap(\.tags))
        var out = Set<String>()
        for raw in interests {
            let word = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if known.contains(word) { out.insert(word) }
            if let tag = aliases[word] { out.insert(tag) }
            for tag in known where word.contains(tag) { out.insert(tag) }
        }
        return out
    }

    struct Candidate {
        let row: DestinationRow
        let score: Int
        let km: Double
        let minutes: Int

        static func byScoreThenKm(_ a: Candidate, _ b: Candidate) -> Bool { a.score != b.score ? a.score > b.score : a.km < b.km }
        static func byScoreThenMinutes(_ a: Candidate, _ b: Candidate) -> Bool {
            a.score != b.score ? a.score > b.score : a.minutes < b.minutes
        }
    }

    /// About 5 km cells: the cache key without a district code.
    static func cell(_ c: GeoCoordinate) -> String {
        [Int((c.latitude * 20).rounded()), Int((c.longitude * 20).rounded())].map(String.init).joined(separator: "/")
    }
}
