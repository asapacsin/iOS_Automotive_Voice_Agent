import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Synchronization
import NovaKit
import NovaPorts

/// F-15b §50 item 10 (T-040x), F-18 §36 (T-046y), and now **specs/model-routing.md §2–§5 (T-046zl)**: runs one request
/// over the models that have the job's ability, in the one list's order. Model Studio counts free quota and rate limits
/// per model for the whole account, so another model (not another key) gives more room; gateways do the same (LiteLLM
/// fallbacks and cooldowns).
///
/// - §1: the chain a route carries is `ModelCatalog.table` filtered by `QwenRoute.Job.ability`; this class holds no list.
/// - §2: each model is tried at most once per call, all tries inside the function's one deadline (`QwenRoute.budget`),
///   and the first good answer ends the call.
/// - §3: the outcome comes from `ModelFailure` — quota, a missing model, or a model this key may not use **removes** it;
///   a 429, a 5xx or a slow answer skips it for 60 s; an empty or unreadable answer only moves on; a wrong key, no
///   internet or our own bad 400 stops the call at once with one request sent.
/// - §4: the state is `ModelRouter` — one removal counts for every function at once, including a call already running
///   next to it, and is saved on the device. It comes back on a new key, on "Try all models again", or by the hourly
///   re-probe when nothing with the ability is left.
/// - §5: never a hidden failure — when nothing is left the call throws `BudgetRefused(.quota)` or
///   `ModelRoutingFailure.unavailable(reason)`, so the function says it could not run and why instead of answering
///   "none found" or "too slow". It never returns a failed reply as if it were an answer. Every switch and removal
///   writes one record line with the job, the two model names and the reason (`ModelRouter.report`; enums and model
///   names only; I-8).
public final class QwenFallback: Sendable {
    public enum Reason: String, Sendable, Hashable {
        case rateLimit = "rate"
        case quota
        case server
        case slow
        case missing
        case denied
        case unreadable
        case key
        case offline
        case request

        /// §3: does this outcome move to the next model, and does it take the model off the list.
        var failure: ModelFailure {
            switch self {
            case .quota: return .quota
            case .rateLimit: return .rateLimited
            case .server: return .serverError
            case .slow: return .tooSlow
            case .missing: return .modelMissing
            case .denied: return .modelDenied
            case .unreadable: return .unreadable
            case .key: return .keyMissing
            case .offline: return .offline
            case .request: return .badRequest
            }
        }
    }

    /// The state every function shares (`ModelCatalog.shared` in the app). A restart reads the saved removals back.
    private let router: ModelRouter
    private let clock: any NovaClock
    private struct State {
        var log: (@Sendable (String) -> Void)?
        var budget: CallBudget?
    }

    private let state: Mutex<State>

    /// One process-wide state, so every client sees the same removals (all keys share the model's limits): §4 item 1.
    /// F-18 §32: the app attaches `CallBudget.shared` at start (`setBudget`); tests that use it get none.
    public static let shared = QwenFallback(router: ModelCatalog.shared)

    /// A fallback with its own state (tests, and any caller that wants a record that does not touch the app's).
    public convenience init(clock: any NovaClock = SystemClock(), budget: CallBudget? = nil,
                            log: (@Sendable (String) -> Void)? = nil) {
        self.init(router: ModelRouter(catalog: ModelCatalog.table, clock: clock, budget: budget), clock: clock, budget: budget, log: log)
    }

    /// `router` carries the list and the saved state; a test builds its own (`ModelRouter(catalog:clock:store:)`).
    public init(router: ModelRouter, clock: any NovaClock = SystemClock(), budget: CallBudget? = nil,
                log: (@Sendable (String) -> Void)? = nil) {
        self.router = router
        self.clock = clock
        state = Mutex(State(log: log, budget: budget))
        if let budget { router.setBudget(budget) }
        if let log { router.setLog(log) }
    }

    public func setBudget(_ budget: CallBudget) {
        state.withLock { $0.budget = budget }
        router.setBudget(budget)
    }

    /// The app's log sink for the fallback lines.
    public func setLog(_ log: @escaping @Sendable (String) -> Void) {
        state.withLock { $0.log = log }
        router.setLog(log)
    }

    /// §3 row 1–2: a used-up quota or an unusable model removes the model; §3 row 3–5 only skips it.
    public static func reason(status: Int, body: Data) -> Reason? {
        guard let failure = ModelFailure.dashScope(status: status, body: body) else { return nil }
        switch failure {
        case .quota: return .quota
        case .rateLimited: return .rateLimit
        case .serverError: return .server
        case .tooSlow: return .slow
        case .modelMissing: return .missing
        case .modelDenied: return .denied
        case .unreadable: return .unreadable
        case .keyMissing: return .key
        case .offline: return .offline
        case .badRequest: return .request
        }
    }

    /// §47 item 5: the start of the Responses API's message when the free quota is used up.
    // T-096i: understanding only: the vendor's own error message, matched by prefix, never shown or sent.
    public static let freeQuotaMessage = "Free quota exhausted"

