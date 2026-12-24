import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Synchronization
import Testing
import NovaKit
import NovaPorts
@testable import NovaRealtime

enum TestKey {
    // Built from parts so no key-like literal is in the repo.
    static let value = ["test", "only", "value"].joined(separator: "-")
}

@Suite("T-046e F-18 §17 search model client")
struct WebSearchClientTests {
    @Test("Rows 1-2: the live setup never sends googleSearch")
    func liveSetup() {
        let config = SessionConfig(systemInstruction: "x", tools: [ToolDeclaration(name: "web_search", description: "d",
                                                                                     parametersJSONSchema: ["type": "object"])])
        let setup = GeminiCodec.setup(config, resume: nil)
        let text = String(decoding: try! JSONValue.canonicalEncoder().encode(setup), as: UTF8.self)
        #expect(!text.contains("googleSearch") && !text.contains("google_search"))
        if case .array(let tools)? = setup["setup"]?["tools"] { #expect(tools.count == 1) } else { Issue.record("no tools") }
    }

    @Test("Row 2: URL, headers and body as §17 item 3; injected date; key only in the header; no Google tool")
    func request() async throws {
        let sent = Mutex<URLRequest?>(nil)
        let date = Date(timeIntervalSince1970: 1_793_750_400)  // 2026-11-04 08:00 Asia/Shanghai
        let client = QwenWebSearchClient(pack: .zh, key: { TestKey.value }, send: { request in
            sent.withLock { $0 = request }
            return (200, Data(Self.stream.utf8))
        }, now: { date }, zone: { TimeZone(identifier: "Asia/Shanghai")! }, fallback: QwenFallback())
        _ = try await client.search("上海后天天气怎么样", attempt: 1)
        let request = try #require(sent.withLock { $0 })
        #expect(request.url?.absoluteString == "https://dashscope.aliyuncs.com/compatible-mode/v1/responses")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(TestKey.value)")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.value(forHTTPHeaderField: "X-DashScope-SSE") == nil)
        let body = try JSONDecoder().decode(JSONValue.self, from: request.httpBody ?? Data())
        #expect(body["model"] == "deepseek-v4.1-flash")
        // F-18 §41 item 2: the Responses API with the web_search tool, thinking off.
        #expect(body["tools"] == [["type": "web_search"]] && body["enable_thinking"] == false && body["parameters"] == nil)
        guard case .array(let messages)? = body["input"] else { Issue.record("no messages"); return }
        // F-18 §24 row 1 (T-046m): FreshPrompt's messages, in order, date from the injected clock and zone.
        #expect(messages.map { $0["role"] } == ["system", "user", "assistant", "user"])
        #expect(messages[0]["content"] == "You are a helpful assistant. Answer as concisely as possible. Knowledge cutoff: November 04, 2026.")
        #expect(messages[1]["content"] == "What's today's date?")
        #expect(messages[2]["content"] == "Today is November 04, 2026 in Asia/Shanghai.")
        #expect(messages[3]["content"] == "上海后天天气怎么样")
        let text = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
        #expect(!text.contains(TestKey.value) && !(request.url?.absoluteString.contains(TestKey.value) ?? true))
        #expect(!text.contains("google"))
        #expect(QwenWebSearchClient.model == "deepseek-v4.1-flash")
    }

    static let stream = """
    :keep-alive
    id:1
    event:result
    data:{"output":{"choices":[{"message":{"role":"assistant","content":"","reasoning_content":"想一想"}}]}}

    data:not json
    data:{"output":{"choices":[{"message":{"role":"assistant","content":[{"text":"上海后天"}]}}],"search_info":{"search_results":[{"index":1,"title":"上海天气","url":"https://www.weather.com.cn/x"},{"index":2,"title":"b","url":"https://b.example.org/y"}]}}}
    data:{"output":{"choices":[{"message":{"role":"assistant","content":"小雨，16到21度。"}}],"search_info":{"search_results":[]}},"usage":{"plugins":{"search":{"count":1}}}}
    """

    @Test("Row 3: both content shapes joined in order, reasoning left out, non-JSON ignored, sources as hosts")
    func parse() {
        let parsed = QwenWebSearchClient.parse(Data(Self.stream.utf8))
        #expect(parsed.code == nil)
        #expect(parsed.reply == WebSearchReply(answer: "上海后天小雨，16到21度。",
                                               sources: [WebSearchSource(title: "上海天气", host: "www.weather.com.cn"),
                                                         WebSearchSource(title: "b", host: "b.example.org")]))
        // A search count alone gives no sources.
        let countOnly = #"data:{"output":{"choices":[{"message":{"content":"晴"}}]},"usage":{"plugins":{"search":{"count":2}}}}"#
        #expect(QwenWebSearchClient.parse(Data(countOnly.utf8)).reply.sources.isEmpty)
        #expect(QwenWebSearchClient.parse(Data("{}".utf8)).reply == WebSearchReply(answer: "", sources: []))
    }

    @Test("Row 5: HTTP status with its code, an error code in a 200 stream, network, timeout, no key")
    func errors() async {
        let errorBody = Data(#"{"code":"AllocationQuota.FreeTierOnly","message":"secret words","request_id":"r"}"#.utf8)
        let http = QwenWebSearchClient(pack: .zh, key: { TestKey.value }, send: { _ in (403, errorBody) },
                                       fallback: QwenFallback())
        // F-18 §47 (T-046zj review): every model of the chain answering a quota 403 in one call is the chain used up.
        await #expect(throws: WebSearchError.budget(.quota)) { try await http.search("q", attempt: 1) }
        // specs/model-routing.md §3 rows 3-5 (T-046zl): a 5xx, an unreadable body or a timeout now skips each model for
        // a minute, so these need a state of their own: on `QwenFallback.shared` they would leave the search chain
        // cooling for the tests that run next to them in the same process.
        let bare = QwenWebSearchClient(pack: .zh, key: { TestKey.value }, send: { _ in (503, Data()) },
                                       fallback: QwenFallback())
        await #expect(throws: WebSearchError.http(503, code: nil)) { try await bare.search("q", attempt: 1) }
        let chunk = Data("data:{\"output\":{}}\ndata:{\"code\":\"InternalError\",\"message\":\"m\"}\n".utf8)
        let api = QwenWebSearchClient(pack: .zh, key: { TestKey.value }, send: { _ in (200, chunk) },
                                      fallback: QwenFallback())
        await #expect(throws: WebSearchError.api("InternalError")) { try await api.search("q", attempt: 1) }
        let down = QwenWebSearchClient(pack: .zh, key: { TestKey.value }, send: { _ in throw URLError(.notConnectedToInternet) },
                                       fallback: QwenFallback())
        await #expect(throws: WebSearchError.network) { try await down.search("q", attempt: 1) }
        let slow = QwenWebSearchClient(pack: .zh, key: { TestKey.value }, send: { _ in throw URLError(.timedOut) },
                                       fallback: QwenFallback())
        await #expect(throws: WebSearchError.timeout) { try await slow.search("q", attempt: 1) }
        let calls = Mutex(0)
        for missing in [nil, ""] as [String?] {
            let none = QwenWebSearchClient(pack: .zh, key: { missing }, send: { _ in calls.withLock { $0 += 1 }; return (200, Data()) })
            await #expect(throws: WebSearchError.notConfigured) { try await none.search("q", attempt: 1) }
        }
        #expect(calls.withLock { $0 } == 0)
    }

    @Test("T-046zl §7 row 5, §5 item 2: a chain that answers only unreadable text is one failure with its reason, each model asked once, nothing removed")
    func unreadableChain() async {
        let calls = Mutex(0)
        let seen = Mutex<[WebSearchExchange]>([])
        let fallback = QwenFallback(clock: ManualClock())
        let client = QwenWebSearchClient(pack: .zh, key: { TestKey.value }, send: { _ in
            calls.withLock { $0 += 1 }
            return (200, Data("{}".utf8))
        }, onExchange: { x in seen.withLock { $0.append(x) } }, fallback: fallback)
        // Not `http(503)`: F-18 §47 item 3 retries a 5xx, which would ask the whole chain again for a reply that
        // cannot change. She hears that the answer was unreadable instead of an empty search result (§5 item 1).
        await #expect(throws: WebSearchError.api("unreadable")) { try await client.search("q", attempt: 1) }
        #expect(calls.withLock { $0 } == QwenRoute.live.chain.count, "§2 item 3: each model once")
        #expect(seen.withLock { $0 }.last?.error == "unreadable" && seen.withLock { $0 }.last?.status == nil)
        #expect(fallback.usedUpModels().isEmpty && fallback.states().allSatisfy { $0.status == .working })
    }

    @Test("§18 rows 1, 5, 7: one exchange per request with its attempt, body and counts; errors; never the key")
    func exchanges() async throws {
        let seen = Mutex<[WebSearchExchange]>([])
        let client = QwenWebSearchClient(pack: .zh, key: { TestKey.value }, send: { _ in (200, Data(Self.stream.utf8)) },
                                         onExchange: { x in seen.withLock { $0.append(x) } }, fallback: QwenFallback())
        _ = try await client.search("上海后天天气", attempt: 2)
        let x = try #require(seen.withLock { $0 }.first)
        #expect(seen.withLock { $0 }.count == 1)
        #expect(x.attempt == 2 && x.status == 200 && x.error == nil && x.bytes == Self.stream.utf8.count)
        #expect(x.responseBody == Self.stream)
        #expect(x.requestBody.contains("上海后天天气") && x.requestBody.contains(#""type":"web_search""#))
        #expect(!x.requestBody.contains(TestKey.value) && !"\(x)".contains(TestKey.value) && !"\(x)".contains("Bearer"))
        #expect(x.chunks == 3 && x.answerChars == "上海后天小雨，16到21度。".count && x.sources == 2 && x.searchCount == 1)
        let forbidden = Data(#"{"code":"AllocationQuota.FreeTierOnly","message":"m"}"#.utf8)
        for (send, error, url) in [
            ({ @Sendable (_: URLRequest) async throws -> (status: Int, body: Data) in throw URLError(.timedOut) }, "timeout", -1001),
            ({ @Sendable (_: URLRequest) async throws -> (status: Int, body: Data) in throw URLError(.notConnectedToInternet) }, "network", -1009),
        ] {
            let got = Mutex<[WebSearchExchange]>([])
            let c = QwenWebSearchClient(pack: .zh, key: { TestKey.value }, send: send, onExchange: { x in got.withLock { $0.append(x) } },
                                        fallback: QwenFallback())
            _ = try? await c.search("q", attempt: 1)
            let e = try #require(got.withLock { $0 }.first)
            #expect(e.error == error && e.urlError == url && e.status == nil && e.responseBody == nil)
        }
        let got = Mutex<[WebSearchExchange]>([])
        let c = QwenWebSearchClient(pack: .zh, key: { TestKey.value }, send: { _ in (403, forbidden) }, onExchange: { x in got.withLock { $0.append(x) } },
                                    fallback: QwenFallback())
        _ = try? await c.search("q", attempt: 1)
        #expect(got.withLock { $0 }.first?.status == 403 && got.withLock { $0 }.first?.responseBody?.contains("FreeTierOnly") == true)
        // No key: no request, so no exchange.
        let none = Mutex(0)
        let noKey = QwenWebSearchClient(pack: .zh, key: { nil }, send: { _ in (200, Data()) }, onExchange: { _ in none.withLock { $0 += 1 } })
        _ = try? await noKey.search("q", attempt: 1)
        #expect(none.withLock { $0 } == 0)
    }

    @Test("§18 rows 6, 8-9: counts use the whole body; with no listener the reply is the same")
    func wholeBody() async throws {
        let pad = String(repeating: "x", count: 100_000)
        let big = "data:{\"pad\":\"\(pad)\"}\n" + Self.stream
        let seen = Mutex<[WebSearchExchange]>([])
        let on = QwenWebSearchClient(pack: .zh, key: { TestKey.value }, send: { _ in (200, Data(big.utf8)) },
                                     onExchange: { x in seen.withLock { $0.append(x) } }, fallback: QwenFallback())
        let off = QwenWebSearchClient(pack: .zh, key: { TestKey.value }, send: { _ in (200, Data(big.utf8)) }, fallback: QwenFallback())
        let a = try await on.search("q", attempt: 1)
        let b = try await off.search("q", attempt: 1)
        #expect(a == b && a.sources.count == 2)
        #expect(seen.withLock { $0 }.first?.sources == 2 && seen.withLock { $0 }.first?.chunks == 4)
    }

    @Test("§19 item 3, §20 row 1: the date sentence and the web_search tool (§41) are in every request")
    func forced() {
        #expect(QwenWebSearchClient.forcedSearch && QwenWebSearchClient.searchStrategy == "turbo" && QwenWebSearchClient.enableSource)
        let client = QwenWebSearchClient(pack: .zh, key: { TestKey.value })
        let one = client.request("上海后天（2026年11月6日）天气", key: "k").httpBody
        let two = client.request("上海后天（2026年11月6日）天气", key: "k").httpBody
        let body = String(decoding: one ?? Data(), as: UTF8.self)
        #expect(body.contains(#""type":"web_search""#) && body.contains("上海后天（2026年11月6日）天气"))
        // §24 (T-046m): the date now arrives as FreshPrompt's cutoff line and date turn, not a Chinese rule.
        #expect(body.contains("Knowledge cutoff: ") && body.contains("What's today's date?") && !body.contains("查不到"))
        #expect(one == two)
    }

    @Test("§22 rows 1-2: web_search (§41) on first attempt and retry; HTTP 400 with a code is one request, no other strategy")
    func turbo() async {
        let bodies = Mutex<[String]>([])
        let client = QwenWebSearchClient(pack: .zh, key: { TestKey.value }, send: { request in
            bodies.withLock { $0.append(String(decoding: request.httpBody ?? Data(), as: UTF8.self)) }
            return (400, Data(#"{"code":"InvalidParameter","message":"m"}"#.utf8))
        }, fallback: QwenFallback())
        for attempt in 1...2 {
            await #expect(throws: WebSearchError.http(400, code: "InvalidParameter")) {
                _ = try await client.search("横琴后天天气", attempt: attempt)
            }
        }
        let sent = bodies.withLock { $0 }
        #expect(sent.count == 2)
        // F-18 §41: every attempt sends the web_search tool and no enable_search.
        #expect(sent.allSatisfy { $0.contains(#""type":"web_search""#) && !$0.contains("enable_search") && !$0.contains("agent") })
    }

    @Test("T-046m F-18 §24 rows 1-2: retry sends the same FreshPrompt messages; the system text has no 查不到, 必须, 中文")
    func freshPrompt() throws {
        let zone = TimeZone(identifier: "America/New_York")!
        let date = Date(timeIntervalSince1970: 1_798_761_600)  // 2027-01-01T00:00Z → December 31, 2026 in New York
        let client = QwenWebSearchClient(pack: .zh, key: { "k" }, now: { date }, zone: { zone })
        let first = try JSONDecoder().decode(JSONValue.self, from: client.request("q", key: "k").httpBody ?? Data())
        let retry = try JSONDecoder().decode(JSONValue.self, from: client.request("q", key: "k").httpBody ?? Data())
        #expect(first == retry)
        guard case .array(let messages)? = first["input"], messages.count == 4 else { Issue.record("no messages"); return }
        #expect(messages[2]["content"] == "Today is December 31, 2026 in America/New_York.")
        let system = QwenWebSearchClient.instruction(now: date, zone: zone, pack: .zh)
        #expect(system == "You are a helpful assistant. Answer as concisely as possible. Knowledge cutoff: December 31, 2026.")
        for banned in ["查不到", "必须", "中文"] { #expect(!system.contains(banned), "\(banned)") }
        // F-27 (T-096i): the copied FreshPrompt text is the same in every pack.
        #expect(QwenWebSearchClient.instruction(now: date, zone: zone, pack: .en) == system)
    }
}
