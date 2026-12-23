import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import NovaKit
import NovaPorts

/// F-15b §62 item 10 (T-040zo): the trip planner model's HTTP client. `QwenRoute.plannerModel` on DashScope Beijing's (F-18 §40)
/// compatible-mode chat endpoint, `response_format: json_object`, `enable_thinking: false`, the saved search key, not
/// streamed. The loop, the plan shape and the prompt texts are in NovaCore (`TripPlanner.planTrip`,
/// `TripPlannerShape`); this only sends one round and returns the model's text. F-18 §36 (T-046y): a 429 or a quota 403
/// moves the round to the next model of `QwenRoute.planner.chain` (`QwenFallback`; the same planner job, never another
/// kind of planner, §62 item 7). Any other HTTP error, or every model used up, throws `TripPlannerModelError.http`;
/// the 30 s limit is the caller's (`TripTuning.plannerTimeout`).
public struct QwenTripPlannerClient: TripPlannerModel {
    public typealias Send = QwenWebSearchClient.Send

    public var model: String { route.model }
    public let route: QwenRoute
    private let key: @Sendable () -> String?
    private let send: Send
    private let fallback: QwenFallback

    public init(key: @escaping @Sendable () -> String?, send: @escaping Send = QwenWebSearchClient.urlSession,
                route: QwenRoute = .planner, fallback: QwenFallback = .shared) {
        self.key = key
        self.send = send
        self.route = route
        self.fallback = fallback
    }

    /// The request: the system text, then the conversation so far.
    public func request(system: String, messages: [TripPlannerMessage], key: String, route: QwenRoute? = nil) -> URLRequest {
        let route = route ?? self.route
        var request = URLRequest(url: URL(string: QwenRoute.plannerEndpoint)!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // The URLSession limit backs up the caller's 30 s (TripTuning.plannerTimeout).
        request.timeoutInterval = 35
        let body: JSONValue = [
            "model": .string(route.model),
            "messages": .array([["role": "system", "content": .string(system)]]
                + messages.map { ["role": .string($0.role.rawValue), "content": .string($0.content)] }),
            "response_format": ["type": "json_object"],
            "enable_thinking": .bool(route.thinking),
            "stream": false,
        ]
        request.httpBody = try? JSONValue.canonicalEncoder().encode(body)
        return request
    }

    public func complete(system: String, messages: [TripPlannerMessage]) async throws -> String {
        guard let key = key(), !key.isEmpty else { throw TripPlannerModelError.notConfigured }
        let status: Int, body: Data
        do {
            let text = ([system] + messages.map(\.content)).joined(separator: "\n")
            (status, body) = try await fallback.run(route, request: text,
                                                    // specs/model-routing.md §3 row 6, §6 item 4 (T-046zl): an answer that is not the JSON
                                                    // this job asks for is unreadable; the next model gets the same
                                                    // request and the model stays on the list.
                                                    acceptable: { _, body in Self.usable(body) }) { route, timeout in
                var req = request(system: system, messages: messages, key: key, route: route)
                req.limit(timeout)
                return try await send(req)
            }
        } catch let refused as BudgetRefused {
            // §36 row 34: every planner model used up (or the budget refused): fails at once, nothing sent.
            throw TripPlannerModelError.http(refused.reason == .quota ? 403 : 429)
        } catch let routing as ModelRoutingFailure {
            // §5 item 2: no text model is left. A used-up quota answers 403, any other reason 503; the planner reports
            // that it did not finish rather than handing back an empty plan as if the trip had nothing in it (§5 item 1).
            throw TripPlannerModelError.http(routing == .unavailable(.quota) ? 403 : 503)
        }
        guard status == 200 else { throw TripPlannerModelError.http(status) }
        return Self.content(body) ?? ""
    }

    /// `choices[0].message.content` of a chat completion; nil when the body has none.
    public static func content(_ body: Data) -> String? {
        guard let value = try? JSONDecoder().decode(JSONValue.self, from: body),
              case .array(let choices)? = value["choices"], let first = choices.first else { return nil }
        return first["message"]?["content"]?.stringValue
    }

    /// specs/model-routing.md §3 row 6, §6 item 4 (T-046zl): a 200 the planner can build a plan from. The request asks for
    /// `response_format: json_object`, so the content must be one JSON object — the same check for every model of the
    /// chain (`TripPlannerShape.parse` still decides whether the object holds a plan). An answer that is prose is
    /// unreadable: the next model is asked, the model stays on the list.
    public static func usable(_ body: Data) -> Bool {
        content(body).map { jsonObject($0) } ?? false
    }

    /// One JSON object, with a ``` fence taken off as `TripPlannerShape.parse` and `QwenTripGrounder.fields` do.
    public static func jsonObject(_ text: String) -> Bool {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("```") {
            t = String(t.drop { $0 != "\n" }.dropFirst())
            if let end = t.range(of: "```", options: .backwards) { t = String(t[..<end.lowerBound]) }
        }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let v = try? JSONDecoder().decode(JSONValue.self, from: Data(t.utf8)), case .object = v else {
            return false
        }
        return true
    }
}
