import NovaKit
import NovaPorts
import NovaVoice

/// F-05 §15 item 1 (T-016q): 设置 「语音模型」, the realtime model her session talks to. Stored on the phone; it takes
/// effect at the next connect. Gemini is the default; a Qwen choice needs the 百炼 key saved for search (F-18 §40).
/// Pure.
public enum VoiceModel: String, Sendable, Hashable, CaseIterable {
    case geminiLive = "gemini-3.8-live"
    case qwenFlash = "qwen-audio-3.1-realtime-flash"
    case qwenPlus = "qwen-audio-3.1-realtime-plus"

    public static let settingsKey = SettingsKey.voiceModel
    public static let `default` = VoiceModel.geminiLive
    /// Item 1: the row says a change applies from the next connect.
    public static let nextConnectNote = LanguagePack.zh.settings.appliesNextConnection
    /// Item 1: why a Qwen choice is shown disabled.
    public static let qwenKeyMissingMessage = LanguagePack.zh.settings.firstEnterABailian
    // T-096i left: the two zh statics above stay for the App's VoiceModelSection until it passes its pack.

    /// Item 1 in the run's pack (F-27 §4 item 2, T-096i).
    public static func nextConnectNote(pack: LanguagePack) -> String { pack.settings.appliesNextConnection }

    /// The 设置 label.
    public var label: String {
        switch self {
        case .geminiLive: "Gemini 3.8 Live"
        case .qwenFlash: "Qwen Audio 3.1 Flash"
        case .qwenPlus: "Qwen Audio 3.1 Plus"
        }
    }

    public var isQwen: Bool { self != .geminiLive }

    /// F-05 §15 item 5: Gemini runs background tools (NON_BLOCKING); Qwen has none.
    public var backgroundTools: Bool { !isQwen }
    /// F-05 §15 item 5: Gemini resumes a dropped session; Qwen reconnects fresh with the summary note.
    public var resumes: Bool { !isQwen }
    /// F-07 §18 item 5 (T-020e): the `voice source=` of the timing line.
    public var timingSource: String { isQwen ? GeminiVoiceLine.qwenSource : GeminiVoiceLine.geminiSource }

    /// The model id sent to the provider and written as the record header's `voiceModel` (item 6).
    public var modelID: String { rawValue }

    /// Item 1 (T-016r): Gemini always; a Qwen choice only with the 百炼 key saved (no API Host is used or needed).
    public func isAvailable(qwenKeySaved: Bool) -> Bool {
        !isQwen || qwenKeySaved
    }

    /// The disabled row's text, or nil when the choice can be picked.
    public func disabledReason(qwenKeySaved: Bool) -> String? {
        isAvailable(qwenKeySaved: qwenKeySaved) ? nil : Self.qwenKeyMissingMessage
    }

    /// The disabled row's text in the run's pack, or nil when the choice can be picked (T-096i).
    public func disabledReason(qwenKeySaved: Bool, pack: LanguagePack) -> String? {
        isAvailable(qwenKeySaved: qwenKeySaved) ? nil : pack.settings.firstEnterABailian
    }

    /// The saved choice; unset or unknown reads as the default.
    public static func saved(in settings: any SettingsStore) -> VoiceModel {
        settings.string(settingsKey).flatMap(VoiceModel.init(rawValue:)) ?? .default
    }

    /// The model a session connects with: the saved choice, or Gemini when a saved Qwen choice is no longer available
    /// (its key was removed after it was picked).
    public static func effective(in settings: any SettingsStore, qwenKeySaved: Bool) -> VoiceModel {
        let choice = saved(in: settings)
        return choice.isAvailable(qwenKeySaved: qwenKeySaved) ? choice : .default
    }
}
