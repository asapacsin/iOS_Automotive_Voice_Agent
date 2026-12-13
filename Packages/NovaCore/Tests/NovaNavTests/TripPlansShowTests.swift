import Foundation
import Testing
@testable import NovaKit
@testable import NovaNav
@testable import NovaPorts
@testable import NovaTools

/// F-15b §72 items 1, 2, 4 (T-040zy): `trip_plans` action `show` shows the current plan.

private let zhuhai: [String: [Place]] = [
    "珠海渔女": [mapPlace("珠海渔女", 22.27, city: "珠海市")],
    "情侣路": [mapPlace("情侣路", 22.26, city: "珠海市")],
    "圆明新园": [mapPlace("圆明新园", 22.24, city: "珠海市")],
]
private let show = ToolCall(id: CallID("show")!, name: "trip_plans", arguments: ["action": "show"])

private func twoDayRig() async -> LookupRig {
    let day1: [JSONValue] = [["name": "珠海渔女", "city": "珠海", "minutes": 60], ["name": "情侣路", "city": "珠海", "minutes": 60]]
    let day2: [JSONValue] = [["name": "圆明新园", "city": "珠海", "minutes": 90]]
    let rig = await LookupRig([plannerAnswer([day1, day2]), plannerAnswer([day1, day2])], search: AmapLookupSearch(zhuhai))
    _ = await rig.run(planCall("珠海两天", days: 2))
    return rig
}

@Suite("T-040zy F-15b §72 trip_plans action show")
struct TripPlansShowTests {
    @Test("T-040zy F-15b §72 row 346: a 2-day plan, cards hidden; show: cards shown on day 1; ok, shown, days 2, the plan; trip plan action=show ok=yes")
    func row346() async {
        let rig = await twoDayRig()
        #expect(await rig.planner.currentPlan.dayCount == 2)
        // Review of T-040zy: the screen was on day 2 when the cards were hidden; show returns to day 1.
        _ = await rig.planner.tap(.day(2), moving: false)
        #expect(await rig.planner.currentPlan.currentDay == 2)
        #expect(await rig.planner.hideCards())
        let asked = rig.search.asked.count
        let calls = rig.model.count
        let r = await rig.run(show)
        #expect(r.ok, "\(r)")
        #expect(await !rig.planner.cardsHidden)
        #expect(await rig.planner.currentPlan.currentDay == 1)
        #expect(r.data["shown"] == .bool(true) && r.data["days"] == .int(2) && r.data["working"] == .bool(false))
        #expect(r.data["plan"] != nil)
        #expect(rig.line("trip plan action=show ok=yes days=2 stops=3 working=no").count == 1, "\(rig.lines.withLock { $0 })")
        #expect(rig.line("trip day-view day=1").count >= 1)
        // §72 item 1: no lookups, no model call.
        #expect(rig.search.asked.count == asked && rig.model.count == calls)
        // A `name` is ignored; any other field is refused.
        #expect(ToolCatalog.validate(ToolCall(id: CallID("s2")!, name: "trip_plans", arguments: ["action": "show", "name": "x"])) == nil)
        #expect(ToolCatalog.validate(ToolCall(id: CallID("s3")!, name: "trip_plans", arguments: ["action": "show", "new_name": "x"])) == .invalidFields)
        // Review of T-040zy: the name check never runs for show (a long or non-text name is ignored too).
        #expect(ToolCatalog.validate(ToolCall(id: CallID("s4")!, name: "trip_plans",
                                              arguments: ["action": "show", "name": .string(String(repeating: "行", count: 30))])) == nil)
        #expect(ToolCatalog.validate(ToolCall(id: CallID("s5")!, name: "trip_plans", arguments: ["action": "show", "name": 3])) == nil)
        #expect(ToolCatalog.validate(ToolCall(id: CallID("s6")!, name: "trip_plans", arguments: ["action": "show", "name": ""])) == nil)
    }

    @Test("T-040zy F-15b §72 row 347: no current plan; show: NO_TRIP_LIST, nothing opens")
    func row347() async {
        let rig = await LookupRig([], search: AmapLookupSearch([:]))
        let r = await rig.run(show)
        #expect(!r.ok && r.code == .noTripList)
        #expect(rig.line("trip plan action=show ok=no days=").count == 1)
        #expect(rig.line("trip day-view").isEmpty && rig.line("trip cards hidden=no").isEmpty)
    }

    @Test("T-040zy F-15b §72 row 348: plan_trip running; show: the screen opens on the working state; working: true")
    func row348() async throws {
        let rig = await LookupRig([.hang], search: AmapLookupSearch(zhuhai))
        let running = Task { await rig.run(planCall("珠海两天", days: 2)) }
        for _ in 0..<200 where rig.model.count == 0 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(rig.model.count == 1)
        let r = await rig.run(show)
        #expect(r.ok && r.data["working"] == .bool(true) && r.data["shown"] == .bool(true), "\(r)")
        #expect(await !rig.planner.cardsHidden)
        #expect(rig.line("trip plan action=show ok=yes").first?.hasSuffix("working=yes") == true)
        running.cancel()
    }

    @Test("T-040zy F-15b §72 row 348 (review): a saved plan's cards closed with × while a new plan_trip runs; show opens the working state")
    func row348Hidden() async throws {
        let day1: [JSONValue] = [["name": "珠海渔女", "city": "珠海", "minutes": 60], ["name": "情侣路", "city": "珠海", "minutes": 60]]
        let rig = await LookupRig([plannerAnswer([day1]), plannerAnswer([day1]), .hang], search: AmapLookupSearch(zhuhai))
        _ = await rig.run(planCall("珠海一天", days: 1))
        let before = rig.model.count
        let running = Task { await rig.run(planCall("珠海两天", days: 2)) }
        for _ in 0..<200 where rig.model.count == before { try await Task.sleep(for: .milliseconds(10)) }
        #expect(rig.model.count == before + 1)
        #expect(await rig.planner.hideCards())
        #expect(await rig.planner.cardsHidden)
        let r = await rig.run(show)
        #expect(r.ok && r.data["working"] == .bool(true) && r.data["shown"] == .bool(true), "\(r)")
        #expect(await !rig.planner.cardsHidden)
        #expect(rig.line("trip plan action=show ok=yes").first?.hasSuffix("working=yes") == true)
        running.cancel()
    }

    @Test("T-040zy F-15b §72 row 350: catalog: action enum starts with show; description starts with item 2's line; TRIP_HIDDEN next as item 2, no show_command")
    func row350() throws {
        let spec = try #require(ToolCatalog.tripSpecs.first { $0.declaration.name == "trip_plans" })
        let actions = spec.declaration.parametersJSONSchema["properties"]?["action"]?["enum"]
        #expect(actions == .array(["show", "save", "open", "list", "delete", "rename"]))
        // F-09b §14 item 3 (T-031s): rewritten as purpose / when / parameters / result; the rule stays. 
        #expect(spec.declaration.description.contains("show（打开现在这份，不填 name）"))
        let hidden = TripPlanner.tripHiddenResult(.zh)
        #expect(hidden.data["next"] == "行程收起来了。司机要看就调用 trip_plans action=show；只说一句。")
        #expect(hidden.data["facts"]?["show_command"] == nil)
        // §51 item 2: show is not blocked while the cards are hidden.
        #expect(!TripPlanner.blockedWhileHidden(show))
    }
}

