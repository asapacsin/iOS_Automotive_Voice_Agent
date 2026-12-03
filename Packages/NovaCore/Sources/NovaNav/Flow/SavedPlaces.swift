import Foundation
import NovaKit
import NovaPorts
import NovaTools

/// F-16 saved places (`A/nav/SavedPlaces.kt`, `SavedPlaceStore.kt`): one `Place` per slot, kept in
/// local settings. The coordinate is stored as Amap returned it (GCJ-02) and never converted again
/// (F-16 §10 row 4).
public struct SavedPlaces: Sendable {
    private let settings: any SettingsStore

    public init(settings: any SettingsStore) { self.settings = settings }

    static func key(_ slot: PlaceSlot) -> String { "saved_place_\(slot.rawValue)" }

    private struct Stored: Codable {
        var name: String
        var address: String?
        var latitude: Double
        var longitude: Double
        var datum: String
    }

    public func place(_ slot: PlaceSlot) -> Place? {
        guard let text = settings.string(Self.key(slot)),
              let stored = try? JSONDecoder().decode(Stored.self, from: Data(text.utf8)),
              let datum = CoordinateDatum(rawValue: stored.datum) else { return nil }
        return Place(id: "saved_\(slot.rawValue)", name: stored.name, address: stored.address,
                     coordinate: GeoCoordinate(latitude: stored.latitude, longitude: stored.longitude, datum: datum),
                     distanceMeters: nil)
    }

    public func save(_ place: Place, in slot: PlaceSlot) {
        let stored = Stored(name: place.name, address: place.address, latitude: place.coordinate.latitude,
                            longitude: place.coordinate.longitude, datum: place.coordinate.datum.rawValue)
        guard let data = try? JSONEncoder().encode(stored) else { return }
        settings.set(String(decoding: data, as: UTF8.self), for: Self.key(slot))
    }

    /// Slots that hold a place.
    public var setSlots: Set<PlaceSlot> { Set(PlaceSlot.allCases.filter { place($0) != nil }) }
}

/// `save_place`: finds the spoken address with an Amap text search (first result) and saves it.
/// Says nothing is saved unless it was (I-1).
public struct SavePlaceExecutor: ToolExecutor {
    public static let tool = "save_place"

    private let places: SavedPlaces
    private let search: any PlaceSearch

    /// F-27 §4 item 2 (T-096f): the words of the result (slot names, commands).
    private let pack: LanguagePack

    public init(places: SavedPlaces, search: any PlaceSearch, pack: LanguagePack = .zh) {
        self.pack = pack
        self.places = places
        self.search = search
    }

    public func execute(_ call: ToolCall) async -> ToolResult {
        guard let raw = call.arguments["slot"]?.stringValue, let slot = PlaceSlot(rawValue: raw) else {
            // F-09b §13 item 4 (T-031m): choosing; she may ask which slot. Nothing was saved.
            return ToolReply.failure(.invalidFieldValue, facts: ["saved": false, "slots": .array([.string(pack.fact.savedPlaceHome), .string(pack.fact.savedPlaceWork)])],
                                     may: [.askPick], mustNot: [.claimDone]).result
        }
        let address = (call.arguments["address"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !address.isEmpty else {
            return ToolReply.failure(.invalidFieldValue, facts: ["saved": false, "address": .null],
                                     may: [.askWhat], mustNot: [.claimDone, .invent]).result
        }
        let found: [Place]
        do {
            found = try await search.text(address, city: nil)
        } catch let error as AmapWebError {
            // F-09b §13 item 3 (T-031l): facts and rules, no sentence; nothing was saved.
            let cause = LookupReply.cause(of: error)
            return LookupReply.failed(cause == .keyMissing ? .amapWebKeyMissing : .liveInfoUnavailable, what: "address",
                                      cause: cause, facts: ["saved": false], mustNot: [.claimDone])
        } catch {
            return LookupReply.failed(.liveInfoUnavailable, what: "address", cause: .network, facts: ["saved": false],
                                      mustNot: [.claimDone])
        }
        guard let first = found.first else {
            return LookupReply.notFound(.noCandidates, what: address, facts: ["saved": false], may: [.askPlace],
                                        mustNot: [.claimDone])
        }
        let saved = Place(id: "saved_\(slot.rawValue)", name: first.name, address: first.address ?? address,
                          coordinate: first.coordinate, distanceMeters: nil)
        places.save(saved, in: slot)
        // Claim only what the store holds now (I-1): read the slot back.
        guard let stored = places.place(slot), stored.name == saved.name,
              stored.coordinate == saved.coordinate else {
            // F-09b §13 item 3 (T-031l): facts and rules, no sentence.
            return ToolReply.failure(.placeNotSaved, facts: ["what": "address", "saved": false], may: [.tryLater],
                                     mustNot: [.claimDone, .invent]).result
        }
        let label = slot == .home ? pack.fact.savedPlaceHome : pack.fact.savedPlaceWork
        let ask = slot == .home ? pack.fact.savedPlaceHomeCommand : pack.fact.savedPlaceWorkCommand
        // F-09b §13 item 5 (T-031n): what changed as facts.
        return .success([
            "slot": .string(slot.rawValue),
            "name": .string(saved.name),
        ].merging(ToolReply.success(facts: ["saved": .string(saved.name), "as": .string(label), "command": .string(ask)],
                                    may: [.nameCommand]).result.data) { $1 })
    }
}
