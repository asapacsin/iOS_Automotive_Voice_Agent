// Tunable constants. Defaults equal the Android values and each field cites its spec line.
// Debug builds may override them for iOS re-tuning (F-04 §13); release builds use the defaults.

/// contracts/voice-agent.md §3, `A/voice/SpeechUplinkGate.kt:299-377`.
public struct UplinkGateTuning: Sendable, Hashable {
    public var onset = NovaDuration.milliseconds(200)
    public var preRoll = NovaDuration.milliseconds(300)
    public var hangover = NovaDuration.milliseconds(1200)
    public var evidenceWindow = NovaDuration.milliseconds(600)
    public var rmsFloor: Double = 120
    public var noiseFactor: Double = 2.2
    public var initialNoiseRMS: Double = 80
    public var warmUp = NovaDuration.milliseconds(1500)
    /// Flagged: shorter than this with voiced ratio below `flagVoicedRatio`.
    public var flagMaxLength = NovaDuration.milliseconds(800)
    public var flagVoicedRatio: Double = 0.35
    /// Held: shorter than this with voiced ratio below `holdVoicedRatio`.
    public var holdMaxLength = NovaDuration.milliseconds(1200)
    public var holdVoicedRatio: Double = 0.60
    /// Digital silence sent before `audioStreamEnd`.
    public var closingSilence = NovaDuration.milliseconds(1500)
    /// F-04 §14: her voice can still come back through the microphone this long after her playback ends.
    /// F-08 §17 item 7: 800 ms (one iOS field report: 300 ms leaked, 800 ms did not).
    public var echoTail = NovaDuration.milliseconds(800)
    /// F-04a: speech confirmation by the sound classifier; nil = 抗噪 off (F-04 rules only).
    public var speechConfirm: SpeechConfirmTuning? = SpeechConfirmTuning()
    /// F-04b §19 item 0 (T-013n): while her reply plays and through its echo tail, a frame is voiced only above
    /// `echoCoupling × ` the loudest playback frame of the last `echoWindow` (Geigel double-talk detection).
    public var echoWindow = NovaDuration.milliseconds(200)
    /// Measured by the 音频测试 echo trial (`EchoCoupling.measured`); nil until the phone has one (then
    /// `defaultEchoCoupling`, and the record says `coupling=default`).
    public var echoCoupling: Double?
    public static let defaultEchoCoupling = 0.5
    public init() {}
}

/// F-04b §19 item 0 (T-013n): the echo-path coupling from the echo trial (the driver silent while a loud reply plays):
/// the highest captured/played peak ratio over the trials times 2 (a 6 dB margin over the measured echo return loss).
public enum EchoCoupling {
    public static let margin = 2.0

    /// nil without a trial (the default applies).
    public static func measured(ratios: [Double]) -> Double? {
        let finite = ratios.filter { $0.isFinite && $0 >= 0 }
        guard let top = finite.max() else { return nil }
        return top * margin
    }

    /// `coupling=<value|default>` as the record writes it.
    public static func label(_ coupling: Double?) -> String {
        guard let coupling else { return "default" }
        return String((coupling * 1000).rounded() / 1000)
    }
}

/// F-04a §4: onset → open needs `required` of the last `window` classifier results at or above
/// `threshold`; an onset not confirmed within `maxWait` is rejected, or opens on F-04 rules alone when the
/// classifier sent nothing fresh, so a slow classifier never loses speech.
public struct SpeechConfirmTuning: Sendable, Hashable {
    public var threshold: Double = 0.6
    public var required = 2
    public var window = 3
    public var maxWait = NovaDuration.milliseconds(600)
    /// Results older than this (gate time) no longer count.
    public var freshness = NovaDuration.milliseconds(700)
    /// No result for this long (gate time): the classifier counts as gone and F-04 rules apply at once.
    public var activeTimeout = NovaDuration.milliseconds(2000)
    public init() {}
}

