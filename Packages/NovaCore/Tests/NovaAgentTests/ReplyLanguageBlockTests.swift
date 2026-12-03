import Testing
import NovaKit
import NovaPorts
import NovaVoice
@testable import NovaAgent

private func played(_ effects: [AgentEffect]) -> Int {
    effects.filter { if case .playReplyAudio = $0 { true } else { false } }.count
}

private func texts(_ effects: [AgentEffect]) -> [String] {
    effects.compactMap { if case .provider(.text(let turns, _)) = $0 { turns.last?.text } else { nil } }
}

private func lines(_ effects: [AgentEffect]) -> [ReplyLanguageLine] {
    effects.compactMap { if case .languageLine(let l) = $0 { l } else { nil } }
}

private func fallbacks(_ effects: [AgentEffect]) -> [String] {
    effects.compactMap { if case .speakGuidance(let text, _) = $0 { text } else { nil } }
}

/// F-27 §4 item 5, §7 row 6 (T-096h): her reply with Chinese characters in English mode, when the driver's words had
/// none, is blocked and re-asked in English (the F-05a §15 / F-26 re-ask path); the event is recorded.
@Suite("T-096h F-27 §4 item 5: the reply-language block in English mode")
struct ReplyLanguageBlockTests {
    static let pcm = PCMBuffer(sampleRate: 24_000, samples: [1, 2, 3])
    static let chinese = "你好，我是Nova，有什么可以帮你？"

    static func asked(_ language: AppLanguage, heard: String) -> Drive {
        var d = Drive()
        d.voiceText = false
        d.state = AgentState(truthfulness: TruthfulnessTuning(), languageIdentifier: FakeDetector([chinese: ("zh-Hans", 0.95)]),
                             language: language)
        d.connect()
        d.send(.speechStarted(recentSpeech: true))
        d.send(.speechStopped)
        d.send(.driverWords(.final(heard)))
        return d
    }

