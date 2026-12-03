import NovaKit
import NovaPorts

/// Why the guard nudges the model (contracts/voice-agent.md §6, `A/voice/ActionClaimGuard.kt`).
public enum CorrectionReason: String, Sendable, Hashable, CaseIterable {
    case actionAskedNoToolCall = "ACTION_ASKED_NO_TOOL_CALL"
    case claimAfterFailure = "CLAIM_AFTER_FAILURE"
    case partialScenario = "PARTIAL_SCENARIO"
    case navigationNotStarted = "NAVIGATION_NOT_STARTED"
    case musicNotConfirmed = "MUSIC_NOT_CONFIRMED"
    case clarifyReferent = "CLARIFY_REFERENT"
    case unverifiedClaim = "UNVERIFIED_CLAIM"
    case wrongLanguage = "WRONG_LANGUAGE"
    /// F-15b §52 item 12 (T-040ze): a "done" claim while a trip tool's result has not come back.
    case tripResultPending = "TRIP_RESULT_PENDING"
    /// F-18 §37 item 2 (T-046z, generalises TRIP_RESULT_PENDING): a reply says there is nothing (no result, no event,
    /// expired) while `find_events` still runs.
    case eventsResultPending = "RESULT_PENDING tool=find_events"
    /// F-18 §33 item 7 (T-046v): after `LIVE_INFO_UNAVAILABLE` the reply blames the network, which is false.
    case networkBlamed = "NETWORK_BLAMED"
    /// F-15b §58 items 2–3 (T-040zk): a trip change claimed after a refused or failed trip write (no ok one after it),
    /// or background work claimed with none running. F-15b §62 (T-040zo): the trip write is `plan_trip`.
    case tripClaimAfterFailure = "CLAIM_AFTER_FAILURE tool=plan_trip"
    /// §58 items 1, 3: a trip change claimed with no ok `plan_trip` since the driver's last words.
    case tripUnverifiedClaim = "UNVERIFIED_CLAIM tool=plan_trip"

    /// Sent to the model as a text turn. Code decides when; the sentence only explains (I-11). F-27 §6 (T-096b): the
    /// text is the pack's `correction.*` (agent.json). WRONG_LANGUAGE is never sent with the driver's words (F-05a §15
    /// item 4 as changed by §16 item 5); §58 item 2's trip corrections exactly as §58 gives them.
    public func instruction(_ pack: LanguagePack) -> String {
        let c = pack.correction
        switch self {
        case .actionAskedNoToolCall: return c.actionAskedNoToolCall
        case .claimAfterFailure: return c.claimAfterFailure
        case .partialScenario: return c.partialScenario
        case .navigationNotStarted: return c.navigationNotStarted
        case .musicNotConfirmed: return c.musicNotConfirmed
        case .clarifyReferent: return c.clarifyReferent
        case .unverifiedClaim: return c.unverifiedClaim
        case .wrongLanguage: return c.wrongLanguage
        case .tripResultPending: return c.tripResultPending
        case .eventsResultPending: return c.eventsResultPending
        case .networkBlamed: return c.networkBlamed
        case .tripClaimAfterFailure: return c.tripClaimAfterFailure
        case .tripUnverifiedClaim: return c.tripUnverifiedClaim
        }
    }

    /// F-15b §40 (T-040o): the re-ask when the driver's words are known: she answers them, no 「再说一遍」.
    public static func wrongLanguage(heard words: String, pack: LanguagePack) -> String {
        pack.correction.wrongLanguageHeard(words: words)
    }

    /// F-27 §4 item 5 (T-096h): the re-ask after a reply with Chinese characters in English mode (the driver's words had
    /// none); with the driver's words when known. Pack `correction.replyLanguage*` (agent.json).
    public static func replyLanguage(_ pack: LanguagePack) -> String { pack.correction.replyLanguage }

    public static func replyLanguage(heard words: String, pack: LanguagePack) -> String {
        pack.correction.replyLanguageHeard(words: words)
    }
}

public enum PipelineInput: Sendable, Hashable {
    /// A final driver transcript: a new utterance (resets the one-nudge and one-re-ask budgets).
    case driverUtterance(String)
    case turnOpened(TurnID)
    case replyText(TurnID, String)
    case replyAudio(TurnID, PCMBuffer)
    case toolCalls(TurnID, [ToolCall])
    case toolResult(TurnID, ToolResponse)
    /// `generationComplete`.
    case audioDone(TurnID)
    case turnClosed(TurnID, TurnOutcome)
    case navigationPhase(NavigationPhase)
    /// Verified now-playing state from the media lane (F-13).
    case musicPlaying(Bool)
    case timerFired(PipelineTimer)
    /// F-08 §15 item 3: a stop phrase ended her reply; the no-answer clock of that utterance stops.
    case stopped
}

public struct PipelineTimer: Sendable, Hashable {
    /// `language`: the 800 ms hold on her first audio (F-05a §15 item 3); `fallback`: 6 s after the
    /// WRONG_LANGUAGE re-ask with no reply (item 5).
    public enum Kind: Sendable, Hashable { case correction, reask, giveUp, language, fallback }
    public let kind: Kind
    public let epoch: Epoch
}

