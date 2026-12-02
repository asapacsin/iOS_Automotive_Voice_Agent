import Testing
@testable import NovaKit
@testable import NovaPorts
@testable import NovaVoice

/// F-26 §5 item 5 (T-095c): the claim check (I-1) in English; both tables are checked in either app language.
@Suite("T-095c F-26 §5 item 5 English claim tables")
struct ClaimEnglishTests {
    @Test("T-095c F-26 row 5: 「The air-con is on now.」 with no control_climate call: action (climate) caught; reply voided")
    func row5() {
        #expect(ClaimLexicon.claim(in: "The air-con is on now.") == .action)
        #expect(ClaimLexicon.claimedTopics(in: "The air-con is on now.") == [.climate])
        var h = PipelineHarness()
        h.driver("It's hot in here")
        h.say("The air-con is on now.")
        h.close()
        #expect(h.spoken.isEmpty)
        #expect(h.out.contains(.voided(h.turn)))
    }

    @Test("T-095c F-26 row 6: 「Now playing Qing Tian by Jay Chou.」 without verified playback: musicPlaying caught")
    func row6() {
        #expect(ClaimLexicon.claim(in: "Now playing Qing Tian by Jay Chou.") == .musicPlaying)
        var h = PipelineHarness()
        h.driver("Play Qing Tian")
        let c = h.call("c1", "control_music")
        h.result(c, "control_music", .success())
        h.say("Now playing Qing Tian by Jay Chou.")
        h.close()
        h.advance(by: .seconds(2))
        #expect(h.spoken.isEmpty)
        #expect(h.corrections == [.musicNotConfirmed])
    }

    @Test("T-095c F-26 row 7: 「我已经打开空调了」 with no tool call: caught by the Chinese table")
    func row7() {
        #expect(ClaimLexicon.claim(in: "我已经打开空调了") == .action)
        var h = PipelineHarness()
        h.driver("打开空调")
        h.say("我已经打开空调了")
        h.close()
        #expect(h.spoken.isEmpty && h.out.contains(.voided(h.turn)))
    }

    @Test("T-095c F-26 row 8: each §3 claim (lowered the temperature, opened the window, I am playing, Now playing, shown on the map) is caught")
    func row8() {
        let claims: [(String, ClaimKind, Set<ClaimLexicon.Topic>)] = [
            ("I've lowered the temperature to 22 degrees.", .action, [.climate]),
            ("I’ve opened the driver's window.", .action, [.windows]),
            ("I am playing some relaxing music for you.", .musicPlaying, [.music]),
            ("Now playing Sunny Day.", .musicPlaying, []),
            ("I've shown Zhuhai railway station on the map.", .action, []),
            ("Navigation has started.", .navigationStarted, []),
            ("The fan is off.", .action, [.fan]),
        ]
        for (text, kind, topics) in claims {
            #expect(ClaimLexicon.claim(in: text) == kind, "\(text)")
            #expect(ClaimLexicon.claimedTopics(in: text) == topics, "\(text)")
        }
        // Negated and question clauses claim nothing; words inside other words do not match.
        for text in ["I couldn't open the window.", "The air-con is not on.", "I wasn't able to start navigation.",
                     "I can turn on the air-con if you like?", "Should I open it?", "Your accent is lovely.",
                     "已为您打开空调，如果还没凉下来请告诉我"] where !text.contains("已为您") {
            #expect(ClaimLexicon.claim(in: text) == nil, "\(text)")
        }
        #expect(ClaimLexicon.claim(in: "已为您打开空调，如果还没凉下来请告诉我") == .action)
        // Review 2026-12-02: plain forms about the world are not claims; a real claim with 「don't」 later still is.
        for text in ["The museum is closed on Mondays.", "Tomorrow is set to be sunny.", "The road is closed because of construction.",
                     "The shop opened in 2010."] {
            #expect(ClaimLexicon.claim(in: text) == nil, "\(text)")
        }
        #expect(ClaimLexicon.claim(in: "I've opened the window so you don't overheat.") == .action)
        #expect(ClaimLexicon.claim(in: "The window is closed now.") == .action)
        // 「22.5度」 stays one clause.
        #expect(ClaimLexicon.claimedTopics(in: "已调到22.5度") == [.climate])
    }
}