    /// The error `message` of a reply (`{"message"}` or `{"error": {"message"}}`); read only to compare its start.
    static func errorMessage(_ body: Data) -> String? {
        for o in QwenWebSearchClient.objects(body) {
            if let m = o["error"]?["message"]?.stringValue, !m.isEmpty { return m }
            if let m = o["message"]?.stringValue, !m.isEmpty { return m }
        }
        return nil
    }

    /// F-18 §32 item 3: a DashScope reply that says the quota is used up (`QuotaError.dashScope`).
    public static func quotaError(status: Int, body: Data) -> Bool {
        let objects = QwenWebSearchClient.objects(body)
        let code = QwenWebSearchClient.errorCode(body)
        let message = objects.lazy.compactMap { $0["message"]?.stringValue ?? $0["error"]?["message"]?.stringValue }.first
        return QuotaError.dashScope(status: status, code: code, message: message)
    }

    /// Why `model` is off the call list now, if it is (§5 item 4). The stored reason, never a guess: a model removed
    /// because it is missing must not be shown in 设置 as a used-up quota.
    public func skipped(model: String) -> Reason? {
        guard let state = router.states().first(where: { $0.model == model }), state.status != .working else { return nil }
        return state.reason.map { reason(of: $0) }
    }

    /// Why the first model of `job` is skipped now, if it is.
    public func skipped(_ job: QwenRoute.Job) -> Reason? { skipped(model: QwenRoute.route(job).model) }

    /// §36 item 4 / §5 item 4: every model's state for the 设置 page.
    public func states() -> [ModelState] { router.states() }

    /// §5 item 5: the abilities down to one model.
    public func abilitiesAtOneLeft() -> [ModelAbility] { router.abilitiesAtOneLeft() }

    /// §4 item 3: the owner saved a new key for that vendor.
    public func newKey(vendor: String) { router.newKey(vendor: vendor) }

    /// §4 item 3: "Try all models again".
    public func restoreAll() { router.restoreAll() }

    /// The models removed now, for the 设置 page's diagnostics.
    public func usedUpModels() -> [String] {
        router.removedModels()
    }

    public typealias Attempt = (_ route: QwenRoute, _ timeout: NovaDuration?) async throws -> (status: Int, body: Data)
    /// §3 row 6 / §6 item 4: is a 200 answer one this function can use. Same code for every model.
    public typealias Acceptable = (_ status: Int, _ body: Data) -> Bool

    /// A 200 that is not readable is `unreadable`; anything else is judged by the vendor's reply.
    public static func ok200(_ status: Int, _ body: Data) -> Bool { status == 200 }