public enum PipelineOutput: Sendable, Hashable {
    /// Judged reply text: the subtitle.
    case speechText(TurnID, String)
    /// Judged provider audio: her voice (F-07 §18 item 1).
    case speechAudio(TurnID, PCMBuffer)
    /// Everything held for this turn was dropped; the shell flushes playback to a new epoch.
    case voided(TurnID)
    case sendCorrection(CorrectionReason)
    /// 「请回应我刚才说的话。」
    case reask(String)
    /// Nothing came back within 5 s even after the re-ask.
    case gaveUp
    case schedule(PipelineTimer, at: NovaInstant)
    case cancelTimer(PipelineTimer.Kind)
    /// F-05a §15 item 4: the one WRONG_LANGUAGE text turn of an utterance, sent at once.
    case languageReask
    /// F-27 §4 item 5 (T-096h): the same one re-ask when the reply was blocked for Chinese characters in English mode;
    /// its text is the pack's `correction.replyLanguage*`.
    case replyLanguageReask
    /// F-05a §15 item 5: the app itself says 「没听清，请再说一遍」 with the system voice, as her line.
    case fallbackLine
    /// F-05a §15 item 7: a record and log line, codes and numbers only.
    case languageLine(ReplyLanguageLine)
    case diagnostic(DiagnosticEvent)
}

/// `DriverTurnPipeline` + claim gate, `ActionClaimGuard`, correction grace, empty-response re-ask and
/// phantom-turn gate (F-06). Invariants I-1, I-5: claim text and audio are held together until an
/// `ok=true` result proves them, and dropped otherwise. I-11: all of it is code, not prompt.
public struct DriverTurnPipeline: Sendable {
    /// F-27 §6 (T-096b): the `zh` pack's re-ask (agent.json `reask.plain`).
    public static let reaskText = LanguagePack.zh.reask.plain
    /// F-05a §15 item 5: said by the app with the system voice when the re-ask fails (`zh` pack, `spoken.didNotCatch`).
    public static let fallbackLineText = LanguagePack.zh.spoken.didNotCatch
    /// F-05a §15 item 3: her first audio waits at most this long for the language verdict.
    public static let languageHold = NovaDuration.milliseconds(800)
    /// F-05a §15 item 5: no reply this long after the WRONG_LANGUAGE re-ask says the fallback line.
    public static let fallbackAfter = NovaDuration.seconds(6)
    /// F-08 §15 item 3: the re-ask names the driver's newest words, so the model never returns to an old topic.
    public static func reaskText(newest: String) -> String {
        reaskText(newest: newest, pack: .zh)
    }

    private struct Turn {
        let id: TurnID
        var text = ""
        var held: [PipelineOutput] = []
        var heldEvents = 0
        /// Every kind of claim made so far; each needs its own proof.
        var claims: Set<ClaimKind> = []
        var claim: ClaimKind? { claims.reduce(nil) { ClaimKind.strongest($0, $1) } }
        var pendingCalls: Set<CallID> = []
        /// F-18 §27 item 5 (T-020c): NON_BLOCKING calls; the turn is not held for them.
        var backgroundCalls: Set<CallID> = []
        /// F-15b §52 item 12 (T-040ze): trip tool calls whose result has not come back.
        var tripPending: Set<CallID> = []
        var hadBlockingCall = false
        var results: [ToolResponse] = []
        var hadToolCall = false
        var audioSeen = false
        var voided = false
        var closed = false
        /// No real driver utterance led to this turn: hold it until it proves to be more than a blip.
        var phantomSuspect: Bool
        /// F-05a §15 items 2-3: the language verdict, sticky once reached, and whether 800 ms released the hold.
        var language = ReplyLanguageCheck.Verdict.undecided
        var languageReleased = false
        var languageLogged = false
        /// F-27 §4 item 5 (T-096h): blocked for Chinese characters in English mode, not for another script.
        var packLanguageBlocked = false
        var firstAudioAt: NovaInstant?
        var languageOpen: Bool { language == .allowed || languageReleased }
    }

    private let tuning: TruthfulnessTuning
    private var turn: Turn?
    private var navigation = NavigationPhase.idle
    private var musicPlaying = false
    /// Evidence must postdate the request it proves: a new play / navigate call makes the current
    /// playback or NAVIGATING state stale until a fresh report arrives after it (review 6).
    private var musicFresh = true
    private var navigationFresh = true
    /// F-15b §58 items 1–2 (T-040zk): the last `set_trip_plan` result since the driver's last words: true ok, false
    /// refused or failed, nil none. Reset by the next driver utterance.
    private var tripLatestOk: Bool?
    /// §58 item 3: `set_trip_plan` calls running right now (any request).
    private var tripWrites: Set<CallID> = []
    /// §58 item 1: stop names the request's `set_trip_plan` calls wrote (a reply naming one is about the trip).
    private var tripNames: [String] = []
    /// F-15b §70 item 3 (T-040zw): the `not_placed` names of the latest trip write result; a reply naming one as planned
    /// gets `UNVERIFIED_CLAIM tool=plan_trip`. Replaced by the next trip write result.
    private var tripNotPlaced: [String] = []
    private var musicConfirmed: Bool { musicPlaying && musicFresh }
    private var navigationConfirmed: Bool { navigation == .navigating && navigationFresh }
    private var lastUtterance = ""
    /// Tool evidence of the current utterance. Gemini puts the call in one turn and the spoken result
    /// in the next (recorded, T-003 tool.jsonl), so proof is scoped to the utterance, not the turn.
    private var utteranceCalls: Set<CallID> = []
    private var utterancePending: Set<CallID> = []
    /// F-18 §27 item 5: the utterance's NON_BLOCKING calls (a subset of the calls it made).
    private var utteranceBackground: Set<CallID> = []
    /// F-15b §52 item 12: the utterance's trip tool calls (a later turn inherits the ones still running).
    private var utteranceTrip: Set<CallID> = []
    private var utteranceResults: [ToolResponse] = []
    private var utteranceAsksAction = false
    /// A real utterance arrived since the last turn opened.
    private var freshUtterance = false
    private var nudgedThisUtterance = false
    private var reaskedThisUtterance = false
    private var pendingCorrection: CorrectionReason?
    /// F-05a §15: the detector, and the one re-ask and one fallback line of an utterance.
    private let detector: any LanguageIdentifier
    private var wrongLanguageAsked = false
    private var awaitingReaskReply = false
    private var fallbackSaid = false
    private var lastBlockedTurn = 0
    /// §15 item 6: the open (or last) reply's verdict is `allowed`, so Latin-only text counts as English on screen.
    public private(set) var replyLanguageAllowed = false
    private var timerEpoch = Epoch.initial
    private var timers: [PipelineTimer.Kind: Epoch] = [:]

