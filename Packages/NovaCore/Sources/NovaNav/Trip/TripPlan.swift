import Foundation
import NovaKit
import NovaPorts
import NovaTools

/// F-15b §15 (T-040l): a plan of 1–5 days, each a `TripList`, with an optional name and a current day (the last day
/// made, edited, read or routed). `revision` rises with every change of any day, so a kept trip route or a slow
/// lookup can tell the plan moved on. Pure.
public struct TripPlan: Sendable, Hashable {
    public static let maxDays = 5
    public static let maxName = 20

    public var name: String?
    /// §36 item 1 (T-040o): the trip is outside China; its names are searched on Apple.
    public var abroad = false
    /// §36 item 2d (T-040p): an `abroad` trip's city ("Tokyo, Japan"), the default of `navigate_to` while it runs.
    public var city: String?
    public private(set) var days: [TripList] = [TripList()] {
        didSet { mergeAdjacent(); assignIDs() }
    }
    /// §52 item 1 (T-040zb): the number of the next stop id (`s<n>`); ids are never reused within a plan.
    private var nextStopID = 1
    /// 1-based.
    public private(set) var currentDay = 1
    public private(set) var revision = 0
    /// §48 item 6 (T-040t): optional places the fit left out, resolved, not shown as cards.
    public var spare: [TripStop] = []
    /// §48 item 3: the day budget in minutes the plan was fitted to; nil for a plan never fitted.
    public var budgetMinutes: Int?
    /// §49 item 2 (T-040u): what the driver said about the trip that code cannot measure (≤ 60 characters); echoed to
    /// the model with the hotel choices, never read by code.
    public var wishes: String?
    /// F-15b §61 item 3 (T-040zn): what the driver asked for, written by the model (`set_trip_plan` `asked`); stored,
    /// saved and shown, never compared with the stops by code.
    public var asked: TripAsked?

    public init() {}

    public init(name: String?, days: [TripList], currentDay: Int = 1) {
        self.name = name
        self.days = days.isEmpty ? [TripList()] : Array(days.prefix(Self.maxDays))
        self.currentDay = min(max(currentDay, 1), self.days.count)
        mergeAdjacent()
        assignIDs()
    }

    /// F-15b §63 (T-040zp): every plan, however written (plan_trip, a screen edit, a reopened saved plan), never has
    /// the same place twice in a row within a day.
    private mutating func mergeAdjacent() {
        guard days.contains(where: { TripList.mergedAdjacent($0.stops).count != $0.count }) else { return }
        var out = days
        for d in out.indices { out[d].mergeAdjacent() }
        days = out
    }

    /// §52 item 1: every stop gets a stable id. A stop without one gets `s<n>`; the two copies of one night's hotel
    /// (same place, both new) get the same id. An id already given is kept.
    private mutating func assignIDs() {
        var used = Set<String>()
        for day in days { for s in day.stops where !s.id.isEmpty { used.insert(s.id) } }
        for id in used {
            if id.hasPrefix("s"), let n = Int(id.dropFirst()), n >= nextStopID { nextStopID = n + 1 }
        }
        guard days.contains(where: { $0.stops.contains { $0.id.isEmpty } }) else { return }
        var fresh: [String: String] = [:]
        var out = days
        for d in out.indices {
            var stops = out[d].stops
            for i in stops.indices where stops[i].id.isEmpty {
                let key = stops[i].role == .hotel ? "hotel|\(stops[i].place.id)" : ""
                if !key.isEmpty, let known = fresh[key] {
                    stops[i].id = known
                } else {
                    stops[i].id = "s\(nextStopID)"
                    nextStopID += 1
                    if !key.isEmpty { fresh[key] = stops[i].id }
                }
            }
            out[d].setIDs(stops.map(\.id))
        }
        days = out
    }

