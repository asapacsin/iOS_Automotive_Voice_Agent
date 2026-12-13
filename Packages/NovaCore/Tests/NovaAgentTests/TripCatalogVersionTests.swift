import Testing
@testable import NovaAgent
@testable import NovaKit
@testable import NovaNav
@testable import NovaPorts
@testable import NovaTools

@Suite("T-040zh F-15b §55 items 11–13 the trip catalog and the agent version")
struct TripCatalogVersionTests {
    @Test("T-040zh F-15b row 234: no make_trip_list, no edit_trip_list; set_trip_plan has the item 12 text, city and hotel near; agent 6.0.0")
    func row234() {
        let declared = ToolCatalog.specs.map(\.name)
        #expect(!declared.contains("make_trip_list") && !declared.contains("edit_trip_list"))
        #expect(ToolCatalog.spec("make_trip_list") == nil && ToolCatalog.spec("edit_trip_list") == nil)
        #expect(ToolCatalog.validate(ToolCall(id: CallID("x")!, name: "make_trip_list", arguments: ["places": ["外滩"]])) == .unknownTool)
        // F-15b §62 item 1 (T-040zo): plan_trip replaced set_trip_plan in the catalog.
        #expect(TripPlanner.tools == ["plan_trip", "check_trip_plan", "trip_next", "trip_plans"])
        #expect(AsyncTool(name: "make_trip_list") == nil && AsyncTool(name: "edit_trip_list") == nil)
        // §62 item 13: set_trip_plan is no longer declared; its stop shape (with `near`) stays for the internal write
        // and check_trip_plan's draft.
        #expect(ToolCatalog.spec("set_trip_plan") == nil)
        #expect(ToolCatalog.tripPlanStop["properties"]?["near"]?["type"] == "string")
        // trip_next's text is unchanged (§55 item 12).
        #expect(LanguagePack.zh.tool.tripNextDescription.hasPrefix("按行程一站一站导航"))  // F-09b §14 item 3 (T-031s): rewritten as purpose / when / parameters / result; the rule stays. 
        // §56 item 5 (T-040zi) changed the 改行程 sentence (row 243); the version moved on with it.
        #expect((Int(AgentSetup.version.split(separator: ".").first ?? "") ?? 0) >= 10, "10.0.0 or later (§62)")
    }
}
