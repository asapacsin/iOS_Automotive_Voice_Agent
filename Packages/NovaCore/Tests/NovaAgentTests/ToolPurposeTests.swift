import Testing
@testable import NovaAgent
@testable import NovaTools

/// F-12 §18 rows 1–2 and §19 row 1.
@Suite("Tool purpose (F-12 §18, §19)")
struct ToolPurposeTests {
    static func model(_ name: String) -> String? {
        ToolCatalog.declarations.first { $0.name == name }?.description
    }
    /// The Android text, before the iOS purpose sentence (F-12 §18 item 1).
    static func android(_ name: String) -> String? {
        ToolCatalog.generatedSpecs.first { $0.name == name }?.declaration.description
    }

    @Test("§18 row 1: window and climate begin with the purpose; the rest of the window text is Android's")
    func modelDeclarations() throws {
        // F-09b §14 item 3 (T-031r): the iOS text replaces Android's; the purpose still comes first.
        let window = try #require(Self.model("control_window"))
        #expect(window.hasPrefix("控制车窗（模拟）。用途：开窗换入车外空气、散掉车内异味；关窗隔绝噪音和车外空气"))
        let climate = try #require(Self.model("control_climate"))
        #expect(climate.hasPrefix("控制空调（模拟）。用途："))
        #expect(!climate.contains("「"))
        #expect(!window.contains("闷") && !climate.contains("闷") && !window.contains("虫") && !climate.contains("虫"))
    }

    @Test("F-09b §3 item 3, §12 item 4: rule 5 rewritten; the sleepy sentence is §12's, not F-12 §20's silence")
    func sleepyRule() {
        // F-09b §14 item 7 (T-031q): rule 5 is gone; the base holds none of its phrases.
        let rule = PersonaInstruction.base
        #expect(!rule.contains("不要说话，不回应"))
        #expect(!rule.contains("提神") && !rule.contains("有异味、困"))
        #expect(!PersonaInstruction.base.contains("车内场景（有蚊子、闷）"))
        #expect(!PersonaInstruction.base.contains("闷、困"))
        #expect(!PersonaInstruction.base.contains("有点热、太热了：调低一度温度"))
        #expect(!PersonaInstruction.base.contains("座位有点高：座椅降低一级。"))  // §14 item 7
    }
}
