import Foundation
import NovaKit
import NovaPorts
import NovaTools
import NovaVoice

/// Everything that enters AgentCore (ios-architecture §5.3). M1 subset: no wake, navigation or UI intents yet.
public enum AgentEvent: Sendable, Hashable {
    case start
    case stop
    /// A provider event from the socket opened as `connection`.
    case realtime(RealtimeEvent, connection: Generation)
    /// Local VAD (F-04). `recentSpeech` is `SpeechUplinkGate.hasRecentSpeech` at onset. `sentToModel` is the
    /// gate's one decision (F-04 §14): a not-sent utterance is no driver turn, owes no answer, starts no clock.
    case speechStarted(recentSpeech: Bool, sentToModel: Bool = true)
    case speechStopped
    /// F-05a: the driver's words chosen by `TranscriptSelector`. Once one arrives, Gemini's own
    /// `userTranscript` is ignored (the selector already had it).
    case driverWords(DriverWords)
    /// `ToolRunner` finished `call` of `turn`.
    case toolFinished(TurnID, ToolCall, ToolResult)
    case playback(PlaybackEvent)
    case audioSession(AudioSessionEvent)
    case timer(AgentTimer)
    /// The navigation flow's phase changed; the guards read it (F-09, F-15).
    case navigation(NavigationFlags)
    /// Amap gave a guidance sentence (F-14, `playNaviSoundString:`).
    case guidancePrompt(String, GuidanceID)
    /// `nova_guidance_relay/assistant_speaks_guidance` changed.
    case guidanceRelay(enabled: Bool)
    /// Distance to the next manoeuvre while navigating (R6a); nil when unknown.
    case manoeuvreDistance(meters: Int?)
    /// The media lane's verified now-playing transitions (music.md truthfulness contract).
    case musicPlaying(Bool)
    /// A tap on the screen (I-6): it enters the same dispatcher and executor as the voice call.
    case ui(UIIntent)
    /// F-08 §14 item 4 (T-022a): the on-phone keyword spotter heard a stop phrase while she talked.
    case stopPhraseSpotted(StopPhraseHit)
    /// F-08 §17 item 11 (T-022e): the live check confirmed new words while she talked (setting on). Her reply is
    /// flushed; the released utterance that follows (`speechStarted(sentToModel: true)`, whose activityStart cancels
    /// her turn at Gemini) is the new question. Unlike a stop phrase, nothing is abandoned.
    case bargeInStop
    /// F-24 §14 item 1: `NetworkPathWatcher` says the path went away (false) or came back (true).
    case network(available: Bool)
    /// F-18 §21 item 1 (T-046i): the current destination's cleaned name, or nil when there is none.
    case destination(String?)
    /// F-09b §5 (T-031j): the car's state now (after any change, a tap included, and on speed updates).
    case vehicleState(CarStateSnapshot)
    /// F-15b §13 item 4 (T-040j): a silent note about a screen edit (「[系统] 司机在屏幕上…」); dropped while no
    /// session is connected.
    case screenNote(String)
    /// F-09b §14 item 1 (T-031p): the place, highway, local time, navigating and trip-shown facts now. The core sends
    /// the `现在` note on (re)connect and when one of them (not the time) changes.
    case context(ContextSnapshot)
    /// F-09b §16 item 4 (T-031z): what the display shows now (the App's `ScreenState`, already settled for
    /// `Tuning.screenSettleMs`). The core sends the `屏幕` line on (re)connect and after any key changes.
    case screen(ScreenState)
    /// F-18 §35 item 8 (T-046x): a background tool's handoff line, said by code as for `plan_trip` (`find_events` on
    /// a store miss: the executor knows only then).
    case handoffLine(String, tool: AsyncTool)
}

/// F-09b §5 item 1 (T-031j): what the car-state note says. The same values as `get_vehicle_state`; never a location.
public struct CarStateSnapshot: Sendable, Hashable {
    public var acOn: Bool
    public var temperatureC: Double
    public var fanLevel: Int
    public var windows: [WindowID: Int]
    public var driverSeat: Int
    public var musicPlaying: Bool
    public var speedKmh: Double?

    public init(acOn: Bool, temperatureC: Double, fanLevel: Int, windows: [WindowID: Int], driverSeat: Int,
                musicPlaying: Bool, speedKmh: Double?) {
        self.acOn = acOn
        self.temperatureC = temperatureC
        self.fanLevel = fanLevel
        self.windows = windows
        self.driverSeat = driverSeat
        self.musicPlaying = musicPlaying
        self.speedKmh = speedKmh
    }

    /// Everything but the speed (a speed change alone is no state change; only a crossing is, §5 item 2).
    /// F-09b §16 item 4: music is the `屏幕` line's `music` key, so it is no car-state change either.
    var cabin: CarStateSnapshot { var c = self; c.speedKmh = nil; c.musicPlaying = false; return c }

    /// §5 item 1, exact form.
    public var note: String { note(.zh) }

    /// F-26 §5 item 3 (T-095b): the note in the app language.
    public func note(_ language: AppLanguage) -> String {
        func t(_ c: Double) -> String { c == c.rounded() ? String(Int(c)) : String(format: "%.1f", c) }
        func w(_ id: WindowID) -> Int { windows[id] ?? 0 }
        return Phrasebook.carStateNote(ac: acOn, temperature: t(temperatureC), fan: fanLevel,
                                       windows: [w(.frontLeft), w(.frontRight), w(.rearLeft), w(.rearRight)],
                                       seat: driverSeat, speed: speedKmh.map { String(Int($0.rounded())) }).text(language)
    }
}

/// F-09b §6 item 2 (T-016p): the summary note for a new session without a resumption handle.
public struct SessionSummary: Sendable, Hashable {
    public let text: String
    public let exchanges: Int
    public let ageS: Int

    public init(text: String, exchanges: Int, ageS: Int) {
        self.text = text
        self.exchanges = exchanges
        self.ageS = ageS
    }
}

/// Screen actions (ios-architecture §11.1). Each becomes the tool call the voice path would make.
public enum UIIntent: Sendable, Hashable {
    /// Row `row` (0-based) of the choice list.
    case choose(row: Int)
}

/// What the dispatch guards need to know about navigation (`navigatingNow`, `guidanceRunningNow`).
public struct NavigationFlags: Sendable, Hashable {
    public var navigating: Bool
    public var guidanceRunning: Bool
    public var listOpen: Bool

    public init(navigating: Bool = false, guidanceRunning: Bool = false, listOpen: Bool = false) {
        self.navigating = navigating
        self.guidanceRunning = guidanceRunning
        self.listOpen = listOpen
    }
}

public enum AgentTimer: Sendable, Hashable {
    case session(SessionTimer)
    case pipeline(PipelineTimer)
    /// Relay deadline or bracket of a guidance sentence (F-14).
    case guidance(GuidanceID)
    /// The arbiter asked to be re-evaluated (R6a hold end, uplink tail, R0, 20 s cap).
    case arbiter(NovaInstant)
    /// F-08 §15 item 1: 1 s after the stop's empty activity; no `interrupted` by then is logged.
    case stopSync(NovaInstant)
}

public enum ProviderCommand: Sendable, Hashable {
    /// Open socket `connection`; its events come back tagged with it.
    case connect(connection: Generation, resume: String?)
    case close
    case toolResponses([ToolResponse])
    case text([TextTurn], turnComplete: Bool)
    /// F-08 §15 item 1: `activityStart` then `activityEnd` with no audio between, so Gemini cancels its reply.
    case interruptReply
    /// F-08 §18 item 3 (T-022f): the driver's voice stopped her; the model's reply is cancelled at once (Gemini an
    /// empty activity; Qwen got `response.cancel` at the stop). Unlike `interruptReply`, the gate's stop-phrase handling is not run:
    /// the driver's utterance follows as a question.
    case cancelReply
}

/// What the UI shows (contracts/voice-agent.md §1). A snapshot, not product state.
public struct AgentViewState: Sendable, Hashable {
    public var chip: AssistantChip = .idle
    /// The judged reply text of the current turn (小诺's bubble).
    public var subtitle = ""
    /// F-05a §16 item 1 (T-016n): the driver's line, from Gemini's input transcript only, checked by `ScreenLanguage`
    /// (「（没听清）」 when hidden, empty while waiting or with no Gemini text). The local text never reaches it.
    public var driverLine = ""
    /// Terminal error: the settings message for this code.
    public var configError: RealtimeErrorCode?
    /// F-24 §14 item 3: no network; the chip reads 等待网络… instead of PROCESSING.
    public var waitingForNetwork = false
    /// F-24 §14 item 4: the offline cap ended the session; the chip reads `SessionEndedChip` (F-24 §15 item 6) until a start.
    public var offlineEnded = false

    public init() {}
}

/// Effects in the order they must run (ios-architecture §5.3): flush before notify, and so on.
public enum AgentEffect: Sendable, Hashable {
    case provider(ProviderCommand)
    /// Stop the reply lane and raise the epoch. Always before `cancelRevoicing`.
    case flushPlayback(Epoch)
    case cancelRevoicing(Epoch)
    /// ResponseStarted: a failed previous reply no longer silences this one.
    case newReply
    /// F-07 §15 item 3 (T-020b): judged Gemini audio of `turn` for the reply lane (only without revoicing).
    case playReplyAudio(TurnID, PCMBuffer)
    case startTool(TurnID, ToolCall)
    case cancelTool(CallID)
    case schedule(AgentTimer, at: NovaInstant)
    case cancelTimer(AgentTimer)
    case publish(AgentViewState)
    case diagnostic(DiagnosticEvent)
    /// Speak a guidance sentence with the fallback voice on the guidance lane (F-14). The sink always
    /// answers with `playback(.guidanceStarted)` / `.guidanceEnded` for `id`, or `.guidanceEnded` alone
    /// when the sentence could not be rendered, so the relay moves on.
    case speakGuidance(String, GuidanceID)
    /// The uplink may send (F-08 uplink rules). The gate force-closes while false.
    case uplink(open: Bool)
    /// F-05a §13 item 5: text that failed the screen check (once per text). The sink logs only the kind.
    case screenHidden(ScreenTextKind, String)
    /// F-24 §15 item 4 (T-016j): the session gave up or hit the offline cap; the shell keeps this handle in
    /// memory for the next start. Never logged or persisted (I-7).
    case keepResumption(String?)
    /// F-05a §15 item 7 (T-016m): the language check's record and log line; no words (I-8).
    case languageLine(ReplyLanguageLine)
    /// F-09b §6 item 1 (T-016p): one completed exchange, for the shell's in-memory summary. Never logged or
    /// persisted (I-7).
    case exchange(ConversationExchange)
}

/// F-09b §6 item 1: the driver's line as shown, her final reply text, and the tool results as names and ok/codes.
public struct ConversationExchange: Sendable, Hashable {
    public let driver: String
    public let reply: String
    public let tools: [String]

    public init(driver: String, reply: String, tools: [String]) {
        self.driver = driver
        self.reply = reply
        self.tools = tools
    }
}

