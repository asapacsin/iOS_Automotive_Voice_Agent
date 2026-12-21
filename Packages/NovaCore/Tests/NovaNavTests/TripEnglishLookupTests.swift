import Foundation
import Testing
@testable import NovaKit
@testable import NovaNav
@testable import NovaPorts
@testable import NovaTools

/// F-26 §5 item 10 (T-095f): in English mode the map is searched by the planner's Chinese `query`, then `location`;
/// the English `name` is only shown, never searched.
@Suite("T-095f: F-26 trip lookups in English mode")
struct TripEnglishLookupTests {
    @Test("T-095f F-26 row 23: 「Lovers' Road」 with query 情侣路 is looked up as 情侣路; the card keeps the English name")
    func row23() async {
        let sight: JSONValue = ["name": "Lovers' Road", "location": "珠海情侣路", "query": "情侣路", "city": "珠海市", "minutes": 60]
        let search = AmapLookupSearch(["珠海市|情侣路": [mapPlace("情侣路", 22.25, city: "珠海市")]])
        let rig = await LookupRig([plannerAnswer([[sight]]), plannerAnswer([[sight]])], search: search, language: .en)
        _ = await rig.run(planCall())
        #expect(!search.asked.isEmpty && search.asked.allSatisfy { $0 == "情侣路" }, "\(search.asked)")
        let stop = await rig.planner.currentPlan.allStops.first?.stop
        #expect(stop?.asked == "Lovers' Road", "\(String(describing: stop))")
        #expect(stop?.query == "情侣路")
    }

    @Test("T-095f F-26 row 24: a sight with an English name and no location or query is not searched and stays unlocated")
    func row24() async {
        let sight: JSONValue = ["name": "Zhuhai Fisher Girl", "city": "珠海市", "minutes": 45]
        let search = AmapLookupSearch(["Zhuhai Fisher Girl": [mapPlace("Zhuhai Fisher Girl", 22.26, city: "珠海市")]])
        let rig = await LookupRig([plannerAnswer([[sight]]), plannerAnswer([[sight]])], search: search, language: .en)
        _ = await rig.run(planCall())
        #expect(!search.asked.contains("Zhuhai Fisher Girl"), "\(search.asked)")
        #expect(rig.line("trip lookup fallback=").isEmpty)
        let stop = await rig.planner.currentPlan.allStops.first?.stop
        #expect(stop.map { !$0.placed } ?? true, "\(String(describing: stop))")
        // Not retried in the background with an empty word either (§52 item 4).
        #expect(stop.map { !TripPlanner.retryable($0) } ?? false)
    }

    @Test("T-095f F-26 row 23: a query that 高德 does not find is not looked up again by the English name")
    func row23NoNameFallback() async {
        let sight: JSONValue = ["name": "Lovers' Road", "location": "珠海情侣路", "query": "情侣路", "city": "珠海市", "minutes": 60]
        let search = AmapLookupSearch([:])
        let rig = await LookupRig([plannerAnswer([[sight]]), plannerAnswer([[sight]])], search: search, language: .en)
        _ = await rig.run(planCall())
        #expect(!search.asked.contains("Lovers' Road"), "\(search.asked)")
        #expect(rig.line("trip lookup fallback=").isEmpty)
        let stop = await rig.planner.currentPlan.allStops.first?.stop
        #expect(stop.map { TripPlanner.retryable($0) } ?? false, "a stop with a Chinese query is still retried")
    }

