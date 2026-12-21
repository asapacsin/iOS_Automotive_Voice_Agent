import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
import NovaKit
import NovaPorts
@testable import NovaServices

/// F-15b §68 (T-040zu): the 高德 request of a Macau lookup and the `info` of a refused one.
/// amap-poc F-26 §5 item 10: answers by whether the request carries `language=en`.
final class LanguageTransport: HTTPTransport, @unchecked Sendable {
    let zh: String, en: String?
    private(set) var languages: [String?] = []
    init(zh: String, en: String?) { self.zh = zh; self.en = en }
    func send(_ request: URLRequest) async throws -> (status: Int, body: Data) {
        let lang = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "language" }?.value
        languages.append(lang)
        if lang == "en" { guard let en else { throw URLError(.notConnectedToInternet) }; return (200, Data(en.utf8)) }
        return (200, Data(zh.utf8))
    }
}

@Suite("amap-poc F-26 §5 item 10: English trip lookups carry the map's own name")
struct AmapEnglishTripLookupTests {
    static let zh = #"{"status":"1","info":"OK","pois":[{"id":"B1","name":"故宫博物院","location":"116.39,39.91"},{"id":"B2","name":"故宫-午门","location":"116.39,39.91"}]}"#
    static let en = #"{"status":"1","info":"OK","pois":[{"id":"B1","name":"The Palace Museum","location":"116.39,39.91"},{"id":"B9","name":"Palace Hotel","location":"116.40,39.91"}]}"#

    @Test("English mode: Chinese request first, then language=en; English names with the Chinese name of the same id")
    func joined() async throws {
        let t = LanguageTransport(zh: Self.zh, en: Self.en)
        let places = try await AmapWebClient(key: { "k" }, transport: t, language: .en).textInfo("故宫博物院", city: "北京", cityLimit: true)
        #expect(t.languages == [nil, "en"])
        #expect(places.map(\.name) == ["The Palace Museum"])  // B9 has no twin: left out
        #expect(places.first?.searchName == "故宫博物院")
    }

    @Test("English mode: no English answer keeps the Chinese places; Chinese mode sends one request")
    func fallbackAndChinese() async throws {
        let t = LanguageTransport(zh: Self.zh, en: nil)
        let places = try await AmapWebClient(key: { "k" }, transport: t, language: .en).textInfo("故宫博物院", city: nil, cityLimit: false)
        #expect(places.map(\.name) == ["故宫博物院", "故宫-午门"])
        let z = LanguageTransport(zh: Self.zh, en: Self.en)
        let zhPlaces = try await AmapWebClient(key: { "k" }, transport: z, language: .zh).textInfo("故宫博物院", city: nil, cityLimit: false)
        #expect(z.languages == [nil] && zhPlaces.first?.searchName == nil)
    }

