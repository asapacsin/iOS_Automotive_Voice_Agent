import Foundation
import NovaKit
import NovaPorts
import NovaTools

/// F-09b §14E items 2–3 (T-031t): the places the stage E lookups found, by the `place_id` handed to her. An offer's
/// `navigate_to {place_id}` starts guidance to exactly that place (no new search).
public actor OfferPlaces {
    private var places: [String: Place] = [:]
    private var next = 0

    public init() {}

    /// Keeps `place` and returns its id (`<prefix><n>`, unique for the conversation).
    public func add(_ place: Place, prefix: String) -> String {
        next += 1
        let id = "\(prefix)\(next)"
        places[id] = place
        return id
    }

    public func place(_ id: String) -> Place? { places[id] }
}

/// F-09b §14E item 1: what a picked option does, run by code.
public enum OfferAction: Sendable, Hashable {
    case navigate(placeID: String)
    case planTrip(place: String, days: Int?)
    case none

    /// The `action` argument of one option; nil when it is not one of the three.
    public init?(_ value: JSONValue?) {
        guard let value, let type = value["type"]?.stringValue else { return nil }
        switch type {
        case "navigate_to":
            guard let id = value["place_id"]?.stringValue, !id.isEmpty else { return nil }
            self = .navigate(placeID: id)
        case "plan_trip":
            guard let place = value["place"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !place.isEmpty,
                  let days = value["days"]?.intValue else { return nil }
            self = .planTrip(place: place, days: Int(days))
        case "none": self = .none
        default: return nil
        }
    }

    /// The action's type as the model wrote it (codes only).
    public var type: String {
        switch self {
        case .navigate: "navigate_to"
        case .planTrip: "plan_trip"
        case .none: "none"
        }
    }
}

/// One option card.
public struct OfferOption: Sendable, Hashable {
    public let label: String
    public let reason: String
    public let action: OfferAction

    public init(label: String, reason: String, action: OfferAction) {
        self.label = label
        self.reason = reason
        self.action = action
    }
}

/// F-09b §14E item 1: the driver's next turn read against an open offer.
public enum OfferMatch: Sendable, Hashable {
    /// The option at this index (0-based).
    case option(Int)
    case declined
    /// Not an answer to the offer: the turn goes to her and the offer stays open.
    case noMatch
}

/// F-09b §14E item 1: the fixed pick-word list (pack `offer.pick*`, the run's pack and the packs it also understands).
/// It reads only the answer to an open offer, as `choose_navigation_option` reads 「第N个」; it never judges what she
/// should do (§7's withdrawn lists did).
public enum OfferMatcher {
    public static func match(_ words: String, labels: [String], pack: LanguagePack) -> OfferMatch {
        let text = normalize(words)
        guard !text.isEmpty, !labels.isEmpty else { return .noMatch }
        let core = stripParticles(text, pack: pack)
        func list(_ l: (LanguagePack) -> [String]) -> Set<String> { Set(pack.understood(l).map(normalize)) }
        if list({ $0.offer.pickDecline }).contains(core) { return .declined }
        // 「第N个」: the ordinal is the whole pick (fillers such as 个, 那个, 就 aside); 「第一天去哪」 is no pick.
        let bare = stripFillers(core, pack: pack)
        let ordinals = LanguagePack.numbered(pack.understood { $0.offer.pickOrdinals }).map { (normalize($0.word), $0.value) }
        if let hit = ordinals.first(where: { !$0.0.isEmpty && $0.0 == bare }) {
            return (1...labels.count).contains(hit.1) ? .option(hit.1 - 1) : .noMatch
        }
        if let i = labelMatch(bare, labels: labels, pack: pack) { return .option(i) }
        if list({ $0.offer.pickAny }).contains(core) { return .option(0) }
        if labels.count == 1, list({ $0.offer.pickYes }).contains(core) { return .option(0) }
        return .noMatch
    }

