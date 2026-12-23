import Foundation
import Synchronization
import Testing
@testable import NovaKit
@testable import NovaPorts

/// specs/model-routing.md §7 (T-046zl): the eleven acceptance rows, run against the generic engine alone — no vendor,
/// no HTTP. Only public behaviour is used (`order`, `report`, `confirm`, `newKey`, `restoreAll`, `states`,
/// `abilitiesAtOneLeft`, `removal`, `cooling`); `ModelMemory`'s internal fields (how a probe or a cooldown is stored)
/// are deliberately never constructed or read here, so they can change without changing this file.
///
/// The models are `a b c d e` — never a vendor name (§1 item 1: no function names a model; the list is injected).
private let aText = ModelSpec(model: "a", vendor: "dashscope", abilities: [.text, .search], expires: "2026-12-13")
private let bText = ModelSpec(model: "b", vendor: "dashscope", abilities: [.text, .search], expires: "2027-01-17")
private let cCheck = ModelSpec(model: "c", vendor: "dashscope", abilities: [.check], expires: "2027-02-02")
private let dPicture = ModelSpec(model: "d", vendor: "vision", abilities: [.check, .picture])
private let ePaid = ModelSpec(model: "e", vendor: "other", abilities: [.text], paid: true)

private let list: [ModelSpec] = [aText, bText, cCheck, dPicture, ePaid]

/// A store that keeps only bytes, like `UserDefaults`: a restart decodes them again, so this proves §4 item 2 is
/// really saved (and not just an object both routers happen to share).
private final class DataStore: ModelMemoryStore, Sendable {
    private let blob = Mutex<Data?>(nil)
    init(_ blob: Data? = nil) { self.blob.withLock { $0 = blob } }
    func load() -> ModelMemory? { blob.withLock { $0 }.flatMap { try? JSONDecoder().decode(ModelMemory.self, from: $0) } }
    func save(_ memory: ModelMemory) { blob.withLock { $0 = try? JSONEncoder().encode(memory) } }
    var bytes: Int { blob.withLock { $0?.count ?? 0 } }
}

private final class Lines: Sendable {
    private let m = Mutex<[String]>([])
    func add(_ l: String) { m.withLock { $0.append(l) } }
    var all: [String] { m.withLock { $0 } }
}

/// A router with the injected list, a manual clock and a fixed wall clock (so a saved date is checkable).
private func rig(_ store: any ModelMemoryStore = DataStore(), _ lines: Lines = Lines()) -> (ModelRouter, ManualClock) {
    let clock = ManualClock()
    return (ModelRouter(catalog: list, clock: clock, now: { Date(timeIntervalSince1970: 1_766_000_000) },
                        store: store, log: { lines.add($0) }), clock)
}

/// The models the list gives a function: §1 item 3 (the caller never passes its own list).
private func chain(_ r: ModelRouter, _ ability: ModelAbility) -> [String] { r.models(with: ability) }
private func order(_ r: ModelRouter, _ ability: ModelAbility) -> [String] { r.order(for: ability, within: chain(r, ability)) }

@Suite("T-046zl specs/model-routing.md §7 the one model list")
struct ModelRouterTests {
    @Test("T-046zl §1 rows 1-3: one list, abilities, a function asks for an ability and gets list order; a paid model only when allowed")
    func oneList() {
        let (r, _) = rig()
        #expect(chain(r, .text) == ["a", "b"])
        #expect(r.models(with: .text, paidAllowed: true) == ["a", "b", "e"], "paid only after explicit permission")
        #expect(r.models(with: .text, paidAllowed: false) == ["a", "b"])
        #expect(r.models(with: .search) == ["a", "b"])
        #expect(r.models(with: .check) == ["c", "d"])
        #expect(r.models(with: .picture) == ["d"], "§9's exception: pictures have one model")
        #expect(r.abilities(of: "a") == [.text, .search] && r.abilities(of: "zzz").isEmpty)
        #expect(r.left(for: .text) == 2 && r.left(for: .picture) == 1)
    }

    @Test("T-046zl §7 row 1 + row 2: a used-up model steps aside, and the step counts for every other function at once")
    func row1Row2() {
        let (r, _) = rig()
        #expect(order(r, .text) == ["a", "b"])
        // The first model's quota is used up: the second answers (the caller sees ["b"] to try).
        #expect(r.report(.quota, model: "a", function: "planner", to: "b") == true)
        #expect(order(r, .text) == ["b"])
        // Row 2: a different function, the same list — `a` searches too and is not called there either.
        #expect(order(r, .search) == ["b"])
        #expect(r.removal(for: "a")?.reason == ModelFailure.quota.rawValue)
        // §3 row 6: an unreadable answer is not a removal.
        #expect(r.report(.unreadable, model: "b", function: "planner", to: nil) == false)
        #expect(r.removal(for: "b") == nil && order(r, .text) == ["b"])
    }

