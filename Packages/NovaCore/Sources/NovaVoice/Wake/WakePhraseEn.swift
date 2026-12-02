import NovaKit

/// F-26 §5 item 6 (T-095d): the English wake phrase 「Hey Nova」, as tokens of the English KWS model's `bpe.model`
/// (sherpa-onnx `text2token`; `scripts/gates/check_kws_tokens.py` checks them against `scripts/sherpa/kws-en-tokens.txt`).
/// Only the app language's spotter is loaded. Changing it is a spec change.
extension WakePhrase {
    public static let textEn = "Hey Nova"

    public static let formsEn: [Phrase] = [
        Phrase(text: "Hey Nova", tokens: ["▁HE", "Y", "▁NO", "V", "A"]),
    ]

    public static func forms(_ language: AppLanguage) -> [Phrase] { language == .en ? formsEn : forms }

    /// The keywords file of the app language's spotter.
    public static func keywordsFile(boost: Float, threshold: Float, language: AppLanguage) -> String {
        forms(language).enumerated()
            .map { "\($0.element.tokens.joined(separator: " ")) :\(boost) #\(threshold) @\(labelPrefix)\($0.offset)" }
            .joined(separator: "\n") + "\n"
    }
}
