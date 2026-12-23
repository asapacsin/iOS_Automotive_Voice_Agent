import Foundation
import Synchronization
import NovaKit

/// specs/model-routing.md §1 (T-046zl): the app has **one ordered list of models**; a function asks for an ability and
/// gets the models that have it, in list order. No function holds a list and no function names a model. Pure logic:
/// no networking and no vendor names here — the table and the vendor's error codes live in the adapter
/// (`NovaRealtime.ModelCatalog`).
public enum ModelAbility: String, Sendable, Hashable, CaseIterable {
    case text
    case search
    case check
    case picture
}

/// One line of the list (§6 item 2: a model is added by one line: name, abilities, expiry date).
public struct ModelSpec: Sendable, Hashable {
    public let model: String
    /// §4 item 3: a saved key for this vendor brings its models back.
    public let vendor: String
    public let abilities: Set<ModelAbility>
    /// §6 item 5: a `paid` model is used only after the owner allows it and only after all free ones.
    public let paid: Bool
    /// The free quota's expiry date (`yyyy-MM-dd`), for 设置. §6 item 1 orders the list by it; nothing is computed here.
    public let expires: String?

    public init(model: String, vendor: String, abilities: [ModelAbility], paid: Bool = false, expires: String? = nil) {
        self.model = model
        self.vendor = vendor
        self.abilities = Set(abilities)
        self.paid = paid
        self.expires = expires
    }
}

/// §3: what happened. The table's three outcomes are `effect`; §5.3's record line uses `record` (an enum word, never
/// a key or user text).
public enum ModelFailure: String, Sendable, Hashable, CaseIterable {
    case quota
    case modelMissing
    case modelDenied
    case rateLimited
    case serverError
    case tooSlow
    case unreadable
    case keyMissing
    case offline
    case badRequest

    public enum Effect: String, Sendable, Hashable {
        /// §3: the model is removed and saved (§4).
        case remove
        /// §3: skipped for `ModelRouter.cooldown`.
        case cooldown
        /// §3: the next model is tried; nothing is remembered.
        case retry
        /// §3: the call stops at once (the same key fails everywhere; a request bug is ours).
        case stop
    }

    public var effect: Effect {
        switch self {
        case .quota, .modelMissing, .modelDenied: return .remove
        case .rateLimited, .serverError, .tooSlow: return .cooldown
        case .unreadable: return .retry
        case .keyMissing, .offline, .badRequest: return .stop
        }
    }

    /// §3: only after a stop is the user told (and only `keyMissing` / `offline` are hers to fix).
    public var tellsUser: Bool { self == .keyMissing || self == .offline }

    public var record: String { rawValue }
}

/// Why a model is off the list, and when it happened (§5 item 4).
public struct ModelRemoval: Sendable, Hashable, Codable {
    /// A `ModelFailure.rawValue`.
    public var reason: String
    /// Wall clock, so the date survives a restart.
    public var at: Date

    public init(reason: String, at: Date) {
        self.reason = reason
        self.at = at
    }
}

/// The saved state (§4 item 2: a removal is saved on the device, so it survives an app restart).
public struct ModelMemory: Sendable, Hashable, Codable {
    public var removed: [String: ModelRemoval]
    public var probedAt: Date?
    public var probes: [String: Date]

    public init(removed: [String: ModelRemoval] = [:], probedAt: Date? = nil, probes: [String: Date] = [:]) {
        self.removed = removed
        self.probedAt = probedAt
        self.probes = probes
    }

    private enum CodingKeys: String, CodingKey { case removed, probedAt, probes }
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        removed = try values.decodeIfPresent([String: ModelRemoval].self, forKey: .removed) ?? [:]
        probedAt = try values.decodeIfPresent(Date.self, forKey: .probedAt)
        probes = try values.decodeIfPresent([String: Date].self, forKey: .probes) ?? [:]
    }
}

/// The port the app implements (`UserDefaults`), like `BudgetStore`.
public protocol ModelMemoryStore: Sendable {
    func load() -> ModelMemory?
    func save(_ memory: ModelMemory)
}

/// A store kept in memory only (tests, and before the app sets its own).
public final class MemoryModelStore: ModelMemoryStore {
    private let memory = Mutex<ModelMemory?>(nil)
    public init(_ initial: ModelMemory? = nil) { memory.withLock { $0 = initial } }
    public func load() -> ModelMemory? { memory.withLock { $0 } }
    public func save(_ m: ModelMemory) { memory.withLock { $0 = m } }
}

/// 设置 (§5 item 4): one model's state.
public enum ModelStatus: String, Sendable, Hashable {
    case working
    case skipped
    case removed
}

public struct ModelState: Sendable, Hashable {
    public let model: String
    public let status: ModelStatus
    /// Why it is skipped or removed; nil while working.
    public let reason: ModelFailure?
    /// When it happened (removed), or when the skip ends (`skipped`).
    public let since: Date?
    public let abilities: [ModelAbility]
    public let expires: String?

