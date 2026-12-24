import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Synchronization
import NovaKit
import NovaPorts

/// F-15b §50 items 1 and 9 (T-040v): the trip request turned into real places by Qwen with web search, on the
/// `ground` route of `QwenRoute` (model, search and thinking options from there). Streamed and read to the end; the
/// answer is used only when the search ran (`search_info` has results) and the JSON has every field.
/// The same Keychain key as F-18 §16, in the `Authorization` header only; the key is never logged.
public struct QwenTripGrounder: TripGrounder {
    public typealias Send = QwenWebSearchClient.Send

    public static let route = QwenRoute.ground

    /// §50 item 9: `response_format: {"type": "json_object"}` is sent only once row 160 (PC check, NOT RUN) shows it is
    /// accepted together with search. Until then the JSON-only prompt alone is used.
    public static let sendsJSONMode = false

    private let key: @Sendable () -> String?
    private let send: Send
    private let now: @Sendable () -> Date
    private let zone: @Sendable () -> TimeZone
    private let fallback: QwenFallback
    /// F-27 §4 item 2 (T-096i): the run's pack; the prompts are its `prompt.qwen_ground_*` and `prompt.qwen_search_date_*`.
    private let pack: LanguagePack

    public init(pack: LanguagePack, key: @escaping @Sendable () -> String?, send: @escaping Send = QwenWebSearchClient.urlSession,
                now: @escaping @Sendable () -> Date = { Date() }, zone: @escaping @Sendable () -> TimeZone = { .current },
                fallback: QwenFallback = .shared) {
        self.pack = pack
        self.key = key
        self.fallback = fallback
        self.send = send
        self.now = now
        self.zone = zone
    }

    // MARK: Prompt (owner rule 2026-11-05: copied, never our own wording)

    /// Copied from Alibaba Cloud Model Studio's published web-search example (system message of the Chat Completions
    /// and DashScope samples), https://www.alibabacloud.com/help/en/model-studio/web-search (checked 2026-11-19).
    /// The pack's `prompt.qwen_ground_search` (prompts/qwen-ground-search.txt, F-27 §4 item 2, T-096i).
    public static func searchSystem(_ pack: LanguagePack) -> String { pack.prompt.qwenGroundSearch }

    /// Copied from Alibaba Cloud Model Studio's published structured-output (JSON mode) curl example, whose system
    /// message is "You need to extract the name (string), age (string), and email (string). Output the result as a
    /// JSON string." (https://www.alibabacloud.com/help/en/model-studio/json-mode, checked 2026-11-19). Only the field
    /// list is ours (§50 item 1 output); the sentence frame is the example's. The page requires the word "JSON" in
    /// the prompt for JSON mode, which this sentence carries. The pack's `prompt.qwen_ground_json`
    /// (prompts/qwen-ground-json.txt).
    public static func jsonSystem(_ pack: LanguagePack) -> String { pack.prompt.qwenGroundJson }

