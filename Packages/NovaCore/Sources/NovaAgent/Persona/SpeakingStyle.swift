import Foundation
import NovaKit
import NovaPorts
import NovaTools

/// F-21 persona behaviour of the shared `SpeakingStyle` (NovaPorts; raw values are the catalog's `style` enum).
extension SpeakingStyle {
    /// The tone saved in settings; anything unknown or missing reads as 正常 (default).
    public static func saved(in settings: any SettingsStore) -> SpeakingStyle {
        settings.string(SettingsKey.personaStyle).flatMap(SpeakingStyle.init(rawValue:)) ?? .default
    }

    /// The style block appended to the base instruction: the tone line and its rule, from the pack's `agent.json`
    /// (F-27 §6, T-096b).
    func block(_ pack: LanguagePack) -> String {
        let a = pack.agent
        switch self {
        case .default: return a.toneDefault(rule: a.toneRule)
        case .sweet: return a.toneSweet(rule: a.toneRule)
        case .tsundere: return a.toneTsundere(rule: a.toneRule)
        case .gentle: return a.toneGentle(rule: a.toneRule)
        case .lively: return a.toneLively(rule: a.toneRule)
        }
    }

    /// F-26 §5 item 4: `confirmation` in English.
    public var englishConfirmation: String {
        switch self {
        case .default: "Okay, from the next conversation I'll talk normally again."
        case .sweet: "Okay, from the next conversation I'll sound a little sweeter."
        case .tsundere: "Hmph, from the next conversation I'll be tsundere."
        case .gentle: "Okay, from the next conversation I'll speak more gently."
        case .lively: "Okay, from the next conversation I'll be full of energy!"
        }
    }

    /// F-21 §17 item 3 (T-034d): the one line she says; the tone starts with the next conversation, and no line
    /// promises a different voice or sound.
    public var confirmation: String {
        switch self {
        case .default: "好的，下次对话开始我恢复正常的说法。"
        case .sweet: "好呀，下次对话开始我说话甜一点。"
        case .tsundere: "哼，下次对话开始就换傲娇的说法。"
        case .gentle: "好的，下次对话开始我说话温柔一点。"
        case .lively: "好嘞，下次对话开始我说话元气一点！"
        }
    }
}

/// The session's system instruction: the base persona plus the style block (≤ 4000 characters).
public enum PersonaInstruction {
    public static let maxCharacters = 4000
    /// F-21 §14 item 6: the base is billed every turn. F-09b §14 item 2 (T-031q): re-measured after the four-part
    /// rewrite (recorded in STATUS).
    public static let maxBaseCharacters = 1079

    /// F-09b §14 item 2 (T-031q): four parts (who and where, what she has, how she decides, safety), written once
    /// from the §14 sources (OpenAI/Anthropic tool guidance, OpenAI Model Spec on clarifying, Google conversation
    /// design "Questions"). No driver phrase mapped to a tool, no fixed reply, no 「不要反问」: failures are fixed in a
    /// tool description or the facts given (§14 item 3), never by adding a sentence here. Supersedes rule 5 and the
    /// sleepy sentence (§14 item 7). F-27 §6 (T-096b): the text is the pack's `agent.base` with her name, the look-ups
    /// and the live-info sentence filled in; with search on (F-18 §15 item 3, §16 item 11; F-26 §8) the look-ups drop
    /// the weather and the live-info sentence is the search one.
    public static func base(_ pack: LanguagePack, webSearch: Bool) -> String {
        let a = pack.agent
        return a.base(name: a.name, lookUps: webSearch ? a.lookUpsSearch : a.lookUps,
                      liveInfo: webSearch ? a.liveInfoSearch : a.liveInfo)
    }

    /// The Chinese base with search off, the reference the older tests measure.
    public static var base: String { base(.zh, webSearch: false) }

    /// Only the style block is truncated; the base (with its tool rules) is never cut.
    public static func build(base: String, style: SpeakingStyle, pack: LanguagePack) -> String {
        let separator = "\n"
        let room = maxCharacters - base.count - separator.count
        guard room > 0 else { return base }
        return base + separator + String(style.block(pack).prefix(room))
    }

    /// The session's whole instruction.
    public static func instruction(_ pack: LanguagePack, webSearch: Bool, style: SpeakingStyle) -> String {
        build(base: base(pack, webSearch: webSearch), style: style, pack: pack)
    }
}

/// `set_speaking_style` (`A/tools/SpeechDomain.kt:13`): saves the tone, which the next session start
/// reads into the system instruction. Lives in NovaAgent because `SettingsKey` does.
public struct SpeakingStyleHandler: ToolExecutor {
    public static let tool = "set_speaking_style"
    private let settings: any SettingsStore

    public init(settings: any SettingsStore) { self.settings = settings }

    public func execute(_ call: ToolCall) async -> ToolResult {
        guard let raw = call.arguments["style"]?.stringValue, let style = SpeakingStyle(rawValue: raw) else {
            return ToolDispatcher.failure(.styleNotAllowed)
        }
        settings.set(style.rawValue, for: SettingsKey.personaStyle)
        // The catalog description tells the model to answer from `instruction`; `next` matches the other tools.
        // F-21 §17 item 3: nothing is sent to Gemini mid-session, so the line says the tone starts next time.
        // F-26 §5 item 4 (T-095b): the line in the app language.
        let reply = "只说这一句：" + style.confirmation
        let line = call.language == .en ? "Say only this line: " + style.englishConfirmation : reply
        return .success(["style": .string(style.rawValue), "instruction": .string(line), "next": .string(line)])
    }
}