    public init(model: String, status: ModelStatus, reason: ModelFailure?, since: Date?, abilities: [ModelAbility],
                expires: String?) {
        self.model = model
        self.status = status
        self.reason = reason
        self.since = since
        self.abilities = abilities
        self.expires = expires
    }
}

/// specs/model-routing.md §2–§5: the one state machine every model call goes through.
///
/// - One removal counts for every function at once, including a call already running next to it (§4 item 1): the state
///   is one process-wide object, read again before every attempt.
/// - Removals are saved (§4 item 2) and come back only on a new vendor key, on the owner's "Try all models again", or
///   by the hourly re-probe when nothing with the ability is left (§4 item 3).
/// - A model is removed once when several calls fail on it at the same time (§7 row 10): the mark logs only the first.
/// - §3: 429 / 5xx / too slow skip for `cooldown` (60 s), never remove.
public final class ModelRouter: Sendable {
    /// §3: a skipped model is used again after this long.
    public static let cooldown = NovaDuration.seconds(60)
    /// §4 item 3: an ability with no model left is re-probed at most this often.
    public static let reprobeEvery = NovaDuration.minutes(60)

    /// The list, in order (§1 item 1). Empty in a unit test that injects its own models.
    public let catalog: [ModelSpec]
    private struct State {
        var memory: ModelMemory
        var cooledUntil: [String: NovaInstant] = [:]
        var probes: [ModelAbility: NovaInstant] = [:]
        var cooledReasons: [String: ModelRemoval] = [:]
        var store: any ModelMemoryStore
        var budget: CallBudget?
        var log: (@Sendable (String) -> Void)?
    }

    private let clock: any NovaClock
    private let now: @Sendable () -> Date
    private let state: Mutex<State>

    public init(catalog: [ModelSpec] = [], clock: any NovaClock = SystemClock(),
                now: @escaping @Sendable () -> Date = { Date() }, store: any ModelMemoryStore = MemoryModelStore(),
                budget: CallBudget? = nil, log: (@Sendable (String) -> Void)? = nil) {
        self.catalog = catalog
        self.clock = clock
        self.now = now
        self.state = Mutex(State(memory: store.load() ?? ModelMemory(), store: store, budget: budget, log: log))
    }

    /// The app attaches its own store, budget and log at start (like `CallBudget.setStore`).
    public func setStore(_ store: any ModelMemoryStore) {
        let loaded = store.load()
        state.withLock { s in s.store = store; s.memory = loaded ?? ModelMemory() }
    }

    public func setBudget(_ budget: CallBudget) { state.withLock { $0.budget = budget } }

    public func setLog(_ log: @escaping @Sendable (String) -> Void) { state.withLock { $0.log = log } }

    public func abilities(of model: String) -> Set<ModelAbility> {
        catalog.first { $0.model == model }?.abilities ?? []
    }

    /// §1 item 3: the models that have `ability`, in list order. A paid model is listed only when the owner allowed it
    /// (§6 item 5); `ModelCatalog.paidAllowed` is the single place that says so.
    public func models(with ability: ModelAbility, paidAllowed: Bool = false) -> [String] {
        (catalog.filter { $0.abilities.contains(ability) && !$0.paid }
         + (paidAllowed ? catalog.filter { $0.abilities.contains(ability) && $0.paid } : [])).map(\.model)
    }

    /// §4: is `model` off the list now.
    public func removal(for model: String) -> ModelRemoval? {
        state.withLock { $0.memory.removed[model] }
    }

    public func removedModels() -> [String] { state.withLock { $0.memory.removed.keys.sorted() } }

    /// §3: is `model` skipped for a minute now.
    public func cooling(_ model: String) -> Bool {
        let at = clock.now
        return state.withLock { s in s.cooledUntil[model].map { at < $0 } ?? false }
    }

    /// §2/§3/§4: the models of `models` to try, in order; empty means none is left.
    ///
    /// A model the list does not know is treated as working (a test chain, or a model added before its line lands).
    /// Skipped models go last so a one-model ability still tries (§3's second rule); when everything with the ability
    /// is removed, all of them are tried once more, at most once an hour (§4 item 3).
    public func order(for ability: ModelAbility, within models: [String]) -> [String] {
        let listed = models.filter { abilities(of: $0).isEmpty || abilities(of: $0).contains(ability) }
        let at = clock.now
        let date = now()
        return state.withLock { s in
            let open = listed.filter { s.memory.removed[$0] == nil }
            if !open.isEmpty {
                return open.filter { s.cooledUntil[$0].map { at >= $0 } ?? true }
                    + open.filter { s.cooledUntil[$0].map { at < $0 } ?? false }
            }
            guard !listed.isEmpty else { return [] }
            if let last = s.probes[ability] {
                guard at - last >= Self.reprobeEvery else { return [] }
            } else if let last = s.memory.probes[ability.rawValue] ?? s.memory.probedAt {
                guard date.timeIntervalSince(last) >= 3600 else { return [] }
            }
            s.probes[ability] = at
            s.memory.probes[ability.rawValue] = date
            s.store.save(s.memory)
            s.budget?.clearQuota(models: listed)
            return listed
        }
    }

