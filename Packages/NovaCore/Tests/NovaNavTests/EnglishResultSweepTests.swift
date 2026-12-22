import Foundation
import Synchronization
import Testing
@testable import NovaKit
@testable import NovaNav
@testable import NovaPorts
@testable import NovaTools

/// F-27 §5 item 3 (T-096c review): each executor's success and failure paths run in English; the model-facing result
/// (`next`, `advice`, `facts`, `detail`, `options`, every other field) has no Chinese character except the texts of
/// `"han"` pack entries and the place names that came from data.
enum EnglishSweep {
    /// The result as the model reads it: a reply-shape `next` in the en pack (as `ResultLanguage` rebuilds it from the
    /// codes), then every field and the advice.
    static func modelText(_ r: ToolResult) -> String {
        func codes<T>(_ v: JSONValue?, _ make: (String) -> T?) -> [T]? {
            guard case .array(let a)? = v else { return nil }
            let c = a.compactMap { $0.stringValue.flatMap(make) }
            return c.count == a.count ? c : nil
        }
        var data = r.data
        if let next = data["next"]?.stringValue, let may = codes(data["may"], ReplyMay.init(rawValue:)),
           let mustNot = codes(data["must_not"], ReplyMustNot.init(rawValue:)),
           next == ToolReply.next(may: may, mustNot: mustNot, pack: .zh) {
            data["next"] = .string(ToolReply.next(may: may, mustNot: mustNot, pack: .en))
        }
        return TripPlanJSON.text(.object(data)) + "\n" + (r.advice ?? "")
    }

    /// The model text with `names` (data) and the en pack's `"han"` texts taken out.
    static func leftover(_ text: String, names: [String] = []) -> String {
        let en = LanguagePack.en
        var s = text
        for n in names.sorted(by: { $0.count > $1.count }) where !n.isEmpty { s = s.replacingOccurrences(of: n, with: "") }
        for id in en.hanIDs { if let t = en.rawText(id) { s = s.replacingOccurrences(of: t, with: "") } }
        return s
    }

    static func check(_ r: ToolResult, names: [String] = [], _ label: String, sourceLocation: SourceLocation = #_sourceLocation) {
        let left = leftover(modelText(r), names: names)
        #expect(!HanOut.containsHan(left), "\(label): \(left)", sourceLocation: sourceLocation)
    }

    static func check(_ text: String, _ label: String, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(!HanOut.containsHan(leftover(text)), "\(label): \(text)", sourceLocation: sourceLocation)
    }

    static func call(_ name: String, _ args: JSONValue) -> ToolCall {
        ToolCall(id: CallID("en1")!, name: name, arguments: args, language: .en)
    }
}

private let resort = Place(id: "R1", name: "Lotus Resort", address: "1 Lake Road",
                           coordinate: GeoCoordinate(latitude: 23.62, longitude: 113.58, datum: .gcj02), distanceMeters: nil,
                           city: "Guangzhou", district: "Huadu")
private let park = Place(id: "P1", name: "Lotus Park", address: "2 Lake Road",
                         coordinate: GeoCoordinate(latitude: 23.1, longitude: 113.58, datum: .gcj02), distanceMeters: nil,
                         city: "Guangzhou", district: "Yuexiu")

private struct Surfaces: AppSurfacePort {
    let opens: Bool
    func show(_ surface: AppSurface) async -> AppSurface? { opens ? surface : nil }
}

private final class StillCamera: CameraFrameSource {
    func captureStill() async throws -> JPEGImage { JPEGImage(data: [0xFF, 0xD8]) }
    func select(_ lens: CameraLens) async throws {}
}

private struct Vision: VisionPort {
    let answer: VisionAnswer
    func ask(_ question: String, image: JPEGImage) async -> VisionAnswer { answer }
}

private struct NoEvents: EventWebSearcher, EventExtractor {
    struct Down: Error {}
    func search(_ query: String, timeout: NovaDuration) async throws -> EventSearchAnswer { throw Down() }
    func extract(system: String, user: String, timeout: NovaDuration) async throws -> EventModelReply { throw Down() }
}

