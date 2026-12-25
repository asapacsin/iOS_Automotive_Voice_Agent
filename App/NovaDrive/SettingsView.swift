import NovaAgent
import NovaKit
import NovaNav
import NovaPlatform
import NovaPorts
import NovaRealtime
import NovaServices
import NovaTools
import NovaVoice
import SwiftUI

/// F-21 §17 item 4 (T-034d): the 设置 tone picker only saves; the tone starts with the next conversation.
enum TonePicker {
    /// The names of F-21 §2.
    static func label(_ style: SpeakingStyle) -> String {
        switch style {
        case .default: String(localized: "settings.normal", bundle: L10n.bundle)
        case .sweet: String(localized: "settings.sweet", bundle: L10n.bundle)
        case .tsundere: String(localized: "settings.tsundere", bundle: L10n.bundle)
        case .gentle: String(localized: "settings.gentle", bundle: L10n.bundle)
        case .lively: String(localized: "settings.lively", bundle: L10n.bundle)
        }
    }
}

/// Keys are write-only: entered here, kept in the Keychain, never shown again (H-keys).
struct SettingsView: View {
    /// F-26 §9 (T-095g): the app language of this run (read at launch); the picker below changes the next run's.
    let language: AppLanguage
    /// F-26 §9 item 1: the stored choice; absent → English (`AppLanguage.resolve(stored:)`).
    @AppStorage(AppLanguage.defaultsKey) private var storedLanguage = AppLanguage.en.rawValue
    /// F-26 §9 item 2: the language just picked, while its alert is shown.
    @State private var pickedLanguage: AppLanguage?
    /// The alert's language; kept after dismissal so the text does not switch during the dismiss animation.
    @State private var alertLanguage: AppLanguage?
    private let store = KeychainCredentialStore()
    private static let allKeys: [(CredentialKey, String)] = [
        (.geminiAPIKey, "Gemini API key"),
        (.amapSDKKey, "settings.amapIosSdkKey"),
        (.amapWebKey, "settings.amapWebServiceKey"),
        // F-18 §31 item 1 (T-046t).
        (.qweatherHost, "settings.qweatherApiHost"),
        (.qweatherKey, "settings.qweatherApiKey"),
        (.zhipuKey, "settings.zhipuKeyVisionRecommended"),
        (.qwenAPIKey, "settings.alibabaBailianKeyWeb"),
        (.qianfanKey, "settings.qianfanKeyOptionalBackup"),
        (.iflytekAppID, "settings.iflytekAppidWakeWord"),
        (.iflytekAPIKey, "settings.iflytekApikey"),
        (.iflytekAPISecret, "settings.iflytekApisecret"),
    ]
    /// F-01 §14 item 5: with the sherpa wake engine selected the three 讯飞 fields do not show.
    private let keys = SettingsView.allKeys.filter { !WakeEngineKind.selected.hiddenKeys.contains($0.0) }
    private let settings = DefaultsSettingsStore()
    @State private var drafts: [CredentialKey: String] = [:]
    @State private var saved: Set<CredentialKey> = []
    @State private var message: String?
    @State private var routingStates: [ModelState] = []
    @State private var routingWarnings: [ModelAbility] = []
    @State private var readiness: SettingsReadiness?
    @State private var confirmWipe = false
    @AppStorage(SettingsKey.geminiConsentAccepted) private var geminiConsent = false
    @AppStorage(DriveSettings.useDeviceLocation) private var useDeviceLocation = true
    @AppStorage(DriveSettings.noiseSuppression) private var noiseSuppression = true
    @AppStorage(DriveSettings.interruptible) private var interruptible = true
    @AppStorage(DriveSettings.webSearch) private var webSearch = false
    @AppStorage(MusicCountry.settingKey) private var musicCountry = MusicCountry.default.rawValue
    @AppStorage(DriveSettings.conversationRecord) private var conversationRecord = false
    @AppStorage(ReplyAudioKeeper.settingKey) private var keepReplyAudio = false
    @AppStorage(DriveSettings.wakeWord) private var wakeWord = true
    @AppStorage(SettingsKey.personaStyle) private var personaStyle = SpeakingStyle.default.rawValue
    @State private var confirmDeleteRecords = false
    @AppStorage(DriveSettings.navigationMode) private var navigationMode = NavigationModeSetting.default.rawValue
    @StateObject private var locationPermission = LocationPermission()

