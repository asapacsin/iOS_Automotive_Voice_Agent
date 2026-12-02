/// F-26 §5 item 2 (T-095a): one text in both app languages. Both are required by the initializer, so a missing
/// English text is a compile error, never a fallback (row 3).
public struct Phrase: Sendable, Hashable {
    public let zh: String
    public let en: String

    public init(zh: String, en: String) {
        self.zh = zh
        self.en = en
    }

    public func text(_ language: AppLanguage) -> String {
        switch language {
        case .zh: zh
        case .en: en
        }
    }
}

/// F-26 §5 item 2 (T-095a): the text NovaCore builds for the screen, keyed by `AppLanguage`. Pure Swift (NovaCore
/// builds on Linux). Text built from values is a function returning a `Phrase`. Names from a source (places, events)
/// are passed in as they are.
public enum Phrasebook {
    // MARK: Trip cards and strip (F-15b §11, §37, §52, §64, §66, §71, §75)

    public static let unplaced = Phrase(zh: "位置待确认", en: "Location to confirm")
    public static func mapStatus(_ status: String) -> Phrase { Phrase(zh: "高德标注：\(status)", en: "Amap says: \(status)") }
    public static let tagHotel = Phrase(zh: "住", en: "Stay")
    public static let tagAirport = Phrase(zh: "机场", en: "Airport")
    public static let tagRental = Phrase(zh: "租", en: "Rental")
    public static let emptyDay = Phrase(zh: "这一天还没有安排", en: "Nothing planned for this day yet")
    public static let borderCard = Phrase(zh: "过关时间未计入", en: "Border crossing time not included")
    public static let venueMissing = Phrase(zh: "场馆未找到", en: "Venue not found")
    public static let datesMissing = Phrase(zh: "日期未找到", en: "Dates not found")
    public static func startsAt(_ time: String) -> Phrase { Phrase(zh: "\(time)开始", en: "starts \(time)") }
    public static let imageNotFound = Phrase(zh: "未找到图片", en: "No picture found")
    public static let webImage = Phrase(zh: "网络图片", en: "Web picture")

    // MARK: Work progress (F-15b §50 item 6, §58, §62 item 12; F-18)

    public static let tripFind = Phrase(zh: "查找景点和酒店", en: "Finding sights and hotels")
    public static let tripCheck = Phrase(zh: "检查地点位置", en: "Checking places")
    public static let tripTimes = Phrase(zh: "计算开车时间", en: "Working out drive times")
    public static func outOfArea(_ n: Int) -> Phrase {
        Phrase(zh: "\(n) 个地方在范围外，正在换", en: "\(n) \(n == 1 ? "place is" : "places are") out of range, replacing")
    }
    public static let tripEdit = Phrase(zh: "正在改行程", en: "Changing the trip")
    public static func tripFinding(_ name: String) -> Phrase { Phrase(zh: "正在找\(name)", en: "Finding \(name)") }
    public static func tripAdded(_ names: [String]) -> Phrase {
        Phrase(zh: "已加入" + names.joined(separator: "、"), en: "Added " + names.joined(separator: ", "))
    }
    public static let tripUpdated = Phrase(zh: "行程已更新", en: "Trip updated")
    public static func tripNotSaved(_ line: String) -> Phrase { Phrase(zh: "没保存：\(line)", en: "Not saved: \(line)") }
    public static let tripChecking = Phrase(zh: "正在核对行程", en: "Checking the trip")
    public static let handedOver = Phrase(zh: "已交给规划助手", en: "Handed to the trip planner")
    public static let tripPlanning = Phrase(zh: "正在规划行程", en: "Planning the trip")
    public static func tripCounting(_ round: Int) -> Phrase {
        Phrase(zh: "正在核对路线（第\(round)轮）", en: "Checking the route (round \(round))")
    }
    public static func tripRevising(_ round: Int) -> Phrase {
        Phrase(zh: "正在修改行程（第\(round)轮）", en: "Revising the trip (round \(round))")
    }
    public static func lookingUp(_ what: String) -> Phrase { Phrase(zh: "正在查：\(what)", en: "Looking up: \(what)") }
    public static let searching = Phrase(zh: "正在搜索…", en: "Searching…")
    public static let checkingWeather = Phrase(zh: "正在查天气…", en: "Checking the weather…")
    public static let checking = Phrase(zh: "正在查…", en: "Looking it up…")