    /// §52 item 1: the stop with this id and its day (1-based); the first copy of a night's hotel.
    public func stop(id: String) -> (day: Int, stop: TripStop)? {
        allStops.first { $0.stop.id == id }
    }

    /// §52 item 3 (T-040zb): the whole plan written by `set_trip_plan` (already checked). Stops keep their ids; the
    /// current day stays when it still exists. Always a change.
    public mutating func write(days lists: [TripList]) {
        days = lists.isEmpty ? [TripList()] : Array(lists.prefix(Self.maxDays))
        currentDay = min(max(currentDay, 1), days.count)
        revision += 1
    }

    /// §52 item 4: the stop with `id` is now placed at `place` (a background retry found it); false when gone.
    public mutating func place(id: String, at place: Place) -> Bool {
        var found = false
        for d in days.indices {
            // Review fix (T-040zp): a set can merge stops and shift indexes, so each copy is found afresh.
            while d < days.count, let i = days[d].stops.firstIndex(where: { $0.id == id && !$0.placed }) {
                let s = days[d].stops[i]
                var stop = TripStop(index: 0, asked: s.asked, place: place, distanceMeters: s.distanceMeters, mark: s.mark,
                                    role: s.role, minutes: s.minutes, importance: s.importance, id: s.id, placed: true,
                                    pickedBy: s.pickedBy, event: s.event, location: s.location, query: s.query)
                stop.legSeconds = nil
                days[d].set(stop, at: i + 1)
                found = true
            }
        }
        if found { revision += 1 }
        return found
    }

    public var dayCount: Int { days.count }
    public var stopCount: Int { days.reduce(0) { $0 + $1.count } }
    public var isEmpty: Bool { stopCount == 0 }

    /// F-15b §52 item 11 (T-040zd): when the driver starts speaking, warm the Photon connection only while a trip
    /// abroad (outside China) is on screen: the plan has a stop and its cards are not hidden (§52 item 9). The
    /// 30 s limit is the search's own.
    public static func warmsPhoton(_ plan: TripPlan, cardsHidden: Bool) -> Bool {
        plan.abroad && !plan.isEmpty && !cardsHidden
    }

    /// The current day's list. Setting it is a change only when the list itself changed (a photo link is not).
    public var current: TripList {
        get { days[currentDay - 1] }
        set {
            let changed = newValue.generation != days[currentDay - 1].generation
            days[currentDay - 1] = newValue
            if changed { revision += 1 }
        }
    }

    /// Makes `day` (1…dayCount) the current day; false when out of range.
    /// Another day is a plan change (a kept route or a slow lookup of the old day no longer applies).
    public mutating func select(_ day: Int) -> Bool {
        guard (1...days.count).contains(day) else { return false }
        if day != currentDay {
            currentDay = day
            revision += 1
        }
        return true
    }

    /// §52 item 9 (T-040zc): the day in front on the screen; not a plan change (no revision).
    public mutating func show(_ day: Int) {
        currentDay = min(max(day, 1), days.count)
    }

    /// §15 item 2: replaces day d (d ≤ dayCount + 1, at most 5 days); false when out of range.
    public mutating func replaceDay(_ day: Int, with list: TripList) -> Bool {
        guard day >= 1, day <= min(days.count + 1, Self.maxDays) else { return false }
        if day == days.count + 1 {
            days.append(list)
        } else {
            days[day - 1] = list
        }
        currentDay = day
        revision += 1
        return true
    }

    /// §15 item 6, §55 item 3: a new plan of those days (at most 5), the first day with stops current; the name goes
    /// with the old plan.
    public mutating func replaceAll(withDays lists: [TripList]) {
        days = lists.isEmpty ? [TripList()] : Array(lists.prefix(Self.maxDays))
        // The first day with stops is current (a day where nothing was found stays, empty).
        currentDay = (days.firstIndex { $0.count > 0 } ?? 0) + 1
        name = nil
        spare = []
        budgetMinutes = nil
        wishes = nil
        revision += 1
    }

