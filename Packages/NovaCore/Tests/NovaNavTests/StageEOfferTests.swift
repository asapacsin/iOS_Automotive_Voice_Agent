import Synchronization
import Testing
@testable import NovaKit
@testable import NovaNav
@testable import NovaPorts
@testable import NovaTools

/// A search for stage E: `polygon` answers the corridor (service areas), `aroundOnly` the nearby search.
final class RestSearch: PlaceSearch {
    let corridor: [Place]
    let nearby: [Place]
    let asked = Mutex<[String]>([])

    init(corridor: [Place] = [], nearby: [Place] = []) {
        self.corridor = corridor
        self.nearby = nearby
    }

    func text(_ keywords: String, city: String?) async throws -> [Place] { [] }
    func text(_ keywords: String, city: String?, cityLimit: Bool) async throws -> [Place] { [] }
    func around(_ keywords: String, center: GeoCoordinate, radiusMeters: Int, sort: PlaceSort) async throws -> [Place] { [] }
    func aroundOnly(_ keywords: String, center: GeoCoordinate, radiusMeters: Int, sort: PlaceSort) async throws -> [Place] {
        asked.withLock { $0.append("around:" + keywords) }
        return nearby
    }
    func polygon(_ keywords: String, vertices: [GeoCoordinate]) async throws -> [Place] {
        asked.withLock { $0.append("polygon:" + keywords) }
        return corridor
    }
    func detail(id: String) async throws -> Place? { nil }
}

/// Fixed drive times by destination name's coordinate (minutes); records the requests.
final class FixedTimes: DrivingTimes {
    let minutes: [String: Int]
    let requests = Mutex(0)
    init(_ minutes: [String: Int]) { self.minutes = minutes }
    var answersWholeTable: Bool { false }
    func drivingTimes(origins: [GeoCoordinate], destination: GeoCoordinate) async throws -> [DrivingTime?] {
        requests.withLock { $0 += 1 }
        let rows = DestinationRow.table
        return origins.map { o in
            guard let row = rows.first(where: { $0.coordinate == o }), let m = minutes[row.name] else { return nil }
            return DrivingTime(meters: m * 1000, seconds: m * 60)
        }
    }
    func table(_ points: [GeoCoordinate]) async throws -> [[DrivingTime?]] { [] }
}

final class Box<T: Sendable>: Sendable {
    let all = Mutex<[T]>([])
    func add(_ t: T) { all.withLock { $0.append(t) } }
    var values: [T] { all.withLock { $0 } }
}

/// F-09b §14E (T-031t): stage E, she decides and code runs the step: `offer_choices`, `suggest_destinations`,
/// `find_rest_stop`, `plan_trip` without a place.
@Suite("T-031t F-09b §14E stage E")
struct StageEOfferTests {
    static let zhuhai = GeoCoordinate(latitude: 22.271, longitude: 113.577, datum: .gcj02)

    static func place(_ id: String, _ name: String, lat: Double, lon: Double, meters: Int? = nil) -> Place {
        Place(id: id, name: name, address: nil, coordinate: GeoCoordinate(latitude: lat, longitude: lon, datum: .gcj02),
              distanceMeters: meters)
    }

    struct Rig {
        let clock = ManualClock()
        let places = OfferPlaces()
        let navigated = Box<String>()
        let planned = Box<ToolCall>()
        let shown = Box<Int>()
        let outcomes = Box<ToolResult>()
        let lines = Box<String>()
        let board: OfferBoard

        init() {
            let (navigated, planned, shown, outcomes, lines) = (navigated, planned, shown, outcomes, lines)
            board = OfferBoard(clock: clock, places: places,
                               navigate: { place in
                                   navigated.add(place.name)
                                   return .success(["status": "navigation_started"])
                               },
                               planTrip: { call in planned.add(call); return .success(["saved": true]) },
                               show: { options in shown.add(options.count) },
                               onOutcome: { outcomes.add($0) },
                               onLine: { lines.add($0) })
        }

        func offer(_ options: [JSONValue]) async -> ToolResult {
            await OfferChoicesTool(board: board).execute(
                ToolCall(id: CallID("o1")!, name: "offer_choices", arguments: ["question": "去哪？", "options": .array(options)]))
        }

        /// Two options: 长隆 (navigate) and 清远 (plan_trip).
        func openTwo() async -> ToolResult {
            let id = await places.add(StageEOfferTests.place("p", "长隆野生动物世界", lat: 22.999, lon: 113.31), prefix: "d")
            return await offer([
                ["label": "长隆", "reason": "近", "action": ["type": "navigate_to", "place_id": .string(id)]],
                ["label": "清远", "reason": "温泉", "action": ["type": "plan_trip", "place": "清远", "days": 3]],
            ])
        }
    }

