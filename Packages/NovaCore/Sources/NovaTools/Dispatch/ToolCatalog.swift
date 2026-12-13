import Foundation
import NovaKit
import NovaPorts

/// One declared tool. `repeatSensitive`: an identical second call in one driver turn is dropped
/// (`RealtimeToolCatalog.ToolSpec`, `ToolCallGuards.repeatedInTurn`).
public struct ToolSpec: Sendable, Hashable {
    public let domain: String
    public let repeatSensitive: Bool
    public let declaration: ToolDeclaration
    public var name: String { declaration.name }
}

/// The product tool catalog (`A/tools/ToolRegistry.kt` + `*Domain.kt`) with each domain's argument rules.
public enum ToolCatalog {
    /// `RealtimeToolCatalog.MAX_ARGUMENT_BYTES`.
    public static let maxArgumentBytes = 4096
    public static let maxChoiceIndex = 10
    public static let choicePreferences: Set<String> = ["fastest", "shortest", "recommended", "no_toll", "fewest_lights", "nearest"]
    public static let liveInfoKinds = ["weather", "route_traffic", "along_route", "place_details", "current_location", "current_time"]
    public static let climateActions = ["power_on", "power_off", "set_temperature", "adjust_temperature", "set_fan",
                                        "adjust_fan", "get_state"]
    public static let windowActions = ["open", "close", "set", "adjust", "get_state"]
    public static let windows = ["all", "front", "rear", "driver", "passenger", "front_left", "front_right",
                                 "rear_left", "rear_right"]
    public static let seatActions = ["adjust_height", "set_height", "get_state"]
    public static let seats = ["driver", "passenger"]
    public static let speakingStyles = ["default", "sweet", "tsundere", "gentle", "lively"]

    /// All tools in Android domain order without `run_scenario` (F-09b §3 item 1, T-031c: the model decides comfort),
    /// then the iOS-only `set_volume` (F-13a) and `get_vehicle_state` (F-12 §14 item 9). iOS descriptions where the
    /// iOS flow differs (`iosDescriptions`); the climate and window texts are the model-chosen ones (F-12 §14 item 8,
    /// §18 item 1).
    public static let specs: [ToolSpec] = generatedSpecs.compactMap { spec in
        if spec.name == "run_scenario" { return nil }
        let live = spec.name == "query_live_info"
        let schema = live ? forecastArguments(longerDays(spec.declaration.parametersJSONSchema))
            : spec.name == "navigate_to" ? navigateNearArguments(spec.declaration.parametersJSONSchema)
            : spec.name == "exit_navigation_mode" ? exitPanelArguments
            : spec.declaration.parametersJSONSchema
        return reference(ToolSpec(domain: spec.domain, repeatSensitive: spec.repeatSensitive,
                                  declaration: ToolDeclaration(name: spec.name, description: "", parametersJSONSchema: schema)))
    } + [volumeSpec, vehicleStateSpec, undoSpec] + tripSpecs + [showPlaceSpec, showOnMapSpec] + offerSpecs

    // MARK: navigate_to near (F-15b §51 item 8, T-040z; replaces §36 item 2d's abroad/city)

    public static let nearValues = ["here", "place", "trip", "route"]
    public static let maxNearName = 40
    /// The Android schema plus the required `near` and the optional `near_name` and `near_country` (ISO 3166 alpha-2).
    static func navigateNearArguments(_ schema: JSONValue) -> JSONValue {
        guard case .object(var root) = schema, case .object(var props)? = root["properties"],
              props["destination"] != nil else { preconditionFailure("navigate_to schema changed") }
        props["near"] = ["type": "string", "enum": .array(nearValues.map { .string($0) })]
        props["near_name"] = ["type": "string", "minLength": 1, "maxLength": .int(Int64(maxNearName))]
        props["near_country"] = ["type": "string", "minLength": 2, "maxLength": 2]
        root["properties"] = .object(props)
        root["required"] = ["destination", "near"]
        return .object(root)
    }

    // MARK: Volume (F-13a §4, T-032g)

    public static let volumeTargets = VolumeTarget.allCases.map(\.rawValue)
    public static let volumeActions = ["up", "down", "set", "mute", "max"]
    /// §4 items 1, 3, 7: the app's two volumes; the description says which target (the validator checks only the
    /// fields). Not repeat-sensitive: two 「再大一点」 are two steps. Not a comfort tool (F-09a §3 item 2).
    public static let volumeSpec = reference(ToolSpec(domain: "media", repeatSensitive: false, declaration: ToolDeclaration(
        name: "set_volume",
        description: "",
        parametersJSONSchema: [
            "type": "object",
            "properties": [
                "target": ["type": "string", "enum": .array(volumeTargets.map { .string($0) })],
                "action": ["type": "string", "enum": .array(volumeActions.map { .string($0) })],
                "value": ["type": "integer", "minimum": .int(0), "maximum": .int(Int64(VolumeLevels.maximum))],
            ],
            "required": ["target", "action"],
            "additionalProperties": false,
        ])))

    /// F-18 §23 item 2: `query_live_info.day` reaches 大后天, with search on and off; §28 item 1 adds `now`.
    public static let weatherDays = ["now", "today", "tomorrow", "day_after", "day_after_next"]
    public static let weatherParts = ["morning", "afternoon", "evening"]
    static func longerDays(_ schema: JSONValue) -> JSONValue {
        guard case .object(var root) = schema, case .object(var props)? = root["properties"],
              case .object(var day)? = props["day"] else { preconditionFailure("query_live_info schema changed") }
        day["enum"] = .array(weatherDays.map { .string($0) })
        day["description"] = ""
        props["day"] = .object(day)
        props["part"] = ["type": "string", "enum": .array(weatherParts.map { .string($0) }), "description": ""]
        root["properties"] = .object(props)
        return .object(root)
    }

    public static let maxWhereLength = 40
    static func forecastArguments(_ schema: JSONValue) -> JSONValue {
        guard case .object(var root) = schema, case .object(var props)? = root["properties"],
              case .object(var place)? = props["where"] else { preconditionFailure("query_live_info schema changed") }
        place["maxLength"] = .int(Int64(maxWhereLength))
        place["description"] = ""
        props["where"] = .object(place)
        props["date"] = ["type": "string", "description": ""]
        props["country"] = ["type": "string", "description": ""]
        root["properties"] = .object(props)
        return .object(root)
    }


    /// The Chinese reference set with search off (`declarations(webSearch: false)`).
    public static var declarations: [ToolDeclaration] { declarations(webSearch: false) }
    private static let byName: [String: ToolSpec] = Dictionary(uniqueKeysWithValues: (specs + [webSearchSpec, showPlacesSpec, findEventsSpec]).map { ($0.name, $0) })

    /// A declared tool, or `web_search` / `show_places` (declared only with search on; F-16 §15 item 2).
    public static func spec(_ name: String) -> ToolSpec? { byName[name] }

    // MARK: Model-chosen comfort (F-12 §14 items 7-9, F-09b §3)