    @Test("English mode: the twin's status tag, Macau province and adcode are kept; (Closed) dropped; SAR check passes")
    func twinMetadata() async throws {
        let t = LanguageTransport(
            zh: #"{"status":"1","info":"OK","pois":[{"id":"M1","name":"大三巴牌坊(暂停开放)","location":"113.54,22.20","adcode":[],"pname":"澳门特别行政区","cityname":"澳门特别行政区"}]}"#,
            en: #"{"status":"1","info":"OK","pois":[{"id":"M1","name":"Ruins of St. Paul(Closed)","location":"113.54,22.20","adcode":[],"pname":"Macao Special Administrative Region","cityname":"Macao"}]}"#)
        let p = try #require(try await AmapWebClient(key: { "k" }, transport: t, language: .en).textInfo("大三巴牌坊", city: nil, cityLimit: false).first)
        #expect(p.name == "Ruins of St. Paul" && p.searchName == "大三巴牌坊" && p.mapStatus == "暂停开放")
        #expect(p.province == "澳门特别行政区" && SpecialRegion.keptBy(p) != nil)
    }

    @Test("English mode: a status tag on the twin does not drop an English branch bracket that has no status")
    func branchKept() {
        let at = GeoCoordinate(latitude: 22.2, longitude: 113.5, datum: .gcj02)
        let zh = Place(id: "H", name: "海底捞火锅(扬名广场店)", address: nil, coordinate: at, distanceMeters: nil, mapStatus: "暂停营业")
        let en = Place(id: "H", name: "Haidilao (Yangming Branch)", address: nil, coordinate: at, distanceMeters: nil)
        #expect(AmapWebClient.joined(english: [en], local: [zh]).first?.name == "Haidilao (Yangming Branch)")
        let en2 = Place(id: "H", name: "Haidilao (Yangming Branch)(Closed)", address: nil, coordinate: at, distanceMeters: nil)
        #expect(AmapWebClient.joined(english: [en2], local: [zh]).first?.name == "Haidilao (Yangming Branch)")
    }

    @Test("English mode: an English answer with no places or no twins keeps the Chinese places; a refusal too")
    func emptyJoin() async throws {
        for en in [#"{"status":"1","info":"OK","pois":[]}"#, #"{"status":"1","info":"OK","pois":[{"id":"X","name":"Other","location":"1,1"}]}"#,
                   #"{"status":"0","info":"CUQPS_HAS_EXCEEDED_THE_LIMIT","infocode":"10021"}"#] {
            let t = LanguageTransport(zh: Self.zh, en: en)
            let places = try await AmapWebClient(key: { "k" }, transport: t, language: .en).textInfo("故宫博物院", city: nil, cityLimit: false)
            #expect(places.map(\.name) == ["故宫博物院", "故宫-午门"], "\(en)")
        }
    }

    @Test("splittingStatus splits a tagged searchName and keeps it")
    func splitSearchName() {
        let p = Place(id: "1", name: "Ruins", address: nil, coordinate: GeoCoordinate(latitude: 22.2, longitude: 113.5, datum: .gcj02),
                      distanceMeters: nil, searchName: "大三巴牌坊(暂停开放)").splittingStatus()
        #expect(p.searchName == "大三巴牌坊" && p.mapStatus == "暂停开放" && p.name == "Ruins")
    }

    @Test("English mode: a refusal comes from the Chinese answer, with its info, and no English request")
    func refusal() async {
        let t = LanguageTransport(zh: #"{"status":"0","info":"USER_ABROAD_DAILY_QUERY_OVER_LIMIT","infocode":"10045"}"#, en: Self.en)
        do {
            _ = try await AmapWebClient(key: { "k" }, transport: t, language: .en).textInfo("大三巴牌坊", city: nil, cityLimit: false)
            Issue.record("no error")
        } catch let failure as AmapWebFailure {
            #expect(failure.info == "USER_ABROAD_DAILY_QUERY_OVER_LIMIT" && t.languages == [nil])
        } catch { Issue.record("\(error)") }
    }
}

@Suite("T-040zu F-15b §68 高德 text search without the city limit, with its info")
struct AmapTripLookupTests {
    private func query(_ t: StubTransport) -> [String: String] {
        let items = t.requests.last.flatMap { URLComponents(url: $0.url!, resolvingAgainstBaseURL: false)?.queryItems } ?? []
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }

    @Test("T-040zu F-15b §68 row 319: no city sends no city and no citylimit; each place keeps its adcode")
    func row319Request() async throws {
        let t = StubTransport()
        t.body = Data(#"{"status":"1","info":"OK","pois":[{"id":"B1","name":"大三巴牌坊","location":"113.540,22.197","adcode":"820002","cityname":"澳门特别行政区"}]}"#.utf8)
        let client = AmapWebClient(key: { "k" }, transport: t)
        let places = try await client.textInfo("大三巴牌坊", city: nil, cityLimit: false)
        #expect(places.first?.adcode == "820002")
        #expect(query(t)["city"] == nil && query(t)["citylimit"] == nil && query(t)["keywords"] == "大三巴牌坊")
        // row 320: a city as today.
        _ = try await client.textInfo("珠海渔女", city: "珠海", cityLimit: true)
        #expect(query(t)["city"] == "珠海" && query(t)["citylimit"] == "true")
    }

    @Test("T-040zu F-15b §68 row 322: a refused search throws its info")
    func row322Info() async {
        let t = StubTransport()
        t.body = Data(#"{"status":"0","info":"USER_ABROAD_DAILY_QUERY_OVER_LIMIT","infocode":"10045"}"#.utf8)
        let client = AmapWebClient(key: { "k" }, transport: t)
        do {
            _ = try await client.textInfo("大三巴牌坊", city: nil, cityLimit: false)
            Issue.record("no error")
        } catch let failure as AmapWebFailure {
            #expect(failure.info == "USER_ABROAD_DAILY_QUERY_OVER_LIMIT" && failure.isLimit)
        } catch {
            Issue.record("\(error)")
        }
        // The other entry points keep their plain errors.
        await #expect(throws: AmapWebError.quota) { try await client.text("x", city: nil) }
    }
}

/// F-15b §70 item 1 (T-040zw): v3 gives Macau/Hong Kong POIs no adcode; `pname` becomes `Place.province`.
@Suite("T-040zw F-15b §70 高德 v3 pname on Place")
struct AmapProvinceTests {
    @Test("T-040zw F-15b §70 row 329: a v3 POI with adcode [] and pname 澳门特别行政区 gives province, no adcode; kept by province")
    func row329Province() async throws {
        let t = StubTransport()
        t.body = Data(#"{"status":"1","info":"OK","pois":[{"id":"B1","name":"大三巴牌坊","location":"113.540,22.197","adcode":[],"citycode":[],"pname":"澳门特别行政区","cityname":"澳门特别行政区"},{"id":"B2","name":"大三巴牌坊(珠海店)","location":"113.57,22.27","adcode":"440402","pname":"广东省","cityname":"珠海市"}]}"#.utf8)
        let client = AmapWebClient(key: { "k" }, transport: t)
        let places = try await client.textInfo("大三巴牌坊", city: nil, cityLimit: false)
        #expect(places.first?.adcode == nil && places.first?.province == "澳门特别行政区")
        #expect(places.filter(SpecialRegion.macau.keeps).map(\.id) == ["B1"])
        #expect(SpecialRegion.keptBy(places[0])?.by == "province")
    }
}
