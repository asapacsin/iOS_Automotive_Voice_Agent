import Foundation
import Testing
import NovaKit
import NovaPorts
@testable import NovaRealtime

/// F-26 §5 item 4a (T-095b): her voice per app language. Rows 22 and 26 themselves need a paid model call or a
/// device run (NOT_RUN / NOT_VERIFIED); these check what the app sends for them.
@Suite("T-095b F-26 voice")
struct EnglishVoiceTests {
    static func session(_ language: AppLanguage) -> [String: JSONValue] {
        var config = SessionConfig(model: "qwen-audio-3.1-realtime-flash", systemInstruction: "x", tools: [])
        config.appLanguage = language
        guard case .object(let o) = QwenRealtimeCodec.sessionUpdate(config), case .object(let s)? = o["session"] else { return [:] }
        return s
    }

    @Test("T-095b F-26 row 22: qwen-audio-3.1-realtime-flash in English mode is set up with the chosen English voice Ava_v3.1")
    func row22() {
        #expect(Self.session(.en)["voice"] == "Ava_v3.1")
        #expect(Self.session(.zh)["voice"] == "longanqian_v3.1")
        #expect(QwenRealtimeCodec.voice(.en) == QwenRealtimeCodec.englishVoice)
    }

    @Test("T-095b F-26 row 26: English with Gemini keeps Aoede; with Qwen-Audio the English voice")
    func row26() {
        var config = SessionConfig(systemInstruction: "x", tools: [])
        config.appLanguage = .en
        let setup = GeminiCodec.setup(config, resume: nil)
        let text = String(decoding: (try? JSONValue.canonicalEncoder().encode(setup)) ?? Data(), as: UTF8.self)
        #expect(text.contains("\"voiceName\":\"Aoede\""))
        #expect(Self.session(.en)["voice"] == "Ava_v3.1")
    }
}
