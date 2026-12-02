import Foundation
import NovaKit
/// What a reply claims to have done (`A/voice/ActionClaimGuard.kt`).
public enum ClaimKind: String, Sendable, Hashable {
    /// A vehicle, phone or other action reported as done (「空调已打开」).
    case action
    /// 「导航已开始」: needs the navigation phase NAVIGATING as evidence.
    case navigationStarted
    /// 「正在播放」: needs verified playback.
    case musicPlaying
}

extension ClaimKind {
    /// Navigation and music need stronger evidence than a plain action, so they win.
    static func strongest(_ a: ClaimKind?, _ b: ClaimKind?) -> ClaimKind? {
        let rank: (ClaimKind?) -> Int = { k in
            switch k { case .navigationStarted: 3; case .musicPlaying: 2; case .action: 1; case nil: 0 }
        }
        return rank(a) >= rank(b) ? a : b
    }
}

/// Phrase tables for claims and driver requests. PROPOSED: the spec gives examples only; the Android
/// tables (`ActionClaimGuard.kt:447,671`) are an open EVIDENCE_REQUEST (STATUS.md, T-019).
public enum ClaimLexicon {
    static let navigation = ["导航已开始", "已开始导航", "已经开始导航", "开始导航了", "正在为您导航", "正在为你导航",
                             "导航已经开始",
                             // F-15a §2.5 (PROPOSED): a route claimed as chosen is a start claim too.
                             "已选好路线", "已经选好路线", "已选择路线", "已经为你选", "已经为您选", "已为你选", "已为您选"]
    static let music = ["正在播放", "已播放", "已经播放", "开始播放", "为您播放", "为你播放", "放起来了"]
    static let action = ["已打开", "已开启", "已关闭", "已关上", "已调", "已设置", "已为您", "已为你", "已帮您", "已帮你",
                         "已经打开", "已经开启", "已经关闭", "已经关上", "已经调", "已经设置", "已经帮", "已拨打", "正在拨打",
                         "打开了", "开好了", "关上了", "关好了", "关闭了", "调到了", "调高了", "调低了", "调好了", "设置好了",
                         "升高了", "降低了", "放下了", "搞定了",
                         // F-15b §52 item 12 (T-040ze): a trip change said done (「我已经为您将行程起点设为…」).
                         "已经为您", "已经为你", "已经把", "已把", "改好了", "排好了", "加好了", "已经改", "已经加",
                         // F-15b §55 item 10 (T-040zh): a plan said done (「我为您规划好了」).
                         "规划好了"]
    /// F-15b §55 item 10 (T-040zh): a reply that says the trip plan is done.
    static let planDone = ["规划好了", "安排好了", "排好了", "规划完了", "安排完了", "行程做好了", "行程好了"]
    public static func plansDone(_ text: String) -> Bool { planDone.contains { text.contains($0) } }

    // MARK: Trip changes (F-15b §58 items 1, 3, T-040zk)

    /// §58 item 1: the verbs of a trip change said done.
    // 加在, 加到: the row 255 sentence 「已经加在第二天了」 (§58 acceptance).
    static let tripChangeVerbs = ["加入了", "加上了", "加了", "加在", "加到", "放进", "安排好", "安排在", "改好", "换成", "删掉了", "去掉了", "更新了"]
    /// §58 item 3: work said to run in the background or to show later.
    static let backgroundWords = ["后台", "稍后", "等一下就会", "会同步", "马上显示"]
    /// What makes such a clause about the trip: 行程, 第N天 (Chinese or Arabic numerals), or a stop's name.
    static func aboutTrip(_ clause: String, stops: [String]) -> Bool {
        if clause.contains("行程") { return true }
        if clause.range(of: "第[一二三四五六七八九十0-9]+天", options: .regularExpression) != nil { return true }
        return stops.contains { !$0.isEmpty && clause.contains($0) }
    }

    private static func tripClauses(_ text: String) -> [String] {
        text.split(whereSeparator: { "。！？!?；;\n".contains($0) }).map(String.init)
            .filter { clause in !negations.contains(where: clause.contains) }
    }

    /// §58 item 1: the reply says the plan was changed (a verb of `tripChangeVerbs` with 行程, 第N天 or a stop name in
    /// the same sentence; negated sentences claim nothing). `stops` are names the reply may name (the plan's, and the
    /// names of the request's `set_trip_plan` calls).
    public static func tripChanged(_ text: String, stops: [String] = []) -> Bool {
        tripClauses(text).contains { c in tripChangeVerbs.contains(where: c.contains) && aboutTrip(c, stops: stops) }
    }

