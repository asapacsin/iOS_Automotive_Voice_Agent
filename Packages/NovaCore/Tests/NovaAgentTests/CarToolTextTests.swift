import Testing
import NovaKit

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