    public init(tuning: TruthfulnessTuning = TruthfulnessTuning(),
                detector: any LanguageIdentifier = NoLanguageIdentifier(), language: AppLanguage = .zh) {
        self.tuning = tuning
        self.detector = detector
        self.language = language
    }

    /// F-26 §5 item 4 (T-095b): the app language of the re-ask text.
    public let language: AppLanguage

    /// F-26 §5 item 4: the fallback line in the app language.
    public static func fallbackLine(_ language: AppLanguage) -> String { LanguagePack.of(language).spoken.didNotCatch }

    /// F-26 §5 item 4: the re-ask in the app language.
    public static func reaskText(newest: String, language: AppLanguage) -> String {
        reaskText(newest: newest, pack: .of(language))
    }

    /// F-27 §6 (T-096b): the re-ask in `pack` (agent.json `reask.*`).
    public static func reaskText(newest: String, pack: LanguagePack) -> String {
        newest.allSatisfy(\.isWhitespace) ? pack.reask.plain : pack.reask.newest(words: newest)
    }

    /// §58 item 3 (review): a call cancelled or dropped at a reconnect never sends a result; it is no longer running,
    /// so it stops allowing a background claim (a write still running across a new utterance still does).
    public mutating func callsEnded(_ ids: some Sequence<CallID>) {
        tripWrites.subtract(ids)
        runningEvents.subtract(ids)
        runningTrips.subtract(ids)
    }

    /// F-18 §37 item 2 (T-046z): `find_events` and `plan_trip` calls of the session still running, whatever the
    /// utterance that started them.
    private var runningEvents: Set<CallID> = []
    private var runningTrips: Set<CallID> = []
    /// §37 item 2: a reply that says there is nothing, or that something expired (`claim.nothing`, F-27 T-096f).
    static func saysNothing(_ text: String) -> Bool { ClaimLexicon.has(text, \.nothing) }

