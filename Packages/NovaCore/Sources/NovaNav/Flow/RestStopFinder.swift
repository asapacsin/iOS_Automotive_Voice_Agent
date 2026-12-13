import Foundation
import NovaKit
import NovaPorts
import NovaTools

/// F-09b §14E item 3 (T-031t): `find_rest_stop(kind)`. With a route running (`routeAhead` gives its line): the next two
/// service areas ahead on it through `AlongRouteCorridor`, with distance and minutes. Otherwise: the nearest 2–3 coffee
/// shops or rest places around the `现在` location through the nearby search, with distance. Each result carries a
/// `place_id` (`OfferPlaces`) for `offer_choices`. Nothing is shown and nothing starts.
/// Log: `restStop source=<route|nearby> n=<count>` (no place names, I-8).
public struct RestStopFinder: ToolExecutor {
    public static let tool = "find_rest_stop"
    public enum Source: String, Sendable { case route, nearby }

    private let search: any PlaceSearch
    private let places: OfferPlaces
    private let here: @Sendable () async -> GeoCoordinate?
    private let routeAhead: @Sendable () async -> [GeoCoordinate]?
    private let tuning: OfferTuning
    private let onLine: @Sendable (String) -> Void

    /// `here`: the `现在` location (GCJ-02). `routeAhead`: the running route's line, nil without guidance on a highway.
    public init(search: any PlaceSearch, places: OfferPlaces, here: @escaping @Sendable () async -> GeoCoordinate?,
                routeAhead: @escaping @Sendable () async -> [GeoCoordinate]? = { nil }, tuning: OfferTuning = OfferTuning(),
                onLine: @escaping @Sendable (String) -> Void = { _ in }) {
        self.search = search
        self.places = places
        self.here = here
        self.routeAhead = routeAhead
        self.tuning = tuning
        self.onLine = onLine
    }

    public func execute(_ call: ToolCall) async -> ToolResult {
        let kind = call.arguments["kind"]?.stringValue ?? "any"
        let car = await here()
        if kind != "coffee", let line = await routeAhead(), line.count >= 2 {
            let items = await alongRoute(Self.ahead(line, from: car, upTo: tuning.restStopAheadMeters))
            if let items, !items.isEmpty { return reply(.route, items) }
            // Review fix: nothing along the route (or the corridor search failed): the nearby search, when the car is known.
            guard car != nil else { return items == nil ? routeFailed() : reply(.route, []) }
            onLine("restStop source=route n=0")
        }
        guard let car else {
            onLine("restStop source=nearby n=0")
            return ToolDispatcher.failure(.noLocation)
        }
        return await nearby(kind, around: car)
    }

    private func routeFailed() -> ToolResult {
        onLine("restStop source=route n=0")
        return ToolDispatcher.failure(.liveInfoUnavailable)
    }

    /// The service areas ahead (nil when the corridor search failed).
    private func alongRoute(_ line: [GeoCoordinate]) async -> [JSONValue]? {
        let polygon = AlongRouteCorridor.polygon(line)
        let keywords = LanguagePack.table(LanguagePack.source.alongRouteKeywords)["service_area"] ?? ""
        let found: [Place]
        do {
            found = polygon.isEmpty ? [] : try await search.polygon(keywords, vertices: polygon)
        } catch {
            return nil
        }
        let ordered = found.map { ($0, Self.metersAlong(line, to: $0.coordinate)) }.sorted { $0.1 < $1.1 }.prefix(2)
        var items: [JSONValue] = []
        for (place, meters) in ordered {
            let id = await places.add(place, prefix: "r")
            let minutes = Int((meters / 1000 / tuning.restStopHighwayKmh * 60).rounded())
            items.append(["place_id": .string(id), "name": .string(place.name), "distance_km": .double(Self.km(meters)),
                          "minutes": .int(Int64(minutes))])
        }
        return items
    }

    private func nearby(_ kind: String, around car: GeoCoordinate) async -> ToolResult {
        let table = LanguagePack.table(LanguagePack.source.restStopKeywords)
        let keywords = table[kind] ?? table["any"] ?? ""
        let found: [Place]
        do {
            found = try await search.aroundOnly(keywords, center: car, radiusMeters: tuning.restStopRadiusMeters, sort: .distance)
        } catch {
            onLine("restStop source=nearby n=0")
            return ToolDispatcher.failure(.liveInfoUnavailable)
        }
        let ordered = found.map { ($0, Double($0.distanceMeters ?? Int(SelfPosition.distanceMeters(car, $0.coordinate)))) }
            .sorted { $0.1 < $1.1 }.prefix(tuning.restStopNearbyCount)
        var items: [JSONValue] = []
        for (place, meters) in ordered {
            let id = await places.add(place, prefix: "r")
            items.append(["place_id": .string(id), "name": .string(place.name), "distance_km": .double(Self.km(meters))])
        }
        return reply(.nearby, items)
    }

    private func reply(_ source: Source, _ items: [JSONValue]) -> ToolResult {
        onLine("restStop source=\(source.rawValue) n=\(items.count)")
        guard !items.isEmpty else {
            return ToolReply.failure(.noResults, facts: ["source": .string(source.rawValue), "places": []],
                                     may: [.searchWider], mustNot: [.invent]).result
        }
        return ToolReply.success(facts: ["source": .string(source.rawValue), "places": .array(items), "shown": false],
                                 may: [.offerChoices], mustNot: [.claimStarted, .invent]).result
    }

    static func km(_ meters: Double) -> Double { (meters / 100).rounded() / 10 }

    /// The line from the vertex nearest the car on, cut after `upTo` metres.
    static func ahead(_ line: [GeoCoordinate], from car: GeoCoordinate?, upTo limit: Double) -> [GeoCoordinate] {
        var start = 0
        if let car {
            start = line.indices.min { SelfPosition.distanceMeters(car, line[$0]) < SelfPosition.distanceMeters(car, line[$1]) } ?? 0
        }
        var out = [line[start]]
        var total = 0.0
        for i in (start + 1)..<line.count {
            total += SelfPosition.distanceMeters(line[i - 1], line[i])
            out.append(line[i])
            if total >= limit { break }
        }
        return out.count >= 2 ? out : Array(line.suffix(2))
    }

    /// Metres along `line` to the vertex nearest `point`.
    static func metersAlong(_ line: [GeoCoordinate], to point: GeoCoordinate) -> Double {
        guard let nearest = line.indices.min(by: {
            SelfPosition.distanceMeters(point, line[$0]) < SelfPosition.distanceMeters(point, line[$1])
        }) else { return 0 }
        var total = 0.0
        if nearest > 0 { for i in 1...nearest { total += SelfPosition.distanceMeters(line[i - 1], line[i]) } }
        return total
    }
}