/// The single serialisation point (Android's session mutex), as a pure value: `VoiceSession`,
/// `DriverTurnPipeline`, `SpeechArbiter` and `ToolDispatcher` composed. Synchronous; I/O happens in effects.
public struct AgentState: Sendable {
    public private(set) var session = VoiceSession()
    public private(set) var pipeline = DriverTurnPipeline()
    public private(set) var arbiter = SpeechArbiter()
    public private(set) var view = AgentViewState()
    private var dispatcher = ToolDispatcher()
    /// F-10 referents: what the driver really changed lately.
    public private(set) var context = DriverContext()
    private var navigation = NavigationFlags()
    /// Turn state of the current socket. TurnIDs restart at 1 on every socket, so all of it is reset
    /// when a new socket is opened.
    private var openTurn: TurnID?
    /// Turns of an utterance the pipeline gave up on (W3): their late calls and words are dropped.
    private var abandoned: Set<TurnID> = []
    /// Set by the give-up; the next turn to open still belongs to that utterance.
    private var abandonNextTurn = false
    /// F-08 §16 item 3: since the last stop no utterance was sent; a turn Gemini opens now answers nothing of the
    /// driver's and is not spoken (a guidance reading the relay asked for still is).
    private var noUtteranceSinceStop = false
    /// Turns the driver barged into, or that were voided (W2): nothing more of them is spoken, even
    /// before Gemini's `interrupted` arrives.
    private var silenced: Set<TurnID> = []
    /// Driver words of the current utterance, kept from speech onset until the next onset, so the
    /// guards still read them when the tool call arrives.
    private var transcript = ""
    private var speechOnsets = 0
    private var transcriptEpoch = 0
    /// Utterances closed by the uplink gate (F-04a `activityEnd`): F-15a driver turns, counted from audio.
    private var closedTurns = 0
    /// F-16 §14 item 5 (T-042c): the same count, for the navigation flow's CONFIRM_FIRST (never a transcript).
    public var closedDriverTurns: Int { closedTurns }
    /// F-04 §14 (T-004i): the open utterance was sent to the model (the gate's decision, followed here).
    private var utteranceSent = true
    /// F-08 §14 items 4, 5, 7: every utterance the gate opened (sent or not), when the last one started and ended,
    /// whether one is open, and the last stop, so a second hit (either source) within 1 s or in the same
    /// utterance is ignored.
    private var utterances = 0
    private var utteranceOpen = false
    private var lastOnsetAt: NovaInstant?
    private var lastSpeechEndAt: NovaInstant?
    private var lastStopAt: NovaInstant?
    private var stopUtterance: Int?
    private var stopSource: StopPhraseSource?
    /// F-08 §18 item 5 (T-022f review A): the utterance count and her open turn when the driver's voice stopped her.
    /// That utterance (counted once as the candidate, once more when it is released or let go) may be 别说了.
    private var voiceStopUtterance: Int?
    private var voiceStopTurn: TurnID?
    /// An utterance heard during her reply with no stop yet, and that reply's epoch; logged as a miss when that
    /// reply ends.
    private var missCandidate: (utterance: Int, epoch: Epoch)?
    /// F-05a: `TranscriptSelector` feeds the driver's words (`.driverWords`); Gemini's transcript is not used.
    private var selectorOwnsWords = false
    /// Clauses waiting while the arbiter holds the reply (R1 guidance, R5 transient loss).
    /// `.playReplyAudio` of the judged reply, waiting for the arbiter's PLAY.
    private var heldClauses: [AgentEffect] = []
    /// F-07 §18 item 1 (T-020e): her voice is always the voice model's own audio, judged by the claim gate; nothing
    /// revoices a reply.
    public var revoicing: Bool { false }
    /// F-07 §15 item 8: Gemini audio of the open turn sent to the reply lane: when it started, and how long it is.
    private var turnAudio: (turn: TurnID, since: NovaInstant, ms: Int)?
    /// F-14 relay and the model turn that reads its PENDING sentence.
    public private(set) var relay = GuidanceRelay()
    private var relayEnabled = true
    /// Sent to the model on this socket, its reading turn not opened yet.
    private var relayAwaiting: GuidanceID?
    /// Every turn of this socket that answered a guidance prompt. They bypass the claim pipeline and never
    /// act (nothing is claimed or asked). TurnIDs restart per socket, so this is cleared with the socket.
    private var relayTurns: [TurnID: GuidanceID] = [:]
    /// The reading the relay is waiting on (its ASSISTANT phase).
    private var relayReading: TurnID?
    /// The relay gave the awaited sentence to the fallback voice: its late reading turn is silenced.
    private var silenceNextRelayTurn = false
    /// The model owes an answer (the driver stopped, or we sent a correction or re-ask): the next turn is
    /// that answer, so no guidance prompt may be sent until it opens (F-14 RESPONSE_OPEN).
    private var answerOwed = false
    /// A turn opened after a prompt while the driver had spoken since: Gemini may have dropped the reading
    /// (its server VAD interrupts a generation that has not opened a turn), so the turn is classified by its
    /// first words or call (`classify`).
    private var unclassified: (turn: TurnID, id: GuidanceID)?
    /// Words of the unclassified turn so far, replayed once it is classified.
    private var unclassifiedText = ""
    /// The sentence of the prompt in flight, kept after the relay let it go (deadline fallback), so a
    /// late reading is still recognised.
    private var awaitingText: String?
    /// A fallback sentence waiting for her reply audio to drain (never cut a sentence just sent to TTS).
    private var waitingFallback: (text: String, id: GuidanceID, since: NovaInstant)?
    /// How long a fallback waits for trailing reply audio before cutting it (PROPOSED).
    static let fallbackWaitMax = NovaDuration.milliseconds(4000)
    private(set) var runningTools = 0
    /// F-18 §16 item 7 (T-046d): running `web_search` calls and their turn; a barge-in or the turn's interruption
    /// cancels them, and a cancelled one sends no result.
    private var searchCalls: [CallID: TurnID] = [:]
    /// F-18 §27 (T-020c): running NON_BLOCKING calls and when each was sent to the tool.
    private var asyncCalls: [CallID: (tool: AsyncTool, at: NovaInstant)] = [:]
    /// F-18 §37 item 1 (T-046z): an older running `web_search` → the newer one that started while it ran.
    private var supersededBy: [CallID: CallID] = [:]
    /// §37 item 1: an older search's result held while its newer search runs, keyed by the newer call.
    private var heldSearch: [CallID: [(turn: TurnID, call: ToolCall, result: ToolResult, elapsedMs: Int?)]] = [:]
    /// §37 item 1: newer searches that ended, and whether ok.
    private var searchEnded: [CallID: Bool] = [:]
    /// §37 item 3: background calls that were running when the socket was replaced; they keep running.
    private var carriedCalls: [CallID: (tool: AsyncTool, at: NovaInstant)] = [:]
    /// §37 item 3: their results, sent as a text turn when she is idle.
    private var lateResults: [(tool: AsyncTool, call: ToolCall, result: ToolResult, at: NovaInstant)] = []
    /// §37 item 4: a background result older than this is not spoken.
    public static let staleResultMs = 600_000
    /// The `now` of the event being handled (the 现在 note's 已过 seconds).
    private var handledAt: NovaInstant = .zero
    /// Calls that came from a tap: their result goes to the model as a note to announce, not as a
    /// tool response (the model never issued them).
    private var uiCalls: Set<CallID> = []
    private var uiCount = 0
    private var driverSpeaking = false
    private var uplinkOpen = true
    /// Session timers by kind, so `cancelTimer` can name the pending one.
    private var sessionTimers: [SessionTimer.Kind: SessionTimer] = [:]
    /// F-08 §15: when the stop's empty activity went out; cleared by the stopped reply's `interrupted` or after 1 s.
    private var stopSyncAt: NovaInstant?
    /// The turn the stop cut; only its `interrupted` closes the stop sync.
    private var stopSyncTurn: TurnID?
    private var pipelineTimers: [PipelineTimer.Kind: PipelineTimer] = [:]
    /// F-05a §15 item 5: fallback lines said; their guidance ids count down from the top, clear of Amap's.
    private var fallbackLines: UInt64 = 0
    /// F-05a §15 item 1 and §16 item 2: the detector, also for a Latin-only driver line.
    private var detector: any LanguageIdentifier = NoLanguageIdentifier()
    /// F-05a §16 item 1: Gemini's input transcript of the current utterance (partials are deltas).
    private var geminiHeard = ""
    /// F-15b §40 (T-040o): this utterance's streaming local final, and Gemini's final input transcript, for the
    /// WRONG_LANGUAGE re-ask; the source the last re-ask used, for its record line.
    private var localFinal = ""
    private var geminiFinal = ""
    private var reaskHeard: ReplyLanguageLine.HeardSource?

    /// F-18 §21 item 2 (T-046i): silent destination notes (on with the search setting; off sends none).
    private var destinationNotes = false
    private var destination: String?
    /// The note waiting for an idle moment: `.some(name)` or `.some(nil)` for the end note. Only the latest is kept.
    private var pendingNote: String??
    /// What the last sent note said (`.some(nil)` = the end note), and whether a turn completed since.
    private var lastNote: String??
    private var turnSinceNote = false
    /// A (re)connect: the note goes again even with no turn since.
    private var noteOnConnect = false

    /// F-09b §5 (T-031j): the car's state, a change since the last state note, the note waiting, and whether one
    /// went since the last completed turn (at most one per completed turn; a connect always may).
    private var carState: CarStateSnapshot?
    private var carChanged = false
    private var pendingState: StateNoteReason?
    /// F-09b §14 item 1 (T-031p): the latest context facts, what the last `现在` note said (its key), and a note owed.
    private var contextNow: ContextSnapshot?
    private var contextSent: ContextSnapshot?
    private var contextPending = false
    /// F-15b §52 item 12: `next` gains 「结果还没回来，不要说已经做好」.
    static func withTripPending(_ result: ToolResult, language: AppLanguage = .zh) -> ToolResult {
        var data = result.data
        let next = data["next"]?.stringValue ?? ""
        let pack = LanguagePack.of(language)
        let pending = pack.result.tripPendingNext
        data["next"] = .string(next.isEmpty ? pending : next + pack.reply.separator + pending)
        return ToolResult(ok: result.ok, code: result.code, data: data, advice: result.advice)
    }

    /// F-09b §16 item 4 (T-031z): the latest screen state, what the last `屏幕` line said, and a line owed. Only the
    /// latest is sent: changes during her reply go as one line when it ends.
    private var screenNow: ScreenState?
    private var screenSent: ScreenState?
    private var screenPending = false
    /// F-15b §13 item 4: screen-edit notes waiting for an idle moment, in order.
    private var pendingScreen: [String] = []
    private var stateSinceTurn = false
    /// F-09b §6 (T-016p): the summary for this session's first connect; sent once.
    private var summary: SessionSummary?
    /// F-09b §6 item 1: the tool results of the exchange in progress (`name ok` or `name CODE`).
    private var exchangeTools: [String] = []
    /// F-05 §15 item 5 (T-016q): false on a voice model without background tools (Qwen): a background tool answers at
    /// once with the handoff result and its final result goes later as a text turn (the F-18 §37 item 3 path).
    private var backgroundTools = true
    /// F-05 §15 item 5: on a voice model without resumption (Qwen), the exchanges so far, so a reconnect without a
    /// handle starts fresh with the summary note (F-09b §6). nil: the provider resumes (Gemini).
    private var freshReconnect: ExchangeMemory?
    /// F-05 §15 item 5: background calls already answered with the handoff result (Qwen); their real result goes
    /// through `deliver` (claims, supersede, trip-pending) and then to the model as a text turn, never a tool response.
    private var handedOff: Set<CallID> = []
    /// Connects asked for by this session; a later one without a handle is a fresh reconnect.
    private var connects = 0