    public mutating func handle(_ input: PipelineInput, at now: NovaInstant) -> [PipelineOutput] {
        switch input {
        case .driverUtterance(let text):
            lastUtterance = text
            tripLatestOk = nil
            tripNames = []
            // F-15b §70 item 3 (review): only the reply to the turn that got the trip result is checked.
            tripNotPlaced = []
            // F-05a §15 items 4-5: a new utterance has its own re-ask, and cancels a fallback line not yet said.
            wrongLanguageAsked = false
            awaitingReaskReply = false
            fallbackSaid = false
            utteranceAsksAction = ClaimLexicon.asksForAction(text)
            // A request for music or navigation makes the current state stale even if no tool is called.
            // Scoped to this utterance, and a question (「导航还要多久到」) is not a request.
            musicFresh = true
            navigationFresh = true
            let question = Self.asksQuestion(text)
            if !question, Self.asksMusic(text) { musicFresh = false }
            if !question, Self.asksNavigation(text) { navigationFresh = false }
            freshUtterance = Self.length(text) >= tuning.phantomMinTranscript
            nudgedThisUtterance = false
            reaskedThisUtterance = false
            pendingCorrection = nil
            utteranceCalls = []
            utterancePending = []
            utteranceBackground = []
            utteranceTrip = []
            utteranceResults = []
            // A new driver turn cancels a pending correction and starts the no-answer clock.
            return cancel(.correction) + cancel(.giveUp) + cancel(.fallback)
                + schedule(.reask, at: now + tuning.emptyResponseReask)
        case .turnOpened(let id):
            var opened = Turn(id: id, phantomSuspect: !freshUtterance)
            // A later turn of the same utterance inherits its calls and results.
            opened.results = utteranceResults
            opened.pendingCalls = utterancePending
            opened.backgroundCalls = utterancePending.intersection(utteranceBackground)
            opened.tripPending = utterancePending.intersection(utteranceTrip)
            opened.hadToolCall = !utteranceCalls.isEmpty
            opened.hadBlockingCall = !utteranceCalls.subtracting(utteranceBackground).isEmpty
            turn = opened
            freshUtterance = false
            replyLanguageAllowed = false
            return modelResponded() + cancel(.language)
        case .replyText(let id, let text):
            guard var t = current(id) else { return [] }
            t.text += text
            // Re-judged on the whole text each time: a later sentence may make a stronger claim.
            t.claims.formUnion(ClaimLexicon.claims(in: t.text))
            // F-15b §58 items 1, 3: a trip change or background trip work said is an action claim.
            if ClaimLexicon.tripChanged(t.text, stops: tripNames) || ClaimLexicon.tripInBackground(t.text, stops: tripNames)
                || namesNotPlaced(t.text) {
                t.claims.insert(.action)
            }
            turn = t
            var out = modelResponded() + (t.voided ? [] : replyArrived())
            // F-05a §15 item 2: Chinese, English or Japanese only, checked in code before she says it.
            out += updateLanguage(final: false, at: now)
            if turn?.voided == true { return out }
            return out + route(.speechText(id, text), at: now)
        case .replyAudio(let id, let pcm):
            guard var t = current(id) else { return [] }
            var out = modelResponded() + (t.voided ? [] : replyArrived())
            if t.firstAudioAt == nil {
                t.firstAudioAt = now
                turn = t
                // §15 item 3: the first audio waits for the verdict, at most 800 ms.
                if !t.voided, !t.languageOpen { out += schedule(.language, at: now + Self.languageHold) }
            }
            return out + route(.speechAudio(id, pcm), at: now)
        case .toolCalls(let id, let calls):
            for call in calls {
                switch call.name {
                case "navigate_to", "choose_navigation_option": navigationFresh = false
                case "play_music": musicFresh = false
                case "control_music" where call.arguments["action"]?.stringValue == "play": musicFresh = false
                default: break
                }
            }
            utteranceCalls.formUnion(calls.map(\.id))
            utterancePending.formUnion(calls.map(\.id))
            utteranceBackground.formUnion(calls.filter { AsyncTool(name: $0.name) != nil }.map(\.id))
            utteranceTrip.formUnion(calls.filter { AsyncTool(name: $0.name)?.isTrip == true }.map(\.id))
            runningEvents.formUnion(calls.filter { $0.name == AsyncTool.findEvents.rawValue }.map(\.id))
            runningTrips.formUnion(calls.filter { AsyncTool(name: $0.name)?.isTrip == true }.map(\.id))
            for call in calls where Self.tripWriteTools.contains(call.name) {
                tripWrites.insert(call.id)
                if case .array(let days)? = call.arguments["days"] {
                    for case .array(let stops) in days {
                        for stop in stops { if let n = stop["name"]?.stringValue, !tripNames.contains(n) { tripNames.append(n) } }
                    }
                }
                // F-15b §62 item 1 (T-040zo): `plan_trip` names the places the driver asked for in `asked.must`.
                if case .array(let must)? = call.arguments["asked"]?["must"] {
                    for n in must.compactMap(\.stringValue) where !tripNames.contains(n) { tripNames.append(n) }
                }
            }
            guard var t = current(id) else { return [] }
            t.pendingCalls.formUnion(calls.map(\.id))
            t.backgroundCalls.formUnion(calls.filter { AsyncTool(name: $0.name) != nil }.map(\.id))
            t.tripPending.formUnion(calls.filter { AsyncTool(name: $0.name)?.isTrip == true }.map(\.id))
            t.hadToolCall = true
            if calls.contains(where: { AsyncTool(name: $0.name) == nil }) { t.hadBlockingCall = true }
            turn = t
            // The model did act after all: the nudge waiting in its grace period is not needed.
            pendingCorrection = nil
            return modelResponded() + cancel(.correction)
        case .toolResult(let id, let response):
            let ofUtterance = utterancePending.remove(response.id) != nil
            runningEvents.remove(response.id)
            runningTrips.remove(response.id)
            if ofUtterance { utteranceResults.append(response) }
            if Self.tripWriteTools.contains(response.name) {
                tripWrites.remove(response.id)
                tripLatestOk = response.result.ok
                if case .array(let missed)? = response.result.data["not_placed"] {
                    tripNotPlaced = missed.compactMap { $0["name"]?.stringValue }.filter { !$0.isEmpty }
                } else {
                    tripNotPlaced = []
                }
            }
            // The result may arrive after its own turn closed; it then proves the utterance's open turn.
            guard var t = turn, t.id == id || ofUtterance else { return [] }
            t.pendingCalls.remove(response.id)
            t.tripPending.remove(response.id)
            if !t.results.contains(response) { t.results.append(response) }
            turn = t
            return judge(at: now)
        case .audioDone(let id), .turnClosed(let id, _):
            guard var t = current(id) else { return [] }
            if case .turnClosed = input { t.closed = true }
            turn = t
            return settle(at: now)
        case .navigationPhase(let phase):
            // Only a transition into NAVIGATING is fresh evidence, not a republished snapshot.
            if phase == .navigating && navigation != .navigating { navigationFresh = true }
            navigation = phase
            return judge(at: now)
        case .musicPlaying(let playing):
            // Only a transition into playing is fresh evidence. Contract for the media lane (F-13, T-032 /
            // T-072): report `false` when a new request starts and `true` once that request is verified.
            if playing && !musicPlaying { musicFresh = true }
            musicPlaying = playing
            return judge(at: now)
        case .timerFired(let timer):
            guard timers[timer.kind] == timer.epoch else { return [] }
            timers[timer.kind] = nil
            return fire(timer.kind, at: now)
        case .stopped:
            pendingCorrection = nil
            let cancelled = cancel(.reask) + cancel(.giveUp) + cancel(.correction)
            return cancelled.isEmpty ? [] : cancelled + [.diagnostic(.reaskSuppressed)]
        }
    }

    // MARK: Claim gate

    private enum Verdict { case clean, proven, pending, disproven(CorrectionReason) }

    /// Tools that only read: their ok result proves no action.
    static let readOnlyTools: Set<String> = ["query_live_info", "web_search", "describe_camera_view", "get_vehicle_state"]

    /// Tools whose ok result changes nothing in the car: a tone change, muting or ending the
    /// conversation, or a call not yet dialled (`place_call` proves a call only with status `dialing`, F-19 §8).
    static let nonActingTools: Set<String> = ["set_speaking_style", "set_speech_output", "end_conversation"]

    private func acts(_ r: ToolResponse) -> Bool {
        if Self.readOnlyTools.contains(r.name) || Self.nonActingTools.contains(r.name) { return false }
        // A failed call still disproves a call claim at once.
        if r.name == "place_call" { return r.result.data["status"] == .string("dialing") || !r.result.ok }
        return r.result.data["action"] != .string("get_state")
    }

    /// Whether the turn must be held whole: audio can run ahead of its transcript, so in a turn that
    /// may claim an action nothing is released until the claim is proven or the turn is over (I-1, I-5).
    private func holdsWhole(_ t: Turn) -> Bool {
        // F-18 §27 item 5: a turn whose only calls run in the background is a chat turn.
        utteranceAsksAction || t.hadBlockingCall || !t.claims.isEmpty
    }

