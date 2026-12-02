import NovaKit

/// F-26 §5 item 4 (T-095b): a tool result as the model reads it, in the app language. Pure.
/// - `next` of the reply shape (`may`/`must_not` present, F-09b §13) is rebuilt from those codes in the app language.
/// - A fixed `next`, `instruction` or `announce` text of the Phrasebook (`resultTexts`) is swapped for its English.
/// - Code-table words (weekday, WMO weather words) in the data are swapped wherever they are a whole value.
/// Names from a source (places, songs, events) are never touched. Chinese mode returns the result unchanged.
public enum ResultLanguage {
    public static func localize(_ result: ToolResult, language: AppLanguage) -> ToolResult {
        guard language == .en else { return result }
        var data = result.data
        if case .object(let o) = words(.object(result.data)) { data = o }
        if let next = data["next"]?.stringValue {
            if let may = codes(data["may"], ReplyMay.init(rawValue:)), let mustNot = codes(data["must_not"], ReplyMustNot.init(rawValue:)),
               next == ToolReply.next(may: may, mustNot: mustNot, language: .zh) {
                data["next"] = .string(ToolReply.next(may: may, mustNot: mustNot, language: .en))
            } else {
                data["next"] = .string(text(next))
            }
        }
        for key in ["instruction", "announce"] {
            if let value = data[key]?.stringValue { data[key] = .string(text(value)) }
        }
        return ToolResult(ok: result.ok, code: result.code, data: data, advice: result.advice.map(text))
    }

    /// A fixed Phrasebook text in English; any other text unchanged.
    static func text(_ zh: String) -> String { fixed[zh] ?? zh }

    private static let fixed: [String: String] = {
        var out: [String: String] = [:]
        for p in Phrasebook.resultTexts { out[p.zh] = p.en }
        return out
    }()

    private static let tableWords: [String: String] = {
        var out: [String: String] = [:]
        for p in Phrasebook.weekdays + Phrasebook.weatherWords { out[p.zh] = p.en }
        return out
    }()

    private static let wordKeys: Set<String> = ["weekday", "weather", "weather_day", "weather_night", "condition"]

    /// Code-table words under their keys, at any depth.
    private static func words(_ value: JSONValue) -> JSONValue {
        switch value {
        case .object(let o):
            var out: [String: JSONValue] = [:]
            for (k, v) in o {
                if wordKeys.contains(k), let s = v.stringValue, let en = tableWords[s] { out[k] = .string(en) } else { out[k] = words(v) }
            }
            return .object(out)
        case .array(let a): return .array(a.map(words))
        default: return value
        }
    }

    private static func codes<T>(_ value: JSONValue?, _ make: (String) -> T?) -> [T]? {
        guard case .array(let items)? = value else { return nil }
        let out = items.compactMap { $0.stringValue.flatMap(make) }
        return out.count == items.count ? out : nil
    }
}
