/// Error code returned to the model in an `ok=false` tool result. A closed enum: new codes are added
/// here, and no code can be built from runtime text, so diagnostics carrying one cannot leak text (I-8).
public enum ToolErrorCode: String, Sendable, Hashable, CaseIterable, CustomStringConvertible {
    // F-09 dispatch and guards
    case validationError = "_validation_error"
    case unsupportedBodyPart = "UNSUPPORTED_BODY_PART"
    case ambiguousReferent = "AMBIGUOUS_REFERENT"
    case nearbyQuestionWhileNavigating = "NEARBY_QUESTION_WHILE_NAVIGATING"
    case vagueExitWhileNavigating = "VAGUE_EXIT_WHILE_NAVIGATING"
    /// M1 stub for tools without an iOS executor yet (name PROPOSED, ios-architecture §8).
    case notAvailableOnIOSYet = "NOT_AVAILABLE_ON_IOS_YET"

    // F-11 vehicle results (`A/vehicle/*ToolHandler.kt`)
    case vehicleUnsupported = "VEHICLE_UNSUPPORTED"
    case vehicleUnavailable = "VEHICLE_UNAVAILABLE"
    case vehiclePermissionDenied = "VEHICLE_PERMISSION_DENIED"
    case vehicleExecutionFailed = "VEHICLE_EXECUTION_FAILED"
    case missingAction = "MISSING_ACTION"
    /// F-12 §14 item 11 (T-031b): `VehicleActionPolicy` refused the action before the port.
    case vehicleBlocked = "VEHICLE_BLOCKED"
    /// F-09b §4 item 2 (T-031j): no kept change set, or it is older than 5 minutes.
    case nothingToUndo = "NOTHING_TO_UNDO"
    /// F-15b §5 (T-040i): the trip list tools.
    case noTripList = "NO_TRIP_LIST"
    case tripTooLong = "TRIP_TOO_LONG"
    case tripTooShort = "TRIP_TOO_SHORT"
    case notFound = "NOT_FOUND"
    /// F-15b §13 item 1 (T-040j): a screen edit while the phone is moving.
    case notWhileMoving = "NOT_WHILE_MOVING"
    /// F-15b §16 (T-040l): the saved plans.
    case planNotFound = "PLAN_NOT_FOUND"
    /// F-15b §5.3 (owner 2026-11-16): no trip route while guidance runs; the running guidance goes on.
    case tripWhileNavigating = "TRIP_WHILE_NAVIGATING"
    case plansFull = "PLANS_FULL"
    /// F-15b §26–§29 (T-040n): ordering by driving time and one stop at a time.
    case routeTimesUnavailable = "ROUTE_TIMES_UNAVAILABLE"
    case noStart = "NO_START"
    case planChanged = "PLAN_CHANGED"
    case dayDone = "DAY_DONE"
    /// F-15b §49 item 7 (T-040u): `revise_trip_list` with no plan to revise.
    case noRevision = "NO_REVISION"
    /// F-15b §51 item 2 (T-040y): a trip command while the trip cards are hidden.
    case tripHidden = "TRIP_HIDDEN"
    /// F-15b §52 item 5 (T-040zb): `set_trip_plan` wrote a plan that breaks the plan's rules; the problems are facts.
    case planCheck = "PLAN_CHECK"
    /// F-15b §62 item 7 (T-040zo): the planner model failed (HTTP error, 30 s timeout, or not JSON twice in a round);
    /// nothing saved, the cards unchanged, no other planner.
    case plannerFailed = "PLANNER_FAILED"
    /// F-18 §39 item 6 (T-046zb): every events search failed, or the extraction failed.
    case eventsFailed = "EVENTS_FAILED"
    /// F-15b §74 item 12 (T-040zza): an event the driver chose by id is closed on every trip day; nothing planned.
    case eventClosed = "EVENT_CLOSED"
    /// F-15b §76 item 3 (T-040zzc): the planner's last round still had another day count; nothing saved.
    case daysChanged = "DAYS_CHANGED"
    /// F-15b §56 item 4 (T-040zi): the same refused `set_trip_plan` call again in one driver request; not run.
    case repeatedFailure = "REPEATED_FAILURE"
    /// F-15b §57 item 3 (T-040zj): `trip_next` toward the stop already guided to; no new route.
    case alreadyNavigating = "ALREADY_NAVIGATING"
    /// F-15b §52 item 13 (T-040ze): clearing the whole trip waits for the driver's yes on a later turn.
    case confirmClear = "CONFIRM_CLEAR"
    /// F-15b §51 item 8 (T-040z): `navigate_to near=place` geocoded outside the model's `near_country`; no search.
    case countryMismatch = "COUNTRY_MISMATCH"

