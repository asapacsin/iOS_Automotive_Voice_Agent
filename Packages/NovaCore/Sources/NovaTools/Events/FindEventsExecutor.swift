import Foundation
import NovaKit
import NovaPorts

/// F-18 §35 items 1, 2, 5 (T-046x), §39 items 5-7 (T-046zb): `find_events`. Code checks the arguments; the store
/// answers when every city × kind was searched recently enough for a covering window; otherwise the keyword searches
/// and the extraction run (one call at a time), the store keeps what passed the checks, and the result is built.
public struct FindEventsExecutor: ToolExecutor {
    public static let tool = "find_events"
    /// Item 1: how far ahead a window may end.
    public static let maxDaysAhead = 60
    /// §39 item 6.
    /// F-27 §6 (T-096c): results.json `result.events.*`, in the call's pack (T-096i: no zh references here).
    public static func storeNext(minutes: Int, pack: LanguagePack) -> String { pack.result.eventsStorePrefix(minutes: minutes) + pack.result.eventsSearchNext }
    /// F-18 §46 item 7.
    public static func unsureNote(_ n: Int, pack: LanguagePack) -> String { pack.result.eventsUnsureNote(count: n) }
    // F-15b §74 item 1 (T-040zza): every listed result's `next` ends with the pack's `result.events.idsNext`; §39 item 7:
    // the handoff line is the pack's `spoken.handoff.events`, the spinner's `core.workEvents` and `core.eventsProgress`.

    /// Item 1: a province is never a city.
    static let provinces = Set(LanguagePack.source.provinces)
    static func isProvince(_ name: String) -> Bool {
        var n = name
        for suffix in LanguagePack.source.provinceSuffixes where n.hasSuffix(suffix) {
            n = String(n.dropLast(suffix.count))
            break
        }
        return provinces.contains(n)
    }

    private let finder: EventFinder
    private let onHandoff: @Sendable (String) async -> Void
    /// F-27 §4 item 2 (T-096c): the session pack of the handoff line.
    private let pack: LanguagePack

    /// `onHandoff` says item 7's line (the guidance voice, as for `plan_trip`); not called on a store hit.
    public init(finder: EventFinder, pack: LanguagePack, onHandoff: @escaping @Sendable (String) async -> Void = { _ in }) {
        self.finder = finder
        self.pack = pack
        self.onHandoff = onHandoff
    }