    // MARK: Driver line (F-05a §16)

    public static let unclearDriverLine = Phrase(zh: "（没听清）", en: "(didn't catch that)")

    // MARK: Guidance (F-26 §5 item 8, T-095e)

    /// The route engine's own spoken lines (F-15a §8) and the OSRM attribution (F-15b §47 item 8).
    public static let offRoute = Phrase(zh: "已偏离路线，正在重新规划。", en: "You are off the route. Recalculating.")
    public static let signalWeak = Phrase(zh: "定位信号弱，导航暂停更新。",
                                          en: "The location signal is weak. Guidance is paused.")
    public static let rerouteFailed = Phrase(zh: "重新规划失败，继续按原路线。",
                                             en: "Recalculating failed. Continuing on the current route.")
    public static let osrmAttribution = Phrase(zh: "路线 © OSRM · 地图数据 © OpenStreetMap",
                                               en: "Route © OSRM · Map data © OpenStreetMap")
    // MARK: App's own lines (F-26 §5 item 4; F-05a §15 item 5, F-01 §14 item 8, F-24 §17)

    public static let fallbackLine = Phrase(zh: "没听清，请再说一遍", en: "Sorry, I didn't catch that. Please say it again.")
    public static let wakeHint = Phrase(zh: "说“你好小诺”唤醒", en: "Say “Hey Nova” to wake me")
    public static let reconnecting = Phrase(zh: "重新连接中…", en: "Reconnecting…")
    public static let reconnected = Phrase(zh: "已重新连接", en: "Reconnected")
    public static let connectionFailed = Phrase(zh: "连接失败，点按重试", en: "Connection failed, tap to retry")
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
    public static let tripPendingNext = Phrase(zh: "结果还没回来，不要说已经做好", en: "the result is not back yet; do not say it is done")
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
    public static let handoffBackground = Phrase(zh: "已经交给后台去做，系统会告诉司机。现在不用说话，结果稍后发给你。",
                                                 en: "Handed to the background; the app will tell the driver. Say nothing now; the result comes to you later. ")
    public static let handoffLookup = Phrase(zh: "已经在后台查，结果稍后发给你。告诉司机在查，好了告诉他。",
                                             en: "Being looked up in the background; the result comes to you later. Tell the driver you are looking and will say when it is ready. ")
    public static let navTapNext = Phrase(zh: "[系统] 司机点了「去下一站」。这句不用回答。", en: "[System] The driver tapped “Next stop”. No reply needed.")
    public static let navTapStop = Phrase(zh: "[系统] 司机点了「结束导航」。这句不用回答。", en: "[System] The driver tapped “End navigation”. No reply needed.")

    // MARK: Tool result texts (F-26 §5 item 4: announce, next, instruction)

    public static let vehicleFailureInstruction = Phrase(zh: "操作没有成功。如实告诉用户没有完成，不要说已经完成。",
                                                         en: "The action did not work. Tell the driver honestly it was not done; do not say it is done.")
    public static let announceInstruction = Phrase(zh: "用 announce 这句话告诉用户做了什么，可以换口气，不要加没做的事",
                                                   en: "Tell the driver what was done using announce; you may rephrase it, but add nothing that was not done")
    public static let sayBriefly = Phrase(zh: "用自己的话简短地说。", en: "Say it briefly in your own words. ")
    public static func may(_ glosses: [String]) -> Phrase {
        Phrase(zh: "可以：" + glosses.joined(separator: "；") + "。", en: "You may: " + glosses.joined(separator: "; ") + ". ")
    }
    public static func mustNot(_ glosses: [String]) -> Phrase {
        Phrase(zh: "不要：" + glosses.joined(separator: "；") + "。", en: "Do not: " + glosses.joined(separator: "; ") + ".")
    }

