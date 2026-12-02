import Foundation
import NovaKit
import SwiftUI

/// F-26 §9 items 1-4 (T-095g): the app language is NovaDrive's own choice, read once per run from `app_language`, and
/// every catalog lookup passes its `.lproj` bundle (`Bundle.app`). A change in 设置 applies at the next launch.
extension AppLanguage {
    /// §9 items 2-3: read once at launch; a change made in 设置 during this run is not seen until the next one.
    static let launch = AppLanguage.resolve(stored: UserDefaults.standard.string(forKey: AppLanguage.defaultsKey))
}

extension Bundle {
    /// §9 item 4: the bundle of this run's language, for `Text(key, bundle: .app)` and `String(localized:bundle: .app)`.
    static var app: Bundle { AppLanguage.launch.bundle }
}

// §9 item 4: SwiftUI's `Button`, `Toggle`, `Label`, `Picker`, `Section` and `LabeledContent` take a catalog key but no
// bundle; these initialisers build the same view with a `Text(key, bundle:)` label.

extension Button where Label == Text {
    init(_ key: LocalizedStringKey, bundle: Bundle, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.init(role: role, action: action) { Text(key, bundle: bundle) }
    }
}

extension Toggle where Label == Text {
    init(_ key: LocalizedStringKey, bundle: Bundle, isOn: Binding<Bool>) {
        self.init(isOn: isOn) { Text(key, bundle: bundle) }
    }
}

extension SwiftUI.Label where Title == Text, Icon == Image {
    init(_ key: LocalizedStringKey, bundle: Bundle, systemImage: String) {
        self.init { Text(key, bundle: bundle) } icon: { Image(systemName: systemImage) }
    }
}

extension Picker where Label == Text {
    init(_ key: LocalizedStringKey, bundle: Bundle, selection: Binding<SelectionValue>, @ViewBuilder content: () -> Content) {
        self.init(selection: selection, content: content) { Text(key, bundle: bundle) }
    }
}

extension Section where Parent == Text, Content: View, Footer == EmptyView {
    init(_ key: LocalizedStringKey, bundle: Bundle, @ViewBuilder content: () -> Content) {
        self.init(content: content) { Text(key, bundle: bundle) }
    }
}

extension LabeledContent where Label == Text, Content == Text {
    init<S: StringProtocol>(_ key: LocalizedStringKey, bundle: Bundle, value: S) {
        self.init { Text(value) } label: { Text(key, bundle: bundle) }
    }
}
