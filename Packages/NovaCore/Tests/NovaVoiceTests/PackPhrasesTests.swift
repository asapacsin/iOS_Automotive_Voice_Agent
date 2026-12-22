import NovaKit
import Testing
@testable import NovaVoice

/// F-27 §4 item 3, row 7 (T-096f): the driver phrases come from the packs; understanding is wider than speaking.
@Suite struct PackPhrasesTests {
    @Test("F-27 row 7: English mode, 别说了 still stops her; 现在几点 reaches the model")
    func englishModeUnderstandsChinese() {
        let en = ListeningIntent.Phrases(.en)
        #expect(ListeningIntent.classify("别说了", phrases: en) == .shutUp)
        #expect(ListeningIntent.classify("小诺，别听了吧", phrases: en) == .goToSleep)
        #expect(ListeningIntent.classify("现在几点", phrases: en) == .passToModel)
        #expect(ListeningIntent.classify("Stop talking, please", phrases: en) == .shutUp)
        #expect(ListeningIntent.classify("That's all, thanks", phrases: en) == .goToSleep)
    }

    @Test("F-27 T-096f: the lists are the same as before the move (Chinese byte-identical)")
    func listsUnchanged() {
        let u = ListeningIntent.Phrases.understood
        #expect(u.sleep == [
            "sleep", "gotosleep", "stoplistening", "thatsall", "thatisall",
            "休眠", "进入休眠", "小诺休眠", "睡觉", "去睡觉", "睡吧", "去睡吧", "小诺睡觉", "小诺睡吧",
            "关闭小诺", "小诺关闭", "关掉小诺", "别听了", "不要听了", "停止监听", "停止聆听",
            "休息吧", "小诺休息吧", "你休息吧", "去休息吧", "小诺休息",
        ])
        let extra: Set<String> = [
            "shutup", "bequiet", "keepquiet", "keepsilent", "staysilent", "stoptalking", "silence", "quiet",
            "闭嘴", "小诺闭嘴", "安静", "安静点", "安静一点", "保持安静", "别说话", "不要说话", "别出声", "不要出声",
            "别吵", "别吵了", "少说话", "别说了", "不要说了", "别讲了", "不要讲了",
        ]
        #expect(u.shutUp == extra.union(StopPhrases.all.map(\.text)))
        #expect(u.contextual == ["close", "nevermind", "不用了", "不需要了", "没事了"])
        #expect(Set(u.politeSuffixes) == ["谢谢你", "谢谢", "thanks", "thankyou", "please", "now", "吧", "啦", "了", "啊", "一下"])
        #expect(u.politePrefixes.filter { !HanOut.containsHan($0) } == ["ok", "okay", "hey"])
        #expect(u.politePrefixes.filter(HanOut.containsHan) == ["你好小诺", "小诺", "好的", "好"])
        #expect(u.fillers == Set("嗯啊哦呃额唔哈呀噢喔诶欸ummhah"))
        for p in [ListeningIntent.Phrases(.zh), ListeningIntent.Phrases(.en)] {
            #expect(p.sleep == u.sleep && p.shutUp == u.shutUp && p.contextual == u.contextual && p.fillers == u.fillers)
            #expect(Set(p.politePrefixes) == Set(u.politePrefixes) && Set(p.politeSuffixes) == Set(u.politeSuffixes))
        }
        #expect(StopPhrases.keywordsFile == """
            b ié sh uō l e @0
            b ù y ào sh uō l e @1
            b ié sh uō l a @2
            t íng @3
            t íng y í x ià @4
            b ì z uǐ @5
            ān j ìng @6

            """)
        #expect(WakePhrase.keywordsFile(boost: 1, threshold: 0.2, language: .zh) == "n ǐ h ǎo x iǎo n uò :1.0 #0.2 @wake0\nn í h ǎo x iǎo n uò :1.0 #0.2 @wake1\n")
        #expect(WakePhrase.keywordsFile(boost: 1, threshold: 0.2, language: .en) == "▁HE Y ▁NO V A :1.0 #0.2 @wake0\n")
    }

    @Test("F-27 §3 item 3: no Chinese in the English phrase lists except what the zh pack adds")
    func englishSweep() {
        let en = LanguagePack.en
        let lists: [[String]] = [en.listen.sleep, en.listen.shutUp, en.listen.contextual, en.listen.politeSuffixes,
                                 en.listen.politePrefixes, [en.listen.fillers], en.stop.phrases, en.wake.forms,
                                 [en.wake.text], en.stop.kwsTokens, en.wake.kwsTokens]
        let own = lists.flatMap { $0 }
        #expect(!own.contains(where: HanOut.containsHan))
    }
}
