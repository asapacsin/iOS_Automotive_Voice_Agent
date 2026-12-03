import Foundation
import NovaKit
import NovaPorts

/// What one `web_search` call did, for the log and the record (F-18 §17 items 7-8, §18 item 3, §19 item 6, §21
/// item 7). Queries, answers, hosts and names go to the local record only, never to `RuntimeLog` (I-8); the log
/// takes the numbers, reasons and yes/no fields. `code` is the cleaned provider error code.
public enum WebSearchOutcome: Sendable, Hashable {
    /// `query` is what she sent; `answer` and `sources` are what went back to her.
    case used(ms: Int, attempts: Int, query: String, answer: String, sources: [String])
    /// F-18 §47 item 6 (T-046zj): `cause` `search_quota` or `search_key` when the provider refused.
    case failed(reason: String, ms: Int, code: String? = nil, cause: String? = nil)
    /// Once per attempt (§19 item 6). `target` is `yyyy-MM-dd`.
    case date(query: String, target: String?, added: Bool, check: SearchDate.Check)
    /// Once per call (§21 item 7). `sent` is the query after item 3.
    case place(query: String, sent: String, added: Bool, hint: Bool)
    /// §25 item 7: not sent to Qwen; numbers only in the record.
    case blocked(reason: String)
}

/// F-18 §16 items 3, 6-7, §17 items 5, 7, §18 item 4, §19 items 1-5, §21 items 3-4 (T-046e..i): `web_search`
/// through the search model. The query she sent gets the destination's name for 目的地 (§21) and then the date
/// (§19). A result is ok only when the reply has text and at least one source, and for a future day, does not
/// name only other dates; otherwise one retry, then `LIVE_INFO_UNAVAILABLE`. Only HTTP 5xx, `no_sources` and
/// `wrong_date` retry. The whole call, retry included, is limited to `limit`. Cancellation (barge-in,
/// `toolCallCancellation`) cancels the request, reports `cancelled`, and the runner sends nothing.
public struct WebSearchExecutor: ToolExecutor {
    public static let tool = "web_search"
    public static let maxAnswer = 600
    public static let maxSources = 3
    public static let next = LanguagePack.zh.result.webSearchNext
    /// F-09b §21 item 1 (T-031zf): with `show_places` declared, every ok result asks her to show named places as cards.
    public static let placesNext = LanguagePack.zh.result.webSearchPlacesNext
    /// §19 item 5: a future day's answer says the date.
    public static let dateNext = LanguagePack.zh.result.webSearchDateNext
    static let advice = LanguagePack.zh.result.webSearchAdvice
    /// F-18 §32 item 4, §33 item 7: the budget refused the call (in the app only `quota`); one honest sentence, no
    /// retry, and no network wording: the network is fine.
    static let budgetAdvice = LanguagePack.zh.result.webSearchBudgetAdvice

    /// §21 item 4: what she is told when the place may have been misheard.
    public static func placeNext(_ destination: String) -> String {
        LanguagePack.zh.result.webSearchPlaceNext(destination: destination)
    }
    public static func placeAdvice(_ destination: String) -> String {
        LanguagePack.zh.result.webSearchPlaceAdvice(destination: destination)
    }

    private let service: any WebSearchService
    private let clock: any NovaClock
    private let limit: NovaDuration
    private let now: @Sendable () -> Date
    private let zone: @Sendable () -> TimeZone
    private let destination: @Sendable () -> String?
    private let driverWords: @Sendable (CallID) -> String?
    private let onOutcome: @Sendable (WebSearchOutcome) -> Void
    private let showPlaces: Bool

    /// `destination` is the current destination's name (§21 item 1), cleaned here. `driverWords` is the last final
    /// transcript before the call (§23 item 5), looked up by the call id.
    public init(service: any WebSearchService, clock: any NovaClock, limit: NovaDuration = .seconds(10),
                onOutcome: @escaping @Sendable (WebSearchOutcome) -> Void = { _ in },
                now: @escaping @Sendable () -> Date = { Date() }, zone: @escaping @Sendable () -> TimeZone = { .current },
                destination: @escaping @Sendable () -> String? = { nil },
                driverWords: @escaping @Sendable (CallID) -> String? = { _ in nil }, showPlaces: Bool = false) {
        self.showPlaces = showPlaces
        self.service = service
        self.driverWords = driverWords
        self.clock = clock
        self.limit = limit
        self.now = now
        self.zone = zone
        self.destination = destination
        self.onOutcome = onOutcome
    }

    private enum Attempted: Sendable {
        case ok(WebSearchReply, attempts: Int)
        case failed(String, code: String?, cause: String? = nil)
    }

    /// F-18 §47 item 4 (T-046zj): a search that cannot run says why, never that the information is not online.
    /// F-27 §6 (T-096c): results.json `result.webSearch.quotaNext`, `keyNext` (`zh` references; the executor uses its pack).
    public static let quotaNext = LanguagePack.zh.result.webSearchQuotaNext
    public static let keyNext = LanguagePack.zh.result.webSearchKeyNext

