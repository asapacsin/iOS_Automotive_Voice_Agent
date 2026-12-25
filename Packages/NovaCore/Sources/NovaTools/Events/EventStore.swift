import Foundation
import NovaKit
import Synchronization

/// F-18 §35 item 5 (T-046x), §39 item 4 (T-046zb): one kept event, after code's checks.
/// F-18 §43 item 4 (T-046zf): its picture (`image_url`), how it was found (`og`/`search`/`none`) and the day the
/// picture was looked for (at most once per event per day).
/// F-18 §44 item 5 (T-046zg): `venue` holds the confirmed parts only (「；」 between them); how the venue and the dates
/// were confirmed (`page`/`search`/`none`; with `none` the dates are the model's, used only to keep or drop the event);
/// the confirmed start time and ticket notes; the day and time the checks (and item 2's search) ran.
/// F-15b §77 item 2 (T-040zzd): one venue of an event, as its source states it; `city` is the model's (only listed).
public struct EventVenue: Sendable, Hashable, Codable {
    public let name: String
    public let city: String
    public init(name: String, city: String) {
        self.name = name
        self.city = city
    }
}

public struct EventEntry: Sendable, Hashable, Codable {
    public let name: String
    public var start: String
    public var end: String
    public let datesText: String
    /// F-15b §77 item 2 (T-040zzd): the venues, a list from the source (replaces the venue string; never split).
    public var venues: [EventVenue]
    /// The venue names as one text, for matching and the record; setting it makes one venue of the whole text (never
    /// split). Shown texts join `confirmedVenues` with the pack's `events.venueSeparator` (`confirmedVenueText`).
    public var venue: String {
        // T-096i: not shown: one text for matching and the record; shown venues use `confirmedVenueText(pack:)`.
        get { venues.map(\.name).joined(separator: "；") }
        set { venues = newValue.isEmpty ? [] : [EventVenue(name: newValue, city: city)] }
    }
    public let city: String
    public let sourceURL: String
    public let sourceSite: String
    public let fetchedAt: Date
    public var imageURL: String?
    public var imageVia: String
    public var imageOn: String?
    public var venueVia: String
    public var datesVia: String
    /// §44 item 8: `HH:MM` when the source states it; empty otherwise.
    public var time: String
    /// §44 item 9: ticket note codes (`EventTicket`: `free`, `booking`, `registrationUntil:12-01` …); empty: nothing
    /// shown. F-27 §4 item 2 (T-096c fix): codes, not words; the words come from the session pack in `factsText`.
    public var ticket: [String]
    public var checkedOn: String?
    public var checkedAt: Date?
    /// F-18 §46 items 6, 9 (T-046zi): `start` (a show or race) or `opening` (daily opening hours); the urls of the
    /// sources that state the venue and the hour (empty: the poster); every picture reading of item 5 (its JSON text).
    public var timeKind: String = "start"
    public var venueURL: String = ""
    public var timeURL: String = ""
    public var readings: [String] = []
    /// F-15b §76 item 6 (T-040zzc): the names and source urls of entries merged into this one (same event).
    public var otherNames: [String] = []
    public var otherSources: [String] = []

    public init(name: String, start: String, end: String, datesText: String, venue: String, city: String,
                sourceURL: String, sourceSite: String, fetchedAt: Date,
                imageURL: String? = nil, imageVia: String = "none", imageOn: String? = nil,
                venueVia: String = "none", datesVia: String = "none", time: String = "", ticket: [String] = [],
                checkedOn: String? = nil, checkedAt: Date? = nil, venues: [EventVenue]? = nil) {
        self.name = name
        self.start = start
        self.end = end
        self.datesText = datesText
        self.venues = venues ?? (venue.isEmpty ? [] : [EventVenue(name: venue, city: city)])
        self.city = city
        self.sourceURL = sourceURL
        self.sourceSite = sourceSite
        self.fetchedAt = fetchedAt
        self.imageURL = imageURL
        self.imageVia = imageVia
        self.imageOn = imageOn
        self.venueVia = venueVia
        self.datesVia = datesVia
        self.time = time
        self.ticket = ticket
        self.checkedOn = checkedOn
        self.checkedAt = checkedAt
    }

