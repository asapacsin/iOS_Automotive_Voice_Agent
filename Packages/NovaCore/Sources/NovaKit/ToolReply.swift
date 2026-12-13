/// F-09b §13 item 1 (T-031l): a move she may make on her own after a tool result. A closed enum: the model reads
/// the raw value in `may` and the gloss in `next`; logs carry only the raw value (I-8, item 11).
/// Later stages (T-031m..T-031o) add cases here; a gloss never quotes a sentence for her to say.
public enum ReplyMay: String, Sendable, Hashable, CaseIterable {
    case searchWider = "search_wider"
    case similarPlace = "similar_place"
    case offerNearest = "offer_nearest"
    case askPick = "ask_pick"
    /// The driver may say it again later (a lookup that failed, not one that found nothing).
    case tryLater = "try_later"
    /// She may ask which city or place the driver means.
    case askPlace = "ask_place"
    /// She may say the setting that would fix it (a permission or a missing key).
    case nameSetting = "name_setting"
    /// F-09b §13 item 4 (T-031m): something is still running; she may say it takes a moment.
    case waitBriefly = "wait_briefly"
    /// She may ask the driver to confirm the place in `facts` (F-16 §14 item 5).
    case askConfirm = "ask_confirm"
    /// She may ask where the driver wants to go, or what to look up.
    case askDestination = "ask_destination"
    /// She may offer to look nearby instead (no guidance, so nothing along a route).
    case offerNearby = "offer_nearby"
    /// She may ask what the driver wants (a song, a name, an address).
    case askWhat = "ask_what"
    /// She may say how the driver turns it back on (the command in `facts`).
    case nameCommand = "name_command"
    /// F-09b §13 item 5 (T-031n): the driver asked to hear the list; she reads it in the `stops` order.
    case readListInOrder = "read_list_in_order"
    /// She may ask where the trip starts.
    case askStart = "ask_start"
    // F-09b §13 item 6 (T-031o): the moves of the ToolFailureAdvice entries (wording from the Android table).
    case restateOptions = "restate_options"
    case askCandidate = "ask_candidate"
    case askWhichOption = "ask_which_option"
    case useCloseWindow = "use_close_window"
    case answerFromLast = "answer_from_last"
    case askCall = "ask_call"
    case askFullName = "ask_full_name"
    case useAlongRoute = "use_along_route"
    case sayGuidanceContinues = "say_guidance_continues"
    case answerTurn = "answer_turn"
    case usePlayMusic = "use_play_music"
    case useNavigateNearby = "use_navigate_nearby"
    case askAddress = "ask_address"
    case retryWithTitle = "retry_with_title"
    case askRoute = "ask_route"
    case sayDetail = "say_detail"
    case offerDirect = "offer_direct"
    case useVoice = "use_voice"
    case sayEndFirst = "say_end_first"
    case offerDelete = "offer_delete"
    case askNextDay = "ask_next_day"
    case offerMake = "offer_make"
    case nameStyles = "name_styles"
    case powerOnClimate = "power_on_climate"
    // F-09b §14E (T-031t): stage E (offer_choices, suggest_destinations).
    case waitForPick = "wait_for_pick"
    case askWhatKind = "ask_what_kind"
    case suggestDestinations = "suggest_destinations"
    case offerChoices = "offer_choices"
    case suggestFromKnowledge = "suggest_from_knowledge"

    /// F-27 §6 (T-096c): the gloss in `pack` (`may.<case>` of results.json); the model reads the raw value.
    public func gloss(in pack: LanguagePack) -> String { pack.text("may." + LanguagePack.lowerCamel(rawValue)) }
}

/// F-09b §13 item 1: a hard rule for her reply. Code-enforced checks (F-06, `VehicleActionPolicy`) stay where they
/// are; this tells her what the result does not allow.
public enum ReplyMustNot: String, Sendable, Hashable, CaseIterable {
    case claimStarted = "claim_started"
    case claimDone = "claim_done"
    case invent = "invent"
    case askRephrase = "ask_rephrase"
    case readList = "read_list"
    /// She must not guess where the car is.
    case guessLocation = "guess_location"
    /// F-09b §13 item 4 (T-031m): a camera answer that has no picture.
    case describeView = "describe_view"
    /// F-09b §13 item 5 (T-031n): distances stay on the cards.
    case readDistances = "read_distances"
    /// The other routes stay on the screen; she names at most the one offer in `facts`.
    case readRoutes = "read_routes"
    /// A request was sent and not yet seen to work (music handed to the app).
    case claimPlaying = "claim_playing"
    // F-09b §13 item 6 (T-031o): the rules of the ToolFailureAdvice entries.
    case callTools = "call_tools"
    case claimRepeated = "claim_repeated"
    case sayContactMissing = "say_contact_missing"
    case claimEnded = "claim_ended"
    case askEnd = "ask_end"
    case mentionQuiet = "mention_quiet"
    case speak = "speak"
    /// F-09b §14E item 1 (T-031t): three declined offer rounds in a row.
    case offerAgain = "offer_again"

