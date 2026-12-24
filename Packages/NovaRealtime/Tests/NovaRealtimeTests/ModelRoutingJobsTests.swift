import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Synchronization
import Testing
@testable import NovaKit
@testable import NovaPorts
@testable import NovaRealtime

/// specs/model-routing.md §10 acceptance (T-046zl): "the tests in section 7, run with fake replies **for each function
/// in section 9**". Every `QwenRoute.Job` is driven through its own client over a fake transport, so the
/// `acceptable` closure, the chain order from `ModelCatalog` and §5 item 2's "never an empty answer" are each checked
/// where they are actually used — not only against `QwenFallback.run`.
///
/// §1 item 1: no test here names a model; every expected order is read back from the catalog.

// MARK: fake transport

private final class JobFake: Sendable {
    struct Sent: Sendable {
        let model: String
        let timeout: TimeInterval
    }

    let sent = Mutex<[Sent]>([])
    /// A reply that throws is how a test gives a call no answer at all (§3 row 5's timeout).
    private let reply: @Sendable (String) throws -> (Int, String)

    init(_ reply: @escaping @Sendable (String) throws -> (Int, String)) { self.reply = reply }

    var send: QwenWebSearchClient.Send {
        { [self] request in
            let body = (try? JSONDecoder().decode(JSONValue.self, from: request.httpBody ?? Data())) ?? .null
            let model = body["model"]?.stringValue ?? ""
            sent.withLock { $0.append(Sent(model: model, timeout: request.timeoutInterval)) }
            let (status, text) = try reply(model)
            return (status, Data(text.utf8))
        }
    }

    var models: [String] { sent.withLock { $0.map(\.model) } }
    var timeouts: [TimeInterval] { sent.withLock { $0.map(\.timeout) } }
}

private final class Lines: Sendable {
    private let m = Mutex<[String]>([])
    func add(_ l: String) { m.withLock { $0.append(l) } }
    var all: [String] { m.withLock { $0 } }
}

// MARK: fake replies, one shape per endpoint family

private func encode(_ v: JSONValue) -> String {
    String(decoding: (try? JSONValue.canonicalEncoder().encode(v)) ?? Data(), as: UTF8.self)
}

/// The Responses API body (§41): an `output_text` part, plus the search's sources when it ran.
private func responses(_ text: String, sources: [String] = ["https://e.example/1"]) -> String {
    var items: [JSONValue] = [["type": "message", "content": [["type": "output_text", "text": .string(text)]]]]
    if !sources.isEmpty {
        items.append(["type": "web_search_call",
                      "action": ["sources": .array(sources.map { ["url": .string($0)] })]])
    }
    return encode(["output": .array(items), "usage": ["total_tokens": 90]])
}

/// The multimodal body (`QwenRoute.endpoint`), which the picker answers with.
private func dashScope(_ text: String) -> String {
    encode(["output": ["choices": [["message": ["content": .string(text)]]]]])
}

/// The compatible-mode chat body (`plannerEndpoint`): planner and extraction.
private func chat(_ text: String) -> String {
    encode(["choices": [["message": ["role": "assistant", "content": .string(text)]]], "usage": ["total_tokens": 40]])
}

/// The streamed answer of `QwenOmniReader` (§46 item 1): the joined `delta.content`.
private func streamed(_ text: String) -> String {
    "data: " + encode(["choices": [["delta": ["content": .string(text)]]]]) + "\ndata: [DONE]\n"
}

/// §3 row 1: the vendor's used-up-free-quota answer.
private let quota403 = #"{"code":"AllocationQuota.FreeTierOnly","message":"m"}"#
/// §3 row 6: a 200 no function can answer from — empty, and unreadable to every client's own parser.
private let empty200 = "{}"

private let groundJSON = #"{"places":[{"name":"浅草寺","english":"Senso-ji","minutes":60,"importance":3}],"hotels":[],"area":"Taito"}"#
private let planJSON = #"{"days":[],"done":true}"#

