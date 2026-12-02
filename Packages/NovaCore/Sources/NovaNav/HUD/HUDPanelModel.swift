import NovaKit
import NovaPorts

/// One Amap manoeuvre icon (F-17, contracts/navigation.md HUD fields: icon type 2–16).
public struct TurnIndicator: Sendable, Hashable {
    public let word: String
    public let arrow: String

    public init(word: String, arrow: String) {
        self.word = word
        self.arrow = arrow
    }

    /// PROPOSED table from the public `AMapNaviIconType` enum; pending the Android
    /// `TextNavigationPanelModel.kt:56-87` table via EVIDENCE_REQUEST. Unknown types (the simulated engine
    /// sends 0) give nil: the panel shows distance and road only, never an invented manoeuvre (§8).
    public static func forIconType(_ iconType: Int, language: AppLanguage = .zh) -> TurnIndicator? {
        let arrow: String
        switch iconType {
        case 2: arrow = "←"
        case 3: arrow = "→"
        case 4: arrow = "↖"
        case 5, 12: arrow = "↗"
        case 6: arrow = "↙"
        case 7: arrow = "↘"
        case 8: arrow = "↶"
        case 9, 16: arrow = "↑"
        case 11: arrow = "↻"
        case 10, 13, 14, 15: arrow = "●"
        default: return nil
        }
        guard let word = Phrasebook.turnWords[iconType] else { return nil }
        return TurnIndicator(word: word.text(language), arrow: arrow)
    }
}

/// F-17 text navigation panel. Pure value built from the latest navi data.
public struct HUDPanelModel: Sendable, Hashable {
    public static let waitingText = Phrasebook.hudWaiting.zh

    public let title: String
    /// nil before the first `naviInfo` (the view shows `waitingText`) or for an unknown icon type.
    public let turn: TurnIndicator?
    public let stepDistanceText: String?
    /// 「进入 {road}」; omitted when the road name is missing or blank (§8).
    public let nextRoadText: String?
    public let remainingText: String?
    /// 「限速 N km/h」 only when limit > 0 (limit 0 = no data).
    public let speedLimitText: String?
    public let lastGuidance: String?
    public let statusText: String?

    /// F-26 §5 item 2 (T-095a review): every text in the app language; the road and destination as the source gives them.
    public init(destinationName: String, naviInfo: NaviInfo?, lastGuidance: String? = nil, speedLimitKmh: Int = 0,
                language: AppLanguage = .zh) {
        title = Phrasebook.hudTitle(destination: destinationName).text(language)
        self.lastGuidance = lastGuidance
        speedLimitText = speedLimitKmh > 0 ? Phrasebook.hudSpeedLimit(speedLimitKmh).text(language) : nil
        guard let info = naviInfo else {
            turn = nil
            stepDistanceText = nil
            nextRoadText = nil
            remainingText = nil
            statusText = Phrasebook.hudWaiting.text(language)
            return
        }
        statusText = nil
        turn = TurnIndicator.forIconType(info.iconType, language: language)
        stepDistanceText = Self.stepDistance(info.stepDistanceMeters, language: language)
        if let road = info.nextRoadName?.trimmingSpaces, !road.isEmpty {
            nextRoadText = Phrasebook.hudEnterRoad(road: road).text(language)
        } else {
            nextRoadText = nil
        }
        remainingText = Phrasebook.hudRemaining(km: Self.kilometres(info.remainingMeters), minutes: Self.minutes(info.remainingSeconds)).text(language)
    }

    /// ≥ 1 000 m → 「x.x 公里」, else 「N 米」.
    static func stepDistance(_ meters: Int, language: AppLanguage = .zh) -> String {
        (meters >= 1_000 ? Phrasebook.hudKilometres(km: kilometres(meters)) : Phrasebook.hudMetres(max(meters, 0))).text(language)
    }

    /// One decimal, rounded half up, locale-free.
    static func kilometres(_ meters: Int) -> String {
        let tenths = (max(meters, 0) + 50) / 100
        return "\(tenths / 10).\(tenths % 10)"
    }

    /// Whole minutes, rounded up so a non-zero remainder never reads as 0 (PROPOSED rounding).
    static func minutes(_ seconds: Int) -> Int {
        (max(seconds, 0) + 59) / 60
    }
}

private extension String {
    var trimmingSpaces: String {
        var scalars = Substring(self)
        while let first = scalars.first, first.isWhitespace { scalars.removeFirst() }
        while let last = scalars.last, last.isWhitespace { scalars.removeLast() }
        return String(scalars)
    }
}
