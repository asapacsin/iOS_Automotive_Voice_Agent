import Foundation
import Testing
@testable import NovaKit

/// F-26 §5 items 1-2 (T-095a): the app language and the Phrasebook.
@Suite("T-095a F-26 app language and Phrasebook")
struct AppLanguageTests {
    @Test("T-095g F-26 row 28: app_language absent, en, zh, ja, empty give AppLanguage en, en, zh, en, en")
    func row28() {
        #expect(AppLanguage.resolve(stored: nil) == .en)
        #expect(AppLanguage.resolve(stored: "en") == .en)
        #expect(AppLanguage.resolve(stored: "zh") == .zh)
        #expect(AppLanguage.resolve(stored: "ja") == .en)
        #expect(AppLanguage.resolve(stored: "") == .en)
        #expect(AppLanguage.defaultsKey == "app_language")
    }

    @Test("T-095g F-26 §9 item 4: the bundle is the language's lproj folder, the main bundle when it is missing")
    func bundle() throws {
        #expect(AppLanguage.en.lproj == "en" && AppLanguage.zh.lproj == "zh-Hans")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lang-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("zh-Hans.lproj"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let main = try #require(Bundle(path: dir.path))
        #expect(AppLanguage.zh.bundle(in: main).bundlePath.hasSuffix("zh-Hans.lproj"))
        #expect(AppLanguage.en.bundle(in: main).bundlePath == main.bundlePath)
    }

    @Test("T-095a F-26 row 3: every Phrasebook entry has both languages (the initializer requires both; none empty or Chinese in en)")
    func row3() {
        let all: [Phrase] = [
            Phrasebook.unplaced, Phrasebook.mapStatus(status: "暂停营业"), Phrasebook.tagHotel, Phrasebook.tagAirport, Phrasebook.tagRental,
            Phrasebook.emptyDay, Phrasebook.borderCard, Phrasebook.venueMissing, Phrasebook.datesMissing, Phrasebook.startsAt(time: "19:30"),
            Phrasebook.imageNotFound, Phrasebook.webImage, Phrasebook.tripFind, Phrasebook.tripCheck, Phrasebook.tripTimes,
            Phrasebook.outOfArea(2), Phrasebook.tripEdit, Phrasebook.tripFinding(name: "A"), Phrasebook.tripAdded(["A", "B"]),
            Phrasebook.tripUpdated, Phrasebook.tripNotSaved(line: "x"), Phrasebook.tripChecking, Phrasebook.handedOver,
            Phrasebook.tripPlanning, Phrasebook.tripCounting(1), Phrasebook.tripRevising(2), Phrasebook.lookingUp(what: "A"),
            Phrasebook.searching, Phrasebook.checkingWeather, Phrasebook.checking, Phrasebook.unclearDriverLine,
        ]
        for p in all {
            #expect(!p.zh.isEmpty && !p.en.isEmpty)
            // Values passed in (暂停营业) may be Chinese; the English words around them are not.
            let fixed = p.en.replacingOccurrences(of: "暂停营业", with: "")
            #expect(!fixed.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }, "\(p.en)")
            #expect(p.text(.zh) == p.zh && p.text(.en) == p.en)
        }
        #expect(Phrasebook.outOfArea(1).en == "1 place is out of range, replacing")
        #expect(Phrasebook.outOfArea(3).en == "3 places are out of range, replacing")
    }

    @Test("T-095a F-26 §5 item 2: a WorkProgressBoard shows phrase steps in its language")
    func board() {
        let board = WorkProgressBoard(clock: ManualClock(), language: .en)
        board.start(.trip, step: WorkProgress.tripPlanning, immediate: true)
        #expect(board.panel?.steps.map(\.title) == ["Planning the trip"])
        let zh = WorkProgressBoard(clock: ManualClock())
        zh.start(.trip, step: WorkProgress.tripPlanning, immediate: true)
        #expect(zh.panel?.steps.map(\.title) == ["正在规划行程"])
    }
}

@Suite("T-095a F-26 §5 item 2 driver line")
struct DriverLineLanguageTests {
    @Test("T-095a F-26 §5 item 2 (review): a hidden driver line shows 「(didn't catch that)」 in English")
    func hidden() {
        #expect(Phrasebook.unclearDriverLine.text(.en) == "(didn't catch that)")
    }
}