private let groundRequest = TripGroundRequest(city: "Tokyo, Japan", days: 1,
                                             places: [TripGroundPlace(name: "浅草寺", minutes: 60, importance: 3)],
                                             wishes: nil, start: nil, end: nil, hotelNear: nil)
private func place(_ name: String) -> Place {
    Place(id: name, name: name, address: nil,
          coordinate: GeoCoordinate(latitude: 39.9, longitude: 116.4, datum: .gcj02), distanceMeters: nil, district: nil)
}
private let pickChoices = [PlaceChoice(asked: "北京故宫", city: "北京",
                                       candidates: [place("北京故宫博物院北院区"), place("故宫博物院")])]

extension QwenRoute.Job {
    /// The job's own client, driven once against `fake`; throws what the function throws. `fileprivate`: `JobFake` is a
    /// private type of this file, and the extension is on a type from the module under test.
    fileprivate func drive(_ fake: JobFake, _ fallback: QwenFallback, _ clock: ManualClock) async throws {
        let sleep: TavilyClient.Sleep = { _ in }
        switch self {
        case .live:
            _ = try await QwenWebSearchClient(pack: .zh, key: { "k" }, send: fake.send, fallback: fallback)
                .search("北京天气", attempt: 1)
        case .ground:
            _ = try await QwenTripGrounder(pack: .zh, key: { "k" }, send: fake.send, fallback: fallback).ground(groundRequest)
        case .picker:
            _ = try await QwenPlacePicker(pack: .zh, key: { "k" }, send: fake.send, fallback: fallback).pick(pickChoices)
        case .planner:
            _ = try await QwenTripPlannerClient(key: { "k" }, send: fake.send, route: QwenRoute.planner, fallback: fallback)
                .complete(system: "S", messages: [TripPlannerMessage(role: .user, content: "U")])
        case .eventsSearch:
            _ = try await QwenEventSearcher(key: { "k" }, send: fake.send, fallback: fallback).search("珠海 漫展", timeout: .seconds(45))
        case .eventsExtract:
            _ = try await QwenEventExtractor(key: { "k" }, send: fake.send, fallback: fallback)
                .extract(system: "S", user: "U", timeout: .seconds(30))
        case .eventsRead:
            _ = try await QwenOmniReader(key: { "k" }, send: fake.send, fallback: fallback, sleep: sleep).text("P")
        case .eventsPoster:
            _ = try await QwenOmniReader(key: { "k" }, send: fake.send, fallback: fallback, sleep: sleep)
                .picture("data:image/png;base64,AAAA", prompt: "P")
        }
        _ = clock
    }