    /// The whole plan becomes one day (phase 1); the name goes with the old plan.
    public mutating func replaceAll(with list: TripList) {
        days = [list]
        currentDay = 1
        name = nil
        spare = []
        budgetMinutes = nil
        wishes = nil
        revision += 1
    }

    /// §15 item 2: `clear day=d` removes that day; later days move up. The last day left becomes an empty day.
    public mutating func removeDay(_ day: Int) -> Bool {
        guard (1...days.count).contains(day) else { return false }
        days.remove(at: day - 1)
        if days.isEmpty { days = [TripList()] }
        currentDay = min(max(day - 1, 1), days.count)
        revision += 1
        return true
    }

    /// `clear` without `day`: the whole plan is cleared (the name too).
    public mutating func clearAll() {
        days = [TripList()]
        currentDay = 1
        name = nil
        spare = []
        budgetMinutes = nil
        wishes = nil
        asked = nil
        revision += 1
    }

    /// §12: a photo link for every stop of that place, on any day; not a change.
    public mutating func setPhoto(placeID: String, url: URL?) {
        days = days.map { day in
            var d = day
            d.setPhoto(placeID: placeID, url: url)
            return d
        }
    }

    /// §28 item 3 (T-040n): the days ordered again; the name is kept, day 1 becomes current. Always a change.
    public mutating func arrange(days lists: [TripList]) {
        days = lists.isEmpty ? [TripList()] : Array(lists.prefix(Self.maxDays))
        currentDay = min(max(currentDay, 1), days.count)
        revision += 1
    }

    /// §29 item 2: marks stop `index` (1-based) of `day` (1-based); a change.
    public mutating func mark(day: Int, index: Int, _ mark: TripMark?) {
        guard days.indices.contains(day - 1), (1...days[day - 1].count).contains(index) else { return }
        days[day - 1].setMark(at: index, mark)
        revision += 1
    }

    /// Every stop of the plan, by day.
    public var allStops: [(day: Int, stop: TripStop)] {
        days.enumerated().flatMap { d, list in list.stops.map { (d + 1, $0) } }
    }

    /// Replaces this plan with `other` (open); always a change.
    public mutating func load(_ other: TripPlan) {
        name = other.name
        abroad = other.abroad
        city = other.city
        days = other.days
        currentDay = other.currentDay
        spare = other.spare
        budgetMinutes = other.budgetMinutes
        wishes = other.wishes
        asked = other.asked
        revision += 1
    }
}

/// §14 and §16 item 8: what is written to `Application Support/trip/` (version 1). Per stop: asked name, place id,
/// name, address, district, coordinate (GCJ-02) and photo link. Not kept: generations, passed stops, the kept route.
public enum TripPlanFile {
    public static let version = 1

    struct Stop: Codable, Hashable {
        var asked: String
        var id: String
        var name: String
        var address: String?
        var district: String?
        var lat: Double
        var lng: Double
        var photo: String?
        /// T-040n §29 item 2 (optional, so older files still read): visited / skipped, driving seconds, city.
        var mark: TripMark?
        var leg: Int?
        var city: String?
        /// T-040o §37 (optional): role, a picked hotel, Apple's country code.
        var role: TripRole?
        var picked: Bool?
        var country: String?
        /// T-040r §46 item 6 (optional): the kind of place (a raw value; an unknown one reads as nil, not a broken file).
        var kind: String?
        /// T-040t §48 (optional): the model's visit minutes and the optional flag.
        var minutes: Int?
        var optional: Bool?
        /// T-040u §49 item 1 (optional): importance 1–3; nil reads from `optional` (false = 3, true = 1).
        var importance: Int?
        /// T-040zb §52 item 1 (optional): the stop id, not placed yet, who chose it.
        var sid: String?
        var unplaced: Bool?
        var by: TripPickedBy?
        /// T-040zp §63 item 2 (optional): a hotel's merged sight minutes. A hotel's `minutes` from before §63 is ignored.
        var stay: Int?
        /// T-040zq §64 item 6 (optional): the event placed on this venue.
        var event: TripEvent?
        /// T-040zt §67 item 3 (optional): the looked-up text when it differs from `asked`; older files read as `asked`.
        var location: String?
        /// T-040zz §73 item 5 (optional): the map-search word when it differs from `location`; older files read as it.
        var query: String?
        /// T-040zzb §75 item 1 (optional): 高德's status tag split from the name.
        var status: String?
    }