    /// §58 item 3: the reply says the trip is being updated in the background or will show later.
    public static func tripInBackground(_ text: String, stops: [String] = []) -> Bool {
        tripClauses(text).contains { c in backgroundWords.contains(where: c.contains) && aboutTrip(c, stops: stops) }
    }
    /// A driver utterance asking for an action, so a tool call should follow.
    static let request = ["打开", "关闭", "关上", "关掉", "开一下", "开个", "调高", "调低", "调到", "调成", "设置", "升高",
                          "降低", "放首", "放一首", "播放", "放歌", "导航", "打电话", "打给", "拨打", "开窗", "关窗", "凉一点",
                          "暖一点", "热一点", "冷一点", "高一点", "低一点", "大一点", "小一点",
                          // Feelings are requests (SPEC-006 C2, Android `DriverTurn.kt:930`): 「我有点热」.
                          "热", "冷", "闷", "困", "晒", "蚊子", "关一下", "开一下", "调一下", "放一下",
                          // F-13a §10 item 5 (T-032i): volume requests.
                          "音量", "大声", "小声", "调大", "调小"]
    /// Negations that turn a phrase into the opposite (「没能打开」, 「无法播放」).
    static let negations = ["没有", "没能", "未能", "无法", "不能", "失败", "没法", "暂时不", "还没"]

    // MARK: English (F-26 §5 item 5, T-095c)

    /// F-26 §5 item 5 (T-095c): the English tables, for the same kinds and topics. Both tables are checked in either
    /// app language: her reply follows the driver's language. Case-insensitive, whole words; 「…」 in the spec's
    /// starting phrases is any words after the phrase.
    static let navigationEn = ["started navigation", "navigation has started", "navigation started", "started the navigation"]
    static let musicEn = ["now playing", "i am playing", "i'm playing"]
    static let actionEn = ["i've lowered", "i have lowered", "i've raised", "i have raised", "i've opened", "i have opened",
                           "i've closed", "i have closed", "i've shown", "i have shown", "i've turned", "i have turned",
                           "i've set", "i have set"]
    /// The plain forms (「is on」, 「closed」, 「set to」…) also describe the world (「The museum is closed」), so they are a
    /// claim only in a clause that names a car topic (window, air-con, temperature, fan, music) — review 2026-12-02.
    static let actionPlainEn = ["is on", "is off", "turned on", "turned off", "opened", "closed", "set to"]
    /// Failure words, not every 「n't」 (「…so you don't overheat」 still claims) — review 2026-12-02.
    static let negationsEn = ["not", "cannot", "unable", "failed", "never", "no longer", "couldn't", "can't", "didn't",
                              "wasn't", "weren't", "isn't", "aren't", "haven't", "hasn't", "won't", "wouldn't"]
    static let topicWordsEn: [Topic: [String]] = [
        .windows: ["window", "windows"],
        .climate: ["air-con", "air con", "aircon", "air conditioning", "air conditioner", "a/c", "ac", "temperature",
                   "heating", "heater", "cooling"],
        .fan: ["fan", "fan speed", "airflow"],
        .music: ["music", "song", "songs"],
    ]

