import Foundation
import NovaKit

/// F-15b §74 item 1 (T-040zza): the ids `find_events` gives its items, kept for the conversation (across a reconnect).
/// `e<n>` per entry in result order; an entry with several venues gets `e<n>a`, `e<n>b`, … in its venue order. An entry
/// listed again keeps its ids. A new conversation starts at `e1` (`reset`).
public actor EventIDs {
    /// One id's entry and venue (nil: the entry has no confirmed venue).
    public struct Chosen: Sendable, Hashable {
        public let entry: EventEntry
        public let venue: String?
    }

    private var byID: [String: Chosen] = [:]
    private var idsOf: [String: [String]] = [:]
    private var next = 1

    public init() {}

    public func reset() {
        byID = [:]
        idsOf = [:]
        next = 1
    }

    /// The entry's key: an entry is the same one when its name and city are.
    static func key(_ e: EventEntry) -> String { e.city + "|" + e.name }

    /// The entry's venues in its venue order (live-info §44 item 1a); empty without a confirmed venue.
    public static func venues(_ e: EventEntry) -> [String] {
        e.confirmedVenues  // F-15b §77 item 3: the list from the source, never split
    }

    /// The entry's ids (assigned on first sight), one per venue when it has several.
    @discardableResult
    public func ids(for e: EventEntry) -> [String] {
        if let known = idsOf[Self.key(e)] { return known }
        let venues = Self.venues(e)
        let base = "e\(next)"
        next += 1
        var out: [String] = []
        if venues.count > 1 {
            // F-15b §77: the event's own id names the event, no venue (she asks which one).
            byID[base] = Chosen(entry: e, venue: nil)
            for (i, v) in venues.enumerated() {
                let id = base + String(UnicodeScalar(UInt8(97 + min(i, 25))))
                byID[id] = Chosen(entry: e, venue: v)
                out.append(id)
            }
        } else {
            byID[base] = Chosen(entry: e, venue: venues.first)
            out.append(base)
        }
        idsOf[Self.key(e)] = out
        return out
    }

    /// nil: an id this conversation never gave.
    public func chosen(_ id: String) -> Chosen? { byID[id.trimmingCharacters(in: .whitespaces)] }

    /// Item 1: the result's items: one per venue for a multi-venue entry, each with its id and 「场馆：<that venue>」.
    /// F-15b §77 (T-040zzd): one item per event with its id and `venues` `[{id, name, city}]`, one id per venue
    /// (`e<n>a`, `e<n>b`, … in list order; one venue: the event's own id).
    /// F-27 §4 item 2 (T-096c fix): the facts and picture texts in the session `pack`.
    public func items(_ events: [EventEntry], pack: LanguagePack) -> [JSONValue] {
        var out: [JSONValue] = []
        for e in events {
            let ids = ids(for: e)
            guard case .object(var o) = e.json(pack: pack) else { continue }
            let id = ids.count > 1 ? String(ids[0].dropLast()) : ids[0]
            o["id"] = .string(id)
            let cities = Dictionary(e.venues.map { ($0.name, $0.city) }, uniquingKeysWith: { a, _ in a })
            let names = Self.venues(e)
            if !names.isEmpty {
                o["venues"] = .array(zip(ids, names).map { vid, name in
                    ["id": .string(vid), "name": .string(name), "city": .string(EventCity.shown(cities[name] ?? e.city, pack: pack))]
                })
            }
            out.append(.object(o))
        }
        return out
    }
}