    struct Plan: Codable, Hashable {
        var name: String?
        var currentDay: Int
        var days: [[Stop]]
        var savedAt: Double?
        /// T-040o §36 item 1 (optional).
        var abroad: Bool?
        /// T-040p §36 item 2d (optional).
        var city: String?
        /// T-040t §48 (optional): the spare places and the day budget.
        var spare: [Stop]?
        var budget: Int?
        /// T-040u §49 item 2 (optional): the driver's wishes.
        var wishes: String?
        /// T-040zn §61 item 3 (optional): the driver's request.
        var asked: TripAsked?
    }

    struct Current: Codable { var version: Int; var plan: Plan }
    struct Saved: Codable {
        var version: Int
        var plans: [Plan]
        /// §16 item 3: 「上一个清单」.
        var previous: Plan?
    }

    static func encode(_ s: TripStop) -> Stop {
        Stop(asked: s.asked, id: s.place.id, name: s.place.name, address: s.place.address,
             district: s.place.district, lat: s.place.coordinate.latitude, lng: s.place.coordinate.longitude,
             photo: s.place.photoURL?.absoluteString, mark: s.mark, leg: s.legSeconds, city: s.place.city,
             role: s.role == .sight ? nil : s.role, picked: s.picked ? true : nil, country: s.place.countryCode, kind: s.place.kind?.rawValue,
             minutes: s.role == .hotel ? nil : s.minutes, optional: s.optional ? true : nil, importance: s.importance == 3 || s.importance == 1 ? nil : s.importance,
             sid: s.id.isEmpty ? nil : s.id, unplaced: s.placed ? nil : true, by: s.pickedBy,
             stay: s.role == .hotel ? s.minutes : nil, event: s.event, location: s.location == s.asked ? nil : s.location,
             query: s.query == s.location ? nil : s.query, status: s.place.mapStatus)
    }

    /// §55 item 2 (T-040zh): the city is kept at home too (new names are looked up inside it).
    static func encode(_ plan: TripPlan, savedAt: Date? = nil) -> Plan {
        Plan(name: plan.name, currentDay: plan.currentDay,
             days: plan.days.map { day in day.stops.map(encode) },
             savedAt: savedAt?.timeIntervalSince1970, abroad: plan.abroad ? true : nil, city: plan.city,
             spare: plan.spare.isEmpty ? nil : plan.spare.map(encode), budget: plan.budgetMinutes, wishes: plan.wishes,
             asked: plan.asked)
    }

    static func decode(_ s: Stop) -> TripStop {
        TripStop(index: 0, asked: s.asked,
                 place: Place(id: s.id, name: s.name, address: s.address,
                              coordinate: GeoCoordinate(latitude: s.lat, longitude: s.lng, datum: .gcj02),
                              distanceMeters: nil, city: s.city, district: s.district,
                              photoURL: TripPhotoLink.secure(s.photo), countryCode: s.country, kind: s.kind.flatMap(PlaceKind.init(rawValue:)),
                              mapStatus: s.status).splittingStatus(),  // §75 item 1: a plan saved before §75 is split on load
                 distanceMeters: nil, mark: s.mark, legSeconds: s.leg, role: s.role ?? .sight, picked: s.picked ?? false,
                 minutes: s.role == .hotel ? s.stay : s.minutes, optional: s.optional ?? false, importance: s.importance,
                 id: s.sid ?? "", placed: !(s.unplaced ?? false), pickedBy: s.by ?? ((s.picked ?? false) ? .app : .model),
                 event: s.event, location: s.location, query: s.query)
    }

