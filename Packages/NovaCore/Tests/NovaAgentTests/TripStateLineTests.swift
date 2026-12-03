import Testing
@testable import NovaAgent
@testable import NovaKit
@testable import NovaNav
@testable import NovaPorts
@testable import NovaTools

/// F-15b §72 item 3 (T-040zy): the saved trip is in her state line at each new conversation (names only, no `asked`).

private func stop(_ name: String, _ role: TripRole = .sight) -> TripStop {
    TripStop(index: 0, asked: name, place: Place(id: name, name: name, address: nil,
                                                coordinate: GeoCoordinate(latitude: 22.27, longitude: 113.59, datum: .gcj02),
                                                distanceMeters: nil), distanceMeters: nil, role: role)
}

private func twoDays() -> TripPlan {
    var one = TripList(), two = TripList()
    one.arrange([stop("珠海渔女"), stop("情侣路"), stop("珠海度假村酒店", .hotel)])
    two.arrange([stop("珠海度假村酒店", .hotel), stop("大三巴牌坊")])
    var plan = TripPlan(name: nil, days: [one, two])
    plan.asked = TripAsked(text: "这周末珠海两天ASKEDTEXT", days: 2, city: "珠海", start: "2026-12-05")
    return plan
}

@Suite("T-040zy F-15b §72 item 3 the trip state line at each new conversation")
struct TripStateLineTests {
    @Test("T-040zy F-15b §72 row 349: a saved plan; new conversation: the first note has the state line with day stops and hotel, no asked; fields tripState not trip; after a plan_trip result the full line replaces it")
    func row349() async {
        let gate = TripContextGate()
        gate.reset()
        let plan = twoDays()
        func snapshot(open: Bool = false) -> ContextSnapshot {
            ContextSnapshot(place: nil, onHighway: nil, localTime: "12月2日 星期三 10:00", tripPlan: gate.noteLine(plan, pack: .zh),
                            tripState: gate.stateLine(plan, screenOpen: open, pack: .zh))
        }
        let first = snapshot()
        let line = "[系统] 已保存行程：2 天，12月5日 起。第1天：珠海渔女、情侣路，住珠海度假村酒店；第2天：大三巴牌坊。行程屏幕：已关闭。这句不用回答"
        #expect(first.tripState == line, "\(String(describing: first.tripState))")
        #expect(first.fields.contains(.tripState) && !first.fields.contains(.trip))
        #expect(first.note.hasSuffix("\n" + line) && !first.note.contains("ASKEDTEXT") && !first.note.contains("行程：{"))
        #expect(snapshot(open: true).tripState?.contains("行程屏幕：已打开") == true)
        // §72 item 3: once §65 item 2 turns the full line on, the state line is not sent again.
        let executor = TripContextExecutor(ShowTool(), gate: gate, onTripScreen: { false }, onLine: { _ in })
        _ = await executor.execute(ToolCall(id: CallID("c1")!, name: "plan_trip", arguments: [:]))
        let after = snapshot()
        #expect(after.tripState == nil && after.tripPlan != nil)
        #expect(after.fields.contains(.trip) && !after.fields.contains(.tripState))
        // A plan without stops has no state line; a plan without a start date has no 「起」.
        #expect(TripPlanJSON.stateLine(TripPlan(), screenOpen: false, pack: .zh) == nil)
        var noStart = plan
        noStart.asked = nil
        #expect(TripPlanJSON.stateLine(noStart, screenOpen: false, pack: .zh)?.hasPrefix("[系统] 已保存行程：2 天。第1天：") == true)
    }

    @Test("T-040zy F-15b §72 item 1: trip_plans show with a plan turns the full line on (reason=tool:trip_plans); NO_TRIP_LIST does not")
    func showTurnsLineOn() async {
        for (ok, on) in [(true, true), (false, false)] {
            let gate = TripContextGate()
            let lines = LinesBox()
            let executor = TripContextExecutor(ShowTool(ok: ok), gate: gate, onTripScreen: { false }, onLine: { lines.add($0) })
            _ = await executor.execute(ToolCall(id: CallID("c1")!, name: "trip_plans", arguments: ["action": "show"]))
            #expect(gate.isOn == on)
            #expect(lines.list == (on ? ["trip context on reason=tool:trip_plans"] : []))
        }
    }
}

private struct ShowTool: ToolExecutor {
    var ok = true
    func execute(_ call: ToolCall) async -> ToolResult { ok ? .success(["shown": true]) : .failure(.noTripList) }
}

private final class LinesBox: @unchecked Sendable {
    private var all: [String] = []
    func add(_ l: String) { all.append(l) }
    var list: [String] { all }
}