    /// Tools whose ok result is not yet evidence: navigation is proven by the phase, music by playback.
    static let evidenceTools: Set<String> = ["navigate_to", "choose_navigation_option", "control_music", "play_music"]

    /// F-18 §33 item 7: network wording a reply must not use after `LIVE_INFO_UNAVAILABLE` (`claim.network`).
    static func blamesNetwork(_ text: String) -> Bool { ClaimLexicon.has(text, \.network) }
    /// F-18 §47 item 4: the search provider refused (quota or key): the §33 check is skipped (owner 2026-11-30).
    static let searchRefusedCauses: Set<String> = ["search_quota", "search_key"]
    static func searchRefused(_ r: ToolResult) -> Bool {
        (r.data["facts"]?["cause"]?.stringValue).map(searchRefusedCauses.contains) ?? false
    }

    /// `claim.question`, `claim.navigationRequest`, `claim.musicRequest` (F-27 T-096f).
    static func asksQuestion(_ text: String) -> Bool { ClaimLexicon.has(text, \.question) }
    static func asksNavigation(_ text: String) -> Bool { ClaimLexicon.has(text, \.navigationRequest) }
    static func asksMusic(_ text: String) -> Bool { ClaimLexicon.has(text, \.musicRequest) }

    /// A navigation or music outcome that the reply may claim is not yet evidenced.
    private func evidenceOutstanding(_ t: Turn) -> Bool {
        let okNames = Set(t.results.filter(\.result.ok).map(\.name))
        let navAwaited = !okNames.isDisjoint(with: ["navigate_to", "choose_navigation_option"])
            || Self.asksNavigation(lastUtterance)
        let musicAwaited = !okNames.isDisjoint(with: ["control_music", "play_music"])
            || Self.asksMusic(lastUtterance)
        return navAwaited && !navigationConfirmed || musicAwaited && !musicConfirmed
    }

    /// An ok navigation or music result whose own evidence holds: NAVIGATING, or playback verified
    /// (or verified stopped for `control_music{stop}`).
    private func evidenced(_ r: ToolResponse) -> Bool {
        switch r.name {
        case "navigate_to", "choose_navigation_option": navigationConfirmed
        case "control_music" where r.result.data["action"] == .string("stop") || r.result.data["status"] == .string("stopped"):
            !musicPlaying
        default: musicConfirmed
        }
    }

    /// F-15b §62 item 1 (T-040zo): the trip writes: `plan_trip` (and the internal `set_trip_plan`).
    static let tripWriteTools: Set<String> = ["plan_trip", "set_trip_plan"]

    private func verdict(_ t: Turn, final: Bool) -> Verdict {
        // F-15b §62 item 8 (T-040zo): trip claims are judged only by §58's trip verdict over the latest trip result:
        // with an ok one latest, the refused or failed trip writes before it never reach the generic
        // CLAIM_AFTER_FAILURE, whatever words she uses (「做好了」 included); `not_placed` never makes it a failure.
        let acting = t.results.filter(acts).filter {
            !(tripLatestOk == true && Self.tripWriteTools.contains($0.name) && !$0.result.ok)
        }
        let failed = acting.filter { !$0.result.ok }
        if t.results.contains(where: { !$0.result.ok && $0.result.code == .ambiguousReferent }) {
            // An honest clarification question is heard; a claim on top of the ambiguity is not.
            if t.claims.isEmpty { return final ? .clean : .pending }
            return .disproven(.clarifyReferent)
        }
        // F-18 §33 item 7 (T-046v): blaming the network after LIVE_INFO_UNAVAILABLE is drift.
        // F-18 §47 owner decision (2026-11-30, T-046zj): not after a refusal whose cause is `search_quota` or
        // `search_key`: its own `next` says 「联网搜索现在用不了」, so the network word there is true.
        if Self.blamesNetwork(t.text),
           (t.results + utteranceResults).contains(where: {
               !$0.result.ok && $0.result.code == .liveInfoUnavailable && !Self.searchRefused($0.result)
           }) {
            return .disproven(.networkBlamed)
        }
        // F-15b §52 item 12 (T-040ze): "done" before a trip tool's result is drift, whatever else proved.
        if !t.claims.isEmpty, !t.tripPending.isEmpty { return .disproven(.tripResultPending) }
        // F-18 §37 item 2 (T-046z): 「没有找到」「已过期」 while the work that would answer still runs.
        if Self.saysNothing(t.text) {
            if !runningEvents.isEmpty { return .disproven(.eventsResultPending) }
            if !runningTrips.isEmpty { return .disproven(.tripResultPending) }
        }
        // F-15b §58 items 1–3 (T-040zk): a trip change is proven only by an ok `set_trip_plan` since the driver's last
        // words; a refused one with no ok after it disproves it; background work is claimed only while one runs.
        // F-15b §61 item 6 (T-040zn): §55 item 10's drift while issues are open is removed (no critics, no rounds).
        if let trip = tripVerdict(t, final: final) { return trip }
        if !t.claims.isEmpty, acting.contains(where: { $0.result.ok && $0.result.data["partial"] == .bool(true) }) {
            return .disproven(.partialScenario)
        }
        // A call still open when the turn closes will never prove anything said in it.
        if !t.pendingCalls.subtracting(t.backgroundCalls).isEmpty { return final && t.closed && !t.claims.isEmpty ? .disproven(.unverifiedClaim) : .pending }
        if t.claims.isEmpty {
            // An ok result of a direct-acting tool with nothing failed proves the turn's action: release it
            // (Android `DriverTurn.kt:270`). Navigation and music results wait for their own evidence.
            let awaitsEvidence = acting.contains { Self.evidenceTools.contains($0.name) }
            if failed.isEmpty, !awaitsEvidence, acting.contains(where: \.result.ok) { return .proven }
            return !holdsWhole(t) || final ? .clean : .pending
        }
        // Every claim needs its own proof; the most specific disproof wins, then any pending one holds.
        var pending = false
        for claim in [ClaimKind.navigationStarted, .musicPlaying, .action] where t.claims.contains(claim) {
            switch verdict(of: claim, t, acting: acting, failed: failed, final: final) {
            case .disproven(let reason): return .disproven(reason)
            case .pending: pending = true
            case .proven, .clean: break
            }
        }
        return pending ? .pending : .proven
    }