    static func decode(_ plan: Plan) -> TripPlan {
        let days = plan.days.prefix(TripPlan.maxDays).map { stops in
            var list = TripList()
            list.arrange(stops.prefix(TripList.maxStops + 2).map(decode))
            return list
        }
        var out = TripPlan(name: plan.name, days: Array(days), currentDay: plan.currentDay)
        out.abroad = plan.abroad ?? false
        out.city = plan.city
        out.spare = (plan.spare ?? []).prefix(TripFitter.maxCandidates).map(decode)
        out.budgetMinutes = plan.budget
        out.wishes = plan.wishes
        out.asked = plan.asked
        return out
    }

    public static func current(_ plan: TripPlan) -> Data {
        (try? JSONEncoder().encode(Current(version: version, plan: encode(plan)))) ?? Data()
    }

    /// nil when unreadable or of an unknown version (§14 item 4).
    public static func current(from data: Data) -> TripPlan? {
        guard let file = try? JSONDecoder().decode(Current.self, from: data), file.version == version else { return nil }
        return decode(file.plan)
    }
}

/// §16: the named plans (at most 20, newest first) and the 「上一个清单」 slot.
public struct SavedTripPlans: Sendable, Hashable {
    public static let maxPlans = 20
    /// 「上一个清单」 as the model sends it back, in any pack (understanding only; the facts use the run's pack's
    /// `result.trip.previousName`, F-27 §4 items 2-3, T-096i).
    public static let previousNames = Set(LanguagePack.understood { [$0.result.tripPreviousName] }.map(TranscriptText.normalize))

    public struct Entry: Sendable, Hashable {
        public let name: String
        public let plan: TripPlan
        public let savedAt: Date
    }

    public private(set) var entries: [Entry] = []
    public var previous: TripPlan?

    public init() {}

    /// §16 item 4: exact after normalize, else the one name containing it or contained in it.
    public enum Match: Sendable, Hashable { case found(Int), ambiguous, none }

    public func match(_ asked: String) -> Match {
        let wanted = TranscriptText.normalize(asked)
        guard !wanted.isEmpty else { return .none }
        if let exact = entries.firstIndex(where: { TranscriptText.normalize($0.name) == wanted }) { return .found(exact) }
        let near = entries.indices.filter {
            let name = TranscriptText.normalize(entries[$0].name)
            return name.contains(wanted) || wanted.contains(name)
        }
        if near.count > 1 { return .ambiguous }
        return near.first.map(Match.found) ?? .none
    }

    /// Saves under `name` (an existing exact name is replaced and moves to the front); returns whether it replaced.
    public mutating func save(_ plan: TripPlan, as name: String, at date: Date) -> Bool {
        var named = plan
        named.name = name
        let entry = Entry(name: name, plan: named, savedAt: date)
        if let i = entries.firstIndex(where: { TranscriptText.normalize($0.name) == TranscriptText.normalize(name) }) {
            entries.remove(at: i)
            entries.insert(entry, at: 0)
            return true
        }
        entries.insert(entry, at: 0)
        return false
    }

    public mutating func delete(at index: Int) { entries.remove(at: index) }

    public mutating func rename(at index: Int, to name: String) {
        let old = entries[index]
        var plan = old.plan
        plan.name = name
        entries[index] = Entry(name: name, plan: plan, savedAt: old.savedAt)
    }

    public func data() -> Data {
        let file = TripPlanFile.Saved(version: TripPlanFile.version,
                                      plans: entries.map { TripPlanFile.encode($0.plan, savedAt: $0.savedAt) },
                                      previous: previous.map { TripPlanFile.encode($0) })
        return (try? JSONEncoder().encode(file)) ?? Data()
    }