/// contracts/audio.md, `A/voice/MicInputGain.kt:23`.
public struct MicGainTuning: Sendable, Hashable {
    public var maxGain: Double = 3.0
    public var targetPeak: Double = 12_000
    public var noiseFloor: Double = 250
    public var riseFactor: Double = 1.15
    public init() {}
}

/// contracts/voice-agent.md §2, `A/voice/ListeningLifecycle.kt`.
public struct ListeningLifecycleTuning: Sendable, Hashable {
    public var activeIdle = NovaDuration.seconds(30)
    public var silentWait = NovaDuration.seconds(20)
    public var sleepToDeepIdle = NovaDuration.minutes(5)
    /// A deadline that passed while busy fires this long after becoming idle.
    public var busyGrace = NovaDuration.milliseconds(1500)
    public init() {}
}

/// contracts/voice-agent.md §8, `I/ReconnectPolicy.kt`.
public struct ReconnectTuning: Sendable, Hashable {
    /// F-24 §15 item 1: with the network up, retry until this long after the first failure (no attempt limit).
    public var retryWindow = NovaDuration.seconds(60)
    /// F-24 §15 item 4: a resumption handle kept after giving up is dropped this long after it was saved.
    public var keptHandleLifetime = NovaDuration.minutes(120)
    public var initialDelay = NovaDuration.milliseconds(200)
    public var maxDelay = NovaDuration.seconds(8)
    /// Delay doubles after each failed attempt, capped at `maxDelay`.
    public var multiplier: Int64 = 2
    public init() {}

    /// Delay before `attempt` (1-based): 200, 400, 800 ms ... capped at 8 s.
    public func delay(beforeAttempt attempt: Int) -> NovaDuration {
        var delay = initialDelay
        for _ in 1..<max(attempt, 1) {
            delay = delay * multiplier
            if delay >= maxDelay { return maxDelay }
        }
        return delay
    }
}

/// contracts/api-contracts.md (Gemini).
public struct RealtimeTuning: Sendable, Hashable {
    public var connectTimeout = NovaDuration.seconds(10)
    public var setupCompleteTimeout = NovaDuration.seconds(10)
    /// F-24 §15 item 9 (device 2026-11-16): a stalled socket left her silent for 30–40 s before the ping noticed;
    /// now a ping every 10 s and 5 s for the pong, so a dead socket is found within about 15 s. A frame
    /// received during the pong wait counts as alive (a pong behind a long reply on a slow link).
    public var pingInterval = NovaDuration.seconds(10)
    public var pongTimeout = NovaDuration.seconds(5)
    public var eventBufferLimit = 1024
    /// Client messages queued on a socket before it counts as stalled (~5 s of 10 ms audio frames).
    public var outboxLimit = 512
    /// F-24 §14 item 4: how long she waits for the network before the session ends quietly.
    public var offlineWaitCap = NovaDuration.seconds(600)
    public init() {}
}

/// contracts/voice-agent.md §6.
public struct TruthfulnessTuning: Sendable, Hashable {
    public var holdBudgetEvents = 120
    public var correctionGraceToolMayFollow = NovaDuration.milliseconds(20_000)
    public var correctionGraceChat = NovaDuration.milliseconds(1500)
    public var emptyResponseReask = NovaDuration.seconds(6)
    public var emptyResponseGiveUp = NovaDuration.seconds(10)
    public var phantomMaxCJK = 12
    public var phantomMaxLatin = 40
    public var phantomMinTranscript = 2
    public init() {}

    /// F-18 §15 item 5 (T-046c): with web search on, the re-ask waits 12 s so it does not fire during a search;
    /// the give-up time after the re-ask stays the same. Off: today's values.
    public static func session(webSearch: Bool) -> TruthfulnessTuning {
        var t = TruthfulnessTuning()
        guard webSearch else { return t }
        let after = t.emptyResponseGiveUp - t.emptyResponseReask
        t.emptyResponseReask = .seconds(12)
        t.emptyResponseGiveUp = t.emptyResponseReask + after
        return t
    }
}

