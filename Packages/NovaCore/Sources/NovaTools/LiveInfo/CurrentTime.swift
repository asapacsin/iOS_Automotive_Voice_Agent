import Foundation
import NovaKit

/// F-18 §14 (T-046b): `query_live_info(kind=current_time)` from the phone clock and time zone, read at each call and
/// never cached. Gregorian calendar and Chinese wording whatever the phone's language, clock or calendar setting.
public enum CurrentTime {
    /// The zh reference pack, only for the entry without a pack below (T-096i left: NovaNav's `LiveInfoExecutor`
    /// still calls it; it should pass its call's pack, `LanguagePack.of(call.language)`).
    static let pack = LanguagePack.zh

    /// §25 item 3: with `time_zone`.
    /// F-09b §13 item 5 (T-031n): the `next` of a time result, built by `ToolReply` (no sentence).
    public static let zoneNext = ToolReply.success(facts: [:], mustNot: [.invent]).next

    /// The result in the zh reference pack (see `pack`).
    public static func result(now: Date, zone phoneZone: TimeZone, arguments: JSONValue = ["kind": "current_time"]) -> ToolResult {
        result(now: now, zone: phoneZone, arguments: arguments, pack: pack)
    }

    /// §25 items 1-3 (T-046n): optional `time_zone`, an exact `TimeZone.knownTimeZoneIdentifiers` entry (copied from
    /// `mcp-server-time`'s `timezone`); without it, the phone's zone. Words and formats (period, date, weekday, the
    /// advice of §25 item 2) are the run's pack's (F-27 §4 item 2, T-096i).
    public static func result(now: Date, zone phoneZone: TimeZone, arguments: JSONValue = ["kind": "current_time"],
                              pack: LanguagePack) -> ToolResult {
        var zone = phoneZone
        var named = false
        if case .object(let fields) = arguments {
            if fields.keys.contains(where: { $0 != "kind" && $0 != "time_zone" }) {
                return .failure(.invalidArgument, advice: pack.result.timeNoArgsAdvice)
            }
            if let value = fields["time_zone"] {
                guard case .string(let id) = value, TimeZone.knownTimeZoneIdentifiers.contains(id),
                      let given = TimeZone(identifier: id) else {
                    return .failure(.invalidArgument, advice: pack.result.timeZoneAdvice)
                }
                zone = given
                named = true
            }
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: now)
        let hour = c.hour ?? 0, minute = c.minute ?? 0
        let offset = zone.secondsFromGMT(for: now)
        let sign = offset < 0 ? "-" : "+"
        let utcOffset = String(format: "%@%02d:%02d", sign, abs(offset) / 3600, abs(offset) % 3600 / 60)
        return .success([
            "time": .string(String(format: "%02d:%02d", hour, minute)),
            "period": .string(period(hour, pack: pack)),
            "date": .string(date(c, pack: pack)),
            "weekday": .string(pack.format.weekdays[((c.weekday ?? 1) - 1) % 7]),
            "timeZone": .string(zone.identifier),
            "utcOffset": .string(utcOffset),
        ].merging(ToolReply.success(
            facts: ["time": .string(String(format: "%02d:%02d", hour, minute)), "period": .string(period(hour, pack: pack)),
                    "date": .string(date(c, pack: pack)),
                    "time_zone": .string(zone.identifier), "named_place": .bool(named)],
            mustNot: [.invent]).result.data) { $1 })
    }

    /// 凌晨 0–5, 早上 5–9, 上午 9–11, 中午 11–13, 下午 13–18, 晚上 18–24 (end hour excluded). The 8 o'clock hour is 早上,
    /// as acceptance row 2 reads it (08:08 早上).
    /// `format.periods` in that order.
    static func period(_ hour: Int, pack: LanguagePack) -> String {
        let index = switch hour {
        case 0..<5: 0
        case 5..<9: 1
        case 9..<11: 2
        case 11..<13: 3
        case 13..<18: 4
        default: 5
        }
        return pack.format.periods[index]
    }

