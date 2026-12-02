import Synchronization
import Testing
@testable import NovaKit
@testable import NovaPorts
@testable import NovaTools

private final class FakeCamera: CameraFrameSource {
    let error: CameraError?
    let captures = Mutex(0)
    init(error: CameraError? = nil) { self.error = error }
    func captureStill() async throws -> JPEGImage {
        captures.withLock { $0 += 1 }
        if let error { throw error }
        return JPEGImage(data: [0xFF, 0xD8])
    }
}

/// Answers each question once `release(_:)` is called for it, so tests control the order.
private final class GatedVision: VisionPort {
    private let gates = Mutex<[String: CheckedContinuation<VisionAnswer, Never>]>([:])
    let asked = Mutex<[String]>([])
    func ask(_ question: String, image: JPEGImage) async -> VisionAnswer {
        await withCheckedContinuation { c in
            gates.withLock { $0[question] = c }
            asked.withLock { $0.append(question) }
        }
    }
    func waiting(_ question: String) -> Bool { gates.withLock { $0[question] != nil } }
    func release(_ question: String, _ answer: VisionAnswer) {
        gates.withLock { $0.removeValue(forKey: question) }?.resume(returning: answer)
    }
}

private struct FixedVision: VisionPort {
    let answer: VisionAnswer
    func ask(_ question: String, image: JPEGImage) async -> VisionAnswer { answer }
}

private func until(_ condition: @Sendable () -> Bool) async {
    for _ in 0..<2_000 where !condition() { await Task.yield() }
}

@Suite("T-071a F-20a camera question handler")
struct CameraQuestionHandlerTests {
    @Test("An answer comes back with the time the frame was taken")
    func answers() async {
        let clock = ManualClock(start: NovaInstant(milliseconds: 5_000))
        let handler = CameraQuestionHandler(camera: FakeCamera(), vision: FixedVision(answer: .answer("前面是一辆白色轿车。")),
                                            clock: clock, pack: .zh)
        let r = await handler.execute(call("describe_camera_view", ["question": "前面是什么"]))
        #expect(r.ok)
        #expect(r.data["answer"] == .string("前面是一辆白色轿车。"))
        #expect(r.data["seen_at_ms"] == .int(5_000))
    }

    @Test("F-20a §8: no key, permission, camera and auth failures map to their codes; nothing is claimed")
    func failures() async {
        let clock = ManualClock()
        let cases: [(CameraQuestionHandler, ToolErrorCode)] = [
            (CameraQuestionHandler(camera: FakeCamera(), vision: nil, clock: clock, pack: .zh), .notConfigured),
            (CameraQuestionHandler(camera: FakeCamera(error: .permissionDenied),
                                   vision: FixedVision(answer: .answer("x")), clock: clock, pack: .zh), .cameraPermissionDenied),
            (CameraQuestionHandler(camera: FakeCamera(error: .unavailable),
                                   vision: FixedVision(answer: .answer("x")), clock: clock, pack: .zh), .cameraUnavailable),
            (CameraQuestionHandler(camera: FakeCamera(), vision: FixedVision(answer: .notConfigured), clock: clock, pack: .zh),
             .notConfigured),
            (CameraQuestionHandler(camera: FakeCamera(), vision: FixedVision(answer: .authFailed), clock: clock, pack: .zh),
             .authFailed),
            (CameraQuestionHandler(camera: FakeCamera(), vision: FixedVision(answer: .failed), clock: clock, pack: .zh),
             .visionFailed),
            (CameraQuestionHandler(camera: FakeCamera(), vision: FixedVision(answer: .busy), clock: clock, pack: .zh),
             .visionBusy),
        ]
        for (handler, code) in cases {
            let r = await handler.ask("前面是什么")
            #expect(!r.ok)
            #expect(r.code == code)
            #expect(r.data["answer"] == nil)
        }
    }

    @Test("No key: the camera is not even asked for a frame (no image without a usable backend)")
    func noKeyNoCapture() async {
        let camera = FakeCamera()
        let handler = CameraQuestionHandler(camera: camera, vision: nil, clock: ManualClock(), pack: .zh)
        _ = await handler.ask("前面是什么")
        #expect(camera.captures.withLock { $0 } == 0)
    }

    @Test("8 s deadline: a slow backend gives VISION_BUSY (F-20a §14 item 4), never a guess")
    func deadline() async {
        let clock = ManualClock()
        let vision = GatedVision()
        let handler = CameraQuestionHandler(camera: FakeCamera(), vision: vision, clock: clock, pack: .zh)
        async let r = handler.ask("前面是什么")
        await until { vision.waiting("前面是什么") && clock.pendingSleepers == 1 }
        clock.advance(by: .seconds(8))
        let result = await r
        #expect(result.code == .visionBusy)
        vision.release("前面是什么", .answer("late"))
    }

