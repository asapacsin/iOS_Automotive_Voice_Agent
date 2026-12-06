import Foundation
import NovaKit
import NovaPorts
import NovaTools

/// F-15b §62 (T-040zo): the planner model's plan shape, its prompt texts and the counts message code sends back every
/// round. Pure: no network, no clock. The loop that uses them is `TripPlanner.planTrip`.
public enum TripPlannerShape {
    public struct Sight: Sendable, Hashable {
        /// F-15b §67 item 1 (T-040zt): what the driver calls it (the card title, never looked up).
        public var name: String
        /// §67 items 1-2: what the map looks up; nil when the planner left it out (then `name`).
        public var location: String?
        /// The real city of the place (never a province); nil when the planner left it out.
        public var city: String?
        public var minutes: Int?
        /// F-15b §64 item 3 (T-040zq): a time-limited event at this venue (`location`).
        public var event: TripEvent?
        /// F-15b §73 item 1 (T-040zz): the hidden map-search word; nil when the planner left it out.
        public var query: String?
        public init(name: String, location: String? = nil, city: String? = nil, minutes: Int? = nil, event: TripEvent? = nil,
                    query: String? = nil) {
            self.name = name
            self.location = location
            self.query = query
            self.city = city
            self.minutes = minutes
            self.event = event
        }
        /// §67 item 2, §73 item 2: the only text that goes to the map: `query`, else `location`, else `name`.
        public var lookup: String { query ?? location ?? name }
    }

    public struct Stay: Sendable, Hashable {
        public var name: String
        /// §67 item 1: as a sight's `location`.
        public var location: String?
        public var city: String?
        /// F-15b §73 item 1 (T-040zz): as a sight's `query`.
        public var query: String?
        public init(name: String, location: String? = nil, city: String? = nil, query: String? = nil) {
            self.name = name
            self.location = location
            self.city = city
            self.query = query
        }
        public var lookup: String { query ?? location ?? name }
    }

    public struct Day: Sendable, Hashable {
        public var sights: [Sight]
        /// That night's place; nil on the last day.
        public var stay: Stay?
        public init(sights: [Sight], stay: Stay? = nil) {
            self.sights = sights
            self.stay = stay
        }
    }

    /// §62 item 2: `{"days": [{"sights": [{name, city, minutes}], "stay": {name, city} | null}], "done", "note"}`.
    public struct Plan: Sendable, Hashable {
        public var days: [Day]
        public var done: Bool
        public var note: String
        public init(days: [Day], done: Bool, note: String = "") {
            self.days = days
            self.done = done
            self.note = note
        }

        /// The stop count (sights and stays) for the record line.
        public var stopCount: Int { days.reduce(0) { $0 + $1.sights.count + ($1.stay == nil ? 0 : 1) } }

        public var json: JSONValue {
            .object([
                "days": .array(days.map { d in
                    .object([
                        "sights": .array(d.sights.map { s in
                            var o: [String: JSONValue] = ["name": .string(s.name)]
                            if let l = s.location { o["location"] = .string(l) }
                            if let q = s.query { o["query"] = .string(q) }
                            if let c = s.city { o["city"] = .string(c) }
                            if let m = s.minutes { o["minutes"] = .int(Int64(m)) }
                            if let e = s.event { o["event"] = ["title": .string(e.title), "start": .string(e.start), "end": .string(e.end)] }
                            return .object(o)
                        }),
                        "stay": d.stay.map { s in
                            var o: [String: JSONValue] = ["name": .string(s.name)]
                            if let l = s.location { o["location"] = .string(l) }
                            if let q = s.query { o["query"] = .string(q) }
                            if let c = s.city { o["city"] = .string(c) }
                            return .object(o)
                        } ?? .null,
                    ])
                }),
                "done": .bool(done),
                "note": .string(note),
            ])
        }
    }

    // MARK: Parsing