    /// A write-only key field (H-keys): never shows a saved value.
    @ViewBuilder private func keyField(_ key: CredentialKey) -> some View {
        SecureField(saved.contains(key) ? String(localized: "settings.savedTypeToReplace", bundle: L10n.bundle) : String(localized: "settings.notSet", bundle: L10n.bundle),
                    text: binding(key))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
        HStack {
            Button(String(localized: "settings.save", bundle: L10n.bundle)) { save(key) }.disabled((drafts[key] ?? "").isEmpty)
            Spacer()
            if saved.contains(key) { Button(String(localized: "settings.delete", bundle: L10n.bundle), role: .destructive) { remove(key) } }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                languageSection
                if let readiness { statusSection(readiness) }
                Section(String(localized: "settings.geminiTerms", bundle: L10n.bundle)) {
                    Toggle(String(localized: "settings.acceptTheGeminiTerms", bundle: L10n.bundle), isOn: $geminiConsent)
                    Text("settings.onceAConversationStarts", bundle: L10n.bundle).font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(keys, id: \.0) { key, title in
                    Section(ScreenText.localized(title)) { keyField(key) }
                }
                // F-05 §15 item 1 (T-016q).
                VoiceModelSection(qwenKeySaved: saved.contains(.qwenAPIKey))
                // F-07 §18 item 3 (T-020e): 「她的声音」 is removed; her voice is the voice model's own.
                // F-01 §14 item 6 (T-060a).
                Section(String(localized: "settings.wakeWord", bundle: L10n.bundle)) {
                    Toggle(String(localized: "settings.wakeWord", bundle: L10n.bundle), isOn: $wakeWord)
                    Text("settings.onWhileTheApp", bundle: L10n.bundle)
                        .font(.footnote).foregroundStyle(.secondary)
                }
                // F-21 §4, §17 item 4 (T-034d): a pick only saves; a running session is sent nothing.
                Section(String(localized: "settings.speakingStyle", bundle: L10n.bundle)) {
                    Picker(String(localized: "settings.style", bundle: L10n.bundle), selection: $personaStyle) {
                        ForEach(SpeakingStyle.allCases, id: \.rawValue) { Text(TonePicker.label($0)).tag($0.rawValue) }
                    }
                    Text("settings.appliesNextConversation", bundle: L10n.bundle)
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section(String(localized: "settings.sound", bundle: L10n.bundle)) {
                    // F-13a §6 (T-032g).
                    VolumeSlider(String(localized: "settings.musicVolume", bundle: L10n.bundle), target: .media)
                    VolumeSlider(String(localized: "settings.novaVoiceVolume", bundle: L10n.bundle), target: .voice)
                    Text("settings.changesOnlyThisApp", bundle: L10n.bundle)
                        .font(.footnote).foregroundStyle(.secondary)
                    Toggle(String(localized: "settings.noiseFilter", bundle: L10n.bundle), isOn: $noiseSuppression)
                    Text("settings.onOnlyAHuman", bundle: L10n.bundle)
                        .font(.footnote).foregroundStyle(.secondary)
                    Toggle(String(localized: "settings.letMeInterruptHer", bundle: L10n.bundle), isOn: $interruptible)
                    Text("settings.onIfYouSay", bundle: L10n.bundle)
                        .font(.footnote).foregroundStyle(.secondary)
                    // F-04b §3 (T-013e).
                    SpeakerLockSection()
                }
                // F-12 §14 item 4 (T-031a); F-09b §3 item 1 (T-031c): the model decides, no setting.
                Section(String(localized: "settings.comfort", bundle: L10n.bundle)) {
                    NavigationLink(String(localized: "settings.comfortTest", bundle: L10n.bundle)) { ComfortEvalView() }
                }
                // F-18 §15 item 1, §17 item 2 (T-046e).
                // F-13 §14 item 2 (T-032b).
                Section(String(localized: "settings.music", bundle: L10n.bundle)) {
                    Picker(String(localized: "settings.musicStoreRegion", bundle: L10n.bundle), selection: $musicCountry) {
                        ForEach(MusicCountry.allCases, id: \.rawValue) { Text(ScreenText.localized($0.label(L10n.pack))).tag($0.rawValue) }
                    }
                    Text("settings.aSongAskedFor", bundle: L10n.bundle)
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section(String(localized: "settings.web", bundle: L10n.bundle)) {
                    Toggle(String(localized: "settings.webSearchExperimental", bundle: L10n.bundle), isOn: $webSearch)
                    Text("settings.needsAnAlibabaBailian", bundle: L10n.bundle)
                        .font(.footnote).foregroundStyle(.secondary)
                    // F-18 §46 item 1 (T-046zi, replaces §42's Qiniu key): write-only, Keychain `tavily_api_key`.
                    Text("Tavily key").font(.subheadline)
                    keyField(.tavilyAPIKey)
                    Text("settings.withATavilyKey", bundle: L10n.bundle)
                        .font(.footnote).foregroundStyle(.secondary)
                    Text("settings.onSheLooksUp", bundle: L10n.bundle)
                        .font(.footnote).foregroundStyle(.secondary)
                    // specs/model-routing.md §36 item 4 → §5 items 4-5 (T-046zl): every model's state, not only the
                    // used-up ones. The words are in both packs; the model names come from the one list.
                    modelStatusRows
                }
                // F-07 §16 item 1 (T-020c).
                Section(String(localized: "settings.development", bundle: L10n.bundle)) {
                    // F-25 §14 item 3 (T-090): the measurement screens, moved out of the tab bar.
                    NavigationLink(String(localized: "settings.audioTest", bundle: L10n.bundle)) { AudioSpikeView() }
                    NavigationLink(String(localized: "settings.recording", bundle: L10n.bundle)) { RecorderView() }
                    Toggle(String(localized: "settings.saveHerOriginalAudio", bundle: L10n.bundle), isOn: $keepReplyAudio)
                    Text("settings.onTheAudioReceived", bundle: L10n.bundle)
                        .font(.footnote).foregroundStyle(.secondary)
                }
                // F-12 §17 (T-031f).
                Section(String(localized: "settings.testing", bundle: L10n.bundle)) {
                    Toggle(String(localized: "settings.saveConversationRecordsTesting", bundle: L10n.bundle), isOn: $conversationRecord)
                    Text("settings.onEachConversationS", bundle: L10n.bundle)
                        .font(.footnote).foregroundStyle(.secondary)
                    Button(String(localized: "settings.deleteAllConversationRecords", bundle: L10n.bundle), role: .destructive) { confirmDeleteRecords = true }
                        .confirmationDialog(String(localized: "settings.deleteAllConversationRecordsConfirm", bundle: L10n.bundle), isPresented: $confirmDeleteRecords, titleVisibility: .visible) {
                            Button(String(localized: "settings.delete", bundle: L10n.bundle), role: .destructive) { ConversationRecordFile.deleteAll() }
                        }
                }
                Section(String(localized: "settings.locationSource", bundle: L10n.bundle)) {
                    Picker(String(localized: "settings.locationSource", bundle: L10n.bundle), selection: $useDeviceLocation) {
                        Text("settings.phoneLocation", bundle: L10n.bundle).tag(true)
                        Text("settings.demoStart", bundle: L10n.bundle).tag(false)
                    }
                    .pickerStyle(.segmented)
                    LabeledContent(String(localized: "settings.locationPermission", bundle: L10n.bundle), value: ScreenText.localized(locationPermission.label(L10n.pack)))
                    if locationPermission.denied {
                        Button(String(localized: "settings.openIosSettings", bundle: L10n.bundle)) {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                    }
                    Text(useDeviceLocation ? String(localized: "settings.nearbySearchWeatherAnd", bundle: L10n.bundle)
                         : String(localized: "settings.usesAFixedDemo", bundle: L10n.bundle))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .onChange(of: useDeviceLocation) { if useDeviceLocation { locationPermission.request() } }
                // F-15a §2.1: read when guidance starts; 演示起点 locks it to 模拟导航.
                Section(String(localized: "settings.navigationMode", bundle: L10n.bundle)) {
                    let locked = NavigationModeSetting.locked(source: useDeviceLocation ? .device : .demo)
                    Picker(String(localized: "settings.navigationMode", bundle: L10n.bundle), selection: locked ? .constant(NavigationModeSetting.simulated.rawValue)
                                                      : $navigationMode) {
                        Text("settings.real", bundle: L10n.bundle).tag(NavigationModeSetting.real.rawValue)
                        Text("drive.simulatedNavigation", bundle: L10n.bundle).tag(NavigationModeSetting.simulated.rawValue)
                    }
                    .pickerStyle(.segmented)
                    .disabled(locked)
                    .accessibilityIdentifier("navigation-mode")
                    Text(locked ? String(localized: "settings.theDemoStartAllows", bundle: L10n.bundle)
                         : navigationMode == NavigationModeSetting.simulated.rawValue
                         ? String(localized: "settings.simulatedDemoScreenRecording", bundle: L10n.bundle)
                         : String(localized: "settings.realFollowsTheRoute", bundle: L10n.bundle))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section(String(localized: "settings.dangerZone", bundle: L10n.bundle)) {
                    Button(String(localized: "settings.clearAllKeys", bundle: L10n.bundle), role: .destructive) { confirmWipe = true }
                }
                if let message { Section { Text(message) } }
                // F-18 §26 item 10, §31 item 8: no about or data-source area, so the weather credit is at the bottom.
                Section {
                    Text(verbatim: ForecastWeather.credit(L10n.pack)).font(.footnote).foregroundStyle(.secondary)
                        .accessibilityIdentifier("weather-credit")
                }
            }
            .navigationTitle(String(localized: "tab.settings", bundle: L10n.bundle))
            .onAppear(perform: refresh)
            .task {
                refreshRouting()
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(2)) } catch { return }
                    refreshRouting()
                }
            }
            .onChange(of: geminiConsent) { refresh() }
            .confirmationDialog(String(localized: "settings.clearAllKeysConfirm", bundle: L10n.bundle), isPresented: $confirmWipe, titleVisibility: .visible) {
                Button(String(localized: "settings.clearAllKeys", bundle: L10n.bundle), role: .destructive) { wipe() }
                Button(String(localized: "settings.cancel", bundle: L10n.bundle), role: .cancel) {}
            } message: {
                Text("settings.everySavedKeyThe", bundle: L10n.bundle)
            }
        }
    }

    /// F-26 §9 items 1-2 (T-095g): the first row, a picker 「English」 / 「中文」 stored under `app_language`. It applies at
    /// the next launch; after a change an alert in the newly picked language says so. The app never quits itself.
    private var languageSection: some View {
        Section {
            Picker(String(localized: "settings.language", bundle: L10n.bundle), selection: $storedLanguage) {
                Text(verbatim: "English").tag(AppLanguage.en.rawValue)
                // T-096i: the picker names each language in itself (F-26 §9): the zh pack's own name in every language.
                Text(verbatim: LanguagePack.zh.name).tag(AppLanguage.zh.rawValue)
            }
            .accessibilityIdentifier("app-language")
            .onChange(of: storedLanguage) { _, picked in
                let language = AppLanguage.resolve(stored: picked)
                alertLanguage = language
                pickedLanguage = language
            }
        }
        .alert(
            Text("settings.languageSwitchNotice", bundle: (alertLanguage ?? language).bundle()),
            isPresented: Binding(get: { pickedLanguage != nil }, set: { if !$0 { pickedLanguage = nil } })
        ) {
            Button(String(localized: "settings.ok", bundle: (alertLanguage ?? language).bundle())) { pickedLanguage = nil }
        }
    }

    /// specs/model-routing.md §5 items 4-5, §4 item 3 (T-046zl): the one list with every model's state, the reason and
    /// date, the warning when only one model is left for an ability, and 「Try all models again」. Model names come from
    /// the list; every other word is in both packs.
    @ViewBuilder private var modelStatusRows: some View {
        ForEach(routingStates, id: \.model) { st in
            VStack(alignment: .leading, spacing: 2) {
                Text("settings.modelRow \(st.model) \(Self.modelWord(st.status))", bundle: L10n.bundle)
                    .font(.footnote)
                    .foregroundStyle(st.status == .removed ? Color.red : Color.primary)
                    .accessibilityIdentifier("model-\(st.model)")
                if let reason = st.reason {
                    Text("settings.modelWhy \(Self.reasonWord(reason)) \(st.since.map { $0.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(Locale(identifier: language.rawValue))) } ?? "-")",
                         bundle: L10n.bundle)
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        ForEach(routingWarnings, id: \.rawValue) { ability in
            Text("settings.modelsOneLeft \(Self.abilityWord(ability))", bundle: L10n.bundle)
                .font(.footnote).foregroundStyle(.orange)
                .accessibilityIdentifier("models-one-left")
        }
        Button(String(localized: "settings.modelsTryAgain", bundle: L10n.bundle)) {
            QwenFallback.shared.restoreAll()
            refreshRouting()
            message = String(localized: "settings.modelsRestored", bundle: L10n.bundle)
        }
        .accessibilityIdentifier("models-try-again")
    }

    private static func modelWord(_ status: ModelStatus) -> String {
        switch status {
        case .working: String(localized: "settings.modelWorking", bundle: L10n.bundle)
        case .skipped: String(localized: "settings.modelSkipped", bundle: L10n.bundle)
        case .removed: String(localized: "settings.modelRemoved", bundle: L10n.bundle)
        }
    }

    private static func abilityWord(_ ability: ModelAbility) -> String {
        switch ability {
        case .text: String(localized: "settings.modelAbilityText", bundle: L10n.bundle)
        case .search: String(localized: "settings.modelAbilitySearch", bundle: L10n.bundle)
        case .check: String(localized: "settings.modelAbilityCheck", bundle: L10n.bundle)
        case .picture: String(localized: "settings.modelAbilityPicture", bundle: L10n.bundle)
        }
    }

    /// §5 item 3: the record shows the reason word, never the vendor's text.
    private static func reasonWord(_ failure: ModelFailure) -> String {
        switch failure {
        case .quota: String(localized: "settings.modelReasonQuota", bundle: L10n.bundle)
        case .modelMissing: String(localized: "settings.modelReasonMissing", bundle: L10n.bundle)
        case .modelDenied: String(localized: "settings.modelReasonDenied", bundle: L10n.bundle)
        case .rateLimited: String(localized: "settings.modelReasonRate", bundle: L10n.bundle)
        case .serverError: String(localized: "settings.modelReasonServer", bundle: L10n.bundle)
        case .tooSlow: String(localized: "settings.modelReasonSlow", bundle: L10n.bundle)
        case .unreadable: String(localized: "settings.modelReasonUnreadable", bundle: L10n.bundle)
        case .keyMissing: String(localized: "settings.modelReasonKey", bundle: L10n.bundle)
        case .offline: String(localized: "settings.modelReasonOffline", bundle: L10n.bundle)
        case .badRequest: String(localized: "settings.modelReasonRequest", bundle: L10n.bundle)
        }
    }

    private func statusSection(_ ready: SettingsReadiness) -> some View {
        Section(String(localized: "settings.status", bundle: L10n.bundle)) {
            statusRow("Gemini key", ready.geminiKey)
            statusRow("settings.geminiConsent", ready.geminiConsent)
            statusRow("settings.amapWebKey", ready.amapWebKey)
            statusRow("settings.qweather", ready.qweather)
            statusRow("settings.visionKey", ready.vision)
            // F-13a §10 item 1 (T-032i): which build is installed.
            let info = Bundle.main.infoDictionary
            // F-26 §5 item 2: NovaAgent's 「版本 <short> · <commit>」, with the word in the app language.
            let build = BuildStamp.settingsLabel(short: info?["CFBundleShortVersionString"] as? String,
                                                 commit: info?[BuildStamp.infoKey] as? String, pack: L10n.pack)
            Text("settings.version \(String(build.drop(while: { $0 != " " }).dropFirst()))", bundle: L10n.bundle)
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func statusRow(_ title: String.LocalizationValue, _ isSet: Bool) -> some View {
        LabeledContent(String(localized: title, bundle: L10n.bundle), value: isSet ? "✓" : String(localized: "settings.notSet", bundle: L10n.bundle))
    }

    private func binding(_ key: CredentialKey) -> Binding<String> {
        Binding(get: { drafts[key] ?? "" }, set: { drafts[key] = $0 })
    }

    private func refreshRouting() {
        routingStates = ModelCatalog.shared.states()
        routingWarnings = ModelCatalog.shared.abilitiesAtOneLeft()
    }

    private func refresh() {
        refreshRouting()
        saved = Set((keys.map(\.0) + [.tavilyAPIKey]).filter { SecretField.display($0, in: store) == .saved })
        readiness = SettingsReadiness(credentials: store, settings: settings)
    }

    private func save(_ key: CredentialKey) {
        do {
            if try SecretField.save(drafts[key] ?? "", for: key, in: store) {
                message = String(localized: "settings.saved", bundle: L10n.bundle)
                // specs/model-routing.md §4 item 3 (T-046zl): saving a new key for that vendor brings its models back.
                if key == .qwenAPIKey { QwenFallback.shared.newKey(vendor: ModelCatalog.vendor) }
            }
            drafts[key] = nil
        } catch { message = String(localized: "settings.couldNotSave \(String(describing: error))", bundle: L10n.bundle) }
        refresh()
    }

    private func remove(_ key: CredentialKey) {
        do { try store.remove(key); message = String(localized: "settings.deleted", bundle: L10n.bundle) } catch { message = String(localized: "settings.couldNotDelete \(String(describing: error))", bundle: L10n.bundle) }
        refresh()
    }

    private func wipe() {
        let failed = CredentialWipe.wipe(store, settings: settings)
        // F-04b §3 item 5: the wipe-all also deletes the voice profile (and turns the lock off).
        SpeakerLockService.shared.deleteProfile()
        // specs/model-routing.md §4 item 3 (T-046zl): a settings reset starts the list again with every model on it.
        QwenFallback.shared.restoreAll()
        geminiConsent = false
        drafts = [:]
        let names = failed.map(\.rawValue).joined(separator: ", ")
        message = failed.isEmpty ? String(localized: "settings.allKeysCleared", bundle: L10n.bundle) : String(localized: "settings.theseKeysCouldNot \(names)", bundle: L10n.bundle)
        refresh()
    }
}

/// F-13a §6 (T-032g): one app volume. A change runs the same executor as `set_volume` (I-6) and applies at once,
/// with or without a session; the `volume set … by=settings` line comes from the executor.
private struct VolumeSlider: View {
    let title: String
    let target: VolumeTarget
    @State private var level: Double

    init(_ title: String, target: VolumeTarget) {
        self.title = title
        self.target = target
        _level = State(initialValue: Double(AppVolume.shared.controller.levels[target]))
    }

    var body: some View {
        VStack(alignment: .leading) {
            LabeledContent(title, value: "\(Int(level))")
            Slider(value: $level, in: Double(target.minimum)...Double(VolumeLevels.maximum), step: 1)
                .accessibilityLabel(title)
        }
        // A voice change made while 设置 was not shown is read back here.
        .onAppear { level = Double(AppVolume.shared.controller.levels[target]) }
        .onChange(of: level) {
            let asked = Int(level.rounded())
            guard asked != AppVolume.shared.controller.levels[target] else { return }
            AppVolume.shared.controller.slider(target, to: asked)
        }
    }
}
