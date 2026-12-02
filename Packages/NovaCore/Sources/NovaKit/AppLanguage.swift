import Foundation

/// F-26 §5 item 1 (T-095a): the app language, 中文 or English, chosen in iOS Settings. The App resolves it once at
/// launch from `Bundle.main.preferredLocalizations` and passes it to every part that needs it (no global).
public enum AppLanguage: String, Sendable, Hashable, CaseIterable, Codable {
    case zh, en

    /// §5 item 1: `en…` → `en`, anything else (zh-Hans, ja, none) → `zh`, the development region.
    public static func resolve(preferredLocalizations: [String]) -> AppLanguage {
        guard let first = preferredLocalizations.first?.lowercased() else { return .zh }
        return first == "en" || first.hasPrefix("en-") || first.hasPrefix("en_") ? .en : .zh
    }
}
