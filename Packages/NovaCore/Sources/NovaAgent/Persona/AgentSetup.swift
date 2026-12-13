import Foundation
import NovaKit
import NovaNav
import NovaPorts
import NovaTools
import NovaVoice

/// F-09b §15 (T-031y): what shapes her behaviour, in a fixed order, with a version from
/// specs/contracts/agent-versions.md and a fingerprint computed from the texts actually sent.
/// Not in it: audio, UI, network and log code, keys (item 1).
public struct AgentSetup: Sendable, Hashable {
    /// Item 3: equals the newest row of specs/contracts/agent-versions.md.
    public static let version = "16.3.0"

    /// One session's settings that change what is sent (item 1). Comfort mode has one value ("model"). F-26 §5 item 3
    /// (T-095b): the app language is a dimension; Chinese keeps the names it always had, English parts start `en.`.
    public struct Settings: Sendable, Hashable {
        public var style: SpeakingStyle
        public var webSearch: Bool
        public var language: AppLanguage
        public init(style: SpeakingStyle, webSearch: Bool, language: AppLanguage = .zh) {
            self.style = style
            self.webSearch = webSearch
            self.language = language
        }
        public var label: String { (language == .en ? "en." : "") + "\(style.rawValue).\(webSearch ? "search" : "nosearch")" }
        public static var all: [Settings] {
            AppLanguage.allCases.flatMap { l in
                SpeakingStyle.allCases.flatMap { s in [false, true].map { Settings(style: s, webSearch: $0, language: l) } }
            }
        }
    }

    public struct Part: Sendable, Hashable {
        public let name: String
        public let text: String
    }

    public let parts: [Part]

    /// Item 1 for one session's settings, in order: model, base instruction as sent, tools, note templates, tuning.
    public init(_ settings: Settings, model: String = SessionConfig.defaultModel) {
        let tag = settings.label
        var parts = [Part(name: "model", text: model)]
        // F-27 §6 (T-096b): the setup of a language is built from that language's pack.
        let pack = LanguagePack.of(settings.language)
        let instruction = PersonaInstruction.instruction(pack, webSearch: settings.webSearch, style: settings.style)
        parts.append(Part(name: "base.\(tag)", text: instruction))
        let lang = settings.language == .en ? "en." : ""
        // Part names are identifiers (`tool.en.search.<tool>.description`), not text.
        let search = settings.webSearch ? "search" : "nosearch"
        for tool in ToolCatalog.declarations(webSearch: settings.webSearch, pack: pack) {
            let prefix = "tool.\(lang)\(search).\(tool.name)"
            parts.append(Part(name: prefix + ".description", text: tool.description))
            parts.append(Part(name: prefix + ".schema", text: Self.canonical(tool.parametersJSONSchema)))
        }
        for (name, text) in Self.noteTemplates(settings.language) { parts.append(Part(name: "note.\(lang)\(name)", text: text)) }
        for (name, value) in Self.tuning { parts.append(Part(name: "tuning.\(name)", text: value)) }
        self.parts = parts
    }

    /// All settings combined (the test's `agentSetupHash`): every part once, by name.
    public static func combined() -> [Part] {
        var seen: Set<String> = []
        var out: [Part] = []
        for s in Settings.all {
            for p in AgentSetup(s).parts where seen.insert(p.name).inserted { out.append(p) }
        }
        return out
    }

    /// Item 2: SHA-256 over the parts as UTF-8, each `name`, a unit separator, the text, a record separator; first
    /// 12 hex characters.
    public static func hash(_ parts: [Part]) -> String {
        let joined = parts.map { $0.name + "\u{1F}" + $0.text + "\u{1E}" }.joined()
        return String(SHA256Digest.hex(joined).prefix(12))
    }

    /// The session's `agentHash`.
    public var hash: String { Self.hash(parts) }

    /// The setup's `agentSetupHash`.
    public static var setupHash: String { hash(combined()) }

    /// The `[系统]` note templates with their variable parts as placeholders (item 1).
    public static var noteTemplates: [(String, String)] { noteTemplates(.zh) }

