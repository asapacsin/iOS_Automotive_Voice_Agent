import Synchronization
import Testing
@testable import NovaKit
@testable import NovaNav
@testable import NovaPorts

@Suite("T-095e F-26 §5 item 9: shown names go back to the shown place")
struct ShownPlacesTests {
    let huafa = Place(id: "B0FFG", name: "Zhuhai Huafa Shopping Center", address: "Changsheng Road No.5",
                      coordinate: GeoCoordinate(latitude: 22.23, longitude: 113.53, datum: .gcj02), distanceMeters: 900)
    let other = Place(id: "B0X", name: "Huafa Building", address: nil,
                      coordinate: GeoCoordinate(latitude: 22.24, longitude: 113.54, datum: .gcj02), distanceMeters: 1_200)

    @Test("T-095e F-26 row 11c: navigate_to 「zhuhai huafa shopping center」 after 「Zhuhai Huafa Shopping Center」 was shown: that place id, no search")
    func row11c() async {
        let search = CountingSearch(places: [huafa, other])
        let engine = ScriptedNaviEngine(routes: [route(1, meters: 3_000, seconds: 600)])
        let nav = NavigationController(search: search, engine: engine, location: NoLocation(), clock: ManualClock())
        await nav.start()
        let shown = ShownPlaces()
        await nav.setShownPlaces(shown)
        let listed = await nav.execute(tool("navigate_to", ["destination": "华发商都"]))
        #expect(listed.data["status"] == "candidates_listed")
        #expect(search.queries.withLock { $0.count } == 1)
        let result = await nav.execute(tool("navigate_to", ["destination": "zhuhai huafa shopping center", "near": "here"]))
        #expect(result.ok)
        // No new search; the route goes to the shown place.
        #expect(search.queries.withLock { $0.count } == 1)
        let request = engine.requests.withLock { $0.last }
        #expect(request?.destinationName == "Zhuhai Huafa Shopping Center" && request?.destination == huafa.coordinate)
        #expect(await nav.current.destination?.id == "B0FFG")
        // show_on_map with the shown name (punctuation and spaces ignored) pins it with no search either.
        let mapSearch = CountingSearch(places: [])
        let pinned = Mutex<[MapPin]>([])
        let map = ShowOnMapTool(onScreen: { [] }, search: mapSearch, cityCode: { "440400" },
                                pin: { pin in pinned.withLock { $0.append(pin) }; return true }, clock: ManualClock(),
                                shownPlaces: shown)
        let r = await map.execute(tool("show_on_map", ["name": "Zhuhai-Huafa Shopping  Center!", "city": ""]))
        #expect(r.ok && mapSearch.queries.withLock { $0.isEmpty })
        #expect(pinned.withLock { $0.first?.name } == "Zhuhai Huafa Shopping Center")
        // Any other English name is searched as given.
        #expect(shown.match("Huafa Mall") == nil)
        // Chinese mode keeps nothing (no ShownPlaces): the same name is searched.
        let zhSearch = CountingSearch(places: [huafa])
        let zh = NavigationController(search: zhSearch, engine: ScriptedNaviEngine(routes: [route(1, meters: 1, seconds: 1)]),
                                      location: NoLocation(), clock: ManualClock())
        await zh.start()
        _ = await zh.execute(tool("navigate_to", ["destination": "Zhuhai Huafa Shopping Center"]))
        #expect(zhSearch.queries.withLock { $0.count } == 1)
    }
}
