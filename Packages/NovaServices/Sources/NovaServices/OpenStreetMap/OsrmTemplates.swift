import Foundation

/// F-15b §47 item 4, F-26 §5 item 8, F-27 §3 (T-096f): the osrm-text-instructions 0.15.0 translation files, copied
/// unchanged into `Resources/osrm/` (`zh-Hans.json` SHA-256 dbf51d08…, `en.json` SHA-256 22a9f759…; BSD-2-Clause,
/// `Resources/osrm/LICENSE`). The pack's `osrm.templates` names the file.
enum OsrmTemplates {
    static let version = "osrm-text-instructions 0.15.0"

    /// The text of `Resources/osrm/<name>.json`, or "" when it is not bundled.
    static func json(_ name: String) -> String {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "osrm"),
              let data = try? Data(contentsOf: url) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }
}
