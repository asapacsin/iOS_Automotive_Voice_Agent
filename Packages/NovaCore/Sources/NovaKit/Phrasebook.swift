/// F-26 §5 item 2 (T-095a): one text in every app language. A hand-written `Phrase(zh:en:)` needs both (a missing
/// English text is a compile error, never a fallback, row 3); F-27 (T-096e): a generated `Phrase(id:)` takes its text
/// from every language pack (`Phrasebook+Generated.swift`, from the packs' `core.*` screen ids).
public struct Phrase: Sendable, Hashable {
    /// The text per pack code (`LanguagePack.code`).
    let texts: [String: String]

    public init(zh: String, en: String) {
        texts = ["zh": zh, "en": en]
    }

    /// F-27 (T-096e): the pack text of `id` with its `{name}` placeholders filled, in every pack.
    init(id: String, _ values: [String: String] = [:]) {
        self.init(byPack: { $0.text(id, values) })
    }

    /// F-27 (T-096e): a text built per pack (e.g. a list joined with the pack's separator).
    public init(byPack build: (LanguagePack) -> String) {
        texts = LanguagePack.all.mapValues(build)
    }

    public var zh: String { texts["zh"] ?? en }
    public var en: String { texts["en"] ?? "" }

    /// The text in `pack`; the reference (`en`) text for a hand-written phrase with no text in that pack.
    public func text(in pack: LanguagePack) -> String { texts[pack.code] ?? en }

    public func text(_ language: AppLanguage) -> String { text(in: LanguagePack.of(language)) }
}

/// F-26 §5 item 2 (T-095a): the text NovaCore builds for the screen, keyed by `AppLanguage`. Pure Swift (NovaCore
/// builds on Linux). Text built from values is a function returning a `Phrase`. Names from a source (places, events)
/// are passed in as they are. F-27 §6 (T-096e): the screen texts (trip cards and strip, work progress, background
/// caption, 车辆 chips, HUD, driver line, attribution, connection notices) are generated from the packs' `core.*`
/// ids into `Phrasebook+Generated.swift`; only the code that picks or joins them is here.
public enum Phrasebook {
    // MARK: Screen texts built from values (F-27 §6, T-096e; the words are in Phrasebook+Generated.swift)

    public static func outOfArea(_ n: Int) -> Phrase {
        n == 1 ? outOfAreaOne(count: String(n)) : outOfAreaMany(count: String(n))
    }
    public static func tripAdded(_ names: [String]) -> Phrase {
        Phrase(byPack: { tripAddedList(names: names.joined(separator: listSeparator.text(in: $0))).text(in: $0) })
    }
    public static func tripCounting(_ round: Int) -> Phrase { tripCounting(round: String(round)) }
    public static func tripRevising(_ round: Int) -> Phrase { tripRevising(round: String(round)) }
    public static func workMore(_ text: String, count: Int) -> Phrase { workMore(count: String(count), text: text) }
    public static func climateChip(on: Bool, temperature: String, fan: Int) -> Phrase {
        on ? climateChipOn(fan: String(fan), temperature: temperature) : climateChipOff(fan: String(fan), temperature: temperature)
    }
    public static func seatChip(driver: Bool, level: Int) -> Phrase {
        driver ? seatChipDriver(level: String(level)) : seatChipPassenger(level: String(level))
    }
    public static func windowsChipAll(_ p: Int) -> Phrase { windowsChipAll(percent: String(p)) }
    public static func windowsChipRows(front: Int, rear: Int) -> Phrase {
        windowsChipRows(front: String(front), rear: String(rear))
    }
    public static func windowsChipEach(_ fl: Int, _ fr: Int, _ rl: Int, _ rr: Int) -> Phrase {
        windowsChipEach(frontLeft: String(fl), frontRight: String(fr), rearLeft: String(rl), rearRight: String(rr))
    }
    public static func hudSpeedLimit(_ kmh: Int) -> Phrase { hudSpeedLimit(kmh: String(kmh)) }
    public static func hudRemaining(km: String, minutes: Int) -> Phrase { hudRemaining(km: km, minutes: String(minutes)) }
    public static func hudMetres(_ m: Int) -> Phrase { hudMetres(metres: String(m)) }
    /// The `AMapNaviIconType` words, types 2–16.
    public static let turnWords: [Int: Phrase] = [
        2: turnLeft, 3: turnRight, 4: turnKeepLeft, 5: turnKeepRight, 6: turnSharpLeft, 7: turnSharpRight, 8: turnUTurn,
        9: turnStraight, 10: turnWaypoint, 11: turnEnterRoundabout, 12: turnExitRoundabout, 13: turnServiceArea,
        14: turnTollStation, 15: turnDestination, 16: turnEnterTunnel,
    ]

