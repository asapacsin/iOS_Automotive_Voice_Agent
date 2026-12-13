import Foundation
import os
import NovaAgent
import NovaAudio
import NovaKit
import NovaNav
import NovaPlatform
import NovaPorts
import NovaRealtime
import NovaServices
import NovaTools
import NovaVoice
import SwiftUI

/// Everything the drive screen shows. Updated on the main actor only.
@MainActor
final class DriveModel: ObservableObject {
    /// F-26 §5 item 1 (T-095b): resolved once at launch (`RuntimeHolder`) and passed to every part that needs it.
    let appLanguage: AppLanguage
    init(appLanguage: AppLanguage) { self.appLanguage = appLanguage }
    @Published var view = AgentViewState()
    @Published var nav = NavigationFlowState()
    @Published var geometry = RouteGeometry()
    /// F-15b §11 (T-040j): the app's trip list, and whether the phone is moving (cards or the strip).
    @Published var tripList = TripList()
    /// F-15b §52 item 9 (T-040zc): the whole plan; the trip screen is shown from it, not from the day in front.
    @Published var tripPlan = TripPlan()
    @Published var tripMoving = false
    /// F-15b §11 item 6: the card whose details sheet is open, with the place detail once it arrived.
    @Published var tripDetail: TripCard?
    @Published var tripDetailPlace: Place?
    @Published var tripDetailLoading = false
    /// F-15b §21 (T-040m): the introduction of the open card; nil while it is being looked up.
    @Published var tripIntro: TripIntro.Answer?
    /// F-15b §22: the trip cards are put away (「行程」 brings them back).
    @Published var tripCardsHidden = false
    /// F-15b §11 item 5, §16 item 6 (T-040l): the plan's days and the saved plans; the 「我的行程」 sheet.
    @Published var tripPlans: TripPlansSummary?
    @Published var tripPlansOpen = false
    /// F-09b §19 item 3 (T-031zd): the one pin `show_on_map` drew, nil when none.
    @Published var mapPin: NovaNav.MapPin?
    /// F-09b §14E item 1 (T-031t): the open `offer_choices` cards; empty when none.
    @Published var offerCards: [NovaNav.OfferOption] = []
    @Published var climate = ClimateState.default
    @Published var cabin = CabinState.default
    @Published var driverLine = ""
    @Published var toolLine = ""
    @Published var running = false
    /// F-04 §14 item 4: her reply or guidance is playing, so the microphone is ignored (「她在说话」).
    @Published var sheTalks = false
    /// F-08 §14 item 6: her reply (not guidance) plays, so 别说了 stops her: the hint under 「她在说话」.
    @Published var stopHint = false
    /// F-24 §14 item 4: the offline cap ended the session: the §15 item 6 text (`SessionEndedChip`) until the next start.
    @Published var networkEnded = false
    @Published var notice: String?
    /// F-13 §14 item 7 (T-032b): the iTunes preview playing now; nil hides the card.
    @Published var previewCard: PreviewCard?
    // F-20a floating camera window
    @Published var cameraOpen = false
    @Published var cameraAsking = false
    @Published var cameraAnswer: String?
    @Published var cameraDenied = false
    // F-20b 前方/后方 and the switch button (disabled without a selfie lens)
    @Published var cameraLens = CameraLens.frontView
    @Published var cameraSwitching = false
    /// F-04a diagnostics for 音频测试: speech probability, noise level, last rejection.
    @Published var noiseLine = ""
    /// F-01 §14 item 8 (T-060a): the wake listener is armed; the idle screen shows 「说“你好小诺”唤醒」.
    @Published var wakeArmed = false
    /// F-04b §6 item 11 (T-013e): scoring broke while 声纹锁定 is on; speech is not sent.
    @Published var speakerUnavailable = false
    /// F-04b §14 item 8 (T-013h): the lock dropped a sentence or a wake word; shown for 3 s where the §6 item 11 chip
    /// appears (that chip wins). Text only.
    @Published var speakerNotice: String?
    private var speakerNoticeID = 0

    /// F-24 §17 (T-016o): the connection message, apart from `notice`. `connectionShow` is what the screen shows now.
    @Published var connectionShow = ConnectionNotice.Show.none
    private var connection = ConnectionNotice()
    private var connectionTick: Task<Void, Never>?
    private let connectionClock = SystemClock()

    /// F-24 §17 items 1–4: a session event for the connection message; item 6 logs each change.
    func connectionEvent(_ event: ConnectionNotice.Event) {
        let now = connectionClock.now
        if let line = connection.handle(event, at: now) { RuntimeLog.agent.notice("\(line, privacy: .public)") }
        refreshConnection(at: now)
    }

    /// Publishes the show and wakes at its next change (after 1 s: 重新连接中…; after 3 s: nothing).
    private func refreshConnection(at now: NovaInstant) {
        connectionShow = connection.show(at: now)
        connectionTick?.cancel()
        connectionTick = nil
        guard let next = connection.nextChange(at: now) else { return }
        let clock = connectionClock
        connectionTick = Task { @MainActor [weak self] in
            do { try await clock.sleep(until: next) } catch { return }
            guard let self, !Task.isCancelled else { return }
            let now = clock.now
            if let line = self.connection.tick(at: now) { RuntimeLog.agent.notice("\(line, privacy: .public)") }
            self.refreshConnection(at: now)
        }
    }

    /// A new notice restarts the 3 s and replaces the old one; it never stacks.
    func showSpeakerNotice(_ text: String) {
        speakerNoticeID += 1
        let id = speakerNoticeID
        speakerNotice = text
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(SpeakerRejectionNotice.duration.milliseconds)))
            if let self, self.speakerNoticeID == id { self.speakerNotice = nil }
        }
    }
}

/// Non-secret settings of the drive screen (UserDefaults).
/// F-13 §14 item 6: lets the player's end callback reach the port built after it.
final class PreviewBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: ITunesPreviewMusic?
    var music: ITunesPreviewMusic? {
        get { lock.withLock { value } }
        set { lock.withLock { value = newValue } }
    }
}

/// F-07 §16 item 1: the session's `ReplyAudioKeeper` behind a lock (provider events arrive on one task).
final class KeptReplyAudio: @unchecked Sendable {
    private let lock = NSLock()
    private var keeper: ReplyAudioKeeper
    init(_ keeper: ReplyAudioKeeper) { self.keeper = keeper }
    func with<T>(_ body: (inout ReplyAudioKeeper) -> T) -> T { lock.withLock { body(&keeper) } }
}

enum DriveSettings {
    /// Qianfan model for the optional vision backend; the Android name is still an EVIDENCE_REQUEST.
    static let qianfanVisionModel = "ernie-4.5-turbo-vl"
    /// Demo start point (珠海市人民政府, GCJ-02), so no personal location is shown or used (REC-003).
    static let demoOrigin = GeoCoordinate(latitude: 22.270715, longitude: 113.576726, datum: .gcj02)
    /// F-16a 位置来源: on (default) = the phone's own fix; off = the demo start point for recordings (REC-003).
    static let useDeviceLocation = "use_device_location"
    /// F-04a 抗噪: only a human voice opens the mic or interrupts her (default on).
    static let noiseSuppression = "noise_suppression"

    /// F-08 §17 item 10 (T-022e) 「可以打断她（实验）」: talking over her can stop her (default off).
    static let interruptible = "interruptible_experimental"

    /// F-12 §17 item 1 (T-031f) 「保存对话记录（测试用）」: default off; read at session start.
    static let conversationRecord = "conversation_record_test"

    /// F-18 §15 item 1 (T-046c) 「联网搜索（实验）」: default off; read at session start.
    static let webSearch = "web_search_experimental"
    /// F-18 §21 items 2, 8 (T-046i): one constant; turn it off if the note makes her stop answering (row 8).
    static let destinationNotes = true

    static func searchesWeb(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: webSearch) as? Bool ?? false
    }

    /// F-13 §14 item 2, §15 item 1 (T-032c) 「曲库地区」: default 香港; a saved CN or unknown value is rewritten as HK.
    static func musicCountry(_ defaults: UserDefaults = .standard) -> MusicCountry {
        let saved = defaults.string(forKey: MusicCountry.settingKey)
        let country = MusicCountry.resolve(saved: saved)
        if saved != nil, saved != country.rawValue { defaults.set(country.rawValue, forKey: MusicCountry.settingKey) }
        return country
    }

    /// F-07 §16 item 1 (T-020c) 「保存她的原声」: default off; read at session start.
    static func keepsReplyAudio(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: ReplyAudioKeeper.settingKey) as? Bool ?? false
    }

    static func recordsConversation(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: conversationRecord) as? Bool ?? false
    }

    static func isInterruptible(_ defaults: UserDefaults = .standard) -> Bool {
        // F-08 §18 item 6 (T-022f): on by default.
        defaults.object(forKey: interruptible) as? Bool ?? true
    }

    static func usesNoiseSuppression(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: noiseSuppression) as? Bool ?? true
    }

    static func usesDeviceLocation(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: useDeviceLocation) as? Bool ?? true
    }

    /// F-15a 导航方式: 真实导航 (default) or 模拟导航; 演示起点 always simulates.
    static let navigationMode = "navigation_mode"

    static func navigationModeSetting(_ defaults: UserDefaults = .standard) -> NavigationModeSetting {
        defaults.string(forKey: navigationMode).flatMap(NavigationModeSetting.init(rawValue:)) ?? .default
    }

    /// The trip's mode, read when a route is requested and when guidance starts.
    static func naviMode(_ defaults: UserDefaults = .standard) -> NaviMode {
        NavigationModeSetting.mode(navigationModeSetting(defaults),
                                   source: usesDeviceLocation(defaults) ? .device : .demo)
    }

    /// F-01 §14 item 6 (T-060a) 「唤醒词」: on by default; read when the wake listener is applied.
    static let wakeWord = "wake_word"

    static func wakeWordOn(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: wakeWord) as? Bool ?? true
    }
}

/// Keychain Gemini key as the realtime credential (OQ-IOS-15: ephemeral tokens later).
struct KeychainRealtimeCredentials: RealtimeCredentialSource {
    func credential() async throws -> RealtimeCredential {
        guard let key = try KeychainCredentialStore().value(for: .geminiAPIKey), !key.isEmpty else {
            throw RealtimeError(.credential)
        }
        return .apiKey(key)
    }
}

/// F-05 §15 (T-016q): the 百炼 key (saved for search, F-18 §40) for the Qwen voice model. Never logged (I-7).
struct KeychainQwenRealtimeCredentials: RealtimeCredentialSource {
    func credential() async throws -> RealtimeCredential {
        guard let key = try KeychainCredentialStore().value(for: .qwenAPIKey), !key.isEmpty else {
            throw RealtimeError(.credential)
        }
        return .apiKey(key)
    }
}

/// The demo start point stands in for the car's position.
struct DemoLocation: LocationProvider, LocationUpdates {
    /// The navigation flow's own clock: a fix is judged fresh against it (F-16 §3).
    let clock: SystemClock

    func latestFix() async -> LocationFix? {
        LocationFix(coordinate: DriveSettings.demoOrigin, horizontalAccuracyMeters: 10, timestamp: clock.now)
    }

    var source: LocationSource { .demo }

    /// F-16b: the demo point never moves, so one fix.
    func updates() -> AsyncStream<LocationFix> {
        AsyncStream { continuation in
            continuation.yield(LocationFix(coordinate: DriveSettings.demoOrigin, horizontalAccuracyMeters: 10,
                                           timestamp: clock.now))
            continuation.finish()
        }
    }
}

/// Applies AgentCore effects to the real provider, playback and screen.
struct RuntimeSink: AgentEffectSink {
    /// F-05 §15 item 2 (T-016q): Gemini Live or Qwen-Audio realtime, by 「语音模型」.
    let realtime: any LiveVoiceProvider
    /// F-12 §17: the test record, nil when the setting is off.
    let record: ConversationRecord?
    let config: SessionConfig
    /// F-07 §18 item 1 (T-020e): the voice model's judged audio, the only voice she has.
    let direct: DirectReplyLane?
    let audio: LiveAudio
    let model: DriveModel
    let speechOutput: SpeechOutputSwitch
    let fallbackVoice: any FallbackGuidanceVoice
    let gate: GateBox
    /// Reports `guidanceEnded` to the core for a sentence that never reached the guidance lane.
    let guidanceEnded: @Sendable (GuidanceID) async -> Void
    /// F-24 §14 item 4: the offline cap ended the session; the runtime releases the microphone and audio session.
    let offlineEnded: @Sendable () async -> Void
    /// F-01 §14 items 9-12 (T-060a): the sound and `wake-to-listening` when a woken session first listens.
    let wakeWatch: WakeSessionWatch
    /// F-24 §15 item 4 (T-016j): the runtime keeps the handle in memory; never logged or written (I-7).
    let keepHandle: @Sendable (String?) async -> Void
    /// F-09b §6 item 1 (T-016p): one completed exchange for the runtime's in-memory summary (I-7).
    let onExchange: @Sendable (ConversationExchange) -> Void

    func keepResumption(_ handle: String?) async { await keepHandle(handle) }

    func exchange(_ exchange: ConversationExchange) { onExchange(exchange) }

    func provider(_ command: ProviderCommand) async {
        switch command {
        case .connect(let connection, let resume): await realtime.connect(config, resume: resume, connection: connection)
        case .close: await realtime.close()
        case .toolResponses(let responses):
            for r in responses {
                record?.submit(.toolResult(name: r.name, ok: r.result.ok, code: r.result.code?.rawValue,
                                           data: .object(r.result.data), elapsedMs: r.elapsedMs))
            }
            await realtime.sendToolResponses(responses)
        case .text(let turns, let complete):
            if let record, let text = turns.last?.text,
               // F-05a §15 item 7: WRONG_LANGUAGE writes its own line through `languageLine`.
               let reason = CorrectionReason.allCases.first(where: { reason in reason != .wrongLanguage && LanguagePack.all.values.contains { pack in reason.instruction(pack) == text } }) {
                record.submit(.correction(reason.rawValue))
            }
            // F-18 §21 item 7: a destination note (the only text sent with turnComplete false).
            if let record, !complete, let text = turns.last?.text {
                if text == AgentState.destinationNote(nil) {
                    record.submit(.contextNote(destination: nil))
                } else if let name = text.firstRange(of: "「").flatMap({ open in  // T-096i: understanding only: reads the sent note back for the record
                    text[open.upperBound...].firstRange(of: "」").map { String(text[open.upperBound..<$0.lowerBound]) }  // T-096i: as above
                }), text == AgentState.destinationNote(name) {
                    record.submit(.contextNote(destination: name))
                }
            }
            await realtime.sendText(turns, turnComplete: complete)
        case .interruptReply:
            realtime.sendEmptyActivity()
            gate.stopped()
        case .cancelReply:
            // F-08 §18 item 3 (T-022f): Gemini's empty activity / Qwen's `response.cancel`; the candidate stays.
            // T-022f review: when a sent driver utterance already ended after the stop (its activityEnd went out on
            // the capture queue first), its own start cancelled her reply and a cancel now would cancel the answer to
            // it, so none is sent. While it is still open the cancel goes (Gemini skips it, Qwen needs it).
            if !gate.sentUtteranceEndedSinceStop { realtime.sendEmptyActivity() }
            // §18 item 2: the flush started the echo tail; the stop ends it, so the driver's words are not muted.
            // Not with the speaker lock on: the candidate is adopted only at the verdict, and ending the tail would
            // cut it at unmute into a second utterance (T-022f re-check).
            gate.endEchoTailUnlessLocked()
        }
    }

    func flushPlayback(to epoch: Epoch) {
        record?.submit(.flushed)
        audio.flush(to: epoch)
        direct?.flushed(to: epoch)
        // F-04 §14: her reply stopped sounding (barge-in or void); the gate's echo tail starts now.
        gate.setPlaying(reply: false)
    }
    func cancelRevoicing(_ epoch: Epoch) async {
        direct?.flushed(to: epoch)
    }
    func newReply() async {
        audio.replyBegan()  // F-13a §7 (T-032h): the duck lines' ms count from here
    }
    /// F-07 §15 items 3, 5: Gemini's judged audio to the reply lane, and the turn's timing line once.
    func playReplyAudio(_ pcm: PCMBuffer, turn: TurnID) async {
        guard let direct, speechOutput.mode == .spoken else { return }
        if let line = direct.play(pcm, turn: turn, on: audio) {
            RuntimeLog.agent.notice("\(line.logLine, privacy: .public)")
            record?.submit(.voiceGemini(line))
        }
    }
    func publish(_ view: AgentViewState) async {
        await MainActor.run {
            // F-24 §17 item 2: §14's 等待网络… wins while waiting.
            if model.view.waitingForNetwork != view.waitingForNetwork {
                model.connectionEvent(.network(waiting: view.waitingForNetwork))
            }
            model.view = view
            // F-05a §16 item 1: the driver's line comes from the core (Gemini's text, checked), never the local text.
            if model.driverLine != view.driverLine { model.driverLine = view.driverLine }
        }
        if view.offlineEnded { await offlineEnded() }
    }

    func diagnostic(_ event: DiagnosticEvent) {
        RuntimeLog.agent.notice("\(event.logLine, privacy: .public)")
        switch event {
        case .claimHeld: record?.submit(.held)
        case .claimCut(let turn, let ms): record?.submit(.claimCut(turn: turn, playedMs: ms))  // F-07 §15 item 8
        case .asyncToolDropped(let tool): record?.submit(.toolDropped(tool))  // F-18 §27 item 4
        case .asyncResultDropped, .asyncResultViaText: record?.submit(.toolResultLine(event.logLine))  // F-18 §37
        case .stateNote(let reason): record?.submit(.stateNote(reason))  // F-09b §8
        case .summaryNote(let n, let age): record?.submit(.summaryNote(exchanges: n, ageS: age))  // F-09b §8
        case .contextNote(let fields): record?.submit(.nowNote(fields: fields))  // F-09b §14 item 8
        case .screenLine(let screen): record?.submit(.screen(screen))  // F-09b §16 item 9
        case .bargeIn(let qualified): record?.submit(.bargeIn(stopped: qualified))
        case .resumed: record?.submit(.session("reconnected"))
        // F-05 §15 item 5 (T-016q review): `qwen reconnect fresh=yes`.
        case .qwenReconnect: record?.submit(.qwen(event.logLine))
        // F-15b §62 item 12 (T-040zo): `handoff said tool=plan_trip ms=<from dispatch>`.
        case .handoffSaid: record?.submit(.trip(event.logLine))
        // F-24 §15 item 8 (T-016j): numbers and codes only, never the handle.
        case .sessionGaveUp(let ms, let attempts, let code): record?.submit(.sessionGaveUp(ms: ms, attempts: attempts, code: code))
        case .sessionResume(let handle, let result): record?.submit(.sessionResume(handle: handle, result: result))
        case .sessionState(let state):
            for effect in wakeWatch.sessionState(state) {
                switch effect {
                case .playCue: audio.playCue(WakeCue.pcm)
                case .wakeToListening(let ms): record?.submit(.wakeToListening(ms: ms))
                }
            }
        default: break
        }
    }

