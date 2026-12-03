import NovaKit

/// The fixed wait cues (`A/voice/WaitCues.kt`, SPEC-020), in the pack's words (`spoken.wait.*`, F-27 §6, T-096c).
/// They say she is working on it, never that anything is done (I-1).
public struct WaitCues: Sendable {
    let words: LanguagePack.SpokenTexts

    public init(pack: LanguagePack) { words = pack.spoken }

    public var progress: String { words.waitProgress }
    public var delay: String { words.waitDelay }
    public var stalled: String { words.waitStalled }
    public var stallFailed: String { words.waitStallFailed }
    public var resultOnScreen: String { words.waitResultOnScreen }
    public var reconnected: String { words.waitReconnected }
    public var ackAction: String { progress }
    public var ackChat: String { words.waitAckChat }
    public var providerSlow: String { words.waitProviderSlow }
    public var verifying: String { words.waitVerifying }
    public var stillWaiting: String { delay }
    public var toolRoute: String { words.waitToolRoute }
    public var toolQuery: String { words.waitToolQuery }
    public var toolMusic: String { words.waitToolMusic }
    public var toolCamera: String { words.waitToolCamera }
    public var toolDefault: String { words.waitToolDefault }

    public var all: [String] {
        [ackAction, ackChat, providerSlow, verifying, stillWaiting, toolRoute, toolQuery,
         toolMusic, toolCamera, toolDefault, stalled, stallFailed, resultOnScreen, reconnected]
    }

    public func toolPhrase(_ tool: String) -> String {
        switch tool {
        case "navigate_to", "choose_navigation_option": toolRoute
        case "query_live_info", "web_search": toolQuery
        case "play_music", "control_music": toolMusic
        case "describe_camera_view": toolCamera
        default: toolDefault
        }
    }

    /// The next threshold strictly after `elapsed` (3 s, 7 s, 12 s), or nil.
    public static func nextThreshold(after elapsed: NovaDuration, tuning: WaitCueTuning = WaitCueTuning()) -> NovaDuration? {
        [tuning.visualCue, tuning.spokenCue, tuning.delayLine].first { $0 > elapsed }
    }
}

/// A cue to show or speak: `visual` has no text.
public struct WaitCue: Sendable, Hashable {
    public enum Code: String, Sendable { case visual, progress, delay }
    public let code: Code
    public let text: String
}

/// One driver turn's wait-cue state (`WaitCueTurn`): from his end of speech until her reply is
/// audible. At most one visual, one progress and one delay line per turn.
public struct WaitCueTurn: Sendable {
    public private(set) var toolName: String?
    public private(set) var responseStarted = false
    public private(set) var toolOutstanding = false
    /// Her reply's words were queued or became audible: no cue may be spoken.
    public var replyUnderway = false
    /// The uplink segment looked like a cough or a knock (`SegmentVerdict.flagged`).
    public var suspiciousAudio = false
    public var stopped = false
    public private(set) var visualShown = false
    private var visualDone = false
    private var progressDone = false
    private var delayDone = false
    private let tuning: WaitCueTuning
    private let cues: WaitCues

    public init(pack: LanguagePack, tuning: WaitCueTuning = WaitCueTuning()) {
        self.tuning = tuning
        cues = WaitCues(pack: pack)
    }

    public mutating func onToolCall(_ name: String) {
        if toolName == nil { toolName = name }
        toolOutstanding = true
    }
    public mutating func onResponseStarted() { responseStarted = true; toolOutstanding = false }
    public mutating func onToolResultDelivered() { toolOutstanding = false }
    public mutating func clearVisual() { visualShown = false }

    /// The model answered, or the audio looked like speech.
    public var hasEvidence: Bool { responseStarted || toolName != nil || !suspiciousAudio }

    /// The cue due at `elapsed` (marking it used), or nil. Call repeatedly until nil.
    public mutating func due(_ elapsed: NovaDuration) -> WaitCue? {
        guard hasEvidence, !replyUnderway, !stopped else { return nil }
        if !visualDone && elapsed >= tuning.visualCue {
            visualDone = true
            visualShown = true
            return WaitCue(code: .visual, text: "")
        }
        if !progressDone && elapsed >= tuning.spokenCue {
            progressDone = true
            // A wake-up that already missed 7 s says the delay once, not progress and then delay.
            if elapsed < tuning.delayLine { return WaitCue(code: .progress, text: cues.progress) }
        }
        if !delayDone && elapsed >= tuning.delayLine {
            delayDone = true
            return WaitCue(code: .delay, text: cues.delay)
        }
        return nil
    }
}