    /// §3/§4: what a reply costs the model. Returns whether this call removed it (the first call to do so, §7 row 10).
    /// `function` and `next` are only for the record line (§5 item 3).
    @discardableResult
    public func report(_ failure: ModelFailure, model: String, function: String, to next: String?) -> Bool {
        let at = clock.now
        let date = now()
        let fresh: Bool = state.withLock { s in
            switch failure.effect {
            case .stop, .retry:
                return false
            case .cooldown:
                s.cooledUntil[model] = at + Self.cooldown
                s.cooledReasons[model] = ModelRemoval(reason: failure.rawValue, at: date)
                return false
            case .remove:
                let was = s.memory.removed[model] != nil
                if !was { s.memory.removed[model] = ModelRemoval(reason: failure.rawValue, at: date) }
                s.cooledUntil.removeValue(forKey: model)
                s.store.save(s.memory)
                // §4/§32: the day's quota breaker is the same news twice. It must not keep a model the router has
                // already given another chance blocked (§10: one removal record, not two ledgers).
                return !was
            }
        }
        return fresh
    }

    /// §4 item 3: the model answered, so whatever made it leave is gone.
    public func confirm(_ model: String) {
        let changed: Bool = state.withLock { s in
            guard s.memory.removed[model] != nil else {
                s.cooledUntil.removeValue(forKey: model)
                return false
            }
            s.memory.removed.removeValue(forKey: model)
            s.cooledUntil.removeValue(forKey: model)
            s.store.save(s.memory)
            return true
        }
        if changed {
            state.withLock { $0.budget }?.clearQuota(models: [model])
            line("model back model=\(model)")
        }
    }

    /// §4 item 3 / §5: "Try all models again".
    public func restoreAll() { restore(vendor: nil) }

    /// §4 item 3: the owner saved a new key for this vendor.
    public func newKey(vendor: String) { restore(vendor: vendor) }

    private func restore(vendor: String?) {
        let names: [String] = state.withLock { s in
            let selected = catalog.filter { vendor == nil || $0.vendor == vendor }
            let names = vendor == nil
                ? Set(catalog.map(\.model)).union(s.memory.removed.keys).union(s.cooledUntil.keys)
                : Set(selected.map(\.model))
            for model in names {
                s.memory.removed.removeValue(forKey: model)
                s.cooledUntil.removeValue(forKey: model)
                s.cooledReasons.removeValue(forKey: model)
            }
            for ability in Set(selected.flatMap(\.abilities)) {
                s.probes.removeValue(forKey: ability)
                s.memory.probes.removeValue(forKey: ability.rawValue)
            }
            if vendor == nil { s.probes.removeAll(); s.memory.probes.removeAll() }
            s.memory.probedAt = nil
            s.store.save(s.memory)
            s.budget?.clearQuota(models: Array(names))
            return names.sorted()
        }
        line("models restored vendor=\(vendor ?? "all") count=\(names.count)")
    }

    /// §5 item 4: 设置 shows every model as working, skipped or removed, with the reason and date.
    public func states() -> [ModelState] {
        let at = clock.now
        return state.withLock { s in
            catalog.map { spec in
                if let r = s.memory.removed[spec.model] {
                    return ModelState(model: spec.model, status: .removed, reason: ModelFailure(rawValue: r.reason),
                                      since: r.at, abilities: spec.abilities.sorted { $0.rawValue < $1.rawValue },
                                      expires: spec.expires)
                }
                if let until = s.cooledUntil[spec.model], at < until {
                    let why = s.cooledReasons[spec.model]
                    return ModelState(model: spec.model, status: .skipped, reason: why.flatMap { ModelFailure(rawValue: $0.reason) }, since: why?.at,
                                      abilities: spec.abilities.sorted { $0.rawValue < $1.rawValue }, expires: spec.expires)
                }
                return ModelState(model: spec.model, status: .working, reason: nil, since: nil,
                                  abilities: spec.abilities.sorted { $0.rawValue < $1.rawValue }, expires: spec.expires)
            }
        }
    }

    /// §5 item 5: an ability down to one model, before the function stops working.
    public func abilitiesAtOneLeft() -> [ModelAbility] {
        state.withLock { s in
            ModelAbility.allCases.filter { ability in
                let with = catalog.filter { $0.abilities.contains(ability) && !$0.paid }
                return !with.isEmpty && with.filter { s.memory.removed[$0.model] == nil }.count == 1
            }
        }
    }

    /// §7 row 2: a function's own answer count, for the caller that must say what cannot be done (§5 item 2).
    public func left(for ability: ModelAbility) -> Int {
        state.withLock { s in models(with: ability).filter { s.memory.removed[$0] == nil }.count }
    }

    private func line(_ text: String) { state.withLock { $0.log }?(text) }
}

/// A check that failed must not become a successful empty result.
public enum ModelRoutingFailure: Error, Sendable, Equatable {
    case unreadable
    case unavailable(ModelFailure)
}