/// contracts/voice-agent.md §7, `A/voice/WaitCues.kt`.
public struct WaitCueTuning: Sendable, Hashable {
    public var visualCue = NovaDuration.seconds(3)
    public var spokenCue = NovaDuration.seconds(7)
    public var delayLine = NovaDuration.seconds(12)
    public var lostTurnWindow = NovaDuration.seconds(60)
    public init() {}
}

/// contracts/audio.md (`LowLatencyPlaybackBuffer`).
public struct PlaybackBufferTuning: Sendable, Hashable {
    public var maxIncreases = 5
    public var shrinkAfterTicks = 10
    public init() {}
}

/// F-07 §17 item 4: her TTS voice (千问, 试听): connect, per-clause deadline, warm-up, requests in flight.
public struct SpeechTuning: Sendable, Hashable {
    public var connectTimeout = NovaDuration.seconds(5)
    public var clauseDeadlineBase = NovaDuration.milliseconds(4000)
    public var clauseDeadlinePerChar = NovaDuration.milliseconds(400)
    public var warmUpInterval = NovaDuration.seconds(15)
    public var maxInFlight = 2
    public init() {}

    public func clauseDeadline(characters: Int) -> NovaDuration {
        clauseDeadlineBase + clauseDeadlinePerChar * Int64(characters)
    }
}

/// contracts/voice-agent.md §5, `A/voice/SpeechArbiter.kt`.
public struct ArbiterTuning: Sendable, Hashable {
    public var guidanceTail = NovaDuration.milliseconds(500)
    public var uplinkMaxClosed = NovaDuration.seconds(20)
    public var driverMidUtteranceKeepOpen = NovaDuration.seconds(8)
    public var navigatingPermittedWindow = NovaDuration.seconds(10)
    public var workloadHoldRadiusMeters = 150
    public var workloadHoldMax = NovaDuration.seconds(8)
    public var workloadDistanceJumpMeters = 20
    public init() {}
}

/// contracts/navigation.md, features/guidance-voice.md.
public struct GuidanceRelayTuning: Sendable, Hashable {
    public var deadline = NovaDuration.milliseconds(1200)
    public var cooldown = NovaDuration.seconds(60)
    public var consecutiveDeadlineFallbacksForCooldown = 2
    public var fidelityStrikeLimit = 2
    public var bracketPerChar = NovaDuration.milliseconds(300)
    public var bracketMin = NovaDuration.milliseconds(1500)
    public var echoWindow = NovaDuration.seconds(10)
    public init() {}
}

/// contracts/navigation.md.
public struct NavigationTuning: Sendable, Hashable {
    public var choiceExpiry = NovaDuration.milliseconds(120_000)
    public var maxChoiceIndex = 10
    public var localPickDuplicateWindow = NovaDuration.milliseconds(5000)
    public var requestWait = NovaDuration.milliseconds(10_000)
    public var optionsWait = NovaDuration.milliseconds(8000)
    public var destinationMaxLength = 120
    public var choiceNameMaxLength = 40
    public init() {}
}

/// contracts/api-contracts.md (Amap Web), features/destination-search.md.
public struct AmapWebTuning: Sendable, Hashable {
    public var aroundRadiusMeters = 50_000
    public var maxResults = 5
    public var corridorHalfWidthMeters = 500
    public var corridorSimplifyMeters = 50
    public var corridorMaxVertices = 64
    /// `offset` (results per page) on `/v3/place/polygon`.
    public var corridorPageSize = 25
    public var liveInfoTimeout = NovaDuration.milliseconds(4000)
    public var weatherTTL = NovaDuration.minutes(10)
    public var adcodeTTL = NovaDuration.minutes(30)
    public var locationFresh = NovaDuration.seconds(30)
    public var locationProvisional = NovaDuration.minutes(10)
    public var locationMaxAccuracyMeters = 2000
    public init() {}
}