    /// Letters, digits and Chinese characters only, lowercased.
    static func normalize(_ s: String) -> String {
        String(String.UnicodeScalarView(s.lowercased().unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0)
        }))
    }

    static func stripParticles(_ text: String, pack: LanguagePack) -> String {
        strip(text, words: pack.understood { $0.offer.pickParticles }, fromStart: false)
    }

    /// The pick's fillers (pack `offer.pickFillers`: 就, 选, 那个, 个…) removed from both ends, after the particles.
    static func stripFillers(_ text: String, pack: LanguagePack) -> String {
        strip(stripParticles(text, pack: pack), words: pack.understood { $0.offer.pickFillers }, fromStart: true)
    }

    private static func strip(_ text: String, words: [String], fromStart: Bool) -> String {
        let list = words.map(normalize).filter { !$0.isEmpty }.sorted { $0.count > $1.count }
        var out = text
        var changed = true
        while changed {
            changed = false
            for w in list where out.count > w.count {
                if out.hasSuffix(w) {
                    out.removeLast(w.count)
                    changed = true
                } else if fromStart, out.hasPrefix(w) {
                    out.removeFirst(w.count)
                    changed = true
                }
            }
        }
        return out
    }

    /// A label as the whole pick (fillers aside): the whole label (「清远那个」), or a distinctive part of it, at least
    /// 2 Chinese characters or 4 letters, that no other label has (「古龙峡」 for 清远古龙峡). Two shared characters inside a
    /// longer turn (「有没有温泉」) are no pick. One option only.
    static func labelMatch(_ bare: String, labels: [String], pack: LanguagePack) -> Int? {
        let ls = labels.map(normalize)
        guard !bare.isEmpty else { return nil }
        var hits: [Int] = []
        for (i, l) in ls.enumerated() where !l.isEmpty {
            if bare == l { return i }
            // The whole label with only fillers around it.
            if let r = bare.range(of: l) {
                var rest = bare
                rest.removeSubrange(r)
                let left = rest.isEmpty ? "" : stripFillers(rest, pack: pack)
                if left.isEmpty || Set(pack.understood { $0.offer.pickFillers }.map(normalize)).contains(left) {
                    hits.append(i)
                    continue
                }
            }
            let han = bare.contains { HanOut.containsHan(String($0)) }
            if bare.count >= (han ? 2 : 4), l.contains(bare),
               !ls.enumerated().contains(where: { $0.offset != i && $0.element.contains(bare) }) {
                hits.append(i)
            }
        }
        return hits.count == 1 ? hits[0] : nil
    }
}