    enum CodingKeys: String, CodingKey {
        case name, start, end, venues, city
        case datesText = "dates_text"
        case sourceURL = "source_url"
        case sourceSite = "source_site"
        case fetchedAt = "fetched_at"
        case imageURL = "image_url"
        case imageVia = "image_via"
        case imageOn = "image_on"
        case venueVia = "venue_via"
        case datesVia = "dates_via"
        case time, ticket
        case checkedOn = "checked_on"
        case checkedAt = "checked_at"
        case timeKind = "time_kind"
        case venueURL = "venue_url"
        case timeURL = "time_url"
        case readings
        case otherNames = "other_names"
        case otherSources = "other_sources"
    }

    /// An entry from an older store file has no picture fields.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        start = try c.decode(String.self, forKey: .start)
        end = try c.decode(String.self, forKey: .end)
        datesText = try c.decodeIfPresent(String.self, forKey: .datesText) ?? ""
        // §77 item 2: an entry saved with a venue string (no `venues`) is not read; the store drops it.
        venues = try c.decode([EventVenue].self, forKey: .venues)
        city = try c.decode(String.self, forKey: .city)
        sourceURL = try c.decodeIfPresent(String.self, forKey: .sourceURL) ?? ""
        sourceSite = try c.decodeIfPresent(String.self, forKey: .sourceSite) ?? ""
        fetchedAt = try c.decode(Date.self, forKey: .fetchedAt)
        imageURL = try c.decodeIfPresent(String.self, forKey: .imageURL)
        imageVia = try c.decodeIfPresent(String.self, forKey: .imageVia) ?? "none"
        imageOn = try c.decodeIfPresent(String.self, forKey: .imageOn)
        // §44 item 5: an entry from an older file was never checked: nothing of it counts as confirmed.
        venueVia = try c.decodeIfPresent(String.self, forKey: .venueVia) ?? "none"
        datesVia = try c.decodeIfPresent(String.self, forKey: .datesVia) ?? "none"
        time = try c.decodeIfPresent(String.self, forKey: .time) ?? ""
        // F-27 (T-096c fix): a file saved before the codes holds the Chinese words; read them as codes.
        ticket = (try c.decodeIfPresent([String].self, forKey: .ticket) ?? []).map(EventTicket.code(stored:))
        checkedOn = try c.decodeIfPresent(String.self, forKey: .checkedOn)
        checkedAt = try c.decodeIfPresent(Date.self, forKey: .checkedAt)
        timeKind = try c.decodeIfPresent(String.self, forKey: .timeKind) ?? "start"
        venueURL = try c.decodeIfPresent(String.self, forKey: .venueURL) ?? ""
        timeURL = try c.decodeIfPresent(String.self, forKey: .timeURL) ?? ""
        readings = try c.decodeIfPresent([String].self, forKey: .readings) ?? []
        otherNames = try c.decodeIfPresent([String].self, forKey: .otherNames) ?? []
        otherSources = try c.decodeIfPresent([String].self, forKey: .otherSources) ?? []
    }

    /// §44 item 3: the venue (confirmed parts) and the dates, nil when not confirmed.
    /// F-18 §46 (T-046zi): verified on the Tavily path (every required row of item 0 passed).
    public var verified: Bool { datesVia == "source" }

    public var confirmedVenue: String? { venueVia == "none" || venue.isEmpty ? nil : venue }
    /// §77 items 3, 5: the confirmed venue names in list order; empty when none is confirmed.
    public var confirmedVenues: [String] { venueVia == "none" ? [] : venues.map(\.name).filter { !$0.isEmpty } }
    public var confirmedDates: (start: String, end: String)? { datesVia == "none" ? nil : (start, end) }
    /// The confirmed venue names joined with the pack's separator, nil when none is confirmed (F-27 §5 item 2, T-096i).
    public func confirmedVenueText(pack: LanguagePack) -> String? {
        confirmedVenue == nil ? nil : confirmedVenues.joined(separator: pack.events.venueSeparator)
    }

    /// §44 item 3: 「场馆：<venue>」 or 「场馆：未找到」, 「日期：<start>–<end>」 or 「日期：未找到」 (always both), then
    /// 「开始：HH:MM」 and 「门票：…」 when kept (item 8, item 9). F-27 §4 item 2 (T-096c fix): in the session `pack`.
    /// F-15b §74 item 1 (T-040zza): with `venue`, the facts of one venue of a multi-venue entry.
    public func factsText(venue one: String? = nil, pack: LanguagePack) -> String {
        let say = pack.result
        var parts = [say.eventFactsVenue(venue: one ?? confirmedVenueText(pack: pack) ?? say.eventFactsNotFound),
                     say.eventFactsDates(dates: confirmedDates.map { "\($0.start)–\($0.end)" } ?? say.eventFactsNotFound)]
        // F-18 §46 item 8: 「开放：HH:MM」 for daily opening hours.
        if !time.isEmpty { parts.append(timeKind == "opening" ? say.eventFactsOpens(time: time) : say.eventFactsStarts(time: time)) }
        if !ticket.isEmpty {
            parts.append(say.eventFactsTickets(notes: ticket.map { EventTicket.words($0, pack: pack) }
                .joined(separator: say.eventTicketSeparator)))
        }
        return parts.joined(separator: say.eventFactsSeparator)
    }

    /// §44 item 3, on screen: the venue, or 「场馆未找到」 with the city, in the run's pack (F-27 §4 item 2, T-096i).
    public func venueCardText(pack: LanguagePack) -> String { confirmedVenueText(pack: pack) ?? pack.core.venueMissingInCity(city: city) }
    public func datesCardText(pack: LanguagePack) -> String { confirmedDates.map { pack.core.tripDateRange(start: $0.start, end: $0.end) } ?? pack.core.datesMissing }
    /// §43 item 4c / §44 item 3: in the picture's place when there is none.
    public func imageCardText(pack: LanguagePack) -> String? { imageURL == nil ? pack.core.imageNotFound : nil }
    /// §44 item 4: only a confirmed venue is looked up on the map or offers navigation; never the event's name.
    public var mapQuery: String? { confirmedVenues.first }

    /// §43 item 4: 「网络图片」 under a picture from the image search, in the run's pack.
    public func imageLabel(pack: LanguagePack) -> String? { imageURL != nil && imageVia == "search" ? pack.core.webImage : nil }

    /// What `find_events` returns for it: §44 item 3's facts (never the model's unconfirmed venue or dates), the
    /// picture or 「未找到这个活动的图片」, in the session `pack` (F-27 §4 item 2, T-096c fix).
    public func json(pack: LanguagePack) -> JSONValue {
        var o: [String: JSONValue] = [
            "name": .string(name), "city": .string(EventCity.shown(city, pack: pack)), "facts": .string(factsText(pack: pack)),
            "source_url": .string(sourceURL),
        ]
        if let imageURL { o["image_url"] = .string(imageURL) } else { o["image"] = .string(pack.result.eventFactsNoPicture) }
        return .object(o)
    }
}