@Suite("T-096c F-27 §5 item 3 English sweep of executor results")
struct EnglishResultSweepTests {
    @Test("T-096c F-27 §5 item 3: show_on_map shown, unsure, not shown and failed lookups in English")
    func showOnMap() async {
        func tool(_ search: CitySearch, shown: Bool = true) -> ShowOnMapTool {
            ShowOnMapTool(onScreen: { [] }, search: search, cityCode: { "440100" },
                          car: { GeoCoordinate(latitude: 22.27, longitude: 113.58, datum: .gcj02) },
                          pin: { _ in shown }, clock: ManualClock())
        }
        let call = EnglishSweep.call("show_on_map", ["name": "Lotus Resort", "city": "Guangzhou"])
        let ok = await tool(CitySearch(local: [resort])).execute(call)
        #expect(ok.ok && ok.data["next"] == .string(LanguagePack.en.result.showOnMapShownNext))
        EnglishSweep.check(ok, "show_on_map ok")
        let unsure = await tool(CitySearch(local: [park])).execute(call)
        #expect(unsure.code == .placeUnsure && unsure.data["next"] == .string(LanguagePack.en.result.showOnMapUnsureNext))
        EnglishSweep.check(unsure, "show_on_map unsure")
        EnglishSweep.check(await tool(CitySearch(local: [resort]), shown: false).execute(call), "show_on_map not shown")
        EnglishSweep.check(await tool(CitySearch(error: .quota)).execute(call), "show_on_map quota")
        EnglishSweep.check(await tool(CitySearch()).execute(EnglishSweep.call("show_on_map", ["name": ""])), "show_on_map no name")
    }

    @Test("T-096c F-27 §5 item 3: show_place shown, unsure, not shown and failed lookups in English")
    func showPlace() async {
        func tool(_ search: CitySearch, shown: Bool = true) -> ShowPlaceTool {
            ShowPlaceTool(onScreen: { [] }, search: search, cityCode: { "440100" },
                          present: { _ in ShowPlaceTool.Shown(shown: shown, intro: "A lakeside resort", address: nil) },
                          clock: ManualClock())
        }
        let call = EnglishSweep.call("show_place", ["name": "Lotus Resort", "city": "Guangzhou"])
        EnglishSweep.check(await tool(CitySearch(local: [resort])).execute(call), "show_place ok")
        let unsure = await tool(CitySearch(local: [park])).execute(call)
        #expect(unsure.data["next"] == .string(LanguagePack.en.result.showPlaceUnsureNext))
        EnglishSweep.check(unsure, "show_place unsure")
        EnglishSweep.check(await tool(CitySearch(local: [resort]), shown: false).execute(call), "show_place not shown")
        EnglishSweep.check(await tool(CitySearch(error: .timeout)).execute(call), "show_place timeout")
    }

    @Test("T-096c F-27 §5 item 3: navigate_to near here: searched_around in English (no fix)")
    func nearHere() async {
        let nav = NavigationController(search: CitySearch(), engine: ScriptedNaviEngine(routes: [route(1, meters: 5_000, seconds: 600)]),
                                       location: NoLocation(), clock: ManualClock(), language: .en)
        await nav.start()
        let r = await nav.execute(EnglishSweep.call("navigate_to", ["destination": "coffee", "near": "here"]))
        #expect(r.data["facts"]?["searched_around"] == .string(LanguagePack.en.fact.searchedAroundNoFix), "\(r)")
        EnglishSweep.check(r, "navigate_to near here")
        let en = LanguagePack.en.fact
        for label in [en.searchedAroundRoute, en.searchedAroundDemo, en.searchedAroundPhone,
                      en.searchedAroundTrip(name: en.searchedAroundSimulatedCar), en.searchedAroundTripStop(day: 2, name: "Tower")] {
            EnglishSweep.check(label, "searched_around")
        }
        EnglishSweep.check(NavigationController.mapStatusNext("closed", pack: .en), "navigation map status")
    }