    @Test("T-031t F-09b row 11: 第二个, 清远那个, 随便, 都不要, 今天天气怎么样 against an open offer of two")
    func row11() {
        let labels = ["长隆", "清远"]
        #expect(OfferMatcher.match("第二个", labels: labels, pack: .zh) == .option(1))
        #expect(OfferMatcher.match("清远那个", labels: labels, pack: .zh) == .option(1))
        #expect(OfferMatcher.match("随便", labels: labels, pack: .zh) == .option(0))
        #expect(OfferMatcher.match("都不要", labels: labels, pack: .zh) == .declined)
        #expect(OfferMatcher.match("今天天气怎么样", labels: labels, pack: .zh) == .noMatch)
        // 「好」 picks only with one option.
        #expect(OfferMatcher.match("好", labels: labels, pack: .zh) == .noMatch)
        #expect(OfferMatcher.match("好的", labels: ["服务区"], pack: .zh) == .option(0))
        #expect(OfferMatcher.match("第三个", labels: labels, pack: .zh) == .noMatch)
        #expect(OfferMatcher.match("the second one", labels: ["Zoo", "Hot spring"], pack: .en) == .option(1))
    }

    @Test("T-031t F-09b row 11 (review): the ordinal or the label is the whole pick; 第一天去哪 and 有没有温泉 pick nothing")
    func row11WholePick() {
        let labels = ["长隆", "从化温泉"]
        #expect(OfferMatcher.match("第一天去哪", labels: labels, pack: .zh) == .noMatch)
        #expect(OfferMatcher.match("有没有温泉", labels: labels, pack: .zh) == .noMatch)
        #expect(OfferMatcher.match("第二个有停车场吗", labels: labels, pack: .zh) == .noMatch)
        #expect(OfferMatcher.match("第1个", labels: labels, pack: .zh) == .option(0))
        #expect(OfferMatcher.match("就第一个吧", labels: labels, pack: .zh) == .option(0))
        #expect(OfferMatcher.match("温泉那个", labels: labels, pack: .zh) == .option(1))
        #expect(OfferMatcher.match("去从化温泉吧", labels: labels, pack: .zh) == .option(1))
        #expect(OfferMatcher.match("古龙峡", labels: ["清远古龙峡", "长隆"], pack: .zh) == .option(0))
        // A part two labels share is no pick.
        #expect(OfferMatcher.match("温泉", labels: ["从化温泉", "清远温泉"], pack: .zh) == .noMatch)
        #expect(OfferMatcher.match("is the first day free", labels: ["Zoo", "Hot spring"], pack: .en) == .noMatch)
    }

    @Test("T-031t F-09b row 13 (review): the board's own timer closes the offer at 120 s without a driver turn")
    func row13Timer() async {
        let rig = Rig()
        _ = await rig.openTwo()
        for _ in 0..<200 where rig.clock.pendingSleepers == 0 { await Task.yield() }
        #expect(rig.clock.pendingSleepers == 1)
        rig.clock.advance(by: .seconds(120))
        for _ in 0..<500 where rig.outcomes.values.isEmpty || rig.shown.values.last != 0 { await Task.yield() }
        #expect(rig.outcomes.values.count == 1 && rig.outcomes.values.first?.data["facts"]?["offer"] == "timeout")
        #expect(rig.shown.values.last == 0 && rig.lines.values.contains("offer timeout"))
        #expect(await !rig.board.isOpen)
    }

    @Test("T-031t F-09b §14E item 1 (review): a plan_trip option needs days")
    func planTripNeedsDays() {
        let noDays: JSONValue = ["question": "q", "options": [["label": "清远", "action": ["type": "plan_trip", "place": "清远"]]]]
        #expect(ToolCatalog.validate(ToolCall(id: CallID("v")!, name: "offer_choices", arguments: noDays)) == .invalidFields)
        #expect(OfferAction(["type": "plan_trip", "place": "清远"]) == nil)
        #expect(OfferAction(["type": "plan_trip", "place": "清远", "days": 3]) == .planTrip(place: "清远", days: 3))
        for pack in [LanguagePack.zh, .en] {
            let d = ToolCatalog.declarations(webSearch: false, pack: pack).first { $0.name == "offer_choices" }?.description ?? ""
            #expect(d.contains("days"))
        }
    }