    @Test("T-046zl §7 row 3 + §4 item 2: a restart reads the removal back from the saved bytes, with its reason and date")
    func row3Restart() {
        let store = DataStore()
        let (r, _) = rig(store)
        #expect(r.report(.quota, model: "a", function: "planner", to: "b") == true)
        #expect(store.bytes > 0, "the removal is written to the store, not only kept in the object")
        // A new process: a new router, the same saved bytes, a new clock.
        let (again, _) = rig(store, lines)
        #expect(again.removal(for: "a")?.at == Date(timeIntervalSince1970: 1_766_000_000))
        #expect(again.order(for: .text, within: chain(again, .text)) == ["b"])
        #expect(again.order(for: .search, within: chain(again, .search)) == ["b"])
        // §5 item 4: 设置 still shows why, and since when.
        let state = again.states().first { $0.model == "a" }
        #expect(state?.status == .removed && state?.reason == .quota && state?.since == Date(timeIntervalSince1970: 1_766_000_000))
    }

    @Test("T-046zl §7 row 3 (§3 row 3-5): 429, 5xx and a slow answer skip for 60 s and go back; the model is never removed")
    func row4Cooldown() {
        let (r, clock) = rig()
        for failure in [ModelFailure.rateLimited, .serverError, .tooSlow] {
            #expect(r.report(failure, model: "a", function: "live", to: "b") == false, "\(failure)")
            #expect(r.cooling("a") == true && r.removal(for: "a") == nil, "\(failure)")
            // §3's second rule: nothing else for pictures, so a skipped model is still tried, last.
            #expect(r.order(for: .text, within: ["a", "b"]) == ["b", "a"])
            clock.advance(by: .seconds(59))
            #expect(r.cooling("a") == true)
            clock.advance(by: .seconds(1))
            #expect(r.cooling("a") == false && r.order(for: .text, within: ["a", "b"]) == ["a", "b"])
        }
        // §5 item 4: a skipped model shows as skipped with the moment the skip ends.
        #expect(r.report(.serverError, model: "b", function: "live", to: nil) == false)
        let shown = r.states().first { $0.model == "b" }
        #expect(shown?.status == .skipped && shown?.since != nil)
        // A good answer clears the skip (§4 item 3).
        r.confirm("b")
        #expect(r.cooling("b") == false && r.removal(for: "b") == nil)
    }

    @Test("T-046zl §7 row 6 (§3 last three rows): a wrong key, no internet or our own 400 stop the call; nothing is remembered")
    func row6Stop() {
        let (r, _) = rig()
        for failure in [ModelFailure.keyMissing, .offline, .badRequest] {
            #expect(r.report(failure, model: "a", function: "planner", to: nil) == false, "\(failure)")
            #expect(r.removal(for: "a") == nil && r.cooling("a") == false, "\(failure)")
            #expect(r.order(for: .text, within: ["a", "b"]) == ["a", "b"], "\(failure)")
        }
        // Only the user's own two failures are hers to fix; our 400 is a log line (§3, §5 item 3).
        #expect(ModelFailure.keyMissing.tellsUser && ModelFailure.offline.tellsUser && !ModelFailure.badRequest.tellsUser)
        #expect(ModelFailure.badRequest.effect == .stop && ModelFailure.badRequest.record == "badRequest")
    }

    @Test("T-046zl §7 row 7 + row 8 (§4 item 3): all used up is empty, then each is tried once more, at most once an hour — across a restart, and independently per ability")
    func row7Row8Probe() {
        let store = DataStore()
        let (r, clock) = rig(store)
        r.report(.quota, model: "a", function: "planner", to: "b")
        r.report(.quota, model: "b", function: "planner", to: nil)
        #expect(r.left(for: .text) == 0)
        // The first call after the ability is empty re-probes each model once (§4 item 3: this finds a topped-up quota).
        #expect(order(r, .text) == ["a", "b"])
        // Inside the same hour it is empty again: the probe is not re-run on every call (§7 row 7: the caller fails).
        #expect(order(r, .text) == [])
        // §4 item 3 across a restart: the hour is saved, not remembered only in the running object.
        let (again, _) = rig(store)
        #expect(again.order(for: .text, within: chain(again, .text)) == [])
        // An ability probes on its own clock (§4 item 3 is per ability): `search` has never been probed, so its
        // first empty call re-probes even though `text` was probed at this same instant.
        #expect(order(r, .search) == ["a", "b"])
        #expect(order(r, .search) == [])
        clock.advance(by: .minutes(59))
        #expect(order(r, .text) == [] && order(r, .search) == [])
        clock.advance(by: .minutes(1))
        #expect(order(r, .text) == ["a", "b"])
        // Row 8: the re-probe answers, and §4 item 3's "the model answered" clears it for good.
        r.confirm("a")
        #expect(order(r, .text) == ["a"])
        #expect(r.removal(for: "b") != nil)
        #expect(r.removal(for: "a") == nil)
    }