    // MARK: Guidance (F-26 §5 item 8, T-095e)

    /// The route engine's own spoken lines (F-15a §8).
    public static let offRoute = Phrase(zh: "已偏离路线，正在重新规划。", en: "You are off the route. Recalculating.")
    public static let signalWeak = Phrase(zh: "定位信号弱，导航暂停更新。",
                                          en: "The location signal is weak. Guidance is paused.")
    public static let rerouteFailed = Phrase(zh: "重新规划失败，继续按原路线。",
                                             en: "Recalculating failed. Continuing on the current route.")
    // MARK: App's own lines (F-26 §5 item 4; F-05a §15 item 5; F-27 §6: spoken.json, agent.json `reask.*`)

    public static let fallbackLine = Phrase(byPack: { $0.spoken.didNotCatch })
    public static let reask = Phrase(byPack: { $0.reask.plain })
    public static func reaskNewest(_ words: String) -> Phrase { Phrase(byPack: { $0.reask.newest(words: words) }) }

    // MARK: Session notes (F-26 §5 items 3-4; F-09b §5, §6, §14, §16, F-18 §21; F-27 §6: agent.json `note.*`)

    /// `windows`: driver, passenger, rear left, rear right.
    public static func carStateNote(ac: Bool, temperature: String, fan: Int, windows: [Int], seat: Int, speed: String?) -> Phrase {
        Phrase(byPack: { p in
            p.note.carState(ac: ac ? p.note.carAcOn : p.note.carAcOff, temperature: temperature, fan: String(fan),
                            driver: String(windows[0]), passenger: String(windows[1]), rearLeft: String(windows[2]),
                            rearRight: String(windows[3]), seat: String(seat),
                            speed: speed.map { p.note.carSpeedKnown(kmh: $0) } ?? p.note.carSpeedUnknown)
        })
    }
    public static func nowNote(_ parts: [String]) -> Phrase {
        Phrase(byPack: { $0.note.now(parts: parts.joined(separator: $0.note.partSeparator)) })
    }
    public static func notePlace(_ place: String) -> Phrase { Phrase(byPack: { $0.note.place(place: place) }) }
    public static let placeUnknown = Phrase(byPack: { $0.note.placeUnknown })
    public static func tripPlace(_ trip: String) -> Phrase { Phrase(byPack: { $0.note.tripPlace(trip: trip) }) }
    public static let onHighway = Phrase(byPack: { $0.note.onHighway })
    public static let offHighway = Phrase(byPack: { $0.note.offHighway })
    public static func localTime(_ time: String) -> Phrase { Phrase(byPack: { $0.note.localTime(time: time) }) }
    public static func screenNote(_ parts: [String]) -> Phrase {
        Phrase(byPack: { $0.note.screen(parts: parts.joined(separator: $0.note.partSeparator)) })
    }
    public static let destinationNone = Phrase(byPack: { $0.note.destinationNone })
    public static func destination(_ name: String) -> Phrase { Phrase(byPack: { $0.note.destination(name: name) }) }
    public static func screenPick(tool: String, index: String, result: String) -> Phrase {
        Phrase(byPack: { $0.note.screenPick(tool: tool, index: index, result: result) })
    }
    public static func summaryLine(driver: String, reply: String, tools: [String]) -> Phrase {
        Phrase(byPack: { p in
            p.note.summaryLine(driver: driver, reply: reply)
                + (tools.isEmpty ? "" : p.note.summaryTools(tools: tools.joined(separator: p.note.summaryToolSeparator)))
        })
    }
    public static func summary(_ lines: String) -> Phrase { Phrase(byPack: { $0.note.summary(lines: lines) }) }
    public static func lateResult(tool: String, payload: String) -> Phrase {
        Phrase(byPack: { $0.note.lateResult(tool: tool, payload: payload) })
    }
    public static let navTapNext = Phrase(byPack: { $0.note.navTapNext })
    public static let navTapStop = Phrase(byPack: { $0.note.navTapStop })

