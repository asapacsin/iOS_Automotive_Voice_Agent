import Testing
@testable import NovaKit

/// F-27 (T-096a): the generated language packs.
@Suite("T-096a F-27 language packs")
struct LanguagePackTests {
    /// Fixture values for placeholders: plain English words, so any Chinese in a rendered text comes from the pack.
    static func fixtures(_ names: [String]) -> [String: String] {
        Dictionary(uniqueKeysWithValues: names.map { ($0, "x\($0)") })
    }

    @Test("T-096a F-27 row 3: English sweep, every text and list of LanguagePack.en has no Chinese outside \"han\" entries")
    func row3() {
        let en = LanguagePack.en
        #expect(!LanguagePack.textPlaceholders.isEmpty)
        for (id, names) in LanguagePack.textPlaceholders where !en.hanIds.contains(id) {
            let text = en.text(id, Self.fixtures(names))
            #expect(!text.isEmpty && !LanguagePack.hasHan(text), "\(id): \(text)")
            #expect(!names.contains { text.contains("{\($0)}") }, "\(id): placeholder left in \(text)")
        }
        for id in LanguagePack.listIds where !en.hanIds.contains(id) {
            #expect(!en.list(id).isEmpty && !en.list(id).contains(where: LanguagePack.hasHan), "\(id)")
        }
        // The "han" entries: the bilingual Language row and (T-096b) the place tools' Chinese-name sentence; the sweep skips it on purpose.
        // T-096d: the trip planner's prompts stay Chinese in en until F-26 §3b's PC test (en/prompts/han.json).
        #expect(en.hanIds.filter { !$0.hasPrefix("prompt.tripPlanner") } == ["settings.language", "tool.navigateTo.description",
                                                                              "tool.showPlace.description", "tool.showOnMap.description"])
        #expect(en.hanIds.contains("prompt.tripPlanner") && !en.hanIds.contains("prompt.tripPlannerLanguage"))
    }

    @Test("T-096a F-27 row 12: every pack has every id; the app language picks its pack, a code without a folder gets en")
    func row12() {
        #expect(LanguagePack.all.map(\.code) == ["en", "zh"])
        for pack in LanguagePack.all {
            for id in LanguagePack.textPlaceholders.keys { #expect(pack.texts[id] != nil, "\(pack.code) \(id)") }
            for id in LanguagePack.listIds { #expect(pack.lists[id] != nil, "\(pack.code) \(id)") }
        }
        #expect(LanguagePack.of(.en) == .en && LanguagePack.of(.zh) == .zh)
        #expect(LanguagePack.named("fr") == nil)
        #expect(LanguagePack.en.alsoUnderstands == ["zh"] && LanguagePack.zh.alsoUnderstands == ["en", "ja"])
        #expect(LanguagePack.zh.settings.languageNextLaunch == "下次打开 NovaDrive 时切换为中文。请从多任务界面关闭后重新打开。")
        #expect(LanguagePack.en.settings.ok == "OK" && LanguagePack.zh.settings.ok == "好")
    }

    @Test("T-096a F-27 §3 item 2: placeholders fill in one pass; a value's braces and unknown braces stay")
    func placeholders() {
        let pack = LanguagePack(code: "en", name: "English", bcp47: "en-US", replyLanguage: "en", alsoUnderstands: [],
                                texts: ["note.tripState": "[System] Saved trip: {days} days from {start}. {json}"],
                                lists: ["phrase.stop": ["stop", "be quiet"]], hanIds: [])
        #expect(pack.text("note.tripState", ["days": "2", "start": "{days}"]) == "[System] Saved trip: 2 days from {days}. {json}")
        #expect(pack.list("phrase.stop") == ["stop", "be quiet"])
        #expect(pack.text("missing.id") == "missing.id")
    }

    @Test("T-096a F-27 §5 item 4: han-out is for Chinese in a pack that does not reply in Chinese")
    func hanOut() {
        #expect(LanguagePack.en.leaksHan("Go to 珠海站"))
        #expect(!LanguagePack.en.leaksHan("Go to Zhuhai Station"))
        #expect(!LanguagePack.zh.leaksHan("去珠海站"))
        #expect(HanOutKind.allCases.map(\.rawValue) == ["screen", "model", "prompt"])
    }
}
