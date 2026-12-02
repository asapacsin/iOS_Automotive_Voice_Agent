import Testing
@testable import NovaAgent
@testable import NovaKit
@testable import NovaTools
@testable import NovaVoice

/// F-27 §6 (T-096c): tool results and spoken lines from results.json / spoken.json.
@Suite("T-096c: results and spoken lines from the packs")
struct ResultPackTests {
    @Test("F-27 row 8: English mode, weather lookup fails → what weather, English next")
    func weatherFailure() {
        let failed = ToolReply.failure(.liveInfoUnavailable, facts: ["what": .string(LanguagePack.zh.fact.what.weather), "cause": "network"],
                                       may: [.tryLater], mustNot: [.invent]).result
        let en = ResultLanguage.localize(failed, pack: .en)
        #expect(en.data["facts"]?["what"] == "weather")
        let next = en.data["next"]?.stringValue ?? ""
        #expect(!next.isEmpty && !LanguagePack.hasHan(next), "\(next)")
        #expect(ResultLanguage.localize(failed, pack: .zh) == failed)
        #expect(failed.data["facts"]?["what"] == "天气")
    }

    @Test("F-27 row 3: every next, gloss, result text and spoken line of the en pack has no Han")
    func englishSweep() {
        let en = LanguagePack.en
        let all = ToolReply.next(may: ReplyMay.allCases, mustNot: ReplyMustNot.allCases, pack: en)
        #expect(!LanguagePack.hasHan(all), "\(all)")
        for code in ToolFailureAdvice.iosTable.keys {
            let next = ResultLanguage.localize(ToolFailureAdvice.reply(code), pack: en).data["next"]?.stringValue ?? ""
            #expect(!LanguagePack.hasHan(next), "\(code): \(next)")
        }
        for line in WaitCues(pack: en).all { #expect(!LanguagePack.hasHan(line), "\(line)") }
        for p in AppPermission.allCases {
            #expect(!LanguagePack.hasHan(PermissionCoordinator.explanation(p, pack: en)))
        }
        let volume = VolumeChange.decide(.voice, .mute, value: nil, from: 5)
        #expect(!LanguagePack.hasHan(volume.announce(phoneVolume: nil, language: .en)))
        for id in LanguagePack.textPlaceholders.keys where id.hasPrefix("result.") {
            if let zh = LanguagePack.zh.rawText(id), LanguagePack.textPlaceholders[id]!.isEmpty {
                let out = ResultLanguage.localize(.failure(.invalidArgument, advice: zh), pack: en).advice ?? ""
                #expect(!LanguagePack.hasHan(out), "\(id)")
            }
        }
    }

    @Test("F-27 §6: the Chinese wording is byte-identical")
    func chineseUnchanged() {
        #expect(ReplyMay.askPick.gloss(in: .zh) == "可以问司机选哪个")
        #expect(ReplyMustNot.claimDone.gloss(in: .zh) == "不要说已经做好")
        #expect(ToolReply.failure(.noLocation, facts: [:], may: [.askPlace, .tryLater], mustNot: [.invent]).next
                == "用自己的话简短地说。可以：可以问司机是哪个城市或地方；可以说稍后再试。不要：不要说 facts 里没有的人、地点、数字或时间。")
        #expect(ToolFailureAdvice.reply(.notADriverTurn).data["next"]?.stringValue == "不要：不要说任何话。")
        let cues = WaitCues(pack: .zh)
        #expect(cues.progress == "收到，正在处理。" && cues.toolPhrase("navigate_to") == "正在搜索路线，稍等一下。")
        #expect(PermissionCoordinator.explanation(.microphone, pack: .zh)
                == "没有麦克风权限，小诺听不到你。请到「设置 > Nova Drive」打开麦克风。")
        #expect(AgentState.withTripPending(.success(["next": "a"])).data["next"] == "a；结果还没回来，不要说已经做好")
    }
}