    /// §47 item 4: `LIVE_INFO_UNAVAILABLE` with the cause as a fact, no `advice`.
    static func refused(_ cause: String, pack: LanguagePack) -> ToolResult {
        let r = ToolReply.failure(.liveInfoUnavailable, facts: ["cause": .string(cause), "what": "web_search"],
                                  may: cause == "search_quota" ? [.tryLater] : [], mustNot: [.invent]).result
        var data = r.data
        data["next"] = .string(cause == "search_key" ? pack.result.webSearchKeyNext : pack.result.webSearchQuotaNext)
        return ToolResult(ok: false, code: r.code, data: data, advice: nil)
    }

    /// §47 item 4: Tavily 401 is the key; 432 and 433 the plan's limits.
    static func refusal(_ error: WebSearchError) -> String? {
        guard case .tavily(let status, _) = error else { return nil }
        switch status {
        case 401: return "search_key"
        case 432, 433: return "search_quota"
        default: return nil
        }
    }

    /// §17 item 5, §47 item 3: HTTP 5xx; Tavily 429, 434 and 5xx.
    static func retried(_ error: WebSearchError) -> Bool {
        switch error {
        case .http(let s, _): (500...599).contains(s)
        case .tavily(let s, _): s == 429 || s == 434 || (500...599).contains(s)
        default: false
        }
    }