    /// F-26 §5 item 4 (T-095b): the app language of every text the agent builds or puts in her mouth.
    public private(set) var language: AppLanguage = .zh

    public init() {}

    /// F-18 §15 item 5: the session's no-answer times (web search on waits longer before the re-ask).
    /// F-18 §21 item 2: `destinationNotes` sends the destination notes.
    /// `resume`: F-24 §15 item 5, what the last give-up kept for this session's first connect.
    /// `languageIdentifier`: F-05a §15 item 1, the detector her reply's language is checked with.
    /// `summary`: F-09b §6 (T-016p), the earlier exchanges for a session started without a handle (nil: none).
    public init(truthfulness: TruthfulnessTuning, destinationNotes: Bool = false, resume: SessionResume? = nil,
                languageIdentifier: any LanguageIdentifier = NoLanguageIdentifier(),
                summary: SessionSummary? = nil, backgroundTools: Bool = true, freshReconnect: ExchangeMemory? = nil,
                language: AppLanguage = .zh) {
        self.language = language
        self.summary = resume == nil ? summary : nil
        self.backgroundTools = backgroundTools
        self.freshReconnect = freshReconnect
        pipeline = DriverTurnPipeline(tuning: truthfulness, detector: languageIdentifier, language: language)
        detector = languageIdentifier
        if let resume { session = VoiceSession(resume: resume) }
        self.destinationNotes = destinationNotes
    }

    /// F-09b §15 item 1 (T-031y): the screen-pick note template.
    public static func screenPickIndex(_ index: String) -> String { " index=\(index)" }

    public static func screenPickNote(tool: String, index: String, result: String, language: AppLanguage = .zh) -> String {
        Phrasebook.screenPick(tool: tool, index: index, result: result).text(language)
    }

    /// F-18 §21 item 2: the note texts.
    public static func destinationNote(_ name: String?, language: AppLanguage = .zh) -> String {
        guard let name else { return Phrasebook.destinationNone.text(language) }
        return Phrasebook.destination(name).text(language)
    }

    public mutating func handle(_ event: AgentEvent, at now: NovaInstant) -> [AgentEffect] {
        handledAt = now
        let effects = dispatch(event, at: now)
        if destinationNotes { noteTriggers(event) }
        stateTriggers(event)
        return effects + flushNotes() + flushLate()
    }

    /// F-18 §37 item 3 (T-046z): one late result of a call from before a reconnect, as a text turn, when she is idle.
    private mutating func flushLate() -> [AgentEffect] {
        guard !lateResults.isEmpty, noteIdle else { return [] }
        let late = lateResults.removeFirst()
        // Review fix (§37 item 4): a result that waited past 10 minutes is not spoken.
        if handledAt.milliseconds - late.at.milliseconds > Int64(Self.staleResultMs) {
            return [.diagnostic(.asyncResultDropped(tool: late.tool, reason: .stale))]
        }
        var data = late.result.data
        let next = data.removeValue(forKey: "next")?.stringValue ?? late.result.advice ?? ""
        let body = ToolResult(ok: late.result.ok, code: late.result.code, data: data, advice: late.result.advice)
        let text = Phrasebook.lateResult(tool: late.call.name, payload: Self.payloadJSON(body)).text(language) + next
        answerOwed = true
        return [.provider(.text([TextTurn(role: .user, text: text)], turnComplete: true)),
                .diagnostic(.asyncResultViaText(tool: late.tool))]
    }

    /// F-05 §15 item 5 (T-016q): the immediate result of a background tool on a voice model without background tools.
    /// `plan_trip` and `find_events` have their handoff line said by the app, so she says nothing; for the others she says
    /// it is being looked up (no sentence is scripted, F-09b §13 item 8).
    public static func handoffResult(_ tool: AsyncTool, language: AppLanguage = .zh) -> ToolResult {
        let result = LanguagePack.of(language).result
        let next = switch tool {
        case .planTrip, .findEvents: result.handoffBackground
        case .webSearch, .queryLiveInfo, .showPlace: result.handoffLookup
        }
        return ToolResult.success(["status": "running", "next": .string(next + result.tripPendingNext)])
    }

    /// A result as the JSON the model reads in a text turn (`ok`, `data`, `code`, `advice`).
    static func payloadJSON(_ result: ToolResult) -> String {
        var payload: [String: JSONValue] = ["ok": .bool(result.ok)]
        payload["data"] = .object(result.data)
        if let code = result.code { payload["code"] = .string(code.rawValue) }
        if let advice = result.advice { payload["advice"] = .string(advice) }
        return (try? JSONValue.canonicalEncoder().encode(JSONValue.object(payload))).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }

    /// F-18 §37 item 2: the 现在 note's parts for the running `find_events` / `plan_trip` calls.
    private func runningParts() -> [String] {
        (asyncCalls.map { ($0.key, $0.value) } + carriedCalls.map { ($0.key, $0.value) })
            .sorted { ($0.1.at, $0.0.rawValue) < ($1.1.at, $1.0.rawValue) }
            .compactMap { _, c in
                switch c.tool {
                case .findEvents: Phrasebook.runningEvents(seconds: "\((handledAt.milliseconds - c.at.milliseconds) / 1000)").text(language)
                case .planTrip: Phrasebook.runningTrip.text(language)
                default: nil
                }
            }
    }

    /// F-09b §5 item 2: on (re)connect; after a completed turn in which the state changed (a tap included); when the
    /// speed crosses `VehicleActionPolicy.windowSpeedKmh`.
    private mutating func stateTriggers(_ event: AgentEvent) {
        switch event {
        case .screenNote(let text):
            if ![.disconnected, .connecting, .reconnecting, .error].contains(session.state) { pendingScreen.append(text) }
        case .context(let new):
            contextNow = new
            let connected = ![.disconnected, .connecting, .reconnecting, .error].contains(session.state)
            if connected, contextSent != new.key { contextPending = true }
        case .screen(let new):
            screenNow = new
            let connected = ![.disconnected, .connecting, .reconnecting, .error].contains(session.state)
            if connected, screenSent != new { screenPending = true }
        case .vehicleState(let new):
            let old = carState
            carState = new
            guard let old else {
                // The first state of a session already connected: the connect note.
                if ![.disconnected, .connecting, .reconnecting, .error].contains(session.state) {
                    pendingState = .connect
                }
                return
            }
            let limit = VehicleActionPolicy.windowSpeedKmh
            if let a = old.speedKmh, let b = new.speedKmh, (a > limit) != (b > limit) { pendingState = pendingState ?? .speed }
            if new.cabin != old.cabin { carChanged = true }
        case .realtime(.responseDone(_, .completed), _):
            stateSinceTurn = false
            if carChanged, pendingState == nil { pendingState = .changed }
        case .realtime(.setupComplete, _):
            stateSinceTurn = false
            if carState != nil { pendingState = .connect }
            if contextNow != nil { contextPending = true }
            if screenNow != nil { screenPending = true }
        default:
            break
        }
    }

    /// §21 item 2 "When": a destination change, a completed turn, or a (re)connect with a destination.
    private mutating func noteTriggers(_ event: AgentEvent) {
        switch event {
        case .destination(let name):
            guard name != destination else { return }
            let had = destination != nil
            destination = name
            if let name { pendingNote = .some(name) } else if had { pendingNote = .some(nil) }
        case .realtime(.responseDone(_, .completed), _):
            // Only a completed turn counts (an interrupted one is no new exchange).
            turnSinceNote = true
            if let destination { pendingNote = .some(destination) }
        case .realtime(.setupComplete, _):
            if let destination {
                pendingNote = .some(destination)
                noteOnConnect = true
            }
        default:
            break
        }
    }

    /// F-09b §17 item 6 (T-031zb): the owed 屏幕 line (latest only), taken once; nil when none is owed.
    private mutating func takeOwedScreen() -> (text: String, diagnostic: AgentEffect)? {
        guard screenPending, let screen = screenNow,
              ![.disconnected, .connecting, .reconnecting, .error].contains(session.state) else { return nil }
        screenPending = false
        screenSent = screen
        return (screen.line(language), .diagnostic(.screenLine(screen)))
    }

    /// §17 item 6: the owed line as a text turn (`turnComplete: false`, as the idle notes) before the driver's audio.
    private mutating func owedScreenTurn() -> [AgentEffect] {
        guard let line = takeOwedScreen() else { return [] }
        return [.provider(.text([TextTurn(role: .user, text: line.text)], turnComplete: false)), line.diagnostic]
    }

    /// §21 item 2 "Only when idle": connected, no reply open, no answer owed, no tool running, driver not
    /// speaking, no guidance prompt waiting. A note never interrupts a reply.
    private var noteIdle: Bool {
        session.state == .listening && openTurn == nil && !answerOwed && runningTools <= asyncCalls.count && !driverSpeaking
            && !utteranceOpen && relayAwaiting == nil && unclassified == nil
    }

    /// The summary (first connect), the destination note and the state note, in one text turn when more than one is
    /// due (F-09b §5 item 2, §6 item 2). Only when idle; never interrupts a reply.
    private mutating func flushNotes() -> [AgentEffect] {
        guard noteIdle else { return [] }
        var texts: [String] = []
        var diagnostics: [AgentEffect] = []
        if let s = summary, session.state == .listening {
            summary = nil
            texts.append(s.text)
            diagnostics.append(.diagnostic(.summaryNote(exchanges: s.exchanges, ageS: s.ageS)))
        }
        if let text = destinationNoteText() {
            texts.append(text)
            diagnostics.append(.diagnostic(.destinationNote))
        }
        if !pendingScreen.isEmpty {
            texts += pendingScreen
            pendingScreen = []
        }
        if contextPending, let now = contextNow {
            contextPending = false
            contextSent = now.key
            var note = now
            note.running = runningParts()
            texts.append(note.note(language))
            diagnostics.append(.diagnostic(.contextNote(fields: now.fields)))
        }
        if screenPending, let screen = screenNow {
            screenPending = false
            screenSent = screen
            texts.append(screen.line(language))
            diagnostics.append(.diagnostic(.screenLine(screen)))
        }
        if let reason = pendingState, let state = carState, reason == .connect || !stateSinceTurn {
            pendingState = nil
            carChanged = false
            stateSinceTurn = true
            texts.append(state.note(language))
            diagnostics.append(.diagnostic(.stateNote(reason: reason)))
        }
        guard !texts.isEmpty else { return [] }
        // `turnComplete: false`, never `realtimeInput` (F-18 §21 item 2, item 8 is the risk).
        return [.provider(.text([TextTurn(role: .user, text: texts.joined(separator: "\n"))], turnComplete: false))]
            + diagnostics
    }

