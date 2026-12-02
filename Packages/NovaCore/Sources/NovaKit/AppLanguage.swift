import Foundation

/// F-26 §9 (T-095g): the app language, English or 中文, chosen in NovaDrive's own 设置 (`UserDefaults` key
/// `app_language`). The App reads it once at launch and passes it to every part that needs it.
public enum AppLanguage: String, Sendable, Hashable, CaseIterable, Codable {
    case zh, en

    /// §9 item 1: the `UserDefaults` key that holds `en` or `zh`.
    public static let defaultsKey = "app_language"

    /// §9 item 3: `"zh"` → `zh`, anything else (none, `"en"`, `"ja"`, `""`) → `en`.
    public static func resolve(stored: String?) -> AppLanguage {
        stored == AppLanguage.zh.rawValue ? .zh : .en
    }

    /// §9 item 4: the `.lproj` folder of this language in the app bundle.
    public var lproj: String { self == .en ? "en" : "zh-Hans" }

    /// §9 item 4: the app's `en.lproj` or `zh-Hans.lproj` bundle, passed to every catalog lookup (`Text(key, bundle:)`,
    /// `String(localized:bundle:)`). Falls back to `main` when the folder is missing (a test host without catalogs).
    public func bundle(in main: Bundle = .main) -> Bundle {
        main.path(forResource: lproj, ofType: "lproj").flatMap(Bundle.init(path:)) ?? main
    }

    /// §9 item 4: `bundle(in: .main)`.
    public var bundle: Bundle { bundle(in: .main) }
}