/// F-18 §44 item 9 / F-27 §4 item 2 (T-096c fix): the ticket note codes an entry stores; the words are the pack's
/// `result.eventTicket.<code>` (`registrationUntil:MM-DD` fills `{month}` `{day}`).
public enum EventTicket {
    public static let soldOut = "soldOut", free = "free", booking = "booking", tickets = "tickets"
    public static let registrationClosed = "registrationClosed", registration = "registration"
    static let untilPrefix = "registrationUntil:"
    public static func registrationUntil(month: Int, day: Int) -> String {
        untilPrefix + String(format: "%02d-%02d", month, day)
    }

    /// The note's words in `pack`; an unknown value (never written by this app) is shown as it is.
    public static func words(_ code: String, pack: LanguagePack) -> String {
        let say = pack.result
        switch code {
        case soldOut: return say.eventTicketSoldOut
        case free: return say.eventTicketFree
        case booking: return say.eventTicketBooking
        case tickets: return say.eventTicketTickets
        case registrationClosed: return say.eventTicketRegistrationClosed
        case registration: return say.eventTicketRegistration
        default:
            guard code.hasPrefix(untilPrefix) else { return code }
            let p = code.dropFirst(untilPrefix.count).split(separator: "-").compactMap { Int($0) }
            return p.count == 2 ? say.eventTicketRegistrationUntil(month: p[0], day: p[1]) : code
        }
    }