/// F-09b §14E item 1 (T-031t): the one open offer. `offer_choices` opens it (cards on screen for
/// `OfferTuning.offerOpenSeconds`); the driver's next turn is read against it before it reaches her; a pick (voice or
/// tap) runs the option's action in code; every outcome goes to her as §13 facts (`onOutcome`, sent as a note).
/// While it is open, a direct `navigate_to` or `plan_trip` is refused (`OFFER_OPEN`). Log lines carry no place names
/// (I-8): `offer opened n=`, `offer picked index= by=`, `offer declined round=`, `offer timeout`, `offer refused tool=`.
public actor OfferBoard {
    public enum By: String, Sendable { case voice, tap }

    /// What the board did with a driver turn.
    public enum Turn: Sendable, Hashable {
        /// No offer is open.
        case notOpen
        /// The turn is no answer; it goes to her and the offer stays open.
        case noMatch
        /// The turn picked or declined; the result is also sent through `onOutcome`.
        case answered(ToolResult)
        /// The offer had run out before the turn; the turn goes to her.
        case expired(ToolResult)
    }

    struct Open {
        let id: Int
        let options: [OfferOption]
        let openedAt: NovaInstant
        let language: AppLanguage
    }

    /// The tools refused while an offer is open.
    public static let heldTools: Set<String> = ["navigate_to", "plan_trip"]
    /// Three declined rounds in a row: she may ask what kind, and must not offer again.
    public static let declinedLimit = 3

    private var open: Open?
    private var nextID = 0
    private var declinedRounds = 0
    private var timer: Task<Void, Never>?
    private let clock: any NovaClock
    private let tuning: OfferTuning
    private let places: OfferPlaces
    private let navigate: @Sendable (Place) async -> ToolResult
    private let planTrip: @Sendable (ToolCall) async -> ToolResult
    private let show: @Sendable ([OfferOption]) async -> Void
    private let onOutcome: @Sendable (ToolResult) -> Void
    private let onLine: @Sendable (String) -> Void

    /// `navigate`: starts guidance to a place (the App's `tripNext`). `planTrip`: runs a `plan_trip` call on the
    /// planner. `show`: puts the cards on screen (an empty list removes them). `onOutcome`: a pick, decline or timeout
    /// for her (the App sends `note(_:pack:)`).
    public init(clock: any NovaClock, tuning: OfferTuning = OfferTuning(), places: OfferPlaces,
                navigate: @escaping @Sendable (Place) async -> ToolResult,
                planTrip: @escaping @Sendable (ToolCall) async -> ToolResult,
                show: @escaping @Sendable ([OfferOption]) async -> Void = { _ in },
                onOutcome: @escaping @Sendable (ToolResult) -> Void = { _ in },
                onLine: @escaping @Sendable (String) -> Void = { _ in }) {
        self.clock = clock
        self.tuning = tuning
        self.places = places
        self.navigate = navigate
        self.planTrip = planTrip
        self.show = show
        self.onOutcome = onOutcome
        self.onLine = onLine
    }

    public var isOpen: Bool { open != nil }
    public var options: [OfferOption] { open?.options ?? [] }

    /// The note that carries an outcome to her (pack `note.offerResult`, the result's wire form).
    public static func note(_ result: ToolResult, pack: LanguagePack) -> String {
        let wire = result.wireObject(tool: OfferChoicesTool.tool)
        let json = (try? JSONValue.canonicalEncoder().encode(wire)).map { String(decoding: $0, as: UTF8.self) } ?? ""
        return pack.note.offerResult(payload: json)
    }

    // MARK: offer_choices

    /// The `offer_choices` call: checks each `place_id`, shows the cards and opens the offer (replacing an open one).
    public func offer(_ call: ToolCall) async -> ToolResult {
        guard case .array(let items)? = call.arguments["options"] else { return ToolDispatcher.failure(.invalidFields) }
        var options: [OfferOption] = []
        for item in items {
            guard let label = item["label"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty,
                  let action = OfferAction(item["action"]) else { return ToolDispatcher.failure(.invalidFields) }
            if case .navigate(let id) = action, await places.place(id) == nil {
                return ToolReply.notDone(.invalidFieldValue, facts: ["place_id": .string(id), "known": false],
                                         may: [.suggestDestinations], mustNot: [.invent]).result
            }
            options.append(OfferOption(label: label, reason: item["reason"]?.stringValue ?? "", action: action))
        }
        guard !options.isEmpty else { return ToolDispatcher.failure(.invalidFields) }
        timer?.cancel()
        nextID += 1
        let id = nextID
        open = Open(id: id, options: options, openedAt: clock.now, language: call.language)
        onLine("offer opened n=\(options.count)")
        await show(options)
        let deadline = clock.now + .seconds(tuning.offerOpenSeconds)
        let clock = self.clock
        timer = Task { [weak self] in
            do { try await clock.sleep(until: deadline) } catch { return }
            await self?.expire(id: id)
        }
        return ToolReply.success(facts: ["offer": "open", "options": .int(Int64(options.count)),
                                         "open_seconds": .int(tuning.offerOpenSeconds)],
                                 may: [.waitForPick], mustNot: [.claimStarted]).result
    }

    // MARK: The driver's answer

    /// The driver's final words, read before they reach her.
    public func driverTurn(_ words: String) async -> Turn {
        guard let current = open else { return .notOpen }
        if let expired = expireIfDue() { return .expired(expired) }
        let pack = LanguagePack.of(current.language)
        switch OfferMatcher.match(words, labels: current.options.map(\.label), pack: pack) {
        case .option(let i): return .answered(await pick(i, by: .voice))
        case .declined: return .answered(decline())
        case .noMatch: return .noMatch
        }
    }

    /// A tap on card `index` (0-based): the same pick as saying it (I-6). nil when no offer is open or no such card.
    public func tap(_ index: Int) async -> ToolResult? {
        guard let current = open, current.options.indices.contains(index) else { return nil }
        if expireIfDue() != nil { return nil }
        return await pick(index, by: .tap)
    }

    /// The timeout, when the offer has been open for `offerOpenSeconds`; nil otherwise.
    @discardableResult
    public func expireIfDue() -> ToolResult? {
        guard let current = open, clock.now - current.openedAt >= .seconds(tuning.offerOpenSeconds) else { return nil }
        return expire(id: current.id)
    }

    /// While an offer is open: the refusal of a direct `navigate_to` or `plan_trip`; nil otherwise.
    public func refusal(_ call: ToolCall) -> ToolResult? {
        guard Self.heldTools.contains(call.name), let current = open,
              clock.now - current.openedAt < .seconds(tuning.offerOpenSeconds) else { return nil }
        onLine("offer refused tool=\(call.name)")
        return ToolFailureAdvice.reply(.offerOpen, facts: ["offer_open": true, "options": .int(Int64(current.options.count))])
    }

    @discardableResult
    private func expire(id: Int) -> ToolResult? {
        guard let current = open, current.id == id else { return nil }
        close()
        declinedRounds = 0
        onLine("offer timeout")
        let result = ToolReply.success(facts: ["offer": "timeout"], mustNot: [.claimStarted]).result
        Task { [show] in await show([]) }
        onOutcome(result)
        return result
    }

    private func close() {
        open = nil
        timer?.cancel()
        timer = nil
    }

    private func decline() -> ToolResult {
        close()
        declinedRounds += 1
        let round = declinedRounds
        onLine("offer declined round=\(round)")
        let limit = round >= Self.declinedLimit
        let result = ToolReply.success(facts: ["offer": "declined", "round": .int(Int64(round))],
                                       may: limit ? [.askWhatKind] : [],
                                       mustNot: limit ? [.offerAgain, .claimStarted] : [.claimStarted]).result
        Task { [show] in await show([]) }
        onOutcome(result)
        return result
    }

    private func pick(_ index: Int, by: By) async -> ToolResult {
        guard let current = open else { return ToolDispatcher.failure(.noOptions) }
        let option = current.options[index]
        close()
        declinedRounds = 0
        onLine("offer picked index=\(index + 1) by=\(by.rawValue)")
        await show([])
        let actionResult: ToolResult?
        switch option.action {
        case .navigate(let id):
            if let place = await places.place(id) {
                actionResult = await navigate(place)
            } else {
                actionResult = ToolDispatcher.failure(.notFound)
            }
        case .planTrip(let place, let days):
            actionResult = await planTrip(Self.planTripCall(place: place, days: days, label: option.label,
                                                            language: current.language))
        case .none:
            actionResult = nil
        }
        var facts: [String: JSONValue] = ["offer": "picked", "index": .int(Int64(index + 1)), "label": .string(option.label),
                                          "by": .string(by.rawValue), "action": .string(option.action.type)]
        if let actionResult { facts["action_result"] = actionResult.wireObject(tool: option.action.type) }
        let done = actionResult?.ok ?? true
        let result = ToolReply.success(facts: facts, mustNot: done ? [] : [.claimStarted, .claimDone]).result
        onOutcome(result)
        return result
    }

    /// The `plan_trip` call a picked `plan_trip {place, days}` runs: a new plan with the place the driver picked.
    static func planTripCall(place: String, days: Int?, label: String, language: AppLanguage) -> ToolCall {
        let notSaid = LanguagePack.of(language).trip.notSaid.first ?? ""
        let asked: JSONValue = ["text": .string(label), "must": [.string(place)], "days": .int(Int64(days ?? 0)),
                                "city": .string(notSaid), "when": .string(notSaid), "events": []]
        return ToolCall(id: CallID("offer-plan")!, name: "plan_trip", arguments: ["asked": asked], language: language)
    }
}

/// F-09b §14E item 1: the `offer_choices` tool.
public struct OfferChoicesTool: ToolExecutor {
    public static let tool = "offer_choices"
    private let board: OfferBoard

    public init(board: OfferBoard) { self.board = board }

    public func execute(_ call: ToolCall) async -> ToolResult { await board.offer(call) }
}

/// F-09b §14E item 1 check: while an offer is open, `navigate_to` and `plan_trip` are refused with `OFFER_OPEN`; the
/// action runs only through the pick.
public struct OfferHeldExecutor: ToolExecutor {
    private let inner: any ToolExecutor
    private let board: OfferBoard

    public init(_ inner: any ToolExecutor, board: OfferBoard) {
        self.inner = inner
        self.board = board
    }

    public func execute(_ call: ToolCall) async -> ToolResult {
        if let refused = await board.refusal(call) { return refused }
        return await inner.execute(call)
    }
}