    @Test("T-031t F-09b row 11: no match leaves the offer open and the turn goes to her; a decline closes it")
    func row11Board() async {
        let rig = Rig()
        let opened = await rig.openTwo()
        #expect(opened.ok && opened.data["facts"]?["offer"] == "open" && opened.data["may"] == ["wait_for_pick"])
        #expect(await rig.board.driverTurn("今天天气怎么样") == .noMatch)
        #expect(await rig.board.isOpen)
        guard case .answered(let r) = await rig.board.driverTurn("都不要") else { Issue.record("not answered"); return }
        #expect(r.data["facts"]?["offer"] == "declined" && r.data["facts"]?["round"] == 1)
        #expect(await !rig.board.isOpen)
        #expect(await rig.board.driverTurn("第一个") == .notOpen)
        #expect(rig.lines.values.contains("offer opened n=2") && rig.lines.values.contains("offer declined round=1"))
    }

    @Test("T-031t F-09b row 12: offer open; a direct navigate_to or plan_trip is OFFER_OPEN and nothing starts")
    func row12() async {
        let rig = Rig()
        _ = await rig.openTwo()
        let started = Box<String>()
        struct Inner: ToolExecutor {
            let started: Box<String>
            func execute(_ call: ToolCall) async -> ToolResult { started.add(call.name); return .success() }
        }
        let held = OfferHeldExecutor(Inner(started: started), board: rig.board)
        let nav = await held.execute(ToolCall(id: CallID("n1")!, name: "navigate_to", arguments: ["destination": "长隆", "near": "here"]))
        let plan = await held.execute(ToolCall(id: CallID("n2")!, name: "plan_trip", arguments: ["change": "x"]))
        #expect(!nav.ok && nav.code == .offerOpen && nav.data["may"] == ["wait_for_pick"])
        #expect(plan.code == .offerOpen && started.values.isEmpty)
        #expect(rig.lines.values.contains("offer refused tool=navigate_to"))
        // Another tool passes.
        _ = await held.execute(ToolCall(id: CallID("n3")!, name: "query_live_info", arguments: [:]))
        #expect(started.values == ["query_live_info"])
    }

    @Test("T-031t F-09b row 13: open 121 s: timeout, cards removed, later turns no longer read")
    func row13() async {
        let rig = Rig()
        _ = await rig.openTwo()
        rig.clock.advance(by: .seconds(119))
        #expect(await rig.board.expireIfDue() == nil)
        rig.clock.advance(by: .seconds(2))
        _ = await rig.board.expireIfDue()
        for _ in 0..<50 where rig.outcomes.values.isEmpty || rig.shown.values.last != 0 { await Task.yield() }
        #expect(rig.outcomes.values.count == 1 && rig.outcomes.values.first?.data["facts"]?["offer"] == "timeout")
        #expect(rig.shown.values.last == 0 && rig.lines.values.contains("offer timeout"))
        #expect(await rig.board.driverTurn("第一个") == .notOpen)
        let note = OfferBoard.note(rig.outcomes.values[0], pack: .zh)
        #expect(note.contains("timeout") && note.contains("offer_choices"))
    }

    @Test("T-031t F-09b row 14: picking a navigate_to option starts guidance to that place; picked carries the navigation result")
    func row14() async {
        let rig = Rig()
        _ = await rig.openTwo()
        guard case .answered(let r) = await rig.board.driverTurn("第一个") else { Issue.record("not answered"); return }
        #expect(rig.navigated.values == ["长隆野生动物世界"])
        let facts = r.data["facts"]
        #expect(r.ok && facts?["offer"] == "picked" && facts?["index"] == 1 && facts?["by"] == "voice")
        #expect(facts?["action_result"]?["status"] == "navigation_started")
        #expect(rig.lines.values.contains("offer picked index=1 by=voice"))
        // A tap is the same pick: the plan_trip option runs plan_trip with the place.
        _ = await rig.openTwo()
        let tapped = await rig.board.tap(1)
        #expect(tapped?.data["facts"]?["by"] == "tap" && rig.planned.values.count == 1)
        let asked = rig.planned.values.first?.arguments["asked"]
        #expect(asked?["must"] == ["清远"] && asked?["days"] == 3)
        // No line names a place (I-8).
        #expect(!rig.lines.values.contains { HanOut.containsHan($0) })
    }

