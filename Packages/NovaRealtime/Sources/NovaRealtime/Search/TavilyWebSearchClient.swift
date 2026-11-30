import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import NovaKit
import NovaPorts

/// F-18 §47 items 1-3, 6 (T-046zj): her `web_search` and the trip card introduction through the Tavily Search API.
/// `POST https://api.tavily.com/search`, `Authorization: Bearer <Tavily key>` (never logged), body `{query,
/// max_results 5, search_depth basic, include_answer advanced}`: the query only; the driver's words and the §23
/// FreshPrompt text are never sent. Answer = `answer`; sources = `results[]` in order (title, host of `url`).
/// A reply that is not 200 is `WebSearchError.tavily(status)`: the executor retries 429, 434 and 5xx and turns 401,
/// 432 and 433 into a refused search (item 4).
public struct TavilyWebSearchClient: WebSearchService {
    public static let endpoint = TavilyRoute.searchEndpoint
    public static let maxResults = 5
    public static let searchDepth = "basic"
    public static let includeAnswer = "advanced"

    public typealias Send = @Sendable (URLRequest) async throws -> (status: Int, body: Data)

    private let key: @Sendable () -> String?
    private let send: Send
    private let onExchange: (@Sendable (WebSearchExchange) -> Void)?

    public init(key: @escaping @Sendable () -> String?, send: @escaping Send = QwenWebSearchClient.urlSession,
                onExchange: (@Sendable (WebSearchExchange) -> Void)? = nil) {
        self.key = key
        self.send = send
        self.onExchange = onExchange
    }

    /// Item 2's body, keys in a fixed order (the record keeps it whole).
    public static func body(_ query: String) -> Data {
        let value: JSONValue = ["query": .string(query), "max_results": .int(Int64(maxResults)),
                                "search_depth": .string(searchDepth), "include_answer": .string(includeAnswer)]
        return (try? JSONValue.canonicalEncoder().encode(value)) ?? Data()
    }

    public static func request(_ query: String, key: String) -> URLRequest {
        var request = URLRequest(url: URL(string: endpoint)!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.httpBody = body(query)
        return request
    }

    /// Item 2: `words` are never sent.
    public func search(_ query: String, words: String?, attempt: Int) async throws -> WebSearchReply {
        guard let key = key(), !key.isEmpty else { throw WebSearchError.notConfigured }
        let request = Self.request(query, key: key)
        let sent = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
        let started = ContinuousClock.now
        func ms() -> Int { Int((ContinuousClock.now - started).components.seconds * 1000
                               + (ContinuousClock.now - started).components.attoseconds / 1_000_000_000_000_000) }
        func exchange(status: Int?, body: Data?, error: String?, urlError: Int?) {
            guard let onExchange else { return }
            let reply = body.map(Self.parse)
            var x = WebSearchExchange(attempt: attempt, requestBody: sent, status: status, ms: ms(), bytes: body?.count ?? 0,
                                      responseBody: body.map { String(decoding: $0, as: UTF8.self) }, error: error,
                                      urlError: urlError, chunks: body == nil ? 0 : 1, answerChars: reply?.answer.count ?? 0,
                                      sources: reply?.sources.count ?? 0)
            x.provider = "tavily"
            onExchange(x)
        }
        let status: Int, body: Data
        do {
            (status, body) = try await send(request)
        } catch {
            let urlError = (error as? URLError)?.code.rawValue
            if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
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
        exchange(status: status, body: body, error: nil, urlError: nil)
        guard status == 200 else { throw WebSearchError.tavily(status, code: nil) }
        return Self.parse(body)
    }

    /// Item 3: `answer`, and each of `results[]` as its title and the host of its `url`.
    public static func parse(_ data: Data) -> WebSearchReply {
        guard let v = try? JSONDecoder().decode(JSONValue.self, from: data) else { return WebSearchReply(answer: "", sources: []) }
        let answer = (v["answer"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var sources: [WebSearchSource] = []
        if case .array(let results)? = v["results"] {
            for r in results {
                sources.append(WebSearchSource(title: r["title"]?.stringValue ?? "",
                                               host: r["url"]?.stringValue.flatMap { URL(string: $0)?.host } ?? ""))
            }
        }
        return WebSearchReply(answer: answer, sources: sources)
    }
}

/// F-18 §47 item 1 (T-046zj): Tavily when a Tavily key is saved, else Qwen (§41), decided on each call (the key can be
/// saved in 设置 while the app runs).
public struct LiveWebSearch: WebSearchService {
    private let tavilyKey: @Sendable () -> String?
    private let tavily: any WebSearchService
    private let qwen: any WebSearchService

    public init(tavilyKey: @escaping @Sendable () -> String?, tavily: any WebSearchService, qwen: any WebSearchService) {
        self.tavilyKey = tavilyKey
        self.tavily = tavily
        self.qwen = qwen
    }

    public func search(_ query: String, words: String?, attempt: Int) async throws -> WebSearchReply {
        if let k = tavilyKey(), !k.isEmpty { return try await tavily.search(query, words: words, attempt: attempt) }
        return try await qwen.search(query, words: words, attempt: attempt)
    }
}