    public init?(data: Data) {
        guard let file = try? JSONDecoder().decode(TripPlanFile.Saved.self, from: data), file.version == TripPlanFile.version
        else { return nil }
        entries = file.plans.prefix(Self.maxPlans).compactMap { p in
            guard let name = p.name else { return nil }
            return Entry(name: name, plan: TripPlanFile.decode(p), savedAt: Date(timeIntervalSince1970: p.savedAt ?? 0))
        }
        previous = file.previous.map(TripPlanFile.decode)
    }
}

/// What the screen shows of the plans (§11 item 5 day tabs, §16 item 6 「我的行程」).
public struct TripPlansSummary: Sendable, Hashable {
    public struct Saved: Sendable, Hashable, Identifiable {
        public var id: String { name }
        public let name: String
        public let days: Int
        public let stops: Int
    }
    public let name: String?
    public let days: Int
    public let currentDay: Int
    public let saved: [Saved]

    public init(_ plan: TripPlan, _ saved: SavedTripPlans) {
        name = plan.name
        days = plan.dayCount
        currentDay = plan.currentDay
        self.saved = saved.entries.map { Saved(name: $0.name, days: $0.plan.dayCount, stops: $0.plan.stopCount) }
    }
}

/// §14: the app's files for the plan (`current.json`, `plans.json` in `Application Support/trip/`), written
/// atomically with complete-until-first-unlock protection and excluded from backup.
public protocol TripFiles: Sendable {
    func read(_ name: String) -> Data?
    func write(_ name: String, _ data: Data)
    /// §14 item 4: an unreadable file is moved aside as `<name without .json>.bad.json`, not deleted.
    func moveAside(_ name: String)
}

/// F-15b §61 item 3 (T-040zn): the driver's request saved with the plan, in the shape the model writes it (read shape
/// = write shape): `{text, must, days, city, notes}`. Code stores and shows it; it never compares it with the stops.
public struct TripAsked: Sendable, Hashable, Codable {
    public var text: String
    public var must: [String]
    public var days: Int?
    public var city: String?
    public var notes: [String]
    /// F-15b §64 item 1 (T-040zq): the first day's date (`YYYY-MM-DD`); day n is start+n−1.
    public var start: String?
    /// §64 item 1: where the driver wants to sleep.
    public var stayCity: String?
    /// F-15b §74 item 2 (T-040zza): the ids of the `find_events` items the driver chose (max 5).
    public var events: [String] = []
    /// §74 item 2: the driver's date words, copied; code resolves them (item 4).
    public var when: String?

    enum CodingKeys: String, CodingKey {
        case text, must, days, city, notes, start, events, when
        case stayCity = "stay_city"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        text = try c.decode(String.self, forKey: .text)
        must = try c.decodeIfPresent([String].self, forKey: .must) ?? []
        days = try c.decodeIfPresent(Int.self, forKey: .days)
        city = try c.decodeIfPresent(String.self, forKey: .city)
        notes = try c.decodeIfPresent([String].self, forKey: .notes) ?? []
        start = try c.decodeIfPresent(String.self, forKey: .start)
        stayCity = try c.decodeIfPresent(String.self, forKey: .stayCity)
        // A plan saved before §74 has neither.
        events = try c.decodeIfPresent([String].self, forKey: .events) ?? []
        when = try c.decodeIfPresent(String.self, forKey: .when)
    }

    public init(text: String, must: [String] = [], days: Int? = nil, city: String? = nil, notes: [String] = [],
                start: String? = nil, stayCity: String? = nil, events: [String] = [], when: String? = nil) {
        self.events = events
        self.when = when
        self.text = text
        self.must = must
        self.days = days
        self.city = city
        self.notes = notes
        self.start = start.flatMap { EventDay($0)?.description }
        self.stayCity = stayCity
    }