    @Test("T-031t F-09b row 15: three declined rounds: may ask_what_kind, must_not offer_again")
    func row15() async {
        let rig = Rig()
        var last: ToolResult?
        for _ in 1...3 {
            _ = await rig.openTwo()
            if case .answered(let r) = await rig.board.driverTurn("不要") { last = r }
        }
        #expect(last?.data["facts"]?["round"] == 3)
        #expect(last?.data["may"] == ["ask_what_kind"])
        guard case .array(let mustNot)? = last?.data["must_not"] else { Issue.record("no must_not"); return }
        #expect(mustNot.contains("offer_again"))
    }

    @Test("T-031t F-09b row 16: suggest_destinations days=3 interests=[亲子] from Zhuhai: at most 5 within 3 h, 亲子 first, fixture minutes")
    func row16() async {
        let fixture = ["广州长隆野生动物世界": 100, "珠海长隆海洋王国": 30, "深圳": 110, "中山": 40, "广州": 95,
                       "阳江海陵岛": 170, "清远古龙峡": 200, "香港迪士尼乐园": 120, "澳门": 20, "佛山": 90, "江门": 60]
        let times = FixedTimes(fixture)
        let lines = Box<String>()
        let suggester = DestinationSuggester(times: times, places: OfferPlaces(), here: { Self.zhuhai },
                                             district: { "440402" }, today: { 1 }, onLine: { lines.add($0) })
        let call = ToolCall(id: CallID("s1")!, name: "suggest_destinations", arguments: ["days": 3, "interests": ["亲子"]])
        let r = await suggester.execute(call)
        #expect(r.ok, "\(r)")
        guard case .array(let items)? = r.data["facts"]?["places"] else { Issue.record("no places"); return }
        #expect(!items.isEmpty && items.count <= 5)
        for item in items {
            let minutes = item["drive_minutes"]?.intValue ?? 999
            #expect(minutes <= 180)
            #expect(fixture[item["name"]?.stringValue ?? ""].map(Int64.init) == minutes)
        }
        // 亲子 first: every 亲子 place comes before any other.
        let family = items.map { item -> Bool in
            if case .array(let tags)? = item["tags"] { return tags.contains("亲子") }
            return false
        }
        #expect(family.first == true && family == family.sorted { $0 && !$1 })
        #expect(items.first?["name"] == "珠海长隆海洋王国")  // the nearest 亲子 place
        #expect(items.allSatisfy { $0["place_id"]?.stringValue?.hasPrefix("d") == true })
        #expect(lines.values == ["suggestDestinations n=\(items.count)"])
        // Cached for the district and day: no second request.
        _ = await suggester.execute(call)
        #expect(times.requests.withLock { $0 } == 1)
        // Abroad: NO_CANDIDATES, may suggest_from_knowledge.
        let abroad = DestinationSuggester(times: times, places: OfferPlaces(),
                                          here: { GeoCoordinate(latitude: 48.85, longitude: 2.35, datum: .wgs84) })
        let a = await abroad.execute(call)
        #expect(a.code == .noCandidates && a.data["may"] == ["suggest_from_knowledge"])
    }

