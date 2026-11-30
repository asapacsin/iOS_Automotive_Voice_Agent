import Foundation
import Testing
@testable import NovaKit
@testable import NovaNav
@testable import NovaPorts

/// F-15b §77 (T-040zzd): the planner's location is searched as written and the 高德 result is ranked by name.

private let macau = "820007"

@Suite("T-040zzd F-15b §77 code searches with the planner's pick and ranks 高德's results by name")
struct TripVenueListTests {
    @Test("T-040zzd F-15b §77 row 398: no id, planner writes 澳门威尼斯人金光会展中心: searched and compared with exactly that name")
    func row398() async throws {
        let table: [String: [Place]] = [
            "澳门威尼斯人金光会展中心": [mapPlace("金光会展-展馆A(威尼斯人购物中心)", 22.141, city: "澳门特别行政区", adcode: macau),
                                    mapPlace("澳门威尼斯人金光会展E馆", 22.14, city: "澳门特别行政区", adcode: macau)],
        ]
        let sight: [[JSONValue]] = [[["name": "AIE电子展", "location": "澳门威尼斯人金光会展中心", "city": "澳门", "minutes": 120]]]
        let search = AmapLookupSearch(table)
        let r = await LookupRig([plannerAnswer(sight), plannerAnswer(sight)], search: search)
        let result = await r.run(planCall("去AIE电子展", city: "澳门"))
        #expect(result.ok, "\(result)")
        #expect(search.requests.withLock { $0 }.map(\.keywords) == ["澳门威尼斯人金光会展中心"])
        let stop = try #require(await r.planner.currentPlan.days[0].stops.first)
        #expect(stop.location == "澳门威尼斯人金光会展中心" && stop.placed && stop.place.name == "澳门威尼斯人金光会展E馆", "\(stop)")
        #expect(r.line("trip lookup query=") == ["trip lookup query=澳门威尼斯人金光会展中心 best=澳门威尼斯人金光会展E馆 score=0.83"],
                "\(r.lines.withLock { $0 })")
        // I-8: the line names a place, so it is for the record only.
        #expect(TripPlanner.isRecordOnly("trip lookup query=澳门威尼斯人金光会展中心 best=none score=0.00"))
    }

    @Test("T-040zzd F-15b §77 row 399: ranking on the PoC lists: Macau → E馆 (0.83); 珠海国际会展中心 → the centre; 珠海大剧院 → none (0.60)")
    func row399() {
        let halls = ["金光会展-展馆A(威尼斯人购物中心)", "澳门威尼斯人金光会展E馆", "金光会展-展馆B(金光大道)"]
        let m = TripSar.best(asked: "澳门威尼斯人金光会展中心", among: halls)
        #expect(m?.index == 1 && abs((m?.score ?? 0) - 10.0 / 12) < 0.001, "\(String(describing: m))")
        let centre = ["珠海国际会展中心-海之珠", "珠海国际会展中心", "珠海国际会展中心A座", "珠海国际会议中心"]
        let c = TripSar.best(asked: "珠海国际会展中心", among: centre)
        #expect(c?.index == 1 && c?.score == 1, "\(String(describing: c))")
        let theatres = ["长隆剧院", "珠海华发中演大剧院", "长隆卡卡剧场", "开心麻花剧场(横琴店)", "珠海金湾艺术中心·大剧院A馆"]
        let t = TripSar.best(asked: "珠海大剧院", among: theatres)
        #expect(t.map { abs($0.score - 0.60) < 0.001 } == true && (t?.score ?? 1) < TripTuning().matchScore, "\(String(describing: t))")
        #expect(TripTuning().matchScore == 0.75)
        // Owner decision 2 (2026-11-30): a near-word result is never kept, whatever its score.
        let context = TripPlanner.LookupContext()
        let near = [mapPlace("Public Toilet near Ruins of St. Paul's", 22.19, city: "澳门特别行政区", adcode: macau)]
        #expect(context.named("Ruins of St. Paul's", near).isEmpty)
        #expect(TripSar.score(asked: "Ruins of St. Paul's", found: "Public Toilet near Ruins of St. Paul's") == 1)
    }
}