    func screenHidden(_ kind: ScreenTextKind, text: String) {
        record?.submit(.screenHidden(kind: kind, text: text))
    }

    /// F-05a §15 item 7 (T-016m): codes and numbers only, so the same line goes to the log and the record (I-8).
    func languageLine(_ line: ReplyLanguageLine) {
        RuntimeLog.agent.notice("\(line.logLine, privacy: .public)")
        record?.submit(.languageLine(line))
    }

    /// F-14 fallback voice: rendered off the core, played on the guidance lane. A sentence that cannot
    /// be rendered still ends, so the relay moves on.
    func speakGuidance(_ text: String, id: GuidanceID) async {
        let voice = fallbackVoice
        let audio = audio
        let ended = guidanceEnded
        // A render that never finishes must not stall the relay: after 6 s the sentence ends unspoken.
        let once = OnceFlag()
        Task {
            let pcm = try? await voice.render(text)
            guard once.claim() else { return }
            if let pcm { audio.playGuidance(pcm, id: id) } else { await ended(id) }
        }
        Task {
            try? await Task.sleep(for: .seconds(6))
            if once.claim() { await ended(id) }
        }
    }

    func uplink(open: Bool) { gate.setForcedClosed(!open) }
}

/// Vehicle tools, refreshing the car card after each call.
struct ObservedVehicleExecutor: ToolExecutor {
    let inner: any ToolExecutor
    let vehicle: SimulatedVehicle
    let model: DriveModel
    /// F-09b §5 (T-031j): the core hears the new state.
    var changed: @Sendable () async -> Void = {}

    func execute(_ call: ToolCall) async -> ToolResult {
        let result = await inner.execute(call)
        // F-12 §14 item 11: which tool the policy blocked and by which rule (a closed set), never values.
        if result.code == .vehicleBlocked {
            let rule = result.data["blocked"]?.stringValue ?? "unknown"
            RuntimeLog.agent.notice("vehicleBlocked \(call.name, privacy: .public) \(rule, privacy: .public)")
        }
        let climate = await vehicle.climateState()
        let cabin = await vehicle.cabinState()
        await MainActor.run {
            model.climate = climate
            model.cabin = cabin
            // T-096i: a status line of codes (`<tool> → ok|<CODE>|failed`), not text.
            model.toolLine = "\(call.name) → \(result.ok ? "ok" : (result.code?.rawValue ?? "failed"))"
        }
        await changed()
        return result
    }
}

/// F-19 dialler: `tel://` opens the system call sheet, which asks once more before calling.
struct SystemPhoneDialer: PhoneDialer {
    var canPlaceCalls: Bool {
        get async {
            await MainActor.run { URL(string: "tel://10086").map { UIApplication.shared.canOpenURL($0) } ?? false }
        }
    }

    func dial(_ number: String) async -> Bool {
        let digits = number.filter { $0.isNumber || $0 == "+" }
        guard !digits.isEmpty, let url = URL(string: "tel://\(digits)") else { return false }
        // F-05 §14 item 3: an Apple completion handler; a repeat is dropped and logged.
        let opened = try? await withCheckedThrowingContinuation { (done: CheckedContinuation<Bool, any Error>) in
            let once = ResumeOnce(done)
            Task { @MainActor in
                UIApplication.shared.open(url, options: [:]) { opened in
                    if !once.resume(returning: opened) {
                        RuntimeLog.agent.notice("\(CallbackSite.phoneDial.logLine, privacy: .public)")
                    }
                }
            }
        }
        return opened ?? false
    }
}

/// `describe_camera_view` from the model: opens the window first (OQ-CAM-2), shows 看画面中… and the answer.
/// Orders lens-label updates: the newest number wins.
final class LensOrder: @unchecked Sendable {
    private let lock = NSLock()
    private var latest: UInt64 = 0
    func take() -> UInt64 { lock.withLock { latest += 1; return latest } }
    func isLatest(_ n: UInt64) -> Bool { lock.withLock { latest == n } }
}

struct ObservedCameraExecutor: ToolExecutor {
    let runtime: AgentRuntime

    func execute(_ call: ToolCall) async -> ToolResult {
        // F-21 §15 item 5: whether the model asked for the camera, and how it went (no image, no answer text).
        let lens = call.arguments["camera"]?.stringValue.flatMap(CameraLens.init(rawValue:))
        RuntimeLog.agent.notice("toolCall name=describe_camera_view camera=\(lens?.rawValue ?? "default", privacy: .public)")
        let result = await runtime.askCamera(call.arguments["question"]?.stringValue ?? "", camera: lens)
        RuntimeLog.agent.notice("toolResult name=describe_camera_view ok=\(result.ok, privacy: .public) code=\(result.code?.rawValue ?? "none", privacy: .public)")
        return result
    }
}

/// F-18 §14 item 5: which live-info kind the model asked for and the result code; never the values (I-8).
struct ObservedLiveInfoExecutor: ToolExecutor {
    let inner: LiveInfoExecutor
    /// F-15b §50 item 6 (T-040w): 「正在查天气…」/「正在查…」 while it runs, nothing once the answer arrives.
    var work: WorkProgressBoard? = nil

    func execute(_ call: ToolCall) async -> ToolResult {
        let kind = call.arguments["kind"]?.stringValue.flatMap { ToolCatalog.liveInfoKinds.contains($0) ? $0 : nil } ?? "other"
        RuntimeLog.agent.notice("toolCall name=query_live_info kind=\(kind, privacy: .public)")
        // F-15b §62 item 12 (T-040zo): the spinner row 「正在查：<query>」 at once while it runs; no spoken line.
        let step = call.arguments["query"]?.stringValue.map(WorkProgress.lookingUp)
            ?? WorkProgress.searchTitle(tool: "query_live_info", kind: kind)
        work?.start(.search, step: step, immediate: true)
        let result = await inner.execute(call)
        work?.clear(.search)
        RuntimeLog.agent.notice("toolResult name=query_live_info ok=\(result.ok, privacy: .public) code=\(result.code?.rawValue ?? "none", privacy: .public)")
        return result
    }
}

/// F-15b §62 item 12 (T-040zo): `web_search` and `show_place` show the spinner row 「正在查：<query or name>」 while they
/// run (they return in 2–4 s); no spoken line. The row's text is shown on screen only, never logged (I-8).
struct LookingUpExecutor: ToolExecutor {
    let inner: any ToolExecutor
    let work: WorkProgressBoard

    func execute(_ call: ToolCall) async -> ToolResult {
        let what = call.arguments["query"]?.stringValue ?? call.arguments["name"]?.stringValue ?? ""
        work.start(.search, step: WorkProgress.lookingUp(what), immediate: true)
        let result = await inner.execute(call)
        work.clear(.search)
        return result
    }
}