    /// F-15b §70 item 3 (T-040zw): the reply names a `not_placed` stop of the latest trip result, and does not say it
    /// was not found (saying so is the honest answer `next` asks for).
    private func namesNotPlaced(_ text: String) -> Bool {
        guard tripNotPlaced.contains(where: text.contains) else { return false }
        return !(Self.saysNothing(text) || ClaimLexicon.has(text, \.notPlaced))
    }


    /// §58 items 1–3: nil when the reply says nothing about a trip change (judged as usual).
    private func tripVerdict(_ t: Turn, final: Bool) -> Verdict? {
        // F-15b §70 item 3 (T-040zw): a stop the map did not place, named in her reply as part of the plan.
        if namesNotPlaced(t.text) { return .disproven(.tripUnverifiedClaim) }
        if ClaimLexicon.tripInBackground(t.text, stops: tripNames), tripWrites.isEmpty {
            return .disproven(tripLatestOk == false ? .tripClaimAfterFailure : .tripUnverifiedClaim)
        }
        guard ClaimLexicon.tripChanged(t.text, stops: tripNames) else { return nil }
        switch tripLatestOk {
        case false?: return .disproven(.tripClaimAfterFailure)
        case nil:
            // A write still running may prove it (§52 item 12 already holds a claim made while one runs).
            return final && tripWrites.isEmpty ? .disproven(.tripUnverifiedClaim) : .pending
        case true?:
            // Proven by the trip's own result; any other claim in the reply is judged as usual (failed trip writes
            // before the ok one no longer count).
            if ClaimLexicon.claims(in: t.text).subtracting([.action]).isEmpty { return .proven }
            return nil
        }
    }

    private func verdict(of claim: ClaimKind, _ t: Turn, acting: [ToolResponse], failed: [ToolResponse],
                         final: Bool) -> Verdict {
        switch claim {
        case .navigationStarted:
            if navigationConfirmed { return .proven }
            if !final || navigation.isSessionActive && !t.closed { return .pending }
            return .disproven(.navigationNotStarted)
        case .musicPlaying:
            let musicFailed = failed.contains { $0.name == "control_music" || $0.name == "play_music" }
            if musicConfirmed && !musicFailed { return .proven }
            // Verified playback may report after generationComplete: wait for the turn to close.
            if !final || !t.closed && !musicFailed { return .pending }
            return .disproven(.musicNotConfirmed)
        case .action:
            if !failed.isEmpty { return .disproven(.claimAfterFailure) }
            // An ok navigation or music result proves nothing by itself (「已为您开启导航」 before NAVIGATING).
            let proofs = acting.filter { $0.result.ok && (!Self.evidenceTools.contains($0.name) || evidenced($0)) }
            if !proofs.isEmpty {
                // F-12 §14 item 12: a claim naming windows, climate, fan or music needs that tool's own ok result;
                // an ok fan call does not prove 「车窗开了」.
                if ClaimLexicon.unbackedTopics(in: t.text, proofs: proofs.map { ($0.name, $0.result.data) }).isEmpty {
                    return .proven
                }
                return final ? .disproven(.unverifiedClaim) : .pending
            }
            if !final { return .pending }
            return .disproven(t.hadToolCall ? .unverifiedClaim
                                : utteranceAsksAction ? .actionAskedNoToolCall : .unverifiedClaim)
        }
    }

    private func isProven(_ t: Turn) -> Bool {
        if case .proven = verdict(t, final: false) { return true }
        return false
    }

    /// Sends an output through the gate: emitted at once only if nothing in the turn needs proof.
    private mutating func route(_ output: PipelineOutput, at now: NovaInstant) -> [PipelineOutput] {
        guard var t = turn, !t.voided else { return [] }
        // Audio runs ahead of its transcript, so outside a proven turn it waits for the turn's end.
        if case .speechAudio = output { t.audioSeen = true }
        t.held.append(output)
        t.heldEvents += 1
        turn = t
        // F-05a §15 item 3: nothing of a turn goes out before its language is allowed or the 800 ms ran out.
        guard t.languageOpen else { return [] }
        if t.heldEvents > tuning.holdBudgetEvents {
            // Hold budget spent: an unproven claim is dropped. In a turn held whole with nothing to
            // judge yet the held audio is dropped (never released unjudged); a chat turn goes through.
            if !t.claims.isEmpty, !isProven(t) { return void(.unverifiedClaim, at: now) }
            if holdsWhole(t), !isProven(t) || evidenceOutstanding(t) { return dropHeldAudio() }
            turn?.phantomSuspect = false
            return release()
        }
        return judge(at: now)
    }

