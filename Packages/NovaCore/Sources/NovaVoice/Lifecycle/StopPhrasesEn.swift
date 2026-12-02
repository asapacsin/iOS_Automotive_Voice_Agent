import NovaKit

/// F-26 §5 item 6 (T-095d): the English stop phrases, as tokens of the English KWS model's `bpe.model` (sherpa-onnx
/// `text2token`; checked by `scripts/gates/check_kws_tokens.py` against `scripts/sherpa/kws-en-tokens.txt`). A hit's
/// label indexes this list in English mode. Changing it is a spec change.
extension StopPhrases {
    public static let allEn: [Phrase] = [
        Phrase(text: "stop", tokens: ["▁ST", "O", "P"]),
        Phrase(text: "stop talking", tokens: ["▁ST", "O", "P", "▁TALK", "ING"]),
        Phrase(text: "be quiet", tokens: ["▁BE", "▁QU", "I", "ET"]),
        Phrase(text: "shut up", tokens: ["▁S", "H", "U", "T", "▁UP"]),
        Phrase(text: "that's enough", tokens: ["▁THAT", "'", "S", "▁EN", "O", "UGH"]),
    ]

    public static func all(_ language: AppLanguage) -> [Phrase] { language == .en ? allEn : all }

    /// The keywords file of the app language's spotter (`tokens @label`, the label indexing `all(language)`).
    public static func keywordsFile(_ language: AppLanguage) -> String {
        all(language).enumerated().map { "\($0.element.tokens.joined(separator: " ")) @\($0.offset)" }
            .joined(separator: "\n") + "\n"
    }
}