/// The composition root (ios-architecture §4): one live session with every adapter wired.
@MainActor
final class AgentRuntime {
    let model: DriveModel
    /// F-15b §50 item 6 (T-040w): the steps shown while a trip is planned or a live-info search runs (DriveView).
    let work: WorkProgressBoard
    /// F-26 §5 item 1 (T-095a): the app language, resolved once at launch (`RuntimeHolder`) and passed to every part
    /// that shows text built in NovaCore (no global).
    let language: AppLanguage
    /// F-27 (T-096a): this run's language pack, chosen once by `RuntimeHolder` (`RuntimeHolder.pack`) and passed in.
    let pack: LanguagePack
    /// F-04 §15 (T-004k): the running tool calls; `DriveView` shows the background-work caption from it.
    let background = BackgroundWorkBoard()
    /// F-18 §35 item 5, §39 (T-046x, T-046zb): the event store (Application Support/events.json, local only, I-8) and
    /// the keyword searches with one extraction call, one run at a time. Lines go to the log and the running record.
    private lazy var events: EventFinder = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let store = EventStore(storage: FileEventStorage(url: dir.appendingPathComponent("events.json")))
        let line: @Sendable (String) -> Void = { [weak self] text in
            // I-8: event names and the query text go to the local record only (EventLogLine).
            if let logged = EventLogLine.forLog(text) { RuntimeLog.agent.notice("\(logged, privacy: .public)") }
            Task { @MainActor in self?.sessionRecord?.submit(.events(text)) }
        }
        let key: @Sendable () -> String? = { try? KeychainCredentialStore().value(for: .qwenAPIKey) }
        // F-27 T-096d: the extraction, venue and poster prompts come from the pack.
        let pack = self.pack
        // F-18 §46 (T-046zi): with a Tavily key, three Tavily searches, the extraction on §40's text chain, Tavily Extract
        // of the kept events' pages, posters and venue/hour on qwen3.5-omni-flash; an event without a sure venue, hour
        // and dates is dropped. A Tavily search that failed every try runs once on §41's search. Item 11: with no Tavily
        // key, §41's search and §39's extraction as before §42. Decided per run.
        let tavilyKey: @Sendable () -> String? = { try? KeychainCredentialStore().value(for: .tavilyAPIKey) }
        // §46 items 0, 7: on the Tavily path only verified events and Tavily windows answer; a run replaces its cities'
        // events in the window (an event dropped now is gone).
        return EventFinder(store: store, work: work, onLine: line, verified: { tavilyKey()?.isEmpty == false }) { onProgress in
            if let k = tavilyKey(), !k.isEmpty {
                return TavilyEventRun(web: TavilyClient(key: tavilyKey, fallback: QwenEventSearcher(key: key), onLine: line),
                                      extractor: RetryingEventExtractor(QwenEventExtractor(key: key), onLine: line), reader: QwenOmniReader(key: key),
                                      clock: SystemClock(),
                                      sources: { cities in await store.sources(cities: cities) },
                                      saveSources: { await store.recordSources($0) },
                                      onProgress: onProgress, pack: pack, onLine: line)
            }
            return EventSearchRun(searcher: QwenEventSearcher(key: key), extractor: QwenEventExtractor(key: key), clock: SystemClock(),
                                  pack: pack, onProgress: onProgress, onLine: line)
        }
    }()

    /// F-18 §35 item 5: on app open, the car's city and the open trip's city, when not searched recently (§39 item 5) (search
    /// on only; in the background, no line, no spinner).
    func refreshEvents(location: any LocationProvider, web: any ReverseGeocoder) {
        guard DriveSettings.searchesWeb() else { return }
        let tripCity = model.tripPlan.city
        let browser = events
        Task.detached {
            var cities: [String] = []
            if let fix = await location.latestFix(), let address = try? await web.address(at: CoordinateConverter.gcj02(fix.coordinate)),
               let city = EventCity.from(address: address.formatted) {
                cities.append(city)
            }
            if let tripCity, let city = EventCity.from(address: tripCity), !cities.contains(city) { cities.append(city) }
            if !cities.isEmpty { await browser.refresh(cities) }
        }
    }

    /// F-05a §12 item 7: the bundled speech models start loading when the app starts, off the main actor.
    init(language: AppLanguage, pack: LanguagePack) {
        self.language = language
        self.pack = pack
        model = DriveModel(appLanguage: language)
        work = WorkProgressBoard(clock: SystemClock(), language: language,
                                 onLog: { line in RuntimeLog.agent.notice("\(line, privacy: .public)") })
        LocalSpeechModels.shared.load(language: language)
    }

    /// F-26 §5 item 4a (T-095b): this session's voice name, for the record's session line.
    private var sessionVoice = "Aoede"

    /// T-061: 你好小诺 while idle starts a session (off in the simulator drive test).
    /// F-01 §14: the armed state drives the idle hint; a wake that could not start a session listens again.
    private lazy var wake: WakeListener = WakeListener(clock: navigationClock, onArmed: { [weak self] armed in
        if let model = self?.model, model.wakeArmed != armed { model.wakeArmed = armed }
    }, onWake: { [weak self] at in
        guard let self else { return }
        await self.start(by: .wake(at: at))
        if !self.model.running { await self.wake.update() }
    }, onSpeakerNotice: { [weak self] text in
        // F-04b §14 item 8: a rejected 你好小诺 says so on the idle screen.
        self?.model.showSpeakerNotice(text)
    })
    /// F-01 §14 item 12: writes `wake-unused` for a woken session that sent nothing; set per session in `start`.
    private var wakeEnd: (() -> Void)?
    private var core: AgentCore?
    /// Bumped per session so a delayed end_conversation stop never ends a newer session.
    private var session = 0
    private var audio: LiveAudio?
    private var classifier: SoundAnalysisSpeechClassifier?
    /// F-04a: re-reads the 抗噪 switch when UserDefaults change during a session.
    private var defaultsObserver: NSObjectProtocol?
    private var speakerModelObserver: NSObjectProtocol?
    private var network: NetworkPathWatcher?
    private var tasks: [Task<Void, Never>] = []
    private let vehicle = SimulatedVehicle(pack: L10n.pack)
    let camera = CameraSession()
    private lazy var cameraQuestions: CameraQuestionHandler = {
        func key(_ k: CredentialKey) -> @Sendable () -> String? { { try? KeychainCredentialStore().value(for: k) } }
        func has(_ k: CredentialKey) -> @Sendable () -> Bool {
            { ((try? KeychainCredentialStore().value(for: k)) ?? nil)?.isEmpty == false }
        }
        // F-27 T-096d: the vision system text and the language check come from the app language's pack.
        let pack = self.pack
        // F-20a §14 item 3: the one place the backend order is set (GLM → Gemini → Qianfan).
        let vision = VisionChain([
            VisionBackend(.glm, hasKey: has(.zhipuKey), port: GLMVisionClient(key: key(.zhipuKey), system: pack.prompt.vision,
                                                                              budget: .shared)),
            VisionBackend(.gemini, hasKey: has(.geminiAPIKey), port: GeminiVisionClient(key: key(.geminiAPIKey),
                                                                                        system: pack.prompt.vision, budget: .shared)),
            VisionBackend(.qianfan, hasKey: has(.qianfanKey),
                          port: QianfanVisionClient(key: key(.qianfanKey), model: DriveSettings.qianfanVisionModel,
                                                    system: pack.prompt.vision)),
        ], clock: SystemClock(), log: { line in RuntimeLog.agent.notice("\(line, privacy: .public)") })
        // F-20b: the 前方/后方 label follows a voice-driven switch before the still is taken.
        // Each change takes a number in the handler's order; a main-actor hop that arrives after a newer
        // one is ignored, so the label never ends on a stale lens.
        let model = model
        let order = LensOrder()
        // F-27 §5 item 4 (T-096d fix): an answer still Chinese after the re-ask goes to the record as `han-out`.
        let hanOut: @Sendable (String) -> Void = { [weak self] id in
            Task { @MainActor in self?.sessionRecord?.submit(.hanOut(kind: .model, id: id)) }
        }
        return CameraQuestionHandler(camera: camera, vision: vision, clock: SystemClock(), pack: pack, lensChanged: { lens in
            let n = order.take()
            Task { @MainActor in
                guard order.isLatest(n) else { return }
                model.cameraLens = lens
            }
        }, onHanOut: hanOut)
    }()

    // MARK: Camera (F-20a)

    func toggleCamera() async {
        if model.cameraOpen {
            closeCamera()
        } else {
            await openCamera()
        }
    }

    @discardableResult
    func openCamera() async -> Bool {
        model.cameraDenied = false
        do {
            try await camera.start()
            model.cameraOpen = true
            return true
        } catch CameraError.permissionDenied {
            model.cameraDenied = true
            model.notice = String(localized: "notice.noCameraAccessAllow", bundle: L10n.bundle)
        } catch {
            model.notice = String(localized: "notice.theCameraIsNot", bundle: L10n.bundle)
        }
        return false
    }

    /// F-20b switch button: the other lens; a tap while switching is ignored, a failure keeps the old lens.
    func switchCamera() async {
        guard model.cameraOpen, !model.cameraSwitching else { return }
        model.cameraSwitching = true
        defer { model.cameraSwitching = false }
        if await cameraQuestions.switchLens() == nil {
            RuntimeLog.agent.notice("CAMERA_SWITCH_FAILED")
        }
    }

    /// F-09b §22 (T-031zg): the session's `exit_navigation_mode` executor (screen-confirmed), for a panel's 「×」.
    private var exitTap: (any ToolExecutor)?
    /// F-09b §14E (T-031t): the session's open offer; a card tap picks through it (I-6).
    private var offerBoard: OfferBoard?

    /// F-09b §14E item 1: a tap on offer card `index` is the same pick as saying it.
    func offerTap(_ index: Int) async {
        _ = await offerBoard?.tap(index)
    }

    /// §22 items 2, 4-5: a 「×」 tap closes the panel at once through her close path, even while she speaks or a tool
    /// runs; no model call, no spoken line; `panel close tap <key>` in the record. Without a session the same close:
    /// a sheet or card through `closePanel`, a navigation-flow panel (the trip cards shown before any session, F-15b
    /// §14 item 1) through the app-owned flow with the panel named, as `stopNavigationTap` reaches it.
    func tapClose(_ panel: ScreenPanel) {
        let record = sessionRecord
        if let exit = exitTap {
            Task { await PanelCloseTap.tap(panel, exit: exit, record: { record?.submit(.panelCloseTap($0)) }) }
        } else if ScreenConfirmedExecutor.ownClose[panel] != nil {
            record?.submit(.panelCloseTap(panel))
            closePanel(panel)
        } else if let flow = navigation ?? trip?.navigation {
            Task { await PanelCloseTap.tap(panel, exit: flow, record: { record?.submit(.panelCloseTap($0)) }) }
        }
    }

    /// F-09b §17 item 4 (T-031zb): `exit_navigation_mode` closing the top panel the App owns; the panel's view reports
    /// `off` when it is really gone.
    func closePanel(_ panel: ScreenPanel) {
        switch panel {
        case .tripDetail: model.tripDetail = nil
        case .tripPlans: model.tripPlansOpen = false
        case .camera: closeCamera()
        case .musicCard: model.previewCard = nil
        case .mapPin: model.mapPin = nil
        default: break
        }
    }

    func closeCamera() {
        camera.stop()
        model.cameraOpen = false
        model.cameraAsking = false
        model.cameraAnswer = nil
        let questions = cameraQuestions
        Task { await questions.cancel() }
    }

    /// Voice path and 问一下 both come here; a closed window opens first (OQ-CAM-2). If it cannot open,
    /// nothing is captured and the honest code goes back (§8).
    func askCamera(_ question: String, camera named: CameraLens? = nil) async -> ToolResult {
        if !model.cameraOpen, !(await openCamera()) {
            return model.cameraDenied
                ? ToolDispatcher.failure(.cameraPermissionDenied)
                : ToolDispatcher.failure(.cameraUnavailable)
        }
        model.cameraAsking = true
        model.cameraAnswer = nil
        // F-20b: a voice-driven switch disables the switch button like a tap does.
        let target = named ?? CameraLensChooser.choose(question, current: model.cameraLens)
        let switching = target != model.cameraLens && !model.cameraSwitching
        if switching { model.cameraSwitching = true }
        let result = await cameraQuestions.ask(question, camera: named)
        if switching { model.cameraSwitching = false }
        if result.code != .superseded {
            model.cameraAsking = false
            model.cameraAnswer = result.data["answer"]?.stringValue.map { shownCamera($0) }
        }
        return result
    }

    /// The navigation flow (background policy reads its phase). F-15a §9 (T-040g): built once and owned by the
    /// app, not by a voice session, so there is only ever one engine and one drive; sessions attach to it.
    private var navigation: NavigationController?
    /// The app-owned trip: its engine, location source, saved places and the session currently listening.
    private var trip: AppTrip?
    /// F-15b §11 item 4: the moving rule, sampled once a second for the app's lifetime (not a session's).
    private var tripMonitor: Task<Void, Never>?
    /// F-15b §65 (T-040zr): whether the saved trip is in her context note in this conversation (off at each new one).
    let tripContext = TripContextGate()

    /// F-15b §65 item 2: a touch on the trip screen or a card turns the trip line on (`reason=touch`).
    private func tripTouched() {
        if let line = tripContext.turnOn(.touch) {
            RuntimeLog.agent.notice("\(line, privacy: .public)")
            sessionRecord?.submit(.trip(line))
        }
    }

    /// F-15b §13 item 1 (I-6): a card tap becomes the voice path's tool call; refused while moving. With a session
    /// connected, she gets the §13 item 4 silent note and says nothing.
    func tripTap(_ tap: TripTap) async {
        guard let planner = trip?.planner else { return }
        tripTouched()
        let (_, note) = await planner.tap(tap, moving: model.tripMoving)
        if let note, let core { await core.send(.screenNote(note)) }
    }

    /// F-15b §57 items 1, 5 (T-040zj): a tap on 「结束导航」 does what `exit_navigation_mode` does (the app-owned flow's
    /// exit: guidance stops, route panels close, the trip keeps its plan), while moving too; she gets the tap line,
    /// queued like the screen line.
    func stopNavigationTap() async {
        // The app-owned flow, with or without a session (the trip's flow is the same object a session attaches to).
        guard let flow = navigation ?? trip?.navigation else { return }
        let line = await flow.stopTap()
        if let core { await core.send(.screenNote(line)) }
    }

    /// F-15b §14 item 1: the trip (and the plan saved on the phone) is ready when the drive screen appears, so the
    /// cards are there after a restart before any voice session.
    func prepareTrip() async {
        guard !UITestDrive.enabled else { return }
        let location = SwitchableLocationProvider(device: deviceLocation, demo: DemoLocation(clock: navigationClock),
                                                  useDevice: { DriveSettings.usesDeviceLocation() })
        _ = await appTrip(location: location)
        // F-18 §35 item 5 (T-046x): the app-open event refresh.
        refreshEvents(location: location, web: AmapWebClient(key: { try? KeychainCredentialStore().value(for: .amapWebKey) }))
    }

    /// F-15b §11 item 6: the details sheet of a card (photo, address, opening hours, phone); nothing is spoken.
    /// `touched` false for the voice `show_place` path (F-15b §65 item 2: only the driver's own touch turns the trip
    /// line on; a spoken place is not a use of the trip).
    func openTripDetail(_ card: TripCard, touched: Bool = true) async {
        guard !model.tripMoving else { return }
        if touched { tripTouched() }
        model.tripDetail = card
        model.tripDetailPlace = nil
        model.tripDetailLoading = true
        model.tripIntro = nil
        // §21 item 8: the 高德 detail and the introduction start at once; each shows when it arrives.
        let intro = trip?.intro
        let introTask = Task { await intro?.answer(for: card) ?? .failed }
        let place = card.placeID.hasPrefix("saved_") ? nil : try? await trip?.web.detail(id: card.placeID)
        if model.tripDetail?.placeID == card.placeID {
            model.tripDetailPlace = place ?? nil
            model.tripDetailLoading = false
        }
        let answer = await introTask.value
        guard model.tripDetail?.placeID == card.placeID else { return }
        model.tripIntro = answer
    }

    /// F-09b §16 item 8 (T-031za): opens the details sheet for any place (same loading as a card tap) and reports
    /// whether the sheet holds it, with the introduction when one was found.
    func showPlaceCard(_ card: TripCard) async -> ShowPlaceTool.Shown {
        // §16 item 8 step 3: DriveView shows one sheet at a time; with 我的行程 open the card would not be seen.
        guard !model.tripPlansOpen else { return ShowPlaceTool.Shown(shown: false, intro: nil, address: nil) }
        await openTripDetail(card, touched: false)
        // §16 item 8 step 4 with item 2 built: the sheet holds the place and the display reports it on.
        let onScreen = await ScreenReporter.shared.store.wait(until: { $0.isOn(.tripDetail) },
                                                             timeout: ScreenTuning().screenConfirm, clock: SystemClock())
        guard onScreen, model.tripDetail?.placeID == card.placeID else { return ShowPlaceTool.Shown(shown: false, intro: nil, address: nil) }
        let intro: String? = if case .text(let text)? = model.tripIntro { text } else { nil }
        return ShowPlaceTool.Shown(shown: true, intro: intro, address: model.tripDetailPlace?.address)
    }

    /// F-09b §19 items 3, 5 (T-031zd): draws the one pin (replacing any earlier one); the layer-3 sheets over the map
    /// close so it is seen. Done when the pin's view reports `mapPin` on.
    func showMapPin(_ pin: NovaNav.MapPin) async -> Bool {
        for sheet in NovaNav.MapPin.sheetsClosedOnShow { closePanel(sheet) }
        model.mapPin = pin
        let onScreen = await ScreenReporter.shared.store.wait(until: { $0.isOn(.mapPin) },
                                                             timeout: ScreenTuning().screenConfirm, clock: SystemClock())
        return onScreen && model.mapPin == pin
    }

    /// F-25 §10 row 2 / I-6: a row tap enters AgentCore as `UIIntent.choose`, so it runs through the
    /// dispatcher and executor of the voice choice and she announces its read-back.
    func tapChoice(row: Int) async {
        if let core {
            await core.send(.ui(.choose(row: row)))
        } else if let navigation, UITestDrive.enabled {
            // T-048: no voice session in the simulator test; the same executor and arguments as the
            // `.choose(row:)` intent (row + 1).
            _ = await navigation.execute(ToolCall(id: CallID("ui-\(row)")!, name: "choose_navigation_option",
                                                  arguments: ["index": .int(Int64(row + 1))]))
        }
    }

    /// T-048: the simulator drive. The real `NavigationController` over a scripted search and engine;
    /// `navigate(to:)` stands in for the driver's 「导航去…」.
    func startUITestDrive() async {
        guard UITestDrive.enabled, navigation == nil else { return }
        let model = model
        let flags = AsyncStream.makeStream(of: NavigationFlowState.self, bufferingPolicy: .bufferingNewest(16))
        let clock = SystemClock()
        let navigation = NavigationController(search: ScriptedPlaceSearch(), engine: ScriptedRouteEngine(),
                                              location: DemoLocation(clock: clock), clock: clock,
                                              saved: SavedPlaces(settings: DefaultsSettingsStore()),
                                              language: language, onChange: { snapshot in flags.continuation.yield(snapshot) })
        await navigation.start()
        self.navigation = navigation
        tasks.append(Task {
            for await snapshot in flags.stream { await MainActor.run { model.nav = snapshot } }
        })
    }

    func navigate(to destination: String) async {
        _ = await navigation?.execute(ToolCall(id: CallID("ui-nav")!, name: "navigate_to",
                                               arguments: ["destination": .string(destination)]))
    }

    private var lifecycle: ConversationLifecycle?

    /// T-062 scene-phase bridge: ios-architecture §11.3. In the background only a navigating or
    /// mid-conversation session keeps the mic and socket; SLEEP and DEEP_IDLE end the session.
    func sceneChanged(_ phase: AppScenePhase) async {
        scene = phase
        // F-16a §5: When In Use only, so location updates pause in the background.
        switch phase {
        case .background: await deviceLocation.pause()
        case .foreground: await deviceLocation.resume()
        default: break
        }
        if !UITestDrive.enabled { await wake.update(scene: phase) }
        await reevaluate()
    }

    private var scene = AppScenePhase.foreground
    /// F-16a: the clock that judges fixes, and the phone's location provider. Both live as long as the app,
    /// so a new session keeps the fix it already has; a per-session provider started from nothing and
    /// answered 「还没定位到」 for ~40 s indoors (phone log 2026-10-28). Paused in the background.
    private let navigationClock = SystemClock()
    private lazy var deviceLocation = CoreLocationProvider(clock: navigationClock)
    /// F-16b: 我的位置 on the map, from the same providers and clock as the session (T-044c).
    lazy var mapPosition = MapPositionModel(device: deviceLocation, demo: DemoLocation(clock: navigationClock),
                                            clock: navigationClock)

    /// Starts location at launch when permission was already given, so the first question has a fix.
    /// A first-time permission is still asked at first need (F-23).
    func warmLocation() async {
        guard !UITestDrive.enabled, DriveSettings.usesDeviceLocation(),
              await deviceLocation.authorization() == .authorized else { return }
        await deviceLocation.start()
    }
    private var stopPending = false

    /// Re-applied on every scene, lifecycle or navigation change (§11.3), not only on a scene change:
    /// a trip that ends while the lifecycle sleeps closes the session (no wake word on iOS yet), and in
    /// the background SLEEP / DEEP_IDLE without navigation close the mic and socket.
    func reevaluate() async {
        guard model.running, let lifecycle, let core else { return }
        let thisSession = session
        let state = lifecycle.state
        if state == .sleep || state == .deepIdle, await !(navigation?.current.navigating ?? false) {
            // Like the SLEEP stop: give the last sentence (arrival guidance, a goodbye) 3 s, and never
            // stop mid route swap or while the relay still holds a sentence; re-checked every second
            // until the session may stop or is needed again. One such wait at a time.
            guard !stopPending else { return }
            stopPending = true
            defer { stopPending = false }
            try? await Task.sleep(for: .seconds(3))
            while session == thisSession, let current = await navigation?.current {
                if current.navigating || !(lifecycle.state == .sleep || lifecycle.state == .deepIdle) { return }
                let busy = [.resolvingDestination, .calculatingRoute, .awaitingRouteSelection].contains(current.phase)
                if !busy, await !core.state.relay.busy {
                    stop()
                    return
                }
                try? await Task.sleep(for: .seconds(1))
            }
            return
        }
        let navigating = await navigation?.current.navigating ?? false
        if BackgroundDecision.decide(scene: scene, listening: state, navigating: navigating).keepSocket == false { stop() }
    }

    /// The running session's record (F-05a §13 item 5, camera lines); nil with no session or the record off.
    private var sessionRecord: ConversationRecord?

    /// F-05a §13 item 2: a camera answer that fails the screen check becomes the fallback sentence.
    private func shownCamera(_ answer: String) -> String {
        let shown = ScreenLanguage.cameraLine(answer, pack: pack)
        if shown.hidden {
            RuntimeLog.agent.notice("\(DiagnosticEvent.screenHidden(kind: .camera).logLine, privacy: .public)")
            sessionRecord?.submit(.screenHidden(kind: .camera, text: answer))
        }
        return shown.line
    }

    /// 问一下: the fixed question. The answer shows as her bubble and on the window (F-20a §7 as amended). F-07 §18
    /// (T-020e): the 千问 TTS that could read it out is removed; as with Gemini 原声 before, it is shown only.
    func tapAsk() async {
        let result = await askCamera(pack.prompt.visionTap)
        // Window closed meanwhile (or a newer question): say nothing.
        guard result.code != .superseded, model.cameraOpen else { return }
        // `askCamera` already checked (and recorded) the answer; the advice is the app's own Chinese.
        let line = model.cameraAnswer
            ?? CameraQuestionHandler.screenLine(result, pack: pack) ?? pack.spoken.cameraFallback
        model.cameraAnswer = line
        model.view.subtitle = line
    }

    func start(by origin: SessionOrigin = .tap) async {
        // F-04b §4 item 1: never while enrollment or 校准 holds the microphone (one capture only, ADR-006).
        guard !model.running, !exclusiveCapture else { return }
        CallBudget.shared.newSession()  // F-18 §32 item 1: session counter and repeat history start over
        model.notice = nil
        model.networkEnded = false
        model.connectionEvent(.stopped)  // F-24 §17 item 4: a start clears everything
        // F-23 (T-063): the microphone is asked at the first talk; a denial is explained.
        let mic: PermissionStatus = switch MicrophonePermission.current {
        case true?: .granted
        case false?: .denied
        case nil: .notDetermined
        }
        switch PermissionCoordinator.action(for: .firstTalk, status: mic, pack: pack) {
        case .proceed: break
        case .request:
            guard await MicrophonePermission.request() else {
                model.notice = PermissionCoordinator.explanation(.microphone, pack: pack)
                return
            }
        case .explain(_, let message):
            model.notice = message
            return
        }
        let store = KeychainCredentialStore()
        switch SettingsReadiness(credentials: store, settings: DefaultsSettingsStore()).sessionBlocker {
        case .geminiConsentMissing?:
            model.notice = String(localized: "notice.firstAcceptTheGemini", bundle: L10n.bundle)
            return
        case .some:
            model.notice = String(localized: "notice.firstSaveAGemini", bundle: L10n.bundle)
            return
        case nil:
            break
        }
        // F-07 §18 item 1 (T-020e): her voice is the voice model's own audio; there is no source to choose.
        model.notice = nil
        let voiceLines = VoiceLineSink()

        let model = model
        let audio = LiveAudio()
        // F-13a §3 item 3 (T-032g): the saved media and voice levels are the engine's lane gains from the start.
        AppVolume.shared.output.attach(audio)
        // F-05 §15 items 1-2 (T-016q): the saved 「语音模型」, read at session start; one provider per choice.
        let qwenKeySaved = ((try? store.value(for: .qwenAPIKey)) ?? nil)?.isEmpty == false
        let voiceModel = VoiceModel.effective(in: DefaultsSettingsStore(), qwenKeySaved: qwenKeySaved)
        RuntimeLog.agent.notice("voiceModel \(voiceModel.modelID, privacy: .public)")
        let connector = URLSessionWebSocketConnector(onDuplicate: { site in
            RuntimeLog.agent.notice("\(site.logLine, privacy: .public)")
        })
        // F-24 §16 item 3 (T-020b): why each socket closed; the code and 80 characters of the reason only.
        let onClose: @Sendable (SessionClosedLine) -> Void = { line in
            RuntimeLog.agent.notice("\(line.logLine, privacy: .public)")
            voiceLines.record?.submit(.sessionClosed(line))
        }
        let provider: any LiveVoiceProvider = voiceModel.isQwen
            // T-016r: the fixed Beijing endpoint (`QwenRoute.realtimeEndpoint`), not the saved 千问 voice API Host.
            ? QwenRealtimeProvider(credentials: KeychainQwenRealtimeCredentials(), connector: connector, onClose: onClose, onLine: { line in
                                       // F-05 §15 items 5-6: numbers only (I-8).
                                       RuntimeLog.agent.notice("\(line, privacy: .public)")
                                       voiceLines.record?.submit(.qwen(line))
                                   })
            : GeminiLiveProvider(credentials: KeychainRealtimeCredentials(), connector: connector, onClose: onClose)
        // F-07 §18 items 1, 5 (T-020e): the model's judged audio plays on the reply lane for every voice model; the
        // timing line reads `source=gemini` or `source=qwen-realtime`.
        let direct: DirectReplyLane? = DirectReplyLane(source: voiceModel.timingSource)
        let navigationClock = self.navigationClock
        let device = deviceLocation
        // F-16a: read per request, so switching 位置来源 in 设置 applies to the next question.
        let location = SwitchableLocationProvider(device: device,
                                                  demo: DemoLocation(clock: navigationClock),
                                                  useDevice: { DriveSettings.usesDeviceLocation() })
        // Starts CoreLocation now without waiting for a fix, so setup is not held up; the first request
        // waits up to `firstFixWait` itself (F-16a §4).
        if DriveSettings.usesDeviceLocation() {
            if scene == .background { await device.pause() }
            Task { await device.start() }
        }
        let trip = await appTrip(location: location)
        let web = trip.web
        let savedPlaces = trip.savedPlaces
        let navigation = trip.navigation
        let flags = AsyncStream.makeStream(of: NavigationFlowState.self, bufferingPolicy: .bufferingNewest(16))
        // F-18 §21 item 1: written by the navigation stream below, read by web_search.
        let currentDestination = DestinationHolder()
        // F-18 §23 item 5: the driver's last final words, only for the search model's message and the local record.
        let driverWords = DriverWordsHolder()
        // This session listens to the trip from now on; it first sees the trip as it is (a drive that went
        // on after the last session, F-15a §9 OQ-NAVM-5).
        trip.listeners.attach(flags.continuation)
        flags.continuation.yield(await navigation.current)
        self.navigation = navigation
        // F-12 §14 item 11: every vehicle action passes the policy; speed is the phone's when fresh, else unknown.
        let speedKmh: @Sendable () async -> Double? = { [location, navigationClock] in
            guard let fix = await location.latestFix(), let mps = fix.speedMetersPerSecond,
                  navigationClock.now - fix.timestamp < .seconds(10) else { return nil }
            return mps * 3.6
        }
        let port = PolicedVehiclePort(vehicle, speedKmh: speedKmh)
        // F-09b §3 item 1 (T-031c): one comfort path, the model decides. F-09b §4 (T-031j): every ok change of one
        // model turn is kept for the undo; F-09b §5: the core hears the car's state after each change.
        let carState = CoreRelay()
        let musicRef = MusicRef()
        let snapshot: @Sendable () async -> CarStateSnapshot = { [vehicle] in
            let climate = await vehicle.climateState()
            let cabin = await vehicle.cabinState()
            return CarStateSnapshot(acOn: climate.powerOn, temperatureC: climate.targetTemperatureCelsius,
                                    fanLevel: climate.fanLevel, windows: cabin.windows,
                                    driverSeat: cabin.seatHeights[.driver] ?? CabinLimits.seatDefault,
                                    musicPlaying: await musicRef.port?.isPlaying ?? false, speedKmh: await speedKmh())
        }
        let changeSets = self.changeSets
        let vehicleTools = ObservedVehicleExecutor(
            inner: ChangeSetRecorder(inner: VehicleToolExecutor(port: port), port: port, store: changeSets),
            vehicle: vehicle, model: model, changed: { await carState.send(.vehicleState(await snapshot())) })
        // F-18: adcodes cached 30 min (T-033); 和风 weather answers 10 min inside QWeatherClient (§31).
        let cache = LiveInfoCache(geocoder: web, clock: SystemClock())
        // F-18 §15 item 1, §16: 「联网搜索（实验）」 is read once here, at session start.
        let webSearch = DriveSettings.searchesWeb()
        RuntimeLog.agent.notice("webSearch \(webSearch ? "on" : "off", privacy: .public)")
        // F-18 §26 (T-046o): 高德 geocoding with the name check, Open-Meteo for foreign places and later days. The log
        // gets the source, ok and reason only (I-8).
        // F-18 §30 (T-046s): both Open-Meteo hosts go over the app's own TCP+TLS connection, never URLSession, so
        // QUIC cannot be chosen. The weather line also goes to the record.
        let openMeteo = OpenMeteoClient(transport: RawHTTPTransport { host, port, request, timeout in
            try await TCPHTTPFetcher.fetch(host: host, port: port, request: request, timeout: timeout)
        })
        // F-18 §31 (T-046t): 和风天气 first for every weather answer, over URLSession with 高德's time limit; the
        // keys are read at each request, so a key saved in 设置 counts at once.
        let qweather = QWeatherClient(host: { try? KeychainCredentialStore().value(for: .qweatherHost) },
                                      key: { try? KeychainCredentialStore().value(for: .qweatherKey) })
        let liveInfo = LiveInfoExecutor(webSearch: webSearch, navigation: navigation, geocoder: cache, location: location,
                                        amapLookup: web, forecastLookup: openMeteo, forecast: openMeteo, qweather: qweather,
                                        onWeather: { log in
            RuntimeLog.agent.notice("\(log.line, privacy: .public)")
            voiceLines.record?.submit(.weather(log.line))
        }, pack: self.pack)  // F-27 §4 item 2 (T-096c): results built in the session pack
        var executors: [String: any ToolExecutor] = [:]
        for name in VehicleToolExecutor.tools { executors[name] = vehicleTools }
        // F-12: scenarios go through the same simulated vehicle; the car card refreshes after each run.
        // F-13: the bundled loop on the media lane. F-13 §14 (T-032b): play_music streams iTunes 30 s previews;
        // song names reach the record through the tool result only, never RuntimeLog (I-8).
        let lane = LaneMusicPlayer(audio: audio)
        let previewBox = PreviewBox()
        // F-13 §18 item 7 (T-032f): a media-lane command that waited or ran over 200 ms; numbers only.
        audio.onSlowCommand { line in
            RuntimeLog.agent.notice("\(line, privacy: .public)")
            voiceLines.record?.submit(.music(line))
        }
        // F-03 §14 (T-021q): another app took the microphone; codes only.
        audio.onAudioLine { line in voiceLines.record?.submit(.audio(line)) }
        // F-13a §7 (T-032h): `duck on` / `duck off`; numbers only (I-8).
        audio.onDuckLine { line in
            RuntimeLog.agent.notice("\(line, privacy: .public)")
            voiceLines.record?.submit(.volume(line))
        }
        let previewPlayer = EnginePreviewPlayer(audio: audio) { Task { await previewBox.music?.ended() } }
        let preview = ITunesPreviewMusic(player: previewPlayer, clock: SystemClock(),
                                         country: { DriveSettings.musicCountry() },
                                         stopBundled: { await lane.stop() },
                                         log: { line in RuntimeLog.agent.notice("\(line, privacy: .public)") },
                                         // F-13 §17 item 6 (T-032e): the music lines also go to the record.
                                         record: { line in voiceLines.record?.submit(.music(line)) },
                                         onCard: { [model] card in Task { @MainActor in model.previewCard = card } })
        previewBox.music = preview
        let music = PreviewAwareMusic(base: lane, preview: preview)
        musicRef.port = music
        let musicTools = MusicToolHandler(music: music, named: preview, clock: SystemClock())
        for name in MusicToolHandler.tools { executors[name] = musicTools }
        executors[VehicleStateTool.tool] = VehicleStateTool(port: port, music: music,
                                                            navigating: { await navigation.current.navigating },
                                                            speedKmh: speedKmh)
        // F-09b §4, §8: `undo ok=<yes|no> restored=<n>` to the log and the record (numbers only, I-8).
        executors[UndoLastChangeTool.tool] = ObservedVehicleExecutor(
            inner: UndoLastChangeTool(port: port, store: changeSets, onLine: { line in
                RuntimeLog.agent.notice("\(line, privacy: .public)")
                voiceLines.record?.submit(.undo(line))
            }),
            vehicle: vehicle, model: model, changed: { await carState.send(.vehicleState(await snapshot())) })
        for name in NavigationController.tools { executors[name] = navigation }
        for name in TripPlanner.tools { executors[name] = trip.planner }
        executors["query_live_info"] = ObservedLiveInfoExecutor(inner: liveInfo, work: work)
        executors[SavePlaceExecutor.tool] = SavePlaceExecutor(places: savedPlaces, search: web, pack: pack)
        // F-09b §16 item 8 (T-031za), §18 (T-031zc): show_place(name, city); code looks up exactly that (on screen, her city),
        // fills and shows the card; done only when the sheet holds that place. `show place` line: codes only (I-8).
        let placesOnScreen: @Sendable () async -> [Place] = { [model] in
                let nav = await navigation.current
                // F-16 §15 item 2: a listed name 高德 could not find is not a place to show a card for.
                var places = nav.phase == .awaitingDestinationSelection || nav.alongRouteList
                    ? nav.places.filter { !nav.unlocated($0) } : []
                if let destination = nav.destination,
                   nav.phase == .awaitingRouteSelection || nav.phase == .calculatingRoute || nav.phase == .navigating {
                    places.append(destination)
                }
                let stops = await MainActor.run {
                    model.tripCardsHidden || model.tripList.isEmpty ? [] : model.tripList.stops.filter(\.placed).map(\.place)
                }
                return places + stops
            }
        let carCityCode: @Sendable () async -> String? = { [location, web] in
            guard let fix = await location.latestFix() else { return nil }
            return try? await web.adcode(at: fix.coordinate)
        }
        executors[ShowPlaceTool.tool] = ShowPlaceTool(
            onScreen: placesOnScreen,
            search: web,
            cityCode: carCityCode,
            present: { [weak self] card in
                guard let self else { return ShowPlaceTool.Shown(shown: false, intro: nil, address: nil) }
                return await self.showPlaceCard(card)
            },
            clock: SystemClock(),
            shownPlaces: trip.shownPlaces,
            onLine: { line in
                RuntimeLog.agent.notice("\(line, privacy: .public)")
                voiceLines.record?.submit(.trip(line))
            })
        // F-09b §19 (T-031zd): show_on_map(name, city); the same lookup, one pin and a small card, never a route.
        executors[ShowOnMapTool.tool] = ShowOnMapTool(
            onScreen: placesOnScreen,
            search: web,
            cityCode: carCityCode,
            car: { [location] in await location.latestFix()?.coordinate },
            pin: { [weak self] pin in await self?.showMapPin(pin) ?? false },
            clock: SystemClock(),
            shownPlaces: trip.shownPlaces,
            onLine: { line in
                RuntimeLog.agent.notice("\(line, privacy: .public)")
                voiceLines.record?.submit(.trip(line))
            })
        // F-09b §14E (T-031t): stage E. offer_choices opens the cards and code runs the picked option; the lookups
        // hand out place ids for it. Outcomes go to her as a note; lines are codes and counts only (I-8).
        let offerPlaces = OfferPlaces()
        let offerLine: @Sendable (String) -> Void = { line in
            RuntimeLog.agent.notice("\(line, privacy: .public)")
            voiceLines.record?.submit(.trip(line))
        }
        let planner = trip.planner
        let offerBoard = OfferBoard(
            clock: SystemClock(), places: offerPlaces,
            navigate: { place in await navigation.tripNext(place, sar: place.countryCode != nil) },
            planTrip: { call in await planner.execute(call) },
            show: { [model] options in await MainActor.run { model.offerCards = options } },
            onOutcome: { [weak self, pack = self.pack] result in
                let note = OfferBoard.note(result, pack: pack)
                Task { @MainActor in if let core = self?.core { await core.send(.screenNote(note)) } }
            },
            onLine: offerLine)
        self.offerBoard = offerBoard
        executors[OfferChoicesTool.tool] = OfferChoicesTool(board: offerBoard)
        executors[DestinationSuggester.tool] = DestinationSuggester(
            times: web, places: offerPlaces, here: { await navigation.contextCenter()?.coordinate },
            district: carCityCode, onLine: offerLine)
        executors[RestStopFinder.tool] = RestStopFinder(
            search: web, places: offerPlaces, here: { await navigation.contextCenter()?.coordinate },
            routeAhead: {
                // The app has no highway signal yet: a running route counts (§14E item 3).
                let flow = await navigation.current
                return flow.navigating ? flow.routes.first?.polyline : nil
            },
            onLine: offerLine)
        for name in OfferBoard.heldTools {
            if let inner = executors[name] { executors[name] = OfferHeldExecutor(inner, board: offerBoard) }
        }
        executors["describe_camera_view"] = ObservedCameraExecutor(runtime: self)
        executors["place_call"] = PhoneCallHandler(contacts: ContactsStore(), dialer: SystemPhoneDialer(), clock: SystemClock())
        executors[OpenAppExecutor.tool] = OpenAppExecutor(surfaces: TabSurfaces())
        let settings = DefaultsSettingsStore()
        executors[SpeakingStyleHandler.tool] = SpeakingStyleHandler(settings: settings)
        // F-13a §4 (T-032g): the same executor as the 设置 sliders (I-6); not a comfort tool (F-09a §3 item 2).
        executors[VolumeController.tool] = AppVolume.shared.controller
        // F-02: end_conversation sleeps the lifecycle; iOS has no wake word yet, so SLEEP ends the
        // session once the short goodbye has had time to play (PROPOSED 3 s).
        session += 1
        let thisSession = session
        let gate = GateBox(pack: self.pack)
        let lifecycle = ConversationLifecycle(clock: SystemClock()) { effects in
            // Any state change re-applies the background policy (T-062).
            if effects.contains(where: { if case .stateChanged = $0 { true } else { false } }) {
                // F-04a §6: lifecycle changes reset the classifier state.
                gate.resetClassifier()
                Task { @MainActor in
                    guard self.session == thisSession, self.scene == .background else { return }
                    await self.reevaluate()
                }
            }
            guard effects.contains(.stateChanged(.sleep)) else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(3))
                guard self.session == thisSession else { return }
                // SLEEP keeps the session while navigating (listening-lifecycle §2): guidance goes on.
                guard await !navigation.current.navigating else { return }
                guard self.session == thisSession else { return }
                self.stop()
            }
        }
        await lifecycle.send(.wake)
        self.lifecycle = lifecycle
        executors[EndConversationHandler.tool] = EndConversationHandler(lifecycle: lifecycle)
        let speechOutput = SpeechOutputSwitch()
        executors[SpeechOutputHandler.tool] = SpeechOutputHandler(output: speechOutput)
        // F-21: the saved tone is read once here, at session start.
        // F-26 §5 item 3 (T-095b): the instruction, notes and tool texts in the app language.
        let appLanguage = model.appLanguage
        let pack = self.pack
        let instruction = PersonaInstruction.instruction(pack, webSearch: webSearch, style: SpeakingStyle.saved(in: settings))
        // F-09b §15 item 6 (T-031y): the setup's version and this session's fingerprint, from the same texts sent below.
        let agentSetup = AgentSetup(.init(style: SpeakingStyle.saved(in: settings), webSearch: webSearch, language: appLanguage))
        RuntimeLog.agent.notice("\(agentSetup.logLine(model: voiceModel.modelID), privacy: .public)")
        // F-12 §17 (T-031f): off by default; when off nothing is created and nothing below changes.
        let info = Bundle.main.infoDictionary
        let sessionStart = Date()
        let recordFile = DriveSettings.recordsConversation() ? ConversationRecordFile.create(at: sessionStart) : nil
        // F-07 §16 item 1 (T-020c): her received audio per turn, written off the event path.
        let keeper = DriveSettings.keepsReplyAudio()
            ? KeptReplyAudio(ReplyAudioKeeper(record: ConversationFiles.name(for: sessionStart))) : nil
        // F-18 §18 item 6: whether a search key is saved, never its value.
        let searchKeySaved = ((try? KeychainCredentialStore().value(for: .qwenAPIKey)) ?? nil)?.isEmpty == false
        if webSearch { RuntimeLog.agent.notice("webSearch on key=\(searchKeySaved ? "saved" : "missing", privacy: .public)") }
        let record = recordFile == nil ? nil : ConversationRecord.make(enabled: true, header: RecordHeader(
            // F-13a §10 items 1-2 (T-032i): the build's commit, and the tools this session declares to Gemini.
            appVersion: BuildStamp.appVersion(short: info?["CFBundleShortVersionString"] as? String,
                                              build: info?["CFBundleVersion"] as? String,
                                              commit: info?[BuildStamp.infoKey] as? String),
            comfortMode: "model", interruptible: DriveSettings.isInterruptible(),
            speakingStyle: SpeakingStyle.saved(in: settings).rawValue, webSearch: webSearch,
            searchKey: webSearch ? searchKeySaved : nil, startedBy: origin.startedBy,
            declaredTools: ToolCatalog.declarations(webSearch: webSearch).map(\.name),
            agentLines: agentSetup.headerLines(model: voiceModel.modelID), voiceModel: voiceModel.modelID,
            appLanguage: appLanguage))
        if let record, let recordFile { tasks.append(ConversationRecordFile.drainLoop(record, to: recordFile)) }
        voiceLines.record = record
        sessionRecord = record
        AppVolume.shared.records.record = record  // F-13a §7
        // F-01 §14 items 9-12 (T-060a): one watch per session; the line is written before the record closes.
        let wakeWatch = WakeSessionWatch(origin: origin, clock: navigationClock)
        wakeEnd = { if wakeWatch.end() { record?.submit(.wakeUnused) } }
        // F-18 §16 items 3, 6-7 and §17 items 1-8: `web_search` through the search model, only with the setting on.
        if webSearch {
            let qwenKey: @Sendable () -> String? = { try? KeychainCredentialStore().value(for: .qwenAPIKey) }
            // F-18 §18 item 7: with the record off, no exchange is built.
            let onExchange: (@Sendable (WebSearchExchange) -> Void)? = record.map { record in { @Sendable exchange in record.submit(.searchExchange(exchange)) } }
            let destinationName = currentDestination
            let lastWords = driverWords
            executors[WebSearchExecutor.tool] = WebSearchExecutor(
                // F-18 §47 item 1 (T-046zj): Tavily with a Tavily key saved, else §41 (Qwen `web_search`).
                service: LiveWebSearch(tavilyKey: { try? KeychainCredentialStore().value(for: .tavilyAPIKey) },
                                       tavily: TavilyWebSearchClient(key: { try? KeychainCredentialStore().value(for: .tavilyAPIKey) },
                                                                     onExchange: onExchange),
                                       qwen: QwenWebSearchClient(pack: pack, key: qwenKey, onExchange: onExchange)),
                clock: SystemClock(),
                onOutcome: { outcome in
                // F-18 §18 items 3, 8: the whole outcome goes to the local record; the log gets no words (I-8).
                record?.submit(.searchOutcome(outcome))
                switch outcome {
                case .used(let ms, let attempts, let query, _, _):
                    RuntimeLog.agent.notice("webSearchUsed ms=\(ms, privacy: .public) attempts=\(attempts, privacy: .public)")
                    record?.submit(.search(query))
                case .failed(let reason, let ms, let code, _):
                    // I-7, I-8: the cleaned provider code only; never its message, the query, the answer or the key.
                    if let code { RuntimeLog.agent.notice("webSearchError code=\(code, privacy: .public)") }
                    RuntimeLog.agent.notice("webSearchFailed reason=\(reason, privacy: .public) ms=\(ms, privacy: .public)")
                case .date(_, _, let added, let check):
                    RuntimeLog.agent.notice("webSearchDate added=\(added ? "yes" : "no", privacy: .public) check=\(check.rawValue, privacy: .public)")
                case .blocked(let reason):
                    RuntimeLog.agent.notice("webSearchBlocked reason=\(reason, privacy: .public)")
                case .place(_, _, let added, let hint):
                    RuntimeLog.agent.notice("webSearchPlace added=\(added ? "yes" : "no", privacy: .public) hint=\(hint ? "yes" : "no", privacy: .public)")
                }
            }, destination: { destinationName.name }, driverWords: { lastWords.words(for: $0) },
               showPlaces: true)  // F-09b §21 item 1 (T-031zf): search on declares show_places (F-16 §15 item 2)
        } else {
            // Setting off: an undeclared web_search call is UNKNOWN_TOOL, as before T-046c.
            executors[WebSearchExecutor.tool] = UndeclaredToolExecutor()
        }
        // F-18 §35 (T-046x): find_events, declared only with search on; the store and the loop outlive the session.
        if webSearch {
            executors[FindEventsExecutor.tool] = FindEventsExecutor(finder: events, pack: pack, onHandoff: { [weak self] line in
                await MainActor.run { if let core = self?.core { Task { await core.send(.handoffLine(line, tool: .findEvents)) } } }
            })
        } else {
            executors[FindEventsExecutor.tool] = UndeclaredToolExecutor()
        }
        // F-09b §16 item 6 (T-031z): closing a panel and playing music answer from the screen state, not from intent.
        // F-15b §62 item 12 (T-040zo): the spinner row while a search or a place card is looked up.
        for name in [WebSearchExecutor.tool, ShowPlaceTool.tool] where !(name == WebSearchExecutor.tool && !webSearch) {
            if let inner = executors[name] { executors[name] = LookingUpExecutor(inner: inner, work: work) }
        }
        let screen = ScreenReporter.shared.store
        let screenTuning = ScreenTuning()
        for name in ["exit_navigation_mode", "control_music", "play_music"] {
            if let inner = executors[name] {
                // F-09b §17 item 4 (T-031zb): the top sheet, the camera or the music card closes here; done on its own
                // report `off`.
                executors[name] = ScreenConfirmedExecutor(inner, screen: screen, clock: SystemClock(), tuning: screenTuning,
                                                          close: { [weak self, previewBox] panel in
                    if panel == .musicCard { await previewBox.music?.stop() }
                    await MainActor.run { self?.closePanel(panel) }
                })
            }
        }
        // F-15b §65 item 2 (T-040zr): a result that uses the trip turns the trip line on for this conversation.
        let tripContext = self.tripContext
        for (name, inner) in executors {
            executors[name] = TripContextExecutor(inner, gate: tripContext,
                                                  onTripScreen: { await screen.current.isOn(.tripScreen) },
                                                  onLine: { line in
                                                      RuntimeLog.agent.notice("\(line, privacy: .public)")
                                                      record?.submit(.trip(line))
                                                  })
        }
        exitTap = executors["exit_navigation_mode"]  // F-09b §22 item 2 (T-031zg): the 「×」 uses the same close.
        // The live model closes 1007 "Thinking level is not supported for this model." for any level (fixture close1007).
        var config = SessionConfig(systemInstruction: instruction,
                                   tools: ToolCatalog.declarations(webSearch: webSearch, pack: pack),
                                   thinkingLevel: nil)
        // F-26 §5 item 4a (T-095b): Qwen-Audio's voice follows the app language; Gemini stays Aoede.
        config.appLanguage = appLanguage
        sessionVoice = voiceModel.isQwen ? QwenRealtimeCodec.voice(appLanguage) : config.voiceName
        // F-05 §15 item 2 (T-016q): the same instruction and tools; only the model id differs.
        if voiceModel.isQwen { config.model = voiceModel.modelID }
        // gemini-3.8-live does no server-side speech detection: the local gate marks each utterance.
        // F-08 §15 item 1: manual detection, and an activityStart cancels her reply (only the stop's empty one can).
        config.activityDetection = .novaDrive
        let manual = config.activityDetection.manual
        let ended = CoreRelay()
        let sink = RuntimeSink(realtime: provider, record: record, config: config, direct: direct, audio: audio, model: model,
                               speechOutput: speechOutput, fallbackVoice: SystemSpeechGuidanceVoice(language: trip.language), gate: gate,
                               guidanceEnded: { id in await ended.send(.playback(.guidanceEnded(id))) },
                               offlineEnded: { [weak self] in await self?.endedOffline() }, wakeWatch: wakeWatch,
                               keepHandle: { [weak self, session] handle in await self?.keepResumption(handle, session: session) },
                               onExchange: { [weak self] exchange in Task { @MainActor in self?.keepExchange(exchange) } })
        // F-24 §15 item 5 (T-016j): a handle kept by the last give-up is sent once, then forgotten.
        // F-05 §15 item 5 (T-016q review): a kept handle is Gemini's; a Qwen session never sends one (it is still
        // taken, so it is forgotten).
        let kept = keptResumption.take(at: navigationClock.now)
        let resume = voiceModel.resumes ? kept : nil
        // F-15b §65 item 1 (T-040zr): a new conversation starts without the trip line; a resumed one keeps it.
        // F-15b §74 item 1 (T-040zza): so do the find_events ids (a new conversation starts at e1).
        if resume == nil {
            tripContext.reset()
            let ids = events.ids
            Task { await ids.reset() }
        }
        // F-09b §6 item 2 (T-016p): a session without a handle gets the last exchanges, within 30 minutes.
        let summary = resume == nil ? exchanges.summary(at: navigationClock.now, language: appLanguage) : nil
        let core = AgentCore(clock: SystemClock(), sink: sink, tools: ToolRunner(executors: executors, background: background),
                             state: AgentState(truthfulness: .session(webSearch: webSearch),
                                               destinationNotes: webSearch && DriveSettings.destinationNotes,
                                               resume: resume,
                                               languageIdentifier: AppleLanguageIdentifier(),
                                               summary: summary,
                                               // F-05 §15 item 5 (T-016q): Qwen has no background tools and no resume;
                                               // the core keeps this session's exchanges on its own clock for the
                                               // reconnect's summary note.
                                               backgroundTools: voiceModel.backgroundTools,
                                               freshReconnect: voiceModel.resumes ? nil : ExchangeMemory(),
                                               language: appLanguage))
        ended.core = core
        carState.core = core
        // F-09b §5 item 2: the state at start (the connect note), then every 5 s for the speed and the music;
        // the core sends a note only on a change, a speed crossing or a (re)connect.
        await core.send(.vehicleState(await snapshot()))
        tasks.append(Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                await core.send(.vehicleState(await snapshot()))
            }
        })
        self.core = core
        // F-09b §16 items 1-4 (T-031z): what the display shows (the views report into `ScreenReporter`), settled for
        // `screenSettle` and sent to her; the core sends the 屏幕 line on connect and after a change, never mid-reply.
        let screenChanges = AsyncStream.makeStream(of: ScreenState.self, bufferingPolicy: .bufferingNewest(1))
        await screen.onChange { screenChanges.continuation.yield($0) }
        // F-09b §17 item 7 (T-031zb): every view report, at that moment, as a `panel` record line (codes only, I-8).
        // F-15b §60 item 3 (T-040zm): the trip screen going off takes the trip work panel with it.
        await screen.onReport { [record, work] panel, on, after in
            record?.submit(.panel(panel, on: on, after: after))
            if panel == .tripScreen { work.tripScreen(on: on) }
        }
        await core.send(.screen(await screen.current))
        tasks.append(Task {
            for await _ in screenChanges.stream {
                try? await Task.sleep(for: .milliseconds(Int(screenTuning.screenSettle.milliseconds)))
                await core.send(.screen(await screen.current))
            }
        })
        // §16 items 1, 3: musicVolume is the saved media volume; music is on only when the player plays, the volume is
        // above 0 and the media lane's tap measures sound within `mediaCheck`.
        tasks.append(Task { [audio, music] in
            let settings = DefaultsSettingsStore()
            while !Task.isCancelled {
                let volume = VolumeLevels.saved(in: settings).media
                await screen.reportVolume(volume)
                var heard = false
                if volume > 0, await music.isPlaying {
                    heard = await audio.mediaHeard(floor: screenTuning.mediaAudibleRms,
                                                   within: .milliseconds(Int(screenTuning.mediaCheck.milliseconds)))
                }
                await screen.reportMusic(heard: heard)
                try? await Task.sleep(for: .milliseconds(250))
            }
        })
        // F-09b §14 item 1 (T-031p): the `现在` facts every 15 s (place, time); the core sends the note on (re)connect and
        // when one of them other than the time changes. Highway is not known yet: left out. What the screen shows is the
        // `屏幕` line's (F-09b §16 item 4).
        tasks.append(Task {
            var tracker = ContextPlaceTracker()
            var lastPlace: ContextPlace?
            while !Task.isCancelled {
                var place: ContextPlace?
                if let center = await navigation.contextCenter() {
                    if let known = tracker.known(center) {
                        place = known
                    } else {
                        // A failed lookup (no network, a stop abroad) keeps the last place for the same trip
                        // location and is cached for this center, so it is not retried every 15 s.
                        if let address = try? await web.address(at: center.coordinate) {
                            place = ContextPlace(center: center, address: address)
                        } else if let last = lastPlace, last.trip == center.trip {
                            place = last
                        } else {
                            place = ContextPlace(center: center, address: nil)
                        }
                        tracker.looked(center, place)
                    }
                }
                if place != nil { lastPlace = place }
                // F-15b §52 item 2 (T-040zb): the trip line carries the whole plan; §65 (T-040zr): only once the trip
                // is used in this conversation.
                let current = await trip.planner.currentPlan
                let tripPlan = tripContext.noteLine(current, pack: pack)
                // F-15b §72 item 3 (T-040zy): while the full line is off, the short state line (names only).
                let tripState = tripContext.stateLine(current, screenOpen: await screen.current.isOn(.tripScreen), pack: pack)
                await core.send(.context(ContextSnapshot(place: place, onHighway: nil,
                                                         localTime: ContextSnapshot.localTime(Date()), tripPlan: tripPlan,
                                                         tripState: tripState)))
                try? await Task.sleep(for: .seconds(15))
            }
        })
        // F-16 §14 items 5, 9 (T-042c): the trip reads this session's driver-turn count and writes its record.
        trip.session.attach(core: core, record: record)
        // F-26 §5 item 9 (T-095e): the shown names are kept per session.
        trip.shownPlaces?.clear()
        // A new session's turn count starts again: no yes-needed list or no-state carries over.
        await navigation.forgetConfirmations()
        // F-24 §14 item 1: the network path, only while this session exists.
        // One consumer, so a quick lost/restored pair reaches the core in order.
        let paths = AsyncStream.makeStream(of: Bool.self, bufferingPolicy: .unbounded)
        tasks.append(Task { for await available in paths.stream { await core.send(.network(available: available)) } })
        let network = NetworkPathWatcher { available in paths.continuation.yield(available) }
        network.start()
        self.network = network
        // F-05a §12: the driver's words from the bundled sherpa-onnx recognizer (loaded once per app run);
        // Gemini's guess only as a checked fallback (§5 S3) until it is loaded or if it fails.
        let speechModels = LocalSpeechModels.shared
        speechModels.load(language: language)
        // F-05a §16 item 3 (T-016n): the bytes the one-time SenseVoice removal freed, in the next record only.
        if let record, let bytes = SenseVoiceRemoval.takePending() { record.submit(.asrModelRemoved(bytes: bytes)) }
        // The gate's marks and the driver's words reach the core through one stream, in the order they happened
        // (F-08 §16: an utterance the words release is started before the words arrive).
        let gateEvents = AsyncStream.makeStream(of: UplinkEvent.self, bufferingPolicy: .unbounded)
        @Sendable func deliverWords(_ words: DriverWords) {
            // F-05a §16 items 1, 4 (T-016n): these words are never shown; the driver's line is Gemini's text, set by
            // the core (`AgentViewState.driverLine`). They still reach the stop phrase, the echo filter and the guards.
            switch words {
            case .final(let text): record?.submit(.heardLocal(text))
            case .unclear: record?.submit(.heardLocal(nil))
            case .partial: break
            }
            gateEvents.continuation.yield(.words(words))
        }
        let transcript = DriverTranscript(transcriber: BundledTranscriber(models: speechModels), core: core,
                                          clock: SystemClock()) { [gate] words, utterance in
            // F-08 §16-§17: the post-stop hold and the interruption check hear the words at once.
            gate.words(words, utterance: utterance)
            // F-04b §6 item 4 (T-013e): with 声纹锁定 on, a held utterance's words wait for its verdict.
            gate.deliverIfAllowed(words, utterance: utterance, deliverWords)
        }
        // F-04b (T-013e): scoring off the capture thread; released words; record and log lines (numbers only, I-8).
        let speakerService = SpeakerLockService.shared
        gate.onSpeaker(score: { [gate] request in
            speakerService.score(request) { gate.speakerResult($0, for: request) }
        }, words: { words, _ in deliverWords(words) }, check: { line in
            RuntimeLog.agent.notice("\(line.logLine, privacy: .public)")
            record?.submit(.speakerCheck(line))
            // F-04b §14 item 8: a rejected or unknown sentence says so on screen (numbers in the log, text on screen).
            if let text = SpeakerRejectionNotice.text(for: line, pack: L10n.pack) {
                Task { @MainActor in model.showSpeakerNotice(text) }
            }
        }, note: { text in
            // F-04b §19 items 0, 6 (T-013n): numbers and enums only (I-8).
            RuntimeLog.agent.notice("\(text, privacy: .public)")
            record?.submit(.speaker(text))
        })
        // F-04b §19 item 0: the echo-aware VAD hears her playback level and this phone's measured coupling.
        gate.setEchoCoupling(EchoCouplingStore.value)
        audio.onPlaybackLevel { [gate] rms in gate.playbackLevel(rms) }
        tasks.append(Task { await transcript.listen() })
        // Utterance marks and frames in capture order, so the recognizer gets exactly what goes up.
        let transcriptInputs = AsyncStream.makeStream(of: DriverTranscript.Input.self, bufferingPolicy: .bufferingNewest(1024))
        tasks.append(Task {
            for await input in transcriptInputs.stream { await transcript.handle(input) }
        })
        self.audio = audio
        model.climate = await vehicle.climateState()
        model.cabin = await vehicle.cabinState()

        // Provider events, in order, to the core; the driver's words also to the screen.
        tasks.append(Task {
            for await event in provider.events {
                if let record { Self.recordProvider(event.event, record) }
                if let keeper { Self.keepReplyAudio(event.event, keeper) }
                driverWords.observe(event.event)  // F-18 §23 item 5: this turn's final words only; never logged (I-8)
                switch event.event {
                case .userTranscript(let text, let isFinal):
                    if isFinal { CallBudget.shared.newTurn() }  // F-18 §32 item 1: a new driver turn
                    // F-05a: the subtitle comes from `DriverTranscript`; Gemini's text is its fallback only.
                    await transcript.gemini(text, isFinal: isFinal)
                case .replyText(_, let text):
                    gate.herWords(text)  // F-08 §17 item 5, in memory only
                case .responseStarted(let turn):
                    gate.newModelTurn()
                    voiceLines.turn = Int(turn.value)
                case .replyAudio(let turn, _):
                    direct?.received(turn)  // F-07 §15 item 5: first audio received, before the claim gate
                case .failed(let error):
                    RuntimeLog.agent.error("provider failed \(error.code.rawValue, privacy: .public)")
                    // F-24 §17 items 1, 5: the code stays in the log; the screen gets no code and no `notice`.
                    await MainActor.run { model.connectionEvent(.failed(retryable: error.isRetryable)) }
                case .setupComplete:
                    RuntimeLog.agent.notice("provider \(String(describing: event.event), privacy: .public)")
                    await MainActor.run { model.connectionEvent(.setupComplete) }  // F-24 §17 item 3
                case .closed, .goAway, .turnEnded:
                    RuntimeLog.agent.notice("provider \(String(describing: event.event), privacy: .public)")
                default:
                    break
                }
                await core.send(.realtime(event.event, connection: event.connection))
            }
        })
        tasks.append(Task {
            for await event in audio.events {
                // F-08 §17 item 8: reply audio of a turn whose mute already ended.
                if case .replyStarted(let epoch) = event, let line = gate.replyAudioStarted(epoch) {
                    RuntimeLog.agent.notice("\(line, privacy: .public)")
                }
                // F-04 §14: the gate hears whether she is talking first, then the core and the screen.
                if case .replyStarted = event { record?.submit(.playbackStarted) }
                switch event {
                case .replyStarted: gate.setPlaying(reply: true)
                // replyFinished also fires between clauses; she stops talking only when nothing of the reply
                // is left (replyIdle below), so the microphone is not unmuted in a pause mid-reply.
                case .guidanceStarted: gate.setPlaying(guidance: true)
                case .guidanceEnded: gate.setPlaying(guidance: false)
                case .replyFinished, .mediaPlaying, .replyIdle: break
                }
                let talking = gate.sheTalks, hint = gate.stopPhraseWindow
                await MainActor.run {
                    model.sheTalks = talking
                    model.stopHint = hint
                }
                await core.send(.playback(event))
                // F-14: a fallback waits until nothing of her reply is left on the lane.
                if case .replyFinished(let epoch) = event {
                    gate.setPlaying(reply: false)
                    gate.muteEnded(epoch)
                    gate.herTurnEnded()  // F-08 §17 item 5: her words are forgotten echoWindow after playback ends
                    let talking = gate.sheTalks, hint = gate.stopPhraseWindow
                    await MainActor.run {
                        model.sheTalks = talking
                        model.stopHint = hint
                    }
                    record?.submit(.playbackFinished)
                    audio.replyIdle(epoch)  // F-13a §5 item 1 (T-032h): the song comes back up
                    await core.send(.playback(.replyIdle(epoch)))
                }
            }
        })
        // Navigation: the guards' flags, the screen, and each guidance sentence through the relay (F-14).
        tasks.append(Task {
            var relayed: GuidanceID?
            // Overspeed alerts get ids far above the engine's, so they never collide.
            var overspeedID = GuidanceID(1 << 40)
            var overspeed = OverspeedMonitor(clock: SystemClock(), pack: pack)
            for await snapshot in flags.stream {
                // F-18 §21 item 1: the destination for the search and the silent note.
                let name = snapshot.currentDestination
                if name != currentDestination.name {
                    currentDestination.set(name)
                    await core.send(.destination(name))
                }
                await core.send(.navigation(NavigationFlags(navigating: snapshot.navigating,
                                                            guidanceRunning: snapshot.navigating,
                                                            listOpen: snapshot.listOpen)))
                await core.send(.manoeuvreDistance(meters: snapshot.navigating ? snapshot.info?.stepDistanceMeters : nil))
                // F-17 (T-053): the overspeed alert is a guidance sentence, so the arbiter and relay order it.
                if snapshot.navigating, let info = snapshot.info, let alert = overspeed.observe(info) {
                    overspeedID = overspeedID.next()
                    await core.send(.guidancePrompt(alert, overspeedID))
                }
                if snapshot.navigating, let text = snapshot.lastGuidance, let id = snapshot.lastGuidanceID, id != relayed {
                    relayed = id
                    await core.send(.guidancePrompt(text, id))
                }
                if !snapshot.navigating { relayed = nil }
            }
        })
        // Uplink: the local gate decides what is sent and tells the core when the driver speaks.
        tasks.append(Task {
            for await event in gateEvents.stream {
                let output: UplinkGateOutput
                switch event {
                case .words(let words):
                    // F-09b §14E item 1 (T-031t): the driver's final words are read against an open offer first.
                    // The board closes the offer as soon as it matches; a picked action (navigation, a plan) runs in
                    // its own task, so this loop never waits on it (its outcome reaches her as `note.offerResult`).
                    if case .final(let text) = words {
                        Task.detached { _ = await offerBoard.driverTurn(text) }
                    }
                    await core.send(.driverWords(words))
                    continue
                case .bargeInStop:
                    await core.send(.bargeInStop)
                    continue
                case .gate(let o): output = o
                }
                switch output {
                case .speechStarted(let sent):
                    wakeWatch.speechStarted(sentToModel: sent)
                    // F-15b §52 item 11 (T-040zd): a trip abroad on screen → open the Photon connection first
                    // (at most one per 30 s, the search's own limit); the next lookup's first try reuses it.
                    let warms = await MainActor.run { TripPlan.warmsPhoton(model.tripPlan, cardsHidden: model.tripCardsHidden) }
                    if warms {
                        let photon = trip.photon
                        Task.detached { await photon.warmUp() }
                    }
                    // F-04 §14 item 1: the core follows the gate's decision, never re-checks it.
                    await core.send(.speechStarted(recentSpeech: gate.recentSpeech, sentToModel: sent))
                case .utterance(let utterance):
                    // F-04 §14 item 7: numbers and enums only (I-8).
                    RuntimeLog.agent.notice("\(utterance.logLine, privacy: .public)")
                    record?.submit(.utterance(id: utterance.id, sent: utterance.sentToModel, mute: utterance.muteReason.rawValue))
                case .speechStopped:
                    await core.send(.speechStopped)
                case .streamEnd:
                    // Manual detection: activityEnd already closed the utterance.
                    if !manual { await provider.sendAudioStreamEnd() }
                case .audio:
                    break
                }
            }
        })
        let route: @Sendable (UplinkGateOutput) -> Void = { output in
            // Activity marks go out here, on the capture queue, so activityStart precedes the pre-roll frames.
            // F-04 §14 item 1: the gate decided at the utterance's start; its audio, activity marks and stream end
            // follow that one decision.
            let toModel = gate.follow(output)
            if manual, toModel, case .speechStarted = output { provider.sendActivityStart() }
            if toModel, case .speechStopped = output { gate.markSentUtteranceEnded() }
            if manual, toModel, case .speechStopped = output {
                provider.sendActivityEnd()
                direct?.utteranceSent()  // F-07 §15 item 5: first_ms counts from here
            }
            if case .audio(let frame) = output {
                // F-24 §16 item 1: a frame the gate keeps back (closed or muted) sends the held 100 ms piece now.
                if toModel { provider.sendAudio(frame) } else { provider.flushAudio() }
            } else if case .streamEnd = output, !toModel {
                // Nothing of this utterance went up, so there is no stream to end.
            } else {
                gateEvents.continuation.yield(.gate(output))
            }
        }
        gate.onOutput(route)
        // F-08 §17 item 11 (T-022e): the dip is the reply node's volume; the stop reaches the core before the
        // released utterance's speechStarted (same ordered stream).
        gate.onBargeInAction { action in
            switch action {
            case .dip(let on): audio.setReplyDipped(on, byDb: BargeInLive.dipDb)
            case .stop:
                gate.markStop()  // before this step's outputs are forwarded (actions first)
                gateEvents.continuation.yield(.bargeInStop)
            }
        }
        // F-08 §16: the recognizer hears every utterance as the gate cut it, held or not.
        gate.onRaw({ output in
            switch output {
            case .speechStarted: transcriptInputs.continuation.yield(.begin)
            case .speechStopped: transcriptInputs.continuation.yield(.end)
            case .audio(let frame): transcriptInputs.continuation.yield(.frame(frame))
            case .streamEnd, .utterance: break
            }
        }, wordsAvailable: {
            if case .ready = speechModels.availability { true } else { false }
        })
        // One capture only (ADR-006): the wake listener lets go of the mic before the session takes it.
        await wake.update(sessionRunning: true)
        // F-04a: the sound classifier confirms that an onset is a human voice; if it cannot start, the gate
        // keeps F-04 rules (it only confirms once a result has arrived).
        gate.setSuppression(DriveSettings.usesNoiseSuppression())
        gate.setInterruptible(DriveSettings.isInterruptible())
        SpeakerLockService.shared.dropInvalidLock()
        gate.setSpeakerLock(SpeakerLockService.shared.liveThreshold(), early: SpeakerLockService.shared.liveEarlyThreshold())
        // §6: the 抗噪 switch also applies when changed mid-session.
        if let defaultsObserver { NotificationCenter.default.removeObserver(defaultsObserver) }
        defaultsObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                                                                  object: nil, queue: nil) { _ in
            gate.setSuppression(DriveSettings.usesNoiseSuppression())
            gate.setInterruptible(DriveSettings.isInterruptible())
            // F-04b §6 item 10: 声纹锁定 applies mid-session with no restart. Only reads defaults (see setInterruptible).
            gate.setSpeakerLock(SpeakerLockService.shared.liveThreshold(), early: SpeakerLockService.shared.liveEarlyThreshold())
        }
        // F-04b §12 item 5: a speaker model pack that finishes (or fails) mid-session applies with no restart.
        if let speakerModelObserver { NotificationCenter.default.removeObserver(speakerModelObserver) }
        speakerModelObserver = NotificationCenter.default.addObserver(forName: SpeakerModelLocator.changed,
                                                                      object: nil, queue: nil) { _ in
            gate.setSpeakerLock(SpeakerLockService.shared.liveThreshold(), early: SpeakerLockService.shared.liveEarlyThreshold())
        }
        let classifier = SoundAnalysisSpeechClassifier()
        do {
            try classifier.start { result in gate.classified(result) }
        } catch {
            RuntimeLog.agent.error("SPEECH_CLASSIFIER_FAILED")
        }
        self.classifier = classifier
        tasks.append(Task { [model] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                let line = gate.diagnostics + "\n" + speechModels.diagnostics
                // The echo tail ends on a capture frame, not a playback event, so 请说 is refreshed here too.
                let talking = gate.sheTalks, hint = gate.stopPhraseWindow
                // F-04b §6 item 11: fails closed; the chip says how to get her back.
                let speakerDown = gate.speakerUnavailable
                await MainActor.run {
                    model.noiseLine = line
                    if model.sheTalks != talking { model.sheTalks = talking }
                    if model.stopHint != hint { model.stopHint = hint }
                    if model.speakerUnavailable != speakerDown { model.speakerUnavailable = speakerDown }
                }
            }
        })
        // F-08 §14 items 3–4: the stop-phrase spotter hears only her reply and its echo tail; a hit stops her.
        let stopPhrases = StopPhraseFeed(models: speechModels) { [gate] hit in
            // F-04b §6 item 8 (T-013e): with 声纹锁定 on, only the enrolled voice's stop phrase stops her.
            gate.stopPhrase { Task { await core.send(.stopPhraseSpotted(hit)) } }
        }
        audio.onEngineRestart { gate.engineStarted() }
        do {
            try audio.start { frame in
                classifier.feed(frame)
                gate.process(frame)
                stopPhrases.frame(frame, inWindow: gate.stopPhraseWindow)
            }
        } catch {
            model.notice = String(localized: "notice.theMicrophoneCouldNot", bundle: L10n.bundle)
            stop()
            return
        }
        // F-07 §16 item 2 (T-020c): how her reply is played this session.
        let format = audio.playbackFormat.line
        RuntimeLog.agent.notice("\(format, privacy: .public)")
        // F-26 §5 item 4a (T-095b, record format 21): the session line names her voice.
        sessionRecord?.submit(.session(ConversationRecord.sessionStartLine(format: format, voice: sessionVoice)))
        await core.send(.start)
        model.running = true
    }

    /// F-15a §9 (T-040g): the one trip of the app, built at the first session. The engine's location source is
    /// the first session's switchable provider (it reads 位置来源 per request, so it stays right).
    private func appTrip(location: SwitchableLocationProvider) async -> AppTrip {
        if let trip { return trip }
        let model = model
        let navigationClock = self.navigationClock
        let amapKey: @Sendable () -> String? = { try? KeychainCredentialStore().value(for: .amapWebKey) }
        // F-26 §5 items 8-9 (T-095e): the app language resolved at launch (iOS restarts the app when it changes). English:
        // 高德 names and routes in English, OSRM's en.json, Photon lang=en, and the shown names kept for the session.
        let language = self.language
        let shownPlaces: ShownPlaces? = language == .en ? ShownPlaces() : nil
        let web = AmapWebClient(key: amapKey, language: language)
        // Only a usable fix (F-16 §3) starts a route; the demo origin otherwise, but never in 真实导航
        // (F-15a OQ-NAVM-2: no route rather than a fake start). F-15b §5.3: the trip list orders from the same origin.
        let routeOrigin: @Sendable () async -> GeoCoordinate? = {
            guard let fix = await location.latestFix(), LocationQuality.of(fix, at: navigationClock.now) != nil else {
                return DriveSettings.naviMode() == .gps ? nil : DriveSettings.demoOrigin
            }
            return CoordinateConverter.gcj02(fix.coordinate)
        }
        let listeners = TripListeners()
        let tripSession = TripSession()
        // F-15b §47 (T-040s): abroad, routes and recalculations from OSRM inside the app; one OSRM request per second
        // shared with the §36 item 2c table. `route plan` / `route recalc` lines, numbers and enums only (I-8).
        let osrmThrottle = OsrmThrottle()
        // F-15b §51 item 9 (T-040za): the simulated car for `navigate_to near=here` while the trip cards are shown.
        let simulatedCar = SimulatedCarBox()
        let engine = AmapRouteEngine(key: amapKey, origin: routeOrigin,
                                     location: location, clock: navigationClock,
                                     abroadSource: OsrmRouteSource(throttle: osrmThrottle, language: language),
                                     language: language,
                                     onLine: { line in
                                         RuntimeLog.agent.notice("\(line, privacy: .public)")
                                         tripSession.record()?.submit(.trip(line))
                                     },
                                     onGeometry: { geometry in
                                         simulatedCar.set(geometry.car)
                                         Task { @MainActor in model.geometry = geometry }
                                     })
        // F-16 §14 (T-042c): near-first search; the turn count is the uplink gate's (F-04a), never a transcript.
        let nearFirst = NearFirstSearch(
            match: DestinationMatch(pinyin: FoundationPinyinConverter()), geocoder: web,
            driverTurns: { await tripSession.driverTurns() },
            onLine: { line in
                tripSession.record()?.submit(.destSearch(line))
                RuntimeLog.agent.notice("\(line.logLine, privacy: .public)")
            })
        let savedPlaces = SavedPlaces(settings: DefaultsSettingsStore())
        // F-15b §7 (T-040i): the trip lines, codes and numbers only (I-8), to the log and the running record.
        let tripLine: @Sendable (String) -> Void = { line in
            // F-15b §62 item 9 (T-040zo): the planner's JSON and the counts message hold place names: the local record
            // only, never the log (as stop names today, I-8).
            // F-15b §68 item 3 (T-040zu): `trip lookup name=` names a place too: the record only.
            // F-15b §66 item 5 (T-040zs): `trip event link ` names the event and its venue: the record only.
            // F-15b §77 item 6 (T-040zzd): `trip lookup query=` names the place too; one list in NovaCore.
            if !TripPlanner.isRecordOnly(line) {
                RuntimeLog.agent.notice("\(line, privacy: .public)")
            }
            tripSession.record()?.submit(.trip(line))
        }
        // The screen follows the trip with or without a session, in snapshot order.
        let screen = AsyncStream.makeStream(of: NavigationFlowState.self, bufferingPolicy: .bufferingNewest(16))
        Task { @MainActor [weak self] in
            for await snapshot in screen.stream {
                let changed = model.nav.phase != snapshot.phase
                model.nav = snapshot
                // Every phase change re-applies the policy (a failed route swap returns to idle too).
                if changed { await self?.reevaluate() }
            }
        }
        let navigation = NavigationController(search: web, engine: engine, location: location, clock: navigationClock,
                                              saved: savedPlaces, mode: { DriveSettings.naviMode() },
                                              nearFirst: nearFirst, language: language, onTripLine: tripLine) { snapshot in
            screen.continuation.yield(snapshot)
            // The running session, if any, gets the flags.
            listeners.yield(snapshot)
        }
        await navigation.start()
        await navigation.setSimulatedCar { simulatedCar.get() }
        await navigation.setShownPlaces(shownPlaces)
        // F-15b (T-040i): the app's one trip list, next to the navigation controller; it outlives voice sessions.
        // F-15b §14 (T-040l): the plan and the saved plans live in Application Support/trip/.
        // F-15b §4 item 6: Qwen picks among 高德's results with the search model's key; no key → 高德's first result.
        // F-15b §50 item 10 (T-040x): the `qwen fallback` line (route, models, reason, ok, ms only; I-8) to the log.
        QwenFallback.shared.setLog { line in RuntimeLog.agent.notice("\(line, privacy: .public)") }
        // F-18 §32 (T-046u): the day counter survives restarts (UserDefaults); `paid` lines carry counts only (I-8).
        CallBudget.shared.setStore(DefaultsBudgetStore())
        CallBudget.shared.setLog { line in RuntimeLog.agent.notice("\(line, privacy: .public)") }
        QwenFallback.shared.setBudget(.shared)
        let picker = QwenPlacePicker(pack: pack, key: { try? KeychainCredentialStore().value(for: .qwenAPIKey) })
        // §52 item 11 (T-040zd): `photon try=` lines (try number, reason, ms; no place text, I-8) to the log and record.
        let photon = PhotonPlaceSearch(language: language, log: tripLine)
        // F-26 §5 item 10 (T-095f, owner 2026-12-13 "keep Amap"): the planner's lookups ask 高德 in Chinese in every
        // app language, so its Chinese `query` passes the trip name check; language=en names would fail it.
        let tripWeb = AmapWebClient(key: amapKey, language: .zh)
        let planner = TripPlanner(search: tripWeb, navigation: navigation, origin: routeOrigin, clock: navigationClock, picker: picker,
                                  files: AppTripFiles(), onLine: tripLine,
                                  onChange: { list in Task { @MainActor in model.tripList = list } },
                                  onPlans: { plans in Task { @MainActor in model.tripPlans = plans } },
                                  onPlan: { plan in Task { @MainActor in model.tripPlan = plan } },
                                  onHidden: { hidden in Task { @MainActor in model.tripCardsHidden = hidden } },
                                  // F-15b §26 (T-040n): driving times from 高德 /v3/distance, kept 30 minutes.
                                  times: TripTimes(service: web, clock: navigationClock),
                                  // §32: the start is the demo point when there is no usable fix.
                                  startLabel: {
                                      guard let fix = await location.latestFix(),
                                            LocationQuality.of(fix, at: navigationClock.now) != nil else { return "demo" }
                                      return "here"
                                  },
                                  // §29 item 3: the arrival note goes to a connected session, as a screen note.
                                  onNote: { [weak self] note in
                                      Task { @MainActor in if let core = self?.core { await core.send(.screenNote(note)) } }
                                  },
                                  // F-15b §36 item 2b: trips abroad search OpenStreetMap (Photon); Apple's search on a
                                  // China-region phone returns only places in China. §38 item 2: Apple Maps when 高德 fails there.
                                  abroadSearch: photon,
                                  onHandoff: { place in await AppleMapsHandoff.open(place) },
                                  // §36 item 2a: abroad lookups search around the trip city's centre.
                                  abroadCenter: { city in
                                      if let c = await photon.center(city) { return c }
                                      return await AppleCityCenter.find(city)
                                  },
                                  // §36 item 2c (T-040p): abroad driving times from OSRM (高德 refuses them); a failure
                                  // orders on the straight-line estimate.
                                  abroadTimes: TripTimes(service: OsrmDrivingTimes(throttle: osrmThrottle), clock: navigationClock),
                                  // §46 (T-040r): photos abroad from English Wikipedia, within 2 km of the stop.
                                  abroadPhotos: WikipediaPhotos(),
                                  // F-15b §50 items 1 and 9 (T-040v): Qwen `ground` route with web search, the F-18 key.
                                  // F-18 §46 item 12 (T-046zi): back to §41 (Qwen `web_search`).
                                  grounder: QwenTripGrounder(pack: pack, key: { try? KeychainCredentialStore().value(for: .qwenAPIKey) }),
                                  // §50 item 3: the city's centre and country; trip lookups stay inside its box.
                                  abroadArea: { city in await photon.area(city) },
                                  // F-15b §52 item 13 (T-040ze): clearing the whole trip waits for the driver's next turn.
                                  driverTurns: { await tripSession.driverTurns() },
                                  // F-15b §62 item 10 (T-040zo): plan_trip's planner model, the search model's key.
                                  plannerModel: QwenTripPlannerClient(key: { try? KeychainCredentialStore().value(for: .qwenAPIKey) }),
                                  // F-26 §5 items 3-4 (T-095b review): her notes and texts in the app language.
                                  language: language,
                                  // F-27 §5 item 4 (T-096d fix): a plan still Chinese after the re-ask.
                                  onHanOut: { id in tripSession.record()?.submit(.hanOut(kind: .model, id: id)) })
        await planner.restore()
        // §50 item 6 (T-040w): trip steps on screen.
        await planner.setWork(work)
        // F-15b §64 item 2 (T-040zq): events from the F-18 §35 store and loop, with search on only.
        await planner.setEvents(DriveSettings.searchesWeb() ? events : nil)
        // §51 item 8 (T-040z): navigate_to searches Photon when the centre the model names (near=here|place|trip) is
        // outside China; `near=place` geocodes abroad here (area, then centre) and keeps to its country and 50 km.
        await navigation.setAbroad(search: photon, center: { city in
            if let c = await photon.center(city) { return c }
            return await AppleCityCenter.find(city)
        }, area: { city in await photon.area(city) })
        // §51 item 8: near=place in China, 香港, 澳门 and 台湾 geocodes on 高德 /v3/geocode/geo.
        await navigation.setHomeGeocode(web)
        // F-16 §15 item 2 (T-042d): show_places looks names up in the car's city; `show places` line (counts only, I-8) to the log and record.
        await navigation.setCityCode { [location, web] in
            guard let fix = await location.latestFix() else { return nil }
            return try? await web.adcode(at: fix.coordinate)
        }
        await navigation.setExploreLine(tripLine)
        await planner.connectCards()
        // F-15b §21: the card introduction through the Qwen web search (its system text unchanged).
        // F-18 §47 item 1 (T-046zj): Tavily with a Tavily key saved, else Qwen.
        let tavilyKey: @Sendable () -> String? = { try? KeychainCredentialStore().value(for: .tavilyAPIKey) }
        let intro = TripIntro(search: LiveWebSearch(tavilyKey: tavilyKey, tavily: TavilyWebSearchClient(key: tavilyKey),
                                                    qwen: QwenWebSearchClient(pack: pack, key: { try? KeychainCredentialStore().value(for: .qwenAPIKey) })),
                              clock: navigationClock, pack: pack, onLine: tripLine)
        // F-15b §11 item 4: moving at ≥ 8 km/h or while 真实导航 runs; still after 3 s below 3 km/h; a stale fix's
        // speed is unknown. `trip strip moving=<yes|no>` on each change.
        tripMonitor?.cancel()
        tripMonitor = Task { [model] in
            var moving = TripMoving()
            while !Task.isCancelled {
                let fix = await location.latestFix()
                let fresh = fix.flatMap { LocationQuality.of($0, at: navigationClock.now) == nil ? nil : $0 }
                let kmh = fresh?.speedMetersPerSecond.map { $0 * 3.6 }
                let gps = model.nav.navigating && model.nav.mode == .gps
                if let changed = moving.update(speedKmh: kmh, gpsNavigating: gps, at: navigationClock.now) {
                    tripLine(TripMoving.line(changed))
                    model.tripMoving = changed
                    if changed { model.tripDetail = nil }
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
        let trip = AppTrip(navigation: navigation, web: web, savedPlaces: savedPlaces, listeners: listeners, photon: photon,
                           session: tripSession, planner: planner, intro: intro, language: language,
                           shownPlaces: shownPlaces)
        self.trip = trip
        return trip
    }

    /// F-07 §16 item 1: the received audio of each turn, then its WAV next to the records.
    nonisolated static func keepReplyAudio(_ event: RealtimeEvent, _ keeper: KeptReplyAudio) {
        let file: (name: String, wav: Data)?
        switch event {
        case .replyAudio(let t, let pcm): keeper.with { $0.add(t, pcm) }; return
        case .audioDone(let t), .responseDone(let t, _), .interrupted(let t, _): file = keeper.with { $0.finish(t) }
        default: return
        }
        guard let file, let dir = ConversationRecordFile.directory else { return }
        Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? file.wav.write(to: dir.appendingPathComponent(file.name))
        }
    }

    /// F-12 §17 item 4: provider events as record lines (never to `RuntimeLog`).
    nonisolated static func recordProvider(_ event: RealtimeEvent, _ record: ConversationRecord) {
        switch event {
        case .userTranscript(let text, let isFinal): if isFinal { record.submit(.heardGemini(text)) }
        case .responseStarted(let t): record.submit(.turnStarted(t))
        case .replyText(let t, let text): record.submit(.replyText(t, text))
        case .toolCalls(_, let calls):
            for c in calls { record.submit(.toolCall(name: c.name, arguments: c.arguments)) }
        case .audioDone(let t): record.submit(.generationComplete(t))
        case .responseDone(let t, let outcome): record.submit(.turnComplete(t, outcome: outcome.rawValue))
        case .turnEnded(let reason): record.submit(.turnEnded(reason))
        case .setupComplete: record.submit(.session("connected"))
        case .failed(let error): record.submit(.session("failed code=\(error.code.rawValue)"))
        case .closed: record.submit(.session("closed"))
        case .goAway: record.submit(.session("goAway"))
        case .interrupted(let t, let reason): record.submit(.session("interrupted turn=\(t) reason=\(reason.rawValue)"))
        case .replyAudio, .toolCallCancellation, .resumptionHandle: break
        }
    }

    /// F-24 §14 item 4: the session ended quietly after the offline cap; the chip says why until the next start.
    private func endedOffline() {
        guard model.running else { return }
        // F-24 §15 item 4: this stop is not the driver's; the kept handle survives it.
        let kept = keptResumption
        stop()
        keptResumption = kept
        model.networkEnded = true
        model.connectionEvent(.gaveUp)  // F-24 §17 item 4: `SessionEndedChip` owns the text
    }

    /// F-24 §15 item 4 (T-016j): the handle the last give-up or offline cap kept. Memory only (I-7).
    private var keptResumption = KeptResumption()

    /// F-09b §4 item 2 (T-031j): the last comfort change set, across sessions, 5 minutes. Memory only.
    private let changeSets = ChangeSetStore(clock: SystemClock())

    /// F-09b §6 (T-016p): the last 6 exchanges, memory only (I-7); gone on app restart.
    private var exchanges = ExchangeMemory()

    /// §6 item 3: 结束对话 drops what is kept; any other completed exchange is kept.
    private func keepExchange(_ exchange: ConversationExchange) {
        if exchange.tools.contains("end_conversation ok") { exchanges.clear() } else { exchanges.add(exchange, at: navigationClock.now) }
    }

    /// Only for the session still running: a driver stop in between means nothing is kept (item 4).
    private func keepResumption(_ handle: String?, session: Int) {
        guard session == self.session, model.running else { return }
        keptResumption.keep(handle, at: navigationClock.now)
    }

    func stop() {
        // F-24 §15 item 4: the driver stopped a running session: a kept handle is not sent next time.
        if model.running { keptResumption.drop() }
        session += 1
        wakeEnd?()
        wakeEnd = nil
        network?.stop()
        network = nil
        // F-15a §9: the trip is the app's; it keeps going (HUD, marker, progress) with no session listening.
        trip?.listeners.detach()
        trip?.session.detach()
        if let navigation = trip?.navigation { Task { await navigation.forgetConfirmations() } }
        // F-20a §5: session stop closes the camera.
        if model.cameraOpen { closeCamera() }
        // F-13 §14 items 4, 7 (T-032b): the engine stops the preview with the session; its card goes too.
        model.previewCard = nil
        // F-09b §19 item 5 (T-031zd): the map pin goes with the session.
        model.mapPin = nil
        // F-09b §14E (T-031t): the offer cards go with the session.
        model.offerCards = []
        offerBoard = nil
        sessionRecord = nil
        exitTap = nil
        AppVolume.shared.records.record = nil
        AppVolume.shared.output.attach(nil)
        lifecycle = nil
        guard let core else { return }
        let audio = audio
        classifier?.stop()
        classifier = nil
        if let defaultsObserver { NotificationCenter.default.removeObserver(defaultsObserver) }
        defaultsObserver = nil
        if let speakerModelObserver { NotificationCenter.default.removeObserver(speakerModelObserver) }
        speakerModelObserver = nil
        let wake = UITestDrive.enabled ? nil : wake
        Task { [model] in
            await core.send(.stop)
            audio?.stop()
            // ADR-006: the wake listener's voice-processing engine starts only after the session's engine has
            // stopped; two at once raise in setVoiceProcessingEnabled and abort the app. A session started
            // meanwhile keeps the listener off.
            await wake?.update(sessionRunning: model.running)
        }
        tasks.forEach { $0.cancel() }
        tasks = []
        self.core = nil
        self.audio = nil
        // F-04 §15 item 2 (T-004k): a session end empties the background-work caption.
        background.clear()
        model.running = false
        model.view = AgentViewState()
    }

    /// F-04b §4 item 1 (T-013e): enrollment and 校准 use the microphone only with no session running; the wake
    /// listener lets go of it first (one capture only, ADR-006). False while a session runs.
    func beginExclusiveCapture() async -> Bool {
        guard !model.running, !exclusiveCapture else { return false }
        exclusiveCapture = true
        await wake.update(sessionRunning: true)
        return true
    }

    func endExclusiveCapture() async {
        guard exclusiveCapture else { return }
        exclusiveCapture = false
        if !model.running { await wake.update(sessionRunning: false) }
    }

    private var exclusiveCapture = false

    /// Applies the wake policy at launch and after settings change.
    func refreshWake() async {
        guard !UITestDrive.enabled else { return }
        await warmLocation()
        await wake.update(sessionRunning: model.running)
    }
}

enum RuntimeLog {
    static let agent = Logger(subsystem: "com.asapacsin.novadrive", category: "agent")
}

/// What the uplink tells the core, in order: the gate's marks and the driver's words.
enum UplinkEvent: Sendable {
    case gate(UplinkGateOutput)
    case words(DriverWords)
    /// F-08 §17 item 11 (T-022e): confirmed new words; comes before the released utterance's marks.
    case bargeInStop
}

/// F-15b §51 item 9 (T-040za): the latest `RouteGeometry.car` (GCJ-02; nil without a simulated route).
final class SimulatedCarBox: @unchecked Sendable {
    private let lock = NSLock()
    private var car: GeoCoordinate?
    func set(_ value: GeoCoordinate?) { lock.withLock { car = value } }
    func get() -> GeoCoordinate? { lock.withLock { car } }
}

/// The uplink gate behind a lock; it runs on the capture thread.
final class GateBox: @unchecked Sendable {
    /// F-27 §4 item 2 (T-096i): the run's pack, for the 音频测试 line.
    private let pack: LanguagePack
    init(pack: LanguagePack) {
        self.pack = pack
        rejectionLabels = LanguagePack.table(pack.audioTest.rejectionLabels)
    }
    private let lock = NSLock()
    /// Held while outputs are computed and forwarded, so a release from the recognizer's thread and live capture
    /// frames go up in order (`route` takes only `lock`).
    private let order = NSLock()
    private var gate = SpeechUplinkGate()
    /// F-08 §16: after a stop, what goes up waits for the phone's words.
    private var hold = PostStopHold()
    /// F-08 §17 (T-022d): log-only check of what would interrupt her; never changes an output.
    private var shadow = BargeInShadow()
    /// F-08 §17 items 10–11 (T-022e): the live interruption behind 「可以打断她（实验）」.
    private var live = BargeInLive()
    /// What the shell does for a live interruption (dip, stop), called outside the lock and before the outputs.
    private var onBargeIn: (@Sendable (BargeInAction) -> Void)?
    /// F-04b §6 (T-013e): 声纹锁定. Before the post-stop hold; off = bypassed (no scoring, outputs unchanged).
    private var speaker = SpeakerHold()
    /// §6 item 9: an interruption acts only on an accepted utterance.
    private var speakerActions = SpeakerActionHold()
    /// §6 item 4: the words of a held utterance wait for its verdict.
    private var speakerWordsHold = SpeakerWordsHold()
    private var speakerScore: (@Sendable (SpeakerScoreRequest) -> Void)?
    /// §17 item 4: requests leave in order (the scorer's own queue is serial too), so an older kept utterance is
    /// always answered before a newer one.
    private let scoreDispatch = DispatchQueue(label: "com.asapacsin.novadrive.speaker-requests")
    /// §6 item 8: the last 2 s of capture, for a spotted stop phrase.
    private var recentFrames = RecentFrames()
    private var stopCheck = SpeakerPhraseCheck(kind: .stop)
    private var speakerWords: (@Sendable (DriverWords, Int) -> Void)?
    private var speakerCheck: (@Sendable (SpeakerCheckLine) -> Void)?
    /// F-04b §19 items 0, 6 (T-013n): `uplink echo-gate …`, `speaker-split …`, `speaker-echo …` lines.
    private var speakerNote: (@Sendable (String) -> Void)?

    /// `score` runs a request off the capture thread and calls `speakerResult`; `words` delivers released words;
    /// `check` writes the record and log line.
    func onSpeaker(score: @escaping @Sendable (SpeakerScoreRequest) -> Void,
                   words: @escaping @Sendable (DriverWords, Int) -> Void,
                   check: @escaping @Sendable (SpeakerCheckLine) -> Void,
                   note: @escaping @Sendable (String) -> Void = { _ in }) {
        lock.withLock {
            speakerNote = note
            speakerScore = score
            speakerWords = words
            speakerCheck = check
        }
    }

    /// §6 item 10: read on every settings change; off releases what is held, on applies from the next utterance.
    /// F-04b §17 item 6: `early` is the cohort's 1 s threshold (nil: every early check is unknown).
    func setSpeakerLock(_ threshold: Double?, early: Double? = nil) {
        order.lock()
        defer { order.unlock() }
        // §6 item 12: no change (every UserDefaults change calls this) does nothing.
        guard lock.withLock({ speaker.threshold != threshold || speaker.earlyThreshold != early }) else { return }
        let (step, act, forward, released, words) = lock.withLock {
            let sp = speaker.setLock(threshold: threshold, early: early)
            stopCheck.setLock(threshold: threshold)
            let (out, released) = speakerAfter(sp)
            var fed = hold.pass(out)
            fed += replay(released)
            return (liveStep(raw: [], fed, frame: false, speaker: sp), onBargeIn, self.forward, released,
                    speakerWords)
        }
        step.actions.forEach { act?($0) }
        step.outputs.forEach { forward?($0) }
        released.forEach { words?($0.words, $0.utterance) }
    }

    /// The background queue's score for `request`.
    func speakerResult(_ outcome: SpeakerScoreOutcome, for request: SpeakerScoreRequest) {
        order.lock()
        defer { order.unlock() }
        let (step, act, forward, released, words, logs) = lock.withLock {
            let sp = speaker.result(outcome, utterance: request.utterance, generation: request.generation,
                                    kind: request.kind)
            let (out, released) = speakerAfter(sp)
            var fed = hold.pass(out)
            fed += replay(released)
            return (liveStep(raw: [], fed, frame: false, speaker: sp), onBargeIn, self.forward, released, speakerWords,
                    hold.takeLogs() + liveLogs())
        }
        step.actions.forEach { act?($0) }
        step.outputs.forEach { forward?($0) }
        released.forEach { words?($0.words, $0.utterance) }
        logs.forEach { RuntimeLog.agent.notice("\($0, privacy: .public)") }
    }

    /// Under `lock`: words that arrived while an utterance was held reach the post-stop hold after its start.
    private func replay(_ released: [SpeakerWordsHold.Released]) -> [UplinkGateOutput] {
        var fed: [UplinkGateOutput] = []
        for r in released {
            switch r.words {
            case .partial(let t): fed += hold.partial(t, utterance: r.utterance)
            case .final(let t): fed += hold.final(t, utterance: r.utterance)
            case .unclear: fed += hold.final("", utterance: r.utterance)
            }
        }
        return fed
    }

    /// §6 item 4: delivers the words now unless the speaker verdict holds (or dropped) them. Under `order`, so a
    /// release on the scoring thread cannot interleave: released words always follow their utterance's start.
    func deliverIfAllowed(_ words: DriverWords, utterance id: Int, _ deliver: (DriverWords) -> Void) {
        order.lock()
        defer { order.unlock() }
        // §17 item 4: an utterance still waiting for its score (cut at unmute) holds its words too.
        let now = lock.withLock {
            speakerWordsHold.words(words, utterance: id, heldUtterance: speaker.isHeld(id) ? id : speaker.heldUtterance)
        }
        if now { deliver(words) }
    }

    /// §6 item 8: a spotted stop phrase stops her only on the enrolled voice when locked; `act` runs when it may.
    func stopPhrase(_ act: @escaping @Sendable () -> Void) {
        let decision = lock.withLock { stopCheck.hit(recent: recentFrames.frames) }
        switch decision {
        case .act: act()
        case .ignore: break
        case .verify(let request):
            let started = Date()
            SpeakerLockService.shared.score(request) { [self] outcome in
                let waitMs = Int(Date().timeIntervalSince(started) * 1000)
                let (verdict, check) = lock.withLock {
                    (stopCheck.result(outcome, check: request.utterance, generation: request.generation, waitMs: waitMs),
                     speakerCheck)
                }
                guard let verdict else { return }
                check?(verdict.line)
                if verdict.act { act() }
            }
        }
    }

    /// §6 item 11: scoring failed while locked.
    var speakerUnavailable: Bool { lock.withLock { speaker.locked && speaker.unavailable } }

    /// Under `lock`: dispatches the request and check lines, resolves held words. Returns the outputs for the
    /// post-stop hold and the words to deliver.
    private func speakerAfter(_ sp: SpeakerHold.Step) -> ([UplinkGateOutput], [SpeakerWordsHold.Released]) {
        // §17 item 2: the early request goes first.
        let requests = [sp.earlyRequest, sp.request].compactMap { $0 } + sp.rescore
        // One serial queue: requests reach the scorer in the order they were made, across frames too.
        if !requests.isEmpty, let score = speakerScore { scoreDispatch.async { requests.forEach(score) } }
        let checks = speaker.takeChecks()
        if !checks.isEmpty, let check = speakerCheck { DispatchQueue.global().async { checks.forEach(check) } }
        // F-04b §19 item 3: an accepted window split the utterance; its echo frames are never sent (kept or queued).
        if let split = sp.split {
            let kept = live.dropKept(split.dropFrames, utterance: split.utterance)
            speakerActions.dropAudio(split.dropFrames - kept, utterance: split.utterance)
        }
        let notes = gate.takeEchoGateLines() + speaker.takeNotes()
        if !notes.isEmpty, let note = speakerNote { DispatchQueue.global().async { notes.forEach(note) } }
        let released = speakerWordsHold.decided(sp.decided, utterances: sp.decidedUtterances)
        return (sp.outputs, released)
    }

    /// Called on every UserDefaults change: takes `order`, so nothing on the capture or forward path may write
    /// UserDefaults (it would deadlock on this non-recursive lock).
    func setInterruptible(_ on: Bool) {
        order.lock()
        defer { order.unlock() }
        let (step, act, forward) = lock.withLock {
            // F-08 §18 items 1, 4 (T-022f): on, a voice of 300 ms stops her and Voice ID does not hold the stop.
            shadow.stopOnVoice = on
            speakerActions.stopNow = on
            return (live.setEnabled(on), onBargeIn, self.forward)
        }
        step.actions.forEach { act?($0) }
        step.outputs.forEach { forward?($0) }
    }
    func onBargeInAction(_ handler: @escaping @Sendable (BargeInAction) -> Void) { lock.withLock { onBargeIn = handler } }

    /// Under `lock`: BargeInLive's lines, the stop line with the open utterance's early check (§17 item 7:
    /// `early=<accepted|rejected|unknown|none>`, none while it is not known), then the early verdict lines.
    private func liveLogs() -> [String] {
        let early = speaker.early
        let label = [SpeakerHold.Early.accepted, .rejected, .unknown].contains(early) ? early.rawValue : "none"
        return live.takeLogs().map { $0.hasPrefix("bargeInStop ") ? $0 + " early=\(label)" : $0 }
            + speakerActions.takeLogs()
    }

    /// One live step, under the lock: the gate sends the rest of an adopted utterance. Its outputs replace
    /// `outputs` (the hold's), with any release after them.
    private func liveStep(raw: [UplinkGateOutput], _ outputs: [UplinkGateOutput], frame: Bool,
                          speaker sp: SpeakerHold.Step = SpeakerHold.Step()) -> BargeInLive.Step {
        let events = shadow.takeEvents()
        let g = gate.guidancePlaying
        let live = frame ? self.live.frame(raw: raw, held: outputs, events: events, guidancePlaying: g)
            : self.live.pass(raw: raw, held: outputs, events: events, guidancePlaying: g)
        // F-04b §6 item 9, §17 items 1, 3: with the lock on, no stop before the utterance is accepted, or before its
        // first second is (the early check); a dip acts at once.
        let open = speaker.heldUtterance
        // F-04b §19 item 3: an accepted window stops her itself when no stop of this utterance waits (the words check
        // judges the whole echo-led utterance and may never get there); its audio then waits for the whole verdict.
        var voice = BargeInLive.Step()
        if let v = sp.voiceAccepted, !speakerActions.hasStop(v.utterance), !gate.holdUntilPause,
           let s = self.live.voiceAccepted(v.utterance, audio: v.audio, gateOpen: gate.phase == .open) {
            voice = s
        }
        // §19 item 4: her echo: the candidate is let go, never carried ahead of the next utterance.
        let echo = sp.echo.map { self.live.echoDropped($0) } ?? BargeInLive.Step()
        let step = speakerActions.early(sp.early, utterance: sp.early == nil ? nil : (sp.earlyUtterance ?? open))
            + speakerActions.step(voice, verdict: speaker.verdict, utterance: sp.voiceAccepted?.utterance ?? open)
            + speakerActions.decided(sp.decided, utterances: sp.decidedUtterances)
            + echo
            + speakerActions.step(live, verdict: speaker.verdict, utterance: open)
        if step.adopt { gate.adoptOpenUtterance() }
        return step
    }
    /// The recognizer hears every gate output, before the hold (so it can hear the words that release it).
    private var raw: (@Sendable (UplinkGateOutput) -> Void)?
    /// F-08 §16 item 2: whether the bundled recognizer can give words; without it nothing is held.
    private var wordsAvailable: @Sendable () -> Bool = { false }

    /// One captured frame: the recognizer gets the gate's outputs, the hold's go to `forward`.
    func process(_ frame: PCMFrame16k) {
        order.lock()
        defer { order.unlock() }
        let (gated, released, rawFeed, forward, logs, step, act) = lock.withLock {
            let r = gate.process(frame)
            if speaker.locked { recentFrames.append(frame) }
            // A stale classifier result is no result (item 3: no classifier result fails closed).
            shadow.frame(r, frame: frame, speechProbability: gate.classifierFresh ? gate.lastSpeechProbability : nil,
                         muteReason: gate.muteReason)
            // §6 items 8–9: when locked every utterance is scored, so neither an interruption nor a transcript stop
            // phrase of a not-sent one acts before its voice is accepted.
            speaker.scoreUnsent = true
            // §17 item 2: the open not-sent utterance is a live candidate while BargeInLive keeps it.
            speaker.earlyCandidate = live.enabled && live.keeping
            // F-04b §18 items 1, 7: her reply playing or its echo tail: the playback bar applies to what starts now.
            speaker.playback = gate.muteReason == .reply || gate.muteReason == .echoTail
            let sp = speaker.frame(r)
            let (fed, released) = speakerAfter(sp)
            let step = liveStep(raw: r, hold.frame(fed), frame: true, speaker: sp)
            return (r, released, self.raw, self.forward,
                    hold.takeLogs() + shadow.takeLogs() + liveLogs(), step, self.onBargeIn)
        }
        gated.forEach { rawFeed?($0) }
        step.actions.forEach { act?($0) }
        step.outputs.forEach { forward?($0) }
        let words = lock.withLock { speakerWords }
        released.forEach { words?($0.words, $0.utterance) }
        logs.forEach { RuntimeLog.agent.notice("\($0, privacy: .public)") }
    }

    func onRaw(_ raw: @escaping @Sendable (UplinkGateOutput) -> Void, wordsAvailable: @escaping @Sendable () -> Bool) {
        lock.withLock {
            self.raw = raw
            self.wordsAvailable = wordsAvailable
        }
    }

    /// F-08 §16: the recognizer's words for utterance `id` (numbered like the gate's starts) may release a held one.
    func words(_ words: DriverWords, utterance id: Int) {
        // F-08 §17: pinyin conversion is slow; never under the lock every capture frame needs.
        let syllables: [String]? = switch words {
        case .partial(let text), .final(let text): BargeInCheck.syllables(text)
        case .unclear: nil
        }
        order.lock()
        defer { order.unlock() }
        let (outputs, forward, logs, step, act) = lock.withLock {
            switch words {
            case .partial(let text): shadow.partial(text, syllables: syllables, utterance: id)
            case .final(let text): shadow.final(text, syllables: syllables, utterance: id)
            case .unclear: shadow.final("", syllables: [], utterance: id)
            }
            let o: [UplinkGateOutput] = switch words {
            case .partial(let text): hold.partial(text, utterance: id)
            case .final(let text): hold.final(text, utterance: id)
            case .unclear: hold.final("", utterance: id)
            }
            let step = liveStep(raw: [], o, frame: false)
            return ([UplinkGateOutput](), self.forward, hold.takeLogs() + shadow.takeLogs() + liveLogs(), step,
                    self.onBargeIn)
        }
        outputs.forEach { forward?($0) }
        step.actions.forEach { act?($0) }
        step.outputs.forEach { forward?($0) }
        logs.forEach { RuntimeLog.agent.notice("\($0, privacy: .public)") }
    }
    var recentSpeech: Bool { lock.withLock { gate.hasRecentSpeech } }
    /// 「她在说话」 on screen: the driver is not sent to the model (her reply, guidance or the echo tail).
    var sheTalks: Bool { lock.withLock { gate.muteReason != .none } }
    /// F-08 §14 item 3: the keyword spotter's window (her reply and its echo tail).
    var stopPhraseWindow: Bool { lock.withLock { gate.stopPhraseWindow } }

    /// F-04 §14 item 3: her playback state, written when it starts and stops, read by the gate at each frame.
    /// F-08 §15 item 2 / §16 items 1–2: a stop ended her reply. The echo-tail mute ends, an open muted utterance is
    /// held unsent to its pause, and the post-stop window starts.
    func stopped() {
        order.lock()
        defer { order.unlock() }
        let (step, act, forward) = lock.withLock {
            gate.endEchoTail()
            let holding = gate.holdStopUtterance()
            hold.stopped(holdingStopUtterance: holding, wordsAvailable: wordsAvailable())
            // F-08 §17 item 12: a candidate that is the stop utterance is never released as a question.
            return (live.stopPhrase(), onBargeIn, self.forward)
        }
        step.actions.forEach { act?($0) }
        step.outputs.forEach { forward?($0) }
    }
    func setPlaying(reply: Bool? = nil, guidance: Bool? = nil) {
        lock.withLock { gate.setPlaying(reply: reply, guidance: guidance) }
    }
    /// F-08 §18 item 2 (T-022f review): the driver's voice stopped her; the echo tail the flush started ends now.
    func endEchoTail() {
        order.lock()
        defer { order.unlock() }
        lock.withLock { gate.endEchoTail() }
    }
    func endEchoTailUnlessLocked() {
        order.lock()
        defer { order.unlock() }
        lock.withLock { if !speaker.locked { gate.endEchoTail() } }
    }
    /// F-08 §18 item 3 (T-022f review): whether a driver utterance sent to the model has ended since the last stop.
    private var endedSinceStop = false
    func markStop() { lock.withLock { endedSinceStop = false } }
    func markSentUtteranceEnded() { lock.withLock { endedSinceStop = true } }
    var sentUtteranceEndedSinceStop: Bool { lock.withLock { endedSinceStop } }
    /// F-04b §19 item 0 (T-013n): one 10 ms frame of her playback as played.
    func playbackLevel(_ rms: Double) { lock.withLock { gate.playbackLevel(rms: rms) } }
    /// §19 item 0: the echo coupling the 音频测试 echo trial measured on this phone (nil: the default 0.5).
    func setEchoCoupling(_ coupling: Double?) { lock.withLock { gate.setEchoCoupling(coupling) } }
    /// F-08 §17 items 3 and 5: the engine (re)started; her words and the end of her turn. Kept as syllables only.
    func engineStarted() { lock.withLock { shadow.engineStarted() } }
    func herWords(_ text: String) {
        let syllables = BargeInCheck.syllables(text)  // outside the lock
        lock.withLock { shadow.herWords(syllables: syllables) }
    }
    func herTurnEnded() { lock.withLock { shadow.herTurnEnd() } }
    /// F-08 §17 item 8: reply audio of a turn whose mute already ended.
    private var muteEnd = MuteEndWatch()
    func muteEnded(_ epoch: Epoch) { lock.withLock { muteEnd.muteEnded(epoch) } }
    func replyAudioStarted(_ epoch: Epoch) -> String? { lock.withLock { muteEnd.replyStarted(epoch) } }
    func newModelTurn() { lock.withLock { muteEnd.newTurn() } }
    /// The gate's decision for the open utterance, as carried by its `speechStarted`; never decided here.
    private var following = true
    func follow(_ output: UplinkGateOutput) -> Bool {
        lock.withLock {
            if case .speechStarted(let sent) = output { following = sent }
            return following
        }
    }

    /// F-04a: classifier results arrive on the classifier's queue; the lock orders them with frames.
    func classified(_ result: SpeechClassification) { lock.withLock { gate.classified(result) } }
    func setSuppression(_ on: Bool) { lock.withLock { gate.suppressionEnabled = on } }
    /// F-04a §6: called on every lifecycle change.
    func resetClassifier() { lock.withLock { gate.resetClassifier() } }

    /// 音频测试 labels for common SoundAnalysis identifiers; anything else shows its raw id.
    private let rejectionLabels: [String: String]

    func rejectionLabel(_ id: String) -> String {
        id == SpeechUplinkGate.notSpeechID ? pack.audioTest.notSpeech : rejectionLabels[id] ?? id
    }

    /// 「语音概率 0.91 · 噪声 62 dB · 上次拒绝：car_horn」, labels only.
    var diagnostics: String {
        lock.withLock {
            guard gate.suppressionEnabled else { return pack.audioTest.noiseFilterOff }
            let probability = gate.lastSpeechProbability.map { String(format: "%.2f", $0) } ?? "—"
            let decibels = Int((20 * log10(max(gate.noiseRMS, 1) / 32_768) + 96).rounded())
            let rejected = gate.lastRejection.map { pack.audioTest.lastRejection(label: rejectionLabel($0), count: gate.rejections) }
                ?? pack.audioTest.noRejection
            // A stale probability is not shown as live: the classifier failed or stopped sending results.
            return !gate.classifierFresh
                ? pack.audioTest.classifierStale(decibels: decibels)
                : pack.audioTest.live(probability: probability, decibels: decibels, rejected: rejected)
        }
    }
    /// Where outputs that do not come from a frame go (the force-close of an open segment).
    private var forward: (@Sendable (UplinkGateOutput) -> Void)?

    func onOutput(_ forward: @escaping @Sendable (UplinkGateOutput) -> Void) { lock.withLock { self.forward = forward } }

    /// F-08: closed while guidance sounds. Closing an open segment yields speechStopped, the closing
    /// silence and streamEnd, which go out exactly like frame outputs.
    func setForcedClosed(_ closed: Bool) {
        order.lock()
        defer { order.unlock() }
        let (raw, outputs, rawFeed, forward, step, act) = lock.withLock {
            let r = gate.setForcedClosed(closed)
            shadow.observe(r, muteReason: gate.muteReason)
            let sp = speaker.pass(r)
            let (fed, _) = speakerAfter(sp)
            return (r, [UplinkGateOutput](), self.raw, self.forward, liveStep(raw: r, hold.pass(fed), frame: false, speaker: sp),
                    self.onBargeIn)
        }
        raw.forEach { rawFeed?($0) }
        outputs.forEach { forward?($0) }
        step.actions.forEach { act?($0) }
        step.outputs.forEach { forward?($0) }
    }
}

/// True for the first caller only.
final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false

    func claim() -> Bool {
        lock.withLock {
            defer { claimed = true }
            return !claimed
        }
    }
}

