import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Synchronization
import NovaKit
import NovaPorts

/// F-18 §17 items 3-4 (T-046e): the only `WebSearchService`. One request to the `live` route (`QwenRoute`) on Alibaba Cloud
/// Model Studio (Beijing since F-18 §40; since §41 the Responses API with the `web_search` tool, not streamed), using its own Keychain key in the `Authorization` header
/// only. The FreshPrompt system text and date turn carry the phone's date and time zone (§24) and are never sent to the voice model.
public struct QwenWebSearchClient: WebSearchService {
    /// F-15b §50 item 9 (T-040v): the model and options come from the `live` route of `QwenRoute`.
    public static let route = QwenRoute.live
    public static var model: String { route.model }
    public static var endpoint: String { QwenRoute.responsesEndpoint }

    public typealias Send = @Sendable (URLRequest) async throws -> (status: Int, body: Data)

    /// §20 item 1, §22 item 1: each search option is one constant. `turbo` searches every time; `agent` let the model skip it.
    public static var searchStrategy: String { route.search?.strategy ?? "" }
    public static var enableSource: Bool { route.search?.enableSource ?? false }
    public static var forcedSearch: Bool { route.search?.forced ?? false }

    private let key: @Sendable () -> String?
    private let send: Send
    /// §18 item 7: nil with the record off, so no exchange is built.
    private let onExchange: (@Sendable (WebSearchExchange) -> Void)?
    private let now: @Sendable () -> Date
    private let zone: @Sendable () -> TimeZone
    private let fallback: QwenFallback
    /// F-27 §4 item 2 (T-096i): the run's pack; the system text and date turn are its `prompt.qwen_search_*`.
    private let pack: LanguagePack

    public init(pack: LanguagePack, key: @escaping @Sendable () -> String?, send: @escaping Send = QwenWebSearchClient.urlSession,
                now: @escaping @Sendable () -> Date = { Date() }, zone: @escaping @Sendable () -> TimeZone = { .current },
                onExchange: (@Sendable (WebSearchExchange) -> Void)? = nil, fallback: QwenFallback = .shared) {
        self.pack = pack
        self.key = key
        self.fallback = fallback
        self.onExchange = onExchange
        self.send = send
        self.now = now
        self.zone = zone
    }

    /// The whole body is read before parsing (§17 item 3); she only gets the finished answer.
    public static let urlSession: Send = { request in
        let (data, response) = try await URLSession.shared.data(for: request)
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    }

