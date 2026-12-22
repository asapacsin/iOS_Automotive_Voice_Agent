import Foundation
import Testing
@testable import NovaKit
@testable import NovaNav
@testable import NovaPorts
@testable import NovaTools

/// F-15b §75 (T-040zzb): a 高德 status tag such as 「(暂停开放)」 is not part of the name; the stop is kept, the driver is
/// warned once, navigation goes on; `trip_next` accepts the name it shows.

private let tagged: [String: [Place]] = [
    "珠海渔女": [mapPlace("珠海渔女(暂停开放)", 22.27, city: "珠海市", adcode: "440402")],
    "珠海大剧院": [mapPlace("珠海大剧院", 22.28, city: "珠海市", adcode: "440402")],
]

private func sights(_ names: [String]) -> [[JSONValue]] {
    [names.map { ["name": .string($0), "city": "珠海", "minutes": 60] }]
}

private func tripNext(_ stop: String) -> ToolCall {
    ToolCall(id: CallID("next")!, name: "trip_next", arguments: ["stop": .string(stop)])
}

private func cards(_ plan: TripPlan) -> [TripCard] {
    guard case .cards(let c) = TripScreen.of(plan.days[0], moving: false) else { return [] }
    return c
}

@Suite("T-040zzb F-15b §75 a 高德 status tag is not part of the name; the stop is kept and the driver warned once")
struct TripMapStatusTests {
    @Test("T-040zzb F-15b §75 row 378: 大三巴牌坊(暂停开放), 某某餐厅（暂停营业）, 拱北口岸(东门): names without the status tag; other brackets kept")
    func row378() {
        #expect(Place.splitStatus("大三巴牌坊(暂停开放)") == ("大三巴牌坊", "暂停开放"))
        #expect(Place.splitStatus("某某餐厅（暂停营业）") == ("某某餐厅", "暂停营业"))
        #expect(Place.splitStatus("拱北口岸(东门)") == ("拱北口岸(东门)", nil))
        let p = mapPlace("大三巴牌坊(暂停开放)", 22.19, city: "澳门特别行政区").splittingStatus()
        #expect(p.name == "大三巴牌坊" && p.mapStatus == "暂停开放")
        #expect(p.splittingStatus() == p)
    }

    @Test("T-040zzb F-15b §75 rows 379, 381 and item 4: the tagged POI is placed under its name without the tag; the result warns once per plan; the card shows 高德标注")
    func rows379and381() async throws {
        let first = sights(["珠海渔女"]), second = sights(["珠海渔女", "珠海大剧院"])
        let r = await LookupRig([plannerAnswer(first), plannerAnswer(first), plannerAnswer(second), plannerAnswer(second)],
                                search: AmapLookupSearch(tagged))
        let made = await r.run(planCall())
        #expect(made.ok, "\(made)")
        let stop = try #require(await r.planner.currentPlan.days[0].stops.first)
        #expect(stop.placed && stop.place.name == "珠海渔女" && stop.title == "珠海渔女" && stop.label(.zh) == "珠海渔女")
        #expect(stop.place.mapStatus == "暂停开放")
        let counts = r.model.calls.withLock { $0.last?.last?.content ?? "" }
        #expect(!counts.contains("暂停开放"), "\(counts)")
        #expect(r.line("place status ") == ["place status name=珠海渔女 status=暂停开放 via=trip"])
        #expect(made.data["map_status"] == .array([["stop": "珠海渔女", "status": "暂停开放"]]), "\(made)")
        #expect(made.data["next"]?.stringValue?.hasSuffix("map_status 里的地点照样安排；跟司机提一句「高德上标着暂停开放，出发前确认一下」，不要说去不了。") == true)
        #expect(cards(await r.planner.currentPlan).first?.mapStatus == "高德标注：暂停开放")
        // A change that keeps the stop: no second warning.
        let changed = await r.run(ToolCall(id: CallID("chg")!, name: "plan_trip", arguments: ["change": "再加个珠海大剧院"]))
        #expect(changed.ok, "\(changed)")
        #expect(changed.data["map_status"] == nil && changed.data["next"]?.stringValue?.contains("map_status") != true, "\(changed)")
    }

    @Test("T-040zzb F-15b §75 row 380: a plan saved with 大三巴牌坊(暂停开放) loads as 大三巴牌坊 with mapStatus; mapStatus is saved")
    func row380() {
        let old = TripPlanFile.Stop(asked: "大三巴牌坊", id: "p1", name: "大三巴牌坊(暂停开放)", address: nil, district: nil,
                                    lat: 22.19, lng: 113.54)
        let stop = TripPlanFile.decode(old)
        #expect(stop.place.name == "大三巴牌坊" && stop.place.mapStatus == "暂停开放")
        let again = TripPlanFile.decode(TripPlanFile.encode(stop))
        #expect(again.place.name == "大三巴牌坊" && again.place.mapStatus == "暂停开放")
    }