/// Lets the sink report back to the core it belongs to (set once the core exists).
/// F-09b §5: the session's music, set once it exists, for the car-state note.
final class MusicRef: @unchecked Sendable {
    private let lock = NSLock()
    private var _port: (any MusicPort)?
    var port: (any MusicPort)? {
        get { lock.withLock { _port } }
        set { lock.withLock { _port = newValue } }
    }
}

final class CoreRelay: @unchecked Sendable {
    private let lock = NSLock()
    private weak var _core: AgentCore?
    var core: AgentCore? {
        get { lock.withLock { _core } }
        set { lock.withLock { _core = newValue } }
    }

    func send(_ event: AgentEvent) async { await core?.send(event) }
}

/// F-07 §14 item 7 (T-020a): the record (made after the provider) and the current turn, for the provider's lines.
final class VoiceLineSink: @unchecked Sendable {
    private let lock = NSLock()
    private var _record: ConversationRecord?
    private var _turn = 0
    var record: ConversationRecord? {
        get { lock.withLock { _record } }
        set { lock.withLock { _record = newValue } }
    }
    var turn: Int {
        get { lock.withLock { _turn } }
        set { lock.withLock { _turn = newValue } }
    }
}

/// F-15a §9 (T-040g): the app's one navigation flow and what it was built with.
struct AppTrip {
    let navigation: NavigationController
    let web: AmapWebClient
    let savedPlaces: SavedPlaces
    let listeners: TripListeners
    /// §52 item 11: Photon (trips abroad); warmed when the driver starts speaking with a trip abroad on screen.
    let photon: PhotonPlaceSearch
    let session: TripSession
    let planner: TripPlanner
    let intro: TripIntro
    /// F-26 §5 items 8-9 (T-095e): the app language read at launch; English mode's shown names (nil in Chinese).
    let language: AppLanguage
    let shownPlaces: ShownPlaces?
}