    /// F-12 §14 item 9: read-only vehicle state for the model's own judgement. F-09b §5 item 3: stays declared; no rule
    /// says when to call it (the state arrives by note).
    public static let vehicleStateSpec = reference(ToolSpec(domain: "comfort", repeatSensitive: false, declaration: ToolDeclaration(
        name: "get_vehicle_state",
        description: "",
        parametersJSONSchema: ["type": "object", "properties": .object([:]), "additionalProperties": false])))




    // MARK: Trip list (F-15b §5, T-040i)

    public static let maxTripStops = 16
    public static let maxTripName = 40
    public static let tripPaces = ["relaxed", "normal", "packed"]
    /// §62 item 12: the line the app says itself (guidance voice, with its subtitle) when `plan_trip` is dispatched.
    /// F-27 §6 (T-096c): spoken.json `spoken.handoff.tripNew`, `spoken.handoff.tripChange`, in the run's pack.
    public static func planTripHandoffLine(_ call: ToolCall, pack: LanguagePack) -> String {
        let change = call.arguments["change"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return change.isEmpty ? pack.spoken.handoffTripNew : pack.spoken.handoffTripChange
    }
    /// §62 item 1: `change`, the driver's words for a change, as said.
    public static let maxTripChange = 120
    /// §61 item 3: `asked`, the driver's request in his terms.
    public static let tripAsked: JSONValue = [
        "type": "object",
        "properties": [
            "text": ["type": "string", "minLength": 1, "maxLength": 120],
            "must": ["type": "array", "maxItems": 10, "items": ["type": "string", "minLength": 1, "maxLength": .int(Int64(maxTripName))]],
            // F-15b §76 item 4 (T-040zzc): 0 = not said (a change keeps the plan's count).
            "days": ["type": "integer", "minimum": 0, "maximum": 5],
            "city": ["type": "string", "maxLength": 20],
            "notes": ["type": "array", "maxItems": 10, "items": ["type": "string", "minLength": 1, "maxLength": 60]],
            // F-15b §64 item 1 (T-040zq): the first day's date and where to sleep.
            "start": ["type": "string", "minLength": 10, "maxLength": 10],
            "stay_city": ["type": "string", "maxLength": 20],
            // F-15b §74 item 2 (T-040zza): the ids of `find_events` items the driver chose, and his date words.
            "events": ["type": "array", "maxItems": 5, "items": ["type": "string", "minLength": 1, "maxLength": 8]],
            "when": ["type": "string", "minLength": 1, "maxLength": 30],
        ],
        "required": ["text", "when", "days", "events", "city"],
    ]
    public static let tripRoles = ["start", "sight", "hotel", "end", "rental_pickup", "rental_return"]
    public static let maxTripStopID = 12
    /// §52 item 3 with F-15b §56 item 1 (T-040zi): a stop of `set_trip_plan`. A stop may carry any field a trip result
    /// shows (`placed`, `picked_by` too, ignored); other keys are ignored, so the schema does not refuse them.
    public static let tripPlanStop: JSONValue = [
        "type": "object",
        "properties": [
            "id": ["type": "string", "minLength": 1, "maxLength": .int(Int64(maxTripStopID))],
            "name": ["type": "string", "minLength": 1, "maxLength": .int(Int64(maxTripName))],
            "role": ["type": "string", "enum": .array(tripRoles.map { .string($0) })],
            "minutes": ["type": "integer", "minimum": 0, "maximum": .int(Int64(maxTripMinutes))],
            "importance": ["type": "integer", "minimum": 1, "maximum": 3],
            // F-15b §55 item 7 (T-040zh): `{role: hotel, near}`.
            "near": ["type": "string", "minLength": 1, "maxLength": .int(Int64(maxTripName))],
        ],
    ]
    /// §56 item 2: `minutes` is a whole number from 0 to this.
    public static let maxTripMinutes = 720
    /// §56 item 2: a plan has 1 to this many days.
    public static let maxTripDays = 5
    /// §56 item 1: the stop fields `set_trip_plan` reads; any other key of a stop is ignored and listed (`ignored_fields`).
    public static let tripStopFields: Set<String> = ["id", "name", "role", "minutes", "importance", "placed", "picked_by", "near"]
    /// §56 item 1: the plan fields; any other key is ignored and listed.
    public static let tripPlanFields: Set<String> = ["days", "pace", "optimise", "city", "asked"]
    // §56 item 3: the `next` of an `INVALID_FIELDS` refusal is the run's pack's `result.tripPlanCheckNext`.

    /// F-15b §56 items 1–3 (T-040zi): what keeps a `set_trip_plan` call from running, one line per problem with the
    /// day, the stop's place in it and the field; empty when it may run. Only item 2's checks: an `id` stop's `name`,
    /// `placed`, `picked_by` and `near` are ignored (never checked), so is `near` beside a `name`; `importance` and
    /// `optimise` are read when valid and otherwise ignored; unknown keys are ignored.
    /// F-27 §6 (T-096c): the lines in `pack` (`result.tripProblem.*`).
    public static func tripPlanProblems(_ a: [String: JSONValue], pack: LanguagePack = .zh) -> [String] {
        let w = pack.result
        func text(_ v: JSONValue, max: Int) -> Bool {
            guard let s = v.stringValue else { return false }
            return !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && s.utf16.count <= max
        }
        guard case .array(let days)? = a["days"], (1...maxTripDays).contains(days.count) else {
            return [w.tripProblemDays(max: String(maxTripDays))]
        }
        var lines: [String] = []
        var stopCount = 0
        var keepsID = false
        for (d, day) in days.enumerated() {
            guard case .array(let stops) = day else {
                lines.append(w.tripProblemDayNotList(day: String(d + 1)))
                continue
            }
            if stops.count > maxTripStops + 4 { lines.append(w.tripProblemDayTooMany(day: String(d + 1), max: String(maxTripStops + 4))) }
            for (i, stop) in stops.enumerated() {
                stopCount += 1
                let at = w.tripProblemAt(day: String(d + 1), stop: String(i + 1))
                guard case .object(let o) = stop else {
                    lines.append(at + w.tripProblemNeedsField)
                    continue
                }
                if let r = o["role"], !(r.stringValue.map(tripRoles.contains) ?? false) {
                    lines.append(at + w.tripProblemRole(roles: tripRoles.joined(separator: w.tripProblemListSeparator)))
                }
                if let m = o["minutes"], !(m.intValue.map { (0...Int64(maxTripMinutes)).contains($0) } ?? false) {
                    lines.append(at + w.tripProblemMinutes(max: String(maxTripMinutes)))
                }
                if let id = o["id"] {
                    keepsID = true
                    if !text(id, max: maxTripStopID) { lines.append(at + w.tripProblemStopId(max: String(maxTripStopID))) }
                } else if let name = o["name"] {
                    if !text(name, max: maxTripName) { lines.append(at + w.tripProblemName(max: String(maxTripName))) }
                } else if let near = o["near"] {
                    if o["role"]?.stringValue != "hotel" {
                        lines.append(at + w.tripProblemNearHotelOnly)
                    } else if !text(near, max: maxTripName) {
                        lines.append(at + w.tripProblemNear(max: String(maxTripName)))
                    }
                } else {
                    lines.append(at + w.tripProblemNeedsField)
                }
            }
        }
        // §55 item 2: a new plan (stops, none kept by id) needs its city; a kept plan keeps its own.
        if stopCount > 0, !keepsID, !(a["city"].map { text($0, max: Int.max) } ?? false) { lines.append(w.tripProblemCityMissing) }
        // §61 item 3 (T-040zn): `asked`, when sent, is an object with a non-empty `text`.
        if let asked = a["asked"] {
            let t = asked["text"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if t.isEmpty || t.utf16.count > 120 { lines.append(w.tripProblemAsked) }
        }
        if let pace = a["pace"], !(pace.stringValue.map(tripPaces.contains) ?? false) {
            lines.append(w.tripProblemPace(paces: tripPaces.joined(separator: w.tripProblemListSeparator)))
        }
        return lines
    }

    /// §56 item 1: the keys `set_trip_plan` ignores (unknown plan keys and unknown stop keys), each once, sorted.
    public static func tripIgnoredFields(_ a: [String: JSONValue]) -> [String] {
        var keys = Set(a.keys).subtracting(tripPlanFields)
        if case .array(let days)? = a["days"] {
            for case .array(let stops) in days {
                for case .object(let o) in stops { keys.formUnion(Set(o.keys).subtracting(tripStopFields)) }
            }
        }
        return keys.sorted()
    }
    /// F-15b §72 item 2 (T-040zy): `show` first.
    public static let tripPlanActions = ["show", "save", "open", "list", "delete", "rename"]
    public static let tripDay: JSONValue = ["type": "integer", "minimum": 1, "maximum": 5]

    public static let tripSpecs: [ToolSpec] = [
        // F-15b §62 item 1 (T-040zo, replaces `set_trip_plan`): the driver's request handed to the planner model.
        ToolSpec(domain: "navigation", repeatSensitive: false, declaration: ToolDeclaration(
            name: "plan_trip", description: "",
            parametersJSONSchema: [
                "type": "object",
                "properties": [
                    "asked": tripAsked,
                    "change": ["type": "string", "minLength": 1, "maxLength": .int(Int64(maxTripChange))],
                ],
                "additionalProperties": false,
            ])),
        ToolSpec(domain: "navigation", repeatSensitive: true, declaration: ToolDeclaration(
            name: "trip_next", description: "",
            parametersJSONSchema: [
                "type": "object",
                "properties": [
                    "day": tripDay,
                    "stop": ["type": "string", "minLength": 1, "maxLength": .int(Int64(maxTripName))],
                ],
                "additionalProperties": false,
            ])),
        // F-15b §61 item 2 (T-040zn): the counting assistant; read-only, numbers only.
        ToolSpec(domain: "navigation", repeatSensitive: false, declaration: ToolDeclaration(
            name: "check_trip_plan", description: "",
            parametersJSONSchema: [
                "type": "object",
                "properties": [
                    "days": ["type": "array", "minItems": 1, "maxItems": 5,
                             "items": ["type": "array", "maxItems": .int(Int64(maxTripStops + 4)), "items": tripPlanStop]],
                ],
            ])),
        ToolSpec(domain: "navigation", repeatSensitive: true, declaration: ToolDeclaration(
            name: "trip_plans", description: "",
            parametersJSONSchema: [
                "type": "object",
                "properties": [
                    "action": ["type": "string", "enum": .array(tripPlanActions.map { .string($0) })],
                    "name": ["type": "string", "minLength": 1, "maxLength": 20],
                    "new_name": ["type": "string", "minLength": 1, "maxLength": 20],
                ],
                "required": ["action"],
                "additionalProperties": false,
            ])),
    ].map(reference)

    public static let showPlaceSpec = reference(ToolSpec(domain: "navigation", repeatSensitive: false, declaration: ToolDeclaration(
        name: "show_place", description: "",
        parametersJSONSchema: [
            "type": "object",
            "properties": [
                "name": ["type": "string", "minLength": 1, "maxLength": .int(Int64(maxTripName))],
                "city": ["type": "string", "maxLength": .int(Int64(maxShowPlaceCity))],
            ],
            "required": ["name", "city"],
            "additionalProperties": false,
        ])))
    public static let showOnMapSpec = reference(ToolSpec(domain: "navigation", repeatSensitive: false, declaration: ToolDeclaration(
        name: "show_on_map", description: "",
        parametersJSONSchema: [
            "type": "object",
            "properties": [
                "name": ["type": "string", "minLength": 1, "maxLength": .int(Int64(maxTripName))],
                "city": ["type": "string", "maxLength": .int(Int64(maxShowPlaceCity))],
            ],
            "required": ["name", "city"],
            "additionalProperties": false,
        ])))
    // MARK: Stage E (F-09b §14E, T-031t)

    public static let offerActionTypes = ["navigate_to", "plan_trip", "none"]
    public static let restStopKinds = ["any", "coffee", "service_area"]
    public static let maxOfferOptions = 3
    public static let maxOfferLabel = 20
    public static let maxOfferReason = 60
    public static let maxOfferQuestion = 120
    public static let maxSuggestDays = 7
    public static let maxSuggestInterests = 5
    /// Item 1: `offer_choices`; items 2–3: `suggest_destinations`, `find_rest_stop`. Read-only lookups and an offer; the
    /// offer's action runs in code on the driver's pick.
    public static let offerSpecs: [ToolSpec] = [
        ToolSpec(domain: "navigation", repeatSensitive: false, declaration: ToolDeclaration(
            name: "offer_choices", description: "",
            parametersJSONSchema: [
                "type": "object",
                "properties": [
                    "question": ["type": "string", "minLength": 1, "maxLength": .int(Int64(maxOfferQuestion))],
                    "options": [
                        "type": "array", "minItems": 1, "maxItems": .int(Int64(maxOfferOptions)),
                        "items": [
                            "type": "object",
                            "properties": [
                                "label": ["type": "string", "minLength": 1, "maxLength": .int(Int64(maxOfferLabel))],
                                "reason": ["type": "string", "maxLength": .int(Int64(maxOfferReason))],
                                "action": [
                                    "type": "object",
                                    "properties": [
                                        "type": ["type": "string", "enum": .array(offerActionTypes.map { .string($0) })],
                                        "place_id": ["type": "string", "minLength": 1, "maxLength": 12],
                                        "place": ["type": "string", "minLength": 1, "maxLength": .int(Int64(maxTripName))],
                                        "days": ["type": "integer", "minimum": 1, "maximum": .int(Int64(maxSuggestDays))],
                                    ],
                                    "required": ["type"],
                                ],
                            ],
                            "required": ["label", "action"],
                        ],
                    ],
                ],
                "required": ["question", "options"],
                "additionalProperties": false,
            ])),
        ToolSpec(domain: "navigation", repeatSensitive: false, declaration: ToolDeclaration(
            name: "suggest_destinations", description: "",
            parametersJSONSchema: [
                "type": "object",
                "properties": [
                    "days": ["type": "integer", "minimum": 1, "maximum": .int(Int64(maxSuggestDays))],
                    "max_drive_hours": ["type": "number", "minimum": 0.5, "maximum": 12],
                    "interests": ["type": "array", "maxItems": .int(Int64(maxSuggestInterests)),
                                  "items": ["type": "string", "minLength": 1, "maxLength": 20]],
                ],
                "required": ["days"],
                "additionalProperties": false,
            ])),
        ToolSpec(domain: "navigation", repeatSensitive: false, declaration: ToolDeclaration(
            name: "find_rest_stop", description: "",
            parametersJSONSchema: [
                "type": "object",
                "properties": ["kind": ["type": "string", "enum": .array(restStopKinds.map { .string($0) })]],
                "required": ["kind"],
                "additionalProperties": false,
            ])),
    ].map(reference)

    /// F-09b §18 item 1 (T-031zc): the city she believes the place is in; empty only for a place near the car.
    public static let maxShowPlaceCity = 20

    /// F-16 §15 item 2 (T-042d): the places a `web_search` answer named, listed on screen with what each is; no route.
    public static let maxExplorePlaces = 5
    public static let maxExploreAbout = 40
    public static let showPlacesSpec = reference(ToolSpec(domain: "navigation", repeatSensitive: false, declaration: ToolDeclaration(
        name: "show_places", description: "",
        parametersJSONSchema: [
            "type": "object",
            "properties": [
                "places": [
                    "type": "array", "minItems": 1, "maxItems": .int(Int64(maxExplorePlaces)),
                    "items": [
                        "type": "object",
                        "properties": [
                            "name": ["type": "string", "minLength": 1, "maxLength": .int(Int64(maxTripName))],
                            "about": ["type": "string", "maxLength": .int(Int64(maxExploreAbout))],
                        ],
                        "required": ["name"],
                        "additionalProperties": false,
                    ],
                ],
            ],
            "required": ["places"],
            "additionalProperties": false,
        ])))

    /// F-09b §4 item 1 (T-031j): undo the last comfort change set.
    public static let undoSpec = reference(ToolSpec(domain: "comfort", repeatSensitive: false, declaration: ToolDeclaration(
        name: "undo_last_change",
        description: "",
        parametersJSONSchema: ["type": "object", "properties": .object([:]), "additionalProperties": false])))

    // MARK: Web search (F-18 §16, T-046d)

    /// F-18 §16 item 3: one general information tool; only declared with 「联网搜索（实验）」 on. §26 item 8: no forecasts.
    public static let webSearchSpec = reference(ToolSpec(domain: "live_info", repeatSensitive: true, declaration: ToolDeclaration(
        name: "web_search",
        description: "",
        parametersJSONSchema: [
            "type": "object",
            "properties": ["query": ["type": "string", "minLength": .int(1), "maxLength": .int(200)]],
            "required": ["query"],
            "additionalProperties": false,
        ])))

    public static let findEventsSpec = reference(ToolSpec(domain: "live_info", repeatSensitive: true, declaration: ToolDeclaration(
        name: "find_events",
        description: "",
        parametersJSONSchema: [
            "type": "object",
            "properties": [
                "cities": ["type": "array", "items": ["type": "string", "minLength": .int(1), "maxLength": .int(20)],
                           "minItems": .int(1), "maxItems": .int(3)],
                "from": ["type": "string", "minLength": .int(10), "maxLength": .int(10)],
                "to": ["type": "string", "minLength": .int(10), "maxLength": .int(10)],
                "kinds": ["type": "string", "maxLength": .int(60)],
                // F-18 §43 item 2 (T-046zf): the event the driver named.
                "name": ["type": "string", "maxLength": .int(30)],
            ],
            "required": ["cities", "from", "to"],
            "additionalProperties": false,
        ])))


    /// F-15b §22 item 4 (T-040m): 「把页面关掉」 also calls it and hides the trip cards; a checked replace of the
    /// Android text.
    /// F-09b §17 item 4 (T-031zb): a named panel closes that panel; without `panel` the top one closes.
    public static let exitPanels = ["navigation", "destinationList", "tripScreen", "tripDetail", "tripPlans", "camera", "musicCard", "mapPin"]
    static let exitPanelArguments: JSONValue = [
        "type": "object",
        "properties": ["panel": ["type": "string", "enum": .array(exitPanels.map { .string($0) })]],
        "additionalProperties": false,
    ]

    /// F-27 §6 (T-096b): what a session sends, in the pack's language. The catalog above is the structure (names,
    /// schemas, rules) with empty texts; every tool description and schema field description comes from the pack's
    /// `tools.json` (`tool.<tool>.description`, `tool.<tool>.<field>Field`). With search on, `query_live_info` reads
    /// `descriptionSearch` (F-18 §16 item 9, §23 item 1) and `web_search`, `show_places`, `find_events` are added.
    public static func declarations(webSearch: Bool, pack: LanguagePack) -> [ToolDeclaration] {
        let added = webSearch ? [webSearchSpec, showPlacesSpec, findEventsSpec].map(\.declaration) : []
        return (specs.map(\.declaration) + added).map { localized($0, webSearch: webSearch, texts: pack.tool) }
    }

    /// The Chinese reference set (the pack every older test and eval was written against); a session passes its pack.
    public static func declarations(webSearch: Bool) -> [ToolDeclaration] { declarations(webSearch: webSearch, pack: .zh) }

    /// The catalog's own specs carry the Chinese reference texts (the zh pack, search off) so dispatch, validation and
    /// the older tests read one catalog; what a session sends is `declarations(webSearch:pack:)`.
    static func reference(_ spec: ToolSpec) -> ToolSpec {
        ToolSpec(domain: spec.domain, repeatSensitive: spec.repeatSensitive,
                 // T-096i: the dispatch/validation catalog (names, schemas); never sent: a session sends declarations(webSearch:pack:).
                 declaration: localized(spec.declaration, webSearch: false, texts: LanguagePack.zh.tool))
    }

    /// One declaration with its description and each schema field description from the pack.
    static func localized(_ d: ToolDeclaration, webSearch: Bool, texts t: LanguagePack.ToolTexts) -> ToolDeclaration {
        guard let text = description(d.name, webSearch: webSearch, t) else { preconditionFailure("tools.json has no \(d.name)") }
        var schema = d.parametersJSONSchema
        if case .object(var root) = schema, case .object(var props)? = root["properties"] {
            for (key, value) in props {
                guard case .object(var field) = value, field["description"] != nil else { continue }
                guard let f = fieldDescription(d.name, key, t) else { preconditionFailure("tools.json has no \(d.name).\(key)") }
                field["description"] = .string(f)
                props[key] = .object(field)
            }
            root["properties"] = .object(props)
            schema = .object(root)
        }
        return ToolDeclaration(name: d.name, description: text, parametersJSONSchema: schema)
    }

    static func description(_ name: String, webSearch: Bool, _ t: LanguagePack.ToolTexts) -> String? {
        switch name {
        case "check_trip_plan": t.checkTripPlanDescription
        case "choose_navigation_option": t.chooseNavigationOptionDescription
        case "control_climate": t.controlClimateDescription
        case "control_music": t.controlMusicDescription
        case "control_seat": t.controlSeatDescription
        case "control_window": t.controlWindowDescription
        case "describe_camera_view": t.describeCameraViewDescription
        case "end_conversation": t.endConversationDescription
        case "exit_navigation_mode": t.exitNavigationModeDescription
        case "find_events": t.findEventsDescription
        case "find_rest_stop": t.findRestStopDescription
        case "get_vehicle_state": t.getVehicleStateDescription
        case "navigate_to": t.navigateToDescription
        case "offer_choices": t.offerChoicesDescription
        case "open_app": t.openAppDescription
        case "place_call": t.placeCallDescription
        case "plan_trip": t.planTripDescription
        case "play_music": t.playMusicDescription
        case "query_live_info": webSearch ? t.queryLiveInfoDescriptionSearch : t.queryLiveInfoDescription
        case "save_place": t.savePlaceDescription
        case "set_speaking_style": t.setSpeakingStyleDescription
        case "set_speech_output": t.setSpeechOutputDescription
        case "set_volume": t.setVolumeDescription
        case "show_on_map": t.showOnMapDescription
        case "show_place": t.showPlaceDescription
        case "show_places": t.showPlacesDescription
        case "suggest_destinations": t.suggestDestinationsDescription
        case "trip_next": t.tripNextDescription
        case "trip_plans": t.tripPlansDescription
        case "undo_last_change": t.undoLastChangeDescription
        case "web_search": t.webSearchDescription
        default: nil
        }
    }

    static func fieldDescription(_ tool: String, _ field: String, _ t: LanguagePack.ToolTexts) -> String? {
        switch (tool, field) {
        case ("control_climate", "value"): t.controlClimateValueField
        case ("control_music", "action"): t.controlMusicActionField
        case ("control_seat", "value"): t.controlSeatValueField
        case ("control_window", "value"): t.controlWindowValueField
        case ("place_call", "confirmed"): t.placeCallConfirmedField
        case ("play_music", "album_or_work"): t.playMusicAlbumOrWorkField
        case ("play_music", "artist"): t.playMusicArtistField
        case ("play_music", "exclude_title"): t.playMusicExcludeTitleField
        case ("play_music", "mood"): t.playMusicMoodField
        case ("play_music", "query"): t.playMusicQueryField
        case ("play_music", "title"): t.playMusicTitleField
        case ("query_live_info", "country"): t.queryLiveInfoCountryField
        case ("query_live_info", "date"): t.queryLiveInfoDateField
        case ("query_live_info", "day"): t.queryLiveInfoDayField
        case ("query_live_info", "part"): t.queryLiveInfoPartField
        case ("query_live_info", "target"): t.queryLiveInfoTargetField
        case ("query_live_info", "time_zone"): t.queryLiveInfoTimeZoneField
        case ("query_live_info", "where"): t.queryLiveInfoWhereField
        default: nil
        }
    }

    /// Rule-violation code, `UNKNOWN_TOOL`, `ARGUMENTS_TOO_LARGE`, or nil when the call may proceed.
    public static func validate(_ call: ToolCall) -> ToolErrorCode? {
        guard spec(call.name) != nil else { return .unknownTool }
        guard case .object(let args) = call.arguments else { return .malformedJson }
        let bytes = (try? JSONValue.canonicalEncoder().encode(call.arguments).count) ?? Int.max
        if bytes > maxArgumentBytes { return .argumentsTooLarge }
        return validate(call.name, args)
    }

    // Port of each `*Domain.validate`. Lengths are UTF-16 units, as Kotlin `String.length` counts. `args.opt(k) is String/Number` checks become JSONValue cases.
    static func validate(_ name: String, _ a: [String: JSONValue]) -> ToolErrorCode? {
        let keys = Set(a.keys)
        func str(_ k: String) -> String? { a[k]?.stringValue }
        func isString(_ k: String) -> Bool { str(k) != nil }
        func num(_ k: String) -> Double? {
            switch a[k] {
            case .int(let v): Double(v)
            case .double(let v): v
            default: nil
            }
        }
        func isNumber(_ k: String) -> Bool { num(k) != nil }
        let trimmed: (String) -> String = { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        /// F-15b §15 item 2: a day is an integer 1–5.
        func isDay(_ v: JSONValue?) -> Bool {
            switch v {
            case .int(let d): (1...5).contains(d)
            case .double(let d): d.truncatingRemainder(dividingBy: 1) == 0 && (1...5).contains(d)
            default: false
            }
        }

        switch name {
        case "navigate_to":
            // F-15b §51 item 8 (T-040z): `near` required (here|place|trip|route); near_name 1–40; near_country two
            // letters. Whether `place` has its name, and `trip`/`route` their state, is the controller's check.
            if !keys.contains("destination")
                || !keys.isSubset(of: ["destination", "near", "near_name", "near_country"]) { return .invalidFields }
            guard let d = str("destination") else { return .invalidFieldType }
            if trimmed(d).isEmpty { return .blankDestination }
            if trimmed(d).utf16.count > 120 { return .destinationTooLong }
            guard let near = str("near"), nearValues.contains(near) else { return .invalidFields }
            if keys.contains("near_name") {
                guard let n = str("near_name"), !trimmed(n).isEmpty, n.utf16.count <= maxNearName else { return .invalidFields }
            }
            if keys.contains("near_country") {
                guard let c = str("near_country").map(trimmed), c.count == 2,
                      c.allSatisfy({ $0.isASCII && $0.isLetter }) else { return .invalidFields }
            }
        case "choose_navigation_option":
            if keys.count != 1 || !keys.isSubset(of: ["index", "preference", "name"]) { return .invalidFields }
            if keys.contains("index") {
                let index: Int? = switch a["index"] {
                case .int(let v): Int(v)
                case .double(let v) where v.truncatingRemainder(dividingBy: 1) == 0: Int(exactly: v)
                case .string(let s): Int(trimmed(s))
                default: nil
                }
                if index == nil || !(1...maxChoiceIndex).contains(index!) { return .invalidIndex }
            } else if keys.contains("preference") {
                if !(str("preference").map(choicePreferences.contains) ?? false) { return .preferenceNotAllowed }
            } else {
                guard let n = str("name"), !trimmed(n).isEmpty, n.utf16.count <= 40 else { return .invalidName }
            }
        case "set_trip_plan":
            // F-15b §56 items 1–2 (T-040zi, replaces §52 item 3's stop forms and §55 item 7's "exactly one of id, name
            // and near"): only the item 2 checks refuse; the lines go back as `problems` (`ToolDispatcher.refusal`).
            if !tripPlanProblems(a).isEmpty { return .invalidFields }
        case "plan_trip":
            // F-15b §62 item 1 (T-040zo): a new plan (`asked`) or a change (`change`, with `asked` when it is replaced).
            guard keys.isSubset(of: ["asked", "change"]), !keys.isEmpty else { return .invalidFields }
            if let asked = a["asked"] {
                let t = asked["text"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if t.isEmpty || t.utf16.count > 120 { return .invalidFields }
            }
            if keys.contains("change") {
                guard let c = str("change"), !trimmed(c).isEmpty, c.utf16.count <= maxTripChange else { return .invalidFields }
            }
        case "check_trip_plan":
            // §61 item 2: no arguments, or a draft `days` in `set_trip_plan`'s shape (the same stop checks).
            guard keys.isSubset(of: ["days"]) else { return .invalidFields }
            if keys.contains("days"), !tripPlanProblems(["days": a["days"]!, "asked": ["text": "draft"], "city": "draft"]).isEmpty {
                return .invalidFields
            }
        case "trip_next":
            // §29 item 1: optional day 1–5 and stop (a name in the plan or its number in the day).
            guard keys.isSubset(of: ["day", "stop"]) else { return .invalidFields }
            if keys.contains("day"), !isDay(a["day"]) { return .invalidFields }
            if keys.contains("stop") {
                guard let n = str("stop"), !trimmed(n).isEmpty, n.utf16.count <= maxTripName else { return .invalidFields }
            }
        case "trip_plans":
            // F-15b §16 item 5: the fields each action needs, 1–20 characters.
            guard let action = str("action"), tripPlanActions.contains(action) else { return .invalidFields }
            // F-15b §72 item 1 (T-040zy): `show` takes no fields; a `name` is ignored (whatever its length or type).
            if action == "show" { return keys.subtracting(["name"]) == ["action"] ? nil : .invalidFields }
            for k in ["name", "new_name"] where keys.contains(k) {
                guard let v = str(k), !trimmed(v).isEmpty, v.utf16.count <= 20 else { return .invalidFields }
            }
            let need: Set<String> = switch action {
            case "list": ["action"]
            case "rename": ["action", "name", "new_name"]
            default: ["action", "name"]
            }
            if keys != need { return .invalidFields }
        case "exit_navigation_mode":
            // F-09b §17 item 4: an optional named panel.
            if !keys.isSubset(of: ["panel"]) { return .invalidFields }
            if keys.contains("panel") {
                guard let panel = str("panel") else { return .invalidFieldType }
                if !exitPanels.contains(panel) { return .invalidFieldValue }
            }
        case "end_conversation", "get_vehicle_state", "undo_last_change":
            if !keys.isEmpty { return .invalidFields }
        case "open_app":
            if keys != ["app"] { return .invalidFields }
            guard let app = str("app") else { return .invalidFieldType }
            if !["maps", "settings"].contains(app) { return .appNotAllowed }
        case "control_music":
            if keys != ["action"] { return .invalidFields }
            guard let action = str("action") else { return .invalidFieldType }
            if !["play", "stop"].contains(action) { return .actionNotAllowed }
        case "play_music":
            let fields: Set<String> = ["title", "artist", "album_or_work", "mood", "query", "exclude_title"]
            let describing = ["title", "artist", "album_or_work", "query", "mood"]
            if keys.isEmpty || !keys.isSubset(of: fields) { return .invalidFields }
            if keys.contains(where: { !isString($0) }) { return .invalidFieldType }
            if keys.contains(where: { str($0)!.utf16.count > 80 }) { return .invalidFieldValue }
            if !describing.contains(where: { !(str($0).map(trimmed) ?? "").isEmpty }) { return .missingValue }
        case "control_climate":
            if !keys.contains("action") || !keys.isSubset(of: ["action", "value"]) { return .invalidFields }
            guard let action = str("action") else { return .invalidFieldType }
            if !climateActions.contains(action) { return .actionNotAllowed }
            if keys.contains("value") && !isNumber("value") { return .invalidFieldType }
            if ["set_temperature", "set_fan"].contains(action) && !keys.contains("value") { return .missingValue }
        case "control_window":
            if !keys.contains("action") || !keys.isSubset(of: ["action", "window", "value"]) { return .invalidFields }
            guard let action = str("action") else { return .invalidFieldType }
            if !windowActions.contains(action) { return .actionNotAllowed }
            if keys.contains("window") && !isString("window") { return .invalidFieldType }
            if keys.contains("window") && !windows.contains(str("window")!) { return .invalidFieldValue }
            if keys.contains("value") && !isNumber("value") { return .invalidFieldType }
            if action == "set" && !keys.contains("value") { return .missingValue }
            if action == "adjust" && keys.contains("value") && num("value") == 0 { return .invalidValue }
        case "control_seat":
            if !keys.contains("action") || !keys.isSubset(of: ["action", "seat", "value"]) { return .invalidFields }
            guard let action = str("action") else { return .invalidFieldType }
            if !seatActions.contains(action) { return .actionNotAllowed }
            if keys.contains("seat") && !isString("seat") { return .invalidFieldType }
            if keys.contains("seat") && !seats.contains(str("seat")!) { return .invalidFieldValue }
            if keys.contains("value") && !isNumber("value") { return .invalidFieldType }
            if ["set_height", "adjust_height"].contains(action) && !keys.contains("value") { return .missingValue }
            // Android: optDouble("value") == 0.0 (a missing value is NaN, already MISSING_VALUE above).
            if action == "adjust_height" && num("value") == 0 { return .invalidValue }
        case "describe_camera_view":
            if !keys.contains("question") || !keys.isSubset(of: ["question", "camera"]) { return .invalidFields }
            guard let q = str("question") else { return .invalidFieldType }
            if keys.contains("camera") && str("camera").flatMap(CameraLens.init(rawValue:)) == nil {
                return .invalidFieldValue
            }
            if trimmed(q).isEmpty { return .blankQuestion }
            if q.utf16.count > 200 { return .questionTooLong }
        case "place_call":
            return nil  // PhoneDomain: no rules beyond the schema; the handler checks its own arguments.
        case "query_live_info":
            if !keys.contains("kind") || !keys.isSubset(of: ["kind", "where", "day", "date", "country", "part", "category", "target", "time_zone"]) {
                return .invalidFields
            }
            if keys.contains(where: { !isString($0) }) { return .invalidFieldType }
            if !liveInfoKinds.contains(str("kind")!) { return .invalidKind }
            // F-18 §25 item 2: IANA names can be longer than 20 (America/Argentina/ComodRivadavia); CurrentTime checks them.
            // F-18 §26 item 1: `where` up to 40; the day, date and country rules are LiveInfoExecutor's (with advice).
            if keys.contains(where: { !["time_zone", "where"].contains($0) && str($0)!.utf16.count > 20 }) { return .invalidArgument }
            if keys.contains("where") && str("where")!.utf16.count > maxWhereLength { return .invalidArgument }
        case "find_events":
            // F-18 §35 item 1: the shape here; the date and city rules are FindEventsExecutor's (refused by field name).
            if !keys.isSuperset(of: ["cities", "from", "to"]) || !keys.isSubset(of: ["cities", "from", "to", "kinds", "name"]) { return .invalidFields }
            guard case .array? = a["cities"], isString("from"), isString("to"), !keys.contains("kinds") || isString("kinds"),
                  !keys.contains("name") || isString("name") else {
                return .invalidFieldType
            }
        case "web_search":
            if keys != ["query"] { return .invalidFields }
            guard let q = str("query") else { return .invalidFieldType }
            if trimmed(q).isEmpty { return .blankQuestion }
            if q.utf16.count > 200 { return .questionTooLong }
        case "set_speech_output":
            if keys != ["mode"] { return .invalidFields }
            guard let mode = str("mode") else { return .invalidFieldType }
            if !["silent", "spoken"].contains(mode) { return .modeNotAllowed }
        case "set_volume":
            // F-13a §4 item 4.
            if !keys.isSuperset(of: ["target", "action"]) || !keys.isSubset(of: ["target", "action", "value"]) {
                return .invalidFields
            }
            guard let target = str("target"), let action = str("action") else { return .invalidFieldType }
            if !volumeTargets.contains(target) { return .invalidFieldValue }
            if !volumeActions.contains(action) { return .actionNotAllowed }
            if keys.contains("value") {
                guard let v = num("value") else { return .invalidFieldType }
                if v.truncatingRemainder(dividingBy: 1) != 0 || !(0...Double(VolumeLevels.maximum)).contains(v) {
                    return .invalidFieldValue
                }
            }
            if action == "set" && !keys.contains("value") { return .missingValue }
        case "show_place", "show_on_map":
            // F-09b §18 item 1 (T-031zc): a name, 1–40 characters, and a city (empty: near the car).
            guard keys.contains("name"), keys.isSubset(of: ["name", "city"]) else { return .invalidFields }
            guard let n = str("name") else { return .invalidFieldType }
            if trimmed(n).isEmpty || n.utf16.count > maxTripName { return .invalidFieldValue }
            if a["city"] != nil {
                guard let c = str("city") else { return .invalidFieldType }
                if c.utf16.count > maxShowPlaceCity { return .invalidFieldValue }
            }
        case "show_places":
            // F-16 §15 item 2: 1–5 places, each a name 1–40 characters and an optional about up to 40.
            guard keys == ["places"] else { return .invalidFields }
            guard case .array(let items)? = a["places"] else { return .invalidFieldType }
            if items.isEmpty || items.count > maxExplorePlaces { return .invalidFieldValue }
            for item in items {
                guard case .object(let o) = item else { return .invalidFieldType }
                if !Set(o.keys).isSubset(of: ["name", "about"]) { return .invalidFields }
                guard let n = o["name"]?.stringValue else { return .invalidFieldType }
                if trimmed(n).isEmpty || n.utf16.count > maxTripName { return .invalidFieldValue }
                if let about = o["about"] {
                    guard let t = about.stringValue else { return .invalidFieldType }
                    if t.utf16.count > maxExploreAbout { return .invalidFieldValue }
                }
            }
        case "offer_choices":
            // F-09b §14E item 1 (T-031t): a question and 1–3 options, each with a label and an action of its type.
            guard keys == ["question", "options"] else { return .invalidFields }
            guard let q = str("question"), case .array(let items)? = a["options"] else { return .invalidFieldType }
            if trimmed(q).isEmpty || q.utf16.count > maxOfferQuestion { return .invalidFieldValue }
            if items.isEmpty || items.count > maxOfferOptions { return .invalidFieldValue }
            for item in items {
                guard case .object(let o) = item else { return .invalidFieldType }
                guard o["label"] != nil, o["action"] != nil, Set(o.keys).isSubset(of: ["label", "reason", "action"]) else {
                    return .invalidFields
                }
                guard let label = o["label"]?.stringValue, case .object(let act)? = o["action"] else { return .invalidFieldType }
                if trimmed(label).isEmpty || label.utf16.count > maxOfferLabel { return .invalidFieldValue }
                if let r = o["reason"] {
                    guard let reason = r.stringValue else { return .invalidFieldType }
                    if reason.utf16.count > maxOfferReason { return .invalidFieldValue }
                }
                guard let type = act["type"]?.stringValue, offerActionTypes.contains(type) else { return .invalidFieldValue }
                switch type {
                case "navigate_to":
                    guard let id = act["place_id"]?.stringValue, !trimmed(id).isEmpty else { return .invalidFields }
                case "plan_trip":
                    guard let place = act["place"]?.stringValue, !trimmed(place).isEmpty,
                          place.utf16.count <= maxTripName else { return .invalidFields }
                    // Review fix: a picked plan needs its day count (the planner would otherwise ask again).
                    guard let d = act["days"] else { return .invalidFields }
                    guard let n = d.intValue, (1...Int64(maxSuggestDays)).contains(n) else { return .invalidFieldValue }
                default: break
                }
            }
        case "suggest_destinations":
            // Item 2: days 1–7; max_drive_hours 0.5–12; up to 5 interests.
            guard keys.contains("days"), keys.isSubset(of: ["days", "max_drive_hours", "interests"]) else { return .invalidFields }
            guard let d = num("days") else { return .invalidFieldType }
            if d.truncatingRemainder(dividingBy: 1) != 0 || !(1...Double(maxSuggestDays)).contains(d) { return .invalidFieldValue }
            if keys.contains("max_drive_hours") {
                guard let h = num("max_drive_hours") else { return .invalidFieldType }
                if !(0.5...12).contains(h) { return .invalidFieldValue }
            }
            if let i = a["interests"] {
                guard case .array(let list) = i, list.allSatisfy({ $0.stringValue != nil }) else { return .invalidFieldType }
                if list.count > maxSuggestInterests { return .invalidFieldValue }
            }
        case "find_rest_stop":
            // Item 3.
            guard keys == ["kind"] else { return .invalidFields }
            guard let k = str("kind") else { return .invalidFieldType }
            if !restStopKinds.contains(k) { return .invalidFieldValue }
        case "set_speaking_style":
            if keys != ["style"] { return .invalidFields }
            guard let style = str("style") else { return .invalidFieldType }
            if !speakingStyles.contains(style) { return .styleNotAllowed }
        default:
            return nil
        }
        return nil
    }
}

/// `A/ToolFailureAdvice.kt`: the one place that says what she may and must not do after a refusal.
/// F-09b §13 item 6 (T-031o): each entry is `may`/`must_not` values, `facts` come from the caller and `next` is built
/// by `ToolReply`; no entry is a sentence for her. The Android text (`generatedTable`) is left as it is and is
/// overridden here entry by entry (`iosTable` holds every one of its codes).
public enum ToolFailureAdvice {
    /// The `next` of a refusal with `code` (the rules only), or nil for a code with no entry.
    public static func forCode(_ code: ToolErrorCode) -> String? {
        if let rules = iosTable[code] { return rules.reply(code, facts: [:]).next }
        return generatedTable[code]
    }

    /// F-09b §13 item 6: the refusal as `facts` (from the caller), `may`, `must_not` and the built `next`.
    public static func reply(_ code: ToolErrorCode, facts: [String: JSONValue] = [:],
                             extra: [String: JSONValue] = [:]) -> ToolResult {
        guard let rules = iosTable[code] else { return .failure(code, advice: generatedTable[code], data: facts) }
        return rules.reply(code, facts: facts, extra: extra).result
    }

    /// What she may and must not do (F-09b §13 item 1). `ok` is false for a refusal.
    public struct Rules: Sendable, Hashable {
        public let may: [ReplyMay]
        public let mustNot: [ReplyMustNot]
        public init(_ may: [ReplyMay] = [], _ mustNot: [ReplyMustNot]) {
            self.may = may
            self.mustNot = mustNot
        }

        public func reply(_ code: ToolErrorCode, facts: [String: JSONValue], extra: [String: JSONValue] = [:]) -> ToolReply {
            ToolReply.failure(code, facts: facts, may: may, mustNot: mustNot, extra: extra)
        }
    }

    private static let notDone: [ReplyMustNot] = [.claimStarted, .claimDone]

    /// Every code of the Android table and the iOS-only codes (I-2), as rules.
    static let iosTable: [ToolErrorCode: Rules] = [
        // Android table (`ToolFailureAdvice+Generated.swift`), overridden.
        .noMatch: Rules([.askPick], [.claimStarted, .invent]),
        .ambiguous: Rules([.askPick], [.claimStarted, .invent]),
        .outOfRange: Rules([.askPick], [.claimStarted, .invent]),
        .placeNotShown: Rules([.tryLater], notDone),
        .placeUnsure: Rules([], [.claimDone]),
        .stillOnScreen: Rules([.tryLater], notDone),
        .mediaVolumeZero: Rules([.nameSetting], notDone),
        .musicNotHeard: Rules([.tryLater], notDone),
        .noOptionsOnScreen: Rules([.askDestination], notDone),
        .optionsNotReady: Rules([.waitBriefly], notDone),
        .optionsStale: Rules([.restateOptions, .askPick], notDone),
        .confirmCandidate: Rules([.askCandidate], notDone),
        .distanceUnknown: Rules([.askPick], [.claimStarted, .invent]),
        .preferenceNotForDestinations: Rules([.askPick], [.claimStarted, .invent]),
        .preferenceNotForRoutes: Rules([.askPick], [.claimStarted, .invent]),
        .noOptions: Rules([], notDone + [.invent]),
        .ambiguousReferent: Rules([.askWhichOption], notDone + [.callTools]),
        .noRecentMosquito: Rules([.useCloseWindow], notDone),
        .duplicateInTurn: Rules([.answerFromLast], [.claimRepeated]),
        .noTelephony: Rules([], notDone),
        .callNotConfirmed: Rules([.askCall], notDone),
        .confirmationStale: Rules([.askCall], notDone),
        .contactNotFound: Rules([.askFullName], notDone + [.invent]),
        .contactsPermissionDenied: Rules([.nameSetting], notDone + [.sayContactMissing]),
        .callFailed: Rules([.tryLater], notDone),
        .nearbyQuestionWhileNavigating: Rules([.useAlongRoute], notDone),
        .vagueExitWhileNavigating: Rules([.sayGuidanceContinues], [.claimEnded, .askEnd]),
        .speechOutputNotRequested: Rules([.answerTurn], [.mentionQuiet]),
        .unsupportedBodyPart: Rules([], notDone),
        .mediaLibraryUnsupported: Rules([.usePlayMusic], notDone + [.claimPlaying]),
        .notPlaying: Rules([.tryLater], notDone + [.claimPlaying]),
        .noMusicApp: Rules([], notDone + [.claimPlaying]),
        .handoffRejected: Rules([.tryLater], notDone + [.claimPlaying]),
        .musicStillPlaying: Rules([], [.claimDone]),
        .musicHandoffUnavailable: Rules([], notDone + [.claimPlaying]),
        .amapWebKeyMissing: Rules([.nameSetting], [.invent]),
        .noLocation: Rules([.askPlace], [.guessLocation, .invent]),
        .locationPermissionDenied: Rules([.nameSetting], [.guessLocation, .invent]),
        .noDestination: Rules([.askDestination], [.invent]),
        .notNavigating: Rules([.useNavigateNearby], [.invent]),
        .liveInfoUnavailable: Rules([.tryLater], [.invent]),
        .liveInfoQuota: Rules([], [.invent]),
        .noResults: Rules([.similarPlace], [.invent]),
        .invalidKind: Rules([], [.invent]),
        .invalidArgument: Rules([.askWhat], [.invent]),
        .notADriverTurn: Rules([], [.speak]),
        .homeNotSet: Rules([.askAddress], notDone + [.invent]),
        .workNotSet: Rules([.askAddress], notDone + [.invent]),
        // iOS-only codes.
        // F-13 §14 item 8 (T-032b).
        .musicSearchFailed: Rules([.tryLater], notDone + [.claimPlaying]),
        .musicNotFound: Rules([.retryWithTitle], notDone + [.claimPlaying]),
        .notAvailableOnIOSYet: Rules([], notDone),
        .cameraPermissionDenied: Rules([.nameSetting], notDone + [.describeView]),
        .cameraUnavailable: Rules([.tryLater], notDone + [.describeView]),
        .navigationNotRequested: Rules([.askRoute], notDone),
        .confirmRequired: Rules([], [.claimEnded]),
        .vehicleBlocked: Rules([.sayDetail], notDone),
        // F-09b §4 item 1 (T-031j).
        .nothingToUndo: Rules([], [.claimDone]),
        // F-15b §5 (T-040i).
        .noTripList: Rules([], [.claimDone]),
        .tripTooLong: Rules([], [.claimDone, .invent]),
        .tripTooShort: Rules([.offerDirect], notDone),
        .notFound: Rules([], [.claimDone, .invent]),
        // F-15b §13 item 1 (T-040j).
        .notWhileMoving: Rules([.useVoice], [.claimDone]),
        // F-15b §16 (T-040l).
        .planNotFound: Rules([], [.claimDone, .invent]),
        .tripWhileNavigating: Rules([.sayEndFirst], notDone),
        .plansFull: Rules([.offerDelete], [.claimDone, .invent]),
        // F-15b §26–§29 (T-040n).
        .routeTimesUnavailable: Rules([.tryLater], [.claimDone]),
        .noStart: Rules([.askStart], [.claimDone]),
        .planChanged: Rules([], [.claimDone]),
        .dayDone: Rules([.askNextDay], [.claimStarted, .invent]),
        // F-15b §49 item 7 (T-040u).
        .noRevision: Rules([.offerMake], [.claimDone]),
        // F-15b §52 items 5 and 13 (T-040zb, T-040ze).
        .planCheck: Rules([], [.claimDone]),
        // F-15b §56 item 4 (T-040zi).
        .repeatedFailure: Rules([], [.claimDone]),
        // F-15b §57 item 3 (T-040zj).
        .alreadyNavigating: Rules([], [.claimStarted]),
        .confirmClear: Rules([.askConfirm], [.claimDone]),
        .styleNotAllowed: Rules([.nameStyles], [.claimDone]),
        // F-09b §14E (T-031t).
        .offerOpen: Rules([.waitForPick], notDone),
        .destinationMissing: Rules([.suggestDestinations, .offerChoices], notDone),
    ]

    /// `place_call` found one contact: she asks first; nothing is dialled.
    public static let confirmCallNext = Rules([.askCall], notDone).reply(.callNotConfirmed, facts: [:]).next
    /// More than one contact matches: she asks which; nothing is dialled.
    public static let chooseContactNext = Rules([.askPick], notDone + [.invent]).reply(.ambiguous, facts: [:]).next
    /// A temperature or fan change with the climate off: switch it on first, then say it.
    public static let climateOffNext = Rules([.powerOnClimate], [.claimDone]).reply(.vehicleUnavailable, facts: [:]).next
}
