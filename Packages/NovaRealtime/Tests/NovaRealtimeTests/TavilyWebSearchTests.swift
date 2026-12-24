import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Synchronization
import Testing
@testable import NovaKit
@testable import NovaNav
@testable import NovaPorts
@testable import NovaRealtime
@testable import NovaTools

/// F-18 §47 (T-046zj): her web search through Tavily; a search that cannot run says why.

/// A transport answering in order (the last one repeats), recording every request.
private final class Wire: Sendable {
    let sent = Mutex<[URLRequest]>([])
    let replies: Mutex<[(Int, String)]>
    init(_ replies: [(Int, String)]) { self.replies = Mutex(replies) }
    var send: TavilyWebSearchClient.Send {
        { [self] request in
            sent.withLock { $0.append(request) }
            let (status, body) = replies.withLock { $0.count > 1 ? $0.removeFirst() : $0[0] }
            return (status, Data(body.utf8))
        }
    }
    var bodies: [String] { sent.withLock { $0.map { String(decoding: $0.httpBody ?? Data(), as: UTF8.self) } } }
    var urls: [String] { sent.withLock { $0.map { $0.url?.absoluteString ?? "" } } }
}

private let longAnswer = String(repeating: "早", count: 700)
private let tavilyOK = """
{"query":"q","answer":"\(longAnswer)","results":[
{"title":"A","url":"https://a.example/1"},{"title":"B","url":"https://b.example/2"},{"title":"C","url":"https://c.example/3"},
{"title":"D","url":"https://d.example/4"},{"title":"E","url":"https://e.example/5"}]}
"""

private func searchCall(_ query: String) -> ToolCall {
    ToolCall(id: CallID("s1")!, name: "web_search", arguments: ["query": .string(query)])
}

private final class Outcomes: Sendable {
    let all = Mutex<[WebSearchOutcome]>([])
}

private func executor(_ service: any WebSearchService, outcomes: Outcomes? = nil,
                      words: String? = nil) -> WebSearchExecutor {
    WebSearchExecutor(service: service, clock: ManualClock(), onOutcome: { o in outcomes?.all.withLock { $0.append(o) } },
                      driverWords: { _ in words })
}

