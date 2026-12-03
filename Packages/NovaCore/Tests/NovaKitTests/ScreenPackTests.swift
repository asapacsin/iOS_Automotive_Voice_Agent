import Testing
@testable import NovaKit

/// F-27 §6 (T-096e): the screen texts come from the packs' `screen.json`; the Phrasebook's screen part is generated.
@Suite("T-096e F-27 screens from the packs")
struct ScreenPackTests {
    static let screenPrefixes = ["core.", "settings.", "drive.", "trip.", "speaker.", "tab.", "notice.", "connection.",
                                 "infoPlist."]

    @Test("T-096e F-27 row 10: English sweep, every screen text of the en pack has no Chinese outside \"han\" entries")
    func row10EnglishSweep() {
        let en = LanguagePack.en
        let screen = en.texts.filter { id, _ in Self.screenPrefixes.contains { id.hasPrefix($0) } }
        #expect(screen.count > 250)
        for (id, template) in screen where !en.hanIDs.contains(id) {
            // Placeholders filled with plain ASCII, so any Chinese left is the pack's.
            var text = template
            while let open = text.firstIndex(of: "{"), let close = text[open...].firstIndex(of: "}") {
                text.replaceSubrange(open...close, with: "X")
            }
            #expect(!text.isEmpty && !HanOut.containsHan(text), "\(id): \(text)")
        }
        // The generated Phrasebook phrases, built from values, in English.
        let built: [Phrase] = [
            Phrasebook.outOfArea(1), Phrasebook.outOfArea(4), Phrasebook.tripAdded(["A", "B"]), Phrasebook.tripCounting(2),
            Phrasebook.workMore("Searching…", count: 2), Phrasebook.climateChip(on: true, temperature: "22", fan: 3),
            Phrasebook.climateChip(on: false, temperature: "22", fan: 3), Phrasebook.seatChip(driver: false, level: 2),
            Phrasebook.windowsChipEach(1, 2, 3, 4), Phrasebook.hudRemaining(km: "3.2", minutes: 9), Phrasebook.hudMetres(80),
            Phrasebook.reconnecting, Phrasebook.wakeHint, Phrasebook.osrmAttribution,
        ] + Phrasebook.turnWords.values
        for p in built {
            #expect(!HanOut.containsHan(p.text(.en)) && !HanOut.containsHan(p.text(in: .en)), "\(p.en)")
        }
    }

    @Test("T-096e F-27 row 11: Chinese screen texts are byte-identical to the hand-written ones they replace")
    func row11ChineseUnchanged() {
        #expect(Phrasebook.tripAdded(["A", "B"]).zh == "已加入A、B")
        #expect(Phrasebook.tripAdded(["A", "B"]).en == "Added A, B")
        #expect(Phrasebook.outOfArea(1).zh == "1 个地方在范围外，正在换")
        #expect(Phrasebook.climateChip(on: true, temperature: "22", fan: 3).zh == "✓ 空调开 · 22°C · 风3")
        #expect(Phrasebook.climateChip(on: false, temperature: "22", fan: 3).en == "✓ A/C off · 22°C · fan 3")
        #expect(Phrasebook.windowsChipEach(1, 2, 3, 4).zh == "✓ 车窗 左前1% 右前2% 左后3% 右后4%")
        #expect(Phrasebook.hudRemaining(km: "3.2", minutes: 9).zh == "剩余 3.2 km · 9 分钟")
        #expect(Phrasebook.workMore("正在搜索…", count: 2).text(.zh) == "正在搜索… 等 2 项")
        #expect(Phrasebook.turnWords[15]?.zh == "到达目的地" && Phrasebook.turnWords.count == 15)
        #expect(Phrasebook.unclearDriverLine.text(.zh) == "（没听清）")
        #expect(LanguagePack.zh.settings.languageSwitchNotice == "下次打开 NovaDrive 时切换为中文。请从多任务界面关闭后重新打开。")
        #expect(LanguagePack.zh.tab.settings == "设置" && LanguagePack.en.tab.settings == "Settings")
    }

    @Test("T-096e: a hand-written Phrase falls back to English in a pack it has no text for; a pack phrase has every pack")
    func phraseFallback() {
        let fixed = Phrase(zh: "好", en: "OK")
        #expect(fixed.text(.zh) == "好" && fixed.text(.en) == "OK")
        #expect(Set(Phrasebook.tripEdit.texts.keys) == Set(LanguagePack.all.keys))
    }
}
