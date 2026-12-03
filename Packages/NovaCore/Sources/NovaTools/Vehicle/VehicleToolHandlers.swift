import NovaKit
import NovaPorts

/// A vehicle tool result plus the on-screen chip (`Outcome` / `BodyToolOutcome`). The chip exists only
/// on success; the announcement and payload come from the state read back (I-14).
public struct VehicleToolOutcome: Sendable, Hashable {
    public let result: ToolResult
    public let chip: String?
}

/// Shared parsing and failure vocabulary of the Android vehicle handlers.
enum VehicleArgs {
    static let failureInstruction = LanguagePack.zh.result.vehicleFailureInstruction

    /// `arguments["value"]` as Android sees it: the JSON value's string form, parsed back.
    static func double(_ value: JSONValue?) -> Double? {
        switch value {
        case .int(let v): Double(v)
        case .double(let v): v
        case .string(let s): Double(s.trimmingCharacters(in: [" "]))
        default: nil
        }
    }

    /// `toWholeNumberOrNull`: finite, integral, within Int32.
    static func whole(_ value: JSONValue?) -> Int? {
        guard let d = double(value), d.isFinite, d == d.rounded(.down),
              d <= Double(Int32.max), d >= Double(Int32.min) else { return nil }
        return Int(d)
    }

    static func failure(_ action: String, _ code: ToolErrorCode, _ detail: String) -> VehicleToolOutcome {
        VehicleToolOutcome(result: .failure(code, data: ["action": .string(action), "detail": .string(detail),
                                                         "instruction": .string(failureInstruction)]), chip: nil)
    }

    static func rejected(_ code: ToolErrorCode, _ detail: String) -> VehicleToolOutcome { failure("invalid", code, detail) }

    static func failure<S>(_ action: String, _ result: VehicleActionResult<S>, pack: LanguagePack) -> VehicleToolOutcome {
        switch result {
        case .success: preconditionFailure("success is not a failure")
        case .invalidArgument(let r): failure(action, .invalidArgument, r)
        case .unsupported(let f): failure(action, .vehicleUnsupported, f)
        case .unavailable(let r): failure(action, .vehicleUnavailable, r)
        case .permissionDenied(let r): failure(action, .vehiclePermissionDenied, r)
        case .failure(let r): failure(action, .vehicleExecutionFailed, r)
        case .blocked(let rule): blocked(action, rule, pack: pack)
        }
    }

    /// F-12 §14 item 11: a policy refusal, with the rule and the advice the driver hears.
    static func blocked(_ action: String, _ rule: String, pack: LanguagePack) -> VehicleToolOutcome {
        // F-09b §13 item 6 (T-031o): the rule and its detail are the facts.
        let facts: [String: JSONValue] = ["action": .string(action), "blocked": .string(rule),
                                          "detail": .string(VehicleActionPolicy.Rule(rawValue: rule)?.detail(pack) ?? rule)]
        return VehicleToolOutcome(result: ToolFailureAdvice.reply(.vehicleBlocked, facts: facts, extra: facts), chip: nil)
    }
}

/// `A/vehicle/ClimateToolHandler.kt`.
public struct ClimateToolHandler: Sendable {
    let port: any VehicleControlPort
    public init(port: any VehicleControlPort) { self.port = port }

    public func handle(_ args: [String: JSONValue], language: AppLanguage = .zh) async -> VehicleToolOutcome {
        guard let action = args["action"]?.stringValue else { return VehicleArgs.rejected(.missingAction, "action is required") }
        let value = args["value"]
        let result: VehicleActionResult<ClimateState>
        switch action {
        case "power_on": result = await port.setHvacPower(true)
        case "power_off": result = await port.setHvacPower(false)
        case "set_temperature":
            guard let c = VehicleArgs.double(value) else {
                return VehicleArgs.rejected(.invalidValue, "set_temperature needs a numeric value")
            }
            result = await port.setCabinTemperature(c)
        case "adjust_temperature":
            let delta = value == nil ? ClimateLimits.defaultTemperatureStepC : VehicleArgs.double(value)
            guard let delta else { return VehicleArgs.rejected(.invalidValue, "adjust_temperature value must be numeric") }
            result = await port.changeCabinTemperature(delta)
        case "set_fan":
            guard let level = VehicleArgs.whole(value) else {
                return VehicleArgs.rejected(.invalidValue, "set_fan needs a whole-number value")
            }
            result = await port.setFanLevel(level)
        case "adjust_fan":
            let delta = value == nil ? ClimateLimits.defaultFanStep : VehicleArgs.whole(value)
            guard let delta else { return VehicleArgs.rejected(.invalidValue, "adjust_fan value must be a whole number") }
            result = await port.changeFanLevel(delta)
        case "get_state": result = .success(await port.climateState(), limitReached: false)
        default: return VehicleArgs.rejected(.actionNotAllowed, "unknown action \(action)")
        }
        guard case .success(let state, let limited) = result else { return VehicleArgs.failure(action, result, pack: .of(language)) }
        let data: [String: JSONValue] = [
            "action": .string(action), "power_on": .bool(state.powerOn),
            "temperature_c": .double(state.targetTemperatureCelsius), "fan_level": .int(Int64(state.fanLevel)),
            "temperature_range_c": .string("\(ClimateLimits.minTemperatureC)-\(ClimateLimits.maxTemperatureC)"),
            "fan_range": .string("\(ClimateLimits.minFanLevel)-\(ClimateLimits.maxFanLevel)"),
            "limit_reached": .bool(limited),
        ]
        return VehicleToolOutcome(result: .success(data), chip: Self.chip(state, language: language))
    }