    /// §64 item 1: day `d` (0-based) as a date, when `start` is known.
    public func date(ofDay d: Int) -> EventDay? { start.flatMap(EventDay.init)?.adding(days: d) }

    /// The model's `asked` argument; nil without a non-empty `text`.
    public init?(_ value: JSONValue?) {
        guard let value, let t = value["text"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty
        else { return nil }
        func list(_ k: String) -> [String] {
            guard case .array(let a)? = value[k] else { return [] }
            return a.compactMap { $0.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        // F-15b §76 item 4 (T-040zzc): `days` 0 and 「没说」 are not said.
        func said(_ s: String?) -> String? {
            s.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty || LanguagePack.understood({ $0.trip.notSaid }).contains($0) ? nil : $0 }
        }
        self.init(text: t, must: list("must"), days: value["days"]?.intValue.map { Int($0) }.flatMap { $0 > 0 ? $0 : nil },
                  city: said(value["city"]?.stringValue), notes: list("notes"),
                  start: value["start"]?.stringValue, stayCity: value["stay_city"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 },
                  events: Array(list("events").prefix(5)),
                  when: said(value["when"]?.stringValue))
    }

    /// The same shape as written.
    public var json: JSONValue {
        var o: [String: JSONValue] = ["text": .string(text), "must": .array(must.map(JSONValue.string)),
                                      "notes": .array(notes.map(JSONValue.string))]
        if let days { o["days"] = .int(Int64(days)) }
        if let city { o["city"] = .string(city) }
        if let start { o["start"] = .string(start) }
        if let stayCity { o["stay_city"] = .string(stayCity) }
        if !events.isEmpty { o["events"] = .array(events.map(JSONValue.string)) }
        if let when { o["when"] = .string(when) }
        return .object(o)
    }

    // §76 item 4: the value of `when` and `city` the driver did not say is any pack's `trip.notSaid` (read in `said`).

    /// §64 item 2: the driver asked for events (in `text` or `notes`).
    public var wantsEvents: Bool {
        let all = ([text] + notes).joined(separator: " ").lowercased()
        return Self.eventWords.contains(where: all.contains)
    }
    static let eventWords = LanguagePack.understood { $0.trip.eventWords }
}

/// F-15b §64 item 3 (T-040zq): a time-limited event placed on a sight (the venue).
public struct TripEvent: Sendable, Hashable, Codable {
    public var title: String
    public var start: String
    public var end: String
    /// F-18 §44 item 3 (T-046zg): false when no source confirmed the dates (the card says 「日期未找到」); nil in a plan
    /// saved before §44 (dates shown as before).
    public var datesFound: Bool?
    /// F-18 §43 item 4 (T-046zf): the event's picture, shown in the card's picture place instead of the venue's photo.
    public var imageURL: String?
    /// §43 item 4 / §44 item 3: 「网络图片」 under a picture from the image search, 「未找到图片」 in the picture's place
    /// when there is none; nil otherwise (and in a plan saved before §43).
    public var imageNote: String?
    /// F-15b §66 item 1 (T-040zs): true when code filled the event from the events list (title, dates, venue); nil for
    /// an event the planner wrote with no list entry (§66 item 2) and in a plan saved before §66.
    public var linked: Bool?
    /// §66 item 6: false when the list entry has no confirmed venue (the stop is never looked up on the map).
    public var venueFound: Bool?
    /// §66 item 6: the entry's city, shown with 「场馆未找到」.
    public var city: String?
    /// §66 item 8, live-info §44 item 8: the confirmed start time `HH:MM`; nil when the source states none.
    public var time: String?
    /// §64 item 4 with §66 item 6: true when a linked event with no venue was left on a day outside its dates: the stop
    /// is not an event (no event line, not sent to the planner as one) but is still never looked up (「场馆未找到」).
    /// A linked event with a venue on such a day is saved as a plain stop at its hall instead (no `event`).
    public var closedDay: Bool?
    public init(title: String, start: String, end: String, datesFound: Bool? = nil, imageURL: String? = nil,
                imageNote: String? = nil, linked: Bool? = nil, venueFound: Bool? = nil, city: String? = nil,
                time: String? = nil, closedDay: Bool? = nil) {
        self.closedDay = closedDay
        self.title = title
        self.start = start
        self.end = end
        self.datesFound = datesFound
        self.imageURL = imageURL
        self.imageNote = imageNote
        self.linked = linked
        self.venueFound = venueFound
        self.city = city
        self.time = time
    }
    /// §64 item 6: 「<title> · <start>～<end>」 under the venue on its card; §44 item 3: 「<title> · 日期未找到」 when no
    /// source states the dates. F-15b §67 item 7 (T-040zs): an event with no list entry has no dates: the title only.
    /// §66 item 8: 「 · <HH:MM>开始」 after it when the start time is known.
    /// F-26 §5 item 2 (T-095a): in the app language.
    public func cardText(_ language: AppLanguage = .zh) -> String {
        var text = datesFound == false ? "\(title) · \(Phrasebook.datesMissing.text(language))"
            : start.isEmpty && end.isEmpty ? title
            : "\(title) · " + LanguagePack.of(language).core.tripDateRange(start: start, end: end)  // F-27 §5 item 2 (T-096i)
        if let time, !time.isEmpty { text += " · " + Phrasebook.startsAt(time: time).text(language) }
        return text
    }
    public var cardText: String { cardText(.zh) }
    /// §66 item 6: 「场馆未找到 · <city>」 on the card of a linked event with no confirmed venue; nil otherwise.
    public func venueMissingText(_ language: AppLanguage = .zh) -> String? {
        guard linked == true, venueFound == false else { return nil }
        let missing = Phrasebook.venueMissing.text(language)
        return city.map { "\(missing) · \($0)" } ?? missing
    }
    public var venueMissingText: String? { venueMissingText(.zh) }
    /// §66 item 4: 「11-28–11-29」 (month and day of `start` and `end`), or 「日期未找到」 in the run's pack
    /// (`core.datesMissing`; F-27 §4 item 2, T-096i).
    public func shortDates(_ pack: LanguagePack) -> String {
        guard datesFound != false else { return pack.core.datesMissing }
        func md(_ d: String) -> String { d.count == 10 ? String(d.dropFirst(5)) : d }
        return "\(md(start))–\(md(end))"
    }
}

/// §64 item 1: 「第1天 · 11月25日 周三」, or 「第1天」 without a start date.
public enum TripDayLabel {
    /// T-096i (F-27 §4 item 2): in the run's pack, so the day buttons read 「Day 1 · …」 in English mode.
    public static func text(day d: Int, asked: TripAsked?, pack: LanguagePack) -> String {
        guard let date = asked?.date(ofDay: d) else { return pack.result.planTextDay(n: d + 1) }
        return pack.result.planTextDayDate(n: d + 1, weekday: pack.format.weekdaysShort[weekdayIndex(date)],
                                           month: date.month, day: date.day)
    }

    /// The Chinese weekday, for understanding 「周三」 in what the driver said (TripWhen), never shown.
    public static func weekday(_ day: EventDay) -> String {
        // T-096i: Chinese day words are matched against the driver's Chinese phrase.
        LanguagePack.zh.format.weekdaysShort[weekdayIndex(day)]
    }

    /// The weekday of `day`, 0 = Sunday (also the index into the pack's `format.weekdaysShort`).
    public static func weekdayIndex(_ day: EventDay) -> Int {
        var c = DateComponents()
        c.year = day.year; c.month = day.month; c.day = day.day
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let w = cal.date(from: c).map { cal.component(.weekday, from: $0) } ?? 1
        return (w - 1) % 7
    }
}