    /// Re-evaluates the open turn: release, keep holding, or void.
    private mutating func judge(at now: NovaInstant, final: Bool = false) -> [PipelineOutput] {
        guard let t = turn, !t.voided, t.languageOpen else { return [] }
        if t.phantomSuspect {
            if !Self.isShort(t.text, tuning) || t.hadToolCall || !t.claims.isEmpty {
                turn?.phantomSuspect = false  // more than a blip: judge it like any turn
            } else if final {
                return dropPhantom()          // a short reply to nothing: dropped silently
            } else {
                return []
            }
        }
        switch verdict(turn!, final: final) {
        case .proven:
            // Audio runs ahead of its transcript: while navigation or music evidence is outstanding an
            // unread claim may be on it, so only judged text goes out (L1, L3).
            return evidenceOutstanding(turn!) && !final ? releaseText() : release()
        case .clean:
            // A clean chat turn releases judged text and audio as they come (F-07 §15 item 7, §18 item 1).
            return release()
        case .pending:
            return []
        case .disproven(let reason):
            return void(reason, at: now)
        }
    }

    /// generationComplete / turnComplete: nothing more will come, so a pending claim is decided now.
    private mutating func settle(at now: NovaInstant) -> [PipelineOutput] {
        // §15 item 2: at the end of the reply an undecided verdict is decided.
        var out = updateLanguage(final: true, at: now)
        out += judge(at: now, final: true)
        // The driver asked for an action, the turn ended, and no tool was called (no claim either).
        if let t = turn, t.closed, !t.voided, !t.hadToolCall, t.claims.isEmpty, utteranceAsksAction,
           !t.text.isEmpty {
            out += nudge(.actionAskedNoToolCall, at: now)
        }
        if turn?.closed == true { turn = nil }
        return out
    }

    private mutating func release() -> [PipelineOutput] {
        guard var t = turn else { return [] }
        let held = t.held
        let events = t.heldEvents
        t.held.removeAll()
        t.heldEvents = 0
        turn = t
        // Only report a hold that waited on something (more than the single event passing through).
        return (events > 1 ? [.diagnostic(.claimHeld(events: events))] : []) + held
    }

    private mutating func void(_ reason: CorrectionReason, at now: NovaInstant) -> [PipelineOutput] {
        guard var t = turn, !t.voided else { return [] }
        t.voided = true
        t.held.removeAll()
        turn = t
        return [.voided(t.id)] + nudge(reason, at: now)
    }

    private mutating func releaseText() -> [PipelineOutput] {
        guard var t = turn else { return [] }
        let text = t.held.filter { if case .speechText = $0 { true } else { false } }
        t.held.removeAll { if case .speechText = $0 { true } else { false } }
        t.heldEvents = t.held.count
        turn = t
        return text
    }

    private mutating func dropHeldAudio() -> [PipelineOutput] {
        guard var t = turn else { return [] }
        let before = t.held.count
        t.held.removeAll { if case .speechAudio = $0 { true } else { false } }
        t.heldEvents = t.held.count
        turn = t
        return [.diagnostic(.claimHeld(events: before - t.held.count))]
    }

    private mutating func dropPhantom() -> [PipelineOutput] {
        guard var t = turn else { return [] }
        t.voided = true
        t.held.removeAll()
        turn = t
        return [.voided(t.id)]
    }

    // MARK: Corrections and re-ask

    /// One corrective nudge per utterance, sent after the grace period unless a tool call or a new
    /// driver turn cancels it.
    private mutating func nudge(_ reason: CorrectionReason, at now: NovaInstant) -> [PipelineOutput] {
        guard !nudgedThisUtterance else { return [] }
        nudgedThisUtterance = true
        pendingCorrection = reason
        let toolMayFollow = reason == .actionAskedNoToolCall || reason == .unverifiedClaim && utteranceAsksAction
        let grace = toolMayFollow ? tuning.correctionGraceToolMayFollow : tuning.correctionGraceChat
        return schedule(.correction, at: now + grace)
    }

    private mutating func modelResponded() -> [PipelineOutput] {
        cancel(.reask) + cancel(.giveUp)
    }

    private mutating func fire(_ kind: PipelineTimer.Kind, at now: NovaInstant) -> [PipelineOutput] {
        switch kind {
        case .correction:
            guard let reason = pendingCorrection else { return [] }
            pendingCorrection = nil
            freshUtterance = true  // the model's next turn answers this, not a phantom
            return [.sendCorrection(reason), .diagnostic(.correctionSent)]
        case .reask:
            guard !reaskedThisUtterance else { return [] }
            reaskedThisUtterance = true
            freshUtterance = true
            let giveUpAfter = tuning.emptyResponseGiveUp - tuning.emptyResponseReask
            return [.reask(Self.reaskText(newest: lastUtterance, language: language)), .diagnostic(.emptyResponseReask)] + schedule(.giveUp, at: now + giveUpAfter)
        case .giveUp:
            return [.gaveUp]
        case .language:
            // §15 item 3: no verdict in 800 ms: the audio goes out and the check goes on.
            guard var t = turn, !t.voided, t.language == .undecided, !t.languageReleased else { return [] }
            t.languageReleased = true
            t.languageLogged = true
            turn = t
            return [.languageLine(checkLine(t, .released, at: now))] + judge(at: now)
        case .fallback:
            guard awaitingReaskReply, !fallbackSaid else { return [] }
            return fallback(.noReply, turn: lastBlockedTurn)
        }
    }

    // MARK: F-05a §15 (T-016m): the reply's language