    @Test("T-095f F-26 item 10: two stays with English names and no query are not searched and stay apart")
    func staysWithoutQuery() async {
        let day1: JSONValue = ["sights": [["name": "珠海渔女", "query": "珠海渔女", "city": "珠海市", "minutes": 60]],
                               "stay": ["name": "Harbour Hotel", "city": "珠海市"]]
        let day2: JSONValue = ["sights": [["name": "圆明新园", "query": "圆明新园", "city": "珠海市", "minutes": 60]],
                               "stay": ["name": "Garden Inn", "city": "珠海市"]]
        let day3: JSONValue = ["sights": [["name": "情侣路", "query": "情侣路", "city": "珠海市", "minutes": 60]], "stay": .null]
        let answer = ScriptPlanner.Answer.text(TripPlanJSON.text(.object(["days": .array([day1, day2, day3]), "done": .bool(true), "note": .string("")])))
        let search = AmapLookupSearch(["珠海渔女": [mapPlace("珠海渔女", 22.26, city: "珠海市")],
                                       "圆明新园": [mapPlace("圆明新园", 22.24, city: "珠海市")],
                                       "情侣路": [mapPlace("情侣路", 22.25, city: "珠海市")]])
        // Three answers: the sight names are Chinese in English mode, so the output-language check asks once more
        // (`trip planner language again`) before the two rounds; with two, the third call waits forever.
        let rig = await LookupRig([answer, answer, answer], search: search, language: .en)
        _ = await rig.run(planCall("Zhuhai three days", days: 3))
        #expect(!search.asked.contains("Harbour Hotel") && !search.asked.contains("Garden Inn"), "\(search.asked)")
        let hotels = await rig.planner.currentPlan.allStops.map(\.stop).filter { $0.role == .hotel }
        #expect(Set(hotels.map(\.asked)).isSuperset(of: ["Harbour Hotel", "Garden Inn"]), "\(hotels.map(\.asked))")
    }

    @Test("T-095f F-26 item 10: in Chinese mode the name is still looked up when there is no query or location")
    func chineseUnchanged() async {
        let sight: JSONValue = ["name": "珠海渔女", "city": "珠海市", "minutes": 45]
        let search = AmapLookupSearch(["珠海渔女": [mapPlace("珠海渔女", 22.26, city: "珠海市")]])
        let rig = await LookupRig([plannerAnswer([[sight]]), plannerAnswer([[sight]])], search: search, language: .zh)
        _ = await rig.run(planCall())
        #expect(search.asked.contains("珠海渔女"), "\(search.asked)")
    }

    @Test("amap-poc F-26 item 10: an English map name is name-checked by the map's own name of the same id and placed")
    func englishNameCheckedByMapName() async {
        let sight: JSONValue = ["name": "The Palace Museum", "location": "故宫博物院", "query": "故宫博物院", "city": "北京市", "minutes": 120]
        let english = mapPlace("The Palace Museum", 39.91, city: "北京市").with(search: "故宫博物院")
        let search = AmapLookupSearch(["北京市|故宫博物院": [english]])
        let rig = await LookupRig([plannerAnswer([[sight]]), plannerAnswer([[sight]])], search: search, language: .en)
        _ = await rig.run(planCall())
        let stop = await rig.planner.currentPlan.allStops.first?.stop
        #expect(stop?.placed == true, "\(String(describing: stop))")
        #expect(stop?.place.name == "The Palace Museum")
        #expect(!rig.line("trip lookup query=故宫博物院 best=The Palace Museum score=1.00").isEmpty)
    }

    @Test("amap-poc F-26 item 10: without the map's own name an English name still fails the check (the old blocker)")
    func englishNameWithoutMapNameFails() async {
        let sight: JSONValue = ["name": "The Palace Museum", "location": "故宫博物院", "query": "故宫博物院", "city": "北京市", "minutes": 120]
        let search = AmapLookupSearch(["北京市|故宫博物院": [mapPlace("The Palace Museum", 39.91, city: "北京市")]])
        let rig = await LookupRig([plannerAnswer([[sight]]), plannerAnswer([[sight]])], search: search, language: .en)
        _ = await rig.run(planCall())
        let stop = await rig.planner.currentPlan.allStops.first?.stop
        #expect(stop.map { !$0.placed } ?? true, "\(String(describing: stop))")
    }
}
