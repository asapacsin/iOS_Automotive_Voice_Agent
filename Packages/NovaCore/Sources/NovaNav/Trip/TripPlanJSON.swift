import Foundation
import NovaKit
import NovaTools

/// F-15b §52 item 2 (T-040zb): the whole plan as the model reads it, in every trip tool result and in the trip line
/// of the state note: `{"days":[[{"id","name","role","placed","picked_by","minutes"}…]…]}`, every day. A visited or
/// skipped stop also carries `mark`. A plan longer than `maxCharacters` keeps all ids, names and roles and drops
/// `minutes` first. Pure.
public enum TripPlanJSON {
    public static let maxCharacters = 2_000

    /// `pack`: the run's pack, for the stop labels (F-27 §4 item 2, T-096i).
    public static func value(_ plan: TripPlan, pack: LanguagePack) -> JSONValue {
        let full = build(plan, minutes: true, pack: pack)
        if text(full).count <= maxCharacters { return full }
        return build(plan, minutes: false, pack: pack)
    }

    /// The compact text of a value (sorted keys), as it is counted against `maxCharacters`.
    public static func text(_ value: JSONValue) -> String {
        guard let data = try? JSONValue.canonicalEncoder().encode(value) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// The state note's trip line: `行程：{…}` (the pack's `note.tripPlan`); nil when the plan has no stop.
    public static func noteLine(_ plan: TripPlan, pack: LanguagePack) -> String? {
        plan.isEmpty ? nil : pack.note.tripPlan(plan: text(value(plan, pack: pack)))
    }

    /// F-15b §72 item 3 (T-040zy): 「[系统] 已保存行程：<n> 天，<start> 起。第1天：<stop names>，住<hotel>；第2天：…。
    /// 行程屏幕：<已打开|已关闭>。这句不用回答」. Stop and hotel names only: no `asked` text, times or coordinates (the
    /// start date only when the plan has one). nil when the plan has no stop.
    /// F-27 §6 (T-096b): the words come from the pack's `note.tripState*` texts.
    public static func stateLine(_ plan: TripPlan, screenOpen: Bool, pack: LanguagePack) -> String? {
        let note = pack.note
        guard !plan.isEmpty else { return nil }
        let days = plan.days.enumerated().map { d, day -> String in
            var sights: [String] = []
            var hotel: String?
            for (i, s) in day.stops.enumerated() where s.role != .start && s.role != .end {
                if s.role == .hotel {
                    // The morning hotel of a later day is the night before's; it was named there.
                    if d > 0, i == 0 { continue }
                    hotel = s.title
                } else {
                    sights.append(s.title)
                }
            }
            return dayText("\(d + 1)", sights: sights.isEmpty ? note.tripStateEmpty : sights.joined(separator: note.tripStateListSeparator),
                           hotel: hotel, pack: pack)
        }
        let start = plan.asked?.start.flatMap(EventDay.init).map { startText(month: "\($0.month)", day: "\($0.day)", pack: pack) } ?? ""
        return stateText(count: "\(plan.dayCount)", start: start, days: days,
                         screen: screenOpen ? note.tripScreenOpen : note.tripScreenClosed, pack: pack)
    }

    /// The pieces of `stateLine`, so the agent setup lists the line with placeholders (T-040zy review: in the hash).
    public static func dayText(_ n: String, sights: String, hotel: String?, pack: LanguagePack) -> String {
        pack.note.tripStateDay(n: n, sights: sights) + (hotel.map { pack.note.tripStateHotel(hotel: $0) } ?? "")
    }
    public static func startText(month: String, day: String, pack: LanguagePack) -> String {
        pack.note.tripStateStart(month: month, day: day)
    }
    public static func stateText(count: String, start: String, days: [String], screen: String, pack: LanguagePack) -> String {
        pack.note.tripState(count: count, start: start, days: days.joined(separator: pack.note.tripStateDaySeparator), screen: screen)
    }

    private static func build(_ plan: TripPlan, minutes: Bool, pack: LanguagePack) -> JSONValue {
        // F-15b §61 item 3 (T-040zn): the driver's request at the top of the plan, as she wrote it.
        var top: [String: JSONValue] = [:]
        if let asked = plan.asked { top["asked"] = asked.json }
        return .object(top.merging(["days": .array(plan.days.map { day in
            .array(day.stops.map { s in
                var o: [String: JSONValue] = [
                    // F-15b §67 item 4 (T-040zt): 「<name>（<place name>）」 when they differ, else 「<name>」.
                    "id": .string(s.id), "name": .string(s.label(pack)), "role": .string(s.role.rawValue),
                    "placed": .bool(s.placed), "picked_by": .string(s.pickedBy.rawValue),
                ]
                if minutes { o["minutes"] = .int(Int64(s.visitMinutes)) }
                if let mark = s.mark { o["mark"] = .string(mark.rawValue) }
                return .object(o)
            })
        })]) { a, _ in a })
    }

    /// F-15b §61 item 3a (T-040zn): the plan as she wrote it, one line per day, the stop names in order, 「（没找到）」 on
    /// a stop not placed: 「第1天：A、B、住C（没找到）」. A day with no stop says 「（空）」.
    /// §63 item 4: 「<m>分钟」 under an hour, else hours (「2小时」, 「1.5小时」).
    /// F-27 §6 (T-096c): every word from the pack (`result.planText.*`, `format.minutes`, `format.hours`).
    static func stayTime(_ m: Int, pack: LanguagePack) -> String {
        guard m >= 60 else { return pack.format.minutes(minutes: m) }
        let h = (Double(m) / 60 * 2).rounded() / 2
        return pack.format.hours(hours: h == h.rounded() ? "\(Int(h))" : "\(h)")
    }

    /// §64 item 1: 「第1天」, with a start date 「第1天 · 11月25日 周三」 (the pack's `result.planText.day*`).
    static func dayLabel(_ d: Int, asked: TripAsked?, pack: LanguagePack) -> String {
        guard let date = asked?.date(ofDay: d) else { return pack.result.planTextDay(n: d + 1) }
        return pack.result.planTextDayDate(n: d + 1, weekday: pack.format.weekdaysShort[TripDayLabel.weekdayIndex(date)],
                                           month: date.month, day: date.day)
    }

    public static func planText(_ plan: TripPlan, pack: LanguagePack) -> String {
        let words = pack.result
        return plan.days.enumerated().map { d, day in
            let names = day.stops.map { s in
                // F-15b §66 item 6 (T-040zs): an event with no venue was not looked up; its label says 「场馆未找到」.
                let missing = s.placed || !s.mapLookup ? "" : words.planTextNotFound
                // §63 item 4: a hotel merged with its sight is written once, with the time there.
                if s.role == .hotel, s.visitMinutes > 0 {
                    return s.label(pack) + missing + words.planTextStayHere(time: stayTime(s.visitMinutes, pack: pack))
                }
                // F-15b §64 item 6 (T-040zq): an event stop is 「<venue>（<title>）」; §67 item 4 (T-040zt): the stop is
                // 「<name>（<place name>）」, so an event named as the stop is not written twice.
                let event = s.event.flatMap { $0.title == s.title ? nil : words.planTextEvent(title: $0.title) } ?? ""
                let name = s.label(pack) + missing + event
                return s.role == .hotel ? words.planTextHotel(name: name) : name
            }
            return words.planTextDayLine(day: dayLabel(d, asked: plan.asked, pack: pack),
                                         stops: names.isEmpty ? words.planTextEmpty : names.joined(separator: words.tripListSeparator))
        }.joined(separator: "\n")
    }
}
