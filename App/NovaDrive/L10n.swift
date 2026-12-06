import Foundation
import NovaKit

/// F-26 §9 items 3-4 (T-095g): the app language of this run, read once from `app_language` at launch, and its
/// `.lproj` bundle. Every catalog lookup in the App passes `bundle: L10n.bundle`, so the screen is in the language
/// chosen in 设置 whatever iOS picked for the app. A change in 设置 applies at the next launch.
enum L10n {
    static let language = AppLanguage.resolve(stored: UserDefaults.standard.string(forKey: AppLanguage.defaultsKey))
    static let bundle = language.bundle()
    /// F-27 §4 item 2 (T-096i): the run's pack, picked once at launch with the language.
    static let pack = LanguagePack.of(language)
}