    /// Item 1: read shape = write shape; a wrong field is refused by name.
    public static func refusal(_ args: JSONValue, today: EventDay) -> String? {
        guard case .array(let list)? = args["cities"], (1...3).contains(list.count) else { return "cities" }
        let cities = list.compactMap { $0.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) }
        if cities.count != list.count || cities.contains(where: { $0.isEmpty || $0.count > 20 || isProvince($0) }) { return "cities" }
        guard let from = args["from"]?.stringValue.flatMap(EventDay.init), from >= today else { return "from" }
        guard let to = args["to"]?.stringValue.flatMap(EventDay.init), to >= from, today.days(to: to) <= maxDaysAhead else { return "to" }
        if let k = args["kinds"], (k.stringValue ?? "").count > 60 { return "kinds" }
        // F-18 §43 item 2: the event the driver named, at most 30 characters.
        if let n = args["name"], (n.stringValue ?? "").count > maxNameLength { return "name" }
        return nil
    }

    /// F-18 §43 item 2.
    public static let maxNameLength = 30

    public func execute(_ call: ToolCall) async -> ToolResult {
        let today = await finder.store.today
        if let field = Self.refusal(call.arguments, today: today) {
            return .failure(.invalidArgument, advice: LanguagePack.of(call.language).result.findEventsFieldAdvice(field: field), data: ["field": .string(field)])
        }
        guard case .array(let list)? = call.arguments["cities"] else { return .failure(.invalidArgument) }
        let cities = list.compactMap { $0.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) }
        let from = EventDay(call.arguments["from"]?.stringValue ?? "")!, to = EventDay(call.arguments["to"]?.stringValue ?? "")!
        let kinds = call.arguments["kinds"]?.stringValue ?? ""
        let request = EventRequest(cities: cities, from: from, to: to, kinds: kinds, today: today,
                                   name: call.arguments["name"]?.stringValue ?? "")
        let line = pack.spoken.handoffEvents
        let words = LanguagePack.of(call.language)
        switch await finder.find(request, onMiss: { await onHandoff(line) }) {
        case .store(let events, let minutes):
            var data = await Self.data(events, dropped: 0, source: "store", next: Self.storeNext(minutes: minutes, pack: words),
                                       ids: finder.ids, pack: words)
            data["searched_minutes_ago"] = .int(Int64(minutes))
            return .success(data)
        case .searched(let events, let outcome):
            // F-18 §46 item 7: the unconfirmed events are counted, so she does not say there are none.
            let next = words.result.eventsSearchNext + (outcome.unsure > 0 ? Self.unsureNote(outcome.unsure, pack: words) : "")
            return .success(await Self.data(events, dropped: outcome.dropped, source: "search", next: next, ids: finder.ids, pack: words))
        case .failed:
            return .failure(.eventsFailed, advice: words.result.eventsFailedNext, data: ["next": .string(words.result.eventsFailedNext)])
        }
    }

    /// F-15b §74 item 1 (T-040zza): each item with its id (one per venue of a multi-venue entry); `next` ends with
    /// `idsNext` (the pack's `result.events.idsNext`).
    static func data(_ events: [EventEntry], dropped: Int, source: String, next: String, ids: EventIDs,
                     pack: LanguagePack) async -> [String: JSONValue] {
        let sites = events.map(\.sourceSite).filter { !$0.isEmpty }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        return ["events": .array(await ids.items(events, pack: pack)), "dropped": .int(Int64(dropped)),
                "sites": .array(sites.map { .string($0) }), "source": .string(source), "next": .string(next + pack.result.eventsIdsNext)]
    }
}

