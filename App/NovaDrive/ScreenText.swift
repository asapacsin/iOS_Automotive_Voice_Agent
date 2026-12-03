import Foundation

/// F-26 §5 item 2 (T-095a): a fixed text a package gives the screen (a chip, a note, a picker label), shown in the
/// app language from its `Localizable.xcstrings` entry. F-27 (T-096e): the catalog is generated from the packs' `screen.json`
/// and keyed by id; a package's fixed Chinese text (not moved to the pack yet) finds its id in `ids`
/// (`ScreenText+Generated.swift`), and an id is looked up as it is. A text with no entry (a name, a value) is shown as it is.
enum ScreenText {
    static func localized(_ text: String) -> String {
        String(localized: String.LocalizationValue(ids[text] ?? text), bundle: L10n.bundle)
    }
}