/// F-16 §14 (T-042c): the running session's core (its driver-turn count) and record, for the trip's search.
final class TripSession: @unchecked Sendable {
    private let lock = NSLock()
    private var core: AgentCore?
    private var current: ConversationRecord?

    func attach(core: AgentCore, record: ConversationRecord?) {
        lock.withLock {
            self.core = core
            current = record
        }
    }

    func detach() {
        lock.withLock {
            core = nil
            current = nil
        }
    }

    func record() -> ConversationRecord? { lock.withLock { current } }

    func driverTurns() async -> Int {
        guard let core = lock.withLock({ core }) else { return 0 }
        return await core.closedDriverTurns
    }
}

/// The trip's snapshots go to the voice session that is running, if any; none while no session is.
final class TripListeners: @unchecked Sendable {
    private let lock = NSLock()
    private var current: AsyncStream<NavigationFlowState>.Continuation?

    func attach(_ continuation: AsyncStream<NavigationFlowState>.Continuation) {
        let old = lock.withLock { () -> AsyncStream<NavigationFlowState>.Continuation? in
            defer { current = continuation }
            return current
        }
        old?.finish()
    }

    func detach() {
        lock.withLock { () -> AsyncStream<NavigationFlowState>.Continuation? in
            defer { current = nil }
            return current
        }?.finish()
    }