    private mutating func destinationNoteText() -> String? {
        guard let pending = pendingNote else { return nil }
        pendingNote = nil
        // No second note when nothing happened since the last one; the end note goes once.
        // The end note goes once, and only after a destination note was sent.
        if pending == nil, (lastNote ?? nil) == nil { return nil }
        if let name = pending, lastNote == .some(name), !turnSinceNote, !noteOnConnect { return nil }
        lastNote = .some(pending)
        turnSinceNote = false
        noteOnConnect = false
        return Self.destinationNote(pending, language: language)
    }

    private mutating func dispatch(_ event: AgentEvent, at now: NovaInstant) -> [AgentEffect] {
        switch event {
        case .destination, .vehicleState, .screenNote, .context, .screen:
            return []
        case .handoffLine(let line, let tool):
            guard ![.disconnected, .connecting, .reconnecting, .error].contains(session.state) else { return [] }
            return handoff(line: line, tool: tool)
        case .start:
            return session(.start, at: now)
        case .stop:
            return session(.stop, at: now)
        case .network(let available):
            var effects = session(available ? .networkRestored : .networkLost, at: now)
            if view.waitingForNetwork != session.waitingForNetwork {
                view.waitingForNetwork = session.waitingForNetwork
                effects.append(.publish(view))
            }
            return effects
        case .realtime(let realtime, let connection):
            guard connection == session.connection, session.state != .disconnected, session.state != .error else {
                return []
            }
            // Session first (a terminal event closes the socket and the turn), then the reply side,
            // unless that event ended the session.
            let effects = session(.realtime(realtime, connection: connection), at: now)
            guard session.state != .disconnected, session.state != .error else { return effects }
            return effects + reply(realtime, at: now)
        case .speechStarted(let recentSpeech, let sentToModel):
            utterances += 1
            utteranceOpen = true
            lastOnsetAt = now
            if !sentToModel, arbiter.replyPlaying { missCandidate = (utterances, arbiter.epoch) }
            utteranceSent = sentToModel
            // F-04 §14 item 1: an utterance the gate did not send is ignored (her reply plays on); only the
            // local 别说了 check still hears its words.
            guard sentToModel else { return bargeIn(.speechStarted(recentSpeech: recentSpeech), at: now) }
            driverSpeaking = true
            arbiter.driverSpeech(true)
            speechOnsets += 1
            transcript = ""
            // F-08 §15 item 4: the transcript stop's give-up never reaches the answer to this new question.
            var cleared: [AgentEffect] = []
            if let v = voiceStopUtterance, v == utterances - 1, stopUtterance == v {
                // F-08 §18 item 5 (T-022f re-check A): 别说了 was heard before Voice ID released its utterance; the
                // release is that same stop utterance, so its answer stays given up and nothing is owed.
                stopUtterance = utterances
            } else {
                if abandonNextTurn { cleared = [.diagnostic(.abandonCleared)] }
                abandonNextTurn = false
                noUtteranceSinceStop = false
            }
            // F-05a §16 item 1: a new utterance's line starts empty and stays empty without Gemini text.
            geminiHeard = ""
            localFinal = ""
            geminiFinal = ""
            if !view.driverLine.isEmpty {
                view.driverLine = ""
                cleared.append(.publish(view))
            }
            // The driver speaks to her: a reply may claim focus again after a permanent loss (R4).
            if recentSpeech { arbiter.regainFocus() }
            let effects = cleared + bargeIn(.speechStarted(recentSpeech: recentSpeech), at: now)
            // F-09b §17 item 6 (T-031zb): an owed 屏幕 line goes ahead of the driver's turn, not after idle.
            return effects + owedScreenTurn() + session(.speechStarted, at: now) + arbiterChanged(at: now)
        case .speechStopped:
            utteranceOpen = false
            lastSpeechEndAt = now
            // F-04 §14 item 1: the end of a not-sent utterance changes nothing.
            guard utteranceSent else { return [] }
            driverSpeaking = false
            arbiter.driverSpeech(false)
            closedTurns += 1
            // R6: she may answer this utterance while navigating.
            arbiter.driverSpoke(at: now)
            // F-08 §15 item 3: a stop phrase's own utterance owes no answer and starts no clock.
            if stopUtterance == utterances {
                return session(.speechStopped, at: now) + [.diagnostic(.reaskSuppressed)] + arbiterChanged(at: now)
            }
            answerOwed = true
            // The no-answer clock (W3) starts when the driver stops, with what we heard so far.
            return session(.speechStopped, at: now) + pipeline(.driverUtterance(transcript), at: now)
                + arbiterChanged(at: now)
        case .driverWords(let words):
            selectorOwnsWords = true
            guard session.state != .disconnected, session.state != .error else { return [] }
            switch words {
            case .partial(let text): return heard(text, isFinal: false, at: now)
            case .final(let text):
                localFinal = text
                return heard(text, isFinal: true, at: now)
            case .unclear:
                // S4: shown as 「（没听清）」 only; no stop-phrase check.
                transcriptEpoch = speechOnsets
                transcript = ""
                return []
            }
        case .toolFinished(let turn, let call, let result):
            // F-18 §37 item 3 (T-046z, amends §27 item 4): a call from before a reconnect is answered as a text turn.
            if let carried = carriedCalls.removeValue(forKey: call.id) {
                handedOff.remove(call.id)
                // Review fix: the pipeline no longer counts it as running (RESULT_PENDING ends).
                pipeline.callsEnded([call.id])
                if now.milliseconds - carried.at.milliseconds > Int64(Self.staleResultMs) {
                    return [.diagnostic(.asyncResultDropped(tool: carried.tool, reason: .stale))]
                }
                lateResults.append((carried.tool, call, result, carried.at))
                return []
            }
            if call.name == "web_search", searchCalls[call.id] == nil {
                asyncCalls[call.id] = nil
                return []
            }
            var elapsedMs: Int?
            if let tool = AsyncTool(name: call.name) {
                // F-18 §27 item 4: a result whose socket was replaced is never sent.
                guard let started = asyncCalls[call.id] else { return [] }
                elapsedMs = Int(now.milliseconds - started.at.milliseconds)
                // §37 item 4: a result older than 10 minutes is not spoken (the store or the plan has it).
                if elapsedMs! > Self.staleResultMs {
                    endAsync(call.id)
                    if tool == .findEvents || tool == .planTrip, contextNow != nil { contextPending = true }
                    return [.diagnostic(.asyncResultDropped(tool: tool, reason: .stale))]
                }
                // F-15b §69 item 1 (T-040zv): a trip call a newer one replaced is not sent (as §37 for web_search).
                if tool == .planTrip, result.code == .superseded {
                    endAsync(call.id)
                    return [.diagnostic(.asyncResultDropped(tool: tool, reason: .superseded))]
                }
            }
            if call.name == "web_search" {
                // §37 item 1: an older search's result waits for the newer one, or is dropped after its ok.
                if let newer = supersededBy.removeValue(forKey: call.id) {
                    if searchCalls[newer] != nil {
                        searchCalls[call.id] = nil
                        heldSearch[newer, default: []].append((turn, call, result, elapsedMs))
                        return []
                    }
                    if searchEnded[newer] == true {
                        endAsync(call.id)
                        return [.diagnostic(.asyncResultDropped(tool: .webSearch, reason: .superseded))]
                    }
                }
                searchEnded[call.id] = result.ok
                if let held = heldSearch.removeValue(forKey: call.id), let newest = held.last {
                    if result.ok {
                        for h in held { endAsync(h.call.id) }
                        return held.map { _ in .diagnostic(.asyncResultDropped(tool: .webSearch, reason: .superseded)) }
                            + deliver(turn, call, result, elapsedMs: elapsedMs, at: now)
                    }
                    // The newer one failed: the latest older answer is sent instead; earlier ones are superseded by it.
                    endAsync(call.id)
                    var out: [AgentEffect] = []
                    for h in held.dropLast() {
                        endAsync(h.call.id)
                        out.append(.diagnostic(.asyncResultDropped(tool: .webSearch, reason: .superseded)))
                    }
                    return out + deliver(newest.turn, newest.call, newest.result, elapsedMs: newest.elapsedMs, at: now)
                }
            }
            return deliver(turn, call, result, elapsedMs: elapsedMs, at: now)
        case .playback(let playback):
            switch playback {
            // Only the current reply epoch counts: a late event of a flushed reply changes nothing.
            case .replyStarted(let epoch) where epoch == arbiter.epoch:
                _ = arbiter.handle(.replyPlaying(true))
                // A candidate of a flushed or superseded reply is not this reply's miss.
                if let missed = missCandidate, missed.epoch != epoch { missCandidate = nil }
            case .replyFinished(let epoch) where epoch == arbiter.epoch:
                _ = arbiter.handle(.replyPlaying(false))
            case .replyIdle(let epoch) where epoch == arbiter.epoch:
                if let missed = missCandidate, missed.epoch == epoch {
                    missCandidate = nil
                    return [.diagnostic(.stopPhraseMiss(utterance: missed.utterance))] + replyIdle(at: now)
                }
                return replyIdle(at: now)
            case .replyIdle:
                break
            case .replyStarted, .replyFinished: break
            case .guidanceStarted:
                arbiter.guidance(true, at: now)
            case .mediaPlaying(let playing):
                return pipeline(.musicPlaying(playing), at: now)
            case .guidanceEnded(let id):
                arbiter.guidance(false, at: now)
                return relayOutputs(relay.fallbackFinished(id, at: now, conditions: relayConditions), at: now)
                    + arbiterChanged(at: now)
            }
            return arbiterChanged(at: now)
        case .audioSession(let audio):
            let stops: [AgentEffect] = arbiter.handle(.audioSession(audio)).compactMap { effect in
                switch effect {
                case .flushPlayback(let epoch): return .flushPlayback(epoch)
                case .cancelRevoicing(let epoch): return .cancelRevoicing(epoch)
                case .bargeIn: return nil
                }
            }
            if !stops.isEmpty {
                if let turn = openTurn { silenced.insert(turn) }
            }
            return stops + arbiterChanged(at: now)
        case .timer(.session(let timer)):
            sessionTimers[timer.kind] = nil
            return session(.timerFired(timer), at: now)
        case .timer(.pipeline(let timer)):
            pipelineTimers[timer.kind] = nil
            return pipeline(.timerFired(timer), at: now)
        case .timer(.guidance(let id)):
            var effects = relayOutputs(relay.timerFired(id, at: now, conditions: relayConditions), at: now)
            // The bracket ended her reading: whatever of that turn is still to come is not heard.
            if let turn = relayReading, relay.assistantID != relayTurns[turn] {
                relayReading = nil
                if openTurn == turn, !silenced.contains(turn) { effects += stopReply(turn) }
            }
            return effects + arbiterChanged(at: now)
        case .timer(.arbiter):
            return arbiterChanged(at: now)
        case .timer(.stopSync(let sent)):
            guard stopSyncAt == sent else { return [] }
            stopSyncAt = nil
            return [.diagnostic(.stopSyncNoInterrupt)]
        case .navigation(let flags):
            let wasNavigating = navigation.navigating
            let tripEnded = navigation.navigating && !flags.navigating
            navigation = flags
            arbiter.setNavigating(flags.navigating)
            let ended = tripEnded ? relayOutputs(relay.tripEnded(), at: now) : []
            // F-06: NAVIGATING is the evidence for a navigation claim; the pipeline needs each transition.
            let phase = wasNavigating == flags.navigating ? []
                : pipeline(.navigationPhase(flags.navigating ? .navigating : .idle), at: now)
            return ended + phase + arbiterChanged(at: now)
        case .guidancePrompt(let text, let id):
            return relayOutputs(relay.enqueue(text, id: id, at: now, conditions: relayConditions), at: now)
        case .guidanceRelay(let enabled):
            relayEnabled = enabled
            return []
        case .stopPhraseSpotted(let hit):
            // Nothing is sent to Gemini and no driver turn opens: the utterance stays unsent (F-04 §14 item 1).
            return stopPhrase(.kws, phrase: hit.phrase, score: hit.score, at: now) ?? []
        case .bargeInStop:
            var stop = bargeIn(.stopPhrase, at: now)
            if stop.isEmpty {
                // Between clauses the arbiter already counts her as silent, while the shell still plays the rest of
                // the reply: flush it the way a void does, so nothing of it plays over the new question.
                if let turn = openTurn { silenced.insert(turn) }
                heldClauses = []
                stop = arbiter.void().compactMap { effect in
                    switch effect {
                    case .flushPlayback(let epoch): .flushPlayback(epoch)
                    case .cancelRevoicing(let epoch): .cancelRevoicing(epoch)
                    case .bargeIn: nil
                    }
                } + session(.bargeIn(qualified: true), at: now)
            }
            missCandidate = nil
            arbiter.replyDrained()
            voiceStopUtterance = utterances
            voiceStopTurn = openTurn
            // F-08 §18 item 3 (T-022f): the model is told now, not when the utterance is released (Voice ID may
            // hold it to its close). Until an utterance is sent, no other turn of hers is spoken (§16 item 3).
            var cancel: [AgentEffect] = []
            // T-022f review: the same "connected" set as the rest of the core (no cancel on a socket being (re)opened).
            if ![.disconnected, .connecting, .reconnecting, .error].contains(session.state) {
                noUtteranceSinceStop = true
                cancel = [.provider(.cancelReply)]
            }
            var spoken: [AgentEffect] = []
            if let waiting = waitingFallback {
                waitingFallback = nil
                spoken.append(.speakGuidance(waiting.text, waiting.id))
            }
            // F-18 §27 item 4 (T-020c, replaces §16 item 7 here): a barge-in does not cancel a running search.
            return stop + cancel + spoken + [.diagnostic(.bargeInStopped)] + arbiterChanged(at: now)
        case .ui(.choose(let row)):
            uiCount += 1
            let call = ToolCall(id: CallID("ui_\(uiCount)")!, name: "choose_navigation_option",
                                arguments: ["index": .int(Int64(row + 1))])
            let guardContext = GuardContext(turn: 0, closedTurns: closedTurns, now: now, navigating: navigation.navigating,
                                            guidanceRunning: navigation.guidanceRunning, listOpen: navigation.listOpen,
                                            fromTap: true)
            switch dispatcher.decide(call, context: guardContext) {
            case .execute(let running):
                uiCalls.insert(running.id)
                runningTools += 1
                return [.startTool(openTurn ?? .initial, running)]
            case .refuse(let result):
                // The driver gets the refusal from her, like any tap result.
                return [.diagnostic(.toolRefused(code: result.code ?? .invalidValue))] + uiResult(call, result, at: now)
            }
        case .musicPlaying(let playing):
            return pipeline(.musicPlaying(playing), at: now)
        case .manoeuvreDistance(let meters):
            arbiter.setManoeuvreDistance(meters)
            return arbiterChanged(at: now)
        }
    }