    /// The planner's answer: one JSON object in item 2's shape (a ```json fence around it is taken off). nil when it
    /// is not JSON or has no `days` array (§62 item 7: "not JSON").
    public static func parse(_ text: String) -> Plan? {
        var body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if body.hasPrefix("```") {
            body = String(body.drop { $0 != "\n" }.dropFirst())
            if let end = body.range(of: "```", options: .backwards) { body = String(body[..<end.lowerBound]) }
        }
        guard let data = body.data(using: .utf8), let value = try? JSONDecoder().decode(JSONValue.self, from: data),
              case .object = value, case .array(let days)? = value["days"] else { return nil }
        func string(_ v: JSONValue?) -> String? {
            guard let s = v?.stringValue.map(TranscriptText.normalize), !s.isEmpty else { return nil }
            return s
        }
        let parsed: [Day] = days.compactMap { day -> Day? in
            guard case .object = day else { return nil }
            var sights: [Sight] = []
            if case .array(let list)? = day["sights"] {
                for s in list {
                    guard let name = string(s["name"]) else { continue }
                    let minutes: Int? = switch s["minutes"] {
                    case .int(let m)?: TripStop.clampMinutes(Int(m))
                    case .double(let m)? where m.isFinite: TripStop.clampMinutes(Int(m.rounded()))
                    default: nil
                    }
                    var event: TripEvent?
                    if let title = string(s["event"]?["title"]) {
                        event = TripEvent(title: title, start: s["event"]?["start"]?.stringValue ?? "", end: s["event"]?["end"]?.stringValue ?? "")
                    }
                    // §67 item 1: `location` equal to `name` is the same as none.
                    let location = string(s["location"]).flatMap { $0 == name ? nil : $0 }
                    sights.append(Sight(name: name, location: location, city: string(s["city"]), minutes: minutes, event: event,
                                        query: string(s["query"])))
                }
            }
            let stay = string(day["stay"]?["name"]).map { name in
                Stay(name: name, location: string(day["stay"]?["location"]).flatMap { $0 == name ? nil : $0 },
                     city: string(day["stay"]?["city"]), query: string(day["stay"]?["query"]))
            }
            return Day(sights: sights, stay: stay)
        }
        return Plan(days: Array(parsed.prefix(TripPlan.maxDays)), done: value["done"]?.boolValue ?? false,
                    note: value["note"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
    }

    // MARK: Prompt texts (§62 item 3)

    /// §62 item 3: the planner's system text as used in the PoC, plus §61 item 3a's line for a named place not found
    /// (F-27 T-096d: `prompts/trip-planner.txt` of the pack; the en pack adds F-26 §5 item 10's English-mode line).
    public static func system(_ pack: LanguagePack) -> String { pack.prompt.tripPlanner }

    /// §62 item 3: a new plan's user message: 「司机说：「<asked.text>」」 with `asked` as JSON.
    public static func newRequest(_ asked: TripAsked, events: [EventEntry] = [], pack: LanguagePack) -> String {
        pack.prompt.tripPlannerRequest(text: asked.text, asked: TripPlanJSON.text(asked.json)) + eventsLine(events, pack: pack)
    }

    /// §64 item 3: 「这几天开放的活动（只能排在开放的日子）：」 with each stored event; empty without events.
    public static func eventsHead(_ pack: LanguagePack) -> String { pack.prompt.tripPlannerEvents }
    public static func eventsLine(_ events: [EventEntry], pack: LanguagePack) -> String {
        guard !events.isEmpty else { return "" }
        // F-18 §44 item 3 (T-046zg): a venue or dates no source confirmed are given as 「未找到」, never the model's guess.
        let list: JSONValue = .array(events.map {
            // F-15b §77 item 2: the venues as a list (name and city each), never one joined string.
            let e = $0
            let venues: JSONValue = e.confirmedVenue == nil ? .string(pack.prompt.tripPlannerEventNotFound)
                : .array(e.confirmedVenues.map { n in
                    ["name": .string(n), "city": .string(e.venues.first { $0.name == n }?.city ?? e.city)]
                })
            return ["name": .string(e.name), "venues": venues, "city": .string(e.city),
             "start": .string(e.confirmedDates?.start ?? pack.prompt.tripPlannerEventNotFound), "end": .string(e.confirmedDates?.end ?? pack.prompt.tripPlannerEventNotFound)]
        })
        return "\n" + eventsHead(pack) + TripPlanJSON.text(list)
    }

    /// §64 item 4: after the last round, a wrong event is a plain sight, named in `note` by code.
    public static func eventNote(_ title: String, pack: LanguagePack) -> String { pack.result.tripEventNote(title: title) }

    // MARK: Events linked by code (F-15b §66, T-040zs)

    /// §66 item 1: a sight linked to an events-list entry, and which of the sight's texts matched (`name` or `title`).
    public struct EventLink: Sendable, Hashable {
        public let entry: EventEntry
        public let by: String
    }

    /// §66 item 1: the text compared: spaces and punctuation removed, then a leading 4-digit year; Latin letters in
    /// lower case (AIE / aie are one name).
    public static func linkKey(_ text: String) -> String {
        var kept = String(text.unicodeScalars.filter {
            !CharacterSet.whitespacesAndNewlines.contains($0) && !CharacterSet.punctuationCharacters.contains($0)
        }.map(Character.init)).lowercased()
        if kept.count > 4, kept.prefix(4).allSatisfy({ $0.isASCII && $0.isNumber }) { kept = String(kept.dropFirst(4)) }
        return kept
    }

    /// §66 item 1: the entry a sight matches: its `name` or `event.title` contains the entry's name or the entry's name
    /// contains it (after `linkKey`). At most one entry; with several matches the longest entry name wins. nil: no match
    /// (§66 item 2: the sight stays as written).
    public static func link(_ sight: Sight, events: [EventEntry]) -> EventLink? {
        func matches(_ a: String, _ entry: String) -> Bool { !a.isEmpty && (a.contains(entry) || entry.contains(a)) }
        let name = linkKey(sight.name), title = sight.event.map { linkKey($0.title) } ?? ""
        var best: EventLink?
        var bestLength = 0
        for entry in events {
            let e = linkKey(entry.name)
            guard !e.isEmpty else { continue }
            let by: String? = matches(name, e) ? "name" : matches(title, e) ? "title" : nil
            // The longest name as compared (after `linkKey`), the first on a tie.
            guard let by, e.count > bestLength else { continue }
            best = EventLink(entry: entry, by: by)
            bestLength = e.count
        }
        return best
    }

    /// §74 item 8: a new-plan call naming a multi-venue entry (§66 item 1's comparison) in `must` or `text`.
    public static func names(_ asked: TripAsked, _ entry: EventEntry) -> Bool {
        let e = linkKey(entry.name)
        guard !e.isEmpty else { return false }
        return (asked.must + [asked.text]).contains { t in
            let k = linkKey(t)
            return !k.isEmpty && (k.contains(e) || e.contains(k))
        }
    }

    /// §74 item 8's `next`.
    public static func venueMissingNext(name: String, venues: [(id: String, venue: String)], pack: LanguagePack) -> String {
        pack.result.tripVenueMissingNext(name: name, count: venues.count,
                                         venues: venues.map { "\($0.id) \($0.venue)" }.joined(separator: pack.result.tripVenueSeparator))
    }

    /// F-15b §75 item 3 (T-040zzb): the sentence added to `plan_trip`'s `next` when a stop has a 高德 status.
    public static func mapStatusNext(_ statuses: [String], pack: LanguagePack) -> String {
        pack.result.tripMapStatusNext(status: statuses.joined(separator: pack.result.tripListSeparator))
    }

    /// §74 item 12's `next`.
    public static func eventClosedNext(name: String, open: String, trip: String, pack: LanguagePack) -> String {
        pack.result.tripEventClosedNext(name: name, open: open, trip: trip)
    }

    /// §66 item 7, §68: a found place's city: 澳门 / 香港 from the adcode (82 / 81), else 高德's `city`.
    public static func cityOf(_ place: Place) -> String? {
        if let code = place.adcode {
            if code.hasPrefix("82") { return LanguagePack.source.macau }
            if code.hasPrefix("81") { return LanguagePack.source.hongKong }
        }
        return place.city
    }

    /// Two city names are one city with or without 「市」 / 「特别行政区」.
    public static func sameCity(_ a: String?, _ b: String?) -> Bool {
        func bare(_ c: String?) -> String {
            var s = c?.trimmingCharacters(in: .whitespaces) ?? ""
            for suffix in [LanguagePack.source.sarSuffix, LanguagePack.source.citySuffix] where s.hasSuffix(suffix) { s = String(s.dropLast(suffix.count)) }
            return s
        }
        let x = bare(a), y = bare(b)
        return !x.isEmpty && x == y
    }

    /// §66 item 5: the record line of a linked sight (event and place names: the local record only, I-8).
    public static func linkLine(sight: String, event: String, venue: String?, by: String) -> String {
        "trip event link sight=\(sight) event=\(event) venue=\(venue ?? "none") by=\(by)"
    }

    /// §64 item 4 with §66: a linked event's confirmed dates checked against the day (none confirmed: not checked,
    /// §66 item 6); an event with no list entry (§66 item 2) is the fact 「<title>=活动表里没有」 and is kept as written.
    public static func eventFact(_ event: TripEvent, date: EventDay?, pack: LanguagePack) -> String? {
        guard event.linked == true else { return pack.result.tripEventNotListed(title: event.title) }
        guard let date, event.datesFound == true else { return nil }
        if date.description < event.start || date.description > event.end {
            return pack.result.tripEventClosedDay(title: event.title, start: event.start, end: event.end, date: date)
        }
        return nil
    }

    /// §66 item 1: the stop's event, filled from the list entry (never the planner's title or dates).
    public static func linkedEvent(_ entry: EventEntry, hall: String?, pack: LanguagePack) -> TripEvent {
        TripEvent(title: entry.name, start: entry.start, end: entry.end, datesFound: entry.confirmedDates != nil,
                  imageURL: entry.imageURL, imageNote: entry.imageLabel(pack: pack) ?? entry.imageCardText(pack: pack), linked: true,
                  venueFound: hall != nil, city: entry.city, time: entry.time.isEmpty ? nil : entry.time)
    }

    /// §66 item 8 (row 313c): the day starts at 09:00.
    public static let dayStartMinutes = 9 * 60
    /// §66 item 8: arriving later than this many minutes before the start is counted.
    public static let startSlackMinutes = 15

    /// §66 item 8 (§61 rule, facts only): an event stop with a start time. `before` are the day's stops before it, each
    /// with its stop minutes and the drive into it (nil: unknown) and its city (nil: not on the map); `legIn` is the drive
    /// into the event stop; `city` the event stop's city (the map's, else the entry's).
    /// Arriving later than 15 minutes before the start: 「<title><HH:MM>开始，按行程<HH:MM>才到」. A drive time on the way
    /// unknown: 「<title><HH:MM>开始，到<city>的车程查不到」 (the city a leg with no time leads into, one across cities
    /// first). nil: on time, or no start time.
    public static func startFact(title: String, time: String, before: [(minutes: Int, legIn: Int?, city: String?)],
                                 legIn: Int?, city: String, pack: LanguagePack) -> String? {
        let parts = time.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        let start = parts[0] * 60 + parts[1]
        // The legs on the way: into each stop after the day's first, then into the event stop.
        let legs: [(minutes: Int?, from: String?, to: String?)] =
            before.indices.dropFirst().map { (before[$0].legIn, before[$0 - 1].city, before[$0].city) }
            + (before.isEmpty ? [] : [(legIn, before.last?.city, city)])
        let unknown = legs.filter { $0.minutes == nil }
        if !unknown.isEmpty {
            // A leg across two known cities first; a leg into a stop not on the map (no city) names the event's city.
            let leg = unknown.first { $0.from != nil && $0.to != nil && !sameCity($0.from, $0.to) } ?? unknown[0]
            let to = [LanguagePack.source.sarSuffix, LanguagePack.source.citySuffix]
                .reduce(leg.to ?? city) { $0.hasSuffix($1) ? String($0.dropLast($1.count)) : $0 }
            return pack.result.tripEventDriveUnknown(title: title, time: time, to: to)
        }
        let arrive = dayStartMinutes + before.reduce(0) { $0 + $1.minutes } + legs.reduce(0) { $0 + ($1.minutes ?? 0) }
        guard arrive > start - startSlackMinutes else { return nil }
        return pack.result.tripEventLate(title: title, time: time, arrive: String(format: "%02d:%02d", arrive / 60, arrive % 60))
    }

    /// §62 items 2-3: a change: the current plan in item 2's shape (with each stop's lookup facts), `asked` and
    /// 「司机要改：「<change>」」.
    public static func changeRequest(plan: JSONValue, asked: TripAsked?, change: String, pack: LanguagePack) -> String {
        pack.prompt.tripPlannerChange(plan: TripPlanJSON.text(plan), asked: asked.map { "\nasked: " + TripPlanJSON.text($0.json) } ?? "",
                                      change: change)
    }

    /// §62 item 2: a saved plan in the planner's shape: each day's sights (every stop that is not a night's hotel, a
    /// start or an end) and its stay (the day's closing hotel; the last day none), each with `地图`, the lookup fact:
    /// 「<found name>·<city><district>」 or 「没找到」.
    public static func shape(_ plan: TripPlan, pack: LanguagePack) -> JSONValue {
        func fact(_ s: TripStop) -> JSONValue {
            // F-15b §66 item 6 (T-040zs): a linked event with no venue was not looked up.
            guard s.mapLookup else { return .string(pack.prompt.tripPlannerVenueMissing) }
            guard s.placed else { return .string(pack.prompt.tripPlannerMapMissed) }
            return .string(s.place.name + "·" + (s.place.city ?? "") + (s.place.district ?? ""))
        }
        func city(_ s: TripStop) -> JSONValue { (s.place.city ?? plan.city).map(JSONValue.string) ?? .null }
        let mapKey = pack.prompt.tripPlannerMapKey
        let count = plan.days.count
        return .object(["days": .array(plan.days.enumerated().map { d, day in
            let stops = day.stops
            let closing = d < count - 1 ? stops.last.flatMap { $0.role == .hotel ? $0 : nil } : nil
            var sights: [JSONValue] = []
            for (i, s) in stops.enumerated() {
                if s.role == .hotel, i == 0 || (closing != nil && i == stops.count - 1) {
                    // §63 (T-040zp): a hotel merged with its sight is shown to the planner in its own shape again.
                    if s.visitMinutes > 0 {
                        sights.append(.object(["name": .string(s.asked.isEmpty ? s.place.name : s.asked), "city": city(s),
                                               "minutes": .int(Int64(s.visitMinutes)), mapKey: fact(s)]))
                    }
                    continue
                }
                if s.role == .start || s.role == .end { continue }
                var o: [String: JSONValue] = ["name": .string(s.asked.isEmpty ? s.place.name : s.asked), "city": city(s),
                                              "minutes": .int(Int64(s.visitMinutes)), mapKey: fact(s)]
                // F-15b §67 item 1 (T-040zt): the looked-up text, when it is not the name.
                if s.location != s.asked, !s.location.isEmpty { o["location"] = .string(s.location) }
                // F-15b §73 item 5 (T-040zz): the planner gets back its own `query` (never shown to the driver).
                if s.query != s.location, !s.query.isEmpty { o["query"] = .string(s.query) }
                // Review fix (§64 items 3, 6): a change keeps the plan's events (T-040zs: not one left off as an event).
                if let e = s.shownEvent { o["event"] = ["title": .string(e.title), "start": .string(e.start), "end": .string(e.end)] }
                sights.append(.object(o))
            }
            let stay: JSONValue = closing.map {
                var o: [String: JSONValue] = ["name": .string($0.asked.isEmpty ? $0.place.name : $0.asked), "city": city($0),
                                              mapKey: fact($0)]
                if $0.query != $0.asked, $0.query != $0.location, !$0.query.isEmpty { o["query"] = .string($0.query) }
                return .object(o)
            } ?? .null
            return .object(["sights": .array(sights), "stay": stay])
        })])
    }

    // MARK: Counts (§62 item 4)

    /// One stop as code found it.
    public struct StopCount: Sendable, Hashable {
        public var name: String
        /// F-15b §67 item 6 (T-040zt): what was looked up; nil or equal to `name` when the planner gave no `location`.
        public var location: String?
        public var found: Place?
        public var minutes: Int
        public var isStay: Bool
        /// Where the lookup searched (for a miss).
        public var range: String
        /// F-15b §66 item 6 (T-040zs): a linked event with no confirmed venue: not looked up (「=场馆未找到」).
        public var venueMissing: Bool
        public init(name: String, location: String? = nil, found: Place?, minutes: Int, isStay: Bool, range: String,
                    venueMissing: Bool = false) {
            self.name = name
            self.location = location
            self.found = found
            self.minutes = minutes
            self.isStay = isStay
            self.range = range
            self.venueMissing = venueMissing
        }
    }

    /// One day's numbers: driving per leg in minutes (nil: unknown, a stop not found or no time).
    public struct DayCount: Sendable, Hashable {
        public var stops: [StopCount]
        public var legs: [Int?]
        public var budget: Int
        /// F-15b §64 items 4, 5 (T-040zq): the day's event and stay facts (「住珠海」, 「…=活动表里没有」).
        public var facts: [String]
        public init(stops: [StopCount], legs: [Int?], budget: Int, facts: [String] = []) {
            self.stops = stops
            self.legs = legs
            self.budget = budget
            self.facts = facts
        }
        /// §63 item 2: a stay merged with its sight (minutes > 0) is also that sight.
        public var sights: Int { stops.filter { !$0.isStay || $0.minutes > 0 }.count }
        /// §63 item 2: a stay merged with its sight counts that sight's minutes once.
        public var sightMinutes: Int { stops.reduce(0) { $0 + $1.minutes } }
        public var driving: Int { legs.reduce(0) { $0 + ($1 ?? 0) } }
        public var total: Int { sightMinutes + driving }
    }

    /// §62 item 4: the closing line of every counts message.
    public static func countsClose(_ pack: LanguagePack) -> String { pack.prompt.tripPlannerCountsClose }

    /// §62 item 4: one line per day, then `countsClose`. Numbers and lookup facts only: no thresholds, no verdict,
    /// no advice words.
    /// F-15b §76 item 2 (T-040zzc): with `days`, the fixed-count sentence before `countsClose`.
    public static func countsText(_ days: [DayCount], days n: Int? = nil, pack: LanguagePack) -> String {
        var lines: [String] = []
        for (d, day) in days.enumerated() {
            let legs = day.legs.map { $0.map(String.init) ?? pack.prompt.tripPlannerCountsUnknown }.joined(separator: ",")
            var line = pack.prompt.tripPlannerCountsDay(day: "\(d + 1)", sights: "\(day.sights)", sightMinutes: "\(day.sightMinutes)",
                                                        driving: "\(day.driving)", legs: legs, total: "\(day.total)",
                                                        budget: "\(day.budget)")
            line += day.stops.map { s in
                let head = s.isStay ? pack.prompt.tripPlannerCountsStay(name: s.name) : s.name
                guard let p = s.found else {
                    // §66 item 6: no venue in the events list: not looked up, so not 「地图没找到」.
                    if s.venueMissing { return head + "=" + pack.prompt.tripPlannerVenueMissing }
                    // §67 item 4: a miss names what was looked up: 「地图没找到 <location>（<name>）」.
                    if let l = s.location, l != s.name { return head + "=" + notFound(location: l, name: s.name, pack: pack) + pack.prompt.tripPlannerCountsRange(range: s.range) }
                    return head + "=" + pack.prompt.tripPlannerCountsMissed(range: s.range)
                }
                let at = head + "=" + pack.prompt.tripPlannerCountsFound(place: p.name + "·" + (p.city ?? "") + (p.district ?? ""))
                return s.isStay && s.minutes == 0 ? at : pack.prompt.tripPlannerCountsStop(at: at, minutes: "\(s.minutes)")
            }.joined(separator: "；")
            if !day.facts.isEmpty { line += "；" + day.facts.joined(separator: "；") }
            lines.append(line)
        }
        if let n { lines.append(daysFixed(n, pack: pack)) }
        lines.append(countsClose(pack))
        return lines.joined(separator: "\n")
    }

    /// F-15b §76 items 2-4 (T-040zzc): the day count is fixed input.
    public static func daysLine(_ n: Int, pack: LanguagePack) -> String { "\n" + pack.prompt.tripPlannerDays(days: "\(n)") }
    public static func daysFixed(_ n: Int, pack: LanguagePack) -> String { pack.prompt.tripPlannerDaysFixed(days: "\(n)") }
    public static func daysWrong(want: Int, got: Int, pack: LanguagePack) -> String {
        pack.prompt.tripPlannerDaysWrong(want: "\(want)", got: "\(got)")
    }
    public static func daysChangedNext(_ n: Int, pack: LanguagePack) -> String { pack.result.tripDaysChangedNext(days: n) }
    public static func daysMissingNext(_ pack: LanguagePack) -> String { pack.result.tripDaysMissingNext }

    /// F-15b §67 item 4 (T-040zt): 「地图没找到 <location>（<name>）」.
    public static func notFound(location: String, name: String, pack: LanguagePack) -> String {
        pack.prompt.tripPlannerNotFound(location: location, name: name)
    }

    // MARK: Shown fields in the pack's language (F-27 §4 item 5, T-096d)

    /// F-27 §4 item 5: the shown fields (each sight's and stay's `name`, and `note`) with Chinese characters when the
    /// pack does not reply in Chinese, as `days[1].sights[2].name`-style paths; empty when none (or a zh pack).
    public static func hanFields(_ plan: Plan, pack: LanguagePack) -> [String] {
        guard pack.replyLanguage != "zh" else { return [] }
        var out: [String] = []
        for (d, day) in plan.days.enumerated() {
            for (i, sight) in day.sights.enumerated() where HanOut.containsHan(sight.name) {
                out.append("days[\(d)].sights[\(i)].name")
            }
            if let stay = day.stay, HanOut.containsHan(stay.name) { out.append("days[\(d)].stay.name") }
        }
        if HanOut.containsHan(plan.note) { out.append("note") }
        return out
    }

    /// §4 item 5: the message that sends a plan back once, with the reason (the pack's `prompt.tripPlannerLanguage`).
    public static func languageAgain(_ fields: [String], pack: LanguagePack) -> String {
        pack.prompt.tripPlannerLanguage(fields: fields.joined(separator: ", "))
    }

    /// §62 item 4 with §61 item 2: words the counts never carry (advice or a verdict).
    public static let adviceWords = LanguagePack.zh.trip.countsAdviceWords

    // MARK: Results (§62 items 6-7)

    /// §62 item 6: the `next` of a saved `plan_trip` result, exactly as §62 gives it.
    /// F-27 §6 (T-096c): results.json `result.trip.savedNext` (`zh` reference here; the planner uses its pack's).
    public static let savedNext = LanguagePack.zh.result.tripSavedNext
    /// §62 item 7: the `next` of `PLANNER_FAILED`, exactly as §62 gives it (`result.trip.failedNext`, `zh` reference).
    public static let failedNext = LanguagePack.zh.result.tripFailedNext

    /// §62 item 12: the handoff line the app says itself at every `plan_trip` dispatch (`ToolCatalog`, so the agent
    /// core says it without the trip module).
    public static func handoffLine(_ call: ToolCall) -> String { ToolCatalog.planTripHandoffLine(call, pack: .of(call.language)) }

    /// §62 item 5: at most this many planner rounds.
    public static let maxRounds = 3
}