    /// F-26 §5 item 3 (T-095b), F-27 §6 (T-096b): the templates in the app language's pack; every `[系统]` note the
    /// app builds, the trip state line included, comes from that pack's `agent.json` (`note.*`, `correction.*`), so an
    /// English session reads `[System]` notes. Only the values filled in (stop names, the driver's words) are as given.
    public static func noteTemplates(_ l: AppLanguage) -> [(String, String)] {
        let pack = LanguagePack.of(l)
        var out = CorrectionReason.allCases.map { ("correction.\($0.rawValue)", $0.instruction(pack)) }
        out.append(("correction.wrongLanguageHeard", CorrectionReason.wrongLanguage(heard: "<words>", pack: pack)))
        // F-27 §4 item 5 (T-096h): only a pack that forbids Chinese replies sends these (Chinese parts unchanged).
        if pack.forbidsHan {
            out.append(("correction.replyLanguage", CorrectionReason.replyLanguage(pack)))
            out.append(("correction.replyLanguageHeard", CorrectionReason.replyLanguage(heard: "<words>", pack: pack)))
        }
        out.append(("summary", ExchangeMemory.summaryText(ExchangeMemory.summaryLine(driver: "<driver>", reply: "<reply>",
                                                                                       tools: ["<tool>", "<tool>"], language: l),
                                                          language: l)))
        out.append(("summaryNoTools", ExchangeMemory.summaryLine(driver: "<driver>", reply: "<reply>", tools: [], language: l)))
        // Both branches of every conditional part (review of T-031y): off/on, playing or not, speed known or not.
        out.append(("carState", CarStateSnapshot(acOn: false, temperatureC: 0, fanLevel: 0, windows: [:], driverSeat: 0,
                                                 musicPlaying: false, speedKmh: nil).note(l)))
        out.append(("carStateOn", CarStateSnapshot(acOn: true, temperatureC: 0.5, fanLevel: 0, windows: [:], driverSeat: 0,
                                                   musicPlaying: true, speedKmh: 0).note(l)))
        out.append(("destination", AgentState.destinationNote("<name>", language: l)))
        out.append(("destinationNone", AgentState.destinationNote(nil, language: l)))
        out.append(("screenPick", AgentState.screenPickNote(tool: "<tool>", index: AgentState.screenPickIndex("<index>"),
                                                            result: "<result>", language: l)))
        out.append(("now", ContextSnapshot(place: ContextPlace(city: "<city>", district: "<district>"), onHighway: true,
                                           localTime: "<time>").note(l)))
        out.append(("nowOther", ContextSnapshot(place: nil, onHighway: false, localTime: "<time>").note(l)))
        out.append(("nowTrip", ContextSnapshot(place: ContextPlace(city: nil, district: nil, trip: "<trip>"), onHighway: nil,
                                               localTime: "<time>").note(l)))
        // F-09b §16 item 4 (T-031z): the 屏幕 line's text (all off, volume 0; only on/off and the number vary).
        out.append(("screen", ScreenState().line(l)))
        // F-18 §37 item 2: the 现在 note's running parts (T-095b review: in the app language).
        var running = ContextSnapshot(place: nil, onHighway: nil, localTime: "<time>")
        running.running = [Phrasebook.runningEvents(seconds: "<seconds>").text(l), Phrasebook.runningTrip.text(l)]
        out.append(("nowRunning", running.note(l)))
        out.append(("tripArrivedNext", TripPlanner.arrivedNextNote(index: "<n>", name: "<name>", next: "<next>",
                                                                   minutes: TripPlanner.minutesText("<minutes>")).text(l)))
        out.append(("tripArrivedHotel", TripPlanner.arrivedHotelNote(name: "<name>", nextDay: "<day>").text(l)))
        out.append(("tripArrivedDayDone", TripPlanner.arrivedDayDoneNote(index: "<n>", name: "<name>").text(l)))
        for (name, what) in [("Opened", TripPlanner.editOpened("<name>")), ("Removed", TripPlanner.editRemoved("<n>", "<name>")),
                             ("Moved", TripPlanner.editMoved("<from>", "<to>")),
                             ("Added", TripPlanner.editAdded("<name>"))] {
            out.append(("tripScreenEdit\(name)", TripPlanner.screenEditNote(what: what, count: "<count>").text(l)))
        }
        // F-15b §57 item 5 (T-040zj): the navigation button taps (replace the 去下一站 screen-edit note).
        out.append(("navTapNext", Phrasebook.navTapNext.text(l)))
        out.append(("navTapStop", Phrasebook.navTapStop.text(l)))
        // F-15b §72 item 3 (T-040zy review): the trip state line, with and without a start date and hotel.
        let note = pack.note
        out.append(("tripState", TripPlanJSON.stateText(
            count: "<n>", start: TripPlanJSON.startText(month: "<month>", day: "<day>", pack: pack),
            days: [TripPlanJSON.dayText("<d>", sights: "<stops>", hotel: "<hotel>", pack: pack),
                   TripPlanJSON.dayText("<d>", sights: "<stops>", hotel: nil, pack: pack)],
            screen: "<\(note.tripScreenOpen)|\(note.tripScreenClosed)>", pack: pack)))
        return out
    }

    /// Item 1: `Tuning` values she acts on, marked `// agentSetup` in Tuning.swift (a test keeps the two equal).
    /// None is marked yet (§14E's offer values are not built).
    public static let tuning: [(String, String)] = []

    /// F-26 §5 item 4 (T-095b): handoff results and late-result wrapper (results, not setup) stay out of the hash.

    /// Item 6: the record header lines after `app`.
    public func headerLines(model: String = SessionConfig.defaultModel) -> [String] {
        ["agentVersion \(Self.version)", "agentHash \(hash)", "model \(model)"]
    }

    /// Item 6: the session-start log line (no text, I-8).
    public func logLine(model: String = SessionConfig.defaultModel) -> String {
        "agent version=\(Self.version) hash=\(hash) model=\(model)"
    }

    static func canonical(_ v: JSONValue) -> String {
        (try? JSONValue.canonicalEncoder().encode(v)).map { String(decoding: $0, as: UTF8.self) } ?? "null"
    }
}