@Suite("T-095a F-26 §5 item 2 trip cards in the app language")
struct TripCardsLanguageTests {
    @Test("T-095a F-26 §5 item 2: TripScreen.of with en shows unplaced, tags, empty day and event texts in English; names as the source gives them")
    func english() {
        let hotel = TripStop(index: 0, asked: "珠海度假村酒店", place: mapPlace("珠海度假村酒店", 22.2, city: "珠海市"),
                             distanceMeters: nil, role: .hotel)
        let open = TripStop(index: 0, asked: "情侣路", place: mapPlace("情侣路", 22.2, city: "珠海市"), distanceMeters: nil,
                            placed: false)
        var show = TripStop(index: 0, asked: "灯光秀", place: mapPlace("珠海大剧院", 22.2, city: "珠海市"), distanceMeters: nil)
        show.event = TripEvent(title: "灯光秀", start: "2026-12-05", end: "2026-12-06", imageNote: "未找到图片", time: "19:30")
        var list = TripList()
        list.arrange([open, show, hotel])
        guard case .cards(let cards) = TripScreen.of(list, moving: false, language: .en) else { Issue.record("no cards"); return }
        #expect(cards[0].name == "情侣路" && cards[0].district == "Location to confirm")
        // T-096i (F-27 §5 item 2): the date range in the en pack (no full-width 「～」 in English mode).
        #expect(cards[1].event == "灯光秀 · 2026-12-05–2026-12-06 · starts 19:30" && cards[1].imageNote == "No picture found")
        #expect(cards[2].tag == "Stay")
        guard case .cards(let zh) = TripScreen.of(list, moving: false) else { Issue.record("no cards"); return }
        #expect(zh[0].district == "位置待确认" && zh[2].tag == "住" && zh[1].imageNote == "未找到图片")
        var plan = TripPlan(name: nil, days: [list, TripList()])
        plan.show(2)
        #expect(TripScreen.of(plan: plan, moving: true, language: .en) == .strip("Nothing planned for this day yet"))
    }
}