    // F-15 / F-16 navigation
    case noCandidates = "NO_CANDIDATES"
    /// F-16 §14 item 5 (T-042c): an unsure, far or no-fit candidate needs the driver's yes on a later turn.
    case confirmFirst = "CONFIRM_FIRST"
    /// F-16 §14 item 6 (T-042c): the driver said no to this name and its next candidate.
    case destinationRejected = "DESTINATION_REJECTED"
    case homeNotSet = "HOME_NOT_SET"
    case workNotSet = "WORK_NOT_SET"
    case amapWebKeyMissing = "AMAP_WEB_KEY_MISSING"
    case optionsStale = "OPTIONS_STALE"
    case optionsNotReady = "OPTIONS_NOT_READY"
    case noOptionsOnScreen = "NO_OPTIONS_ON_SCREEN"
    case routeCalculationFailed = "ROUTE_CALCULATION_FAILED"
    case startFailed = "START_FAILED"

    // F-18 live info, F-19 phone
    case notNavigating = "NOT_NAVIGATING"
    case noTelephony = "NO_TELEPHONY"

    // Ported from Android (evidence batch 1, commit 9c53929): validation (`*Domain.validate`),
    // dispatcher (`UNKNOWN_TOOL`, `ARGUMENTS_TOO_LARGE`), guards and every `ToolFailureAdvice` key.
    case invalidFields = "INVALID_FIELDS"
    case invalidFieldType = "INVALID_FIELD_TYPE"
    case invalidFieldValue = "INVALID_FIELD_VALUE"
    case blankDestination = "BLANK_DESTINATION"
    case destinationTooLong = "DESTINATION_TOO_LONG"
    case invalidIndex = "INVALID_INDEX"
    case preferenceNotAllowed = "PREFERENCE_NOT_ALLOWED"
    case invalidName = "INVALID_NAME"
    case appNotAllowed = "APP_NOT_ALLOWED"
    case actionNotAllowed = "ACTION_NOT_ALLOWED"
    case missingValue = "MISSING_VALUE"
    case invalidValue = "INVALID_VALUE"
    case blankQuestion = "BLANK_QUESTION"
    case questionTooLong = "QUESTION_TOO_LONG"
    case modeNotAllowed = "MODE_NOT_ALLOWED"
    case styleNotAllowed = "STYLE_NOT_ALLOWED"
    case argumentsTooLarge = "ARGUMENTS_TOO_LARGE"
    case malformedJson = "MALFORMED_JSON"
    case unknownTool = "UNKNOWN_TOOL"
    case mediaLibraryUnsupported = "MEDIA_LIBRARY_UNSUPPORTED"
    case duplicateInTurn = "DUPLICATE_IN_TURN"
    case speechOutputNotRequested = "SPEECH_OUTPUT_NOT_REQUESTED"
    /// Withdrawn by F-05a §6 (T-016e): defined, never returned; 结束导航 ends at once.
    case confirmRequired = "CONFIRM_REQUIRED"
    /// PROPOSED (F-15a §2.5): a route pick in the same driver turn as the route list (the driver did not choose).
    case navigationNotRequested = "NAVIGATION_NOT_REQUESTED"
    case noMatch = "NO_MATCH"
    case ambiguous = "AMBIGUOUS"
    case outOfRange = "OUT_OF_RANGE"
    case confirmCandidate = "CONFIRM_CANDIDATE"
    case distanceUnknown = "DISTANCE_UNKNOWN"
    case preferenceNotForDestinations = "PREFERENCE_NOT_FOR_DESTINATIONS"
    case preferenceNotForRoutes = "PREFERENCE_NOT_FOR_ROUTES"
    case noOptions = "NO_OPTIONS"
    case noRecentMosquito = "NO_RECENT_MOSQUITO"
    case callNotConfirmed = "CALL_NOT_CONFIRMED"
    case confirmationStale = "CONFIRMATION_STALE"
    case contactNotFound = "CONTACT_NOT_FOUND"
    case contactsPermissionDenied = "CONTACTS_PERMISSION_DENIED"
    case callFailed = "CALL_FAILED"
    case notPlaying = "NOT_PLAYING"
    case noMusicApp = "NO_MUSIC_APP"
    case handoffRejected = "HANDOFF_REJECTED"
    case musicStillPlaying = "MUSIC_STILL_PLAYING"
    case musicHandoffUnavailable = "MUSIC_HANDOFF_UNAVAILABLE"
    /// F-13 §14 item 8 (T-032b): the iTunes search had no network, an HTTP error, a timeout or bad JSON.
    case musicSearchFailed = "MUSIC_SEARCH_FAILED"
    /// F-13 §14 item 8: no playable preview was left after the pick.
    case musicNotFound = "MUSIC_NOT_FOUND"
    case noLocation = "NO_LOCATION"
    /// F-16a: location permission denied or restricted.
    case locationPermissionDenied = "LOCATION_PERMISSION_DENIED"
    case noDestination = "NO_DESTINATION"
    /// PROPOSED: `save_place` read the slot back and it does not hold the found place.
    case placeNotSaved = "PLACE_NOT_SAVED"
    /// F-09b §16 item 8 (T-031za): `show_place` did not get the place card on screen.
    case placeNotShown = "PLACE_NOT_SHOWN"
    /// F-09b §14E item 1 (T-031t): an offer is open; `navigate_to` and `plan_trip` run only through the pick.
    case offerOpen = "OFFER_OPEN"
    /// F-09b §14E item 4 (T-031t): `plan_trip` with no place named or picked; nothing planned.
    case destinationMissing = "DESTINATION_MISSING"
    /// F-09b §18 item 4 (T-031zc): 高德 had no single exact name+city match; no card, `found` goes back to her.
    case placeUnsure = "PLACE_UNSURE"
    /// F-09b §16 item 6 (T-031z): the tool acted, but the panel it closes is still on screen after `screenConfirm`.
    case stillOnScreen = "STILL_ON_SCREEN"
    /// F-09b §16 item 6 (T-031z): the saved media volume is 0, so nothing would be heard.
    case mediaVolumeZero = "MEDIA_VOLUME_ZERO"
    /// F-09b §16 item 3 (T-031z): the player started but no sound was measured on the media lane.
    case musicNotHeard = "MUSIC_NOT_HEARD"
    /// PROPOSED: `open_app` read the screen back and it is not the asked one.
    case appNotOpened = "APP_NOT_OPENED"
    case liveInfoUnavailable = "LIVE_INFO_UNAVAILABLE"
    case liveInfoQuota = "LIVE_INFO_QUOTA"
    case noResults = "NO_RESULTS"
    case invalidKind = "INVALID_KIND"
    case invalidArgument = "INVALID_ARGUMENT"
    case notADriverTurn = "NOT_A_DRIVER_TURN"
    // F-20a camera questions
    case cameraPermissionDenied = "CAMERA_PERMISSION_DENIED"
    case cameraUnavailable = "CAMERA_UNAVAILABLE"
    case notConfigured = "NOT_CONFIGURED"
    case authFailed = "AUTH_FAILED"
    case visionFailed = "VISION_FAILED"
    /// F-20a §14 item 4: every vision service was busy, slow or unreachable.
    case visionBusy = "VISION_BUSY"
    /// A newer camera question replaced this one; its answer is dropped, never spoken.
    case superseded = "SUPERSEDED"