    /// I-6 / I-14: she announces a tap's outcome from its read-back, like a voice choice.
    private mutating func uiResult(_ call: ToolCall, _ result: ToolResult, at now: NovaInstant) -> [AgentEffect] {
        let connected: Bool = switch session.state {
        case .listening, .userSpeaking, .thinking, .speaking: true
        default: false
        }
        guard connected else { return [] }
        var payload: [String: JSONValue] = ["ok": .bool(result.ok)]
        payload["data"] = .object(result.data)
        if let code = result.code { payload["code"] = .string(code.rawValue) }
        if let advice = result.advice { payload["advice"] = .string(advice) }
        let json = (try? JSONValue.canonicalEncoder().encode(JSONValue.object(payload)))
            .map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        answerOwed = true
        // The tap is the driver's own request: she may answer it while navigating (R6).
        arbiter.driverSpoke(at: now)
        let note = Self.screenPickNote(tool: call.name, index: call.arguments["index"].map { Self.screenPickIndex("\($0)") } ?? "", result: json, language: language)
        return [.provider(.text([TextTurn(role: .user, text: note)], turnComplete: true))]
    }

    // MARK: Guidance relay (F-14) and arbiter re-evaluation (F-08)

    private var relayConditions: GuidanceConditions {
        let connected: Bool = switch session.state {
        case .listening, .userSpeaking, .thinking, .speaking: true
        default: false
        }
        // F-07 §18 (T-020e): no voice reads a sentence back; guidance takes the fallback voice.
        return GuidanceConditions(enabled: relayEnabled, connected: connected,
                                  driverSpeaking: driverSpeaking, responseOpen: openTurn != nil || answerOwed,
                                  workPending: runningTools > 0, focusHeld: arbiter.focus == .held)
    }

    // MARK: F-05a §16 (T-016n): the driver's line

    /// Item 2: the whole Gemini text so far through `ScreenLanguage`; a hidden final shows 「（没听清）」 and writes one
    /// `screen-hidden kind=driver`. Display only: the stop phrase, the echo filter and the guards never read it.
    private mutating func driverLine(_ text: String, isFinal: Bool) -> [AgentEffect] {
        if isFinal { geminiHeard = text } else { geminiHeard += text }
        if isFinal { geminiFinal = text }
        let shown = ScreenLanguage.driverDisplay(geminiHeard, final: isFinal, detector: detector, language: language)
        var effects: [AgentEffect] = []
        if shown.hidden, isFinal { effects.append(.screenHidden(.driver, geminiHeard)) }
        let line = shown.line ?? ""
        if line != view.driverLine {
            view.driverLine = line
            effects.append(.publish(view))
        }
        return effects
    }

    // MARK: F-05a §13 (T-016i): the screen check on her bubble

    /// The whole reply or reading so far; `view.subtitle` shows it only when it passes.
    private var subtitleRaw = ""
    private var subtitleKind: ScreenTextKind = .reply
    private var subtitleGuidance: String?
    private var subtitleHidden = false

    /// F-15b §62 item 12 (T-040zo): handing work over is said and shown by code, every time: the app says the handoff
    /// line itself in the guidance voice (the path of F-05a §15 item 5's fallback line, with its subtitle) at the
    /// dispatch. Her catalog text asks her to say nothing, so there is no double line; a barge-in stops it as any
    /// guidance line.
    private mutating func handoff(_ call: ToolCall) -> [AgentEffect] {
        handoff(line: ToolCatalog.planTripHandoffLine(call, pack: .of(language)), tool: .planTrip)
    }

    private mutating func handoff(line: String, tool: AsyncTool) -> [AgentEffect] {
        fallbackLines += 1
        resetSubtitle()
        var effects = subtitle(adding: line, .reply)
        effects.append(.publish(view))
        effects.append(.speakGuidance(line, GuidanceID(UInt64.max - fallbackLines)))
        effects.append(.diagnostic(.handoffSaid(tool: tool, ms: 0)))
        return effects
    }

    private mutating func resetSubtitle() {
        view.subtitle = ""
        subtitleRaw = ""
        subtitleKind = .reply
        subtitleGuidance = nil
        subtitleHidden = false
    }

    /// Item 2: checked on the whole text so far. `wait` shows nothing yet; `hide` shows nothing, or the engine's
    /// own sentence for a guidance reading. Once hidden, the text stays hidden.
    private mutating func subtitle(adding text: String, _ kind: ScreenTextKind, guidance: String? = nil) -> [AgentEffect] {
        subtitleRaw += text
        subtitleKind = kind
        if let guidance { subtitleGuidance = guidance }
        return applySubtitle(final: false)
    }

    /// The text is complete (the turn closed): `wait` becomes `show` or `hide`.
    private mutating func finalSubtitle() -> [AgentEffect] {
        guard !subtitleRaw.isEmpty, !subtitleHidden else { return [] }
        let before = view.subtitle
        let effects = applySubtitle(final: true)
        return effects + (view.subtitle == before ? [] : [.publish(view)])
    }

    private mutating func applySubtitle(final: Bool) -> [AgentEffect] {
        guard !subtitleHidden else { return [] }
        // F-05a §15 item 6: a Latin-only reply counts as English only when the language check allowed it.
        var language = ScreenLanguage.replyLanguage(subtitleRaw)
        if subtitleKind == .reply, language == .en, !pipeline.replyLanguageAllowed { language = nil }
        switch ScreenLanguage.check(subtitleRaw, final: final, language: language) {
        case .show: view.subtitle = subtitleRaw
        case .wait: view.subtitle = ""
        case .hide:
            subtitleHidden = true
            view.subtitle = subtitleKind == .guidance ? (subtitleGuidance ?? "") : ""
            return [.screenHidden(subtitleKind, subtitleRaw)]
        }
        return []
    }

    private mutating func relayOutputs(_ outputs: [GuidanceRelayOutput], at now: NovaInstant) -> [AgentEffect] {
        var effects: [AgentEffect] = []
        for output in outputs {
            switch output {
            case .speakFallback(let id, let text, _):
                // Guidance never overlaps her reply (F-14 §10). R1 holds from now, not from when the voice
                // is rendered, so no clause is released in between. A reply that already released clauses
                // (they may be at TTS or sounding) is cut whole (PROPOSED: guidance is the safety-relevant
                // voice; a reply not yet started is only held).
                arbiter.guidance(true, at: now)
                if let turn = openTurn, relayTurns[turn] == nil, !silenced.contains(turn),
                   arbiter.replyStarted || arbiter.replyPlaying {
                    // An answer still being generated is cut (it could run long).
                    effects += stopReply(turn)
                } else if arbiter.replyStarted || arbiter.replyPlaying {
                    // The turn has closed (or is a reading) but its audio may still be at TTS or sounding:
                    // wait until it drains, at most 4 s, then cut what is left.
                    waitingFallback = (text, id, now)
                    let at = now + Self.fallbackWaitMax
                    effects.append(.schedule(.arbiter(at), at: at))
                    continue
                }
                effects.append(.speakGuidance(text, id))
            case .silenceAssistant(let id):
                if let turn = relayReading, relayTurns[turn] == id {
                    relayReading = nil
                    if openTurn == turn, !silenced.contains(turn) { effects += stopReply(turn) }
                } else if relayAwaiting == id {
                    silenceNextRelayTurn = true
                }
            case .schedule(let id, let at):
                effects.append(.schedule(.guidance(id), at: at))
            case .fidelityStrike:
                break
            }
        }
        return effects
    }

