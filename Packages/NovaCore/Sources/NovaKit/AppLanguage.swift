import Foundation

/// F-26 §9 (T-095g): the app language, English or 中文, chosen in the app's own 设置 picker and stored under
/// `app_language`. The App reads it once at launch and passes it to every part that needs it; a change applies at the
/// next launch (one language per run).
public enum AppLanguage: String, Sendable, Hashable, CaseIterable, Codable {
    case zh, en

    /// §9 item 1: the `UserDefaults` key of the choice.
    public static let defaultsKey = "app_language"

    /// §9 item 3: `"zh"` → 中文; no value or any other value → English, the default.
    public static func resolve(stored: String?) -> AppLanguage {
        stored == AppLanguage.zh.rawValue ? .zh : .en
    }

    /// §9 item 4: the `.lproj` folder that holds this language's compiled String Catalog.
    public var lprojName: String {
        switch self {
        case .en: "en"
        case .zh: "zh-Hans"
        }
    }

    /// §9 item 4: this language's bundle inside `main`, so every catalog lookup can be made in the chosen language
    /// whatever iOS picked for the app. `main` itself when the folder is missing (unit tests, a build without it).
    public func bundle(in main: Bundle = .main) -> Bundle {
        main.path(forResource: lprojName, ofType: "lproj").flatMap(Bundle.init(path:)) ?? main
    }
}