    public var description: String { rawValue }
}

/// Result of one tool call. Every failure is `ok=false` with a code; nothing is thrown into the
/// session (ios-architecture §12).
public struct ToolResult: Sendable, Hashable {
    public let ok: Bool
    public let code: ToolErrorCode?
    /// Read-back payload sent to the model; also the source of the spoken announcement (I-14).
    public let data: [String: JSONValue]
    /// `ToolFailureAdvice` sentence the model should say on failure.
    public let advice: String?

    public init(ok: Bool, code: ToolErrorCode?, data: [String: JSONValue], advice: String?) {
        self.ok = ok
        self.code = code
        self.data = data
        self.advice = advice
    }

    public static func success(_ data: [String: JSONValue] = [:]) -> ToolResult {
        ToolResult(ok: true, code: nil, data: data, advice: nil)
    }

    public static func failure(_ code: ToolErrorCode, advice: String? = nil,
                               data: [String: JSONValue] = [:]) -> ToolResult {
        ToolResult(ok: false, code: code, data: data, advice: advice)
    }
}

/// Session-level codes shown in banners, not sent as tool results.
public enum SessionErrorCode: String, Sendable, Hashable {
    case geminiConsentMissing = "GEMINI_CONSENT_MISSING"
    /// No Gemini key stored (name PROPOSED; Android shows the settings card instead).
    case geminiKeyMissing = "GEMINI_KEY_MISSING"
    case audioCaptureFailed = "AUDIO_CAPTURE_FAILED"
}