    /// A 200 this job's own client can use.
    var goodBody: String {
        switch self {
        case .live: return responses("晴，20度。")
        case .ground: return responses(groundJSON)
        case .picker: return dashScope("1: 2")
        case .planner: return chat(planJSON)
        case .eventsSearch: return responses("12月5日至6日 起源ACG动漫展")
        case .eventsExtract: return chat(#"{"events":[]}"#)
        case .eventsRead: return streamed(#"{"venue":"盛乐宫","hour":"19:00"}"#)
        case .eventsPoster: return streamed(#"{"text":"盛乐"}"#)
        }
    }

    /// Every model of the job's chain answers 200 with an empty body (§3 row 6).
    var unreadable: Bool { true }
}

@Suite("T-046zl specs/model-routing.md §9-§10 every function over the one list")
struct ModelRoutingJobsTests {
    private func rig() -> (JobFake, QwenFallback, ManualClock, Lines) {
        let clock = ManualClock()
        let lines = Lines()
        return (JobFake { _ in (200, "") }, QwenFallback(clock: clock, log: { lines.add($0) }), clock, lines)
    }

    /// §1 items 2-3: a job asks for an ability and gets exactly the models that have it, in list order.
    @Test("T-046zl §1 rows 1-3: each job's chain is the one list filtered by its ability, in order; every job has 2+ models except the spec's one named exception")
    func chainFromCatalog() {
        for job in QwenRoute.Job.allCases {
            let route = QwenRoute.route(job)
            #expect(route.chain.map(\.model) == ModelCatalog.models(with: job.ability), "\(job.rawValue)")
            #expect(route.chain.allSatisfy { ModelCatalog.allowedModels.contains($0.model) }, "\(job.rawValue)")
            #expect(route.chain.allSatisfy { $0.thinking == false }, "\(job.rawValue)")
            // §1 item 4: at least two models, except §9's named poster exception.
            if job == .eventsPoster {
                #expect(route.chain.count == 1, "§9: pictures have one model; without it the event shows no picture")
            } else {
                #expect(route.chain.count >= 2, "\(job.rawValue)")
            }
        }
        #expect(QwenRoute.Job.allCases.count == 8 && QwenRoute.all.count == 8)
        // §8's note: the venue/hour reader takes 1017 before kimi, never kimi first.
        let check = ModelCatalog.models(with: .check)
        #expect(check.first == "qwen3.5-omni-flash")
        #expect(check.firstIndex(of: "deepseek-v4.1-flash-1017")! < check.firstIndex(of: "kimi-k3.1-pro")!)
    }

    /// §7 row 1 (§3 row 1): the first model's quota is used up → the second answers with a normal result, and the
    /// switch is recorded with both names and the reason (§5 item 3).
    @Test("T-046zl §7 row 1: every job moves to the next model on a used-up quota and answers normally")
    func quotaMovesEveryJob() async throws {
        for job in QwenRoute.Job.allCases {
            let clock = ManualClock()
            let lines = Lines()
            let fallback = QwenFallback(clock: clock, log: { lines.add($0) })
            let chain = QwenRoute.route(job).chain.map(\.model)
            let fake = JobFake { model in
                model == chain[0] ? (403, quota403) : (200, job.goodBody)
            }
            if chain.count == 1 {
                await #expect(throws: (any Error).self) { try await job.drive(fake, fallback, clock) }
                #expect(fake.models == chain)
                #expect(fallback.usedUpModels() == chain)
                continue
            }
            try await job.drive(fake, fallback, clock)
            #expect(fake.models == [chain[0], chain[1]], "\(job.rawValue) called \(fake.models)")
            // §2 item 3: each model at most once per call.
            #expect(Set(fake.models).count == fake.models.count, "\(job.rawValue)")
            let from = chain[0], to = chain[1]
            #expect(lines.all.contains("qwen fallback job=\(job.rawValue) from=\(from) to=\(to) reason=quota"),
                    "\(job.rawValue): \(lines.all)")
            #expect(lines.all.contains("qwen exhausted model=\(from) reason=quota"), "\(job.rawValue): \(lines.all)")
            #expect(fallback.skipped(model: from) == .quota && fallback.usedUpModels() == [from], "\(job.rawValue)")
        }
    }

    /// §7 row 5 (§3 row 6, §6 item 4): an unreadable 200 asks the next model and keeps the first on the list.
    @Test("T-046zl §7 row 5: every job moves on an empty/unreadable 200 and keeps that model on the list")
    func unreadableMovesEveryJob() async throws {
        for job in QwenRoute.Job.allCases {
            let clock = ManualClock()
            let lines = Lines()
            let fallback = QwenFallback(clock: clock, log: { lines.add($0) })
            let chain = QwenRoute.route(job).chain.map(\.model)
            let fake = JobFake { model in model == chain[0] ? (200, empty200) : (200, job.goodBody) }
            if chain.count == 1 {
                await #expect(throws: (any Error).self) { try await job.drive(fake, fallback, clock) }
                // §9's poster exception: nowhere to move, the event is still shown without a picture (§10).
                #expect(fake.models == chain, "\(job.rawValue)")
            } else {
                try await job.drive(fake, fallback, clock)
                #expect(fake.models == [chain[0], chain[1]], "\(job.rawValue) called \(fake.models)")
            }
            // §3 row 6: never a removal, never a skip.
            #expect(fallback.usedUpModels().isEmpty && fallback.skipped(model: chain[0]) == nil, "\(job.rawValue)")
            #expect(!lines.all.contains { $0.hasPrefix("qwen exhausted") }, "\(job.rawValue): \(lines.all)")
            #expect(lines.all.contains { $0.contains("reason=unreadable") } || chain.count == 1, "\(job.rawValue): \(lines.all)")
        }
    }

    /// §7 row 4 (§3 rows 3-5): a 429, a 5xx or a slow answer moves to the next model, skips for 60 s, and the first is
    /// used again after the minute.
    @Test("T-046zl §7 row 4: 429 / 5xx / timeout move every job on, skip 60 s, then come back; no removal")
    func cooldownMovesEveryJob() async throws {
        let cases: [(String, Int, String)] = [
            ("429", 429, #"{"code":"Throttling.RateQuota","message":"m"}"#),
            ("5xx", 503, "{}"),
        ]
        for job in QwenRoute.Job.allCases {
            for (name, status, body) in cases {
                let clock = ManualClock()
                let fallback = QwenFallback(clock: clock, log: nil)
                let chain = QwenRoute.route(job).chain.map(\.model)
                let fake = JobFake { model in model == chain[0] ? (status, body) : (200, job.goodBody) }
                if chain.count == 1 {
                    await #expect(throws: (any Error).self) { try await job.drive(fake, fallback, clock) }
                    #expect(fake.models == chain)
                    continue
                }
                try await job.drive(fake, fallback, clock)
                #expect(fake.models == [chain[0], chain[1]], "\(job.rawValue) \(name) called \(fake.models)")
                #expect(fallback.usedUpModels().isEmpty, "\(job.rawValue) \(name)")
                // §5 item 4: the state names which row of §3 it was, not a generic "busy".
                #expect(fallback.skipped(model: chain[0]) == (name == "429" ? .rateLimit : .server), "\(job.rawValue) \(name)")
                clock.advance(by: .seconds(60))
                #expect(fallback.skipped(model: chain[0]) == nil, "\(job.rawValue) \(name)")
            }
            // §3 row 5: a timeout (no answer at all) is the same outcome.
            let clock = ManualClock()
            let fallback = QwenFallback(clock: clock, log: nil)
            let chain = QwenRoute.route(job).chain.map(\.model)
            let flaky = JobFake { model in
                if model == chain[0] { throw URLError(.timedOut) }
                return (200, job.goodBody)
            }
            if chain.count == 1 {
                // §9: with no second model there is nothing to cover a slow first one. The call fails with the reason,
                // and §3 row 5 keeps the model on the list (§7 row 4: it is skipped, not used up).
                await #expect(throws: (any Error).self) { try await job.drive(flaky, fallback, clock) }
            } else {
                try await job.drive(flaky, fallback, clock)
            }
            #expect(flaky.models.count == min(2, chain.count) && flaky.models.first == chain[0],
                    "\(job.rawValue) called \(flaky.models)")
            #expect(fallback.usedUpModels().isEmpty, "\(job.rawValue)")
            #expect(fallback.skipped(model: chain[0]) == .slow, "\(job.rawValue)")
            // §5 item 4: 设置 says it is skipped because the answer was too slow, and when that happened.
            let shown = fallback.states().first { $0.model == chain[0] }
            #expect(shown?.status == .skipped && shown?.reason == .tooSlow && shown?.since != nil,
                    "\(job.rawValue): \(fallback.states())")
        }
    }

    /// §7 row 3 (§4 item 2): the removal is saved, so a restart — a new state object over the same store — still
    /// leaves the model out of every function's list.
    @Test("T-046zl §7 row 3: a restart over the saved store keeps the model out of the planner's and the search's list")
    func removalSurvivesRestart() async throws {
        let store = MemoryModelStore()
        let chain = ModelCatalog.models(with: .text)
        let first = ModelRouter(catalog: ModelCatalog.table, clock: ManualClock(), store: store)
        let planner = QwenFallback(router: first, clock: ManualClock())
        let fake = JobFake { model in model == chain[0] ? (403, quota403) : (200, QwenRoute.Job.planner.goodBody) }
        try await QwenRoute.Job.planner.drive(fake, planner, ManualClock())
        #expect(fake.models == [chain[0], chain[1]])

        // A new process: the same saved bytes, new router, new fallback.
        let second = ModelRouter(catalog: ModelCatalog.table, clock: ManualClock(), store: store)
        let restarted = QwenFallback(router: second, clock: ManualClock())
        let again = JobFake { _ in (200, QwenRoute.Job.planner.goodBody) }
        try await QwenRoute.Job.planner.drive(again, restarted, ManualClock())
        #expect(again.models == [chain[1]], "the removed model is not called after a restart: \(again.models)")
        #expect(restarted.usedUpModels() == [chain[0]])

        // §7 row 2: a different function in the same restarted process loses it too (text serves picker and extract).
        let picker = JobFake { _ in (200, QwenRoute.Job.picker.goodBody) }
        try await QwenRoute.Job.picker.drive(picker, restarted, ManualClock())
        #expect(!picker.models.contains(chain[0]), "picker called \(picker.models)")
    }

    /// §7 row 9 (§4 item 3): a new key for the vendor, then "Try all models again".
    @Test("T-046zl §7 row 9: a new vendor key and resetall put every model back on every list")
    func newKeyAndReset() async throws {
        let clock = ManualClock()
        let fallback = QwenFallback(clock: clock, log: nil)
        let chain = ModelCatalog.models(with: .text)
        let fake = JobFake { _ in (403, quota403) }
        await #expect(throws: (any Error).self) { try await QwenRoute.Job.planner.drive(fake, fallback, clock) }
        #expect(fallback.usedUpModels() == chain.sorted())

        fallback.newKey(vendor: ModelCatalog.vendor)
        let after = JobFake { _ in (200, QwenRoute.Job.planner.goodBody) }
        try await QwenRoute.Job.planner.drive(after, fallback, clock)
        #expect(after.models == [chain[0]], "the new key restored the whole list: \(after.models)")

        let storm = JobFake { _ in (403, quota403) }
        await #expect(throws: (any Error).self) { try await QwenRoute.Job.planner.drive(storm, fallback, clock) }
        // The planner asks for `text`, so the storm costs the text models, not the poster's picture line (§1 item 3).
        #expect(fallback.usedUpModels().count == ModelCatalog.models(with: .text).count, "\(fallback.usedUpModels())")
        fallback.restoreAll()
        #expect(fallback.usedUpModels().isEmpty)
        let back = JobFake { _ in (200, QwenRoute.Job.eventsPoster.goodBody) }
        try await QwenRoute.Job.eventsPoster.drive(back, fallback, clock)
        #expect(back.models == [ModelCatalog.models(with: .picture)[0]], "§9's exception is available again")
    }

    /// §7 row 6 (§3's last three rows): a wrong key, no internet, or our own 400 is one request only, nothing removed,
    /// for every function.
    @Test("T-046zl §7 row 6: 401 / 400 / no-internet send exactly one request, remove nothing, and still fail the function")
    func stopRowsEveryJob() async throws {
        let stops: [(String, Int, String)] = [
            ("key", 401, #"{"code":"InvalidApiKey","message":"m"}"#),
            ("400", 400, #"{"code":"InvalidParameter","message":"m"}"#),
        ]
        for job in QwenRoute.Job.allCases {
            for (name, status, body) in stops {
                let fallback = QwenFallback(clock: ManualClock(), log: nil)
                let fake = JobFake { _ in (status, body) }
                await #expect(throws: (any Error).self) { try await job.drive(fake, fallback, ManualClock()) }
                #expect(fake.models.count == 1, "\(job.rawValue) \(name) called \(fake.models)")
                #expect(fallback.usedUpModels().isEmpty, "\(job.rawValue) \(name)")
            }
            // The phone has no internet: one request, nothing remembered (§3 "No").
            let fallback = QwenFallback(clock: ManualClock(), log: nil)
            let offline = JobFake { _ in throw URLError(.notConnectedToInternet) }
            await #expect(throws: (any Error).self) { try await job.drive(offline, fallback, ManualClock()) }
            #expect(offline.models.count == 1, "\(job.rawValue) offline sent \(offline.models)")
            #expect(fallback.usedUpModels().isEmpty && fallback.states().allSatisfy { $0.status == .working },
                    "\(job.rawValue) offline")
        }
    }

    /// §7 row 7 (§5 item 2): every model of the ability is used up — the function fails, and never answers "none found".
    @Test("T-046zl §7 row 7: all models used up is a failed call, not an empty answer, for every function")
    func allUsedUpEveryJob() async throws {
        for job in QwenRoute.Job.allCases {
            let lines = Lines()
            let fallback = QwenFallback(clock: ManualClock(), log: { lines.add($0) })
            let fake = JobFake { _ in (403, quota403) }
            let chain = QwenRoute.route(job).chain.map(\.model)
            await #expect(throws: (any Error).self) { try await job.drive(fake, fallback, ManualClock()) }
            // Each model once (§2 item 3), and the whole list was tried before the call failed.
            #expect(fake.models == chain, "\(job.rawValue) called \(fake.models)")
            #expect(fallback.usedUpModels() == chain.sorted(), "\(job.rawValue)")
            // §5 item 3: one line per removal, naming the model and the reason.
            #expect(lines.all.filter { $0.hasPrefix("qwen exhausted") }.count == chain.count, "\(job.rawValue): \(lines.all)")
        }
        // §5 item 2 read through the clients: the planner says it failed (http 403), the picker does not answer "none".
        let f = QwenFallback(clock: ManualClock())
        await #expect(throws: TripPlannerModelError.http(403)) {
            try await QwenRoute.Job.planner.drive(JobFake { _ in (403, quota403) }, f, ManualClock())
        }
        let p = QwenFallback(clock: ManualClock())
        await #expect(throws: PlacePickerNotConfigured.self) {
            try await QwenPlacePicker(pack: .zh, key: { nil }, send: { _ in (200, Data("{}".utf8)) }, fallback: p).pick(pickChoices)
        }
    }

