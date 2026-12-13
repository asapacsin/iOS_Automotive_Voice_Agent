import Foundation
import Testing
@testable import NovaKit
@testable import NovaNav
@testable import NovaPorts
@testable import NovaTools

/// F-15b §76 (T-040zzc): the number of days is input, never the planner's choice; every `plan_trip` field is filled or
/// marked not said; one id per venue, one entry per event.

private let table: [String: [Place]] = [
    "珠海渔女": [mapPlace("珠海渔女", 22.27, city: "珠海市", adcode: "440402")],
    "情侣路": [mapPlace("情侣路", 22.26, city: "珠海市", adcode: "440402")],
    "圆明新园": [mapPlace("圆明新园", 22.25, city: "珠海市", adcode: "440402")],
]

private func days(_ n: Int) -> ScriptPlanner.Answer {
    let names = ["珠海渔女", "情侣路", "圆明新园"]
    return plannerAnswer((0..<n).map { [["name": .string(names[$0 % 3]), "city": "珠海", "minutes": 60]] })
}

private func change(_ text: String, days: Int = 0) -> ToolCall {
    ToolCall(id: CallID("chg")!, name: "plan_trip", arguments: [
        "change": .string(text),
        "asked": ["text": .string(text), "when": "没说", "days": .int(Int64(days)), "events": [], "city": "没说"],
    ])
}

/// A rig with a saved 2-day plan, then `answers` for the next call.
private func rig(_ answers: [ScriptPlanner.Answer]) async -> LookupRig {
    let r = await LookupRig([days(2), days(2)] + answers, search: AmapLookupSearch(table))
    let made = await r.run(planCall("珠海两天", days: 2))
    let count = await r.planner.currentPlan.dayCount
    #expect(made.ok && count == 2, "\(made)")
    return r
}

@Suite("T-040zzc F-15b §76 the number of days is input; code rejects another count")
struct TripDaysTests {
    @Test("T-040zzc F-15b §76 row 387: change with days 0 on a 2-day plan; 3 days in round 1, 2 in round 2: round 2 is told 「天数要2天，你写了3天」; the 2-day plan saved; record lines")
    func row387() async {
        let r = await rig([days(3), days(2)])
        let result = await r.run(change("第二天加一下珠海的景点"))
        #expect(result.ok, "\(result)")
        #expect(await r.planner.currentPlan.dayCount == 2)
        let round2 = r.model.calls.withLock { $0.last?.last?.content ?? "" }
        #expect(round2 == "天数要2天，你写了3天", "\(round2)")
        #expect(r.line("trip days ").last == "trip days want=2 from=plan")
        #expect(r.line("trip planner days ") == ["trip planner days want=2 got=3 round=1"])
    }

    @Test("T-040zzc F-15b §76 row 388: 3 days in every round: nothing saved, the 2-day plan unchanged, DAYS_CHANGED with item 3's next")
    func row388() async {
        let r = await rig([days(3), days(3), days(3)])
        let before = await r.planner.currentPlan
        let result = await r.run(change("在行程中加入博览会"))
        #expect(!result.ok && result.code == .daysChanged && result.data["saved"] == false, "\(result)")
        #expect(result.data["next"]?.stringValue == "行程没改成：规划助手排不进2天。跟司机说原来的行程没变，问他去掉哪些地方或要不要改天数。")
        #expect(await r.planner.currentPlan.days == before.days)
        #expect(r.line("trip planner days ").count == 3)
    }

    @Test("T-040zzc F-15b §76 row 389: a change with days 3: N = 3; a 3-day answer saved")
    func row389() async {
        let r = await rig([days(3), days(3)])
        let result = await r.run(change("改成三天", days: 3))
        #expect(result.ok, "\(result)")
        #expect(await r.planner.currentPlan.dayCount == 3)
        #expect(r.line("trip days ").last == "trip days want=3 from=asked")
        #expect(r.line("trip planner days ").isEmpty)
    }

    @Test("T-040zzc F-15b §76 row 390: new plan days 2: the first message ends with item 2's line; the counts message has its sentence; the system text says 天数照给你的写")
    func row390() async {
        let r = await LookupRig([days(2), days(2)], search: AmapLookupSearch(table))
        #expect(await r.run(planCall("珠海两天", days: 2)).ok)
        let calls = r.model.calls.withLock { $0 }
        #expect(calls[0][0].content.hasSuffix("\n天数：2天（司机定的，不能加减天；排不下就去掉或缩短景点，在 note 里说）"), "\(calls[0][0].content)")
        let counts = calls[1].last?.content ?? ""
        #expect(counts.hasSuffix("天数必须是2天；超出预算就去掉或缩短景点，不能加天。\n" + TripPlannerShape.countsClose(.zh)), "\(counts)")
        #expect(TripPlannerShape.system(.zh).contains("天数照给你的写，不能加减天。") && !TripPlannerShape.system(.zh).contains("天数按司机说的"))
        #expect(r.line("trip days ") == ["trip days want=2 from=asked"])
    }

