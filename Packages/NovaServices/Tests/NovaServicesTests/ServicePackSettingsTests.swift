import Foundation
import Testing
import NovaKit
import NovaPorts
@testable import NovaServices

/// F-27 §3 (T-096f): the map, search and weather options come from `services.json`, with the requests unchanged.
@Suite("T-096f service settings from the packs")
struct ServicePackSettingsTests {
    @Test("amap.language, photon.lang, qweather.lang, openMeteo.language per pack")
    func values() {
        #expect(LanguagePack.en.amap.language == "en")
        #expect(LanguagePack.zh.amap.language == AmapWebClient.defaultLanguage)
        #expect(LanguagePack.en.photon.lang == "en")
        #expect(LanguagePack.zh.photon.lang == "default")
        // Sent in Chinese whatever the app language, as before T-096f.
        #expect(QWeatherClient.lang == "zh")
        #expect(OpenMeteoClient.language == "zh")
    }

    @Test("the English route request carries the en pack's amap.language")
    func amapRoute() {
        let request = AmapRouteEngine.englishRequest(from: GeoCoordinate(latitude: 22.27, longitude: 113.5, datum: .gcj02),
                                                     to: GeoCoordinate(latitude: 22.28, longitude: 113.51, datum: .gcj02),
                                                     key: "k", language: LanguagePack.en.amap.language)
        #expect(request.url?.absoluteString.contains("language=en") == true)
    }

    @Test("every pack's osrm.templates file is bundled")
    func osrmBundled() {
        #expect(OsrmTemplates.missing(LanguagePack.all.values.map(\.osrm.templates)).isEmpty)
        #expect(OsrmTemplates.missing(["no-such-language"]) == ["no-such-language"])
    }
}