    /// Re-evaluates what depends on time or on the arbiter's inputs: held clauses and the uplink.
    private mutating func arbiterChanged(at now: NovaInstant) -> [AgentEffect] {
        var effects: [AgentEffect] = []
        if let waiting = waitingFallback, now >= waiting.since + Self.fallbackWaitMax {
            waitingFallback = nil
            heldClauses = []
            effects += arbiter.void().compactMap { effect in
                switch effect {
                case .flushPlayback(let epoch): return .flushPlayback(epoch)
                case .cancelRevoicing(let epoch): return .cancelRevoicing(epoch)
                case .bargeIn: return nil
                }
            }
            effects.append(.speakGuidance(waiting.text, waiting.id))
        }
        effects += releaseHeld(at: now)
        let (open, wake) = arbiter.uplink(at: now)
        if open != uplinkOpen {
            uplinkOpen = open
            effects.append(.uplink(open: open))
        }
        if let wake { effects.append(.schedule(.arbiter(wake), at: wake)) }
        return effects
    }

    // MARK: Session

    private mutating func session(_ input: SessionInput, at now: NovaInstant) -> [AgentEffect] {
        var effects: [AgentEffect] = []
        for effect in session.handle(input, at: now) {
            switch effect {
            case .stateChanged(let state):
                view.chip = state.chip
                if state == .connecting || state == .reconnecting || state == .listening { view.configError = nil }
                if state != .disconnected { view.offlineEnded = false }
                view.waitingForNetwork = session.waitingForNetwork
                effects.append(.publish(view))
            case .offlineEnded:
                view.offlineEnded = true
            case .keepHandle(let handle):
                effects.append(.keepResumption(handle))
            case .connect(let connection, let resume):
                connects += 1
                // F-05 §15 item 5 (T-016q): no resume on Qwen; the reconnect gets the summary note as its first text.
                if connects > 1, resume == nil, var memory = freshReconnect {
                    summary = memory.summary(at: now, language: language)
                    freshReconnect = memory
                    effects.append(.diagnostic(.qwenReconnect))
                }
                effects += newSocket(at: now)
                effects.append(.provider(.connect(connection: connection, resume: resume)))
            case .close:
                // The turn in progress dies with its socket (contracts §5: Error/Closed drop the reply).
                effects += endTurn(at: now)
                effects += dropAsyncCalls()
                effects.append(.provider(.close))
            case .schedule(let timer, let at):
                sessionTimers[timer.kind] = timer
                effects.append(.schedule(.session(timer), at: at))
            case .cancelTimer(let kind):
                if let timer = sessionTimers.removeValue(forKey: kind) { effects.append(.cancelTimer(.session(timer))) }
            case .showConfigError(let code):
                view.configError = code
                effects.append(.publish(view))
            case .diagnostic(let event): effects.append(.diagnostic(event))
            }
        }
        return effects
    }

    private mutating func newSocket(at now: NovaInstant) -> [AgentEffect] {
        // A prompt sent on the old socket will never be read: it goes to the fallback voice now.
        var effects: [AgentEffect] = []
        if let id = relayAwaiting { effects = relayOutputs(relay.sendFailed(id, at: now), at: now) }
        if let turn = relayReading, let id = relayTurns[turn] {
            effects += relayOutputs(relay.sendFailed(id, at: now), at: now)
        }
        relayAwaiting = nil
        relayReading = nil
        relayTurns = [:]
        effects += dropAsyncCalls()
        unclassified = nil
        if let waiting = waitingFallback {
            waitingFallback = nil
            effects.append(.speakGuidance(waiting.text, waiting.id))
        }
        silenceNextRelayTurn = false
        answerOwed = false
        openTurn = nil
        abandoned = []
        silenced = []
        abandonNextTurn = false
        noUtteranceSinceStop = false
        return effects
    }

    /// Stops what is still playing or being voiced of the open turn and closes it as cancelled.
    private mutating func endTurn(at now: NovaInstant) -> [AgentEffect] {
        guard let turn = openTurn else { return [] }
        openTurn = nil
        let stops = silenced.contains(turn) ? [] : stopReply(turn)
        return stops + pipeline(.turnClosed(turn, .cancelled), at: now)
    }

    /// Raises the epoch: playback flushed, revoicing cancelled, held clauses dropped.
    /// Arbiter barge-in effects in contract order: flush, cancel revoicing, then the session.
    private mutating func bargeIn(_ input: ArbiterInput, at now: NovaInstant) -> [AgentEffect] {
        var effects: [AgentEffect] = []
        for effect in arbiter.handle(input) {
            switch effect {
            case .flushPlayback(let epoch):
                if let turn = openTurn { silenced.insert(turn) }
                heldClauses = []
                effects.append(.flushPlayback(epoch))
            case .cancelRevoicing(let epoch):
                effects.append(.cancelRevoicing(epoch))
            case .bargeIn(let qualified):
                effects += session(.bargeIn(qualified: qualified), at: now)
            }
        }
        return effects
    }

    /// The tool response of a finished call (the toolFinished path after §37's checks).
    private mutating func deliver(_ turn: TurnID, _ call: ToolCall, _ result: ToolResult, elapsedMs: Int?,
                                  at now: NovaInstant) -> [AgentEffect] {
        if AsyncTool(name: call.name) != nil {
            searchCalls[call.id] = nil
            if let tool = asyncCalls.removeValue(forKey: call.id)?.tool, tool == .findEvents || tool == .planTrip, contextNow != nil {
                contextPending = true
            }
        }
        runningTools = max(runningTools - 1, 0)

        exchangeTools.append(call.name + " " + (result.ok ? "ok" : (result.code?.rawValue ?? "failed")))
        if uiCalls.remove(call.id) != nil {
            context.record(call, ok: result.ok, at: now)
            return uiResult(call, dispatcher.finish(call, result), at: now)
        }
        guard session.state != .disconnected, session.state != .error else { return [] }
        // R6: the answer to a tool the driver asked for may be spoken (PROPOSED: a navigation start
        // can take longer than the 10 s window after the utterance).
        arbiter.driverSpoke(at: now)
        context.record(call, ok: result.ok, at: now)
        // F-15b §56 item 4 (T-040zi): a refused `set_trip_plan` is not run again with the same arguments.
        dispatcher.noteResult(call, result)
        var finished = ResultLanguage.localize(dispatcher.finish(call, result), pack: .of(language))
        // F-15b §52 item 12 (T-040ze): while a trip tool's result has not come back, any other result's `next`
        // says so: she must not say the trip change is done.
        if AsyncTool(name: call.name)?.isTrip != true, asyncCalls.values.contains(where: { $0.tool.isTrip }) {
            finished = Self.withTripPending(finished, language: language)
        }
        // F-09b §17 item 6 (T-031zb): an owed 屏幕 line rides on the next tool result as `screen`.
        var screenSent: [AgentEffect] = []
        if let line = takeOwedScreen() {
            var data = finished.data
            data["screen"] = .string(line.text)
            finished = ToolResult(ok: finished.ok, code: finished.code, data: data, advice: finished.advice)
            screenSent = [line.diagnostic]
        }
        let response = ToolResponse(id: call.id, name: call.name, result: finished, elapsedMs: elapsedMs)
        // F-05 §15 item 5 (T-016q): a call answered with the handoff result gets its real result as a text turn
        // when she is idle (`flushLate`); the claim pipeline sees the real result now, as on Gemini.
        if handedOff.remove(call.id) != nil, let tool = AsyncTool(name: call.name) {
            lateResults.append((tool, call, finished, now))
            return screenSent + pipeline(.toolResult(turn, response), at: now)
        }
        // The model gets the result even for an abandoned turn; the reply pipeline ignores it there.
        // The model answers a tool result with a new turn: guidance waits for it (F-14 RESPONSE_OPEN).
        answerOwed = true
        return [.provider(.toolResponses([response]))] + screenSent + pipeline(.toolResult(turn, response), at: now)
    }

    /// §37: a background call that ends without a response sent.
    private mutating func endAsync(_ id: CallID) {
        searchCalls[id] = nil
        asyncCalls[id] = nil
        runningTools = max(runningTools - 1, 0)
        pipeline.callsEnded([id])
    }

    /// F-18 §27 item 4 (T-020c) as amended by §37 item 3 (T-046z): background calls of a closed or replaced socket
    /// keep running; the new session does not know their ids, so each result goes as a text turn when she is idle
    /// (`flushLate`). Held and superseded searches are forgotten (the held answer is sent late as well).
    private mutating func dropAsyncCalls() -> [AgentEffect] {
        for (id, call) in asyncCalls {
            searchCalls[id] = nil
            runningTools = max(runningTools - 1, 0)
            carriedCalls[id] = call
        }
        // Held answers whose newer search is carried are dropped: the newer one answers (§37 item 1).
        for held in heldSearch.values.joined() { carriedCalls[held.call.id] = nil; pipeline.callsEnded([held.call.id]) }
        heldSearch = [:]
        supersededBy = [:]
        searchEnded = [:]
        asyncCalls = [:]
        return []
    }

    /// F-18 §16 item 7: cancels the running searches that `match` their turn; their results are never sent.
    private mutating func cancelSearches(_ match: (TurnID) -> Bool) -> [AgentEffect] {
        let ids = searchCalls.filter { match($0.value) }.keys.sorted { $0.rawValue < $1.rawValue }
        for id in ids { searchCalls[id] = nil; asyncCalls[id] = nil }
        runningTools = max(runningTools - ids.count, 0)
        // F-18 §37 item 1: an older answer held for a cancelled newer search is dropped with it.
        for id in ids { for held in heldSearch.removeValue(forKey: id) ?? [] { endAsync(held.call.id) } }
        return ids.map { .cancelTool($0) }
    }

    /// Nothing of hers is left to sound. With her turn closed, a waiting fallback may speak.
    private mutating func replyIdle(at now: NovaInstant) -> [AgentEffect] {
        if openTurn == nil || openTurn.map({ relayTurns[$0] != nil && relayReading == nil }) == true {
            arbiter.replyDrained()
            if let waiting = waitingFallback {
                waitingFallback = nil
                return [.speakGuidance(waiting.text, waiting.id)] + arbiterChanged(at: now)
            }
        }
        return arbiterChanged(at: now)
    }

