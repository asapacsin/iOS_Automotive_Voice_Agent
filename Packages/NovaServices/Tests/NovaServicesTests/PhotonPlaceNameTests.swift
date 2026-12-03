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
}