    public static func chip(_ s: ClimateState, language: AppLanguage = .zh) -> String {
        Phrasebook.climateChip(on: s.powerOn, temperature: formatTemperature(s.targetTemperatureCelsius), fan: s.fanLevel).text(language)
    }

    /// 24.0 → "24", 22.5 → "22.5".
    public static func formatTemperature(_ c: Double) -> String {
        c == c.rounded(.towardZero) ? String(Int64(c)) : String(c)
    }
}

/// `A/vehicle/SeatToolHandler.kt`.
public struct SeatToolHandler: Sendable {
    let port: any VehicleControlPort
    public init(port: any VehicleControlPort) { self.port = port }

    public func handle(_ args: [String: JSONValue], language: AppLanguage = .zh) async -> VehicleToolOutcome {
        guard let action = args["action"]?.stringValue else { return VehicleArgs.rejected(.missingAction, "action is required") }
        let seatArg = args["seat"]?.stringValue ?? "driver"
        guard let seat = SeatID(rawValue: seatArg) else { return VehicleArgs.rejected(.invalidValue, "unknown seat \(seatArg)") }
        var delta: Int?
        let result: VehicleActionResult<CabinState>
        switch action {
        case "set_height":
            guard let level = VehicleArgs.whole(args["value"]) else {
                return VehicleArgs.rejected(.invalidValue, "set_height needs a whole-number level")
            }
            result = await port.setSeatHeight(seat, level: level)
        case "adjust_height":
            guard let step = VehicleArgs.whole(args["value"]) else {
                return VehicleArgs.rejected(.missingValue, "adjust_height needs a signed whole-number step")
            }
            if step == 0 { return VehicleArgs.rejected(.invalidValue, "adjust_height step must not be 0") }
            delta = step
            result = await port.changeSeatHeight(seat, delta: step)
        case "get_state": result = .success(await port.cabinState(), limitReached: false)
        default: return VehicleArgs.rejected(.actionNotAllowed, "unknown action \(action)")
        }
        guard case .success(let state, let limited) = result else { return VehicleArgs.failure(action, result, pack: .of(language)) }
        let level = state.seatHeights[seat] ?? CabinLimits.seatDefault
        let data: [String: JSONValue] = [
            "action": .string(action), "seat": .string(seatArg), "seat_height": .int(Int64(level)),
            "limit_reached": .bool(limited),
            "announce": .string(ActionAnnouncement.seat(action, seat, level, limited, delta, language: language)),
            "instruction": .string(LanguagePack.of(language).result.announceInstruction),
        ]
        return VehicleToolOutcome(result: .success(data), chip: Self.chip(seat, level, language: language))
    }

    public static func chip(_ seat: SeatID, _ level: Int, language: AppLanguage = .zh) -> String {
        Phrasebook.seatChip(driver: seat == .driver, level: level).text(language)
    }
}

/// `A/vehicle/WindowToolHandler.kt`.
public struct WindowToolHandler: Sendable {
    public static let targets: [String: Set<WindowID>] = [
        "all": Set(WindowID.allCases), "front": [.frontLeft, .frontRight], "rear": [.rearLeft, .rearRight],
        "driver": [.frontLeft], "passenger": [.frontRight], "front_left": [.frontLeft], "front_right": [.frontRight],
        "rear_left": [.rearLeft], "rear_right": [.rearRight],
    ]

    let port: any VehicleControlPort
    public init(port: any VehicleControlPort) { self.port = port }