/// The store and the searches together; at most one search runs at a time.
public actor EventFinder {
    public enum Found: Sendable {
        /// The store's events and how many minutes ago they were searched (§39 item 6).
        case store([EventEntry], minutes: Int)
        case searched([EventEntry], EventSearchOutcome)
        case failed(EventSearchFailure)
    }

    public let store: EventStore
    /// F-15b §74 item 1 (T-040zza): the ids of this conversation's `find_events` items (`plan_trip` reads them).
    public nonisolated let ids = EventIDs()
    private let run: @Sendable (_ onProgress: @escaping @Sendable (Int, Int) -> Void) -> any EventSearching
    private let work: WorkProgressBoard?
    private let onLine: @Sendable (String) -> Void
    /// F-18 §46 (T-046zi): true while the runs are on the Tavily path (a Tavily key saved): only verified events and
    /// Tavily windows answer, and a run replaces its cities' events in the window.
    private let verified: @Sendable () -> Bool
    private var running = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    /// `run` builds the search run with the progress callback the spinner reads; `work` is the spinner row (item 7).
    public init(store: EventStore, work: WorkProgressBoard?, onLine: @escaping @Sendable (String) -> Void = { _ in },
                verified: @escaping @Sendable () -> Bool = { false },
                run: @escaping @Sendable (_ onProgress: @escaping @Sendable (Int, Int) -> Void) -> any EventSearching) {
        self.store = store
        self.work = work
        self.onLine = onLine
        self.verified = verified
        self.run = run
    }

    /// The store, else the searches (`onMiss` says the handoff line, in the caller's pack, first).
    public func find(_ r: EventRequest, onMiss: @Sendable () async -> Void) async -> Found {
        if let hit = await storeHit(r) { return hit }
        await onMiss()
        return await search(r, spinner: true)
    }

    /// F-15b §64 item 2 (T-040zq): `plan_trip`'s read: the store, else the searches inside its own run (no handoff
    /// line, no row of its own: the planner's row shows 「正在查活动」). nil when the search failed.
    public func events(for r: EventRequest) async -> [EventEntry]? {
        if case .store(let e, _)? = await storeHit(r) { return e }
        switch await search(r, spinner: false) {
        case .store(let e, _), .searched(let e, _): return e
        case .failed: return nil
        }
    }

    /// F-15b §74 item 6 (T-040zza): `plan_trip` without `start`: the store's entries of `cities` whose end is today or
    /// later (no search).
    public func stored(cities: [String]) async -> [EventEntry] {
        let today = await store.today.description
        return await store.events(cities: cities.map(EventCity.canonical), from: today, to: "9999-12-31", verified: verified())
    }

    /// §35 item 5 with §39 item 5: the app-open refresh of the car's (or the open trip's) cities not searched with the
    /// default kinds for today…+30, in the background. No line, no spinner.
    public func refresh(_ cities: [String]) async {
        let stale = await store.stale(cities, verified: verified())
        guard !stale.isEmpty else { return }
        let today = await store.today
        _ = await search(EventRequest(cities: Array(stale.prefix(3)), from: today,
                                      to: today.adding(days: EventStore.refreshDays), kinds: "", today: today), spinner: false)
    }

    /// F-18 §43 item 2: with `name`, the store answers only when one of its events' names contains `name` or `name`
    /// contains it (lower-cased, spaces removed).
    public static func names(_ events: [EventEntry], _ name: String) -> Bool {
        let n = EventPicture.folded(name)
        guard !n.isEmpty else { return true }
        // F-15b §76 item 6: a merged entry answers to every name it was found under.
        return events.contains { e in
            ([e.name] + e.otherNames).contains { name in
                let f = EventPicture.folded(name)
                return !f.isEmpty && (f.contains(n) || n.contains(f))
            }
        }
    }

    /// The store's events and age when it covers `r` (and, with `name`, has the named event); nil otherwise.
    private func covered(_ r: EventRequest) async -> (events: [EventEntry], age: TimeInterval)? {
        let from = r.from.description, to = r.to.description
        let v = verified()
        guard let age = await store.age(cities: r.cities, kinds: r.kindList, from: from, to: to, verified: v) else { return nil }
        let events = await store.events(cities: r.cities, from: from, to: to, verified: v)
        return Self.names(events, r.name) ? (events, age) : nil
    }

    /// §39 item 8's store line; the store's events on a hit.
    private func storeHit(_ r: EventRequest) async -> Found? {
        let hit = await covered(r)
        onLine("events store \(hit == nil ? "miss" : "hit") cities=\(r.cities.count) kinds=\(r.kindList.count) "
               + "window=\(r.from)..\(r.to)" + (r.name.isEmpty ? "" : " name=yes"))
        guard let hit else { return nil }
        return .store(hit.events, minutes: Int(hit.age / 60))
    }

    private func search(_ r: EventRequest, spinner: Bool) async -> Found {
        while running { await withCheckedContinuation { waiters.append($0) } }
        running = true
        defer {
            running = false
            if !waiters.isEmpty { waiters.removeFirst().resume() }
        }
        let from = r.from.description, to = r.to.description
        // A search that ran while this one waited may already cover it.
        if let hit = await covered(r) { return .store(hit.events, minutes: Int(hit.age / 60)) }
        let work = spinner ? work : nil
        // F-27 §4 item 2 (T-096i): the panel's words in the run's language (owner saw 「已查」 in English mode).
        let words = LanguagePack.of(work?.language ?? .zh)
        work?.start(.handoff, step: words.core.workEvents, immediate: true)
        let onProgress: @Sendable (Int, Int) -> Void = { n, m in work?.step(words.core.eventsProgress(done: n, total: m)) }
        do {
            let outcome = try await run(onProgress).run(r, known: await store.all)
            let v = verified()
            await store.record(outcome.kept, searched: outcome.searched, cities: r.cities, from: from, to: to, verified: v,
                               dropped: outcome.droppedNames)
            work?.clear(.handoff)
            return .searched(await store.events(cities: r.cities, from: from, to: to, verified: v), outcome)
        } catch {
            work?.finish(words.core.eventsNotFinished, failed: true)
            return .failed(error)
        }
    }
}