    /// Runs one request over the list per the rules above. `attempt` builds and sends the body for the route it
    /// is given (`route.entry` is the model to send); `timeout` is the remaining budget for a later entry (nil: the
    /// caller's own). `request` is the request's content for the §32 repeat key; never logged.
    public func run(_ route: QwenRoute, request: String = "", limit: NovaDuration? = nil, acceptable: @escaping Acceptable = QwenFallback.ok200,
                    _ attempt: Attempt) async throws -> (status: Int, body: Data) {
        let started = clock.now
        let callBudget = limit ?? route.budget
        let models = route.chain.map(\.model)
        let removed = Set(models.filter { router.removal(for: $0) != nil })
        let order = router.order(for: route.job.ability, within: models)
        guard !order.isEmpty else {
            // §5 item 2: nothing is left to try, and that is a failure with a reason, never "none found". §3's table
            // says which kind it was: a used-up quota, a model busy for a minute, or a chain this build got wrong.
            let off = router.states().filter { models.contains($0.model) && $0.status != .working }
            let why = off.first(where: { $0.status == .removed })?.reason ?? off.first?.reason
            switch why {
            case nil: throw ModelRoutingFailure.unavailable(.badRequest)       // §1 item 4: the list is not in this build
            case .some(.quota): throw BudgetRefused(.quota)                    // §3 row 1: the chain is used up
            case .some(let failure): throw ModelRoutingFailure.unavailable(failure)
            }
        }
        let probing = removed.intersection(order)
        let byModel = Dictionary(uniqueKeysWithValues: route.chain.map { ($0.model, $0) })
        var last: (status: Int, body: Data)?
        var lastFailure: ModelFailure?
        var moved: (from: String, reason: Reason)?
        for (index, model) in order.enumerated() {
            // §5 item 3: the record names the model this call moves on to, so a log shows both ends of a switch.
            let next = index + 1 < order.count ? order[index + 1] : nil
            try Task.checkCancellation()
            guard let entry = byModel[model] else { continue }
            // A removal by another running function applies before this attempt, too.
            if router.removal(for: model) != nil && !probing.contains(model) { continue }
            let r = route.on(entry)
            var timeout: NovaDuration?
            if let total = callBudget {
                let remaining = total - (clock.now - started)
                guard remaining > .zero else { throw URLError(.timedOut) }
                timeout = remaining
            }
            if let moved { line("qwen fallback job=\(route.job.rawValue) from=\(moved.from) to=\(entry.model) reason=\(moved.reason.rawValue)") }
            // §4 item 3: a re-probe's once-an-hour window starts when its request really goes out.
            if probing.contains(model) { router.beginProbe(route.job.ability) }
            switch ask(r, request) {
            case .allow: break
            case .refuse(.quota):
                // §5 item 3: `report` writes the record line (function, both models, the reason); F-18 §36's shorter
                // line stays for the diagnostics that already read it, once per removal (§7 row 10).
                if router.report(.quota, model: model, function: route.job.rawValue, to: next) {
                    line("qwen exhausted model=\(model) reason=quota")
                }
                lastFailure = .quota
                moved = (model, .quota)
                continue
            case .refuse(let why): throw BudgetRefused(why)
            }
            let result: (status: Int, body: Data)
            do {
                result = try await counted(r, timeout, attempt)
            } catch {
                if error is CancellationError || Task.isCancelled || (error as? URLError)?.code == .cancelled { throw CancellationError() }
                let failure = ModelFailure.transport(error)
                if failure.effect == .stop { throw error }
                router.report(failure, model: model, function: route.job.rawValue, to: next)
                lastFailure = failure
                moved = (model, reason(of: failure))
                continue
            }
            if let total = callBudget, clock.now - started >= total { throw URLError(.timedOut) }
            // §3 note 1: the error code and the vendor's published message decide first. A vendor error carried in an
            // HTTP 200 body is that row of the table, not an unreadable answer; only a reply the table calls clean
            // is then judged for readability (§6 item 4: the same check for every model).
            guard let why = Self.reason(status: result.status, body: result.body) else {
                if !acceptable(result.status, result.body) {
                    lastFailure = .unreadable
                    moved = (model, .unreadable)
                    continue
                }
                router.confirm(model)
                return result
            }
            if why.failure.effect == .stop {
                line("qwen stop job=\(route.job.rawValue) model=\(model) reason=\(why.rawValue)")
                return result
            }
            if router.report(why.failure, model: model, function: route.job.rawValue, to: next) {
                line("qwen exhausted model=\(model) reason=\(why.failure.record)")
            }
            last = result
            lastFailure = why.failure
            moved = (model, why)
        }
        if lastFailure == .unreadable { throw ModelRoutingFailure.unreadable }
        if models.allSatisfy({ router.removal(for: $0) != nil }) {
            if let lastFailure, lastFailure != .quota { throw ModelRoutingFailure.unavailable(lastFailure) }
            throw BudgetRefused(.quota)
        }
        if let last { return last }
        if lastFailure == .quota { throw BudgetRefused(.quota) }
        // Nothing answered and nothing was removed: another running call took every model of this chain out from
        // under it (§4 item 1). That is "no model left", never "too slow" (§5 item 2).
        throw ModelRoutingFailure.unavailable(lastFailure ?? .serverError)
    }

    private func reason(of failure: ModelFailure) -> Reason {
        switch failure {
        case .quota: return .quota
        case .rateLimited: return .rateLimit
        case .serverError: return .server
        case .tooSlow: return .slow
        case .modelMissing: return .missing
        case .modelDenied: return .denied
        case .unreadable: return .unreadable
        case .keyMissing: return .key
        case .offline: return .offline
        case .badRequest: return .request
        }
    }

    private func ask(_ route: QwenRoute, _ request: String) -> BudgetDecision {
        guard let budget else { return .allow }
        let paid = route.job.paid
        return budget.ask(paid, model: route.model, key: CallBudget.key(paid, model: route.model, text: request))
    }

    /// One attempt, reported to the budget (tokens from the reply's `usage`, the quota breaker).
    private func counted(_ route: QwenRoute, _ timeout: NovaDuration?, _ attempt: Attempt) async throws -> (status: Int, body: Data) {
        do {
            let r = try await attempt(route, timeout)
            budget?.done(route.job.paid, model: route.model,
                         ok: r.status == 200 && QwenWebSearchClient.errorCode(r.body) == nil,
                         tokens: CallBudget.reportedTokens(r.body), quotaError: Self.quotaError(status: r.status, body: r.body))
            return r
        } catch {
            budget?.done(route.job.paid, model: route.model, ok: false, tokens: nil)
            throw error
        }
    }

    private var budget: CallBudget? { state.withLock { $0.budget } }

    private func line(_ text: String) {
        state.withLock { $0.log }?(text)
    }
}

extension QwenRoute.Job {
    /// F-18 §32 item 1: the budget's name for the route.
    public var paid: PaidRoute {
        switch self {
        case .live: .qwenLive
        case .picker: .qwenPicker
        case .ground: .qwenGround
        case .planner: .qwenPlanner
        case .eventsSearch, .eventsExtract, .eventsRead, .eventsPoster: .qwenEvents
        }
    }
}

extension URLRequest {
    /// A backup call's remaining budget, as the request's timeout.
    mutating func limit(_ timeout: NovaDuration?) {
        if let timeout { timeoutInterval = Double(timeout.milliseconds) / 1000 }
    }
}