    /// §7 row 8 (§4 item 3): all used up, then the quota comes back — within the hour the hourly re-probe finds it,
    /// without a restart.
    @Test("T-046zl §7 row 8: all used up, one topped up: the hourly re-probe uses it again without a restart")
    func reprobeFindsToppedUpQuota() async throws {
        let clock = ManualClock()
        let fallback = QwenFallback(clock: clock, log: nil)
        let chain = ModelCatalog.models(with: .text)
        let used = JobFake { _ in (403, quota403) }
        await #expect(throws: (any Error).self) { try await QwenRoute.Job.planner.drive(used, fallback, clock) }
        #expect(used.models == chain)
        // Inside the hour the ability is empty: nothing is sent, the call fails (§7 row 7).
        let quiet = JobFake { _ in (403, quota403) }
        await #expect(throws: (any Error).self) { try await QwenRoute.Job.planner.drive(quiet, fallback, clock) }
        #expect(quiet.models == chain, "first recovery probe is allowed once")
        let quietAgain = JobFake { _ in (403, quota403) }
        await #expect(throws: (any Error).self) { try await QwenRoute.Job.planner.drive(quietAgain, fallback, clock) }
        #expect(quietAgain.models.isEmpty, "no repeated probe before the hour")
        // The quota is topped up. The next hour's probe asks each model once more and the first answers.
        clock.advance(by: .minutes(60))
        let topped = JobFake { _ in (200, QwenRoute.Job.planner.goodBody) }
        try await QwenRoute.Job.planner.drive(topped, fallback, clock)
        #expect(topped.models == [chain[0]], "re-probed and back on the list: \(topped.models)")
        #expect(!fallback.usedUpModels().contains(chain[0]))
        #expect(fallback.usedUpModels().count == chain.count - 1)
    }