    public func handle(_ args: [String: JSONValue], language: AppLanguage = .zh) async -> VehicleToolOutcome {
        guard let action = args["action"]?.stringValue else { return VehicleArgs.rejected(.missingAction, "action is required") }
        let windowArg = args["window"]?.stringValue ?? "all"
        guard let targets = Self.targets[windowArg] else {
            return VehicleArgs.rejected(.invalidValue, "unknown window \(windowArg)")
        }
        let value = args["value"]
        var delta: Int?
        let result: VehicleActionResult<CabinState>
        switch action {
        case "open": result = await port.setWindows(targets, openPercent: CabinLimits.windowMax)
        case "close": result = await port.setWindows(targets, openPercent: CabinLimits.windowMin)
        case "set":
            guard let percent = VehicleArgs.whole(value) else {
                return VehicleArgs.rejected(.invalidValue, "set needs a whole-number percent")
            }
            result = await port.setWindows(targets, openPercent: percent)
        case "adjust":
            let step = value == nil ? CabinLimits.defaultWindowStep : VehicleArgs.whole(value)
            guard let step else { return VehicleArgs.rejected(.invalidValue, "adjust value must be a whole number") }
            if step == 0 { return VehicleArgs.rejected(.invalidValue, "adjust value must not be 0") }
            delta = step
            result = await port.changeWindows(targets, deltaPercent: step)
        case "get_state": result = .success(await port.cabinState(), limitReached: false)
        default: return VehicleArgs.rejected(.actionNotAllowed, "unknown action \(action)")
        }
        guard case .success(let state, let limited) = result else { return VehicleArgs.failure(action, result, pack: .of(language)) }
        let windows = JSONValue.object(Dictionary(uniqueKeysWithValues: WindowID.allCases.map {
            ($0.rawValue, JSONValue.int(Int64(state.windows[$0] ?? 0)))
        }))
        let data: [String: JSONValue] = [
            "action": .string(action), "window": .string(windowArg), "windows": windows,
            "limit_reached": .bool(limited),
            "announce": .string(ActionAnnouncement.window(action, targets, state, limited, delta, language: language)),
            "instruction": .string(LanguagePack.of(language).result.announceInstruction),
        ]
        return VehicleToolOutcome(result: .success(data), chip: Self.chip(state, language: language))
    }

    /// 「✓ 车窗 50%」 when all agree, 「✓ 车窗 前50% 后0%」 by row, else every window.
    public static func chip(_ state: CabinState, language: AppLanguage = .zh) -> String {
        let w = state.windows
        let fl = w[.frontLeft] ?? 0, fr = w[.frontRight] ?? 0, rl = w[.rearLeft] ?? 0, rr = w[.rearRight] ?? 0
        if Set([fl, fr, rl, rr]).count == 1 { return Phrasebook.windowsChipAll(fl).text(language) }
        if fl == fr && rl == rr { return Phrasebook.windowsChipRows(front: fl, rear: rl).text(language) }
        return Phrasebook.windowsChipEach(fl, fr, rl, rr).text(language)
    }
}

/// `A/vehicle/ActionAnnouncement.kt`: the sentence after a body action, built from the state read back.
/// F-27 §6 (T-096c): every word is the pack's (`result.window.*`, `result.seat.*`); a sentence about several windows
/// takes the `…Many` form (English plural), the same text in `zh`.
public enum ActionAnnouncement {
    static let front: Set<WindowID> = [.frontLeft, .frontRight]
    static let rear: Set<WindowID> = [.rearLeft, .rearRight]
    static let all = Set(WindowID.allCases)

    public static func windowName(_ id: WindowID, pack: LanguagePack = .zh) -> String {
        let w = pack.result
        switch id {
        case .frontLeft: return w.windowNameDriver
        case .frontRight: return w.windowNamePassenger
        case .rearLeft: return w.windowNameRearLeft
        case .rearRight: return w.windowNameRearRight
        }
    }

    static func groupName(_ targets: Set<WindowID>, pack: LanguagePack) -> String? {
        let w = pack.result
        if targets == all { return w.windowGroupAll }
        if targets == front { return w.windowGroupFront }
        if targets == rear { return w.windowGroupRear }
        return targets.count == 1 ? windowName(targets.first!, pack: pack) : nil
    }

    /// The first letter upper-cased (a sentence that starts with a name); no change to Chinese.
    static func capital(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }

    public static func window(_ action: String, _ targets: Set<WindowID>, _ state: CabinState, _ limitReached: Bool,
                              _ delta: Int? = nil, language: AppLanguage) -> String {
        window(action, targets, state, limitReached, delta, pack: .of(language))
    }

    public static func seat(_ action: String, _ seat: SeatID, _ level: Int, _ limitReached: Bool, _ delta: Int? = nil,
                            language: AppLanguage) -> String {
        self.seat(action, seat, level, limitReached, delta, pack: .of(language))
    }