/// features/map-logic.md §1 (F-16b): the 我的位置 marker and the map camera. Freshness and accuracy limits
/// are `AmapWebTuning`'s, not repeated here.
public struct MapPositionTuning: Sendable, Hashable {
    /// 5 km/h: below it the course is noise and the marker stays a dot.
    public var headingMinSpeedMetersPerSecond = 5.0 / 3.6
    public var accuracyCircleMinMeters = 30.0
    public var followMinMoveMeters = 10.0
    public var followMinInterval = NovaDuration.seconds(1)
    /// In-car convention: back to the car after this long without a touch.
    public var autoRecenterAfter = NovaDuration.seconds(15)
    public var followSpanMeters = 1500.0
    public var reevaluateEvery = NovaDuration.seconds(5)
    public var simulatedHeadingMinStepMeters = 1.0
    public init() {}
}

/// features/navigation-modes.md §2.2 / §4 (F-15a): 真实导航 progress on the Amap Web route from GPS fixes.
public struct RouteProgressTuning: Sendable, Hashable {
    /// A fix farther than this from the route counts towards off-route.
    public var offRouteMeters = 50.0
    /// Off-route is confirmed after this many counted fixes spanning at least `offRouteSpan`.
    public var offRouteFixes = 3
    public var offRouteSpan = NovaDuration.seconds(5)
    /// A coarser fix moves the marker but is not counted for off-route.
    public var countedAccuracyMeters = 50.0
    public var arrivalMeters = 30.0
    /// No fix for this long: progress holds (signal lost).
    public var signalLostAfter = NovaDuration.seconds(10)
    /// No fix for this long: 「定位信号弱，导航暂停更新。」 once.
    public var signalWeakSentenceAfter = NovaDuration.seconds(30)
    /// At most one recalculation per this interval.
    public var rerouteMinInterval = NovaDuration.seconds(15)
    public init() {}
}

/// Defaults read by adapters that take a plain value rather than a tuning struct.
public enum TuningDefaults {
    /// F-16a §4: how long `latestFix()` waits for a fresh fix after start or permission.
    public static let firstFixWait = NovaDuration.seconds(3)
}

/// features/ambiguity-context.md.
public struct DriverContextTuning: Sendable, Hashable {
    public var referentWindow = NovaDuration.seconds(180)
    public init() {}
}

/// contracts/navigation.md (Overspeed).
public struct OverspeedTuning: Sendable, Hashable {
    public var minGap = NovaDuration.milliseconds(10_000)
    public init() {}
}

/// features/wake-word.md §8 (`BoundedRetry`).
public struct WakeRetryTuning: Sendable, Hashable {
    public var base = NovaDuration.milliseconds(1500)
    public var max = NovaDuration.seconds(30)
    public var attempts = 6
    public var reconcileInterval = NovaDuration.milliseconds(1500)
    public init() {}
}

/// F-09b §16 (T-031z): the screen state's timings and the media audibility floor.
public struct ScreenTuning: Sendable, Hashable {
    /// Item 4: key changes within this window go as one `屏幕` line.
    public var screenSettle = NovaDuration.milliseconds(300)
    /// Item 6: how long a tool waits for the key it changes.
    public var screenConfirm = NovaDuration.milliseconds(1500)
    /// Item 3: how long the media tap may take to hear sound.
    public var mediaCheck = NovaDuration.milliseconds(800)
    /// Item 3: the RMS (float samples, 0–1) above which the media lane counts as heard.
    public var mediaAudibleRms: Double = 0.003
    public init() {}
}

/// F-09b §14E (T-031t): stage E's timings and limits.
public struct OfferTuning: Sendable, Hashable {
    /// Item 1: how long an `offer_choices` offer stays open (seconds).
    public var offerOpenSeconds: Int64 = 120
    /// Item 3: the route ahead searched for service areas, and the speed its minutes are counted at.
    public var restStopAheadMeters = 150_000.0
    public var restStopHighwayKmh = 90.0
    /// Item 3: the nearby search radius off the highway, and how many places come back.
    public var restStopRadiusMeters = 3000
    public var restStopNearbyCount = 3
    /// Item 2: places asked for drive times at most (closest by straight line within reach), and the straight-line
    /// speed that bounds what can be in reach.
    public var suggestQueries = 12
    public var suggestStraightKmh = 90.0
    public var suggestMax = 5
    public init() {}
}
