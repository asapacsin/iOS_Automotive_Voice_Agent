import Foundation
import Testing
@testable import NovaKit

@Suite("T-095e F-26 §5 item 8: the English sentence built by code")
struct EnglishGuidanceTests {
    @Test("T-095e F-26 §5 item 8 sentence: 「Turn right」 onto Renmin East Road in 300 m; assistant 「Enter the tunnel」")
    func row10() {
        let s = EnglishGuidance.sentence(distanceMeters: 300, action: "Turn right", assistantAction: "", road: "Renmin East Road")
        #expect(s.text == "In 300 metres, turn right onto Renmin East Road.")
        #expect(s.hanFields.isEmpty && s.road == "Renmin East Road")
        let t = EnglishGuidance.sentence(distanceMeters: 300, action: "Turn right", assistantAction: "Enter the tunnel",
                                         road: "Renmin East Road")
        #expect(t.text == "In 300 metres, turn right onto Renmin East Road, then enter the tunnel.")
        #expect(EnglishGuidance.distanceText(1_400) == "1.4 kilometres")
        #expect(EnglishGuidance.distanceText(2_000) == "2 kilometres")
        #expect(EnglishGuidance.distanceText(1_000) == "1 kilometre")
        #expect(EnglishGuidance.distanceText(999) == "999 metres")
    }

    @Test("T-095e F-26 §5 item 8 special cases: empty action, no road, Chinese road, Chinese action, arrival")
    func row11() {
        #expect(EnglishGuidance.sentence(distanceMeters: 120, action: "", assistantAction: nil, road: "Qinglv Road").text
                == "In 120 metres, continue on Qinglv Road.")
        #expect(EnglishGuidance.sentence(distanceMeters: 120, action: nil, assistantAction: nil, road: nil).text
                == "In 120 metres, continue.")
        let han = EnglishGuidance.sentence(distanceMeters: 300, action: "", assistantAction: nil, road: "人民东路")
        #expect(han.text == "In 300 metres, continue on Ren Min Dong Lu.")
        #expect(han.hanFields == ["road"] && !Pinyin.hasHan(han.text))
        let action = EnglishGuidance.sentence(distanceMeters: 300, action: "右转", assistantAction: "进入隧道", road: "G4")
        #expect(action.text == "In 300 metres, continue on G4.")
        #expect(action.hanFields == ["action"])
        #expect(EnglishGuidance.sentence(distanceMeters: 50, action: "Turn left", assistantAction: "Arrival at destination",
                                         road: "X").text == "In 50 metres, you arrive at your destination.")
    }

    @Test("T-095e §5 item 9: pinyin under a shown name with Chinese characters; none for an English name")
    func pinyin() {
        #expect(Pinyin.subtitle("圆明新园") == "Yuan Ming Xin Yuan")
        #expect(Pinyin.subtitle("G4京港澳高速") == "G4 Jing Gang Ao Gao Su")
        #expect(Pinyin.subtitle("Zhuhai Railway Station") == nil)
    }
}
