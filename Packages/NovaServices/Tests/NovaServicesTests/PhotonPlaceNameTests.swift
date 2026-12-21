import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
import NovaKit
import NovaPorts
@testable import NovaServices

@Suite("T-096g F-27 §4 item 4: Photon places carry PlaceName { display, search }")
struct PhotonPlaceNameTests {
    static let body = #"{"type":"FeatureCollection","features":[{"type":"Feature","properties":{"osm_type":"N","osm_id":8,"name":"Shinjuku","countrycode":"JP"},"geometry":{"type":"Point","coordinates":[139.70,35.69]}}]}"#
    static let box = GeoBox.around(GeoCoordinate(latitude: 35.68, longitude: 139.76, datum: .gcj02))

    @Test("T-096g F-27 row 9 (unit): English shows the found name; the asked map name is the search")
    func english() async throws {
        let t = StubTransport()
        t.body = Data(Self.body.utf8)
        let s = PhotonPlaceSearch(transport: t, language: .en)
        let area = try await s.inArea("新宿附近車站 (Shinjuku Station)", box: Self.box, limit: 5)
        #expect(area.first?.placeName == PlaceName(display: "Shinjuku", search: "新宿附近車站"))
        let named = try await s.search("新宿附近車站 (Shinjuku Station)", near: nil, limit: 1)
        #expect(named.first?.placeName == PlaceName(display: "Shinjuku", search: "新宿附近車站"))
    }

    @Test("T-096g F-27 row 11 (unit): Chinese mode shows the same names as before")
    func chinese() async throws {
        let t = StubTransport()
        t.body = Data(Self.body.utf8)
        let s = PhotonPlaceSearch(transport: t)
        let area = try await s.inArea("新宿附近車站 (Shinjuku Station)", box: Self.box, limit: 5)
        #expect(area.first?.name == "Shinjuku (新宿附近車站)")
        let named = try await s.search("新宿附近車站 (Shinjuku Station)", near: nil, limit: 1)
        #expect(named.first?.name == "新宿附近車站")
    }

    @Test("T-096g review: an English brand search with several results keeps no shared search; one result keeps it")
    func englishSeveral() async throws {
        let two = #"{"type":"FeatureCollection","features":[{"type":"Feature","properties":{"osm_type":"N","osm_id":8,"name":"Starbucks Shinjuku","countrycode":"JP"},"geometry":{"type":"Point","coordinates":[139.70,35.69]}},{"type":"Feature","properties":{"osm_type":"N","osm_id":9,"name":"Starbucks Ginza","countrycode":"JP"},"geometry":{"type":"Point","coordinates":[139.76,35.67]}}]}"#
        let t = StubTransport()
        t.body = Data(two.utf8)
        let s = PhotonPlaceSearch(transport: t, language: .en)
        let area = try await s.inArea("星巴克 (Starbucks)", box: Self.box, limit: 5)
        #expect(area.count == 2 && area.allSatisfy { $0.searchName == nil })
        let named = try await s.search("星巴克 (Starbucks)", near: nil, limit: 5)
        #expect(named.count == 2 && named.allSatisfy { $0.searchName == nil })
        // Chinese mode as before: the asked name is kept.
        let zh = try await PhotonPlaceSearch(transport: t).inArea("星巴克 (Starbucks)", box: Self.box, limit: 5)
        #expect(zh.allSatisfy { $0.placeName.search == "星巴克" })
    }
}

@Suite("T-096g review: 高德 English text search names a place's search only when it found one")
struct AmapEnglishSearchNameTests {
    @Test("T-096g review, amap-poc: each English result keeps the map's own name of the same id as its search")
    func searchName() async throws {
        // amap-poc (F-26 §5 item 10): `textInfo` asks without `language` first; each English place takes the Chinese
        // name of its id, so several results each keep their own map name (not a shared keyword).
        let t = LanguageTransport(
            zh: #"{"status":"1","info":"OK","pois":[{"id":"S1","name":"星巴克(莲花路店)","location":"113.55,22.25"},{"id":"S2","name":"星巴克(吉大店)","location":"113.56,22.26"}]}"#,
            en: #"{"status":"1","info":"OK","pois":[{"id":"S1","name":"Starbucks (Lianhua Road)","location":"113.55,22.25"},{"id":"S2","name":"Starbucks (Jida)","location":"113.56,22.26"}]}"#)
        let several = try await AmapWebClient(key: { "k" }, transport: t, language: .en).textInfo("星巴克", city: "珠海", cityLimit: true)
        #expect(several.map(\.searchName) == ["星巴克(莲花路店)", "星巴克(吉大店)"])
        let h = LanguageTransport(
            zh: #"{"status":"1","info":"OK","pois":[{"id":"H1","name":"珠海华发商都","location":"113.53,22.23"}]}"#,
            en: #"{"status":"1","info":"OK","pois":[{"id":"H1","name":"Zhuhai Huafa Mall","location":"113.53,22.23"}]}"#)
        let one = try await AmapWebClient(key: { "k" }, transport: h, language: .en).textInfo("华发商都", city: "珠海", cityLimit: true)
        #expect(one.first?.placeName == PlaceName(display: "Zhuhai Huafa Mall", search: "珠海华发商都"))
    }
}