    func yield(_ snapshot: NavigationFlowState) { _ = lock.withLock { current }?.yield(snapshot) }
}

/// F-07 §15 items 3, 5 (T-020b): Gemini 原声's reply lane. Judged Gemini audio goes to `LiveAudio` in the epoch the
/// last flush set (so nothing of a voided or stopped reply plays), and each played turn gets its timing line once.
final class DirectReplyLane: @unchecked Sendable {
    private let lock = NSLock()
    private let clock = SystemClock()
    private var epoch = Epoch.initial
    private var sequence = 0
    private var timing: GeminiVoiceTiming

    /// `source`: the timing line's `source=` (F-07 §18 item 5).
    init(source: String = GeminiVoiceLine.geminiSource) { timing = GeminiVoiceTiming(source: source) }

    func flushed(to newEpoch: Epoch) {
        lock.withLock {
            if newEpoch > epoch { epoch = newEpoch }
        }
    }

    func utteranceSent() { lock.withLock { timing.utteranceSent(at: clock.now) } }

    func received(_ turn: TurnID) { lock.withLock { timing.audioReceived(turn: Int(turn.value), at: clock.now) } }

    /// Enqueues `pcm`; returns the turn's timing line the first time its audio plays.
    func play(_ pcm: PCMBuffer, turn: TurnID, on audio: LiveAudio) -> GeminiVoiceLine? {
        let (current, number, line) = lock.withLock { () -> (Epoch, Int, GeminiVoiceLine?) in
            defer { self.sequence += 1 }
            return (self.epoch, self.sequence, self.timing.audioPlayed(turn: Int(turn.value), at: self.clock.now))
        }
        audio.enqueueReply(pcm, epoch: current, sequence: number)
        return line
    }
}