    /// `ReplyMay` glosses (F-09b §13); zh is the gloss the result shape always had.
    public static func gloss(_ may: ReplyMay) -> Phrase {
        let en: String = switch may {
        case .searchWider: "search a bit farther yourself"
        case .similarPlace: "search for a similar kind of place (for example a service area or rest stop)"
        case .offerNearest: "offer to go to the nearest one in facts"
        case .askPick: "ask the driver which one"
        case .tryLater: "say to try again later"
        case .askPlace: "ask which city or place the driver means"
        case .nameSetting: "say what to turn on or set up in Settings"
        case .waitBriefly: "say it takes a moment"
        case .askConfirm: "ask the driver whether it is the one in facts"
        case .askDestination: "ask the driver where to go or what to look up"
        case .offerNearby: "offer to look nearby"
        case .askWhat: "ask the driver what they want"
        case .nameCommand: "say how to turn it on with the words in facts"
        case .readListInOrder: "read the list in the order of stops, only each number and name"
        case .askStart: "ask the driver where the trip starts"
        case .restateOptions: "briefly restate the items from options_on_screen, then ask which number"
        case .askCandidate: "ask whether it is the candidate_position item (say its number and name)"
        case .askWhichOption: "ask which item of options the driver means"
        case .useCloseWindow: "if the driver wants the window closed, call control_window action=close as usual"
        case .answerFromLast: "answer from the last result"
        case .askCall: "ask whether to call this person; after a yes call place_call again with confirmed=true"
        case .askFullName: "ask the driver for the full name"
        case .useAlongRoute: "call query_live_info (kind=along_route) for places along the route and answer from the result; call navigate_to only when the driver clearly says to go there"
        case .sayGuidanceContinues: "say navigation goes on, and to end it say end navigation"
        case .answerTurn: "answer this sentence itself briefly; if unclear, ask the driver to say it again"
        case .usePlayMusic: "when the driver named a song, singer, work or description, use play_music with that description"
        case .useNavigateNearby: "when the driver is looking for a place nearby (for example a gas or charging station), use navigate_to to search"
        case .askAddress: "ask the driver to say the address"
        case .retryWithTitle: "without a title, first decide on one specific song and call play_music again with its original title and singer"
        case .askRoute: "ask which route the driver wants (by the routes on screen)"
        case .sayDetail: "say what was not done and why (see detail)"
        case .offerDirect: "with only one place, offer to navigate there directly"
        case .useVoice: "say to change the list by voice while driving"
        case .sayEndFirst: "say navigation must end first"
        case .offerDelete: "say to delete one first"
        case .askNextDay: "ask whether to start the next day"
        case .offerMake: "say to make a trip first"
        case .nameStyles: "name the tones: sweet, tsundere, gentle, lively and normal"
        case .powerOnClimate: "first call control_climate{action=power_on} to turn the air-con on, and tell the driver after it worked"
        }
        return Phrase(zh: may.gloss, en: en)
    }

    public static func gloss(_ rule: ReplyMustNot) -> Phrase {
        let en: String = switch rule {
        case .claimStarted: "say it has started"
        case .claimDone: "say it is done"
        case .invent: "name people, places, numbers or times that are not in facts"
        case .askRephrase: "ask the driver to reword it"
        case .readList: "read out the list on screen"
        case .guessLocation: "guess the location"
        case .describeView: "describe the view"
        case .readDistances: "read out distances"
        case .readRoutes: "read out the other routes"
        case .claimPlaying: "say it is playing"
        case .callTools: "call any more tools"
        case .claimRepeated: "say it was done again"
        case .sayContactMissing: "say this person was not found"
        case .claimEnded: "say navigation has ended"
        case .askEnd: "ask whether to end navigation"
        case .mentionQuiet: "mention being quiet or not speaking"
        case .speak: "say anything"
        }
        return Phrase(zh: rule.gloss, en: en)
    }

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

    /// Every fixed result text above, for the result localizer's exact lookup (zh → en).
    public static let resultTexts: [Phrase] = [
        vehicleFailureInstruction, announceInstruction, tripPendingNext, handoffBackground, handoffLookup,
    ]
}
