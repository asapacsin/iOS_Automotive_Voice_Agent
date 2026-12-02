import Foundation
import NovaKit
import NovaPorts

/// F-01 §14 item 5 (T-060a): which wake engine the app uses. One constant selects it; iFlytek AIKit stays in the
/// app, unused, until the owner decides from the device rows (wake-word §14 rows 9–12).
public enum WakeEngineKind: String, Sendable, Hashable, CaseIterable {
    /// The bundled sherpa-onnx keyword spotter (`SherpaWakeEngine`): no account, no key.
    case sherpa
    /// iFlytek AIKit (`AIKitWakeEngine`): needs the three 讯飞 values in 设置.
    case iflytek

    /// The one switch (§14 item 5).
    public static let selected: WakeEngineKind = .sherpa

    public static let iflytekKeys: [CredentialKey] = [.iflytekAppID, .iflytekAPIKey, .iflytekAPISecret]

    /// Only iFlytek needs saved values before it can listen.
    public var needsKeys: Bool { self == .iflytek }

    /// 设置 does not show the fields of an engine that needs none (with sherpa: the three 讯飞 fields).
    public var hiddenKeys: Set<CredentialKey> { needsKeys ? [] : Set(Self.iflytekKeys) }
}

/// F-01 §14 item 2 (T-060a): the fixed wake phrase, as sherpa-onnx Mandarin KWS tokens. Two lines because 你好 is
/// usually said ní hǎo; both report one wake. `scripts/gates/check_kws_tokens.py` checks every token against the
/// bundled model's token list. Changing it is a spec change.
/// F-27 §4 item 1 (T-096f): the text and forms are the pack's `wake.text`, `wake.forms` and `wake.kwsTokens`
/// (`phrases.json`; en: 「Hey Nova」 as the English model's `bpe.model` pieces). Only the app language's spotter is loaded.
public enum WakePhrase {
    public typealias Phrase = StopPhrases.Phrase

    public static func text(pack: LanguagePack) -> String { pack.wake.text }
    public static func forms(pack: LanguagePack) -> [Phrase] { StopPhrases.phrases(pack.wake.forms, pack.wake.kwsTokens) }
    public static func forms(_ language: AppLanguage) -> [Phrase] { forms(pack: LanguagePack.of(language)) }

    /// The Mandarin phrase (the `zh` pack).
    public static var text: String { text(pack: .zh) }
    public static var forms: [Phrase] { forms(pack: .zh) }

    /// The keyword label prefix; a hit reports `wake<form index>`.
    static let labelPrefix = "wake"

    /// The sherpa-onnx keywords file of `pack`'s spotter: `tokens :boost #threshold @wake<index>` per form.
    public static func keywordsFile(boost: Float, threshold: Float, pack: LanguagePack) -> String {
        forms(pack: pack).enumerated()
            .map { "\($0.element.tokens.joined(separator: " ")) :\(boost) #\(threshold) @\(labelPrefix)\($0.offset)" }
            .joined(separator: "\n") + "\n"
    }

    public static func keywordsFile(boost: Float, threshold: Float, language: AppLanguage) -> String {
        keywordsFile(boost: boost, threshold: threshold, pack: LanguagePack.of(language))
    }

    public static func keywordsFile(boost: Float, threshold: Float) -> String {
        keywordsFile(boost: boost, threshold: threshold, pack: LanguagePack.zh)
    }

    /// The form a spotter hit names (`wake1` or `@wake1`), or nil for any other keyword.
    public static func form(ofKeyword keyword: String) -> Int? {
        var label = Substring(keyword.trimmingCharacters(in: .whitespaces))
        if label.hasPrefix("@") { label = label.dropFirst() }
        guard label.hasPrefix(labelPrefix), let index = Int(label.dropFirst(labelPrefix.count)),
              forms.indices.contains(index) else { return nil }
        return index
    }

    /// §14 item 8: the idle screen's line while the listener is armed.
    public static var hint: String { Phrasebook.wakeHint.text(.zh) }

    /// Shown only while armed and no session runs; not when wake is unavailable or off (never armed then).
    public static func hint(armed: Bool, sessionRunning: Bool) -> String? {
        armed && !sessionRunning ? hint : nil
    }

    /// F-26 §5 item 4 (T-095b): the hint in the app language, from the Phrasebook.
    public static func hint(armed: Bool, sessionRunning: Bool, language: AppLanguage) -> String? {
        armed && !sessionRunning ? Phrasebook.wakeHint.text(language) : nil
    }
}

/// §14 item 2: the two forms of one spoken 你好小诺 report one wake. After a hit, further hits within
/// `refractoryFrames` of audio are dropped (the spotter can match the other tone form on the same words).
public struct WakeHitFilter: Sendable {
    /// 1.5 s of 10 ms frames.
    public static let refractoryFrames = 150

    private var frames = 0
    private var lastHit: Int?

    public init() {}

    /// One frame went to the spotter.
    public mutating func frame() { frames += 1 }

    /// A spotter hit with its keyword label: true when it counts as a wake.
    public mutating func hit(_ keyword: String) -> Bool {
        guard WakePhrase.form(ofKeyword: keyword) != nil else { return false }
        if let lastHit, frames - lastHit < Self.refractoryFrames { return false }
        lastHit = frames
        return true
    }
}

