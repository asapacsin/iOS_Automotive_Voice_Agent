import Testing
@testable import NovaKit
@testable import NovaNav
@testable import NovaPorts
@testable import NovaTools

/// Review of T-095a, T-095b and T-095e (2026-12-02): the HUD, the trip and navigation notes, the flow's texts and the
/// cards' pinyin line in English mode; Chinese mode unchanged.
@Suite("T-095b F-26 §5 review fixes in NovaNav")
struct EnglishReviewFixesNavTests {
    @Test("T-095a F-26 §5 item 2 (review): the HUD panel in English; Chinese unchanged")
    func hud() {
        let info = NaviInfo(iconType: 3, stepDistanceMeters: 1_400, nextRoadName: "Zhuhai Avenue", remainingMeters: 12_300,
                            remainingSeconds: 900, currentSpeedKmh: nil)
        let en = HUDPanelModel(destinationName: "Zhuhai Station", naviInfo: info, speedLimitKmh: 60, language: .en)
        #expect(en.title == "Navigating → Zhuhai Station")
        #expect(en.turn?.word == "Turn right" && en.stepDistanceText == "1.4 km" && en.nextRoadText == "Onto Zhuhai Avenue")
        #expect(en.remainingText == "12.3 km · 15 min left" && en.speedLimitText == "Limit 60 km/h")
        #expect(HUDPanelModel(destinationName: "x", naviInfo: nil, language: .en).statusText == "Waiting for navigation data…")
        #expect(HUDPanelModel.stepDistance(300, language: .en) == "300 m")
        let zh = HUDPanelModel(destinationName: "珠海站", naviInfo: info, speedLimitKmh: 60)
        #expect(zh.title == "导航中 → 珠海站" && zh.turn?.word == "右转" && zh.stepDistanceText == "1.4 公里")
        #expect(zh.nextRoadText == "进入 Zhuhai Avenue" && zh.remainingText == "剩余 12.3 km · 15 分钟" && zh.speedLimitText == "限速 60 km/h")
        #expect(HUDPanelModel(destinationName: "x", naviInfo: nil).statusText == "等待导航数据…")
        for type in 2...16 { #expect(TurnIndicator.forIconType(type, language: .en).map { !Pinyin.hasHan($0.word) } == true) }
        #expect(TurnIndicator.forIconType(0, language: .en) == nil)
    }

    @Test("T-095b F-26 §5 item 3 (review): nav-tap, trip arrived and screen-edit notes are English [System] notes in English mode")
    func notes() async {
        let rig = await TripRig(language: .en)
        _ = await rig.run(planCall(["places": names(["古文化街", "五大道"])]))
        let (_, next) = await rig.planner.tap(.next, moving: false)
        #expect(next == Phrasebook.navTapNext.en && next?.hasPrefix("[System]") == true)
        #expect(await rig.nav.stopTap() == Phrasebook.navTapStop.en)
        let (_, removed) = await rig.planner.tap(.remove(index: 2), moving: false)
        #expect(removed?.hasPrefix("[System] On the screen the driver removed number 2") == true, "\(removed ?? "")")
        #expect(TripPlanner.arrivedNextNote(index: "1", name: "A", next: "B", minutes: TripPlanner.minutesText("5")).en
                == "[System] Arrived at stop 1, A. The next stop is B, about 5 min away. Ask the driver whether to go to the next stop now.")
        // Chinese byte-identical to before.
        #expect(TripPlanner.arrivedNextNote(index: "1", name: "A", next: "B", minutes: TripPlanner.minutesText("5")).zh
                == "[系统] 已到达第1站A。下一站是B，约5分钟。问司机要不要现在去下一站。")
        #expect(TripPlanner.arrivedNextNote(index: "1", name: "A", next: "B", minutes: nil).zh == "[系统] 已到达第1站A。下一站是B。问司机要不要现在去下一站。")
        #expect(TripPlanner.screenEditNote(what: TripPlanner.editAdded("C"), count: "3").zh == "[系统] 司机在屏幕上加入了C，现在清单有3个地点。这句不用回答。")
        let zh = await TripRig()
        _ = await zh.run(planCall(["places": names(["古文化街", "五大道"])]))
        #expect(await zh.planner.tap(.next, moving: false).note == "[系统] 司机点了「去下一站」。这句不用回答。")
    }

    @Test("T-040zy F-15b §72 (review): the trip cards put away carry no show_command; next points to trip_plans action=show")
    func cardsHidden() {
        // T-096i (F-27 §4 item 2): `next` in the run's pack; both packs checked.
        for pack in [LanguagePack.zh, LanguagePack.en] {
            let data = NavigationController.cardsHidden(pack)
            #expect(data["facts"]?["show_command"] == nil && data["facts"]?["trip_cards"] == "hidden")
            #expect(data["next"]?.stringValue?.contains("trip_plans action=show") == true)
            let next = data["next"]?.stringValue ?? ""
            #expect(next.contains("打开我的行程") == false)
            #expect(next == pack.result.cardsHiddenNext)
        }
    }

    @Test("T-095e F-26 §5 item 9 (review): a card name still in Chinese gets its pinyin in English mode only")
    func pinyin() {
        let han = TripStop(index: 1, asked: "情侣路", place: mapPlace("情侣路", 22.2, city: "珠海市"), distanceMeters: nil)
        let latin = TripStop(index: 2, asked: "Zhuhai Fisher Girl", place: mapPlace("Zhuhai Fisher Girl", 22.3, city: "Zhuhai"),
                             distanceMeters: nil)
        var list = TripList()
        list.arrange([han, latin])
        guard case .cards(let en) = TripScreen.of(list, moving: false, language: .en),
              case .cards(let zh) = TripScreen.of(list, moving: false) else { Issue.record("no cards"); return }
        #expect(en[0].pinyin == Pinyin.subtitle("情侣路") && en[0].pinyin != nil && !Pinyin.hasHan(en[0].pinyin ?? "汉"))
        #expect(en[1].pinyin == nil && zh.allSatisfy { $0.pinyin == nil })
        #expect(Pinyin.subtitle("珠海站", language: .zh) == nil && Pinyin.subtitle("珠海站", language: .en) != nil)
    }
}