    static func date(_ c: DateComponents, pack: LanguagePack) -> String {
        pack.format.dateLong(month: "\(c.month ?? 0)", day: "\(c.day ?? 0)", year: "\(c.year ?? 0)")
    }
}

/// F-18 §25 item 7 (T-046n): a `web_search` query that asks the current time, date or weekday. Ours, not from a
/// source (the owner may remove it). Pure.
public enum CurrentTimeQuery {
    // The advice of a blocked query is the run's pack's `result.currentTimeQueryAdvice` (WebSearchExecutor, T-096i).

    /// The `time.*` lists of phrases.json of every pack (F-27 T-096f).
    static let anyOf = LanguagePack.understood(\.time.anyOf)
    static let now = LanguagePack.understood(\.time.now)
    static let afterNow = LanguagePack.understood(\.time.afterNow)
    static let today = LanguagePack.understood(\.time.today)
    static let afterToday = LanguagePack.understood(\.time.afterToday)
    static let whatHour = LanguagePack.understood(\.time.whatHour)
    static let afterJidian = LanguagePack.understood(\.time.afterWhatHour)
    static let time = LanguagePack.understood(\.time.time)
    static let beforeShijian = LanguagePack.understood(\.time.beforeTime)

    public static func matches(_ query: String) -> Bool {
        let q = Array(query)
        if excluded(q) { return false }
        if anyOf.contains(where: query.contains) { return true }
        return follows(q, now, within: 8, by: afterNow) || follows(q, today, within: 4, by: afterToday)
    }

    /// 几点 directly followed by an excluded word, or 时间 directly after one.
    static func excluded(_ q: [Character]) -> Bool {
        for i in q.indices {
            for w in whatHour where has(q, w, at: i) && afterJidian.contains(where: { has(q, $0, at: i + w.count) }) { return true }
            for w in time where has(q, w, at: i)
                && beforeShijian.contains(where: { i >= $0.count && has(q, $0, at: i - $0.count) }) { return true }
        }
        return false
    }

    /// One of `firsts`, then one of `words` starting at most `within` characters after it.
    static func follows(_ q: [Character], _ firsts: [String], within: Int, by words: [String]) -> Bool {
        for first in firsts { for i in q.indices where has(q, first, at: i) {
            let start = i + first.count
            for gap in 0...within where words.contains(where: { has(q, $0, at: start + gap) }) { return true }
        } }
        return false
    }

    static func has(_ q: [Character], _ word: String, at i: Int) -> Bool {
        let w = Array(word)
        guard i >= 0, i + w.count <= q.count else { return false }
        return Array(q[i..<(i + w.count)]) == w
    }
}

/// F-18 §26 item 9 (ours, not from a source; the owner may remove it): a weather forecast within 10 days (§31 item 4) never goes
/// to search. Blocked when the query has a weather word and either the §19 target is from the phone's today to 9
/// days later, or there is no target and none of the month, week, season or usual-weather words.
public enum WeatherForecastQuery {
    // The advice of a blocked query is the run's pack's `result.weatherQueryAdvice` (WebSearchExecutor, T-096i).
    /// `forecast.words`, `forecast.otherDayWords` of every pack (phrases.json, F-27 T-096f).
    static let weatherWords = LanguagePack.understood(\.forecast.words)
    static let otherDayWords = LanguagePack.understood(\.forecast.otherDayWords)

    public static func matches(_ query: String, now: Date, zone: TimeZone) -> Bool {
        guard weatherWords.contains(where: query.contains) else { return false }
        let resolved = SearchDate.target(query, now: now, zone: zone)
        if let target = resolved.target {
            let last = SearchDate.adding(9, to: resolved.today, zone: zone)
            return !(target < resolved.today) && !(last < target)
        }
        return !otherDayWords.contains(where: query.contains)
    }
}
