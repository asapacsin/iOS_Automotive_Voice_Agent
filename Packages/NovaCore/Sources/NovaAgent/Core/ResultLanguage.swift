import NovaKit

/// F-26 §5 item 4 (T-095b), F-27 §6 (T-096c): a tool result as the model reads it, in the session pack. Pure.
/// Results are built in the `zh` reference wording (the Android contract); here they get the session pack's words:
/// - `next` of the reply shape (`may`/`must_not` present, F-09b §13) is rebuilt from those codes in `pack`.
/// - A fixed `next`, `instruction`, `announce` or `advice` text of results.json (`result.*`) is swapped by id.
/// - Code-table words (weekday, WMO weather words) in the data are swapped wherever they are a whole value.
/// Names from a source (places, songs, events) are never touched. A pack replying in Chinese returns the result as is.
public enum ResultLanguage {
    public static func localize(_ result: ToolResult, pack: LanguagePack) -> ToolResult {
        // T-096i: the zh→pack table: a result still in the zh reference wording is left as is for a Chinese reply pack.
        guard pack.replyLanguage != LanguagePack.zh.replyLanguage else { return result }
        var data = result.data
        if case .object(let o) = words(.object(result.data), pack: pack) { data = o }
        if let next = data["next"]?.stringValue {
            if let may = codes(data["may"], ReplyMay.init(rawValue:)), let mustNot = codes(data["must_not"], ReplyMustNot.init(rawValue:)),
               next == ToolReply.next(may: may, mustNot: mustNot, pack: .zh) {
                data["next"] = .string(ToolReply.next(may: may, mustNot: mustNot, pack: pack))
            } else {
                data["next"] = .string(text(next, pack: pack))
            }
        }
        for key in ["instruction", "announce"] {
            if let value = data[key]?.stringValue { data[key] = .string(text(value, pack: pack)) }
        }
        return ToolResult(ok: result.ok, code: result.code, data: data, advice: result.advice.map { text($0, pack: pack) })
    }

    /// A fixed `result.*` text of the reference wording in `pack`; any other text unchanged.
    static func text(_ zh: String, pack: LanguagePack) -> String {
        guard let id = fixedIds[zh] else { return zh }
        return pack.rawText(id) ?? zh
    }

    /// The `zh` text → id of every placeholder-free `result.*` entry.
    private static let fixedIds: [String: String] = {
        var out: [String: String] = [:]
        // T-096i: the zh→pack table: matches a zh reference text to its id, never sends the zh text.
        for (id, zh) in LanguagePack.zh.texts where id.hasPrefix("result.") && !LanguagePack.hasPlaceholders(zh) {
            out[zh] = id
        }
        return out
    }()

    // The code-table words stay in the Phrasebook (English only) until their own move (F-27 §6, T-096e/f).
    private static let tableWords: [String: String] = {
        var out: [String: String] = [:]
        for p in Phrasebook.weekdays + Phrasebook.weatherWords { out[p.zh] = p.en }
        return out
    }()

    private static let wordKeys: Set<String> = ["weekday", "weather", "weather_day", "weather_night", "condition"]

    /// Code-table words under their keys, at any depth.
    /// F-27 row 8: the `zh` value of every placeholder-free `fact.what.*` entry → id (`天气` → `fact.what.weather`).
    private static let whatIds: [String: String] = {
        var out: [String: String] = [:]
        // T-096i: the zh→pack table: matches a zh `what` word to its id, never sends the zh text.
        for (id, zh) in LanguagePack.zh.texts where id.hasPrefix("fact.what.") && !LanguagePack.hasPlaceholders(zh) {
            out[zh] = id
        }
        return out
    }()

    private static func words(_ value: JSONValue, pack: LanguagePack) -> JSONValue {
        switch value {
        case .object(let o):
            var out: [String: JSONValue] = [:]
            for (k, v) in o {
                if k == "what", let s = v.stringValue, let id = whatIds[s], let word = pack.rawText(id) {
                    out[k] = .string(word)
                } else if pack.code == "en", wordKeys.contains(k), let s = v.stringValue, let en = tableWords[s] {
                    out[k] = .string(en)
                } else {
                    out[k] = words(v, pack: pack)
                }
            }
            return .object(out)
        case .array(let a): return .array(a.map { words($0, pack: pack) })
        default: return value
        }
    }

    private static func codes<T>(_ value: JSONValue?, _ make: (String) -> T?) -> [T]? {
        guard case .array(let items)? = value else { return nil }
        let out = items.compactMap { $0.stringValue.flatMap(make) }
        return out.count == items.count ? out : nil
    }
}
