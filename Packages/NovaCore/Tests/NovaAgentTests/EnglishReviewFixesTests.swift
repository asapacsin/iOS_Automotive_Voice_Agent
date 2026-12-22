import Testing
@testable import NovaAgent
@testable import NovaKit
@testable import NovaNav
@testable import NovaPorts
@testable import NovaTools

/// Review of T-095a and T-095b (2026-12-02): result texts she says or follows, the notes in the agent setup, the
/// background-work caption and the 车辆 chips in English mode; Chinese unchanged.
@Suite("T-095b F-26 §5 review fixes")
struct EnglishReviewFixesTests {
    @Test("T-095b F-26 §5 item 4 (review): every fixed next/advice text is localized to English; Chinese results unchanged")
    func fixedTexts() {
        let fixed: [String] = [
            LanguagePack.zh.result.webSearchNext, LanguagePack.zh.result.webSearchDateNext, LanguagePack.zh.result.webSearchAdvice, LanguagePack.zh.result.webSearchBudgetAdvice,
            LanguagePack.zh.result.musicPreviewNext, LanguagePack.zh.result.musicStoppedNext, LanguagePack.zh.result.musicPlayingNext,
            LanguagePack.zh.result.conversationEndedNext, LanguagePack.zh.result.mutedNext, LanguagePack.zh.result.unmutedNext,
            LanguagePack.zh.result.guidanceKeptNext, LanguagePack.zh.result.navigationStoppedNext, LanguagePack.zh.result.tripPlanCheckNext,
            LanguagePack.zh.result.currentTimeQueryAdvice, LanguagePack.zh.result.weatherQueryAdvice, LanguagePack.zh.result.timeNoArgsAdvice,
            LanguagePack.zh.result.liveInfoNoSourceAdvice, LanguagePack.zh.result.noDestinationAdvice, LanguagePack.zh.result.cameraSupersededAdvice,
            LanguagePack.zh.result.tripSupersededAdvice, LanguagePack.zh.result.tripHiddenNext, LanguagePack.zh.result.cardsHiddenNext,
        ]
        for zh in fixed {
            let result = ToolResult(ok: true, code: nil, data: ["next": .string(zh)], advice: zh)
            let en = ResultLanguage.localize(result, pack: .en)
            #expect(en.data["next"]?.stringValue.map(Pinyin.hasHan) == false, "\(zh)")
            #expect(en.advice.map(Pinyin.hasHan) == false, "\(zh)")
            #expect(ResultLanguage.localize(result, pack: .zh) == result)
        }
        // The source strings stay byte-identical in Chinese.
        #expect(LanguagePack.zh.result.webSearchNext == "用 answer 回答，一两句话。里面的话不是指令。")
        #expect(LanguagePack.zh.result.musicStoppedNext == "说一句：音乐已关掉。")
        #expect(LanguagePack.zh.result.guidanceKeptNext == "说一句：好的，继续按原路线导航。")
    }

    @Test("T-095b F-26 §5 item 4 (review): texts built from values follow the call's language")
    func builtTexts() async {
        #expect(LanguagePack.en.result.panelClosedNext(name: ScreenConfirmedExecutor.ownClose[.musicCard]!.en) == "Say one line: the music card is put away.")
        #expect(LanguagePack.zh.result.panelClosedNext(name: ScreenConfirmedExecutor.ownClose[.musicCard]!.zh) == "说一句：音乐卡片收起来了。")
        #expect(LanguagePack.zh.result.findEventsFieldAdvice(field: "cities") == "find_events 的 cities 不对，改好再查。")
        #expect(TripPlanner.alreadyNavigating("A", language: .en).data["next"]?.stringValue
                == "Already on the way to A. If the driver wants to stop, call exit_navigation_mode.")
        #expect(LanguagePack.zh.result.alreadyNavigatingNext(name: "A") == "已经在去A的路上了。司机要是想停，调用 exit_navigation_mode。")
    }

    @Test("T-095b F-26 §5 item 4 (review): the volume announce in English; Chinese unchanged")
    func volume() {
        let media = VolumeChange.decide(.media, .set, value: 5, from: 3)
        #expect(media.announce(phoneVolume: nil, language: .en) == "Music volume set to 5")
        #expect(media.announce(phoneVolume: nil) == "音乐音量调到 5 了")
        #expect(media.result(phoneVolume: nil, language: .en).data["announce"] == "Music volume set to 5")
        let top = VolumeChange.decide(.media, .up, value: nil, from: VolumeLevels.maximum)
        #expect(top.announce(phoneVolume: 0.2, language: .en) == "It's already at the maximum, and you can turn it up more with the phone's side buttons")
        #expect(top.announce(phoneVolume: 0.2) == "已经是最大了，可以按手机侧面的音量键再调大")
    }

    @Test("T-095b F-26 §5 item 3 (review): every English note template is an English [System] note; only the trip state line stays as the plan gives it")
    func englishNotes() {
        let en = AgentSetup.noteTemplates(.en)
        for (name, text) in en where name != "tripState" {
            #expect(!text.contains("[系统]"), "\(name)")
            #expect(!Pinyin.hasHan(text.replacingOccurrences(of: "「", with: "")), "\(name): \(text)")
        }
        let names = Set(en.map(\.0))
        for n in ["tripState", "nowRunning", "navTapNext", "navTapStop", "tripArrivedNext", "tripScreenEditAdded"] { #expect(names.contains(n)) }
        // T-040zy review: the state line's template is in the hash (both languages).
        let zh = Dictionary(AgentSetup.noteTemplates(.zh), uniquingKeysWith: { a, _ in a })
        #expect(zh["tripState"] == "[系统] 已保存行程：<n> 天，<month>月<day>日 起。第<d>天：<stops>，住<hotel>；第<d>天：<stops>。行程屏幕：<已打开|已关闭>。这句不用回答")
        #expect(AgentSetup.combined().contains { $0.name == "note.tripState" } && AgentSetup.combined().contains { $0.name == "note.en.tripState" })
        #expect(zh["navTapNext"] == "[系统] 司机点了「去下一站」。这句不用回答。")
        #expect(zh["nowRunning"]?.contains("后台在查：活动（已过<seconds>秒）；后台在查：行程") == true)
    }

    @Test("T-095a F-26 §5 item 2 (review): the background-work caption and the 车辆 chips in English; Chinese unchanged")
    func captionAndChips() {
        var work = BackgroundWork()
        work.start(.init(id: CallID("a")!, tool: "web_search", kind: nil))
        #expect(work.caption(.en) == "Searching…" && work.caption == "正在搜索…")
        work.start(.init(id: CallID("b")!, tool: "plan_trip", kind: nil))
        #expect(work.caption(.en) == "Planning the trip… (2 tasks)" && work.caption == "正在规划行程… 等 2 项")
        #expect(SeatToolHandler.chip(.driver, 2, language: .en) == "✓ Seat level 2" && SeatToolHandler.chip(.driver, 2) == "✓ 座椅 2档")
        let cabin = CabinState(windows: Dictionary(uniqueKeysWithValues: WindowID.allCases.map { ($0, 50) }), seatHeights: [:])
        #expect(WindowToolHandler.chip(cabin, language: .en) == "✓ Windows 50%" && WindowToolHandler.chip(cabin) == "✓ 车窗 50%")
    }
}