    @Test("T-040zzb F-15b §75 row 382: trip_next to the tagged stop starts the route, facts.map_status, item 5's next, record via=nav")
    func row382() async throws {
        let r = await LookupRig([plannerAnswer(sights(["珠海渔女"])), plannerAnswer(sights(["珠海渔女"]))], search: AmapLookupSearch(tagged))
        #expect(await r.run(planCall()).ok)
        let result = await r.run(tripNext("珠海渔女"))
        #expect(result.ok, "\(result)")
        #expect(result.data["facts"]?["map_status"]?.stringValue == "暂停开放" && result.data["facts"]?["started"] == true, "\(result)")
        #expect(result.data["next"]?.stringValue?.hasSuffix(NavigationController.mapStatusNext("暂停开放", pack: .zh)) == true, "\(result)")
        #expect(r.line("place status ").contains("place status name=珠海渔女 status=暂停开放 via=nav"))
    }

    @Test("T-040zzb F-15b §75 review fix (item 5): a list over guidance to a tagged place carries no map_status and no route line")
    func listOverGuidance() async throws {
        let table = tagged.merging(["加油站": [mapPlace("中石化", 22.26, city: "珠海市"), mapPlace("中石油", 22.25, city: "珠海市")]]) { $1 }
        let lines = TripLines()
        let nav = NavigationController(search: AmapLookupSearch(table), engine: ScriptedNaviEngine(routes: [route(1, meters: 9_000, seconds: 900)]),
                                       location: NoLocation(), clock: ManualClock(), language: .zh, onTripLine: { lines.append($0) })
        await nav.start()
        #expect(await nav.execute(ToolCall(id: CallID("n1")!, name: "navigate_to", arguments: ["destination": "珠海渔女"])).ok)
        let list = await nav.execute(ToolCall(id: CallID("n2")!, name: "navigate_to", arguments: ["destination": "加油站"]))
        #expect(list.data["facts"]?["map_status"] == nil && list.data["next"]?.stringValue?.contains("路线已经开始") != true, "\(list)")
        #expect(lines.withLock { $0 }.filter { $0.hasPrefix("place status ") }.count == 1)
    }

    @Test("T-040zzb F-15b §75 row 383: navigate_to a tagged POI (one result): route started, facts.map_status, the destination titled without the tag")
    func row383() async throws {
        let lines = TripLines()
        let nav = NavigationController(search: AmapLookupSearch(tagged), engine: ScriptedNaviEngine(routes: [route(1, meters: 9_000, seconds: 900)]),
                                       location: NoLocation(), clock: ManualClock(), language: .zh, onTripLine: { lines.append($0) })
        await nav.start()
        let result = await nav.execute(ToolCall(id: CallID("n1")!, name: "navigate_to", arguments: ["destination": "珠海渔女"]))
        #expect(result.ok, "\(result)")
        #expect(result.data["facts"]?["map_status"]?.stringValue == "暂停开放", "\(result)")
        #expect(result.data["next"]?.stringValue?.hasSuffix(NavigationController.mapStatusNext("暂停开放", pack: .zh)) == true, "\(result)")
        #expect(await nav.current.destination?.name == "珠海渔女")
        #expect(lines.withLock { $0 }.contains("place status name=珠海渔女 status=暂停开放 via=nav"))
    }

    @Test("T-040zzb F-15b §75 rows 384-385: a stop shown as 「A（B）」 is found by 「A（B）」, A and B (trip_next and near=trip)")
    func rows384and385() async throws {
        let table: [String: [Place]] = ["珠海渔女": [mapPlace("珠海渔女雕像", 22.27, city: "珠海市", adcode: "440402")]]
        let r = await LookupRig([plannerAnswer(sights(["珠海渔女"])), plannerAnswer(sights(["珠海渔女"]))], search: AmapLookupSearch(table))
        #expect(await r.run(planCall()).ok)
        let stop = try #require(await r.planner.currentPlan.days[0].stops.first)
        #expect(stop.label(.zh) == "珠海渔女（珠海渔女雕像）")
        // T-096i (F-27 §5 item 2): the brackets come from the run's pack.
        #expect(stop.label(.en) == "珠海渔女 (珠海渔女雕像)")
        #expect(TripList.matches(stop, "珠海渔女 (珠海渔女雕像)") && TripList.matches(stop, "珠海渔女（珠海渔女雕像）"))
        // Review fix: 「A（B）」 that is not the label (A alone or B alone matches; neither the whole text) and the
        // half-width form; these fail without item 6.
        for asked in ["珠海渔女（香炉湾）", "香炉湾（珠海渔女雕像）", "珠海渔女(香炉湾)"] {
            #expect(TripList.matches(stop, asked), "\(asked)")
            #expect(!TripList.named(stop, TranscriptText.normalize(asked)), "\(asked)")
        }
        for asked in ["珠海渔女（珠海渔女雕像）", "珠海渔女", "珠海渔女雕像", "珠海渔女（香炉湾）"] {
            #expect(TripList.matches(stop, asked), "\(asked)")
            let result = await r.run(tripNext(asked))
            #expect(result.ok || result.code == .alreadyNavigating, "\(asked) \(result)")
        }
        let near = NearTrip(hidden: false, abroad: false, city: "珠海",
                            stops: [NearTripStop(day: 1, name: "珠海渔女雕像", asked: "海边渔女", role: .sight,
                                                 coordinate: stop.place.coordinate, countryCode: nil)])
        // Review fix: A or B alone matches; the whole text matches neither the name nor `asked`.
        #expect(near.match("渔女（香炉湾）").first?.name == "珠海渔女雕像")
        #expect(near.match("香炉湾（珠海渔女雕像）").first?.name == "珠海渔女雕像")
        #expect(near.match("渔女香炉湾").isEmpty)
    }
}
