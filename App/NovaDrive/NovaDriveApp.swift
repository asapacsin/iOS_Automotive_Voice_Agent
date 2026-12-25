import NovaAgent
import NovaKit
import NovaPorts
import NovaRealtime
import OSLog
import NovaServices
import NovaTools
import SwiftUI
import UIKit

/// The app's tabs; `open_app` (F-25) switches between them.
enum AppTab: Hashable {
    case drive, vehicle, settings
}

/// Which tab is showing. Shared so a tool can switch it.
@MainActor
final class AppNavigation: ObservableObject {
    static let shared = AppNavigation()
    @Published var tab: AppTab = .drive
}

/// `open_app` (F-25) on the tab bar: switches, then reports the tab that is showing.
struct TabSurfaces: AppSurfacePort {
    func show(_ surface: AppSurface) async -> AppSurface? {
        await MainActor.run {
            AppNavigation.shared.tab = surface == .maps ? .drive : .settings
            switch AppNavigation.shared.tab {
            case .drive: return .maps
            case .settings: return .settings
            case .vehicle: return nil
            }
        }
    }
}

@main
struct NovaDriveApp: App {
    @StateObject private var navigation = AppNavigation.shared

    init() {
        // T-046zl: load shared routing state before Settings or app-open event searches can run. The store reports a
        // record it cannot read, so it logs through the same channel as the router's lines (§5 item 1).
        ModelCatalog.shared.setStore(DefaultsModelStore { line in RuntimeLog.agent.notice("\(line, privacy: .public)") })
        CallBudget.shared.setStore(DefaultsBudgetStore())
        CallBudget.shared.setLog { line in RuntimeLog.agent.notice("\(line, privacy: .public)") }
        QwenFallback.shared.setBudget(.shared)
        QwenFallback.shared.setLog { line in RuntimeLog.agent.notice("\(line, privacy: .public)") }
        // F-04b §12 (T-013f): find the install-time speaker model pack (no load, no network of our own).
        SpeakerModelLocator.shared.refresh()
        // F-04b §16 item 6 (T-013j): the old calibration draft is deleted on first launch (no 校准 any more).
        SpeakerLockService.removeCalibrationDraft()
        // F-07 §17 item 3 (T-020d): once, the removed TTS source's settings and Keychain key are cleared.
        RetiredVoiceSettings.run(credentials: KeychainCredentialStore(), settings: DefaultsSettingsStore())
        // F-07 §18 item 4 (T-020e): once, 「她的声音」's saved source, host, voice and the old flags are removed.
        VoiceSourceRemoval.run(settings: DefaultsSettingsStore())
        // F-05a §16 item 3 (T-016n): SenseVoice is gone; its files are deleted once, in the background.
        SenseVoiceRemoval.runOnce()
        _ = DriveSettings.musicCountry()  // F-13 §15 item 1 (T-032c): a saved 中国大陆 becomes 香港 at first launch
    }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $navigation.tab) {
                DriveView().tabItem { Label(String(localized: "tab.drive", bundle: L10n.bundle), systemImage: "steeringwheel") }.tag(AppTab.drive)
                ContentView().tabItem { Label(String(localized: "tab.car", bundle: L10n.bundle), systemImage: "car") }.tag(AppTab.vehicle)
                SettingsView(language: RuntimeHolder.shared.runtime.language).screenPanel(.settings).tabItem { Label(String(localized: "tab.settings", bundle: L10n.bundle), systemImage: "key") }.tag(AppTab.settings)
            }
        }
    }
}

@MainActor
final class VehicleModel: ObservableObject {
    @Published var log: [String] = []
    private let vehicle = SimulatedVehicle(pack: L10n.pack)

    func run(_ tool: String, _ args: [String: JSONValue]) async {
        let outcome: VehicleToolOutcome
        // F-26 §5 item 2 (T-095a review): the chip in the app language.
        let language = RuntimeHolder.shared.runtime.language
        switch tool {
        case "climate": outcome = await ClimateToolHandler(port: vehicle).handle(args, language: language)
        case "seat": outcome = await SeatToolHandler(port: vehicle).handle(args, language: language)
        default: outcome = await WindowToolHandler(port: vehicle).handle(args, language: language)
        }
        // T-096i: the failure line is a code (`✗ <CODE>`), not text.
        let line = outcome.chip ?? "✗ \(outcome.result.code?.rawValue ?? "failed")"
        log.insert(line, at: 0)
    }
}

struct ContentView: View {
    @StateObject private var model = VehicleModel()

    private let actions: [(String, String, [String: JSONValue])] = [
        ("tab.acOn", "climate", ["action": .string("power_on")]),
        ("tab.acOff", "climate", ["action": .string("power_off")]),
        ("tab.tempUp", "climate", ["action": .string("adjust_temperature"), "value": .int(1)]),
        ("tab.tempDown", "climate", ["action": .string("adjust_temperature"), "value": .int(-1)]),
        ("tab.fanUp", "climate", ["action": .string("adjust_fan"), "value": .int(1)]),
        ("tab.fanDown", "climate", ["action": .string("adjust_fan"), "value": .int(-1)]),
        ("tab.openWindow", "window", ["action": .string("open")]),
        ("tab.closeWindow", "window", ["action": .string("close")]),
        ("tab.seatUp", "seat", ["action": .string("adjust_height"), "value": .int(1)]),
        ("tab.seatDown", "seat", ["action": .string("adjust_height"), "value": .int(-1)]),
    ]

    var body: some View {
        NavigationStack {
            List {
                Section(String(localized: "drive.simulatedCar", bundle: L10n.bundle)) {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())]) {
                        ForEach(actions, id: \.0) { title, tool, args in
                            Button(String(localized: String.LocalizationValue(title), bundle: L10n.bundle)) { Task { await model.run(tool, args) } }
                                .buttonStyle(.bordered)
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
                Section(String(localized: "tab.results", bundle: L10n.bundle)) {
                    ForEach(Array(model.log.enumerated()), id: \.offset) { Text($0.element) }
                }
            }
            .navigationTitle("Nova Drive")
        }
    }
}
