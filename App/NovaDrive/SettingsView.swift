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
        case .default: String(localized: "正常", bundle: .app)
        case .sweet: String(localized: "嗲", bundle: .app)
        case .tsundere: String(localized: "傲娇", bundle: .app)
        case .gentle: String(localized: "温柔", bundle: .app)
        case .lively: String(localized: "元气", bundle: .app)
        }
    }
}

/// Keys are write-only: entered here, kept in the Keychain, never shown again (H-keys).
struct SettingsView: View {
    private let store = KeychainCredentialStore()
    private static let allKeys: [(CredentialKey, String)] = [
        (.geminiAPIKey, "Gemini API key"),
        (.amapSDKKey, "高德 iOS SDK key"),
        (.amapWebKey, "高德 Web 服务 key"),
        // F-18 §31 item 1 (T-046t).
        (.qweatherHost, "和风天气 API Host"),
        (.qweatherKey, "和风天气 API KEY"),
        (.zhipuKey, "智谱 key（视觉，推荐）"),
        (.qwenAPIKey, "阿里云百炼 key（联网搜索、Qwen 语音模型）"),
        (.qianfanKey, "千帆 key（可选，视觉备用）"),
        (.iflytekAppID, "讯飞 APPID（唤醒词）"),
        (.iflytekAPIKey, "讯飞 APIKey"),
        (.iflytekAPISecret, "讯飞 APISecret"),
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
        SecureField(saved.contains(key) ? String(localized: "已保存，输入可替换", bundle: .app) : String(localized: "未设置", bundle: .app),
                    text: binding(key))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
        HStack {
            Button("保存", bundle: .app) { save(key) }.disabled((drafts[key] ?? "").isEmpty)
            Spacer()
            if saved.contains(key) { Button("删除", bundle: .app, role: .destructive) { remove(key) } }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                languageSection
                if let readiness { statusSection(readiness) }
                Section("Gemini 使用条款", bundle: .app) {
                    Toggle("同意 Gemini 使用条款", bundle: .app, isOn: $geminiConsent)
                    Text("开始对话后，你的语音会发送到 Google Gemini 处理。", bundle: .app).font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(keys, id: \.0) { key, title in
                    Section(ScreenText.localized(title)) { keyField(key) }
                }
                // F-05 §15 item 1 (T-016q).
                VoiceModelSection(qwenKeySaved: saved.contains(.qwenAPIKey))
                // F-07 §18 item 3 (T-020e): 「她的声音」 is removed; her voice is the voice model's own.
                // F-01 §14 item 6 (T-060a).
                Section("唤醒词", bundle: .app) {
                    Toggle("唤醒词", bundle: .app, isOn: $wakeWord)
                    Text("开：应用在前台时用手机麦克风等「你好小诺」，声音只在手机上处理。", bundle: .app)
                        .font(.footnote).foregroundStyle(.secondary)
                }
                // F-21 §4, §17 item 4 (T-034d): a pick only saves; a running session is sent nothing.
                Section("说话语气", bundle: .app) {
                    Picker("语气", bundle: .app, selection: $personaStyle) {
                        ForEach(SpeakingStyle.allCases, id: \.rawValue) { Text(TonePicker.label($0)).tag($0.rawValue) }
                    }
                    Text("下次对话开始生效。", bundle: .app)
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("声音", bundle: .app) {
                    // F-13a §6 (T-032g).
                    VolumeSlider(String(localized: "音乐音量", bundle: .app), target: .media)
                    VolumeSlider(String(localized: "小诺说话音量", bundle: .app), target: .voice)
                    Text("只调这个 app 自己的声音，马上生效；手机侧面的音量键决定最大能有多响。", bundle: .app)
                        .font(.footnote).foregroundStyle(.secondary)
                    Toggle("抗噪", bundle: .app, isOn: $noiseSuppression)
                    Text("开：只有人声才会打开麦克风或打断小诺，喇叭、音乐、路噪不会。切换后立即生效。", bundle: .app)
                        .font(.footnote).foregroundStyle(.secondary)
                    Toggle("可以打断她（实验）", bundle: .app, isOn: $interruptible)
                    Text("开：她说话时你说出新的内容，她会先变小声，确认是你在说新问题后停下来回答你。关：只有「别说了」能让她停。导航播报不会被打断。", bundle: .app)
                        .font(.footnote).foregroundStyle(.secondary)
                    // F-04b §3 (T-013e).
                    SpeakerLockSection()
                }
                // F-12 §14 item 4 (T-031a); F-09b §3 item 1 (T-031c): the model decides, no setting.
                Section("舒适场景", bundle: .app) {
                    NavigationLink { ComfortEvalView() } label: { Text("舒适场景测试", bundle: .app) }
                }
                // F-18 §15 item 1, §17 item 2 (T-046e).
                // F-13 §14 item 2 (T-032b).
                Section("音乐", bundle: .app) {
                    Picker("曲库地区", bundle: .app, selection: $musicCountry) {
                        ForEach(MusicCountry.allCases, id: \.rawValue) { Text(ScreenText.localized($0.label)).tag($0.rawValue) }
                    }
                    Text("点名放歌时从 iTunes 播放 30 秒试听，按这里的地区找歌。", bundle: .app)
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("联网", bundle: .app) {
                    Toggle("联网搜索（实验）", bundle: .app, isOn: $webSearch)
                    Text("需要阿里云百炼 key。问题会发到阿里云北京。", bundle: .app)
                        .font(.footnote).foregroundStyle(.secondary)
                    // F-18 §46 item 1 (T-046zi, replaces §42's Qiniu key): write-only, Keychain `tavily_api_key`.
                    Text("Tavily key", bundle: .app).font(.subheadline)
                    keyField(.tavilyAPIKey)
                    Text("填了 Tavily key：查活动走 Tavily，搜索词会发到 Tavily。不填：和现在一样。", bundle: .app)
                        .font(.footnote).foregroundStyle(.secondary)
                    Text("开：天气、新闻、营业时间这类信息由她联网查，答案可能不准。车辆操作不变，仍只通过车辆工具。关：和现在一样。下次开始对话时生效。", bundle: .app)
                        .font(.footnote).foregroundStyle(.secondary)
                    // F-18 §36 item 4 (T-046y): Qwen models marked used up (quota 403) until 24 h pass or the app restarts.
                    let usedUp = QwenFallback.shared.usedUpModels()
                    Text(usedUp.isEmpty ? String(localized: "千问额度：正常", bundle: .app)
                         : String(localized: "千问额度用完：\(usedUp.joined(separator: ", "))", bundle: .app))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                // F-07 §16 item 1 (T-020c).
                Section("开发", bundle: .app) {
                    // F-25 §14 item 3 (T-090): the measurement screens, moved out of the tab bar.
                    NavigationLink { AudioSpikeView() } label: { Text("音频测试", bundle: .app) }
                    NavigationLink { RecorderView() } label: { Text("录制", bundle: .app) }
                    Toggle("保存她的原声", bundle: .app, isOn: $keepReplyAudio)
                    Text("开：她每句回答收到的原始声音（24 kHz）存成手机上的 WAV 文件，和对话记录放在一起，用来对比她的声音。下次开始对话时生效。", bundle: .app)
                        .font(.footnote).foregroundStyle(.secondary)
                }
                // F-12 §17 (T-031f).
                Section("测试", bundle: .app) {
                    Toggle("保存对话记录（测试用）", bundle: .app, isOn: $conversationRecord)
                    Text("开：每次对话把听到的话、她说的话和做的操作存成手机上的一个文件（文件 App 或电脑上可取），只保留最新 50 个。可能含有地址，只在测试时打开。下次开始对话时生效。", bundle: .app)
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("删除全部对话记录", bundle: .app, role: .destructive) { confirmDeleteRecords = true }
                        .confirmationDialog(Text("删除全部对话记录？", bundle: .app), isPresented: $confirmDeleteRecords, titleVisibility: .visible) {
                            Button("删除", bundle: .app, role: .destructive) { ConversationRecordFile.deleteAll() }
                        }
                }
                Section("位置来源", bundle: .app) {
                    Picker("位置来源", bundle: .app, selection: $useDeviceLocation) {
                        Text("手机定位", bundle: .app).tag(true)
                        Text("演示起点", bundle: .app).tag(false)
                    }
                    .pickerStyle(.segmented)
                    LabeledContent("定位权限", bundle: .app, value: ScreenText.localized(locationPermission.label))
                    if locationPermission.denied {
                        Button("打开系统设置", bundle: .app) {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                    }
                    Text(useDeviceLocation ? String(localized: "搜索附近、天气和路线起点用手机的真实位置。", bundle: .app)
                         : String(localized: "用固定的演示起点（录屏用），屏幕上显示「演示位置」。", bundle: .app))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .onChange(of: useDeviceLocation) { if useDeviceLocation { locationPermission.request() } }
                // F-15a §2.1: read when guidance starts; 演示起点 locks it to 模拟导航.
                Section("导航方式", bundle: .app) {
                    let locked = NavigationModeSetting.locked(source: useDeviceLocation ? .device : .demo)
                    Picker("导航方式", bundle: .app, selection: locked ? .constant(NavigationModeSetting.simulated.rawValue)
                                                      : $navigationMode) {
                        Text("真实导航", bundle: .app).tag(NavigationModeSetting.real.rawValue)
                        Text("模拟导航", bundle: .app).tag(NavigationModeSetting.simulated.rawValue)
                    }
                    .pickerStyle(.segmented)
                    .disabled(locked)
                    .accessibilityIdentifier("navigation-mode")
                    Text(locked ? String(localized: "演示起点只能模拟导航。", bundle: .app)
                         : navigationMode == NavigationModeSetting.simulated.rawValue
                         ? String(localized: "模拟导航（演示 / 录屏）：一辆模拟车沿路线行驶，屏幕显示「模拟导航」。下次导航生效。", bundle: .app)
                         : String(localized: "真实导航：按手机定位走路线，偏离路线会重新规划。没有定位时不能开始。下次导航生效。", bundle: .app))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("危险操作", bundle: .app) {
                    Button("清除所有密钥", bundle: .app, role: .destructive) { confirmWipe = true }
                }
                if let message { Section { Text(message) } }
                // F-18 §26 item 10, §31 item 8: no about or data-source area, so the weather credit is at the bottom.
                Section {
                    Text(ScreenText.localized(ForecastWeather.credit)).font(.footnote).foregroundStyle(.secondary)
                        .accessibilityIdentifier("weather-credit")
                }
            }
            .navigationTitle(Text("设置", bundle: .app))
            .onAppear(perform: refresh)
            .onChange(of: geminiConsent) { refresh() }
            .confirmationDialog(Text("清除所有密钥？", bundle: .app), isPresented: $confirmWipe, titleVisibility: .visible) {
                Button("清除所有密钥", bundle: .app, role: .destructive) { wipe() }
                Button("取消", bundle: .app, role: .cancel) {}
            } message: {
                Text("所有已保存的 key、Gemini 同意状态和声纹都会被删除。", bundle: .app)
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
                Text(verbatim: "中文").tag(AppLanguage.zh)
            } label: {
                Text(verbatim: "Language / 语言")
            }
            .accessibilityIdentifier("app-language")
        }
        .alert(Text("下次打开 NovaDrive 时切换为中文。请从多任务界面关闭后重新打开。", bundle: (languageNotice ?? .launch).bundle),
               isPresented: Binding(get: { languageNotice != nil }, set: { if !$0 { languageNotice = nil } })) {
            Button("好", bundle: (languageNotice ?? .launch).bundle) { languageNotice = nil }
        }
    }

    private func statusSection(_ ready: SettingsReadiness) -> some View {
        Section("状态", bundle: .app) {
            statusRow("Gemini key", ready.geminiKey)
            statusRow("Gemini 同意", ready.geminiConsent)
            statusRow("高德 Web key", ready.amapWebKey)
            statusRow("和风天气", ready.qweather)
            statusRow("视觉 key", ready.vision)
            // F-13a §10 item 1 (T-032i): which build is installed.
            let info = Bundle.main.infoDictionary
            // F-26 §5 item 2: NovaAgent's 「版本 <short> · <commit>」, with the word in the app language.
            let build = BuildStamp.settingsLabel(short: info?["CFBundleShortVersionString"] as? String,
                                                 commit: info?[BuildStamp.infoKey] as? String)
            Text("版本 \(String(build.drop(while: { $0 != " " }).dropFirst()))", bundle: .app)
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func statusRow(_ title: LocalizedStringKey, _ isSet: Bool) -> some View {
        LabeledContent(title, bundle: .app, value: isSet ? "✓" : String(localized: "未设置", bundle: .app))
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
            if try SecretField.save(drafts[key] ?? "", for: key, in: store) { message = String(localized: "已保存", bundle: .app) }
            drafts[key] = nil
        } catch { message = String(localized: "保存失败：\(String(describing: error))", bundle: .app) }
        refresh()
    }

    private func remove(_ key: CredentialKey) {
        do { try store.remove(key); message = String(localized: "已删除", bundle: .app) } catch { message = String(localized: "删除失败：\(String(describing: error))", bundle: .app) }
        refresh()
    }

    private func wipe() {
        let failed = CredentialWipe.wipe(store, settings: settings)
        // F-04b §3 item 5: the wipe-all also deletes the voice profile (and turns the lock off).
        SpeakerLockService.shared.deleteProfile()
        geminiConsent = false
        drafts = [:]
        let names = failed.map(\.rawValue).joined(separator: ", ")
        message = failed.isEmpty ? String(localized: "已清除所有密钥", bundle: .app) : String(localized: "以下 key 清除失败：\(names)", bundle: .app)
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