    /// §50 item 1 input, as values only: the field names and the driver's values, no instruction text.
    public static func input(_ r: TripGroundRequest) -> String {
        var o: [String: JSONValue] = [
            "city": .string(r.city),
            "days": .int(Int64(r.days)),
            "places": .array(r.places.map { p in
                var v: [String: JSONValue] = ["name": .string(p.name), "importance": .int(Int64(p.importance))]
                if let m = p.minutes { v["minutes"] = .int(Int64(m)) }
                return .object(v)
            }),
        ]
        if let w = r.wishes { o["wishes"] = .string(w) }
        if let s = r.start { o["start"] = .string(s) }
        if let e = r.end { o["end"] = .string(e) }
        if let h = r.hotelNear { o["hotel_near"] = .string(h) }
        let data = (try? JSONValue.canonicalEncoder().encode(JSONValue.object(o))) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    /// F-18 §41 item 2: the same messages as before, on the Responses API with the `web_search` tool.
    public func request(_ r: TripGroundRequest, key: String, route: QwenRoute = Self.route) -> URLRequest {
        let date = now(), zone = zone()
        return route.responsesRequest([
            ("system", Self.searchSystem(pack) + " " + Self.jsonSystem(pack)),
            // F-18 §24: the date turn, so opening hours and seasonal places fit the trip dates.
            ("user", QwenWebSearchClient.dateQuestion(pack)),
            ("assistant", QwenWebSearchClient.dateAnswer(now: date, zone: zone, pack: pack)),
            ("user", Self.input(r)),
        ], key: key)
    }

    public func ground(_ r: TripGroundRequest) async throws -> TripGroundAnswer {
        guard let key = key(), !key.isEmpty else { throw TripGroundError.notConfigured }
        let status: Int, body: Data
        // The last reply this client's own check refused (§6 item 4: the same check for every model). Kept so a chain
        // that answered nothing usable can still say which answer it was, per §5 item 1 below.
        let refused = Mutex<Data?>(nil)
        do {
            // §50 item 10 (T-040x): a 429 or a quota 403 switches once to the next model with the same `web_search` body (§41).
            (status, body) = try await fallback.run(Self.route, request: Self.input(r),
                                                    // specs/model-routing.md §3 row 6, §6 item 4 (T-046zl): a 200 the trip cannot be built
                                                    // from is unreadable: the search did not run or the JSON is not the
                                                    // fields asked for. Checked here with this client's own parser, the
                                                    // same for every model; the model stays on the list (§3 row 6).
                                                    acceptable: { _, body in
                let usable = Self.usable(body)
                if !usable { refused.withLock { $0 = body } }
                return usable
            }) { route, timeout in
                var req = request(r, key: key, route: route)
                req.limit(timeout)
                return try await send(req)
            }
        } catch let routing as ModelRoutingFailure {
            // §5 items 1 and 7 (T-046zl): "the check failed" and "the answer is no" are different results. When every model
            // answered something unusable, this client's parser reads the reply it refused last, so F-15b row 155
            // still answers `noSearch` (the search did not run) or `json` (wrong fields) instead of a routing failure.
            if routing == .unreadable, let refused = refused.withLock({ $0 }) { return try Self.answer(refused) }
            throw TripGroundError.failed
        } catch {
            if (error as? URLError)?.code == .timedOut || error is CancellationError { throw TripGroundError.timeout }
            throw TripGroundError.failed
        }
        guard status == 200 else { throw TripGroundError.failed }
        return try Self.answer(body)
    }

    /// The body checked: an error is `failed`, no source (§41 item 3: the search ran = at least one source) `nosearch`,
    /// wrong fields `json`.
    public static func answer(_ body: Data) throws -> TripGroundAnswer {
        let parsed = QwenWebSearchClient.parse(body)
        if parsed.code != nil { throw TripGroundError.failed }
        guard !parsed.reply.sources.isEmpty else { throw TripGroundError.noSearch }
        return try fields(parsed.reply.answer)
    }

    /// specs/model-routing.md §3 row 6, §6 item 4 (T-046zl): is a 200 one a trip can be built from — the search ran (a source) and the
    /// answer carries every field. The same check for every model of the chain; an unreadable answer asks the next one
    /// and leaves the model on the list.
    public static func usable(_ body: Data) -> Bool {
        let parsed = QwenWebSearchClient.parse(body)
        guard !parsed.reply.sources.isEmpty else { return false }
        return (try? fields(parsed.reply.answer)) != nil
    }

    /// §50 item 1 output: `places` `[{name, english, minutes, importance}]` (at least one), `hotels`
    /// `[{night, name, english}]`, `area`. A ```json fence around the object is allowed.
    public static func fields(_ text: String) throws -> TripGroundAnswer {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("```") {
            t = t.split(separator: "\n", omittingEmptySubsequences: false).dropFirst().joined(separator: "\n")
            if let end = t.range(of: "```", options: .backwards) { t = String(t[..<end.lowerBound]) }
        }
        guard let v = try? JSONDecoder().decode(JSONValue.self, from: Data(t.utf8)),
              case .array(let rawPlaces)? = v["places"], !rawPlaces.isEmpty,
              case .array(let rawHotels)? = v["hotels"],
              let area = v["area"]?.stringValue else { throw TripGroundError.json }
        let places = try rawPlaces.map { p -> TripGroundPlace in
            guard let name = p["name"]?.stringValue, !name.isEmpty, let english = p["english"]?.stringValue,
                  let minutes = p["minutes"]?.intValue, let importance = p["importance"]?.intValue,
                  (1...3).contains(importance) else { throw TripGroundError.json }
            return TripGroundPlace(name: name, english: english, minutes: Int(minutes), importance: Int(importance))
        }
        let hotels = try rawHotels.map { h -> TripGroundHotel in
            guard let night = h["night"]?.intValue, let name = h["name"]?.stringValue, !name.isEmpty else { throw TripGroundError.json }
            return TripGroundHotel(night: Int(night), name: name, english: h["english"]?.stringValue)
        }
        return TripGroundAnswer(places: places, hotels: hotels, area: area)
    }
}
