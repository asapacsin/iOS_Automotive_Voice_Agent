import Testing
@testable import NovaNav
@testable import NovaPorts

@Suite("T-096g F-27 §4 item 4: PlaceName { display, search }")
struct PlaceNameTests {
    let venetian = Place(id: "B0V", name: "The Venetian Macao", address: nil,
                         coordinate: GeoCoordinate(latitude: 22.147, longitude: 113.56, datum: .gcj02), distanceMeters: nil)

    @Test("T-096g: search defaults to display; a place keeps its map name as search")
    func forms() {
        #expect(PlaceName(display: "Senso-ji") == PlaceName(display: "Senso-ji", search: "Senso-ji"))
        #expect(PlaceName(display: "Senso-ji", search: " ").search == "Senso-ji")
        #expect(venetian.placeName == PlaceName(display: "The Venetian Macao"))
        let withMap = venetian.with(search: "澳门威尼斯人")
        #expect(withMap.placeName == PlaceName(display: "The Venetian Macao", search: "澳门威尼斯人"))
        #expect(withMap.with(photoURL: nil).searchName == "澳门威尼斯人")
        #expect(withMap.with(search: nil).searchName == nil)
    }

    @Test("T-096g F-27 row 9 (unit): a trip stop shows the planner's name and looks up the Chinese map name")
    func tripStop() {
        let stop = TripStop(index: 1, asked: "Venetian Macao", place: venetian, distanceMeters: nil,
                            location: "澳门威尼斯人", query: "澳门威尼斯人度假村")
        #expect(stop.asked == "Venetian Macao" && stop.query == "澳门威尼斯人度假村")
    }

    @Test("T-096g review: a driver-added stop shows the English name and keeps the Chinese map name to look up")
    func driverAdd() async {
        let rig = await PhotoRig(PhotoSearch([:]))
        let added = await rig.planner.tap(.add(venetian.with(search: "澳门威尼斯人")), moving: false)
        #expect(added.result.ok)
        let stop = await rig.planner.current.stops.last
        #expect(stop?.asked == "The Venetian Macao" && stop?.query == "澳门威尼斯人")
        // Chinese mode: no search name, the stop looks up its name as before.
        let zh = await PhotoRig(PhotoSearch([:]))
        _ = await zh.planner.tap(.add(venetian.with(search: nil)), moving: false)
        #expect(await zh.planner.current.stops.last?.query == "The Venetian Macao")
    }

    @Test("T-096g F-27 §4 item 4: a display or search name sent back maps to its shown place")
    func shown() {
        let shown = ShownPlaces()
        shown.remember([venetian.with(search: "澳门威尼斯人")])
        #expect(shown.match("the venetian macao")?.place.id == "B0V")
        #expect(shown.match("澳门威尼斯人")?.place.id == "B0V")
        #expect(shown.match("Galaxy Macau") == nil)
    }
}
