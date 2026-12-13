import Testing
import NovaKit
import NovaTools

/// F-09b §14 item 3, row 6 (T-031r, stage C): the car tool descriptions say purpose, when, parameters and result;
/// no 「不要反问」, no quoted driver phrase mapped to a value, in every pack.
@Suite("T-031r: F-09b §14 stage C car tool descriptions")
struct CarToolTextTests {
    static func carTexts(_ p: LanguagePack) -> [String] {
        let t = p.tool
        return [t.controlClimateDescription, t.controlSeatDescription, t.controlWindowDescription,
                t.controlMusicDescription, t.playMusicDescription, t.setVolumeDescription,
                t.undoLastChangeDescription, t.openAppDescription, t.placeCallDescription]
    }

    static func stageD(_ p: LanguagePack) -> [String] {
        let t = p.tool
        return [t.navigateToDescription, t.chooseNavigationOptionDescription, t.exitNavigationModeDescription,
                t.planTripDescription, t.tripNextDescription, t.tripPlansDescription, t.queryLiveInfoDescription,
                t.findEventsDescription, t.savePlaceDescription]
    }

    /// Every description a session sends, both search settings, in the pack (the declarations ToolCatalog builds).
    static func allModelVisible(_ p: LanguagePack) -> [(String, String)] {
        [false, true].flatMap { search in ToolCatalog.declarations(webSearch: search, pack: p).map { ($0.name, $0.description) } }
    }

    @Test("T-031r/T-031s row 6: every model-visible tool description, search off and on, zh and en: no 不要反问, no phrase → value table, at most two examples")
    func row6All() {
        for pack in [LanguagePack.zh, LanguagePack.en] {
            let all = Self.allModelVisible(pack)
            #expect(all.count >= 30)
            for (name, text) in all {
                #expect(!text.contains("不要反问") && !text.lowercased().contains("do not ask back"), "\(name)")
                // One arrow is one example (珠海站 for the English name); a table has several.
                #expect(text.components(separatedBy: "→").count <= 2 && !text.contains("」→"), "\(name) phrase table")
                #expect(text.components(separatedBy: "「").count <= 3, "\(name) quoted phrases")
                #expect(text.components(separatedBy: "\"").count <= 5, "\(name) quoted phrases")
                let examples = ["例：", "例如", "比如", "for example", "e.g."].map { text.components(separatedBy: $0).count - 1 }.reduce(0, +)
                #expect(examples <= 2, "\(name) examples \(examples)")
            }
        }
    }

    @Test("T-031r/T-031s row 6: the rules the rewrite keeps (time, camera, tone, silence, standby)")
    func row6Rules() {
        let t = LanguagePack.zh.tool
        for text in [t.queryLiveInfoDescription, t.queryLiveInfoDescriptionSearch] {
            for w in ["绝不自己猜时间", "不知道今天几号先查 current_time", "10天内", "country", "time_zone", "LOCATION_PERMISSION_DENIED", "choose_navigation_option"] {
                #expect(text.contains(w), "\(w)")
            }
        }
        #expect(t.queryLiveInfoDescription.contains("新闻、股票、油价、汇率没有数据源"))
        #expect(t.queryLiveInfoDescriptionSearch.contains("现在的气温和天气预报（今后10天内）只用 query_live_info，不用 web_search。地点营业时间先用 query_live_info；它没有数据时再用 web_search。"))
        for w in ["question", "rear_view", "front_view", "绝不猜测画面"] { #expect(t.describeCameraViewDescription.contains(w), "\(w)") }
        for s in ToolCatalog.speakingStyles { #expect(t.setSpeakingStyleDescription.contains(s), "\(s)") }
        #expect(t.setSpeakingStyleDescription.contains("不换成别的") && t.setSpeakingStyleDescription.contains("instruction"))
        for w in ["mode=silent", "mode=spoken", "继续听", "end_conversation"] { #expect(t.setSpeechOutputDescription.contains(w), "\(w)") }
        #expect(t.endConversationDescription.contains("短道别") && t.endConversationDescription.contains("明确"))
        let e = LanguagePack.en.tool
        for text in [e.queryLiveInfoDescription, e.queryLiveInfoDescriptionSearch] {
            #expect(text.contains("never guess the time") && text.contains("call current_time first"))
        }
    }

    @Test("T-031s row 6: stage D navigation, trip and live-info descriptions: no 不要反问, no phrase → value tables")
    func row6StageD() {
        for pack in [LanguagePack.zh, LanguagePack.en] {
            for text in Self.stageD(pack) {
                #expect(!text.contains("不要反问"))
                #expect(!text.contains("」→") && !text.contains("\" →") && !text.contains("\"→"))
                #expect(text.components(separatedBy: "「").count <= 3, "\(text.prefix(30))")
            }
        }
    }

    @Test("T-031r row 6: no 不要反问, no quoted phrase tables, a result sentence, in zh and en")
    func row6() {
        for pack in [LanguagePack.zh, LanguagePack.en] {
            for text in Self.carTexts(pack) {
                #expect(!text.contains("不要反问"))
                #expect(!text.lowercased().contains("do not ask back"))
                #expect(!text.contains("「"))
                #expect(!text.contains("\""))
                #expect(!text.contains("→"))
            }
        }
        for text in Self.carTexts(.zh) { #expect(text.contains("结果")) }
        for text in Self.carTexts(.en) { #expect(text.contains("Result")) }
    }
}
