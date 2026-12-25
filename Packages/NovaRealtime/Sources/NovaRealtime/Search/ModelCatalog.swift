import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import NovaKit
import NovaPorts

/// specs/model-routing.md §8 (T-046zl): NovaDrive's one model list, and the vendor half of the routing rules —
/// the Model Studio error codes behind the table in §3. Everything else about routing is generic and lives in
/// `ModelRouter` (NovaPorts). §10: this replaces the per-job lists of F-18 §36 items 1–4 and §40 item 2, and the model
/// order of §48 item 1; §40 item 3's "only these models may be called" stays (`allowedModels`).
///
/// Tested with the owner's key on 2026-12-22. All are free models on the Beijing account; §6 item 1: earliest free-quota
/// expiry first. `kimi-k3.1-pro` comes after `deepseek-v4.1-flash-1017` for `check` because in testing (PC 2026-12-22)
/// it gave one event another event's venue and hour (§8's note).
public enum ModelCatalog {
    /// The vendor whose key gates these models (§4 item 3: saving a new key for this vendor brings them back).
    public static let vendor = "dashscope"

    /// §6 item 5: the owner has allowed no paid model (F-18 §40 item 1: free quota only). A `paid` line is listed only
    /// when this is true, and always after the free ones.
    public static let paidAllowed = false

    /// §8: the one ordered list. A new model is one line here (§6 item 2).
    public static let table: [ModelSpec] = [
        ModelSpec(model: "qwen3.5-omni-flash", vendor: vendor, abilities: [.check, .picture]),
        ModelSpec(model: "qwen3.8-max-0902", vendor: vendor, abilities: [.text], expires: "2026-12-01"),
        ModelSpec(model: "deepseek-v4.1-flash", vendor: vendor, abilities: [.text, .search], expires: "2026-12-13"),
        ModelSpec(model: "deepseek-v4.1-flash-1017", vendor: vendor, abilities: [.text, .search, .check],
                  expires: "2027-01-17"),
        ModelSpec(model: "kimi-k3.1-pro", vendor: vendor, abilities: [.text, .check], expires: "2027-02-02"),
        ModelSpec(model: "qwen4-max", vendor: vendor, abilities: [.text, .search], expires: "2027-02-14"),
    ]

    /// F-18 §40 item 3: the only models any job may call — now the list itself, so a line here is the only change.
    public static let allowedModels: Set<String> = Set(table.map(\.model))

    /// The app's one routing state (§4: shared by every function, saved on the device). The app attaches its store,
    /// budget and log at start (`AgentRuntime`).
    public static let shared = ModelRouter(catalog: table)

    /// §1 item 3: the models with an ability, in list order.
    public static func models(with ability: ModelAbility) -> [String] {
        shared.models(with: ability, paidAllowed: paidAllowed)
    }
}

extension QwenRoute.Job {
    /// §9: which ability a function asks for. A function never names a model (§1 item 1).
    public var ability: ModelAbility {
        switch self {
        case .live, .ground, .eventsSearch: return .search
        case .picker, .planner, .eventsExtract: return .text
        case .eventsRead: return .check
        case .eventsPoster: return .picture
        }
    }
}

extension ModelFailure {
    /// §3: decide from the error code first, then from the vendor's published message; an unknown error is a server
    /// error. Codes: alibabacloud.com/help/en/model-studio/error-code (T-046zl): `InvalidApiKey` 401,
    /// `AccessDenied` / `Model.AccessDenied` / `PERMISSION_DENIED` 403 (a model this key may not use),
    /// `ModelNotFound` 404, `AllocationQuota.FreeTierOnly` 403 and `Throttling.AllocationQuota` /
    /// `BudgetLimitExceeded` 429 (free quota used up), and 5xx from the service.
    /// nil means the reply carries no failure (HTTP 200).
    public static func dashScope(status: Int, body: Data) -> ModelFailure? {
        let code = QwenWebSearchClient.errorCode(body) ?? ""
        if status == 200 && code.isEmpty { return nil }
        let lower = code.lowercased()
        if ["invalidapikey", "invalid_api_key", "invalidaccesskeyid", "unauthorized"].contains(lower) { return .keyMissing }
        if QwenFallback.quotaError(status: status, body: body) { return .quota }
        // Only a model's exhausted quota removes it; rate-quota errors on 429 remain transient.
        if ["insufficient_quota", "arrearage", "insufficientbalance", "prepaidbilloverdue"].contains(lower) { return .quota }
        if status == 403 && lower.contains("quota") { return .quota }
        if status == 403, let message = QwenFallback.errorMessage(body),
           message.hasPrefix(QwenFallback.freeQuotaMessage) { return .quota }
        if ["modelnotfound", "model.notfound", "model_not_found"].contains(lower) { return .modelMissing }
        switch status {
        case 401: return .keyMissing
        case 403: return code.isEmpty ? .serverError : .modelDenied
        case 404: return code.isEmpty ? .serverError : .modelMissing
        case 429: return .rateLimited
        case 400: return .badRequest
        default: return .serverError
        }
    }

    /// §3: a transport failure. No connection to the phone's network stops the call; no connection to that server, or
    /// a slow answer, only skips the model.
    public static func transport(_ error: any Error) -> ModelFailure {
        guard let url = error as? URLError else { return .serverError }
        switch url.code {
        case .notConnectedToInternet, .dataNotAllowed, .networkConnectionLost:
            return .offline
        case .timedOut:
            return .tooSlow
        default:
            return .serverError
        }
    }
}
