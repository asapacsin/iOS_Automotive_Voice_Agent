import Foundation
import Testing
@testable import NovaAgent
@testable import NovaKit
@testable import NovaNav
@testable import NovaPorts
@testable import NovaTools
@testable import NovaVoice

/// F-27 §6 (T-096b): her texts (base per tone, name, corrections, the trip state note, tool and schema descriptions)
/// come from the pack's `agent.json` and `tools.json`; agent setup 16.0.0.
@Suite("T-096b F-27 her texts from the packs")
struct AgentPackTests {
    /// The parts of the previous version, to prove the Chinese setup did not move by one byte.
    static func parts(_ version: String) throws -> [String: String] {
        let url = AgentRegistry.root().appendingPathComponent("specs/contracts/agent-setup-parts/\(version).json")
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        return try #require(object?["parts"] as? [String: String])
    }

    @Test("T-096b F-27 §6: the Chinese parts built from the zh pack equal 15.1.0's byte for byte")
    func chineseUnchanged() throws {
        let old = try Self.parts("15.1.0")
        let now = Dictionary(uniqueKeysWithValues: AgentSetup.combined().map { ($0.name, $0.text) })
        let chinese = now.keys.filter { !$0.contains(".en.") }
        // F-09b §14E (T-031t, setup 17.0.0): three tools added.
        let stageE = ["offer_choices", "suggest_destinations", "find_rest_stop"]
        let isStageE = { (name: String) in stageE.contains { name.contains(".\($0).") } }
        #expect(Set(chinese.filter { !isStageE($0) }) == Set(old.keys.filter { !$0.contains(".en.") }))
        // F-09b §14 item 3 (T-031r, setup 16.3.0): the car tool descriptions were rewritten on purpose.
        let stageC = ["control_climate", "control_seat", "control_window", "control_music", "play_music", "set_volume",
                      "undo_last_change", "open_app", "place_call",
                      // F-09b §14 stage D (T-031s, setup 16.4.0)
                      "navigate_to", "choose_navigation_option", "exit_navigation_mode", "plan_trip", "trip_next",
                      "trip_plans", "query_live_info", "find_events", "save_place",
                      // Review of T-031r/s (setup 17.1.0): every model-visible description.
                      "describe_camera_view", "set_speaking_style", "set_speech_output", "end_conversation"]
        for name in chinese where !isStageE(name) && !stageC.contains(where: { name.hasSuffix(".\($0).description") }) {
            #expect(now[name] == old[name], "\(name)")
        }
        for s in AgentSetup.Settings.all where s.language == .zh {
            let names = Set(AgentSetup(s).parts.map(\.name))
            #expect(names.allSatisfy { old[$0] != nil || isStageE($0) }, "\(s.label)")
        }
    }

    @Test("T-096b F-27 row 4: the English parts are built from the en pack; Chinese only in \"han\" entries")
    func row4() {
        #expect(AgentSetup.version.hasPrefix("17."))  // F-09b §14E (T-031t): 17.0.0
        let en = LanguagePack.en
        let hanTools: Set<String> = ["navigate_to", "show_place", "show_on_map"]
        #expect(en.hanIDs.isSuperset(of: ["tool.navigateTo.description", "tool.showPlace.description", "tool.showOnMap.description"]))
        for s in AgentSetup.Settings.all where s.language == .en {
            for p in AgentSetup(s).parts {
                let allowed = hanTools.contains { p.name.hasSuffix(".\($0).description") }
                #expect(HanOut.containsHan(p.text) == allowed, "\(p.name)")
            }
        }
        let tools = ToolCatalog.declarations(webSearch: true, pack: en)
        #expect(tools.first { $0.name == "end_conversation" }?.description.hasPrefix("End the conversation; Nova goes on standby") == true)
        #expect(PersonaInstruction.instruction(en, webSearch: false, style: .sweet).contains("You are Nova"))
    }

    @Test("T-096b F-27 §5 item 3: the English sweep of what this module builds: base, tones, corrections, trip state, tools")
    func sweep() {
        let en = LanguagePack.en
        var out: [String] = []
        for style in SpeakingStyle.allCases {
            for search in [false, true] { out.append(PersonaInstruction.instruction(en, webSearch: search, style: style)) }
        }
        out += CorrectionReason.allCases.map { $0.instruction(en) }
        out.append(CorrectionReason.wrongLanguage(heard: "hello", pack: en))
        out.append(TripPlanJSON.stateText(count: "2", start: TripPlanJSON.startText(month: "11", day: "25", pack: en),
                                          days: [TripPlanJSON.dayText("1", sights: "Tower", hotel: "Inn", pack: en)],
                                          screen: en.note.tripScreenOpen, pack: en))
        for d in ToolCatalog.declarations(webSearch: true, pack: en) where !["navigate_to", "show_place", "show_on_map"].contains(d.name) {
            out.append(d.description + AgentSetup.canonical(d.parametersJSONSchema))
        }
        // T-096b review: the [System] Now note with a trip line (the trip line is the pack's `note.tripPlan`).
        var list = TripList()
        list.replace([(asked: "Tower", place: Place(id: "p1", name: "Tower", address: nil,
                                                    coordinate: GeoCoordinate(latitude: 22.27, longitude: 113.59, datum: .gcj02),
                                                    distanceMeters: nil), distanceMeters: nil)])
        var plan = TripPlan()
        plan.replaceAll(withDays: [list])
        let trip = TripPlanJSON.noteLine(plan, pack: en)
        #expect(trip?.hasPrefix("Trip: {") == true)
        out.append(ContextSnapshot(place: nil, onHighway: nil, localTime: "11月25日 星期三 16:42", tripPlan: trip).note(.en))
        for text in out { #expect(!HanOut.containsHan(text), "\(text.prefix(60))") }
        #expect(out.first?.hasPrefix("[Who you are] You are Nova") == true)
    }

    @Test("T-096b F-27 §6: the trip state line in each pack")
    func tripState() {
        let s = TripPlanJSON.stateText(count: "1", start: "", days: [TripPlanJSON.dayText("1", sights: "A", hotel: nil, pack: .en)],
                                       screen: LanguagePack.en.note.tripScreenClosed, pack: .en)
        #expect(s == "[System] Saved trip: 1 day(s). Day 1: A. Trip screen: closed. No reply needed.")
        let z = TripPlanJSON.stateText(count: "1", start: "", days: [TripPlanJSON.dayText("1", sights: "A", hotel: "B", pack: .zh)],
                                       screen: LanguagePack.zh.note.tripScreenOpen, pack: .zh)
        #expect(z == "[系统] 已保存行程：1 天。第1天：A，住B。行程屏幕：已打开。这句不用回答")
    }
}