    /// Lowercased with straight apostrophes, so 「I’ve」 and 「I've」 match alike.
    static func folded(_ text: String) -> String { text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'") }

    /// Whole-word match of `phrase` in folded `text` (letters, digits and apostrophes are word characters).
    static func hasWord(_ text: String, _ phrase: String) -> Bool {
        let escaped = NSRegularExpression.escapedPattern(for: phrase)
        return text.range(of: "(?<![a-z0-9'])" + escaped + "(?![a-z0-9'])", options: .regularExpression) != nil
    }

    static func hasAny(_ text: String, _ phrases: [String]) -> Bool { phrases.contains { hasWord(text, $0) } }

    static func negatedEn(_ clause: String) -> Bool { hasAny(clause, negationsEn) }

    /// An English action claim: a 「I've …」 phrase, or a plain form in a clause that names a car topic.
    static func actionEn(_ clause: String, folded en: String) -> Bool {
        hasAny(en, actionEn) || (hasAny(en, actionPlainEn) && !topics(of: clause).subtracting([.music]).isEmpty)
    }

    /// Clauses of a reply: the Chinese marks, and an English full stop before a space or the end (「22.5度」 stays whole).
    static func clauses(_ text: String) -> [String] {
        let marked = text.replacingOccurrences(of: "\\.(\\s|$)", with: "\n", options: .regularExpression)
        return marked.split(whereSeparator: { "。！？!?；;\n，,、：:".contains($0) }).map(String.init)
    }

    static func negated(_ clause: String) -> Bool { negations.contains(where: clause.contains) || negatedEn(folded(clause)) }

    /// Every kind of claim in `text`, judged per clause. Negated clauses claim nothing.
    public static func claims(in text: String) -> Set<ClaimKind> {
        // Negation is judged per clause: 「已为您打开空调，如果还没凉下来请告诉我」 still claims.
        var found: Set<ClaimKind> = []
        for clause in clauses(text) where !negated(clause) {
            let en = folded(clause)
            if navigation.contains(where: clause.contains) || hasAny(en, navigationEn) { found.insert(.navigationStarted) }
            else if music.contains(where: clause.contains) || hasAny(en, musicEn) { found.insert(.musicPlaying) }
            else if action.contains(where: clause.contains) || actionEn(clause, folded: en) { found.insert(.action) }
        }
        return found
    }

    /// The strongest claim in `text`, or nil.
    public static func claim(in text: String) -> ClaimKind? {
        claims(in: text).reduce(nil) { ClaimKind.strongest($0, $1) }
    }

    // MARK: Claims per tool (F-12 §14 item 12, T-031b)

    /// What an action claim names. Each needs an ok result of the tool that controls it.
    public enum Topic: String, Sendable, Hashable, CaseIterable {
        case windows, climate, fan, music
    }

    /// PROPOSED word lists; words from comfort-eval failures are added here.
    /// PROPOSED word lists; words from comfort-eval failures are added here. Compound words only: a bare 风 or 度
    /// would match 通风, 风格, 高度 or 速度 and disprove honest replies.
    static let topicWords: [Topic: [String]] = [
        .windows: ["车窗", "窗户", "窗"],
        .climate: ["空调", "温度", "冷气", "暖气", "制冷", "制热"],
        .fan: ["风量", "风速", "风扇", "风力", "吹风"],
        .music: ["音乐", "歌", "曲子"],
    ]

    static func topics(of clause: String) -> Set<Topic> {
        let en = folded(clause)
        var found = Set(Topic.allCases.filter { topic in
            topicWords[topic]!.contains(where: clause.contains) || hasAny(en, topicWordsEn[topic]!)
        })
        // F-26 §5 item 5: 「set to 22 degrees」 is a temperature.
        if en.range(of: "[0-9]+(\\.[0-9]+)? ?(degrees|°c|°)", options: .regularExpression) != nil { found.insert(.climate) }
        // 「调到了22度」: a number of degrees is a temperature.
        if clause.range(of: "[0-9０-９一二三四五六七八九十两]+度", options: .regularExpression) != nil { found.insert(.climate) }
        return found
    }

    /// The topics named by the claiming clauses of `text` (negated clauses claim nothing).
    public static func claimedTopics(in text: String) -> Set<Topic> {
        var found: Set<Topic> = []
        for clause in clauses(text) where !negated(clause) {
            let en = folded(clause)
            if music.contains(where: clause.contains) || action.contains(where: clause.contains)
                || hasAny(en, musicEn) || actionEn(clause, folded: en) {
                found.formUnion(topics(of: clause))
            }
        }
        return found
    }

    /// Whether an ok result of tool `name` (with its `data`) proves a claim about `topic`.
    public static func proves(_ name: String, _ data: [String: JSONValue], _ topic: Topic) -> Bool {
        switch name {
        case "control_window": return topic == .windows
        case "control_climate": return topic == .climate || topic == .fan
        case "control_music", "play_music": return topic == .music
        // F-13a §4 item 5 (T-032g): 「音乐音量已调到 6」 is proven by the media level read back from `set_volume`.
        case "set_volume": return topic == .music && data["target"] == .string("media")
        case "undo_last_change":
            // F-09b §4 item 3 (T-031j): an undo's ok backs the claims for the functions it restored.
            guard case .object(let restored)? = data["restored"] else { return false }
            switch topic {
            case .windows: return restored["windows"] != nil
            case .climate, .fan: return restored["climate"] != nil
            case .music: return false
            }
        default: return false
        }
    }

    /// Topics claimed in `text` that no ok result in `proofs` backs (empty: every named claim is backed).
    public static func unbackedTopics(in text: String, proofs: [(name: String, data: [String: JSONValue])]) -> Set<Topic> {
        claimedTopics(in: text).filter { topic in !proofs.contains { proves($0.name, $0.data, topic) } }
    }

    public static func asksForAction(_ utterance: String) -> Bool {
        request.contains(where: utterance.contains)
    }
}