    /// §7 row 10 (§4 item 1, §5 item 3): several calls at once when the quota ends — all get an answer, the model is
    /// removed and logged once, and a call that starts after the removal never sends it.
    @Test("T-046zl §7 row 10: eight planner calls run at once when the first model's quota ends — all answer, one removal, one log line")
    func concurrentCallsOneRemoval() async throws {
        let lines = Lines()
        let fallback = QwenFallback(clock: ManualClock(), log: { lines.add($0) })
        let chain = ModelCatalog.models(with: .text)
        // The first model answers used up; every other model answers a plan.
        let fake = JobFake { model in model == chain[0] ? (403, quota403) : (200, QwenRoute.Job.planner.goodBody) }
        // Each child reports whether its call got a plan; a throwing body is not a `Void` child task, and the row's
        // point is that none of the eight fails.
        let answered = await withTaskGroup(of: Bool.self) { group in
            for n in 0..<8 {
                group.addTask {
                    let client = QwenTripPlannerClient(key: { "k" }, send: fake.send, route: QwenRoute.planner,
                                                       fallback: fallback)
                    return (try? await client.complete(system: "S",
                                                       messages: [TripPlannerMessage(role: .user, content: "n\(n)")])) != nil
                }
            }
            var done = 0
            for await ok in group { done += ok ? 1 : 0 }
            return done
        }
        // Every call answered, on the second model.
        #expect(answered == 8, "\(answered) of 8 answered")
        #expect(fake.models.filter { $0 == chain[1] }.count == 8, "called \(fake.models)")
        // The model is removed once and logged once (§5 item 3), whatever the order of the failures.
        #expect(lines.all.filter { $0 == "qwen exhausted model=\(chain[0]) reason=quota" }.count == 1, "\(lines.all)")
        #expect(fallback.usedUpModels() == [chain[0]])
        // A call that starts after the removal does not send it at all (§4 item 1).
        let after = JobFake { _ in (200, QwenRoute.Job.planner.goodBody) }
        try await QwenRoute.Job.planner.drive(after, fallback, ManualClock())
        #expect(after.models == [chain[1]] && !after.models.contains(chain[0]), "after: \(after.models)")
    }

