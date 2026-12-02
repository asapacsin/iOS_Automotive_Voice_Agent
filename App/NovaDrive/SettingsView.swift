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
        case .default: String(localized: "settings.normal", bundle: .app)
        case .sweet: String(localized: "settings.sweet", bundle: .app)
        case .tsundere: String(localized: "settings.tsundere", bundle: .app)
        case .gentle: String(localized: "settings.gentle", bundle: .app)
        case .lively: String(localized: "settings.lively", bundle: .app)
        }
    }
}

/// Keys are write-only: entered here, kept in the Keychain, never shown again (H-keys).
struct SettingsView: View {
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
    @State private var readiness: SettingsReadiness?
    @State private var confirmWipe = false
    @AppStorage(SettingsKey.geminiConsentAccepted) private var geminiConsent = false
    /// F-26 §9 item 1 (T-095g): `en` or `zh`; read by the App once at launch (`AppLanguage.launch`).
    @AppStorage(AppLanguage.defaultsKey) private var storedLanguage = AppLanguage.en.rawValue
    @State private var languageNotice: AppLanguage?
    @AppStorage(DriveSettings.useDeviceLocation) private var useDeviceLocation = true
    @AppStorage(DriveSettings.noiseSuppression) private var noiseSuppression = true
    @AppStorage(DriveSettings.interruptible) private var interruptible = false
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
        SecureField(saved.contains(key) ? String(localized: "settings.savedTypeToReplace", bundle: .app) : String(localized: "settings.notSet", bundle: .app),
                    text: binding(key))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
        HStack {
            Button("settings.save", bundle: .app) { save(key) }.disabled((drafts[key] ?? "").isEmpty)
            Spacer()
            if saved.contains(key) { Button("settings.delete", bundle: .app, role: .destructive) { remove(key) } }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                languageSection
                if let readiness { statusSection(readiness) }
                Section("settings.geminiTerms", bundle: .app) {
                    Toggle("settings.acceptTheGeminiTerms", bundle: .app, isOn: $geminiConsent)
                    Text("settings.onceAConversationStarts", bundle: .app).font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(keys, id: \.0) { key, title in
                    Section(ScreenText.localized(title)) { keyField(key) }
                }
                // F-05 §15 item 1 (T-016q).
                VoiceModelSection(qwenKeySaved: saved.contains(.qwenAPIKey))
                // F-07 §18 item 3 (T-020e): 「她的声音」 is removed; her voice is the voice model's own.
                // F-01 §14 item 6 (T-060a).
                Section("settings.wakeWord", bundle: .app) {
                    Toggle("settings.wakeWord", bundle: .app, isOn: $wakeWord)
                    Text("settings.onWhileTheApp", bundle: .app)
                        .font(.footnote).foregroundStyle(.secondary)
                }
                // F-21 §4, §17 item 4 (T-034d): a pick only saves; a running session is sent nothing.
                Section("settings.speakingStyle", bundle: .app) {
                    Picker("settings.style", bundle: .app, selection: $personaStyle) {
                        ForEach(SpeakingStyle.allCases, id: \.rawValue) { Text(TonePicker.label($0)).tag($0.rawValue) }
                    }
                    Text("settings.appliesNextConversation", bundle: .app)
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("settings.sound", bundle: .app) {
                    // F-13a §6 (T-032g).
                    VolumeSlider(String(localized: "settings.musicVolume", bundle: .app), target: .media)
                    VolumeSlider(String(localized: "settings.novaVoiceVolume", bundle: .app), target: .voice)
                    Text("settings.changesOnlyThisApp", bundle: .app)
                        .font(.footnote).foregroundStyle(.secondary)
                    Toggle("settings.noiseFilter", bundle: .app, isOn: $noiseSuppression)
                    Text("settings.onOnlyAHuman", bundle: .app)
                        .font(.footnote).foregroundStyle(.secondary)
                    Toggle("settings.letMeInterruptHer", bundle: .app, isOn: $interruptible)
                    Text("settings.onIfYouSay", bundle: .app)
                        .font(.footnote).foregroundStyle(.secondary)
                    // F-04b §3 (T-013e).
                    SpeakerLockSection()
                }
                // F-12 §14 item 4 (T-031a); F-09b §3 item 1 (T-031c): the model decides, no setting.
                Section("settings.comfort", bundle: .app) {
                    NavigationLink { ComfortEvalView() } label: { Text("settings.comfortTest", bundle: .app) }
                }
                // F-18 §15 item 1, §17 item 2 (T-046e).
                // F-13 §14 item 2 (T-032b).
                Section("settings.music", bundle: .app) {
                    Picker("settings.musicStoreRegion", bundle: .app, selection: $musicCountry) {
                        ForEach(MusicCountry.allCases, id: \.rawValue) { Text(ScreenText.localized($0.label)).tag($0.rawValue) }
                    }
                    Text("settings.aSongAskedFor", bundle: .app)
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("settings.web", bundle: .app) {
                    Toggle("settings.webSearchExperimental", bundle: .app, isOn: $webSearch)
                    Text("settings.needsAnAlibabaBailian", bundle: .app)
                        .font(.footnote).foregroundStyle(.secondary)
                    // F-18 §46 item 1 (T-046zi, replaces §42's Qiniu key): write-only, Keychain `tavily_api_key`.
                    Text("Tavily key", bundle: .app).font(.subheadline)
                    keyField(.tavilyAPIKey)
                    Text("settings.withATavilyKey", bundle: .app)
                        .font(.footnote).foregroundStyle(.secondary)
                    Text("settings.onSheLooksUp", bundle: .app)
                        .font(.footnote).foregroundStyle(.secondary)
                    // F-18 §36 item 4 (T-046y): Qwen models marked used up (quota 403) until 24 h pass or the app restarts.
                    let usedUp = QwenFallback.shared.usedUpModels()
                    Text(usedUp.isEmpty ? String(localized: "settings.qwenQuotaOk", bundle: .app)
                         : String(localized: "settings.qwenQuotaUsedUp \(usedUp.joined(separator: ", "))", bundle: .app))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                // F-07 §16 item 1 (T-020c).
                Section("settings.development", bundle: .app) {
                    // F-25 §14 item 3 (T-090): the measurement screens, moved out of the tab bar.
                    NavigationLink { AudioSpikeView() } label: { Text("settings.audioTest", bundle: .app) }
                    NavigationLink { RecorderView() } label: { Text("settings.recording", bundle: .app) }
                    Toggle("settings.saveHerOriginalAudio", bundle: .app, isOn: $keepReplyAudio)
                    Text("settings.onTheAudioReceived", bundle: .app)
                        .font(.footnote).foregroundStyle(.secondary)
                }
                // F-12 §17 (T-031f).
                Section("settings.testing", bundle: .app) {
                    Toggle("settings.saveConversationRecordsTesting", bundle: .app, isOn: $conversationRecord)
                    Text("settings.onEachConversationS", bundle: .app)
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("settings.deleteAllConversationRecords", bundle: .app, role: .destructive) { confirmDeleteRecords = true }
                        .confirmationDialog(Text("settings.deleteAllConversationRecordsConfirm", bundle: .app), isPresented: $confirmDeleteRecords, titleVisibility: .visible) {
                            Button("settings.delete", bundle: .app, role: .destructive) { ConversationRecordFile.deleteAll() }
                        }
                }
                Section("settings.locationSource", bundle: .app) {
                    Picker("settings.locationSource", bundle: .app, selection: $useDeviceLocation) {
                        Text("settings.phoneLocation", bundle: .app).tag(true)
                        Text("settings.demoStart", bundle: .app).tag(false)
                    }
                    .pickerStyle(.segmented)
                    LabeledContent("settings.locationPermission", bundle: .app, value: ScreenText.localized(locationPermission.label))
                    if locationPermission.denied {
                        Button("settings.openIosSettings", bundle: .app) {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                    }
                    Text(useDeviceLocation ? String(localized: "settings.nearbySearchWeatherAnd", bundle: .app)
                         : String(localized: "settings.usesAFixedDemo", bundle: .app))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .onChange(of: useDeviceLocation) { if useDeviceLocation { locationPermission.request() } }
                // F-15a §2.1: read when guidance starts; 演示起点 locks it to 模拟导航.
                Section("settings.navigationMode", bundle: .app) {
                    let locked = NavigationModeSetting.locked(source: useDeviceLocation ? .device : .demo)
                    Picker("settings.navigationMode", bundle: .app, selection: locked ? .constant(NavigationModeSetting.simulated.rawValue)
                                                      : $navigationMode) {
                        Text("settings.real", bundle: .app).tag(NavigationModeSetting.real.rawValue)
                        Text("drive.simulatedNavigation", bundle: .app).tag(NavigationModeSetting.simulated.rawValue)
                    }
                    .pickerStyle(.segmented)
                    .disabled(locked)
                    .accessibilityIdentifier("navigation-mode")
                    Text(locked ? String(localized: "settings.theDemoStartAllows", bundle: .app)
                         : navigationMode == NavigationModeSetting.simulated.rawValue
                         ? String(localized: "settings.simulatedDemoScreenRecording", bundle: .app)
                         : String(localized: "settings.realFollowsTheRoute", bundle: .app))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("settings.dangerZone", bundle: .app) {
                    Button("settings.clearAllKeys", bundle: .app, role: .destructive) { confirmWipe = true }
                }
                if let message { Section { Text(message) } }
                // F-18 §26 item 10, §31 item 8: no about or data-source area, so the weather credit is at the bottom.
                Section {
                    Text(ScreenText.localized(ForecastWeather.credit)).font(.footnote).foregroundStyle(.secondary)
                        .accessibilityIdentifier("weather-credit")
                }
            }
            .navigationTitle(Text("tab.settings", bundle: .app))
            .onAppear(perform: refresh)
            .onChange(of: geminiConsent) { refresh() }
            .confirmationDialog(Text("settings.clearAllKeysConfirm", bundle: .app), isPresented: $confirmWipe, titleVisibility: .visible) {
                Button("settings.clearAllKeys", bundle: .app, role: .destructive) { wipe() }
                Button("settings.cancel", bundle: .app, role: .cancel) {}
            } message: {
                Text("settings.everySavedKeyThe", bundle: .app)
            }
        }
    }

    /// F-26 §9 items 1-2 (T-095g): the first row, 「Language / 语言」, picks NovaDrive's own language (`app_language`,
    /// default English). It applies at the next launch; after a change an alert in the newly picked language says so.
    /// The app never quits itself.
    private var languageSection: some View {
        Section {
            Picker(selection: Binding(get: { AppLanguage.resolve(stored: storedLanguage) }, set: { picked in
                guard picked != AppLanguage.resolve(stored: storedLanguage) else { return }
                storedLanguage = picked.rawValue
                languageNotice = picked
            })) {
                Text(verbatim: "English").tag(AppLanguage.en)
                Text("settings.chinese", bundle: .app).tag(AppLanguage.zh)
            } label: {
                Text("settings.language", bundle: .app)
            }
            .accessibilityIdentifier("app-language")
        }
        .alert(Text("settings.languageNextLaunch", bundle: (languageNotice ?? .launch).bundle),
               isPresented: Binding(get: { languageNotice != nil }, set: { if !$0 { languageNotice = nil } })) {
            Button("settings.ok", bundle: (languageNotice ?? .launch).bundle) { languageNotice = nil }
        }
    }

    private func statusSection(_ ready: SettingsReadiness) -> some View {
        Section("settings.status", bundle: .app) {
            statusRow("Gemini key", ready.geminiKey)
            statusRow("settings.geminiConsent", ready.geminiConsent)
            statusRow("settings.amapWebKey", ready.amapWebKey)
            statusRow("settings.qweather", ready.qweather)
            statusRow("settings.visionKey", ready.vision)
            // F-13a §10 item 1 (T-032i): which build is installed.
            let info = Bundle.main.infoDictionary
            // F-26 §5 item 2: NovaAgent's 「版本 <short> · <commit>」, with the word in the app language.
            let build = BuildStamp.settingsLabel(short: info?["CFBundleShortVersionString"] as? String,
                                                 commit: info?[BuildStamp.infoKey] as? String)
            Text("settings.version \(String(build.drop(while: { $0 != " " }).dropFirst()))", bundle: .app)
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func statusRow(_ title: LocalizedStringKey, _ isSet: Bool) -> some View {
        LabeledContent(title, bundle: .app, value: isSet ? "✓" : String(localized: "settings.notSet", bundle: .app))
    }

    private func binding(_ key: CredentialKey) -> Binding<String> {
        Binding(get: { drafts[key] ?? "" }, set: { drafts[key] = $0 })
    }

    private func refresh() {
        saved = Set((keys.map(\.0) + [.tavilyAPIKey]).filter { SecretField.display($0, in: store) == .saved })
        readiness = SettingsReadiness(credentials: store, settings: settings)
    }

    private func save(_ key: CredentialKey) {
        do {
            if try SecretField.save(drafts[key] ?? "", for: key, in: store) { message = String(localized: "settings.saved", bundle: .app) }
            drafts[key] = nil
        } catch { message = String(localized: "settings.couldNotSave \(String(describing: error))", bundle: .app) }
        refresh()
    }

    private func remove(_ key: CredentialKey) {
        do { try store.remove(key); message = String(localized: "settings.deleted", bundle: .app) } catch { message = String(localized: "settings.couldNotDelete \(String(describing: error))", bundle: .app) }
        refresh()
    }

    private func wipe() {
        let failed = CredentialWipe.wipe(store, settings: settings)
        // F-04b §3 item 5: the wipe-all also deletes the voice profile (and turns the lock off).
        SpeakerLockService.shared.deleteProfile()
        geminiConsent = false
        drafts = [:]
        let names = failed.map(\.rawValue).joined(separator: ", ")
        message = failed.isEmpty ? String(localized: "settings.allKeysCleared", bundle: .app) : String(localized: "settings.theseKeysCouldNot \(names)", bundle: .app)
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
