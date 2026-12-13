import Foundation
import NovaKit
import NovaPorts

/// `A/voice/TranscriptText.kt`: drops whitespace runs that touch CJK characters or CJK / full-width
/// punctuation (Gemini character-spaces transcripts: 「帮 我 把 天 窗 打 开 。」); Latin spacing stays.
public enum TranscriptText {
    private static let spaceAtCJK = ICURegex(#"(?<=[\u3000-\u303F\u4E00-\u9FFF\uFF00-\uFFEF])[\s\u3000]+|[\s\u3000]+(?=[\u3000-\u303F\u4E00-\u9FFF\uFF00-\uFFEF])"#)

    public static func normalize(_ text: String) -> String {
        spaceAtCJK.replace(text, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// What the guards may read, all of it inside AgentCore (ios-architecture §8): app state and timing. F-05a §6
/// (owner rule 2026-10-29): **never the driver's transcript** — Gemini hears the audio and its tool call is the
/// decision; the transcript is for the screen only.
public struct GuardContext: Sendable, Hashable {
    /// Speech onsets so far: the driver turn being answered (repeat-in-turn); 0 before the first.
    public var turn: Int
    /// Utterances the uplink gate closed so far (F-04a `activityEnd`), counted from audio, never from text.
    public var closedTurns: Int
    public var now: NovaInstant
    /// `navigatingNow()`: a route is being driven.
    public var navigating: Bool
    /// `guidanceRunningNow()`: guidance itself runs (no pre-guidance phase).
    public var guidanceRunning: Bool
    /// A destination or route list waits for a choice.
    public var listOpen: Bool
    /// Saved places that are set (`SavedPlaces`); nil when AgentCore does not know them, in which case
    /// the navigation executor decides 家/公司 itself from the store.
    public var savedPlaces: Set<PlaceSlot>?
    /// The call came from a tap on the screen (I-6): the tap itself is the request.
    public var fromTap: Bool

    public init(turn: Int = 0, closedTurns: Int = 0, now: NovaInstant = .zero, navigating: Bool = false,
                guidanceRunning: Bool = false, listOpen: Bool = false, savedPlaces: Set<PlaceSlot>? = nil,
                fromTap: Bool = false) {
        self.turn = turn
        self.closedTurns = closedTurns
        self.now = now
        self.navigating = navigating
        self.guidanceRunning = guidanceRunning
        self.listOpen = listOpen
        self.savedPlaces = savedPlaces
        self.fromTap = fromTap
    }
}

/// `A/nav/SavedPlaces.kt` slots.
public enum PlaceSlot: String, Sendable, Hashable, CaseIterable {
    case home, work

    /// F-27 §4 item 3 (T-096f): the driver's words of every pack (`place.homeTerms`, `place.workTerms`,
    /// `place.slotFillers` in phrases.json); fillers keep their pack order, punctuation last.
    static let homeTerms = LanguagePack.understood { $0.place.homeTerms }
    static let workTerms = LanguagePack.understood { $0.place.workTerms }
    // T-096i: understanding only: punctuation stripped from what the driver said, never shown.
    static let stripped = LanguagePack.understood { $0.place.slotFillers } + ["。", "，", "！", "!", "?", "？", " "]

    /// `SavedPlaces.slotFor`: the whole utterance after filler is removed, never a substring
    /// (「家乐福」 is a supermarket).
    public static func slot(for spoken: String) -> PlaceSlot? {
        let core = strip(spoken)
        if core.isEmpty { return nil }
        if homeTerms.contains(where: { $0.caseInsensitiveCompare(core) == .orderedSame }) { return .home }
        if workTerms.contains(where: { $0.caseInsensitiveCompare(core) == .orderedSame }) { return .work }
        return nil
    }

    private static func strip(_ spoken: String) -> String {
        var text = spoken.trimmingCharacters(in: .whitespacesAndNewlines)
        var changed = true
        while changed {
            changed = false
            for token in stripped {
                if text.count > token.count, text.lowercased().hasPrefix(token.lowercased()) {
                    text = String(text.dropFirst(token.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                    changed = true
                }
                if text.count > token.count, text.lowercased().hasSuffix(token.lowercased()) {
                    text = String(text.dropLast(token.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                    changed = true
                }
            }
        }
        return text
    }
}

/// Whether a validated call may run (F-09, revised by F-05a §6). Each returns a code, or nil to let the call
/// through. Code, not prompt (I-11). The Android guards that read the driver's words (P56 sunroof, P57 driver-side
/// window, P61 nearby question, P66 speech output, vague exit, ambiguous referent, named media) are superseded:
/// a bad transcript must not veto a correct call. What they protected now comes from arguments, state and timing:
/// a named song cannot reach `control_music` (its only field is `action`; `play_music` takes titles), sunroof and
/// the other parts have no tool, a place asked for while guiding is listed over the route (NavigationController),
/// and ending the guidance runs on the call with no confirmation (T-016e).
public enum ToolCallGuards {
    static let temperatureOrFan: Set<String> = ["adjust_temperature", "set_temperature", "adjust_fan", "set_fan"]

    /// 「回家」 with no home saved: refuse rather than search for 家 (`savedPlaceMissing`). Reads the argument.
    public static func savedPlaceMissing(_ call: ToolCall, _ c: GuardContext) -> ToolErrorCode? {
        guard call.name == "navigate_to", let destination = call.arguments["destination"]?.stringValue,
              let saved = c.savedPlaces, let slot = PlaceSlot.slot(for: destination), !saved.contains(slot) else { return nil }
        return slot == .home ? .homeNotSet : .workNotSet
    }

    /// A temperature or fan change that succeeded with the climate off: say so, do not switch it on.
    public static func withPowerAdvice(_ call: ToolCall, _ result: ToolResult) -> ToolResult {
        guard result.ok, result.data["power_on"] == .bool(false),
              let action = call.arguments["action"]?.stringValue, temperatureOrFan.contains(action) else { return result }
        return ToolResult(ok: true, code: nil, data: result.data, advice: ToolFailureAdvice.climateOffNext)
    }
}

/// Small ICU-regex wrapper (Foundation only, as NovaCore allows).
struct ICURegex: @unchecked Sendable, Hashable {
    // NSRegularExpression is immutable and documented thread-safe.
    let pattern: String
    private let regex: NSRegularExpression

    init(_ pattern: String) {
        self.pattern = pattern
        // Patterns are compile-time constants covered by the guard tests; a bad one must fail loudly.
        // swiftlint:disable:next force_try
        regex = try! NSRegularExpression(pattern: pattern)
    }

    func matches(_ text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    func replace(_ text: String, with template: String) -> String {
        regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }

    static func == (a: ICURegex, b: ICURegex) -> Bool { a.pattern == b.pattern }
    func hash(into h: inout Hasher) { h.combine(pattern) }
}
