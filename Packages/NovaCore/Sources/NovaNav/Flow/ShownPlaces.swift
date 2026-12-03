import Foundation
import NovaPorts
import Synchronization

/// F-26 §5 item 9 (T-095e): what is shown can be sent back (read shape = write shape). In English mode the session
/// keeps each shown place by its shown name; a `navigate_to`, `show_place` or `show_on_map` name equal to a shown name,
/// ignoring case, spaces and punctuation, goes to that place with no new search. Any other name is searched as given.
/// Only English mode creates one (the App passes nil in Chinese). F-27 §4 item 4 (T-096g): a place is kept by both
/// forms of its `PlaceName`, so a `display` (or the `search` map name) sent back maps to its place.
public final class ShownPlaces: Sendable {
    /// A shown place and how its route is asked for (F-15b §47: OSRM abroad, §71: Macau/Hong Kong).
    public struct Entry: Sendable, Hashable {
        public let place: Place
        public let abroad: Bool
        public let sar: Bool
    }

    private let places = Mutex<[String: Entry]>([:])

    public init() {}

    /// Case, spaces and punctuation dropped: 「Zhuhai Huafa Shopping Center」 = 「zhuhai huafa shopping-center」.
    public static func key(_ name: String) -> String {
        String(name.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }

    public func remember(_ shown: [Place], abroad: Bool = false, sar: Bool = false) {
        // T-096g review: a name shared by several shown places (a brand keyword) names none of them; it is dropped,
        // so a call with it searches again.
        var owners: [String: Set<String>] = [:]
        for place in shown {
            for name in Set([place.placeName.display, place.placeName.search]) { owners[Self.key(name), default: []].insert(place.id) }
        }
        places.withLock { map in
            for place in shown {
                let entry = Entry(place: place, abroad: abroad, sar: sar)
                for name in Set([place.placeName.display, place.placeName.search]) {
                    let key = Self.key(name)
                    guard !key.isEmpty else { continue }
                    if owners[key, default: []].count > 1 { map[key] = nil } else { map[key] = entry }
                }
            }
        }
    }

    public func match(_ name: String) -> Entry? {
        let key = Self.key(name)
        guard !key.isEmpty else { return nil }
        return places.withLock { $0[key] }
    }

    /// A new session starts with nothing shown.
    public func clear() { places.withLock { $0 = [:] } }
}
