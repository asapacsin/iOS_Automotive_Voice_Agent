import Foundation
import NovaPorts

/// specs/model-routing.md §4 item 2 (T-046zl): the removed models live in `UserDefaults`, so a removal survives an app
/// restart. Same shape as `DefaultsBudgetStore`; the record holds model names, an enum word and a date (no keys, no
/// user text).
final class DefaultsModelStore: ModelMemoryStore, @unchecked Sendable {
    static let key = "modelRouterMemory"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func load() -> ModelMemory? {
        defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(ModelMemory.self, from: $0) }
    }

    func save(_ memory: ModelMemory) {
        if let data = try? JSONEncoder().encode(memory) { defaults.set(data, forKey: Self.key) }
    }
}
