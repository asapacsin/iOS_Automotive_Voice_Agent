import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Synchronization
import NovaKit
import NovaPorts
import Testing
@testable import NovaRealtime

// F-18 §46 items 1-5 (T-046zi): the Tavily client and the qwen3.5-omni-flash reader.

private func json(_ r: URLRequest) -> JSONValue? {
    r.httpBody.flatMap { try? JSONDecoder().decode(JSONValue.self, from: $0) }
}

private final class Sent: Sendable {
    private let list = Mutex<[URLRequest]>([])
    let answers: Mutex<[(Int, Data)]>
    init(_ answers: [(Int, Data)]) { self.answers = Mutex(answers) }
    var all: [URLRequest] { list.withLock { $0 } }
    var send: QwenWebSearchClient.Send {
        { r in
            self.list.withLock { $0.append(r) }
            return self.answers.withLock { $0.count > 1 ? $0.removeFirst() : $0[0] }
        }
    }
}

@Suite("F-18 §46 Tavily and omni clients")
struct TavilyClientTests {
    @Test("T-046zi F-18 §46 row 107: Tavily key in Keychain `tavily_api_key`; no 七牛云 key and no api.qnaigc.com in the app source")
    func row107() throws {
        #expect(CredentialKey.tavilyAPIKey.rawValue == "tavily_api_key")
        #expect(CredentialKey(rawValue: "qiniu_api_key") == nil)
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../..")
        for dir in ["Packages/NovaRealtime/Sources", "Packages/NovaCore/Sources", "App/NovaDrive"] {
            let base = root.appendingPathComponent(dir)
            for case let f as String in FileManager.default.enumerator(atPath: base.path) ?? .init() where f.hasSuffix(".swift") {
                let text = try String(contentsOf: base.appendingPathComponent(f), encoding: .utf8)
                #expect(!text.contains("api.qnaigc.com"), "\(dir)/\(f)")
                #expect(!text.contains("七牛云 key"), "\(dir)/\(f)")
            }
        }
    }