    /// A stored value: a code, or the Chinese words an older file holds (the `zh` pack's texts) mapped to its code.
    public static func code(stored: String) -> String {
        // T-096i: reads values an older file stored in the zh pack's words (understanding, not shown).
        let zh = LanguagePack.zh.result
        let fixed = [(zh.eventTicketSoldOut, soldOut), (zh.eventTicketFree, free), (zh.eventTicketBooking, booking),
                     (zh.eventTicketTickets, tickets), (zh.eventTicketRegistrationClosed, registrationClosed),
                     (zh.eventTicketRegistration, registration)]
        if let hit = fixed.first(where: { $0.0 == stored }) { return hit.1 }
        // The `zh` registrationUntil text with its two numbers (98, 99 mark where they go).
        let sample = zh.eventTicketRegistrationUntil(month: 98, day: 99)
        let a = sample.components(separatedBy: "98")
        guard a.count == 2 else { return stored }
        let b = a[1].components(separatedBy: "99")
        guard b.count == 2 else { return stored }
        let esc = NSRegularExpression.escapedPattern(for:)
        let pattern = "^" + esc(a[0]) + #"(\d{1,2})"# + esc(b[0]) + #"(\d{1,2})"# + esc(b[1]) + "$"
        let s = stored as NSString
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: stored, range: NSRange(location: 0, length: s.length)),
              let mo = Int(s.substring(with: m.range(at: 1))), let d = Int(s.substring(with: m.range(at: 2))) else { return stored }
        return registrationUntil(month: mo, day: d)
    }
}

/// F-18 §39 item 5 (T-046zb, amends §35 item 5): a city × kind searched for a window, when, and how many events it
/// kept (none: fresh for 30 minutes only). A window from an older file has no kind and never matches.
public struct SearchedWindow: Sendable, Hashable, Codable {
    public let city: String
    public let kind: String
    public let from: String
    public let to: String
    public let at: Date
    public let kept: Int
    /// F-18 §46 (T-046zi): searched on the Tavily path; only these answer that path from the store.
    public var verified: Bool = false

    public init(city: String, kind: String, from: String, to: String, at: Date, kept: Int, verified: Bool = false) {
        self.verified = verified
        self.city = city
        self.kind = kind
        self.from = from
        self.to = to
        self.at = at
        self.kept = kept
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        city = try c.decode(String.self, forKey: .city)
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? ""
        from = try c.decode(String.self, forKey: .from)
        to = try c.decode(String.self, forKey: .to)
        at = try c.decode(Date.self, forKey: .at)
        kept = try c.decodeIfPresent(Int.self, forKey: .kept) ?? 0
        verified = try c.decodeIfPresent(Bool.self, forKey: .verified) ?? false
    }

    /// How long it answers from the store.
    public var freshFor: TimeInterval { kept > 0 ? EventStore.freshFor : EventStore.emptyFreshFor }
}

/// Where the store's file lives (`Application Support/events.json` in the app). Local only (I-8).
public protocol EventStorage: Sendable {
    func load() -> Data?
    func save(_ data: Data)
}

/// The file in the app; any directory in tests.
public struct FileEventStorage: EventStorage {
    public let url: URL
    public init(url: URL) { self.url = url }
    public func load() -> Data? { try? Data(contentsOf: url) }
    public func save(_ data: Data) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}

public final class MemoryEventStorage: EventStorage {
    private let data: Mutex<Data?>
    public init(_ initial: Data? = nil) { data = Mutex(initial) }
    public func load() -> Data? { data.withLock { $0 } }
    public func save(_ d: Data) { data.withLock { $0 = d } }
    public var saved: Data? { load() }
}