    @Test("T-096c F-27 §5 item 3: open_app, web_search refusals, vehicle blocks, previews, camera failures, repeated plans, clarify options in English")
    func tools() async {
        for opens in [true, false] {
            for app in ["maps", "settings"] {
                let r = await OpenAppExecutor(surfaces: Surfaces(opens: opens)).execute(EnglishSweep.call("open_app", ["app": .string(app)]))
                EnglishSweep.check(r, "open_app \(app) \(opens)")
            }
        }
        for cause in ["search_key", "search_quota"] { EnglishSweep.check(WebSearchExecutor.refused(cause, pack: .en), "web_search \(cause)") }
        for rule in VehicleActionPolicy.Rule.allCases {
            EnglishSweep.check(VehicleArgs.blocked("set_window", rule.rawValue, pack: .en).result, "vehicle \(rule)")
        }
        for f: PreviewFailure? in [.parse, .engine, .downloadTimeout, nil] {
            EnglishSweep.check(ToolResult.failure(.notPlaying, advice: PreviewAdvice.text(for: f, pack: .en)), "preview \(String(describing: f))")
        }
        for answer: VisionAnswer in [.busy, .failed, .notConfigured, .authFailed, .answer("A white car.")] {
            let r = await CameraQuestionHandler(camera: StillCamera(), vision: Vision(answer: answer), clock: ManualClock(), pack: .en)
                .execute(EnglishSweep.call("look_camera", ["question": "What is ahead?"]))
            EnglishSweep.check(r, "camera \(answer)")
        }
        let refused = ToolResult(ok: false, code: .planCheck, data: ["facts": ["problems": ["Day 1 is empty"]]], advice: nil)
        EnglishSweep.check(ToolDispatcher.repeated(refused, pack: .en), "repeated set_trip_plan")
        var context = DriverContext()
        context.record(EnglishSweep.call("control_seat", ["action": "adjust_height"]), ok: true, at: NovaInstant.zero)
        context.record(EnglishSweep.call("control_climate", ["action": "adjust_temperature"]), ok: true, at: NovaInstant.zero + .seconds(1))
        let options = context.clarify("a bit lower", at: NovaInstant.zero + .seconds(2), pack: .en)
        #expect(options == ["temperature", "seat"])
        #expect(context.clarify("再低一点", at: NovaInstant.zero + .seconds(2), pack: .zh) == ["温度", "座椅"])
    }