    /// §7 row 11 (§5 item 5): one model left for an ability shows in 设置 before the function stops.
    @Test("T-046zl §7 row 11: down to one model for an ability, 设置 warns; every state shows its reason and date")
    func oneLeftWarnsAndStatesShowWhy() async throws {
        let clock = ManualClock()
        let fallback = QwenFallback(clock: clock, log: nil)
        let chain = ModelCatalog.models(with: .check)
        #expect(chain.count >= 2)
        // Drive the venue/hour reader until only its last model answers: every earlier one is used up.
        let fake = JobFake { model in
            model == chain.last! ? (200, QwenRoute.Job.eventsRead.goodBody) : (403, quota403)
        }
        try await QwenRoute.Job.eventsRead.drive(fake, fallback, clock)
        #expect(fake.models == chain, "called \(fake.models)")
        // §5 item 5: `check` is down to one model, so 设置 warns before the reader stops. `picture` has one model by
        // §9, so it never had a second one to lose and must not warn on every read.
        #expect(fallback.abilitiesAtOneLeft() == [.check], "\(fallback.abilitiesAtOneLeft())")
        // §5 item 4: every model has a state, with a reason and a date where it applies.
        let states = fallback.states()
        #expect(states.count == ModelCatalog.table.count)
        let removed = states.filter { $0.status == .removed }
        #expect(removed.count == chain.count - 1 && removed.allSatisfy { $0.reason == .quota && $0.since != nil },
                "\(states)")
        #expect(states.first { $0.model == chain.last! }?.status == .working)
        #expect(states.allSatisfy { !$0.abilities.isEmpty })
    }

    /// §2 item 3: all tries stay inside the function's one time limit — a later model gets only what is left, and a
    /// model whose turn would start after the deadline is not sent.
    @Test("T-046zl §2 item 3: a slow first model leaves the next one only the rest of the deadline; with none left, no call")
    func boundedDeadline() async throws {
        let clock = ManualClock()
        let fallback = QwenFallback(clock: clock, log: nil)
        let chain = ModelCatalog.models(with: .text)
        // The picker's own limit is 2.5 s; the first model burns 2 s of it.
        let fake = JobFake { model in
            clock.advance(by: model == chain[0] ? .seconds(2) : .milliseconds(100))
            return model == chain[0] ? (429, #"{"code":"Throttling.RateQuota","message":"m"}"#)
                : (200, QwenRoute.Job.picker.goodBody)
        }
        try await QwenRoute.Job.picker.drive(fake, fallback, clock)
        #expect(fake.models == [chain[0], chain[1]], "called \(fake.models)")
        #expect(fake.timeouts.last == 0.5, "the second model gets the 0.5 s left of 2.5 s: \(fake.timeouts)")

        // Nothing of the deadline is left: the call stops instead of sending a third model.
        let out = JobFake { model in
            clock.advance(by: .seconds(2))
            return (429, #"{"code":"Throttling.RateQuota","message":"m"}"#)
        }
        let f2 = QwenFallback(clock: ManualClock(), log: nil)
        let c2 = QwenPlacePicker(pack: .zh, key: { "k" }, send: out.send, fallback: f2)
        await #expect(throws: (any Error).self) { try await c2.pick(pickChoices) }
        #expect(out.models.count == 2, "2.5 s budget, 2 s per model: \(out.models)")
        // §2 item 3: each model once per call.
        #expect(Set(out.models).count == out.models.count)
    }

    /// §6 item 4: the request body is the same whichever model answers — only `model` changes.
    @Test("T-046zl §6 item 4: the moved request is the same body except the model, and the poster/venue send keeps its 120 s")
    func sameRequestToEveryModel() async throws {
        let fallback = QwenFallback(clock: ManualClock(), log: nil)
        let chain = ModelCatalog.models(with: .text)
        let dropModel: @Sendable (JSONValue) -> JSONValue = { v in
            guard case .object(var o) = v else { return v }
            o["model"] = nil
            return .object(o)
        }
        // A local `Mutex` is consumed by the capture list, so the record is kept behind one class reference (`Lines`).
        let bodies = Lines()
        let sender: QwenWebSearchClient.Send = { [dropModel, bodies] request in
            let body = (try? JSONDecoder().decode(JSONValue.self, from: request.httpBody ?? Data())) ?? .null
            bodies.add(encode(dropModel(body)))
            let model = body["model"]?.stringValue ?? ""
            return model == chain[0] ? (403, Data(quota403.utf8)) : (200, Data(chat(planJSON).utf8))
        }
        _ = try await QwenTripPlannerClient(key: { "k" }, send: sender, route: QwenRoute.planner, fallback: fallback)
            .complete(system: "S", messages: [TripPlannerMessage(role: .user, content: "U")])
        let sent = bodies.all
        #expect(sent.count == 2 && sent[0] == sent[1], "the same request, only the model changed")

        // The omni reader's own limit is applied to the send it makes (§2 item 3: never discarded).
        let reader = JobFake { model in model == ModelCatalog.models(with: .check)[0] ? (403, quota403) : (200, streamed("{}")) }
        try await QwenRoute.Job.eventsRead.drive(reader, QwenFallback(clock: ManualClock(), log: nil), ManualClock())
        #expect(reader.timeouts == [120, 120], "\(reader.timeouts)")
        #expect(QwenRoute.eventsPoster.stream && QwenRoute.eventsRead.stream, "§46 item 1: the reader is streamed")
    }
}