/// Item 5: the event store. Entries whose `end` is before today are dropped on load; a search adds what it kept (the
/// same city, name and start replaced) and marks each city × kind it searched (§39 item 5). Never sent anywhere.
public actor EventStore {
    struct File: Codable {
        var version = 2
        var events: [EventEntry] = []
        var windows: [SearchedWindow] = []
        /// F-18 §46 items 6, 9: the source texts of earlier runs (kept 24 h).
        var sources: [EventPoolSource] = []

        init() {}
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 2
            // F-15b §77 item 2: an entry that does not read (saved with a venue string) is dropped, the others kept.
            let read = try c.decodeIfPresent([Lossy].self, forKey: .events) ?? []
            events = read.compactMap(\.entry)
            windows = try c.decodeIfPresent([SearchedWindow].self, forKey: .windows) ?? []
            // §77 item 2 "dropped and re-searched": the searched windows of a dropped entry's city are cleared (all of
            // them when its city does not read either), so the next find_events searches again.
            let dropped = read.filter { $0.entry == nil }
            if dropped.contains(where: { $0.city == nil }) {
                windows = []
            } else if !dropped.isEmpty {
                let cities = Set(dropped.compactMap(\.city))
                windows.removeAll { cities.contains($0.city) }
            }
            sources = try c.decodeIfPresent([EventPoolSource].self, forKey: .sources) ?? []
        }
    }

    /// One stored entry, or nil when it does not read.
    struct Lossy: Decodable {
        let entry: EventEntry?
        /// The city of an entry that does not read, when that field still reads.
        let city: String?
        private struct CityOnly: Decodable { let city: String }
        init(from decoder: any Decoder) throws {
            entry = try? EventEntry(from: decoder)
            city = entry?.city ?? (try? CityOnly(from: decoder))?.city
        }
    }

    /// F-18 §46 item 9: source texts are kept this long.
    public static let sourcesFor: TimeInterval = 24 * 3600

    /// §46 item 6: the saved source texts of `cities` from the last 24 h.
    public func sources(cities: [String]) -> [EventPoolSource] {
        let t = now()
        return file.sources.filter { t.timeIntervalSince($0.at) < Self.sourcesFor && !Set($0.cities).isDisjoint(with: cities) }
    }

    /// §46 item 9: adds a run's source texts (the same url replaced); older than 24 h dropped.
    public func recordSources(_ new: [EventPoolSource]) {
        let t = now()
        let urls = Set(new.map(\.url).filter { !$0.isEmpty })
        file.sources.removeAll { t.timeIntervalSince($0.at) >= Self.sourcesFor || urls.contains($0.url) }
        file.sources.append(contentsOf: new)
        save()
    }

    /// Item 2: a search that kept events answers from the store this long.
    public static let freshFor: TimeInterval = 24 * 3600
    /// §39 item 5: a search that kept no event for a city × kind, only this long.
    public static let emptyFreshFor: TimeInterval = 30 * 60
    /// Item 5: the app-open refresh window, today…today+30.
    public static let refreshDays = 30

    private let storage: any EventStorage
    private let now: @Sendable () -> Date
    private let zone: @Sendable () -> TimeZone
    private var file = File()

    public init(storage: any EventStorage, now: @escaping @Sendable () -> Date = { Date() },
                zone: @escaping @Sendable () -> TimeZone = { .current }) {
        self.storage = storage
        self.now = now
        self.zone = zone
        let today = EventDay(now(), zone: zone()).description
        if let data = storage.load(), var f = try? Self.decoder.decode(File.self, from: data) {
            f.events.removeAll { $0.end < today }
            file = f
        }
    }

    public var today: EventDay { EventDay(now(), zone: zone()) }

    /// §39 item 5: a store hit only when every city × kind was searched for a window covering `from`…`to` and is still
    /// fresh. The age in seconds of the oldest of those (each pair's newest covering search); nil: a miss.
    /// F-18 §46: with `verified`, only Tavily-path windows count.
    public func age(cities: [String], kinds: [String], from: String, to: String, verified: Bool = false) -> TimeInterval? {
        let t = now()
        var oldest: TimeInterval = 0
        for city in cities {
            for kind in kinds {
                let ages = file.windows.filter { $0.city == city && $0.kind == kind && $0.from <= from && $0.to >= to
                    && (!verified || $0.verified) }
                    .map { (age: t.timeIntervalSince($0.at), fresh: $0.freshFor) }
                    .filter { $0.age < $0.fresh }.map(\.age)
                guard let newest = ages.min() else { return nil }
                oldest = max(oldest, newest)
            }
        }
        return oldest
    }

    public func covers(cities: [String], kinds: [String], from: String, to: String, verified: Bool = false) -> Bool {
        age(cities: cities, kinds: kinds, from: from, to: to, verified: verified) != nil
    }

    /// The kept events of `cities` overlapping `from`…`to`, sorted by start.
    /// F-18 §46 items 0, 7: with `verified`, only events every required row passed for (never an older path's).
    public func events(cities: [String], from: String, to: String, verified: Bool = false) -> [EventEntry] {
        Self.merged(file.events.filter { cities.contains($0.city) && $0.start <= to && $0.end >= from && (!verified || $0.verified) })
            .sorted { ($0.start, $0.name) < ($1.start, $1.name) }
    }

    /// F-15b §76 item 6 (T-040zzc): entries with the same confirmed dates and the same venue set (order ignored) are
    /// one event in one city: the first kept (in list order), the others' names, source urls and (when it has none)
    /// picture merged into it.
    public static func merged(_ events: [EventEntry]) -> [EventEntry] {
        func key(_ e: EventEntry) -> String? {
            guard let d = e.confirmedDates, e.confirmedVenue != nil else { return nil }
            // §77 item 2: the venue lists compared as sets of names.
            return e.city + "|" + d.start + "|" + d.end + "|" + Set(e.confirmedVenues).sorted().joined(separator: "|")
        }
        var out: [EventEntry] = []
        var at: [String: Int] = [:]
        for e in events {
            guard let k = key(e) else { out.append(e); continue }
            if let i = at[k] {
                for n in [e.name] + e.otherNames where n != out[i].name && !out[i].otherNames.contains(n) { out[i].otherNames.append(n) }
                for u in [e.sourceURL] + e.otherSources where !u.isEmpty && u != out[i].sourceURL && !out[i].otherSources.contains(u) {
                    out[i].otherSources.append(u)
                }
                if out[i].imageURL == nil, let url = e.imageURL {
                    out[i].imageURL = url
                    out[i].imageVia = e.imageVia
                }
            } else {
                at[k] = out.count
                out.append(e)
            }
        }
        return out
    }

    /// F-15b §74 items 6-7 (T-040zza): every city name the store holds an event or a searched window for.
    public var cityNames: [String] {
        (file.events.map(\.city) + file.windows.map(\.city)).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
    }

    /// Item 5: the cities whose today…+30 window with the default kinds is not fresh (the app-open refresh).
    /// F-18 §46: `verified` on the Tavily path (only its windows count).
    public func stale(_ cities: [String], verified: Bool = false) -> [String] {
        let from = today.description, to = today.adding(days: Self.refreshDays).description
        return cities.filter { !covers(cities: [$0], kinds: EventSearchRun.defaultKinds, from: from, to: to, verified: verified) }
    }

    /// §39 item 5: a search's kept events and the city × kind pairs it searched for `from`…`to`.
    /// F-18 §46 items 0, 7 (`verified`): in the run's cities and window, events from an older path and the events this
    /// run dropped (`dropped`, by name) leave the store; other verified events (other kinds) stay.
    /// F-18 §48 item 1 (T-046zk): `cities` are the request's: a run with an unchecked event marks no window, but its
    /// dropped events still leave the store.
    public func record(_ entries: [EventEntry], searched: [SearchedPair], cities asked: [String] = [], from: String, to: String, verified: Bool = false,
                       dropped: [String] = []) {
        if verified {
            let cities = Set(searched.map(\.city)).union(entries.map(\.city)).union(asked), names = Set(dropped)
            file.events.removeAll { cities.contains($0.city) && $0.start <= to && $0.end >= from && (!$0.verified || names.contains($0.name)) }
        }
        for e in entries {
            file.events.removeAll { $0.city == e.city && $0.name == e.name && $0.start == e.start }
            file.events.append(e)
        }
        file.events = Self.merged(file.events)
        let at = now()
        for p in searched {
            file.windows.removeAll { $0.city == p.city && $0.kind == p.kind && $0.from >= from && $0.to <= to }
            file.windows.append(SearchedWindow(city: p.city, kind: p.kind, from: from, to: to, at: at, kept: p.kept, verified: verified))
        }
        save()
    }

    public var all: [EventEntry] { file.events }

    private func save() {
        guard let data = try? Self.encoder.encode(file) else { return }
        storage.save(data)
    }

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()
    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}

/// F-18 §46 item 6: one source of the merged pool (a search result, a page or a picture-search result).
public struct EventPoolSource: Sendable, Hashable, Codable {
    public let url: String
    public let title: String
    public let text: String
    public let cities: [String]
    public let at: Date
    public init(url: String, title: String, text: String, cities: [String], at: Date) {
        self.url = url
        self.title = title
        self.text = text
        self.cities = cities
        self.at = at
    }
}