    @Test("T-040zzc F-15b §76 row 391: a new plan with days 0: INVALID_ARGUMENT asked.days, no planner call")
    func row391() async {
        let r = await LookupRig([days(2)], search: AmapLookupSearch(table))
        let result = await r.run(ToolCall(id: CallID("p")!, name: "plan_trip", arguments: ["asked": [
            "text": "去珠海玩", "when": "没说", "days": 0, "events": [], "city": "珠海"]]))
        #expect(!result.ok && result.code == .invalidArgument && result.data["field"]?.stringValue == "asked.days", "\(result)")
        #expect(result.data["next"]?.stringValue == "司机没说玩几天，先问他。")
        #expect(r.model.count == 0)
    }

    @Test("T-040zzc F-15b §76 row 392: plan_trip's asked requires text, when, days, events, city; days minimum 0; item 4's line; 没说 and 0 read as not said")
    func row392() {
        #expect(ToolCatalog.tripAsked["required"] == ["text", "when", "days", "events", "city"])
        #expect(ToolCatalog.tripAsked["properties"]?["days"]?["minimum"] == 0)
        let line = "asked 每一项都要填，新行程和改行程都一样：when 照司机说过的日期原话写（比如「下个星期周末」「这周六」），司机没说过日期写「没说」；days 填司机说的天数，没说填 0（改行程时 0 表示天数不变）；events 填 find_events 的 id，没有活动填 []；city 填城市，没说写「没说」。"
        // F-09b §14 item 3 (T-031s): rewritten as purpose / when / parameters / result; the rule stays. _ = line
        let d = LanguagePack.zh.tool.planTripDescription
        for w in ["days 天数（没说填 0，改行程时 0 表示不变）", "city 城市（没说写「没说」）", "when 照司机说过的日期原话写（没说写「没说」）", "asked 每一项都要填"] { #expect(d.contains(w), "\(w)") }
        #expect(!LanguagePack.zh.tool.planTripDescription.contains("没说就不写"))
        let a = TripAsked(["text": "x", "when": "没说", "days": 0, "events": [], "city": "没说"])
        #expect(a?.when == nil && a?.days == nil && a?.city == nil && a?.events == [])
    }

    @Test("T-040zzc F-15b §76 row 394: three entries of one event (same dates, the two venues in any order) are one; find_events lists it once with two venue ids")
    func row394() async {
        let zone = TimeZone(identifier: "Asia/Shanghai")!
        let now = Date(timeIntervalSince1970: 1_795_752_000)
        // F-15b §77: the venues are the source's list (no code splitting); the same set in any order is one event.
        func e(_ name: String, _ venue: String) -> EventEntry {
            EventEntry(name: name, start: "2026-12-03", end: "2026-12-05", datesText: "", venue: venue, city: "珠海",
                       sourceURL: "https://example.org/" + name, sourceSite: "example.org", fetchedAt: now,
                       venueVia: "search", datesVia: "page", venues: sourceVenues(venue))
        }
        let base = "2026全球智能制造与电子产品博览会"
        let store = EventStore(storage: MemoryEventStorage(), now: { now }, zone: { zone })
        await store.record([e(base + " (AIE Expo 2026)", "澳门威尼斯人金光会展中心；珠海国际会展中心"),
                            e(base + "（AIE电子展）", "珠海国际会展中心；澳门威尼斯人金光会展中心"),
                            e(base + "（AIE）", "珠海国际会展中心；澳门威尼斯人金光会展中心")],
                           searched: EventSearchRun.defaultKinds.map { SearchedPair(city: "珠海", kind: $0, kept: 3) },
                           from: "2026-11-27", to: "2026-12-27")
        let all = await store.all
        #expect(all.count == 1)
        // Review fix: the others' names and sources merged into the kept entry; a name search finds it by any name.
        #expect(all.first?.otherNames.count == 2 && all.first?.otherSources.count == 2, "\(all)")
        #expect(EventFinder.names(all, "AIE电子展"))
        // The same event in another city is its own entry (a city's events are never lost to another's).
        await store.record([EventEntry(name: base + "（AIE）", start: "2026-12-03", end: "2026-12-05", datesText: "",
                                       venue: "珠海国际会展中心；澳门威尼斯人金光会展中心", city: "澳门",
                                       sourceURL: "https://example.org/mo", sourceSite: "example.org", fetchedAt: now,
                                       venueVia: "search", datesVia: "page",
                                       venues: sourceVenues("珠海国际会展中心；澳门威尼斯人金光会展中心"))],
                           searched: [], from: "2026-11-27", to: "2026-12-27")
        #expect(await store.events(cities: ["澳门"], from: "2026-11-27", to: "2026-12-27").count == 1)
        #expect(await store.events(cities: ["珠海"], from: "2026-11-27", to: "2026-12-27").count == 1)
        let finder = EventFinder(store: store, work: nil) { _ in fatalError("no search") }
        let r = await FindEventsExecutor(finder: finder, pack: .zh).execute(ToolCall(id: CallID("f")!, name: "find_events",
            arguments: ["cities": ["珠海"], "from": "2026-11-27", "to": "2026-12-10"]))
        guard case .array(let items)? = r.data["events"] else { Issue.record("\(r)"); return }
        var ids: [String] = []
        if case .array(let vs)? = items.first?["venues"] { ids = vs.compactMap { $0["id"]?.stringValue } }
        #expect(items.count == 1 && ids == ["e1a", "e1b"], "\(items)")
    }
}