    @Test("T-046zl §7 row 9 (§4 item 3): a new key for one vendor brings only that vendor's models; resetall brings every one")
    func row9Reset() {
        let (r, lines) = rig()
        #expect(r.report(.quota, model: "a", function: "planner", to: "b") == true)
        #expect(r.report(.quota, model: "d", function: "poster", to: nil) == true)
        #expect(r.report(.serverError, model: "b", function: "live", to: nil) == false)
        r.newKey(vendor: "dashscope")
        #expect(r.removal(for: "a") == nil, "a is a dashscope model: the new key covers it")
        #expect(r.removal(for: "d") != nil, "d is another vendor: the dashscope key says nothing about it")
        #expect(r.cooling("b") == false, "a reset also ends the skips")
        #expect(order(r, .text) == ["a", "b"])
        // "Try all models again".
        r.restoreAll()
        #expect(r.removal(for: "d") == nil)
        #expect(order(r, .picture) == ["d"] && order(r, .check) == ["c", "d"])
        #expect(lines.all.contains { $0.contains("restored") }, "\(lines.all)")
        // A reset with nothing removed changes nothing and still leaves the list whole.
        r.restoreAll()
        #expect(order(r, .text) == ["a", "b"])
    }

    @Test("T-046zl §7 row 10 (§4 item 1, §5 item 3): many calls fail on one model at once — one removal, marked once")
    func row10Concurrent() async {
        let (r, _) = rig()
        let fresh = Mutex<[Bool]>([])
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<24 {
                group.addTask {
                    fresh.withLock { $0.append(r.report(.quota, model: "a", function: "planner", to: "b")) }
                }
            }
        }
        let marks = fresh.withLock { $0 }
        #expect(marks.count == 24)
        #expect(marks.filter { $0 }.count == 1, "only the first call to mark it reports a fresh removal")
        #expect(r.removal(for: "a")?.reason == ModelFailure.quota.rawValue)
        // A call running next to the removal reads the shared state and loses the model too (§4 item 1).
        #expect(order(r, .text) == ["b"] && order(r, .search) == ["b"])
        // A second model removed by the same storm is its own removal.
        #expect(r.report(.modelMissing, model: "b", function: "planner", to: nil) == true)
        #expect(r.states().first { $0.model == "b" }?.reason == .modelMissing)
    }

    @Test("T-046zl §7 row 11 (§5 item 5): an ability down to one model warns in 设置 before it stops working")
    func row11OneLeft() {
        let (r, _) = rig()
        // check has c and d; picture has only d, so picture starts with one model, so it warns immediately.
        #expect(r.abilitiesAtOneLeft() == [.picture])
        #expect(r.report(.quota, model: "d", function: "poster", to: nil) == true)
        #expect(r.abilitiesAtOneLeft() == [.check], "check kept only c")
        r.restoreAll()
        #expect(r.report(.quota, model: "a", function: "planner", to: "b") == true)
        #expect(r.abilitiesAtOneLeft() == [.text, .search, .picture], "one text model left serves both abilities")
        #expect(r.report(.quota, model: "b", function: "planner", to: nil) == true)
        #expect(r.abilitiesAtOneLeft() == [.picture], "none left is not a warning, it is a failure (§5 item 2)")
    }

    @Test("T-046zl §2 item 3, §3: a model the list does not know is tried as working, and a chain is never reordered by luck")
    func unknownModels() {
        let (r, _) = rig()
        // A test chain (or a model whose line has not landed): kept, in the caller's order.
        #expect(r.order(for: .text, within: ["m1", "m2", "m3"]) == ["m1", "m2", "m3"])
        #expect(r.report(.quota, model: "m1", function: "planner", to: "m2") == true)
        #expect(r.order(for: .text, within: ["m1", "m2", "m3"]) == ["m2", "m3"])
        // A model that cannot do the job is not offered for it.
        #expect(r.order(for: .picture, within: ["a", "d"]) == ["d"])
    }
}

@Suite("T-046zl specs/model-routing.md §3 the vendor's reply decides the outcome")
struct ModelFailureTests {
    @Test("T-046zl §3: every row of the table has exactly one outcome")
    func effects() {
        #expect(ModelFailure.quota.effect == .remove && ModelFailure.modelMissing.effect == .remove
                    && ModelFailure.modelDenied.effect == .remove)
        #expect(ModelFailure.rateLimited.effect == .cooldown && ModelFailure.serverError.effect == .cooldown
                    && ModelFailure.tooSlow.effect == .cooldown)
        #expect(ModelFailure.unreadable.effect == .retry)
        #expect(ModelFailure.keyMissing.effect == .stop && ModelFailure.offline.effect == .stop
                    && ModelFailure.badRequest.effect == .stop)
        #expect(ModelRouter.cooldown == .seconds(60) && ModelRouter.reprobeEvery == .minutes(60))
        for f in ModelFailure.allCases { #expect(!f.record.isEmpty) }
    }

}