/// F-18 §35 item 5 (T-046x): the city of a regeo address (「广东省珠海市香洲区…」 → 珠海) or of a trip city, for the
/// app-open refresh. Direct-administered cities and SARs come first; nil when no city is found.
public enum EventCity {
    static let whole = LanguagePack.source.wholeCities

    /// F-18 §48 item 2 (T-046zk): one name per city: the pack's alias (「Macau」, 「澳門」 → 澳门), else the name as given.
    /// A Chinese name only when it is the alias itself (an address may name another city's street).
    public static func canonical(_ name: String) -> String {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let han = EventText.hasHan(t)
        return LanguagePack.pairs(LanguagePack.source.cityAliases).first { a in
            han ? t == a.key : t.localizedCaseInsensitiveContains(a.key)
        }?.value ?? t
    }

    /// Item 2: the name for an English result (澳门 → Macau); as it is in the zh pack or without an alias.
    static func shown(_ city: String, pack: LanguagePack) -> String {
        guard pack.replyLanguage != "zh" else { return city }
        let c = canonical(city)
        return LanguagePack.pairs(LanguagePack.source.cityAliases).first { $0.value == c && !EventText.hasHan($0.key) }?.key ?? city
    }

    /// Item 2: where `text` first names `city` by any of its names (澳门, 澳門, Macau, Macao).
    public static func position(of city: String, in text: String) -> String.Index? {
        let c = canonical(city)
        let names = [city, c] + LanguagePack.pairs(LanguagePack.source.cityAliases).filter { $0.value == c }.map(\.key)
        return names.compactMap { text.range(of: $0, options: .caseInsensitive)?.lowerBound }.min()
    }

    /// Whether a Chinese city text (「深圳市」, 「广东省深圳南山区」) starts with the city a Latin text names (「Shenzhen,
    /// Guangdong」). Whole characters are compared, so 大连 is not 「Dali」 and 咸阳 is not 「Xian」.
    static func same(han: String, latin name: String) -> Bool {
        let asked = latin(String(name.prefix { $0 != "," }))
        var rest = Substring(han)
        if let p = rest.range(of: LanguagePack.source.provinceSuffix) ?? rest.range(of: LanguagePack.source.regionSuffix) { rest = rest[p.upperBound...] }
        guard asked.count >= 3, rest.count >= 2 else { return false }
        return (2...min(rest.count, 8)).contains { latin(String(rest.prefix($0))) == asked }
    }

    /// Letters only; tones, spaces and a last 「City」 removed (深圳 → shenzhen).
    static func latin(_ s: String) -> String {
        let l = s.applyingTransform(.mandarinToLatin, reverse: false) ?? s
        let t = (l.applyingTransform(.stripDiacritics, reverse: false) ?? l).lowercased().filter { $0.isASCII && $0.isLetter }
        return t.count > 6 && t.hasSuffix("city") ? String(t.dropLast(4)) : t
    }

    public static func from(address: String) -> String? {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        // F-18 §48 item 2: a trip's 「Macau」.
        if !EventText.hasHan(text), canonical(text) != text { return canonical(text) }
        if let w = whole.first(where: { text.hasPrefix($0) || text.hasPrefix(LanguagePack.source.china + $0) }) { return w }
        var rest = Substring(text)
        if let p = rest.range(of: LanguagePack.source.provinceSuffix) ?? rest.range(of: LanguagePack.source.regionSuffix) { rest = rest[p.upperBound...] }
        if let c = rest.range(of: LanguagePack.source.citySuffix) {
            let city = String(rest[..<c.lowerBound])
            return city.isEmpty || city.count > 8 || FindEventsExecutor.isProvince(city) ? nil : city
        }
        // A bare city name (a trip's `city`, 「珠海」).
        // §48 item 2: 8 characters fit a Chinese name; an English one is longer (「Guangzhou」).
        return (1...(EventText.hasHan(text) ? 8 : 20)).contains(text.count) && !text.contains(",") && !FindEventsExecutor.isProvince(text) ? text : nil
    }
}
