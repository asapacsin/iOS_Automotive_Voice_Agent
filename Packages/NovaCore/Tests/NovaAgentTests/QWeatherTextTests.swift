import Foundation
import Synchronization
import Testing
import NovaKit
import NovaPorts
@testable import NovaAgent
@testable import NovaTools

private final class Keys: CredentialStore, @unchecked Sendable {
    let values = Mutex<[CredentialKey: String]>([:])
    func value(for key: CredentialKey) throws -> String? { values.withLock { $0[key] } }
    func set(_ value: String, for key: CredentialKey) throws { values.withLock { $0[key] = value } }
    func remove(_ key: CredentialKey) throws { values.withLock { $0[key] = nil } }
    func removeRetired(account: String) throws {}
}

private final class NoSettings: SettingsStore {
    func string(_ key: String) -> String? { nil }
    func bool(_ key: String) -> Bool? { nil }
    func set(_ value: String?, for key: String) {}
    func set(_ value: Bool, for key: String) {}
}

@Suite("T-046t F-18 §31 10-day texts and 和风 keys")
struct QWeatherTextTests {
    /// 2026-11-13 12:00 in Asia/Shanghai.
    static let now = Date(timeIntervalSince1970: 1_794_542_400)
    static let zone = TimeZone(identifier: "Asia/Shanghai")!

    @Test("T-046t F-18 §31 row 07: 10-day texts with no 16天 left; base within the limit; 11-22 blocked, 11-23 goes to Qwen")
    func row07() {
        let texts = ["weather：任何地方现在的天气，和今后10天内任何一天、上午下午晚上的天气预报。「现在天气怎么样」「外面几度」→where=here, day=now；「今天天气怎么样」→day=today；「下午会下雨吗」→part=afternoon；「目的地会下雨吗」→destination；「珠海天气」→珠海；明天、后天、大后天用 day；说几号或星期几用 date（yyyy-MM-dd），不知道今天几号先调用 current_time；国外地点用英文名并填 country：「奥斯陆11月12日天气」→where=Oslo, country=NO, date=2026-11-12。", "现在的气温和天气预报（今后10天内）只用 query_live_info，不用 web_search。地点营业时间先用 query_live_info；它没有数据时再用 web_search。", ToolCatalog.webSearchSpec.declaration.description,
                     LanguagePack.zh.agent.liveInfoSearch, LanguagePack.zh.result.weatherQueryAdvice]
        for text in texts {
            #expect(!text.contains("16天") && text.contains("10天内"), "\(text)")
        }
        for mode in ["model"] {
            for search in [false, true] {
                let text = PersonaInstruction.base(.zh, webSearch: search)
                #expect(text.count <= PersonaInstruction.maxBaseCharacters && !text.contains("16天"))
            }
        }
        #expect(WeatherForecastQuery.matches("上海11月22日天气", now: Self.now, zone: Self.zone))
        #expect(!WeatherForecastQuery.matches("上海11月23日天气", now: Self.now, zone: Self.zone))
    }

    @Test("T-046t F-18 §31 item 1: the host is saved without https:// and /; readiness needs host and key")
    func keys() throws {
        let store = Keys()
        #expect(try SecretField.save(" https://abc123.qweatherapi.com/ ", for: .qweatherHost, in: store))
        #expect(try store.value(for: .qweatherHost) == "abc123.qweatherapi.com")
        #expect(!SettingsReadiness(credentials: store, settings: NoSettings()).qweather)
        _ = try SecretField.save("k1", for: .qweatherKey, in: store)
        #expect(SettingsReadiness(credentials: store, settings: NoSettings()).qweather)
        #expect(CredentialKey.qweatherHost.rawValue == "qweather_host" && CredentialKey.qweatherKey.rawValue == "qweather_key")
        #expect(QWeatherHost.normalized("http://x.qweatherapi.com//") == "x.qweatherapi.com")
    }
}
