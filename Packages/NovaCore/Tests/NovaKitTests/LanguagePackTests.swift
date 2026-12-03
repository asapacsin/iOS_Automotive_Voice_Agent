import Testing
@testable import NovaKit

/// F-27 (T-096a): the generated packs, the English sweep and `han-out`.
@Suite("T-096a F-27 language packs")
struct LanguagePackTests {
    /// Fixture values for every placeholder: plain ASCII, so any Chinese left is the pack's.
    private static func filled(_ template: String) -> String {
        var out = template
        while let open = out.firstIndex(of: "{"), let close = out[open...].firstIndex(of: "}") {
            out.replaceSubrange(open...close, with: "X")
        }
        return out
    }

    @Test("T-096a F-27 row 3: English sweep - every en text, phrase and setting has no Chinese outside \"han\" entries")
    func row3EnglishSweep() {
        let en = LanguagePack.en
        for (id, template) in en.texts where !en.hanIDs.contains(id) {
            #expect(!HanOut.containsHan(Self.filled(template)), "en \(id): \(template)")
        }
        for (id, phrases) in en.phraseLists {
            #expect(!phrases.contains(where: HanOut.containsHan), "en \(id)")
        }
        // The "han" entries: the bilingual Language row (T-096e) and (T-096b) the place tools' Chinese-name sentence; the
        // sweep skips them on purpose.
        // T-096d: the trip planner's prompts stay Chinese in en until F-26 §3b's PC test (`#han:` first line).
        #expect(Set(en.hanIDs.filter { !$0.hasPrefix("prompt.trip_planner") }) == ["settings.language",
            "tool.navigateTo.description", "tool.showPlace.description", "tool.showOnMap.description"])
        #expect(en.hanIDs.contains("prompt.trip_planner") && !en.hanIDs.contains("prompt.trip_planner_language"))
    }

    @Test("T-096a F-27 row 1: both packs have the same ids (generated; the generator fails otherwise)")
    func row1SameIDs() {
        #expect(Set(LanguagePack.en.texts.keys) == Set(LanguagePack.zh.texts.keys))
        #expect(Set(LanguagePack.en.phraseLists.keys) == Set(LanguagePack.zh.phraseLists.keys))
        #expect(LanguagePack.of(.en).code == "en")
        #expect(LanguagePack.of(.zh).code == "zh")
    }

    @Test("T-096a F-27 §4 item 1: a placeholder text is a function that fills each {name}")
    func placeholders() {
        #expect(LanguagePack.en.progress.tripFinding(name: "Ruins of St. Paul's") == "Finding Ruins of St. Paul's")
        #expect(LanguagePack.zh.progress.tripFinding(name: "大三巴") == "正在找大三巴")
    }

    @Test("T-096a F-27 §4 item 3: English mode also understands the Chinese stop phrases")
    func alsoUnderstands() {
        let stop = LanguagePack.en.understood("phrase.stop")
        #expect(stop.first == "stop")
        #expect(stop.contains("别说了"))
        #expect(!LanguagePack.zh.understood("phrase.stop").isEmpty)
    }

    @Test("T-096a F-27 §5 item 4: han-out line only for Chinese sent under a pack that forbids it")
    func hanOut() {
        #expect(HanOut.line("Turn onto 人民东路", pack: .en, kind: .model, id: "result.x") == "han-out kind=model id=result.x")
        #expect(HanOut.line("Turn right", pack: .en, kind: .screen, id: "a.b") == nil)
        #expect(HanOut.line("人民东路", pack: .zh, kind: .prompt, id: "a.b") == nil)
    }
}
