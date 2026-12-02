import Foundation
import Testing
@testable import NovaAgent
@testable import NovaKit
@testable import NovaPorts
@testable import NovaTools
@testable import NovaVoice

/// F-26 §5 items 3-4 (T-095b): the English agent setup and the texts the app builds or puts in her mouth.
/// Rows 16 and 19 are device rows (NOT_VERIFIED until a phone run); these check what the app sends for them.
@Suite("T-095b F-26 English mode")
struct EnglishModeTests {
    static func hasHan(_ s: String) -> Bool { s.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) } }

    @Test("T-095b F-26 row 4: agent setup 15.0.0 has both languages; English base per §8, item 3's sentence, tools unchanged but the place-tool sentence")
    func row4() throws {
        #expect(AgentSetup.version >= "15.1.0")
        let gentle = PersonaInstruction.instruction(.en, webSearch: true, style: .gentle)
        let section8 = try String(contentsOf: AgentRegistry.root().appendingPathComponent("specs/features/app-language.md"), encoding: .utf8)
        let block = try #require(section8.components(separatedBy: "## 8.").last?.components(separatedBy: "```text\n").last?
            .components(separatedBy: "\n```").first)
        #expect(gentle == block, "the gentle, search-on English instruction is §8's text")
        for s in AgentSetup.Settings.all where s.language == .en {
            let parts = AgentSetup(s).parts
            let base = try #require(parts.first { $0.name == "base.\(s.label)" }).text
            #expect(base.contains("The app language is English: reply in English by default") && base.contains("You are Nova"))
            #expect(!Self.hasHan(base), "\(s.label)")
            for p in parts where p.name.hasPrefix("note.en.") && !p.name.hasPrefix("note.en.trip") && !p.name.hasPrefix("note.en.navTap") { #expect(!p.text.contains("[系统]"), "\(p.name)") }
        }
        let zh = Dictionary(uniqueKeysWithValues: ToolCatalog.declarations(webSearch: true).map { ($0.name, $0) })
        // F-27 §6 (T-096b, 16.0.0): the English tool texts are the en pack's; the schemas keep their shape.
        for d in ToolCatalog.declarations(webSearch: true, pack: .en) {
            let old = try #require(zh[d.name])
            let keys: (JSONValue) -> Set<String> = { if case .object(let o)? = $0["properties"] { Set(o.keys) } else { [] } }
            #expect(keys(old.parametersJSONSchema) == keys(d.parametersJSONSchema))
            #expect(["navigate_to", "show_place", "show_on_map"].contains(d.name) == Self.hasHan(d.description), "\(d.name)")
        }
        let combined = AgentSetup.combined().map(\.name)
        #expect(combined.contains("base.gentle.search") && combined.contains("base.en.gentle.search"))
        #expect(AgentSetup(.init(style: .gentle, webSearch: true)).hash != AgentSetup(.init(style: .gentle, webSearch: true, language: .en)).hash)
    }

    @Test("T-095b F-26 row 16: English mode, a window/seat read-back, next, corrections and notes reach her in English")
    func row16() async {
        let state = CabinState(windows: [.frontLeft: 20, .frontRight: 0, .rearLeft: 0, .rearRight: 0], seatHeights: [.driver: 5])
        #expect(ActionAnnouncement.window("set", [.frontLeft], state, false, language: .en) == "The driver's window is open to 20%")
        #expect(ActionAnnouncement.window("set", [.frontLeft], state, false, language: .zh) == "主驾车窗开到了20%")
        #expect(ActionAnnouncement.window("close", Set(WindowID.allCases),
                                          CabinState(windows: [.frontLeft: 0, .frontRight: 0, .rearLeft: 0, .rearRight: 0], seatHeights: [:]),
                                          false, language: .en) == "All the windows are closed")
        #expect(ActionAnnouncement.seat("adjust_height", .driver, 4, false, -1, language: .en) == "The seat went down 1 level, now at level 4")
        // A refusal's next, rebuilt from may/must_not.
        let refused = ResultLanguage.localize(ToolFailureAdvice.reply(.vehicleBlocked, facts: ["detail": "x"]), pack: .en)
        let next = refused.data["next"]?.stringValue ?? ""
        #expect(next.hasPrefix("Say it briefly in your own words.") && next.contains("Do not: say it has started; say it is done."))
        #expect(!Self.hasHan(next))
        // Fixed instruction and code-table words.
        let ok = ResultLanguage.localize(.success(["instruction": .string(LanguagePack.zh.result.announceInstruction), "weekday": "星期一",
                                                   "days": .array([["weather_day": "小毛毛雨", "name": "珠海"]])]), pack: .en)
        #expect(ok.data["instruction"]?.stringValue == LanguagePack.en.result.announceInstruction)
        #expect(ok.data["weekday"] == "Monday")
        #expect(ok.data["days"] == .array([["weather_day": "light drizzle", "name": "珠海"]]))
        #expect(ResultLanguage.localize(ok, pack: .zh) == ok)
        // Corrections, the re-ask and the app's own lines.
        for reason in CorrectionReason.allCases { #expect(!Self.hasHan(reason.instruction(.en)), "\(reason)") }
        #expect(CorrectionReason.wrongLanguage.instruction(.en)
                == "[System] WRONG_LANGUAGE: your last reply was not Chinese, English or Japanese and was dropped. Briefly ask the driver, in English, to say it again.")
        #expect(DriverTurnPipeline.fallbackLine(.en) == "Sorry, I didn't catch that. Please say it again.")
        #expect(DriverTurnPipeline.fallbackLine(.zh) == DriverTurnPipeline.fallbackLineText)
        #expect(WakePhrase.hint(armed: true, sessionRunning: false, language: .en) == "Say “Hey Nova” to wake me")
        #expect(ConnectionNotice.failedText(.en) == "Connection failed, tap to retry")
        // Notes.
        let car = CarStateSnapshot(acOn: true, temperatureC: 23, fanLevel: 2, windows: [:], driverSeat: 5, musicPlaying: false, speedKmh: 40)
        #expect(car.note(.en) == "[System] Car: air-con on, 23 °C, fan 2; windows driver 0% passenger 0% rear left 0% rear right 0%; driver seat level 5; speed 40 km/h. No reply needed.")
        #expect(car.note(.zh) == car.note)
        let now = ContextSnapshot(place: ContextPlace(city: "珠海市", district: "香洲区"), onHighway: false, localTime: "11月20日 星期五 14:05")
        #expect(now.note(.en) == "[System] Now: place: 珠海市, 香洲区; not on a highway; local time Friday 20 November 14:05. No reply needed.")
        #expect(ScreenState().line(.en).hasPrefix("[System] Screen: ") && !Self.hasHan(ScreenState().line(.en)))
        // The vehicle tool runs in the call's language.
        let port = FakeEvalVehicle()
        let result = await VehicleToolExecutor(port: port).execute(ToolCall(id: CallID("c1")!, name: "control_window",
                                                                            arguments: ["action": "set", "window": "driver", "value": 20],
                                                                            language: .en))
        #expect(result.data["announce"]?.stringValue == "The driver's window is open to 20%")
    }

    @Test("T-095b F-26 row 19: English mode still tells her to answer Chinese in Mandarin (F-05a §14)")
    func row19() {
        for webSearch in [false, true] {
            let text = PersonaInstruction.instruction(.en, webSearch: webSearch, style: .default)
            #expect(text.contains("If the driver speaks Chinese, reply in Mandarin; Japanese, in Japanese; use only these three languages."))
        }
        // Chinese mode is unchanged by this spec.
        #expect(PersonaInstruction.instruction(.zh, webSearch: false, style: .default)
                == PersonaInstruction.build(base: PersonaInstruction.base, style: .default, pack: .zh))
    }
}
