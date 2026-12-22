import Testing
@testable import NovaKit
@testable import NovaVoice

/// F-26 §5 item 6 (T-095d): the English wake and stop phrases.
@Suite("T-095d F-26 §5 item 6 English wake and stop phrases")
struct EnglishPhrasesTests {
    @Test("T-095d F-26 §5 item 6: the English keywords files carry Hey Nova and the five stop phrases; the idle hint in English")
    func keywords() {
        #expect(WakePhrase.keywordsFile(boost: 1.0, threshold: 0.25, language: .en) == "▁HE Y ▁NO V A :1.0 #0.25 @wake0\n")
        #expect(WakePhrase.keywordsFile(boost: 1.0, threshold: 0.25, language: .zh)
            == WakePhrase.keywordsFile(boost: 1.0, threshold: 0.25, pack: LanguagePack.zh))
        #expect(StopPhrases.all(.en).map(\.text) == ["stop", "stop talking", "be quiet", "shut up", "that's enough"])
        #expect(StopPhrases.keywordsFile(.en).split(separator: "\n").first == "▁ST O P @0")
        #expect(StopPhrases.keywordsFile(.zh) == StopPhrases.keywordsFile)
        #expect(WakePhrase.form(ofKeyword: "@wake0") == 0)
        #expect(WakePhrase.hint(armed: true, sessionRunning: false, language: .en) == "Say “Hey Nova” to wake me")
        #expect(WakePhrase.hint(armed: true, sessionRunning: false, language: .zh) == "说“你好小诺”唤醒")
        #expect(WakePhrase.hint(armed: true, sessionRunning: true, language: .en) == nil)
    }
}
