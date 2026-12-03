import Foundation
import NovaKit
import Testing
@testable import NovaTools

/// F-15b §77 (T-040zzd): an event's venues are a list, each with its own city; the venue call answers the list.

private let noon = Date(timeIntervalSince1970: 1_795_492_800)  // 2026-11-24T04:00:00Z
private let zone = TimeZone(identifier: "Asia/Shanghai")!

@Suite("T-040zzd F-15b §77 event venues are a list")
struct EventVenueListTests {
    @Test("T-040zzd F-15b §77 row 397: venue call answer with 2 venues: the event has 2 venues with city; a bad quote is dropped; the record line")
    func row397() async throws {
        let e = EventEntry(name: "AIE电子展", start: "2026-12-03", end: "2026-12-05", datesText: "", venue: "", city: "珠海",
                           sourceURL: "u1", sourceSite: "", fetchedAt: noon)
        let keys = EventText.keys(e.name)
        let text = "AIE电子展 2026年12月3日至5日 分别在珠海国际会展中心和澳门威尼斯人金光会展中心举办，每天9:30开馆"
        let pool = [EventPoolSource(url: "u1", title: "AIE电子展", text: text, cities: [], at: noon)]
        let ex = EventFacts.excerpts(pool, keys: keys)
        var a = EventFacts.Answer()
        a.venues = [.init(name: "珠海国际会展中心", city: "珠海", quote: "在珠海国际会展中心", source: 1),
                    .init(name: "澳门威尼斯人金光会展中心", city: "澳门", quote: "澳门威尼斯人金光会展中心举办", source: 1),
                    .init(name: "横琴国际网球中心", city: "珠海", quote: "横琴国际网球中心", source: 1)]
        a.startTime = "09:30"; a.timeKind = "opening"; a.timeQuote = "每天9:30开馆"; a.timeSource = 1
        let v = TavilyEventRun.decide(e, keys: keys, start: EventDay("2026-12-03")!, end: EventDay("2026-12-05")!, excerpts: ex,
                                      pool: pool, answer: a, poster: nil, posterURL: nil, posterVia: "none", pictures: 0)
        let kept = v.entry
        #expect(kept?.venues == [EventVenue(name: "珠海国际会展中心", city: "珠海"), EventVenue(name: "澳门威尼斯人金光会展中心", city: "澳门")],
                "\(v)")
        #expect(v.venuesLine == "trip event venues name=AIE电子展 n=2 dropped=1")
        // Each venue gets its own id when listed.
        let ids = EventIDs()
        let items = await ids.items([try #require(kept)], pack: .zh)
        #expect(items.first?["venues"] == [["id": "e1a", "name": "珠海国际会展中心", "city": "珠海"],
                                           ["id": "e1b", "name": "澳门威尼斯人金光会展中心", "city": "澳门"]], "\(items)")
        #expect(await ids.chosen("e1b")?.venue == "澳门威尼斯人金光会展中心")
    }

    @Test("T-040zzd F-15b §77 item 1: the venue/hour prompt, exactly as live-info §46 item 6 gives it")
    func prompt() {
        let p = EventFacts.prompt(name: "AIE", start: "2026-12-03", end: "2026-12-05",
                                  excerpts: [.init(source: 1, windows: ["A"]), .init(source: 2, windows: ["B"])])
        let want = "Event: AIE (2026-12-03 to 2026-12-05).\nBelow are excerpts from several web sources, each marked [S<number>]. Using only them, give this event's venues and its start time of day. When the event is held at more than one venue, list each venue separately with its city. For an exhibition or fair with daily opening hours, give the opening time and set time_kind to \"opening\"; for a show or race, the start time and time_kind \"start\". Each answer needs the exact text of the source that states it for THIS event, copied word for word, and that source's number. Empty when no source states it for this event. Answer in JSON only: {\"venues\": [{\"name\": \"\", \"city\": \"\", \"quote\": \"\", \"source\": 0}], \"start_time\": \"HH:MM\", \"time_kind\": \"start\", \"time_quote\": \"\", \"time_source\": 0}\n\n"
        #expect(p.hasPrefix(want), "\(p)")
        let parsed = EventFacts.Answer.parse(#"{"venues":[{"name":"珠海国际会展中心","city":"珠海","quote":"q","source":"S2"}],"start_time":"09:30"}"#)
        #expect(parsed?.venues == [.init(name: "珠海国际会展中心", city: "珠海", quote: "q", source: 2)])
    }

    @Test("T-040zzd F-15b §77 item 2: an old store file with a venue-string entry: that entry is dropped, the others kept")
    func oldStore() async throws {
        let storage = MemoryEventStorage()
        let store = EventStore(storage: storage, now: { noon }, zone: { zone })
        let kept = EventEntry(name: "新展", start: "2026-12-03", end: "2026-12-05", datesText: "", venue: "", city: "珠海",
                              sourceURL: "u", sourceSite: "", fetchedAt: noon,
                              venues: [EventVenue(name: "珠海国际会展中心", city: "珠海")])
        await store.record([kept], searched: [], from: "2026-11-24", to: "2026-12-24")
        let saved = try #require(storage.saved)
        var file = try #require(try JSONSerialization.jsonObject(with: saved) as? [String: Any])
        var events = try #require(file["events"] as? [[String: Any]])
        var old = events[0]
        old["name"] = "旧展"
        old["venues"] = nil
        old["venue"] = "珠海国际会展中心；澳门威尼斯人金光会展中心"
        events.append(old)
        file["events"] = events
        let reloaded = EventStore(storage: MemoryEventStorage(try JSONSerialization.data(withJSONObject: file)), now: { noon },
                                  zone: { zone })
        #expect(await reloaded.all.map(\.name) == ["新展"])
        #expect(await reloaded.all.first?.venues == [EventVenue(name: "珠海国际会展中心", city: "珠海")])
    }
}
