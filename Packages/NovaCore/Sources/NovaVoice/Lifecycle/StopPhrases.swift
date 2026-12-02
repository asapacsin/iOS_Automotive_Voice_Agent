import NovaKit
import NovaPorts

/// F-08 §14 item 1 (T-022a): the fixed stop set, listed once per pack. The keyword spotter gets `keywordsFile`; the
/// transcript check (`ListeningIntent`, `listen.shutUp`) holds the same texts. Changing it is a spec change.
/// F-27 §4 item 1 (T-096f): the texts and KWS token lines are the pack's `stop.phrases` and `stop.kwsTokens`
/// (`phrases.json`; zh: pinyin initials and tone-marked finals, 一 before a fourth tone read yí; en: the English
/// model's `bpe.model` pieces). `scripts/gates/check_kws_tokens.py` checks every token against the pack's model.
public enum StopPhrases {
    public struct Phrase: Sendable, Hashable {
        public let text: String
        /// sherpa-onnx KWS tokens of the pack's model, space separated in the keywords file.
        public let tokens: [String]
    }

    /// The pairs of `texts` and `kwsTokens` lines (same index; the pack check keeps the lengths equal).
    static func phrases(_ texts: [String], _ kwsTokens: [String]) -> [Phrase] {
        zip(texts, kwsTokens).map { Phrase(text: $0, tokens: $1.split(separator: " ").map(String.init)) }
    }

    /// The stop phrases of `pack`; a hit's label indexes this list.
    public static func all(pack: LanguagePack) -> [Phrase] { phrases(pack.stop.phrases, pack.stop.kwsTokens) }

    /// The Mandarin set (the `zh` pack).
    public static var all: [Phrase] { all(pack: .zh) }

    /// Mandarin initials of the KWS token set; every other token must be a final with its tone mark (or neutral).
    public static let initials: Set<String> = [
        "b", "p", "m", "f", "d", "t", "n", "l", "g", "k", "h", "j", "q", "x", "zh", "ch", "sh", "r", "z", "c", "s", "y", "w",
    ]

    /// One line per phrase, `tokens @label`, the label being the phrase's index (sherpa-onnx keywords file).
    public static var keywordsFile: String { keywordsFile(pack: .zh) }

    /// F-26 §5 item 6: the app language's set (only that language's spotter is loaded).
    public static func all(_ language: AppLanguage) -> [Phrase] { all(pack: LanguagePack.of(language)) }

    /// The keywords file of `pack`'s spotter (`tokens @label`, the label indexing `all(pack)`).
    public static func keywordsFile(pack: LanguagePack) -> String {
        all(pack: pack).enumerated().map { "\($0.element.tokens.joined(separator: " ")) @\($0.offset)" }
            .joined(separator: "\n") + "\n"
    }

    public static func keywordsFile(_ language: AppLanguage) -> String { keywordsFile(pack: LanguagePack.of(language)) }

    /// The index of a whole-utterance stop phrase, for the log; nil for the transcript check's extra phrases.
    public static func index(of utterance: String) -> Int? {
        // The same lead-in and courtesy stripping as the check itself (「小诺别说了」「别说了吧」).
        let phrase = ListeningIntent.normalise(utterance)
        return all.firstIndex { ListeningIntent.matches(phrase, [$0.text]) }
    }
}

/// F-08 §14 item 2: the on-phone keyword spotter (sherpa-onnx `KeywordSpotter` in NovaAsrSherpa).
public protocol StopPhraseSpotter: AnyObject {
    /// One capture frame; a hit when a stop phrase ended in it.
    func accept(_ frame: PCMFrame16k) -> StopPhraseHit?
    /// The playback window closed: forget the stream.
    func reset()
}

public struct StopPhraseHit: Sendable, Hashable {
    /// Index into `StopPhrases.all`.
    public let phrase: Int
    /// The spotter's confidence, 0–100, for the log.
    public let score: Int
    public init(phrase: Int, score: Int) {
        self.phrase = phrase
        self.score = score
    }
}

/// F-08 §14 item 3: the spotter hears frames only inside the gate's stop-phrase window (her reply plus its echo
/// tail); outside it, it is not fed and cannot fire.
public struct StopPhraseFeeder: Sendable {
    private var open = false
    public init() {}

    public mutating func frame(_ frame: PCMFrame16k, inWindow: Bool, spotter: any StopPhraseSpotter) -> StopPhraseHit? {
        guard inWindow else {
            if open { spotter.reset() }
            open = false
            return nil
        }
        open = true
        return spotter.accept(frame)
    }
}