@Suite("T-046zj F-18 §47 her web search through Tavily; a search that cannot run says why")
struct TavilyWebSearchTests {
    @Test("T-046zj F-18 §47 row 122: with a Tavily key, one request to api.tavily.com/search, item 2's body exactly, Bearer Tavily key; no DashScope request; words never sent")
    func row122() async throws {
        let tavily = Wire([(200, tavilyOK)]), qwen = Wire([(200, "{}")])
        let service = LiveWebSearch(tavilyKey: { "tvly-k" }, tavily: TavilyWebSearchClient(key: { "tvly-k" }, send: tavily.send),
                                    qwen: QwenWebSearchClient(pack: .zh, key: { "q" }, send: qwen.send))
        let r = await executor(service, words: "珠海长隆企鹅酒店包含早餐吗").execute(searchCall("珠海长隆企鹅酒店包含早餐吗"))
        #expect(r.ok, "\(r)")
        #expect(tavily.urls == ["https://api.tavily.com/search"] && qwen.sent.withLock { $0.isEmpty })
        #expect(tavily.bodies == [#"{"include_answer":"advanced","max_results":5,"query":"珠海长隆企鹅酒店包含早餐吗","search_depth":"basic"}"#],
                "\(tavily.bodies)")
        #expect(tavily.sent.withLock { $0[0].value(forHTTPHeaderField: "Authorization") } == "Bearer tvly-k")
    }

    @Test("T-046zj F-18 §47 row 123: no Tavily key: the Qwen body is §23 item 5's message built from the query and the driver's words, as before")
    func row123() async throws {
        let qwen = Wire([(200, #"{"output":[{"type":"message","content":[{"type":"output_text","text":"含早餐"}]}]}"#)])
        let client = QwenWebSearchClient(pack: .zh, key: { "q" }, send: qwen.send, now: { Date(timeIntervalSince1970: 1_796_000_000) },
                                         zone: { TimeZone(identifier: "Asia/Shanghai")! }, fallback: QwenFallback())
        let service = LiveWebSearch(tavilyKey: { nil }, tavily: TavilyWebSearchClient(key: { nil }), qwen: client)
        _ = try? await service.search("珠海长隆企鹅酒店 早餐", words: "企鹅酒店有早餐吗", attempt: 1)
        let before = client.request("query: 珠海长隆企鹅酒店 早餐\n\nquestion: 企鹅酒店有早餐吗\nanswer: ", key: "q").httpBody
        #expect(qwen.sent.withLock { $0.first?.httpBody } == before)
        #expect(qwen.urls.first?.contains("dashscope") == true)
    }

    @Test("T-046zj F-18 §47 row 124: a Tavily reply: answer cut at 600, sources the hosts in order; grounded; record provider=tavily")
    func row124() async {
        let wire = Wire([(200, tavilyOK)])
        let exchanges = Mutex<[WebSearchExchange]>([])
        let client = TavilyWebSearchClient(key: { "k" }, send: wire.send, onExchange: { x in exchanges.withLock { $0.append(x) } })
        let r = await executor(client).execute(searchCall("早餐"))
        #expect(r.ok && r.data["answer"]?.stringValue?.count == 600, "\(r)")
        #expect(r.data["sources"] == ["a.example", "b.example", "c.example"])
        #expect(TavilyWebSearchClient.parse(Data(tavilyOK.utf8)).sources.map(\.host)
                == ["a.example", "b.example", "c.example", "d.example", "e.example"])
        let x = exchanges.withLock { $0 }
        #expect(x.count == 1 && x[0].provider == "tavily" && x[0].sources == 5 && x[0].answerChars == 700)
    }

    @Test("T-046zj F-18 §47 row 125: Tavily 432 then 401: LIVE_INFO_UNAVAILABLE, cause search_quota / search_key, item 4's next exactly, no advice, no retry; record cause=")
    func row125() async {
        for (status, cause, next) in [(432, "search_quota", LanguagePack.zh.result.webSearchQuotaNext), (401, "search_key", LanguagePack.zh.result.webSearchKeyNext)] {
            let wire = Wire([(status, #"{"detail":{"error":"x"}}"#), (200, tavilyOK)])
            let outcomes = Outcomes()
            let r = await executor(TavilyWebSearchClient(key: { "k" }, send: wire.send), outcomes: outcomes).execute(searchCall("AIE"))
            #expect(!r.ok && r.code == ToolErrorCode.liveInfoUnavailable && r.advice == nil, "\(r)")
            #expect(r.data["facts"]?["cause"]?.stringValue == cause && r.data["facts"]?["what"] == "web_search")
            #expect(r.data["next"]?.stringValue == next)
            #expect(r.data["must_not"] == ["invent"])
            var may: [String] = []
            if case .array(let a)? = r.data["may"] { may = a.compactMap { $0.stringValue } }
            #expect(may == (cause == "search_quota" ? ["try_later"] : []), "\(r)")
            #expect(wire.sent.withLock { $0.count } == 1)
            let failed = outcomes.all.withLock { $0 }.last
            #expect(failed == .failed(reason: "http_\(status)", ms: 0, code: nil, cause: cause), "\(String(describing: failed))")
        }
        #expect(LanguagePack.zh.result.webSearchQuotaNext == "联网搜索现在用不了（额度用完），不是没有这个信息。用自己的话简短地说。")
        #expect(LanguagePack.zh.result.webSearchKeyNext == "联网搜索现在用不了（key 无效），不是没有这个信息。用自己的话简短地说。")
    }

    @Test("T-046zj F-18 §47 row 126: Tavily 429 then 200, 500 then 200: one retry each, the answer used; 434 retried too")
    func row126() async {
        for status in [429, 500, 434] {
            let wire = Wire([(status, "{}"), (200, tavilyOK)])
            let r = await executor(TavilyWebSearchClient(key: { "k" }, send: wire.send)).execute(searchCall("航展时间"))
            #expect(r.ok, "\(status) \(r)")
            #expect(wire.sent.withLock { $0.count } == 2)
        }
    }

    @Test("T-046zj F-18 §47 row 127: a Responses 403 「Free quota exhausted…」 is a used-up quota (the request moves on)")
    func row127() {
        let body = Data(#"{"error":{"code":"PERMISSION_DENIED","message":"Free quota exhausted. To continue accessing the model on a paid basis, please add funds or disable the …"}}"#.utf8)
        #expect(QwenFallback.reason(status: 403, body: body) == .quota)
        #expect(QwenFallback.reason(status: 403, body: Data(#"{"error":{"code":"PERMISSION_DENIED","message":"other"}}"#.utf8)) == .denied)
    }

    @Test("T-046zj F-18 §47 row 128: TripIntro for 大三巴牌坊 with a Tavily key: body query 「介绍一下澳门大三巴牌坊」, no words")
    func row128() async {
        let wire = Wire([(200, #"{"answer":"大三巴牌坊是圣保禄教堂的前壁。","results":[{"title":"t","url":"https://x.example"}]}"#)])
        let service = LiveWebSearch(tavilyKey: { "k" }, tavily: TavilyWebSearchClient(key: { "k" }, send: wire.send),
                                    qwen: QwenWebSearchClient(pack: .zh, key: { nil }))
        let intro = TripIntro(search: service, clock: ManualClock(), pack: .zh)
        let card = TripCard(index: 1, placeID: "p", name: "大三巴牌坊", district: nil, km: nil, photoURL: nil, initial: "大",
                            passed: false, city: "澳门")
        _ = await intro.answer(for: card)
        #expect(wire.bodies == [#"{"include_answer":"advanced","max_results":5,"query":"介绍一下澳门大三巴牌坊","search_depth":"basic"}"#],
                "\(wire.bodies)")
    }
}