    @Test("F-20a §10 row 7: a second question cancels the first; only the second answer is returned")
    func supersede() async {
        let clock = ManualClock()
        let vision = GatedVision()
        let handler = CameraQuestionHandler(camera: FakeCamera(), vision: vision, clock: clock, pack: .zh)
        async let first = handler.ask("一")
        await until { vision.waiting("一") }
        async let second = handler.ask("二")
        await until { vision.waiting("二") }
        vision.release("二", .answer("第二个答案"))
        vision.release("一", .answer("第一个答案"))
        let (a, b) = await (first, second)
        #expect(a.code == .superseded)
        #expect(b.data["answer"] == .string("第二个答案"))
    }

    @Test("Closing the window drops the answer in flight")
    func cancelOnClose() async {
        let vision = GatedVision()
        let handler = CameraQuestionHandler(camera: FakeCamera(), vision: vision, clock: ManualClock(), pack: .zh)
        async let r = handler.ask("前面是什么")
        await until { vision.waiting("前面是什么") }
        await handler.cancel()
        vision.release("前面是什么", .answer("x"))
        #expect(await r.code == .superseded)
    }

    @Test("T-096d F-27 §4 item 5: English pack: a Chinese answer goes back once with the pack's reason; zh never")
    func englishAnswerAskedAgain() async {
        let en = ScriptedVision([.answer("前面是一辆白色轿车。"), .answer("A white car is ahead.")])
        let r = await CameraQuestionHandler(camera: FakeCamera(), vision: en, clock: ManualClock(), pack: .en).ask("What is ahead?")
        #expect(r.data["answer"] == .string("A white car is ahead."))
        #expect(en.asked.withLock { $0 } == ["What is ahead?", LanguagePack.en.prompt.visionLanguage(question: "What is ahead?")])
        // Still Chinese the second time: used as it is (once only). A failed second ask keeps the first answer.
        let twice = ScriptedVision([.answer("白车"), .answer("还是白车")])
        final class Ids: @unchecked Sendable { let all = Mutex<[String]>([]) }
        let hanOut = Ids()
        let r2 = await CameraQuestionHandler(camera: FakeCamera(), vision: twice, clock: ManualClock(), pack: .en,
                                             onHanOut: { id in hanOut.all.withLock { $0.append(id) } }).ask("q")
        #expect(r2.data["answer"] == .string("还是白车") && twice.asked.withLock { $0.count } == 2)
        // T-096d review: the answer still Chinese after the re-ask is a `han-out kind=model` record line.
        #expect(hanOut.all.withLock { $0 } == ["prompt.vision"])
        let failed = ScriptedVision([.answer("白车"), .failed])
        let r3 = await CameraQuestionHandler(camera: FakeCamera(), vision: failed, clock: ManualClock(), pack: .en).ask("q")
        #expect(r3.data["answer"] == .string("白车"))
        let zh = ScriptedVision([.answer("白车")])
        _ = await CameraQuestionHandler(camera: FakeCamera(), vision: zh, clock: ManualClock(), pack: .zh).ask("前面是什么")
        #expect(zh.asked.withLock { $0.count } == 1)
    }

    @Test("T-096d F-27 §5 item 5: the English vision prompts have no Chinese characters; the zh ones are today's words")
    func visionPromptSweep() {
        let en = LanguagePack.en.prompt
        for text in [en.vision, en.visionTap, en.visionLanguage(question: "What is ahead?")] {
            #expect(!LanguagePack.hasHan(text), "\(text)")
        }
        #expect(LanguagePack.zh.prompt.vision == "只根据图片回答，看不清就说看不清，不要猜。用一两句中文口语回答。")
        #expect(LanguagePack.zh.prompt.visionTap == "画面里有什么？请简短描述。")
    }
}

/// Answers in order, recording each question.
private final class ScriptedVision: VisionPort {
    let answers: Mutex<[VisionAnswer]>
    let asked = Mutex<[String]>([])
    init(_ answers: [VisionAnswer]) { self.answers = Mutex(answers) }
    func ask(_ question: String, image: JPEGImage) async -> VisionAnswer {
        asked.withLock { $0.append(question) }
        return answers.withLock { $0.isEmpty ? .failed : $0.removeFirst() }
    }
}