    /// F-18 §24 item 2 (T-046m): `November 05, 2026` from the phone's date in its zone (`en_US_POSIX`, Gregorian).
    public static func englishDate(now: Date, zone: TimeZone) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = zone
        f.dateFormat = "MMMM dd, yyyy"
        return f.string(from: now)
    }

    /// F-18 §24 items 2-3: copied from FreshPrompt (github.com/freshllms/freshqa, freshprompt.ipynb) with nothing
    /// added; only the date and zone are filled in. No refusal, exact-day, language or length rule (owner rule
    /// 2026-11-05: the search prompt is never our own wording). The text is the pack's `prompt.qwen_search_system`
    /// (prompts/qwen-search-system.txt, F-27 §4 item 2, T-096i).
    public static func instruction(now: Date, zone: TimeZone, pack: LanguagePack) -> String {
        pack.prompt.qwenSearchSystem(date: englishDate(now: now, zone: zone))
    }

    /// The FreshPrompt date turn: user `What's today's date?`, assistant `Today is {date} in {zone}.`
    /// (prompts/qwen-search-date-question.txt and qwen-search-date-answer.txt).
    public static func dateQuestion(_ pack: LanguagePack) -> String { pack.prompt.qwenSearchDateQuestion }
    public static func dateAnswer(now: Date, zone: TimeZone, pack: LanguagePack) -> String {
        pack.prompt.qwenSearchDateAnswer(date: englishDate(now: now, zone: zone), zone: zone.identifier)
    }

    /// F-18 §41 item 2: the same four messages as before, sent to the Responses API with the `web_search` tool.
    public func request(_ query: String, key: String, route: QwenRoute = Self.route) -> URLRequest {
        let date = now()
        let zone = zone()
        return route.responsesRequest([
            ("system", Self.instruction(now: date, zone: zone, pack: pack)),
            ("user", Self.dateQuestion(pack)),
            ("assistant", Self.dateAnswer(now: date, zone: zone, pack: pack)),
            ("user", query),
        ], key: key)
    }

    /// F-18 §47 item 2 (T-046zj): the §23 item 5 message is built here from the query and the driver's words, so the
    /// request body is the same as before.
    public func search(_ raw: String, words: String?, attempt: Int) async throws -> WebSearchReply {
        let query = WebSearchMessage.qwen(query: raw, words: words)
        guard let key = key(), !key.isEmpty else { throw WebSearchError.notConfigured }
        // The body of the last request sent (the backup's after a §50 item 10 switch).
        let sentBody = Mutex(request(query, key: key).httpBody)
        let started = ContinuousClock.now
        func ms() -> Int {
            let d = ContinuousClock.now - started
            return Int(d.components.seconds * 1000 + d.components.attoseconds / 1_000_000_000_000_000)
        }
        // §18 items 1-2: the exact body sent, never the headers (the key is only there).
        func exchange(status: Int?, body: Data?, error: String?, urlError: Int?) {
            guard let onExchange else { return }
            let sent = String(decoding: sentBody.withLock { $0 } ?? Data(), as: UTF8.self)
            let counts = body.map(Self.counts) ?? Counts()
            onExchange(WebSearchExchange(attempt: attempt, requestBody: sent, status: status, ms: ms(),
                                         bytes: body?.count ?? 0, responseBody: body.map { String(decoding: $0, as: UTF8.self) },
                                         error: error, urlError: urlError, chunks: counts.chunks,
                                         answerChars: counts.answerChars, sources: counts.sources,
                                         searchCount: counts.searchCount))
        }
        let status: Int
        let body: Data
        do {
            // §50 item 10 (T-040x): a 429 or a quota 403 switches once to the route's backup model, same body except `model`.
            (status, body) = try await fallback.run(Self.route, request: query,
                                                    // specs/model-routing.md §3 row 6, §6 item 4 (T-046zl): an answer with neither text nor
                                                    // sources is unreadable, so the next model gets the same request.
                                                    // Checked by this same parser for every model of the chain.
                                                    acceptable: { _, body in Self.usable(body) }) { route, timeout in
                var req = request(query, key: key, route: route)
                req.limit(timeout)
                let body = req.httpBody
                sentBody.withLock { $0 = body }
                let r = try await send(req)
                // §18 item 1: one exchange per request (two after a switch).
                exchange(status: r.status, body: r.body, error: nil, urlError: nil)
                return r
            }
        } catch let refused as BudgetRefused {
            throw WebSearchError.budget(refused.reason)  // F-18 §32: nothing was sent
        } catch let routing as ModelRoutingFailure {
            // §5 item 2: the list gave this call nothing to try. The record says which row of §3 it was, and she hears
            // that reason instead of a network she would blame (§5 item 1). A chain that was too slow is still the
            // timeout F-15b row 5 records; a chain that is used up is the provider's refusal (`search_quota`).
            switch routing {
            case .unavailable(.tooSlow):
                exchange(status: nil, body: nil, error: "timeout", urlError: URLError.Code.timedOut.rawValue)
                throw WebSearchError.timeout
            case .unavailable(.quota):
                exchange(status: nil, body: nil, error: "routing", urlError: nil)
                throw WebSearchError.budget(.quota)
            case .unreadable:
                // §3 row 6: every model of the chain answered something she cannot read. Not a 5xx: F-18 §47 item 3
                // retries a 5xx, which would ask the whole chain again for a reply that does not change.
                exchange(status: nil, body: nil, error: "unreadable", urlError: nil)
                throw WebSearchError.api("unreadable")
            default:
                exchange(status: nil, body: nil, error: "routing", urlError: nil)
                throw WebSearchError.http(503, code: routing.record)
            }
        } catch {
            let urlError = (error as? URLError)?.code.rawValue
            if Task.isCancelled || (error as? URLError)?.code == .cancelled || error is CancellationError {
                exchange(status: nil, body: nil, error: "cancelled", urlError: urlError)
                throw WebSearchError.timeout
            }
            if (error as? URLError)?.code == .timedOut {
                exchange(status: nil, body: nil, error: "timeout", urlError: urlError)
                throw WebSearchError.timeout
            }
            exchange(status: nil, body: nil, error: "network", urlError: urlError)
            throw WebSearchError.network
        }
        guard status == 200 else { throw WebSearchError.http(status, code: Self.errorCode(body)) }
        let parsed = Self.parse(body)
        if let code = parsed.code { throw WebSearchError.api(code) }
        return parsed.reply
    }

    /// specs/model-routing.md §3 row 6, §6 item 4 (T-046zl): is a 200 body one she can answer from — usable text, or sources to read.
    /// The same check for every model of the chain; an unreadable answer moves the same request on, it never removes
    /// the model (§3 row 6).
    public static func usable(_ body: Data) -> Bool {
        let reply = parse(body).reply
        return !reply.answer.isEmpty || !reply.sources.isEmpty
    }

    struct Counts {
        var chunks = 0
        var answerChars = 0
        var sources = 0
        var searchCount: Int?
    }

    /// §18 item 5: from the same parser the executor's reply comes from, over the whole body.
    static func counts(_ data: Data) -> Counts {
        let objects = objects(data)
        let reply = parse(data).reply
        var count: Int?
        for o in objects {
            if case .int(let n)? = o["usage"]?["plugins"]?["search"]?["count"] { count = Int(n) }
        }
        // §41 item 5: on the Responses API, the number of `web_search_call` items.
        if let r = responses(data) { count = r.searches }
        return Counts(chunks: objects.count, answerChars: reply.answer.count, sources: reply.sources.count, searchCount: count)
    }

    /// The JSON objects in a body: each `data:` line of a stream, or the whole body when it is one JSON object.
    /// Lines that are not JSON are ignored.
    static func objects(_ data: Data) -> [JSONValue] {
        let text = String(decoding: data, as: UTF8.self)
        var out: [JSONValue] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if let v = try? JSONDecoder().decode(JSONValue.self, from: Data(payload.utf8)), case .object = v { out.append(v) }
        }
        if out.isEmpty, let v = try? JSONDecoder().decode(JSONValue.self, from: data), case .object = v { out.append(v) }
        return out
    }

    /// The first non-empty error `code` in a body (a non-200 reply or an error chunk). `message` is never read.
    static func errorCode(_ data: Data) -> String? {
        for o in objects(data) {
            if let code = o["code"]?.stringValue, !code.isEmpty { return code }
            // The compatible-mode (Responses) error shape: `{"error": {"code", "message"}}`.
            if let code = o["error"]?["code"]?.stringValue, !code.isEmpty { return code }
        }
        return nil
    }

    /// §17 item 4: the answer joins `output.choices[0].message.content` from every chunk (a string or a list of
    /// `{"text": ...}`), leaving out `reasoning_content`; sources are the last non-empty
    /// `output.search_info.search_results`. Anything missing comes back empty; the executor decides.
    public static func parse(_ data: Data) -> (reply: WebSearchReply, code: String?) {
        // F-18 §41 item 3: a Responses API body; sources have no title or site.
        if let r = responses(data) {
            let sources = r.sources.map { _ in WebSearchSource(title: "", host: "") }
            return (WebSearchReply(answer: r.answer, sources: sources), errorCode(data))
        }
        var answer = ""
        var results: [JSONValue] = []
        let objects = objects(data)
        for o in objects {
            let output = o["output"]
            if case .array(let choices)? = output?["choices"], let first = choices.first {
                switch first["message"]?["content"] {
                case .string(let s)?: answer += s
                case .array(let parts)?: for p in parts { answer += p["text"]?.stringValue ?? "" }
                default: break
                }
            }
            if case .array(let r)? = output?["search_info"]?["search_results"], !r.isEmpty { results = r }
        }
        let code = objects.lazy.compactMap { $0["code"]?.stringValue }.first { !$0.isEmpty }
        let sources = results.map { r in
            WebSearchSource(title: r["title"]?.stringValue ?? "",
                            host: r["url"]?.stringValue.flatMap { URL(string: $0)?.host } ?? "")
        }
        return (WebSearchReply(answer: answer.trimmingCharacters(in: .whitespacesAndNewlines), sources: sources), code)
    }

    /// F-18 §41 item 3: one Responses API reply read. Answer = the `output_text` parts of the `message` items, joined;
    /// sources = every `web_search_call` item's `action.sources[].url` in order, duplicates dropped; tokens =
    /// `usage.total_tokens`; searches = the number of `web_search_call` items.
    public struct ResponsesReply: Sendable, Hashable {
        public let answer: String
        public let sources: [String]
        public let tokens: Int?
        public let searches: Int
    }

    /// nil when the body is not a Responses API object (no `output` array).
    public static func responses(_ data: Data) -> ResponsesReply? {
        guard let o = objects(data).last, case .array(let items)? = o["output"] else { return nil }
        var answer = ""
        var urls: [String] = []
        var seen = Set<String>()
        var searches = 0
        for item in items {
            switch item["type"]?.stringValue {
            case "message":
                if case .array(let parts)? = item["content"] {
                    for p in parts where p["type"]?.stringValue == "output_text" { answer += p["text"]?.stringValue ?? "" }
                }
            case "web_search_call":
                searches += 1
                if case .array(let sources)? = item["action"]?["sources"] {
                    for src in sources {
                        guard let url = src["url"]?.stringValue, !url.isEmpty, seen.insert(url).inserted else { continue }
                        urls.append(url)
                    }
                }
            default: break
            }
        }
        var tokens: Int?
        if case .int(let t)? = o["usage"]?["total_tokens"] { tokens = Int(t) }
        return ResponsesReply(answer: answer.trimmingCharacters(in: .whitespacesAndNewlines), sources: urls, tokens: tokens,
                              searches: searches)
    }
}
