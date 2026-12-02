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
}
