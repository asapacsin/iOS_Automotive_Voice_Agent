import Testing
@testable import NovaKit
@testable import NovaPorts
@testable import NovaVoice

/// F-08 §18 (T-022f): with 「可以打断她」 on, her voice ends as soon as the driver's voice is heard (300 ms of speech),
/// without waiting for words, the driver bar, the settle window or Voice ID.
@Suite("T-022f F-08 §18 her voice ends on the driver's voice")
struct BargeInStopOnVoiceTests {
    /// A shadow with her reply playing; `frames` of quiet first (0: right after the engine started).
    func shadow(on: Bool, quiet frames: Int = 400) -> BargeInShadow {
        var s = BargeInShadow()
        s.stopOnVoice = on
        s.herWords("珠海有很多好玩的地方")
        for _ in 0..<frames { s.frame([], peakDb: 50, speechProbability: 0.1, muteReason: .reply) }
        return s
    }

    /// Feeds `frames` of speech at `p` and `peakDb` after a start, collecting the events.
    func speak(_ s: inout BargeInShadow, frames: Int, p: Double?, peakDb: Int = 60,
               mute: MuteReason = .reply) -> [BargeInShadow.Event] {
        s.frame([.speechStarted(sentToModel: false)], peakDb: peakDb, speechProbability: p, muteReason: mute)
        var events = s.takeEvents()
        for _ in 0..<frames {
            s.frame([.audio(.silence)], peakDb: peakDb, speechProbability: p, muteReason: mute)
            events += s.takeEvents()
        }
        return events
    }

    @Test("§18 row 1: 300 ms of voice stops her, quiet (below the driver bar), right after the engine start, no words")
    func stopsOnVoice() {
        var s = shadow(on: true, quiet: 0)
        let events = speak(&s, frames: 30, p: 0.9, peakDb: 55)
        #expect(events == [.started(id: 1, candidate: true), .early(id: 1), .wouldStop(id: 1)])
        #expect(s.takeLogs() == ["wouldStopAt 1 ms=300 by=voice"])
    }

    @Test("§18 row 3: under 300 ms, or the classifier below 0.7, or none: not stopped")
    func notAVoice() {
        var short = shadow(on: true)
        #expect(!speak(&short, frames: 29, p: 0.9).contains(.wouldStop(id: 1)))
        var music = shadow(on: true)
        #expect(!speak(&music, frames: 100, p: 0.69).contains(.wouldStop(id: 1)))
        var none = shadow(on: true)
        #expect(!speak(&none, frames: 100, p: nil).contains(.wouldStop(id: 1)))
    }

    @Test("§18 row 3: guidance or her echo tail is no candidate; only her reply playing counts")
    func onlyHerReply() {
        var guidance = shadow(on: true)
        #expect(speak(&guidance, frames: 100, p: 0.9, mute: .guidance) == [.started(id: 1, candidate: false)])
        var tail = shadow(on: true)
        #expect(speak(&tail, frames: 100, p: 0.9, mute: .echoTail) == [.started(id: 1, candidate: false)])
    }

    @Test("§18 row 5: setting off: the §17 check, so a quiet voice with no words never stops her")
    func offIsSeventeen() {
        var s = shadow(on: false)
        let events = speak(&s, frames: 100, p: 0.9, peakDb: 55)
        #expect(!events.contains(.wouldStop(id: 1)) && !events.contains(.early(id: 1)))
    }

    @Test("§18 row 1: BargeInLive on the shadow's events: stop, the utterance from its onset sent, rest adopted")
    func liveStops() throws {
        var s = shadow(on: true)
        var live = BargeInLive()
        _ = live.setEnabled(true)
        let start: [UplinkGateOutput] = [.speechStarted(sentToModel: false)]
        s.frame(start, peakDb: 60, speechProbability: 0.9, muteReason: .reply)
        var steps = [live.frame(start, events: s.takeEvents(), guidancePlaying: false)]
        var sent: [PCMFrame16k] = []
        for i in 0..<30 {
            let audio = try #require(PCMFrame16k(samples: Array(repeating: Int16(i + 1), count: 160)))
            sent.append(audio)
            s.frame([.audio(audio)], peakDb: 60, speechProbability: 0.9, muteReason: .reply)
            steps.append(live.frame([.audio(audio)], events: s.takeEvents(), guidancePlaying: false))
        }
        let stop = try #require(steps.first { $0.actions.contains(.stop) })
        #expect(stop.adopt)
        // After the gate's own (not-sent) frame: the sent start, then every frame from the onset, in order.
        let i = try #require(stop.outputs.firstIndex(of: .speechStarted(sentToModel: true)))
        #expect(Array(stop.outputs[(i + 1)...]) == sent.map(UplinkGateOutput.audio))
        #expect(live.takeLogs().contains { $0.hasPrefix("bargeInStop 1 heldMs=") })
    }

    func step(_ actions: [BargeInAction], _ outputs: [UplinkGateOutput] = [], adopt: Bool = false) -> BargeInLive.Step {
        var s = BargeInLive.Step()
        s.actions = actions
        s.outputs = outputs
        s.adopt = adopt
        return s
    }

    @Test("§18 item 4: Voice ID pending: the stop acts now; what is sent waits for the whole verdict")
    func voiceIdDoesNotHoldTheStop() {
        var hold = SpeakerActionHold()
        hold.stopNow = true
        let stop = step([.stop], [.speechStarted(sentToModel: true), .audio(.silence)], adopt: true)
        let now = hold.step(stop, verdict: .pending, utterance: 1)
        #expect(now.actions == [.stop])
        #expect(now.outputs.isEmpty && !now.adopt)
        // An early check that does not accept never takes the stop back.
        #expect(!hold.early(.rejected, utterance: 1).actions.contains(.stop))
        // Accepted at the close: the utterance goes up.
        let released = hold.decided([.accepted], utterances: [1])
        #expect(released.outputs.first == .speechStarted(sentToModel: true) && released.adopt)
    }

    @Test("§18 item 4 / row 4: Voice ID rejects: she stays stopped, nothing of the utterance is sent")
    func rejectedStaysStopped() {
        var hold = SpeakerActionHold()
        hold.stopNow = true
        _ = hold.step(step([.stop], [.speechStarted(sentToModel: true), .audio(.silence)], adopt: true),
                      verdict: .pending, utterance: 1)
        let done = hold.decided([.rejected], utterances: [1])
        #expect(!done.actions.contains(.stop) && !done.adopt)
        #expect(done.outputs == [.speechStarted(sentToModel: false)])
        // Already rejected when the stop comes: the stop still acts, nothing is sent.
        var late = SpeakerActionHold()
        late.stopNow = true
        let out = late.step(step([.stop], [.speechStarted(sentToModel: true), .audio(.silence)], adopt: true),
                            verdict: .rejected, utterance: 2)
        #expect(out.actions == [.stop] && !out.adopt && out.outputs == [.speechStarted(sentToModel: false)])
    }

    @Test("§18 row 5: setting off: with the lock on the stop still waits for Voice ID (F-04b §6 item 9)")
    func offWaits() {
        var hold = SpeakerActionHold()
        let now = hold.step(step([.stop], [.speechStarted(sentToModel: true)], adopt: true), verdict: .pending, utterance: 1)
        #expect(now.actions.isEmpty)
    }
}
