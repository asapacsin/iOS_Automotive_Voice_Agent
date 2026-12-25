import Foundation
import NovaPorts

/// specs/model-routing.md §4 item 2 (T-046zl): the removed models live in `UserDefaults`, so a removal survives an app
/// restart. Same shape as `DefaultsBudgetStore`; the record holds model names, an enum word and a date (no keys, no
/// user text).
///
/// §5 item 1 (review 2026-12-24): a record this store cannot read, or a write `UserDefaults` refused, is a failure and
/// is recorded as one. Read with `try?` it was a quiet reset to "nothing is removed", so the app called a used-up model
/// again after every launch and the log said nothing about it.
final class DefaultsModelStore: ModelMemoryStore, @unchecked Sendable {
    static let key = "modelRouterMemory"
    private let defaults: UserDefaults
    private let onLine: @Sendable (String) -> Void

    init(defaults: UserDefaults = .standard, onLine: @escaping @Sendable (String) -> Void = { _ in }) {
        self.defaults = defaults
        self.onLine = onLine
    }

    func load() -> ModelMemory? {
        guard let data = defaults.data(forKey: Self.key) else { return nil }
        do {
            return try JSONDecoder().decode(ModelMemory.self, from: data)
        } catch {
            // The error's own type name only: never a value, never user text (I-8).
            onLine("model memory unreadable error=\(type(of: error))")
            return nil
        }
    }

    func save(_ memory: ModelMemory) {
        do {
            defaults.set(try JSONEncoder().encode(memory), forKey: Self.key)
        } catch {
            onLine("model memory not saved error=\(type(of: error))")
        }
    }
}