    /// F-08 §14 items 4, 5, 7: a stop phrase from the spotter or the transcript, whichever comes first. A second one
    /// within 1 s or in the same utterance is ignored; nil when it is ignored or she was not talking.
    private mutating func stopPhrase(_ source: StopPhraseSource, phrase: Int, score: Int,
                                     at now: NovaInstant) -> [AgentEffect]? {
        if let last = lastStopAt, now - last < .seconds(1) { return nil }
        // Item 5: the other source, in the same utterance, is ignored (whichever fired first stopped her). The
        // transcript's final lands after the utterance closed, so for it a closed utterance still counts.
        if stopUtterance == utterances, stopSource != source, utteranceOpen || source == .transcript { return nil }
        var stop = bargeIn(.stopPhrase, at: now)
        // F-18 §16 item 7: a stop phrase also cancels a running search, even while she waits silently for it.
        let cancelled = cancelSearches { _ in true }
        guard !stop.isEmpty else { return cancelled.isEmpty ? nil : cancelled }
        stop += cancelled
        lastStopAt = now
        stopUtterance = utterances
        stopSource = source
        missCandidate = nil
        let heardDriver = utteranceOpen || lastSpeechEndAt.map { now - $0 <= .seconds(1) } == true
        let ms = heardDriver ? lastOnsetAt.map { Int((now - $0).milliseconds) } ?? -1 : -1
        // F-08 §15 items 1–3: after the local flush Gemini is told too (the shell also ends the echo-tail mute), and
        // no re-ask pulls back to the stopped topic. Nothing of hers is left to sound: a waiting fallback may speak.
        arbiter.replyDrained()
        var sync: [AgentEffect] = []
        if let waiting = waitingFallback {
            waitingFallback = nil
            sync.append(.speakGuidance(waiting.text, waiting.id))
        }
        if session.state != .disconnected, session.state != .error {
            stopSyncAt = now
            stopSyncTurn = openTurn
            // Item 4: a turn Gemini opens for the empty activity is not spoken; a new sent utterance clears this.
            abandonNextTurn = openTurn == nil
            noUtteranceSinceStop = true
            sync += [.provider(.interruptReply), .diagnostic(.stopSyncSent),
                     .schedule(.stopSync(now), at: now + .seconds(1))]
        }
        return stop + sync + [.diagnostic(.stopPhrase(source: source, phrase: phrase, msFromSpeechStart: ms, score: score,
                                                      selfStop: !heardDriver))]
            + pipeline(.stopped, at: now) + arbiterChanged(at: now)
    }

    private mutating func stopReply(_ turn: TurnID) -> [AgentEffect] {
        silenced.insert(turn)
        heldClauses = []
        return arbiter.void().compactMap { effect in
            switch effect {
            case .flushPlayback(let epoch): return .flushPlayback(epoch)
            case .cancelRevoicing(let epoch): return .cancelRevoicing(epoch)
            case .bargeIn: return nil
            }
        }
    }

    // MARK: Reply

    /// The driver's words so far (`text` is the whole utterance), from Gemini or from `TranscriptSelector`.
    private mutating func heard(_ text: String, isFinal: Bool, at now: NovaInstant) -> [AgentEffect] {
        // Her own guidance reading heard back through the microphone is not the driver (F-14 §8).
        if isFinal, relay.isEcho(text, at: now) { return [] }
        transcriptEpoch = speechOnsets
        transcript = text
        // Barge-in is a stop phrase only (owner rule 2026-10-28). It stops her at once, and the model's
        // answer to it is not heard: she just stops.
        if ListeningIntent.classify(text) == .shutUp {
            let stop = stopPhrase(.transcript, phrase: StopPhrases.index(of: text) ?? -1, score: 0, at: now)
            // Only a stop that fired gives up the turn: with her silent, 「停」 is a command for the model (music).
            if let stop {
                if isFinal { abandonNextTurn = true }
                return stop
            }
            // A stop already fired in this utterance (spotter or an earlier partial): its words are no command either.
            if stopUtterance == utterances {
                if isFinal { abandonNextTurn = true }
                return []
            }
            // F-08 §18 item 5 (T-022f review A): the driver's voice stopped her before the stop phrase was heard, so
            // it finds her silent. Its words are still no question: no answer owed, no re-ask, and the model's answer
            // to them (already sent with the released utterance) is not spoken.
            if let v = voiceStopUtterance, utterances == v || utterances == v + 1 {
                stopUtterance = utterances
                stopSource = .transcript
                answerOwed = false
                if isFinal { abandonNextTurn = true }
                var dropped: [AgentEffect] = []
                if let turn = openTurn, turn != voiceStopTurn, !silenced.contains(turn) { dropped = stopReply(turn) }
                return dropped + [.diagnostic(.reaskSuppressed)] + pipeline(.stopped, at: now)
            }
        }
        // The flushed transcript of an utterance already given up on does not revive it; words of a not-sent
        // utterance never reach the tool path (F-04 §14 item 1).
        guard isFinal, !abandonNextTurn, utteranceSent else { return [] }
        return pipeline(.driverUtterance(text), at: now)
    }

    private mutating func reply(_ event: RealtimeEvent, at now: NovaInstant) -> [AgentEffect] {
        if let turn = event.turn, abandoned.contains(turn) {
            // W3: the utterance was given up on; a late call is dropped and never executed, nothing is said.
            if case .toolCalls = event { return [.diagnostic(.lateToolResultDropped(turn: turn))] }
            if openTurn == turn, event.closesTurn { openTurn = nil }
            return []
        }
        if let pending = unclassified, event.turn == pending.turn {
            return classify(event, pending, at: now)
        }
        switch event {
        case .userTranscript(let text, let isFinal):
            // F-05a §16 item 1: the driver's line is Gemini's text alone, whoever feeds the core's words. Her own
            // guidance reading heard back (F-14 §8 echo) is not the driver's line either.
            var probe = relay
            let echo = isFinal && probe.isEcho(text, at: now)
            var line: [AgentEffect] = []
            if echo {
                // Her reading's partials may already show: the echo final clears them.
                geminiHeard = ""
                if !view.driverLine.isEmpty { view.driverLine = ""; line = [.publish(view)] }
            } else {
                line = driverLine(text, isFinal: isFinal)
            }
            guard !selectorOwnsWords else { return line }
            // Gemini's partials are deltas. A stop's flush goes before the screen update.
            return heard(isFinal ? text : transcript + text, isFinal: isFinal, at: now) + line
        case .responseStarted(let turn):
            if abandonNextTurn {
                abandonNextTurn = false
                abandoned.insert(turn)
                return []
            }
            // F-08 §16 item 3: no resume after a stop; she speaks again only to answer an utterance sent since.
            if noUtteranceSinceStop, relayAwaiting == nil, turn != openTurn {
                abandoned.insert(turn)
                return [.diagnostic(.postStopTurnDropped)]
            }
            openTurn = turn
            arbiter.newReply()
            // A prompt is only sent when no answer is owed, and Gemini answers its inputs in order, so the
            // first turn after a prompt is its reading, even if the driver spoke meanwhile.
            if let id = relayAwaiting, answerOwed {
                // The driver spoke after the prompt: this may be the reading or their answer.
                unclassified = (turn, id)
                unclassifiedText = ""
                resetSubtitle()
                return [.newReply]
            }
            if let id = relayAwaiting {
                relayAwaiting = nil
                relayTurns[turn] = id
                if silenceNextRelayTurn {
                    // The deadline passed: the fallback voice has this sentence. Nothing of it is heard.
                    silenceNextRelayTurn = false
                    silenced.insert(turn)
                    return []
                }
                relayReading = turn
                resetSubtitle()
                return [.newReply] + relayOutputs(relay.assistantStarted(at: now), at: now)
            }
            answerOwed = false
            resetSubtitle()
            return [.newReply] + pipeline(.turnOpened(turn), at: now)
        case .replyText(let turn, let text):
            guard !silenced.contains(turn) else { return [] }
            if relayTurns[turn] != nil {
                // A guidance reading: spoken as given, judged afterwards for fidelity, never a claim.
                if relayReading == turn { relay.assistantText(text) }
                let shown = subtitle(adding: text, .guidance, guidance: relayTurns[turn].flatMap { relay.text(for: $0) } ?? awaitingText)
                return shown + [.publish(view)]
            }
            return pipeline(.replyText(turn, text), at: now)
        case .replyAudio(let turn, let pcm):
            guard !silenced.contains(turn), relayTurns[turn] == nil else { return [] }
            return pipeline(.replyAudio(turn, pcm), at: now)
        case .toolCalls(let turn, let calls) where relayTurns[turn] != nil:
            // A guidance reading never acts: every call of it is refused and nothing runs.
            return [.provider(.toolResponses(calls.map {
                ToolResponse(id: $0.id, name: $0.name, result: .failure(.actionNotAllowed))
            }))]
        case .toolCalls(let turn, let calls):
            var effects = pipeline(.toolCalls(turn, calls), at: now)
            // F-18 §15 item 8: refused below as UNKNOWN_TOOL like any undeclared name; only noted here.
            if calls.contains(where: { $0.name == "google_search" }) { effects.append(.diagnostic(.webSearchAsFunction)) }
            for call in calls {
                // F-05a §6, F-09b §7 item 1: the guards read state and turn counts only, never the transcript.
                let guardContext = GuardContext(turn: speechOnsets, closedTurns: closedTurns, now: now,
                                                navigating: navigation.navigating,
                                                guidanceRunning: navigation.guidanceRunning,
                                                listOpen: navigation.listOpen)
                switch dispatcher.decide(call, context: guardContext) {
                case .execute(var running):
                    running.language = language
                    runningTools += 1
                    if running.name == "web_search" {
                        // F-18 §37 item 1 (T-046z): every running search is superseded by this newer one.
                        for older in searchCalls.keys {
                            supersededBy[older] = running.id
                            // Review fix: answers held for a now-superseded search wait for the newest one.
                            if let held = heldSearch.removeValue(forKey: older) { heldSearch[running.id, default: []] += held }
                        }
                        searchCalls[running.id] = turn
                    }
                    var handoffResponse: ToolResponse?
                    if let tool = AsyncTool(name: running.name) {
                        asyncCalls[running.id] = (tool, now)
                        if !backgroundTools {
                            // F-05 §15 item 5 (T-016q): no background tools on Qwen. The handoff result answers the
                            // call at once (it is no result: the claim pipeline still waits for the real one, as on
                            // Gemini); the call runs on as a background call and its result goes as a text turn.
                            handedOff.insert(running.id)
                            handoffResponse = ToolResponse(id: running.id, name: running.name,
                                                           result: Self.handoffResult(tool, language: language))
                        }
                        // §37 item 2: the 现在 note says what runs in the background.
                        if tool == .findEvents || tool == .planTrip, contextNow != nil { contextPending = true }
                    }
                    effects.append(.startTool(turn, running))
                    if let response = handoffResponse {
                        answerOwed = true
                        effects.append(.provider(.toolResponses([response])))
                    }
                    if running.name == AsyncTool.planTrip.rawValue { effects += handoff(running) }
                case .refuse(let result):
                    effects += refuse(turn, call, result, at: now)
                }
            }
            return effects
        case .toolCallCancellation(let ids):
            pipeline.callsEnded(ids)
            for id in ids {
                let search = searchCalls.removeValue(forKey: id) != nil
                let background = asyncCalls.removeValue(forKey: id) != nil
                if search || background { runningTools = max(runningTools - 1, 0) }
                // F-18 §37 item 1 (review): answers held for a cancelled newer search end with it.
                for held in heldSearch.removeValue(forKey: id) ?? [] { endAsync(held.call.id) }
            }
            return ids.map { .cancelTool($0) }
        case .audioDone(let turn):
            if relayTurns[turn] != nil { return [] }
            return pipeline(.audioDone(turn), at: now)
        case .interrupted(let turn, _) where relayTurns[turn] != nil,
             .responseDone(let turn, _) where relayTurns[turn] != nil:
            if openTurn == turn { openTurn = nil }
            guard relayReading == turn else { return [] }
            relayReading = nil
            let effects: [AgentEffect] = finalSubtitle()
            let completed = if case .responseDone(_, .completed) = event { true } else { false }
            // A reading the driver cut is not unfaithful: no strike for it.
            return effects + relayOutputs(relay.assistantFinished(at: now, conditions: relayConditions,
                                                                  cut: !completed), at: now)
        case .interrupted(let turn, _):
            // F-08 §15 item 1: the stopped reply closed for Gemini too.
            // F-18 §27 item 4: the interrupted reply's running search keeps going.
            var synced: [AgentEffect] = []
            if let sent = stopSyncAt, stopSyncTurn == nil || stopSyncTurn == turn {
                stopSyncAt = nil
                stopSyncTurn = nil
                synced += [.diagnostic(.stopSyncInterrupted(ms: Int((now - sent).milliseconds))), .cancelTimer(.stopSync(sent))]
            }
            // Server-side interruption: whatever of this reply is still queued must not play.
            let stops = openTurn == turn && !silenced.contains(turn) ? stopReply(turn) : []
            let open = openTurn == turn
            if openTurn == turn { openTurn = nil }
            let closed = pipeline(.turnClosed(turn, .cancelled), at: now)
            return synced + stops + closed + (open ? finalSubtitle() : [])
        case .responseDone(let turn, let outcome):
            let open = openTurn == turn
            if openTurn == turn { openTurn = nil }
            var effects = pipeline(.turnClosed(turn, outcome), at: now)
            // F-05a §13: the reply is complete once the pipeline has released what it held.
            if open { effects += finalSubtitle() }
            // F-09b §6 item 1: a completed exchange; her text is the judged subtitle the screen showed.
            if outcome == .completed, open, !silenced.contains(turn), !view.subtitle.isEmpty || !exchangeTools.isEmpty {
                let exchange = ConversationExchange(driver: view.driverLine, reply: view.subtitle, tools: exchangeTools)
                freshReconnect?.add(exchange, at: now)
                effects.append(.exchange(exchange))
                exchangeTools = []
            }
            return effects
        case .setupComplete, .resumptionHandle, .goAway, .failed, .closed, .turnEnded:
            return []
        }
    }

