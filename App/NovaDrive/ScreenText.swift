import Foundation

/// F-26 §5 item 2 (T-095a): a fixed text a package gives the screen (a chip, a note, a picker label), shown in the
/// app language from its `Localizable.xcstrings` entry, whose key is the Chinese text itself. A text with no entry
/// (a name, a value) is shown as it is.
enum ScreenText {
    static func localized(_ text: String) -> String {
        String(localized: String.LocalizationValue(text), bundle: L10n.bundle)
    }
}