    @Test("T-031t F-09b row 17: find_rest_stop on a highway route: the next two service areas with distance and minutes; in a city the nearest coffee shops")
    func row17() async {
        // A route north from Zhuhai, about 11 km per 0.1 degree.
        let line = (0...20).map { GeoCoordinate(latitude: 22.3 + Double($0) * 0.1, longitude: 113.5, datum: .gcj02) }
        let areas = [Self.place("s3", "C服务区", lat: 23.9, lon: 113.5), Self.place("s1", "A服务区", lat: 22.8, lon: 113.5),
                     Self.place("s2", "B服务区", lat: 23.3, lon: 113.5)]
        let places = OfferPlaces()
        let lines = Box<String>()
        let finder = RestStopFinder(search: RestSearch(corridor: areas), places: places,
                                    here: { GeoCoordinate(latitude: 22.3, longitude: 113.5, datum: .gcj02) },
                                    routeAhead: { line }, onLine: { lines.add($0) })
        let r = await finder.execute(ToolCall(id: CallID("r1")!, name: "find_rest_stop", arguments: ["kind": "any"]))
        guard case .array(let items)? = r.data["facts"]?["places"] else { Issue.record("no places \(r)"); return }
        #expect(r.data["facts"]?["source"] == "route" && items.count == 2)
        #expect(items.map { $0["name"] } == ["A服务区", "B服务区"])
        let km = items[0]["distance_km"].flatMap { if case .double(let d) = $0 { d } else { nil } } ?? 0
        #expect((54...57).contains(km) && items[0]["minutes"]?.intValue == Int64((km / 90 * 60).rounded()))
        if let id = items[0]["place_id"]?.stringValue { #expect(await places.place(id)?.name == "A服务区") }
        #expect(lines.values == ["restStop source=route n=2"])
        // In a city: the nearby search, nearest first, at most 3.
        let cafes = [Self.place("c2", "咖啡B", lat: 22.28, lon: 113.58, meters: 900), Self.place("c1", "咖啡A", lat: 22.27, lon: 113.58, meters: 300),
                     Self.place("c3", "咖啡C", lat: 22.29, lon: 113.58, meters: 1500), Self.place("c4", "咖啡D", lat: 22.3, lon: 113.58, meters: 2500)]
        let search = RestSearch(nearby: cafes)
        let city = RestStopFinder(search: search, places: places, here: { Self.zhuhai }, onLine: { lines.add($0) })
        let c = await city.execute(ToolCall(id: CallID("r2")!, name: "find_rest_stop", arguments: ["kind": "coffee"]))
        guard case .array(let near)? = c.data["facts"]?["places"] else { Issue.record("no places \(c)"); return }
        #expect(c.data["facts"]?["source"] == "nearby" && near.map { $0["name"] } == ["咖啡A", "咖啡B", "咖啡C"])
        #expect(near[0]["distance_km"] == .double(0.3) && search.asked.withLock { $0 } == ["around:咖啡"])
        #expect(lines.values.last == "restStop source=nearby n=3")
    }

    @Test("T-031t F-09b row 17 (review): a route with no service area ahead falls back to the nearby search")
    func row17Fallback() async {
        let line = (0...5).map { GeoCoordinate(latitude: 22.3 + Double($0) * 0.1, longitude: 113.5, datum: .gcj02) }
        let lines = Box<String>()
        let search = RestSearch(corridor: [], nearby: [Self.place("c1", "休息A", lat: 22.31, lon: 113.5, meters: 400)])
        let finder = RestStopFinder(search: search, places: OfferPlaces(), here: { GeoCoordinate(latitude: 22.3, longitude: 113.5, datum: .gcj02) },
                                    routeAhead: { line }, onLine: { lines.add($0) })
        let r = await finder.execute(ToolCall(id: CallID("r3")!, name: "find_rest_stop", arguments: ["kind": "any"]))
        #expect(r.ok && r.data["facts"]?["source"] == "nearby", "\(r)")
        #expect(lines.values == ["restStop source=route n=0", "restStop source=nearby n=1"])
    }

    @Test("T-031t F-09b row 18: plan_trip with no place in the request is DESTINATION_MISSING; a named place passes this check")
    func row18() {
        let none = TripAsked(["text": "想带家人玩三天", "must": [], "days": 3, "city": "没说", "when": "没说", "events": []])!
        #expect(TripPlanner.placeMissing(none))
        let r = TripPlanner.destinationMissing()
        #expect(!r.ok && r.code == .destinationMissing && r.data["may"] == ["suggest_destinations", "offer_choices"])
        let named = TripAsked(["text": "广东三天", "must": [], "days": 3, "city": "广东", "when": "没说", "events": []])!
        #expect(!TripPlanner.placeMissing(named))
        #expect(!TripPlanner.placeMissing(TripAsked(["text": "x", "must": ["清远"], "days": 3])!))
    }

    @Test("T-031t F-09b §14E catalog: the three tools declared with stage C/D descriptions; arguments checked")
    func catalog() {
        let names = ToolCatalog.declarations.map(\.name)
        #expect(["offer_choices", "suggest_destinations", "find_rest_stop"].allSatisfy(names.contains))
        for pack in [LanguagePack.zh, .en] {
            let d = ToolCatalog.declarations(webSearch: false, pack: pack).first { $0.name == "offer_choices" }?.description ?? ""
            #expect(d.contains("navigate_to") && d.contains("plan_trip"))
        }
        let ok: JSONValue = ["question": "q", "options": [["label": "a", "action": ["type": "none"]]]]
        #expect(ToolCatalog.validate(ToolCall(id: CallID("v")!, name: "offer_choices", arguments: ok)) == nil)
        let bad: JSONValue = ["question": "q", "options": [["label": "a", "action": ["type": "navigate_to"]]]]
        #expect(ToolCatalog.validate(ToolCall(id: CallID("v")!, name: "offer_choices", arguments: bad)) == .invalidFields)
        #expect(ToolCatalog.validate(ToolCall(id: CallID("v")!, name: "suggest_destinations", arguments: ["days": 9])) == .invalidFieldValue)
        #expect(ToolCatalog.validate(ToolCall(id: CallID("v")!, name: "find_rest_stop", arguments: ["kind": "tea"])) == .invalidFieldValue)
    }
}