    /// Decides an unclassified turn on its first words (at least 4 letters or digits, or the whole
    /// sentence if shorter): the start of the sentence means her reading, anything else (or a tool
    /// call, or a turn that ends first) the driver's answer.
    private mutating func classify(_ event: RealtimeEvent, _ pending: (turn: TurnID, id: GuidanceID),
                                   at now: NovaInstant) -> [AgentEffect] {
        let sentence = GuidanceRelay.normalised(relay.text(for: pending.id) ?? awaitingText ?? "")
        var isReading = false
        switch event {
        case .replyText(_, let text):
            unclassifiedText += text
            let words = GuidanceRelay.normalised(unclassifiedText)
            let enough = min(4, max(sentence.count, 1))
            guard words.count >= enough || words.count >= sentence.count && !sentence.isEmpty else { return [] }
            isReading = !sentence.isEmpty && (sentence.hasPrefix(words) || words.hasPrefix(sentence))
        case .replyAudio:
            return []  // the words decide whether this turn is a reading; its audio waits for them
        default:
            let words = GuidanceRelay.normalised(unclassifiedText)
            isReading = !words.isEmpty && !sentence.isEmpty && sentence.hasPrefix(words)
            if case .toolCalls = event { isReading = false }
        }
        unclassified = nil
        let heard = unclassifiedText
        unclassifiedText = ""
        var effects: [AgentEffect] = []
        if isReading {
            relayAwaiting = nil
            awaitingText = nil
            relayTurns[pending.turn] = pending.id
            if silenceNextRelayTurn || relay.assistantID != pending.id {
                // The deadline passed: the fallback voice has (or had) this sentence.
                silenceNextRelayTurn = false
                silenced.insert(pending.turn)
            } else {
                relayReading = pending.turn
                effects += relayOutputs(relay.assistantStarted(at: now), at: now)
            }
        } else {
            // The driver's answer; the reading was dropped by Gemini and the deadline covers it.
            answerOwed = false
            relayAwaiting = nil
            awaitingText = nil
            silenceNextRelayTurn = false
            effects += pipeline(.turnOpened(pending.turn), at: now)
        }
        if case .replyText = event {
            return effects + reply(.replyText(pending.turn, heard), at: now)
        }
        if !heard.isEmpty { effects += reply(.replyText(pending.turn, heard), at: now) }
        return effects + reply(event, at: now)
    }

    private mutating func pipeline(_ input: PipelineInput, at now: NovaInstant) -> [AgentEffect] {
        var effects: [AgentEffect] = []
        for output in pipeline.handle(input, at: now) { effects += pipelineOutput(output, at: now) }
        return effects
    }

    private mutating func pipelineOutput(_ output: PipelineOutput, at now: NovaInstant) -> [AgentEffect] {
        var effects: [AgentEffect] = []
        switch output {
            case .speechText(let turn, let text):
                guard !silenced.contains(turn) else { break }
                effects += subtitle(adding: text, .reply)
                effects.append(.publish(view))
            case .speechAudio(let turn, let pcm):
                // F-07 §15 item 3, §18 item 1: the pipeline released her audio judged; it goes to the reply lane
                // under the arbiter.
                guard !silenced.contains(turn) else { break }
                heldClauses.append(.playReplyAudio(turn, pcm))
                effects += releaseHeld(at: now)
            case .voided(let turn):
                // F-07 §15 item 8: a claim disproven while her audio already plays is cut here; the record says how much.
                if let played = turnAudio, played.turn == turn, !silenced.contains(turn) {
                    let heard = min(played.ms, Int((now - played.since).milliseconds))
                    effects.append(.diagnostic(.claimCut(turn: Int(turn.value), playedMs: max(0, heard))))
                }
                resetSubtitle()
                effects += silenced.contains(turn) ? [] : stopReply(turn)
                effects.append(.publish(view))
            case .sendCorrection(let reason):
                answerOwed = true
                effects.append(.provider(.text([TextTurn(role: .user, text: reason.instruction(LanguagePack.of(language)))], turnComplete: true)))
            case .languageReask, .replyLanguageReask:
                // F-05a §15 item 4: sent at once, not after the correction grace. F-15b §40 (T-040o): with the
                // driver's words when there are any (local final, then Gemini's); the bare form only without text.
                // F-27 §4 item 5 (T-096h): a reply blocked for Chinese in English mode gets the pack's replyLanguage text.
                answerOwed = true
                let pack = LanguagePack.of(language)
                let han = output == .replyLanguageReask
                let local = localFinal.trimmingCharacters(in: .whitespacesAndNewlines)
                let gemini = geminiFinal.trimmingCharacters(in: .whitespacesAndNewlines)
                let heard = !local.isEmpty ? local : gemini
                let text: String
                if !heard.isEmpty {
                    reaskHeard = !local.isEmpty ? .local : .gemini
                    text = han ? CorrectionReason.replyLanguage(heard: heard, pack: pack)
                        : CorrectionReason.wrongLanguage(heard: heard, pack: pack)
                } else {
                    reaskHeard = nil
                    text = han ? CorrectionReason.replyLanguage(pack) : CorrectionReason.wrongLanguage.instruction(pack)
                }
                effects.append(.provider(.text([TextTurn(role: .user, text: text)], turnComplete: true)))
            case .fallbackLine:
                // F-05a §15 item 5: the app's own line, in the system voice on the guidance lane, shown as hers.
                answerOwed = false
                fallbackLines += 1
                resetSubtitle()
                effects += subtitle(adding: DriverTurnPipeline.fallbackLine(language), .reply)
                effects.append(.publish(view))
                effects.append(.speakGuidance(DriverTurnPipeline.fallbackLine(language), GuidanceID(UInt64.max - fallbackLines)))
            case .languageLine(let line):
                if case .correction = line, let source = reaskHeard {
                    effects.append(.languageLine(.correctionHeard(source)))
                } else {
                    effects.append(.languageLine(line))
                }
            case .reask(let text):
                answerOwed = true
                effects.append(.diagnostic(.turnUnanswered(turn: closedTurns)))  // F-04 §14 item 7
                effects.append(.provider(.text([TextTurn(role: .user, text: text)], turnComplete: true)))
            case .gaveUp:
                // The model will not answer this utterance any more: guidance may be offered again.
                answerOwed = false
                if let turn = openTurn {
                    abandoned.insert(turn)
                    effects += silenced.contains(turn) ? [] : stopReply(turn)
                    openTurn = nil
                } else {
                    abandonNextTurn = true
                }
            case .schedule(let timer, let at):
                pipelineTimers[timer.kind] = timer
                effects.append(.schedule(.pipeline(timer), at: at))
            case .cancelTimer(let kind):
                if let timer = pipelineTimers.removeValue(forKey: kind) { effects.append(.cancelTimer(.pipeline(timer))) }
            case .diagnostic(let event):
                effects.append(.diagnostic(event))
        }
        return effects
    }

    private mutating func refuse(_ turn: TurnID, _ call: ToolCall, _ result: ToolResult, at now: NovaInstant) -> [AgentEffect] {
        let response = ToolResponse(id: call.id, name: call.name, result: ResultLanguage.localize(result, pack: .of(language)))
        answerOwed = true
        return [.diagnostic(.toolRefused(code: result.code ?? .invalidValue)), .provider(.toolResponses([response]))]
            + pipeline(.toolResult(turn, response), at: now)
    }

    private mutating func releaseHeld(at now: NovaInstant) -> [AgentEffect] {
        guard !heldClauses.isEmpty else { return [] }
        let (decision, wake) = arbiter.decide(at: now, exempt: openTurn.map { relayTurns[$0] != nil } ?? false)
        switch decision {
        case .play:
            let clauses = heldClauses
            heldClauses = []
            arbiter.markReplyStarted()
            for case .playReplyAudio(let turn, let pcm) in clauses {
                let ms = pcm.sampleRate > 0 ? pcm.samples.count * 1000 / pcm.sampleRate : 0
                if let t = turnAudio, t.turn == turn { turnAudio?.ms += ms } else { turnAudio = (turn, now, ms) }
            }
            return clauses
        case .hold:
            return wake.map { [.schedule(.arbiter($0), at: $0)] } ?? []
        case .drop:
            heldClauses = []
            return []
        }
    }
}

extension PipelineOutput {
    /// The turn a held reply output belongs to.
    var turn: TurnID? {
        switch self {
        case .speechText(let t, _), .speechAudio(let t, _), .voided(let t): t
        default: nil
        }
    }
}

extension RealtimeEvent {
    /// The provider turn an event belongs to, if any.
    var turn: TurnID? {
        switch self {
        case .responseStarted(let t), .replyText(let t, _), .replyAudio(let t, _), .toolCalls(let t, _),
             .audioDone(let t), .interrupted(let t, _), .responseDone(let t, _):
            t
        case .setupComplete, .userTranscript, .toolCallCancellation, .resumptionHandle, .goAway, .failed, .closed,
             .turnEnded:
            nil
        }
    }

    var closesTurn: Bool {
        switch self {
        case .interrupted, .responseDone: true
        default: false
        }
    }
}
