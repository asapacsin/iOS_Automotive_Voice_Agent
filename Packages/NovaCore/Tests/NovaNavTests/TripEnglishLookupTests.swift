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
    }

    @Test("T-095f F-26 item 10: in Chinese mode the name is still looked up when there is no query or location")
    func chineseUnchanged() async {
        let sight: JSONValue = ["name": "珠海渔女", "city": "珠海市", "minutes": 45]
        let search = AmapLookupSearch(["珠海渔女": [mapPlace("珠海渔女", 22.26, city: "珠海市")]])
        let rig = await LookupRig([plannerAnswer([[sight]]), plannerAnswer([[sight]])], search: search, language: .zh)
        _ = await rig.run(planCall())
        #expect(search.asked.contains("珠海渔女"), "\(search.asked)")
    }
}
