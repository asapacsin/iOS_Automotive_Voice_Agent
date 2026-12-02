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
        texts = Dictionary(uniqueKeysWithValues: LanguagePack.all.map { ($0.code, build($0)) })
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
    // MARK: App's own lines (F-26 §5 item 4; F-05a §15 item 5, F-01 §14 item 8, F-24 §17)

    public static let fallbackLine = Phrase(zh: "没听清，请再说一遍", en: "Sorry, I didn't catch that. Please say it again.")
    public static let reask = Phrase(zh: "请回应我刚才说的话。", en: "Please answer what I just said.")
    public static func reaskNewest(_ words: String) -> Phrase {
        Phrase(zh: "请回答我最新的这句话：「\(words)」", en: "Please answer my latest words: “\(words)”")
    }

    // MARK: Corrections (F-26 §5 item 4; contracts/voice-agent.md §6)

    public static let correctionActionAskedNoToolCall = Phrase(
        zh: "[系统] 司机要求执行操作，但你没有调用工具。请调用对应工具，或如实说明无法执行。",
        en: "[System] The driver asked for an action, but you called no tool. Call the right tool, or say honestly that it cannot be done.")
    public static let correctionClaimAfterFailure = Phrase(
        zh: "[系统] 工具返回失败，操作没有完成。请如实告诉司机失败原因，不要说已完成。",
        en: "[System] The tool failed and the action was not done. Tell the driver honestly why; do not say it is done.")
    public static let correctionPartialScenario = Phrase(
        zh: "[系统] 场景只完成了一部分。请只说已完成的部分，并说明未完成的部分。",
        en: "[System] Only part of the scenario was done. Say only the part that was done, and say what was not done.")
    public static let correctionNavigationNotStarted = Phrase(
        zh: "[系统] NAVIGATION_NOT_STARTED：导航还没有开始，不要说导航已开始。",
        en: "[System] NAVIGATION_NOT_STARTED: navigation has not started; do not say it has.")
    public static let correctionMusicNotConfirmed = Phrase(
        zh: "[系统] MUSIC_NOT_CONFIRMED：没有确认音乐正在播放，不要说正在播放。",
        en: "[System] MUSIC_NOT_CONFIRMED: music playing is not confirmed; do not say it is playing.")
    public static let correctionClarifyReferent = Phrase(
        zh: "[系统] 指代不明确。请用一句简短的话问司机具体指哪一项。",
        en: "[System] It is unclear what the driver means. Ask in one short sentence which one.")
    public static let correctionUnverifiedClaim = Phrase(
        zh: "[系统] 你声称已完成操作，但没有成功的工具结果。请先调用工具，或如实说明。",
        en: "[System] You said an action was done, but there is no successful tool result. Call the tool first, or say so honestly.")
    /// F-26 §5 item 4: the F-05a §16 item 5 re-ask, the English exactly as item 4 gives it.
    public static let correctionWrongLanguage = Phrase(
        zh: "[系统] WRONG_LANGUAGE：刚才的回答不是中文、英文或日语，已作废。请用中文简短地请司机再说一遍。",
        en: "[System] WRONG_LANGUAGE: your last reply was not Chinese, English or Japanese and was dropped. Briefly ask the driver, in English, to say it again.")
    public static func correctionWrongLanguageHeard(_ words: String) -> Phrase {
        Phrase(zh: "[系统] WRONG_LANGUAGE：刚才的回答不是中文、英文或日语，已作废。司机刚才说的是「\(words)」。请用中文回答这句话。",
               en: "[System] WRONG_LANGUAGE: your last reply was not Chinese, English or Japanese and was dropped. The driver said “\(words)”. Answer it in English.")
    }
    public static let correctionEventsResultPending = Phrase(
        zh: "[系统] RESULT_PENDING tool=find_events：活动还在查，跟司机说还在查，好了告诉他。",
        en: "[System] RESULT_PENDING tool=find_events: events are still being looked up; tell the driver it is still looking and you will say when it is ready.")
    public static let correctionNetworkBlamed = Phrase(
        zh: "[系统] NETWORK_BLAMED：网络没有问题，只是现在查不了网上的信息。请如实这样说，不要说网络有问题或连不上网。",
        en: "[System] NETWORK_BLAMED: the network is fine; online information just cannot be looked up now. Say exactly that; do not say the network is down.")
    public static let correctionTripClaimAfterFailure = Phrase(
        zh: "[系统] 行程没有改成，原因在上一个工具结果的 problems 里。如实告诉司机没改成和原因，不要说已经加了。",
        en: "[System] The trip was not changed; the reason is in the last tool result's problems. Tell the driver honestly it was not changed and why; do not say it was added.")
    public static let correctionTripUnverifiedClaim = Phrase(
        zh: "[系统] 行程还没有改：没有成功的 plan_trip 结果。先调用 plan_trip，或如实告诉司机还没改。",
        en: "[System] The trip has not been changed: there is no successful plan_trip result. Call plan_trip first, or tell the driver honestly it is not changed yet.")

    // MARK: Session notes (F-26 §5 items 3-4; F-09b §5, §6, §14, §16, F-18 §21)

    /// `windows`: driver, passenger, rear left, rear right.
    public static func carStateNote(ac: Bool, temperature: String, fan: Int, windows: [Int], seat: Int, speed: String?) -> Phrase {
        Phrase(zh: "[系统] 车内状态：空调\(ac ? "开" : "关")，\(temperature)度，风量\(fan)；车窗 主驾\(windows[0])% 副驾\(windows[1])% 后左\(windows[2])% 后右\(windows[3])%；座椅 主驾\(seat)档；车速\(speed ?? "未知")公里。这句不用回答。",
               en: "[System] Car: air-con \(ac ? "on" : "off"), \(temperature) °C, fan \(fan); windows driver \(windows[0])% passenger \(windows[1])% rear left \(windows[2])% rear right \(windows[3])%; driver seat level \(seat); speed \(speed.map { "\($0) km/h" } ?? "unknown"). No reply needed.")
    }
    public static func nowNote(_ parts: [String]) -> Phrase {
        Phrase(zh: "[系统] 现在：" + parts.joined(separator: "；") + "。这句不用回答。",
               en: "[System] Now: " + parts.joined(separator: "; ") + ". No reply needed.")
    }
    public static func notePlace(_ place: String) -> Phrase { Phrase(zh: "位置：\(place)", en: "place: \(place)") }
    public static let placeUnknown = Phrase(zh: "不知道", en: "unknown")
    public static func tripPlace(_ trip: String) -> Phrase { Phrase(zh: "行程位置（\(trip)）", en: "trip location (\(trip))") }
    public static let onHighway = Phrase(zh: "在高速上", en: "on a highway")
    public static let offHighway = Phrase(zh: "不在高速上", en: "not on a highway")
    public static func localTime(_ time: String) -> Phrase { Phrase(zh: "当地时间 \(time)", en: "local time \(time)") }
    public static func screenNote(_ parts: [String]) -> Phrase {
        Phrase(zh: "[系统] 屏幕：" + parts.joined(separator: "；") + "。这句不用回答。",
               en: "[System] Screen: " + parts.joined(separator: "; ") + ". No reply needed.")
    }
    public static let destinationNone = Phrase(zh: "[系统] 导航已结束，现在没有目的地。这句不用回答。",
                                               en: "[System] Navigation has ended; there is no destination now. No reply needed.")
    public static func destination(_ name: String) -> Phrase {
        Phrase(zh: "[系统] 现在的导航目的地是「\(name)」。司机没说清地点时，指的可能是这里。这句不用回答。",
               en: "[System] The navigation destination is “\(name)”. When the driver names no place, they may mean this one. No reply needed.")
    }
    public static func screenPick(tool: String, index: String, result: String) -> Phrase {
        Phrase(zh: "[系统] 用户在屏幕上点选了 \(tool)\(index)，" + "结果：\(result)。只按这个结果用一句话告诉用户，不要再调用工具。",
               en: "[System] The driver tapped \(tool)\(index) on the screen, result: \(result). Tell the driver in one sentence from this result only; call no more tools.")
    }
    public static func summaryLine(driver: String, reply: String, tools: [String]) -> Phrase {
        Phrase(zh: "司机「\(driver)」→ 你「\(reply)」" + (tools.isEmpty ? "" : "（" + tools.joined(separator: "，") + "）"),
               en: "driver “\(driver)” → you “\(reply)”" + (tools.isEmpty ? "" : " (" + tools.joined(separator: ", ") + ")"))
    }
    public static func summary(_ lines: String) -> Phrase {
        Phrase(zh: "[系统] 接着之前的对话。最近几句：" + lines + "。这句不用回答。",
               en: "[System] Continuing the earlier conversation. Last exchanges: " + lines + ". No reply needed.")
    }
    public static func lateResult(tool: String, payload: String) -> Phrase {
        Phrase(zh: "（刚才\(tool)的结果：\(payload)）", en: "(Result of the earlier \(tool): \(payload)) ")
    }
    public static let navTapNext = Phrase(zh: "[系统] 司机点了「去下一站」。这句不用回答。", en: "[System] The driver tapped “Next stop”. No reply needed.")
    public static let navTapStop = Phrase(zh: "[系统] 司机点了「结束导航」。这句不用回答。", en: "[System] The driver tapped “End navigation”. No reply needed.")

    // Tool result texts, `next` glosses and spoken lines moved to results.json / spoken.json (F-27 §6, T-096c).

    // MARK: Window names and seat (F-26 §5 item 4: code-table words; order driver, passenger, rear left, rear right)

    public static let windowNames: [Phrase] = [
        Phrase(zh: "主驾车窗", en: "the driver's window"), Phrase(zh: "副驾车窗", en: "the passenger window"),
        Phrase(zh: "左后车窗", en: "the rear left window"), Phrase(zh: "右后车窗", en: "the rear right window"),
    ]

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

    // MARK: Trip and navigation notes (F-26 §5 item 3, T-095b review; F-15b §29, §57)

    public static func arrivedNext(index: String, name: String, next: String, minutes: Phrase?) -> Phrase {
        Phrase(zh: "[系统] 已到达第\(index)站\(name)。下一站是\(next)\(minutes?.zh ?? "")。问司机要不要现在去下一站。",
               en: "[System] Arrived at stop \(index), \(name). The next stop is \(next)\(minutes?.en ?? ""). Ask the driver whether to go to the next stop now.")
    }
    public static func aboutMinutes(_ minutes: String) -> Phrase { Phrase(zh: "，约\(minutes)分钟", en: ", about \(minutes) min away") }
    public static func arrivedHotel(name: String, nextDay: String) -> Phrase {
        Phrase(zh: "[系统] 已到达酒店\(name)，今天的行程结束了。用一句话告诉司机，明天说「开始第\(nextDay)天」。",
               en: "[System] Arrived at the hotel \(name); today's trip is done. Tell the driver in one sentence; tomorrow say “start day \(nextDay)”.")
    }
    public static func arrivedDayDone(index: String, name: String) -> Phrase {
        Phrase(zh: "[系统] 已到达第\(index)站\(name)。这一天的地点都去完了。问司机要不要开始下一天。",
               en: "[System] Arrived at stop \(index), \(name). Every place of this day is done. Ask the driver whether to start the next day.")
    }
    public static func editOpened(_ name: String) -> Phrase { Phrase(zh: "打开了行程「\(name)」", en: "opened the trip “\(name)”") }
    public static func editRemoved(_ index: String, _ name: String) -> Phrase {
        Phrase(zh: "去掉了第\(index)个：\(name)", en: "removed number \(index): \(name)")
    }
    public static func editMoved(_ from: String, _ to: String) -> Phrase {
        Phrase(zh: "把第\(from)个移到了第\(to)个", en: "moved number \(from) to number \(to)")
    }
    public static func editAdded(_ name: String) -> Phrase { Phrase(zh: "加入了\(name)", en: "added \(name)") }
    public static func screenEdit(what: Phrase, count: String) -> Phrase {
        Phrase(zh: "[系统] 司机在屏幕上\(what.zh)，现在清单有\(count)个地点。这句不用回答。",
               en: "[System] On the screen the driver \(what.en); the list now has \(count) places. No reply needed.")
    }
    /// F-18 §37 item 2: the 现在 note's part per running background job.
    public static func runningEvents(seconds: String) -> Phrase {
        Phrase(zh: "后台在查：活动（已过\(seconds)秒）", en: "looking up in the background: events (\(seconds) s so far)")
    }
    public static let runningTrip = Phrase(zh: "后台在查：行程", en: "looking up in the background: the trip")

}