    public func execute(_ call: ToolCall) async -> ToolResult {
        let query = call.arguments["query"]?.stringValue ?? ""
        // F-26 §5 item 4 (T-095b review): every text she says or follows in the app language.
        let l = call.language
        let advice = LanguagePack.of(l).result.webSearchAdvice
        let start = clock.now
        func elapsed() -> Int { Int((clock.now - start).milliseconds) }
        // §18 item 4: no path is silent.
        if Task.isCancelled {
            onOutcome(.failed(reason: "cancelled", ms: 0))
            return .failure(.liveInfoUnavailable, advice: advice)
        }
        // §25 item 7: the current time, date or weekday never goes to search.
        if CurrentTimeQuery.matches(query) {
            onOutcome(.blocked(reason: "current_time"))
            return .failure(.invalidArgument, advice: LanguagePack.of(l).result.currentTimeQueryAdvice)
        }
        // §26 item 9: a forecast within 10 days (F-18 §31 item 4) goes to query_live_info, not search.
        if WeatherForecastQuery.matches(query, now: now(), zone: zone()) {
            onOutcome(.blocked(reason: "weather"))
            return .failure(.invalidArgument, advice: LanguagePack.of(l).result.weatherQueryAdvice)
        }
        let place = SearchPlace.clean(destination())
        let substituted = SearchPlace.substitute(query, destination: place)
        let resolved = SearchDate.resolve(substituted.query, now: now(), zone: zone())
        let hint = SearchPlace.hint(resolved.query, destination: place)
        // §23 item 5: the driver's words are only content in the message; every decision above used her query.
        // §47 item 2: the query and the words go apart; the service builds its own request.
        let words = driverWords(call.id) ?? ""
        onOutcome(.place(query: query, sent: substituted.query, added: substituted.added, hint: hint))
        let service = service
        let deadline = start + limit
        let clock = clock
        let zone = zone()
        let report = onOutcome
        let attempted: Attempted? = await withTaskGroup(of: Attempted?.self) { group in
            group.addTask { await Self.attempt(query, words, resolved, zone: zone, service, report) }
            group.addTask {
                do { try await clock.sleep(until: deadline) } catch { return nil }
                return .failed("timeout", code: nil)
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        let ms = elapsed()
        if Task.isCancelled {
            onOutcome(.failed(reason: "cancelled", ms: ms))
            return .failure(.liveInfoUnavailable, advice: advice)
        }
        let failureAdvice = hint ? advice + place.map { LanguagePack.of(l).result.webSearchPlaceAdvice(destination: $0) }! : advice
        switch attempted {
        case .ok(let reply, let attempts)?:
            var hosts: [String] = []
            for s in reply.sources where !s.host.isEmpty && !hosts.contains(s.host) { hosts.append(s.host) }
            let answer = String(reply.answer.prefix(Self.maxAnswer))
            let sources = Array(hosts.prefix(Self.maxSources))
            onOutcome(.used(ms: ms, attempts: attempts, query: query, answer: answer, sources: sources))
            var next = resolved.future ? LanguagePack.of(l).result.webSearchDateNext : LanguagePack.of(l).result.webSearchNext
            var data: [String: JSONValue] = ["answer": .string(answer), "sources": .array(sources.map { .string($0) })]
            if resolved.future, let target = resolved.target { data["target_date"] = .string(target.short) }
            if hint, let place {
                next += LanguagePack.of(l).result.webSearchPlaceNext(destination: place)
                data["current_destination"] = .string(place)
            }
            // §21 item 1: code does not judge whether the answer names places; she does.
            if showPlaces { next += LanguagePack.of(l).result.webSearchPlacesNext }
            data["next"] = .string(next)
            return .success(data)
        case .failed(let reason, let code, let cause?)?:
            // §47 item 4: the provider refused (Tavily 401/432/433, the Qwen chain used up).
            onOutcome(.failed(reason: reason, ms: ms, code: code, cause: cause))
            return Self.refused(cause, pack: .of(l))
        case .failed(let reason, let code, _)? where reason.hasPrefix("budget_"):
            // §32 item 4: `reason=budget|repeat|quota`; the turn makes no further paid call (CallBudget).
            onOutcome(.failed(reason: reason, ms: ms, code: code))
            return .failure(.liveInfoUnavailable, advice: LanguagePack.of(l).result.webSearchBudgetAdvice,
                            data: ["reason": .string(String(reason.dropFirst("budget_".count)))])
        case .failed(let reason, let code, _)?:
            onOutcome(.failed(reason: reason, ms: ms, code: code))
            return .failure(.liveInfoUnavailable, advice: failureAdvice)
        case nil:
            onOutcome(.failed(reason: "timeout", ms: ms))
            return .failure(.liveInfoUnavailable, advice: failureAdvice)
        }
    }

    /// A reply searched only with text and at least one source (§17 item 5, enforced here, I-3, I-11). A search
    /// count or a forced setting alone is not evidence (§20 item 2).
    static func grounded(_ r: WebSearchReply) -> Bool {
        !r.answer.allSatisfy(\.isWhitespace) && !r.sources.isEmpty
    }

    private static func attempt(_ query: String, _ words: String, _ resolved: SearchDate.Resolved, zone: TimeZone,
                                _ service: any WebSearchService,
                                _ report: @Sendable (WebSearchOutcome) -> Void) async -> Attempted {
        var last: Attempted = .failed("no_sources", code: nil)
        let target = resolved.target?.iso
        for attempt in 1...2 {
            var check = SearchDate.Check.skipped
            defer { report(.date(query: query, target: target, added: resolved.added, check: check)) }
            do {
                let reply = try await service.search(resolved.query, words: words, attempt: attempt)
                if grounded(reply) {
                    check = SearchDate.check(reply.answer, resolved, zone: zone)
                    if check != .mismatch { return .ok(reply, attempts: attempt) }
                    last = .failed("wrong_date", code: nil)
                } else {
                    last = .failed("no_sources", code: nil)
                }
            } catch let error as WebSearchError {
                // §47 item 4: the Qwen chain used up is `search_quota` too.
                let cause: String? = if case .budget(.quota) = error { "search_quota" } else { refusal(error) }
                last = .failed(reason(error), code: code(error), cause: cause)
                // Only HTTP 5xx (and Tavily 429/434) retries; 4xx, API codes, no key, timeout and network send one request.
                guard retried(error) else { return last }
            } catch {
                return .failed(Task.isCancelled ? "cancelled" : "network", code: nil)
            }
            if Task.isCancelled { return .failed("cancelled", code: nil) }
        }
        return last
    }

    /// §23 item 5 (moved to `WebSearchMessage`, F-18 §47 item 2).
    public static let maxDriverWords = WebSearchMessage.maxDriverWords
    public static func userMessage(query: String, words: String?) -> String { WebSearchMessage.user(query: query, words: words) }

    static func reason(_ error: WebSearchError) -> String {
        switch error {
        case .timeout: "timeout"
        case .network: "network"
        case .notConfigured: "no_key"
        case .budget(let r): "budget_\(r.rawValue)"
        case .http(let status, _), .tavily(let status, _): "http_\(status)"
        case .api(let code): "api_\(clean(code) ?? "unknown")"
        }
    }

    static func code(_ error: WebSearchError) -> String? {
        switch error {
        case .http(_, let code?), .tavily(_, let code?), .api(let code): clean(code)
        default: nil
        }
    }

    /// §17 item 7: only `[A-Za-z0-9._-]`, at most 64 characters; nil when nothing is left.
    public static func clean(_ code: String) -> String? {
        let kept = code.unicodeScalars.filter {
            ("A"..."Z").contains($0) || ("a"..."z").contains($0) || ("0"..."9").contains($0) || ".-_".unicodeScalars.contains($0)
        }
        let out = String(String.UnicodeScalarView(kept.prefix(64)))
        return out.isEmpty ? nil : out
    }
}

/// A tool this session does not declare (e.g. `web_search` with the setting off): `UNKNOWN_TOOL`, nothing runs.
public struct UndeclaredToolExecutor: ToolExecutor {
    public init() {}
    public func execute(_ call: ToolCall) async -> ToolResult { ToolDispatcher.failure(.unknownTool) }
}