    @Test("T-096h F-27 row 6: English mode, 「Hello Nova」, her reply in Chinese: blocked, nothing said, re-asked in English, recorded")
    func blockedAndReasked() {
        var d = Self.asked(.en, heard: "Hello Nova")
        let t = TurnID(1)
        d.realtime(.responseStarted(t))
        #expect(played(d.realtime(.replyAudio(t, Self.pcm))) == 0)
        d.now = d.now + .milliseconds(150)
        let out = d.realtime(.replyText(t, Self.chinese))
        #expect(played(out) == 0 && d.state.view.subtitle.isEmpty)
        #expect(out.contains { if case .flushPlayback = $0 { true } else { false } })
        #expect(texts(out) == [CorrectionReason.replyLanguage(heard: "Hello Nova", pack: .en)])
        #expect(texts(out) == ["[System] WRONG_LANGUAGE: your last reply had Chinese characters and was dropped. The driver said “Hello Nova”. Answer it again in English; say every name in English or pinyin."])
        #expect(texts(out).allSatisfy { !HanOut.containsHan($0) })
        // The record: the blocked check (with the detector's language) and the one correction.
        #expect(lines(out) == [.check(turn: 1, verdict: .blocked, language: "zh-Hans", probability: 0.95, heldMs: 150),
                               .correctionHeard(.local)])
        #expect(played(d.realtime(.replyAudio(t, Self.pcm)) + d.realtime(.audioDone(t))) == 0)
    }

    @Test("T-096h F-27 row 6: an English reply after the re-ask is said; a second Chinese reply gets the fallback line")
    func afterReask() {
        var d = Self.asked(.en, heard: "Hello Nova")
        d.realtime(.responseStarted(TurnID(1)))
        d.realtime(.replyText(TurnID(1), Self.chinese))
        d.realtime(.responseDone(TurnID(1), outcome: .completed))
        d.realtime(.responseStarted(TurnID(2)))
        let again = d.realtime(.replyText(TurnID(2), "嗨，我在。"))
        #expect(fallbacks(again) == [DriverTurnPipeline.fallbackLine(.en)])
        #expect(lines(again).contains(.fallback(turn: 2, reason: .blockedAgain)))

        var e = Self.asked(.en, heard: "Hello Nova")
        e.realtime(.responseStarted(TurnID(1)))
        e.realtime(.replyText(TurnID(1), Self.chinese))
        e.realtime(.responseDone(TurnID(1), outcome: .completed))
        e.realtime(.responseStarted(TurnID(2)))
        let ok = e.realtime(.replyText(TurnID(2), "Hi, I'm Nova. How can I help?"))
        #expect(texts(ok).isEmpty && fallbacks(ok).isEmpty)
        #expect(!lines(ok).contains { if case .check(_, .blocked, _, _, _) = $0 { true } else { false } })
    }

    @Test("T-096h F-27 row 6: without heard words the bare English re-ask; a Chinese letter late in an English reply blocks it")
    func bareAndLate() {
        var d = Self.asked(.en, heard: "Hello Nova")
        d.realtime(.responseStarted(TurnID(1)))
        let first = d.realtime(.replyText(TurnID(1), "Sure, it is sunny in "))
        #expect(texts(first).isEmpty)
        let out = d.realtime(.replyText(TurnID(1), "澳门 today."))
        #expect(texts(out) == [CorrectionReason.replyLanguage(heard: "Hello Nova", pack: .en)])
        #expect(CorrectionReason.replyLanguage(.en)
                == "[System] WRONG_LANGUAGE: your last reply had Chinese characters and was dropped. Say it again in English; say every name in English or pinyin.")
    }

    @Test("T-096h F-27 §4 item 3: English mode, the driver spoke Chinese (「现在几点」): her Mandarin answer is allowed")
    func driverSpokeChinese() {
        var d = Self.asked(.en, heard: "现在几点")
        d.realtime(.responseStarted(TurnID(1)))
        let out = d.realtime(.replyText(TurnID(1), "现在是上午九点。"))
        #expect(texts(out).isEmpty)
        #expect(lines(out).allSatisfy { if case .check(_, .blocked, _, _, _) = $0 { false } else { true } })
    }

    @Test("T-096h F-27 §4 item 3: English mode, the driver spoke Japanese (「こんにちは」): her answer with kanji is allowed")
    func driverSpokeJapanese() {
        var d = Self.asked(.en, heard: "こんにちは")
        d.realtime(.responseStarted(TurnID(1)))
        let out = d.realtime(.replyText(TurnID(1), "こんにちは、今日は晴れです。"))
        #expect(texts(out).isEmpty)
        #expect(lines(out).allSatisfy { if case .check(_, .blocked, _, _, _) = $0 { false } else { true } })
    }

    @Test("T-096h F-27 row 6: a reply already allowed (English) is blocked by a later chunk with Chinese characters")
    func allowedThenChinese() {
        let first = "Sure, it is sunny today in "
        var d = Drive()
        d.voiceText = false
        d.state = AgentState(truthfulness: TruthfulnessTuning(), languageIdentifier: FakeDetector([first: ("en", 0.99)]),
                             language: .en)
        d.connect()
        d.send(.speechStarted(recentSpeech: true))
        d.send(.speechStopped)
        d.send(.driverWords(.final("How is the weather")))
        d.realtime(.responseStarted(TurnID(1)))
        let ok = d.realtime(.replyText(TurnID(1), first))
        #expect(lines(ok) == [.check(turn: 1, verdict: .allowed, language: "en", probability: 0.99, heldMs: 0)])
        #expect(d.state.pipeline.replyLanguageAllowed)
        let out = d.realtime(.replyText(TurnID(1), "澳门."))
        #expect(texts(out) == [CorrectionReason.replyLanguage(heard: "How is the weather", pack: .en)])
        #expect(out.contains { if case .flushPlayback = $0 { true } else { false } })
        #expect(!d.state.pipeline.replyLanguageAllowed)
    }

    @Test("T-096h F-27 row 6: no driver words at all: the bare English re-ask goes out through the pipeline")
    func bareReaskThroughPipeline() {
        var d = Drive()
        d.voiceText = false
        d.state = AgentState(truthfulness: TruthfulnessTuning(), languageIdentifier: FakeDetector([Self.chinese: ("zh-Hans", 0.95)]),
                             language: .en)
        d.connect()
        d.send(.speechStarted(recentSpeech: true))
        d.send(.speechStopped)
        d.realtime(.responseStarted(TurnID(1)))
        let out = d.realtime(.replyText(TurnID(1), Self.chinese))
        #expect(texts(out) == [CorrectionReason.replyLanguage(.en)])
        #expect(lines(out).contains(.correction))
    }

    @Test("T-096h F-27 row 6: the 800 ms hold already released her audio; Chinese text after that still blocks and re-asks")
    func blockedAfterRelease() {
        var d = Self.asked(.en, heard: "Hello Nova")
        d.realtime(.responseStarted(TurnID(1)))
        #expect(played(d.realtime(.replyAudio(TurnID(1), Self.pcm))) == 0)
        let released = d.fire(.language)
        #expect(played(released) == 1)
        #expect(lines(released) == [.check(turn: 1, verdict: .released, language: nil, probability: 0, heldMs: 800)])
        let out = d.realtime(.replyText(TurnID(1), Self.chinese))
        #expect(out.contains { if case .flushPlayback = $0 { true } else { false } })
        #expect(texts(out) == [CorrectionReason.replyLanguage(heard: "Hello Nova", pack: .en)])
        #expect(d.state.view.subtitle.isEmpty)
        #expect(played(d.realtime(.replyAudio(TurnID(1), Self.pcm))) == 0)
    }

    @Test("T-096h F-27 §4 item 3: driver words with Han or Kana count as another allowed language")
    func spokeHanOrKana() {
        #expect(DriverTurnPipeline.spokeHanOrKana("こんにちは") && DriverTurnPipeline.spokeHanOrKana("现在几点"))
        #expect(DriverTurnPipeline.spokeHanOrKana("カタカナ") && !DriverTurnPipeline.spokeHanOrKana("Hello Nova"))
    }

    @Test("T-096h Chinese mode unchanged: a Chinese reply to English words is allowed")
    func chineseModeUnchanged() {
        var d = Self.asked(.zh, heard: "Hello Nova")
        d.realtime(.responseStarted(TurnID(1)))
        let out = d.realtime(.replyText(TurnID(1), Self.chinese))
        #expect(texts(out).isEmpty)
        #expect(lines(out) == [.check(turn: 1, verdict: .allowed, language: "zh-Hans", probability: 0.95, heldMs: 0)])
    }

    @Test("T-096h agent setup: the English parts carry the replyLanguage corrections; the Chinese parts do not")
    func setupParts() {
        #expect(AgentSetup.noteTemplates(.en).contains { $0.0 == "correction.replyLanguageHeard" })
        #expect(!AgentSetup.noteTemplates(.zh).contains { $0.0.hasPrefix("correction.replyLanguage") })
    }
}