    @Test("T-046zi F-18 §46 row 108: search body as item 2, Bearer Tavily key; picture search as item 5; Extract as item 4")
    func row108() async throws {
        let body = Data(#"{"results": [{"title": "T", "url": "https://a.example/1", "content": "C", "published_date": "2026-11-01"}], "images": ["https://i.example/1.jpg", {"url": "https://i.example/2.jpg", "description": "d"}]}"#.utf8)
        let sent = Sent([(200, body)])
        let client = TavilyClient(key: { "tvly-k" }, send: sent.send)
        let r = try await client.search("珠海 横琴 澳门 2026年11月 12月 展览展会 AI 科技展 航展", images: false)
        #expect(r.hits.first?.snippet == "C" && r.hits.first?.date == "2026-11-01" && r.attempts == 1)
        #expect(r.images == ["https://i.example/1.jpg", "https://i.example/2.jpg"])
        let req = sent.all[0]
        #expect(req.url?.absoluteString == "https://api.tavily.com/search")
        #expect(req.value(forHTTPHeaderField: "Authorization") == "Bearer tvly-k")
        #expect(json(req) == ["query": "珠海 横琴 澳门 2026年11月 12月 展览展会 AI 科技展 航展", "max_results": 20, "search_depth": "basic"])
        _ = try await client.search("张敬轩 海报", images: true)
        #expect(json(sent.all[1]) == ["query": "张敬轩 海报", "max_results": 5, "include_images": true, "include_image_descriptions": true])
        #expect(json(TavilyClient.extractRequest(["u"], key: "k")) == ["urls": ["u"], "include_images": true, "extract_depth": "basic", "format": "markdown"])
        #expect(TavilyClient.downloadRequest("https://i.example/1.jpg")?.value(forHTTPHeaderField: "User-Agent") == "Mozilla/5.0")
    }

    @Test("T-046zi F-18 §46 item 2: a 5xx is tried 3 times (1 s, 3 s), then once on §41's search")
    func retryThenQwen() async throws {
        struct Qwen: EventWebSearcher {
            func search(_ query: String, timeout: NovaDuration) async throws -> EventSearchAnswer {
                EventSearchAnswer(text: "answer", sources: [EventSearchHit(title: "", url: "https://q.example/1", site: "")])
            }
        }
        let sent = Sent([(503, Data())])
        let waits = Mutex<[Int64]>([])
        let client = TavilyClient(key: { "k" }, send: sent.send, fallback: Qwen(), sleep: { d in waits.withLock { $0.append(d.milliseconds) } })
        let r = try await client.search("q", images: false)
        #expect(sent.all.count == 3 && waits.withLock { $0 } == [1000, 3000])
        #expect(r.hits.first?.snippet == "answer" && r.attempts == 3)
        await #expect(throws: (any Error).self) { try await TavilyClient(key: { nil }).search("q", images: false) }
    }

    @Test("T-046zi F-18 §46 row 115: qwen3.5-omni-flash allowed; requests streamed with modalities text; the picture alone with the prompt")
    func row115() async throws {
        #expect(QwenRoute.allowedModels.contains("qwen3.5-omni-flash"))
        let sse = Data("data: {\"choices\":[{\"delta\":{\"content\":\"{\\\"text\\\": \"}}]}\n\ndata: {\"choices\":[{\"delta\":{\"content\":\"\\\"盛乐\\\"}\"}}]}\n\ndata: [DONE]\n".utf8)
        let sent = Sent([(429, Data()), (200, sse)])
        let waits = Mutex<[Int64]>([])
        let clock = ManualClock()
        let reader = QwenOmniReader(key: { "k" }, send: sent.send, fallback: QwenFallback(clock: clock), sleep: { d in waits.withLock { $0.append(d.milliseconds) } })
        // specs/model-routing.md §3 row 3, §7 row 4 (owner 2026-12-24): posters have one model (§9), so a 429 leaves
        // nothing to ask — the picture is missing for this event, and the model is not re-asked inside its minute.
        await #expect(throws: EventReaderUnavailable.self) { try await reader.picture("data:image/png;base64,AAAA", prompt: "P") }
        clock.advance(by: .seconds(60))
        let text = try await reader.picture("data:image/png;base64,AAAA", prompt: "P")
        #expect(text == #"{"text": "盛乐"}"#)
        #expect(waits.withLock { $0 }.isEmpty)
        let body = json(sent.all[1])
        #expect(body?["model"] == "qwen3.5-omni-flash" && body?["stream"] == true && body?["modalities"] == ["text"])
        #expect(body?["stream_options"] == ["include_usage": true])
        #expect(body?["messages"] == [["role": "user", "content": [["type": "image_url", "image_url": ["url": "data:image/png;base64,AAAA"]],
                                                                   ["type": "text", "text": "P"]]]])
        #expect(sent.all[1].url?.absoluteString == "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions")
    }

    @Test("T-046zk F-18 §48 row 132a: the venue call moves to the next model on 「Free quota exhausted」, stays there; pictures have no backup; all used up: unavailable")
    func readerBackup() async throws {
        let used = Data(#"{"error":{"message":"Free quota exhausted. To continue accessing the model on a paid basis, please add funds","type":"insufficient_quota","code":"insufficient_quota"}}"#.utf8)
        let sse = Data("data: {\"choices\":[{\"delta\":{\"content\":\"{}\"}}]}\n\ndata: [DONE]\n".utf8)
        let sent = Sent([(403, used), (200, sse)])
        let reader = QwenOmniReader(key: { "k" }, send: sent.send, fallback: QwenFallback(clock: ManualClock()), sleep: { _ in })
        #expect(try await reader.text("P") == "{}")
        #expect(try await reader.text("P") == "{}")
        #expect(sent.all.map { json($0)?["model"]?.stringValue } == ["qwen3.5-omni-flash", "deepseek-v4.1-flash-1017", "deepseek-v4.1-flash-1017"])
        #expect(json(sent.all[1])?["enable_thinking"] == false && json(sent.all[1])?["modalities"] == nil && json(sent.all[1])?["stream"] == true)
        #expect(try await reader.picture("data:image/png;base64,AAAA", prompt: "P") == "{}")
        #expect(sent.all.count == 4)
        // A 503 waits and asks the same model again (§46 item 6's retries).
        let busy = Sent([(503, Data()), (200, sse)])
        let retried = QwenOmniReader(key: { "k" }, send: busy.send, fallback: QwenFallback(clock: ManualClock()), sleep: { _ in })
        #expect(try await retried.text("P") == "{}")
        #expect(busy.all.map { json($0)?["model"]?.stringValue } == ["qwen3.5-omni-flash", "deepseek-v4.1-flash-1017"])
        let none = QwenOmniReader(key: { "k" }, send: Sent([(403, used)]).send, fallback: QwenFallback(clock: ManualClock()), sleep: { _ in })
        await #expect(throws: EventReaderUnavailable.self) { try await none.text("P") }
    }
}

@Suite("F-18 §46 item 1 extraction retry")
struct TavilyExtractRetryTests {
    final class Flaky: EventExtractor, Sendable {
        let errors: Mutex<[any Error]>
        let calls = Mutex(0)
        init(_ e: [any Error]) { errors = Mutex(e) }
        func extract(system: String, user: String, timeout: NovaDuration) async throws -> EventModelReply {
            calls.withLock { $0 += 1 }
            if let e = errors.withLock({ $0.isEmpty ? nil : $0.removeFirst() }) { throw e }
            return EventModelReply(content: "{}")
        }
    }

    @Test("T-046zi F-18 §46 item 1: extraction 503, timeout, 429 then answers after 5, 10, 20 s; a 400 is not retried; 4 tries at most")
    func retry() async throws {
        let waits = Mutex<[Int64]>([])
        let f = Flaky([EventExtractError.http(status: 503, body: ""), URLError(.timedOut), EventExtractError.http(status: 429, body: "")])
        _ = try await RetryingEventExtractor(f, sleep: { d in waits.withLock { $0.append(d.milliseconds) } })
            .extract(system: "S", user: "U", timeout: .seconds(60))
        #expect(waits.withLock { $0 } == [5000, 10000, 20000] && f.calls.withLock { $0 } == 4)
        let bad = Flaky([EventExtractError.http(status: 400, body: "")])
        await #expect(throws: EventExtractError.self) {
            try await RetryingEventExtractor(bad, sleep: { _ in }).extract(system: "S", user: "U", timeout: .seconds(60))
        }
        #expect(bad.calls.withLock { $0 } == 1)
        let down = Flaky(Array(repeating: EventExtractError.http(status: 500, body: ""), count: 5))
        await #expect(throws: EventExtractError.self) {
            try await RetryingEventExtractor(down, sleep: { _ in }).extract(system: "S", user: "U", timeout: .seconds(60))
        }
        #expect(down.calls.withLock { $0 } == 4)
    }
}