    @Test("T-096c F-27 §5 item 3: find_events failed, searched and stored results in English")
    func findEvents() async {
        let noon = Date(timeIntervalSince1970: 1_795_492_800)  // 2026-11-24T04:00:00Z
        let store = EventStore(storage: MemoryEventStorage(), now: { noon }, zone: { TimeZone(identifier: "Asia/Shanghai")! })
        let finder = EventFinder(store: store, work: nil) { _ in
            EventSearchRun(searcher: NoEvents(), extractor: NoEvents(), clock: ManualClock(), now: { noon })
        }
        let failed = await FindEventsExecutor(finder: finder, pack: .en)
            .execute(EnglishSweep.call("find_events", ["cities": ["Macau"], "from": "2026-11-25", "to": "2026-11-29"]))
        #expect(!failed.ok && failed.data["next"] == .string(LanguagePack.en.result.eventsFailedNext), "\(failed)")
        EnglishSweep.check(failed, "find_events failed")
        let listed = await FindEventsExecutor.data([], dropped: 0, source: "search",
                                                   next: LanguagePack.en.result.eventsSearchNext + FindEventsExecutor.unsureNote(2, pack: .en),
                                                   ids: finder.ids, pack: .en)
        EnglishSweep.check(.success(listed), "find_events searched")
        // T-096c fix: an event with facts, a start time, ticket notes and no picture; only the source's names stay Chinese.
        let event = EventEntry(name: "2026横琴马拉松", start: "2026-12-27", end: "2026-12-27", datesText: "12月27日",
                               venue: "横琴口岸广场", city: "横琴", sourceURL: "https://e.example/2", sourceSite: "e.example",
                               fetchedAt: noon, venueVia: "source", datesVia: "source", time: "07:30",
                               ticket: [EventTicket.free, EventTicket.booking, EventTicket.registrationUntil(month: 12, day: 1)])
        let withFacts = await FindEventsExecutor.data([event], dropped: 0, source: "search", next: LanguagePack.en.result.eventsSearchNext,
                                                      ids: finder.ids, pack: .en)
        EnglishSweep.check(.success(withFacts), names: ["2026横琴马拉松", "横琴口岸广场", "横琴"], "find_events item with facts")
        let facts = event.factsText(pack: .en)
        #expect(facts.contains("Tickets: free, booking needed, registration until 12/1") && facts.contains("Starts: 07:30"), "\(facts)")
        #expect(event.json(pack: .en)["image"] == .string(LanguagePack.en.result.eventFactsNoPicture))
        // Chinese unchanged; an older store's Chinese ticket words read back as codes.
        #expect(event.factsText(pack: .zh) == "场馆：横琴口岸广场；日期：2026-12-27–2026-12-27；开始：07:30；门票：免费，需预约，报名截止12月1日")
        #expect(["免费", "报名截止12月1日", "售罄"].map(EventTicket.code(stored:))
                == [EventTicket.free, EventTicket.registrationUntil(month: 12, day: 1), EventTicket.soldOut])
        EnglishSweep.check(FindEventsExecutor.storeNext(minutes: 10, pack: .en), "find_events store")
        // Chinese unchanged.
        #expect(FindEventsExecutor.storeNext(minutes: 10, pack: .zh) == "这是10分钟前查到的，" + LanguagePack.zh.result.eventsSearchNext)
    }

    @Test("T-096c F-27 §5 item 3: trip planner texts built in English: failed, not placed, venues, closed event, map status, stay times, day labels")
    func tripTexts() {
        EnglishSweep.check(TripPlanner.plannerFailed(pack: .en), "planner failed")
        EnglishSweep.check(TripPlanner.notPlacedNext(["not_found", "map_limit", "search_slow"], pack: .en), "not placed")
        EnglishSweep.check(TripPlannerShape.venueMissingNext(name: "Expo", venues: [("e1", "Hall A"), ("e2", "Hall B")], pack: .en), "venues")
        EnglishSweep.check(TripPlannerShape.eventClosedNext(name: "Expo", open: "2026-12-01～2026-12-03", trip: "2026-11-25～2026-11-26",
                                                           pack: .en), "closed event")
        EnglishSweep.check(TripPlannerShape.mapStatusNext(["closed", "moved"], pack: .en), "map status")
        EnglishSweep.check(TripPlannerShape.eventNote("Expo", pack: .en), "event note")
        #expect(TripPlanJSON.stayTime(45, pack: .en) == "45 min" && TripPlanJSON.stayTime(150, pack: .en) == "2.5 h")
        #expect(TripPlanJSON.stayTime(45, pack: .zh) == "45分钟" && TripPlanJSON.stayTime(480, pack: .zh) == "8小时")
        let wed = EventDay("2026-11-25")!
        #expect(TripDayLabel.weekday(wed) == "周三" && LanguagePack.en.format.weekdaysShort[TripDayLabel.weekdayIndex(wed)] == "Wed")
        #expect(LanguagePack.zh.result.planTextDayDate(n: 1, weekday: "周三", month: 11, day: 25) == "第1天 · 11月25日 周三")
        // Chinese unchanged.
        #expect(TripPlanner.notPlacedNext(["not_found"], pack: .zh) == "not_placed 里的地方，reason=not_found 的：地图没找到这些地方。原因只照 reason 说，不要说别的原因。")
        #expect(TripPlannerShape.mapStatusNext(["暂停开放", "已迁址"], pack: .zh) == "map_status 里的地点照样安排；跟司机提一句「高德上标着暂停开放、已迁址，出发前确认一下」，不要说去不了。")
    }

    @Test("T-096f F-27 §5 item 3: plan_trip days missing and days changed through TripPlanner in English: no Han in next or facts")
    func plannerDays() async {
        let table: [String: [Place]] = ["Lotus Park": [mapPlace("Lotus Park", 22.27, city: "Zhuhai", adcode: "440402")]]
        func days(_ n: Int) -> ScriptPlanner.Answer {
            plannerAnswer((0..<n).map { _ in [["name": "Lotus Park", "city": "Zhuhai", "minutes": 60]] })
        }
        let missing = await LookupRig([days(2)], search: AmapLookupSearch(table), language: .en)
        let r1 = await missing.run(ToolCall(id: CallID("p")!, name: "plan_trip", arguments: ["asked": [
            "text": "a trip to Zhuhai", "when": "not said", "days": 0, "events": [], "city": "Zhuhai"]], language: .en))
        #expect(!r1.ok && r1.data["field"]?.stringValue == "asked.days", "\(r1)")
        EnglishSweep.check(r1, names: ["Lotus Park", "Zhuhai"], "plan_trip days missing")
        let changed = await LookupRig([days(2), days(2), days(3), days(3), days(3)], search: AmapLookupSearch(table), language: .en)
        _ = await changed.run(planCall("two days in Zhuhai", days: 2, city: "Zhuhai"))
        let r2 = await changed.run(ToolCall(id: CallID("c")!, name: "plan_trip", arguments: [
            "change": "add a museum", "asked": ["text": "add a museum", "when": "not said", "days": 0, "events": [], "city": "not said"],
        ], language: .en))
        #expect(!r2.ok && r2.code == .daysChanged, "\(r2)")
        EnglishSweep.check(r2, names: ["Lotus Park", "Zhuhai"], "plan_trip days changed")
    }

    @Test("T-096f F-27 §5 item 3: set_trip_plan plan-check problems and the review's asked line in English")
    func planProblems() {
        typealias W = TripPlanner.WrittenStop
        let bad: [[W]] = [[W(id: "nope"), W(id: "a", role: .start)], [W(name: "Inn", role: .hotel), W(name: "Spa", role: .hotel), W(role: .hotel, near: "Lotus Park")]]
        let problems = TripPlanner.planProblems(bad, old: TripPlan(), pack: .en)
        #expect(!problems.isEmpty)
        for p in problems { EnglishSweep.check(p.replacingOccurrences(of: "Lotus Park", with: ""), "plan check") }
        EnglishSweep.check(TripPlanner.planProblems(Array(repeating: [], count: TripPlan.maxDays + 1), old: TripPlan(), pack: .en).joined(), "days range")
        EnglishSweep.check(LanguagePack.en.result.tripProblemAskedMissing, "asked missing")
        EnglishSweep.check(TripPlannerShape.daysChangedNext(3, pack: .en) + TripPlannerShape.daysMissingNext(.en), "days next")
        let event = TripEvent(title: "Lotus Fair", start: "2026-12-01", end: "2026-12-02", datesFound: true, linked: true)
        EnglishSweep.check((TripPlannerShape.eventFact(event, date: EventDay("2026-12-05"), pack: .en) ?? "")
            + (TripPlannerShape.eventFact(TripEvent(title: "Lotus Fair", start: "", end: ""), date: nil, pack: .en) ?? ""), "event facts")
        EnglishSweep.check((TripPlannerShape.startFact(title: "Lotus Fair", time: "09:00", before: [(600, 30, "Zhuhai")], legIn: nil,
                                                       city: "Zhuhai", pack: .en) ?? "")
            + (TripPlannerShape.startFact(title: "Lotus Fair", time: "09:00", before: [(600, 30, "Zhuhai")], legIn: 30,
                                          city: "Zhuhai", pack: .en) ?? ""), "event start facts")
    }

    @Test("T-096f F-27 §4 item 3: driver words: English mode still understands Chinese words (alsoUnderstands)")
    func understood() {
        #expect(LanguagePack.en.understood { $0.place.homeTerms }.contains("回家"))
        #expect(LanguagePack.en.understood { $0.place.homeTerms }.first == "go home")
        #expect(PlaceSlot.slot(for: "导航回家") == .home && PlaceSlot.slot(for: "take me home") == .home)
        #expect(LanguagePack.source.china == LanguagePack.zh.source.china)
    }
}

