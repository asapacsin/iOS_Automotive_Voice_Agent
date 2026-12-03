import NovaKit
import NovaPorts

/// F-13 §17 item 7 (T-032e): the `NOT_PLAYING` advice for a preview, by the stage it failed at. The generated
/// Android table (`ToolFailureAdvice+Generated.swift`) is not used for previews: its 会员/版权 reason is false here.
/// F-27 §6 (T-096c): the words are the pack's `result.preview.*` (`zh` references here).
public enum PreviewAdvice {
    public static let network = LanguagePack.zh.result.previewNetwork
    public static let file = LanguagePack.zh.result.previewFile
    public static let engine = LanguagePack.zh.result.previewEngine

    /// `download_*`, `too_large`, `too_long` (§18 item 2), nil (still loading at 6 s) and `stopped` (not a driver-facing reason): network.
    public static func text(for failure: PreviewFailure?, pack: LanguagePack) -> String {
        switch failure {
        case .parse: pack.result.previewFile
        case .engine: pack.result.previewEngine
        case .downloadTimeout, .downloadNetwork, .downloadHTTP, .tooLarge, .tooLong, .stopped, nil: pack.result.previewNetwork
        }
    }
}