    public static func window(_ action: String, _ targets: Set<WindowID>, _ state: CabinState, _ limitReached: Bool,
                              _ delta: Int? = nil, pack: LanguagePack = .zh) -> String {
        let w = pack.result
        if action == "get_state" { return windowState(state, pack: pack) }
        let values = Set(targets.map { state.windows[$0] ?? 0 })
        let name = groupName(targets, pack: pack)
        let atEnd = delta.map { d in values.count == 1 && values.first == (d > 0 ? CabinLimits.windowMax : CabinLimits.windowMin) }
            ?? false
        let many = targets.count > 1
        if limitReached, atEnd, let name {
            let subject = targets == all ? w.windowAllSubject : name
            let line = delta! > 0
                ? (many ? w.windowAlreadyOpenMany(name: subject) : w.windowAlreadyOpenOne(name: subject))
                : (many ? w.windowAlreadyClosedMany(name: subject) : w.windowAlreadyClosedOne(name: subject))
            return capital(line)
        }
        if values.count == 1, let name {
            let value = values.first!
            if targets == all {
                switch value {
                case CabinLimits.windowMax: return w.windowAllOpen
                case CabinLimits.windowMin: return w.windowAllClosed
                case 50: return w.windowAllHalf
                default: return w.windowAllPercent(value: String(value))
                }
            }
            let line = switch value {
            case CabinLimits.windowMax: many ? w.windowOpenMany(name: name) : w.windowOpenOne(name: name)
            case CabinLimits.windowMin: many ? w.windowClosedMany(name: name) : w.windowClosedOne(name: name)
            case 50 where many: w.windowHalfMany(name: name)
            default: many ? w.windowPercentMany(name: name, value: String(value)) : w.windowPercentOne(name: name, value: String(value))
            }
            return capital(line)
        }
        return capital(WindowID.allCases.filter(targets.contains).map { id in
            let value = state.windows[id] ?? 0
            let name = windowName(id, pack: pack)
            return value == CabinLimits.windowMin ? w.windowEachClosed(name: name) : w.windowEachOpen(name: name, value: String(value))
        }.joined(separator: w.windowSeparator))
    }

    static func windowState(_ state: CabinState, pack: LanguagePack) -> String {
        let w = pack.result
        let values = Set(state.windows.values)
        if values.count == 1 {
            switch values.first! {
            case CabinLimits.windowMin: return w.windowStateAllClosed
            case CabinLimits.windowMax: return w.windowStateAllOpen
            case let v: return w.windowStateAllPercent(value: String(v))
            }
        }
        return w.windowStateEach(list: WindowID.allCases.map { id in
            let value = state.windows[id] ?? 0
            let name = windowName(id, pack: pack)
            return value == CabinLimits.windowMin ? w.windowStateEachClosed(name: name) : w.windowStateEachOpen(name: name, value: String(value))
        }.joined(separator: w.windowSeparator))
    }

    public static func seat(_ action: String, _ seat: SeatID, _ level: Int, _ limitReached: Bool, _ delta: Int? = nil,
                            pack: LanguagePack = .zh) -> String {
        let s = pack.result
        let name = seat == .driver ? s.seatNameDriver : s.seatNamePassenger
        let at = String(level)
        switch action {
        case "adjust_height":
            let step = delta ?? 0
            if limitReached && step < 0 { return s.seatLowest(name: name) }
            if limitReached { return s.seatHighest(name: name) }
            let n = abs(step)
            if step < 0 { return n == 1 ? s.seatDownOne(name: name, level: at) : s.seatDown(name: name, steps: String(n), level: at) }
            return n == 1 ? s.seatUpOne(name: name, level: at) : s.seatUp(name: name, steps: String(n), level: at)
        case "set_height": return s.seatSet(name: name, level: at)
        default: return s.seatState(name: name, level: at)
        }
    }
}

/// Routes the three vehicle tools to their handlers (M1 executors, ios-architecture §8).
public struct VehicleToolExecutor: ToolExecutor {
    let climate: ClimateToolHandler
    let seat: SeatToolHandler
    let window: WindowToolHandler

    public init(port: any VehicleControlPort) {
        climate = ClimateToolHandler(port: port)
        seat = SeatToolHandler(port: port)
        window = WindowToolHandler(port: port)
    }

    public static let tools: Set<String> = ["control_climate", "control_seat", "control_window"]

    public func outcome(_ call: ToolCall) async -> VehicleToolOutcome {
        guard case .object(let args) = call.arguments else { return VehicleArgs.rejected(.malformedJson, "arguments") }
        switch call.name {
        case "control_climate": return await climate.handle(args, language: call.language)
        case "control_seat": return await seat.handle(args, language: call.language)
        case "control_window": return await window.handle(args, language: call.language)
        default: return VehicleArgs.rejected(.unknownTool, call.name)
        }
    }

    public func execute(_ call: ToolCall) async -> ToolResult { await outcome(call).result }
}