    /// Re-judges the open turn's language on its whole text. Sticky: `blocked` stays; `allowed` turns `blocked`
    /// only for a letter of another script. Reaching a verdict writes the turn's one `lang-check` line.
    private mutating func updateLanguage(final: Bool, at now: NovaInstant) -> [PipelineOutput] {
        guard var t = turn, !t.voided else { return [] }
        switch t.language {
        case .blocked:
            return []
        case .allowed:
            if ReplyLanguage.isNotAllowed(t.text) {
                t.language = .blocked
            } else if blocksReplyLanguage(t.text) {
                t.language = .blocked
                t.packLanguageBlocked = true
            } else {
                return []
            }
        case .undecided:
            if final, t.text.isEmpty, t.firstAudioAt == nil {
                // A turn with no words or audio (a tool call only) has nothing to judge.
                t.language = .allowed
                turn = t
                replyLanguageAllowed = true
                return cancel(.language)
            }
            t.language = ReplyLanguageCheck.verdict(t.text, final: final, detector: detector)
            if t.language != .blocked, blocksReplyLanguage(t.text) {
                t.language = .blocked
                t.packLanguageBlocked = true
            }
            guard t.language != .undecided else { return [] }
        }
        var out = cancel(.language)
        if !t.languageLogged {
            t.languageLogged = true
            out.append(.languageLine(checkLine(t, t.language == .allowed ? .allowed : .blocked, at: now)))
        }
        turn = t
        replyLanguageAllowed = t.language == .allowed
        return t.language == .blocked ? out + blockedLanguage(at: now) : out
    }

    /// F-27 §4 item 5 (T-096h): in a pack whose reply language forbids Chinese (English), her reply with a Chinese
    /// character is blocked when the driver's words had none; a driver who spoke Chinese may be answered in Chinese
    /// (§4 item 3). Chinese mode never blocks here.
    private func blocksReplyLanguage(_ text: String) -> Bool {
        LanguagePack.of(language).leaksHan(text) && !Self.spokeHanOrKana(lastUtterance)
    }

    /// §4 item 3: the driver's words have a letter of another allowed language that is written with Han or Kana
    /// (Chinese, Japanese: 「现在几点」, 「こんにちは」), so her answer in that language may carry Chinese characters.
    public static func spokeHanOrKana(_ words: String) -> Bool {
        words.unicodeScalars.contains { ReplyLanguage.isHan($0) || ReplyLanguage.isKana($0) }
    }

    private func checkLine(_ t: Turn, _ verdict: ReplyLanguageLine.Reached, at now: NovaInstant) -> ReplyLanguageLine {
        let top = t.text.isEmpty ? nil : detector.hypotheses(t.text).first
        let held = t.firstAudioAt.map { max(0, Int((now - $0).milliseconds)) } ?? 0
        return .check(turn: Int(t.id.value), verdict: verdict, language: top?.language,
                      probability: top?.probability ?? 0, heldMs: held)
    }

    /// §15 items 3-5: a blocked reply is voided whole (nothing of it shown or spoken); the first of an utterance gets
    /// the one WRONG_LANGUAGE re-ask at once, a second one the fallback line.
    private mutating func blockedLanguage(at now: NovaInstant) -> [PipelineOutput] {
        guard var t = turn else { return [] }
        t.voided = true
        t.held.removeAll()
        turn = t
        lastBlockedTurn = Int(t.id.value)
        var out: [PipelineOutput] = [.voided(t.id)]
        if !wrongLanguageAsked {
            wrongLanguageAsked = true
            awaitingReaskReply = true
            freshUtterance = true  // the model's next turn answers the re-ask, not a phantom
            // One text turn only: a correction still in its grace period is dropped for the re-ask.
            pendingCorrection = nil
            out += cancel(.correction)
            out += [t.packLanguageBlocked ? .replyLanguageReask : .languageReask, .languageLine(.correction)]
            out += schedule(.fallback, at: now + Self.fallbackAfter)
        } else if !fallbackSaid {
            out += fallback(.blockedAgain, turn: lastBlockedTurn)
        }
        return out
    }

    /// Reply audio or text came: the re-ask was answered (its verdict still decides).
    private mutating func replyArrived() -> [PipelineOutput] {
        guard awaitingReaskReply else { return [] }
        awaitingReaskReply = false
        return cancel(.fallback)
    }

    private mutating func fallback(_ reason: ReplyLanguageLine.FallbackReason, turn number: Int) -> [PipelineOutput] {
        fallbackSaid = true
        awaitingReaskReply = false
        return cancel(.fallback) + [.fallbackLine, .languageLine(.fallback(turn: number, reason: reason))]
    }

    // MARK: Helpers

    private func current(_ id: TurnID) -> Turn? {
        guard let t = turn, t.id == id else { return nil }
        return t
    }

    private mutating func schedule(_ kind: PipelineTimer.Kind, at deadline: NovaInstant) -> [PipelineOutput] {
        timerEpoch = timerEpoch.next()
        timers[kind] = timerEpoch
        return [.schedule(PipelineTimer(kind: kind, epoch: timerEpoch), at: deadline)]
    }

    private mutating func cancel(_ kind: PipelineTimer.Kind) -> [PipelineOutput] {
        timers.removeValue(forKey: kind) == nil ? [] : [.cancelTimer(kind)]
    }

    /// Characters that count, ignoring whitespace and punctuation.
    static func length(_ text: String) -> Int {
        text.unicodeScalars.filter { !$0.properties.isWhitespace && !isPunctuation($0) }.count
    }

    /// ≤12 CJK characters, or ≤40 Latin characters when there is no CJK.
    static func isShort(_ text: String, _ tuning: TruthfulnessTuning) -> Bool {
        let scalars = text.unicodeScalars.filter { !$0.properties.isWhitespace && !isPunctuation($0) }
        let cjk = scalars.filter { $0.properties.isIdeographic }.count
        return cjk > 0 ? cjk <= tuning.phantomMaxCJK && scalars.count - cjk <= tuning.phantomMaxLatin
                       : scalars.count <= tuning.phantomMaxLatin
    }

    private static func isPunctuation(_ s: Unicode.Scalar) -> Bool {
        switch s.properties.generalCategory {
        case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation,
             .initialPunctuation, .finalPunctuation, .otherPunctuation:
            return true
        default:
            return false
        }
    }
}
