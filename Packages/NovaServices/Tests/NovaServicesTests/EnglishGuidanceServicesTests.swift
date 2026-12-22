import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Synchronization
import Testing
import NovaKit
import NovaPorts
@testable import NovaServices

/// Answers every request with one v5 driving body and keeps the requests.
private final class V5Transport: HTTPTransport, @unchecked Sendable {
    let body: String
    private let urls = Mutex<[String]>([])
    init(_ body: String) { self.body = body }
    var requested: [String] { urls.withLock { $0 } }
    func send(_ request: URLRequest) async throws -> (status: Int, body: Data) {
        urls.withLock { $0.append(request.url?.absoluteString ?? "") }
        return (200, Data(body.utf8))
    }
}

private final class HanLines: @unchecked Sendable {
    private let items = Mutex<[String]>([])
    func add(_ s: String) { items.withLock { $0.append(s) } }
    var all: [String] { items.withLock { $0 } }
}

/// 高德 v5 `/v5/direction/driving` with `show_fields=cost,navi,polyline` (app-language.md §2 shape).
private let v5Body = #"""
{"status":"1","info":"OK","infocode":"10000","route":{"paths":[{"distance":"1450","restriction":"0",
"cost":{"duration":"420","tolls":"0","toll_distance":"0","traffic_lights":"3"},
"steps":[
 {"instruction":"Drive WestSouth along for 300 Meters, Turn right","orientation":"WestSouth","road_name":"Renmin East Road",
  "step_distance":"300","cost":{"duration":"60"},"polyline":"113.570,22.270;113.571,22.271",
  "navi":{"action":"Turn right","assistant_action":""}},
 {"instruction":"x","road_name":"Banzhangshan Tunnel","step_distance":"1400","cost":{"duration":"200"},
  "polyline":"113.572,22.272;113.573,22.273","navi":{"action":"Keep left","assistant_action":"Enter the tunnel"}},
 {"instruction":"x","road_name":"人民东路","step_distance":"25","cost":{"duration":"10"},
  "polyline":"113.574,22.274","navi":{"action":"","assistant_action":""}},
 {"instruction":"x","step_distance":"50","cost":{"duration":"10"},
  "polyline":"113.575,22.275","navi":{"action":"","assistant_action":"Arrival at destination"}}
]}]}}
"""#

@Suite("T-095e F-26 §5 items 8-9: English routes, sentences and places (services)")
struct EnglishGuidanceServicesTests {
    let origin = GeoCoordinate(latitude: 22.27, longitude: 113.57, datum: .gcj02)
    let to = GeoCoordinate(latitude: 22.21, longitude: 113.55, datum: .gcj02)

    func json(_ s: String) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] ?? [:]
    }

    @Test("T-095e F-26 row 10: v5 steps 「Turn right」 onto Renmin East Road 300 m, and assistant 「Enter the tunnel」: code-built English sentences")
    func row10() {
        let (routes, han) = AmapRouteEngine.englishRoutes(json(v5Body), pack: .en)
        let steps = routes[0].steps
        #expect(steps[0].instruction == "In 300 metres, turn right onto Renmin East Road.")
        #expect(steps[1].instruction == "In 1.4 kilometres, keep left onto Banzhangshan Tunnel, then enter the tunnel.")
        // Never 高德's own `instruction`.
        #expect(!steps.contains { $0.instruction.contains("Drive WestSouth") })
        // The HUD road comes from the same step field.
        #expect(steps[0].road == "Renmin East Road")
        // Summary from the path's distance and cost; the line from the steps' polylines.
        #expect(routes[0].summary.lengthMeters == 1450 && routes[0].summary.durationSeconds == 420)
        #expect(routes[0].summary.trafficLights == 3 && routes[0].summary.tollYuan == 0)
        #expect(routes[0].points.count == 6 && steps.map(\.startIndex) == [0, 2, 4, 5])
        #expect(han == ["road"])
    }

    @Test("T-095e F-26 row 11: empty action, no road, road 人民东路: continue on, continue, pinyin road and guidance-han field=road")
    func row11() async {
        let (routes, _) = AmapRouteEngine.englishRoutes(json(v5Body), pack: .en)
        let steps = routes[0].steps
        #expect(steps[2].instruction == "In 25 metres, continue on Ren Min Dong Lu.")
        #expect(steps[2].road == "Ren Min Dong Lu")
        #expect(steps[3].instruction == "In 50 metres, you arrive at your destination.")
        let noRoad = EnglishGuidance.sentence(distanceMeters: 300, action: "", assistantAction: nil, road: nil, pack: .en)
        #expect(noRoad.text == "In 300 metres, continue.")
        // The engine writes the record line through its trip-line sink (field name only, I-8).
        let lines = HanLines()
        let engine = AmapRouteEngine(key: { "k" }, origin: { [origin] in origin }, transport: V5Transport(v5Body),
                                     language: .en, onLine: { lines.add($0) })
        await engine.calculateRoutes(RouteRequest(destination: to, destinationName: "Zhuhai Railway Station"),
                                     generation: Generation.initial.next())
        #expect(lines.all.contains("guidance-han field=road"))
        #expect(!lines.all.contains("guidance-han field=action"))
    }

    @Test("T-095e F-26 row 11a: English asks /v5/direction/driving language=en show_fields=cost,navi,polyline; Chinese keeps /v3")
    func row11a() async {
        let en = V5Transport(v5Body)
        let engine = AmapRouteEngine(key: { "k" }, origin: { [origin] in origin }, transport: en, language: .en)
        await engine.calculateRoutes(RouteRequest(destination: to, destinationName: "x"), generation: Generation.initial.next())
        let url = en.requested.first ?? ""
        #expect(url.hasPrefix("https://restapi.amap.com/v5/direction/driving?"))
        #expect(url.contains("language=en") && url.contains("show_fields=cost,navi,polyline"))
        let zh = V5Transport(#"{"status":"1","route":{"paths":[]}}"#)
        let chinese = AmapRouteEngine(key: { "k" }, origin: { [origin] in origin }, transport: zh)
        await chinese.calculateRoutes(RouteRequest(destination: to, destinationName: "x"), generation: Generation.initial.next())
        let v3 = zh.requested.first ?? ""
        #expect(v3.hasPrefix("https://restapi.amap.com/v3/direction/driving?"))
        #expect(v3.contains("strategy=10") && !v3.contains("language"))
    }

    @Test("T-095e F-26 row 11b: language=en on place text, around, polygon and regeo with the keyword unchanged; Photon lang=en; Chinese unchanged")
    func row11b() async throws {
        let body = #"{"status":"1","pois":[],"regeocode":{"formatted_address":"x","addressComponent":{"adcode":"440402"}}}"#
        for language in AppLanguage.allCases {
            let t = V5Transport(body)
            let web = AmapWebClient(key: { "k" }, transport: t, language: language)
            _ = try await web.text("珠海站", city: nil)
            _ = try await web.aroundOnly("加油站", center: origin, radiusMeters: 3000, sort: .distance)
            _ = try await web.polygon("加油站", vertices: [origin, to, origin])
            _ = try await web.adcode(at: origin)
            _ = try await web.drivingTimes(origins: [origin], destination: to)
            let urls = t.requested
            #expect(urls.count == 5)
            for url in urls.prefix(4) { #expect(url.contains("language=en") == (language == .en), "\(url)") }
            // Not a names/addresses request: never asked in English.
            #expect(!urls[4].contains("language="))
            let keyword = try #require(URLComponents(string: urls[0])?.queryItems?.first { $0.name == "keywords" }?.value)
            #expect(keyword == "珠海站")
            let photonT = StubTransport()
            photonT.body = Data(#"{"type":"FeatureCollection","features":[]}"#.utf8)
            let photon = PhotonPlaceSearch(transport: photonT, language: language)
            _ = try? await photon.around("大三巴牌坊", center: origin, radiusMeters: 10_000, sort: .weight)
            let p = photonT.requests.first?.url?.absoluteString ?? ""
            #expect(p.contains("lang=en") == (language == .en), "\(p)")
        }
    }

    @Test("T-096g review: a named 高德 search in English keeps the keyword sent as the place's search name; Chinese unchanged")
    func namedSearchKeepsKeyword() async throws {
        let body = #"{"status":"1","pois":[{"id":"B1","name":"Zhuhai Railway Station","location":"113.55,22.21"}]}"#
        for language in AppLanguage.allCases {
            let web = AmapWebClient(key: { "k" }, transport: V5Transport(body), language: language)
            // `textInfo` (trip lookups) takes its search name from the map's own answer instead: AmapEnglishTripLookupTests.
            for found in [try await web.text("珠海站", city: nil), try await web.text("珠海站", city: "珠海", cityLimit: true)] {
                let p = try #require(found.first)
                #expect(p.placeName.display == "Zhuhai Railway Station")
                #expect(p.placeName.search == (language == .en ? "珠海站" : "Zhuhai Railway Station"))
            }
        }
    }

    @Test("T-095e F-26 row 12: OSRM turn/left onto 「Rua do Campo」 in English: the en.json sentence")
    func row12() {
        let step = json(osrmStep("turn", "left", name: "Rua do Campo", coords: []))
        #expect(OsrmInstructions.compile(step, language: .en) == "Turn left onto Rua do Campo")
        #expect(OsrmTemplates.json("en").contains(#""name": "Turn left onto {way_name}""#))
        // Chinese keeps the zh-Hans copy.
        #expect(OsrmInstructions.compile(step) == "左转，驶入Rua do Campo")
        // en.json capitalises the first letter (meta.capitalizeFirstLetter); `{modifier}` comes from its constants.
        let slight = json(osrmStep("turn", "sharp left", name: "", coords: []))
        #expect(OsrmInstructions.compile(slight, language: .en) == "Make a sharp left")
        let arrive = json(osrmStep("arrive", coords: []))
        #expect(OsrmInstructions.compile(arrive, waypointName: "Ruins of St. Paul", language: .en)
                == "You have arrived at Ruins of St. Paul")
        #expect(OsrmRouteSource(language: .en).attribution == "Route © OSRM · Map data © OpenStreetMap")
    }
}