    // Tool result texts, `next` glosses, window and seat words and spoken lines are in results.json / spoken.json
    // (F-27 §6, T-096c).

    // MARK: Weekdays and weather words (F-26 §5 item 4: code-table words in the app language)

    public static let weekdays: [Phrase] = [
        Phrase(zh: "星期日", en: "Sunday"), Phrase(zh: "星期一", en: "Monday"), Phrase(zh: "星期二", en: "Tuesday"),
        Phrase(zh: "星期三", en: "Wednesday"), Phrase(zh: "星期四", en: "Thursday"), Phrase(zh: "星期五", en: "Friday"),
        Phrase(zh: "星期六", en: "Saturday"),
    ]
    /// The WMO words of `ForecastWeather.wmo` (F-18 §26 item 7) and 未知.
    public static let weatherWords: [Phrase] = [
        Phrase(zh: "晴", en: "clear"), Phrase(zh: "大致晴", en: "mainly clear"), Phrase(zh: "局部多云", en: "partly cloudy"),
        Phrase(zh: "阴", en: "overcast"), Phrase(zh: "雾", en: "fog"), Phrase(zh: "雾凇", en: "rime fog"),
        Phrase(zh: "小毛毛雨", en: "light drizzle"), Phrase(zh: "毛毛雨", en: "drizzle"), Phrase(zh: "大毛毛雨", en: "dense drizzle"),
        Phrase(zh: "冻毛毛雨", en: "freezing drizzle"), Phrase(zh: "小雨", en: "light rain"), Phrase(zh: "中雨", en: "moderate rain"),
        Phrase(zh: "大雨", en: "heavy rain"), Phrase(zh: "冻雨", en: "freezing rain"), Phrase(zh: "小雪", en: "light snow"),
        Phrase(zh: "中雪", en: "moderate snow"), Phrase(zh: "大雪", en: "heavy snow"), Phrase(zh: "雪粒", en: "snow grains"),
        Phrase(zh: "小阵雨", en: "light showers"), Phrase(zh: "阵雨", en: "showers"), Phrase(zh: "强阵雨", en: "violent showers"),
        Phrase(zh: "小阵雪", en: "light snow showers"), Phrase(zh: "大阵雪", en: "heavy snow showers"),
        Phrase(zh: "雷阵雨", en: "thunderstorm"), Phrase(zh: "雷阵雨伴有冰雹", en: "thunderstorm with hail"),
        Phrase(zh: "未知", en: "unknown"),
    ]

    // MARK: Trip and navigation notes (F-26 §5 item 3, T-095b review; F-15b §29, §57; F-27 §6: agent.json `note.*`)

    public static func arrivedNext(index: String, name: String, next: String, minutes: Phrase?) -> Phrase {
        Phrase(byPack: { $0.note.arrivedNext(index: index, name: name, next: next, minutes: minutes?.text(in: $0) ?? "") })
    }
    public static func aboutMinutes(_ minutes: String) -> Phrase { Phrase(byPack: { $0.note.aboutMinutes(minutes: minutes) }) }
    public static func arrivedHotel(name: String, nextDay: String) -> Phrase {
        Phrase(byPack: { $0.note.arrivedHotel(name: name, nextDay: nextDay) })
    }
    public static func arrivedDayDone(index: String, name: String) -> Phrase {
        Phrase(byPack: { $0.note.arrivedDayDone(index: index, name: name) })
    }
    public static func editOpened(_ name: String) -> Phrase { Phrase(byPack: { $0.note.editOpened(name: name) }) }
    public static func editRemoved(_ index: String, _ name: String) -> Phrase {
        Phrase(byPack: { $0.note.editRemoved(index: index, name: name) })
    }
    public static func editMoved(_ from: String, _ to: String) -> Phrase { Phrase(byPack: { $0.note.editMoved(from: from, to: to) }) }
    public static func editAdded(_ name: String) -> Phrase { Phrase(byPack: { $0.note.editAdded(name: name) }) }
    public static func screenEdit(what: Phrase, count: String) -> Phrase {
        Phrase(byPack: { $0.note.screenEdit(what: what.text(in: $0), count: count) })
    }
    /// F-18 §37 item 2: the 现在 note's part per running background job.
    public static func runningEvents(seconds: String) -> Phrase { Phrase(byPack: { $0.note.runningEvents(seconds: seconds) }) }
    public static let runningTrip = Phrase(byPack: { $0.note.runningTrip })

}