    /// F-27 §6 (T-096c): the gloss in `pack` (`mustNot.<case>` of results.json); the model reads the raw value.
    public func gloss(in pack: LanguagePack) -> String { pack.text("mustNot." + LanguagePack.lowerCamel(rawValue)) }
}

/// F-09b §13 item 1: the one result shape. Code gives the facts and the rules; she says it in her own words.
/// `next` is built here only, from `may` and `must_not`, and never quotes a sentence to say.
public struct ToolReply: Sendable, Hashable {
    public let ok: Bool
    public let code: ToolErrorCode?
    public let facts: [String: JSONValue]
    public let may: [ReplyMay]
    public let mustNot: [ReplyMustNot]
    /// Fields outside the reply shape the caller still sends (status, candidates); never a sentence.
    public let extra: [String: JSONValue]

    public init(ok: Bool, code: ToolErrorCode?, facts: [String: JSONValue], may: [ReplyMay], mustNot: [ReplyMustNot],
                extra: [String: JSONValue] = [:]) {
        self.ok = ok
        self.code = code
        self.facts = facts
        self.may = Self.unique(may)
        self.mustNot = Self.unique(mustNot)
        self.extra = extra
    }

    public static func success(facts: [String: JSONValue], may: [ReplyMay] = [], mustNot: [ReplyMustNot] = [],
                               extra: [String: JSONValue] = [:]) -> ToolReply {
        ToolReply(ok: true, code: nil, facts: facts, may: may, mustNot: mustNot, extra: extra)
    }

    public static func failure(_ code: ToolErrorCode, facts: [String: JSONValue], may: [ReplyMay] = [],
                               mustNot: [ReplyMustNot] = [], extra: [String: JSONValue] = [:]) -> ToolReply {
        ToolReply(ok: false, code: code, facts: facts, may: may, mustNot: mustNot, extra: extra)
    }

    /// F-09b §13 item 4 (T-031m): not done or not yet. `must_not` always carries `claim_started` and `claim_done`.
    public static func notDone(_ code: ToolErrorCode, facts: [String: JSONValue], may: [ReplyMay] = [],
                               mustNot: [ReplyMustNot] = [], extra: [String: JSONValue] = [:]) -> ToolReply {
        failure(code, facts: facts, may: may, mustNot: [.claimStarted, .claimDone] + mustNot, extra: extra)
    }

    /// F-09b §13 item 4 (T-031m): choosing. `facts` are what is on screen (`on_screen` count, the matching
    /// `names`); `may` `ask_pick`; nothing was picked or started.
    public static func choosing(_ code: ToolErrorCode, onScreen count: Int, names: [String] = [],
                                facts extra: [String: JSONValue] = [:], may: [ReplyMay] = [],
                                mustNot: [ReplyMustNot] = []) -> ToolReply {
        var facts = extra
        facts["on_screen"] = .int(Int64(count))
        if !names.isEmpty { facts["names"] = .array(names.map(JSONValue.string)) }
        return failure(code, facts: facts, may: [.askPick] + may, mustNot: [.claimStarted, .invent] + mustNot)
    }

    /// The `next` as the result is built: the `zh` reference wording of the Android contract. The agent sends it in the
    /// session pack's wording (`ResultLanguage`, rebuilt from `may`/`must_not`).
    public var next: String { Self.next(may: may, mustNot: mustNot, pack: .zh) }

    /// F-27 §6 (T-096c): `next` in `pack`, from results.json (`reply.*`, `may.*`, `mustNot.*`).
    public static func next(may: [ReplyMay], mustNot: [ReplyMustNot], pack: LanguagePack) -> String {
        // F-09b §13 item 6 (T-031o): a turn she must not answer gets no prefix asking her to say it.
        let reply = pack.reply
        var text = mustNot.contains(.speak) ? "" : reply.sayBriefly
        if !may.isEmpty { text += reply.may(glosses: may.map { $0.gloss(in: pack) }.joined(separator: reply.separator)) }
        if !mustNot.isEmpty {
            text += reply.mustNot(glosses: mustNot.map { $0.gloss(in: pack) }.joined(separator: reply.separator))
        }
        return text.trimmingCharacters(in: .whitespaces)
    }

    /// The payload the model reads: `facts`, `may`, `must_not` (raw values) and `next`; no `advice`.
    public var result: ToolResult {
        var data = extra
        data["facts"] = .object(facts)
        data["may"] = .array(may.map { .string($0.rawValue) })
        data["must_not"] = .array(mustNot.map { .string($0.rawValue) })
        data["next"] = .string(next)
        return ToolResult(ok: ok, code: code, data: data, advice: nil)
    }

    private static func unique<T: Hashable>(_ values: [T]) -> [T] {
        var seen = Set<T>()
        return values.filter { seen.insert($0).inserted }
    }
}
