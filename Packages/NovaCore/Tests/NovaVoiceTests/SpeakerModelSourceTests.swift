import Foundation
import NovaKit
import NovaVoice
import Testing

@Suite("T-013f F-04b speaker model source: bundle or install-time asset pack")
struct SpeakerModelSourceTests {
    @Test("F-04b row 19: a bundled model is used whatever the pack state")
    func bundleFirst() {
        for pack: SpeakerPackState in [.downloading, .failed, .unsupportedSystem, .downloaded(sha256: nil)] {
            #expect(SpeakerModelAvailability.resolve(bundlePresent: true, pack: pack) == .bundle)
        }
        #expect(SpeakerModelAvailability.bundle.usable)
        #expect(SpeakerModelAvailability.bundle.note(.zh) == nil)
    }

    @Test("F-04b row 20: no bundled model, downloaded pack with the pinned checksum is used")
    func packUsed() {
        let a = SpeakerModelAvailability.resolve(bundlePresent: false,
                                                 pack: .downloaded(sha256: SpeakerModelPin.sha256.uppercased()))
        #expect(a == .pack)
        #expect(a.usable)
        #expect(a.note(.zh) == nil)
    }

    @Test("F-04b row 21: wrong checksum, missing file, downloading, failed and old iOS are not usable")
    func notUsable() {
        let cases: [(SpeakerPackState, SpeakerModelAvailability, String)] = [
            (.downloaded(sha256: String(repeating: "0", count: 64)), .failed, "声纹模型下载失败"),
            (.downloaded(sha256: nil), .failed, "声纹模型下载失败"),
            (.downloading, .downloading, "声纹模型下载中"),
            (.failed, .failed, "声纹模型下载失败"),
            (.unsupportedSystem, .unsupportedSystem, "声纹锁定需要 iOS 26 或更新版本"),
        ]
        for (pack, expected, note) in cases {
            let a = SpeakerModelAvailability.resolve(bundlePresent: false, pack: pack)
            #expect(a == expected)
            #expect(!a.usable)
            #expect(a.note(.zh) == note)
            #expect(a.canRetry == (expected == .failed))
        }
    }

    @Test("F-04b row 21: lock on with the model downloading or failed stays locked (fails closed); never turns on new")
    func failsClosed() {
        // §16 item 6: the cohort's threshold; the profile needs no calibration.
        let enrolled = SpeakerProfile(embedding: [1, 0], modelName: "m", dimension: 2,
                                      enrolledAt: Date(timeIntervalSince1970: 0))
        let cohort = SpeakerCohortMeta(source: "synthetic", license: "test", model: "m", modelSha256: SpeakerModelPin.sha256,
                                       speakers: 4, dimension: 2, topN: 3, threshold: 1.1, eer: 0.1, trials: 4)
        #expect(SpeakerLockPolicy.threshold(switchOn: true, profile: enrolled, model: nil, cohort: cohort) == 1.1)
        #expect(SpeakerLockPolicy.threshold(switchOn: false, profile: enrolled, model: nil, cohort: cohort) == nil)
        #expect(SpeakerLockPolicy.requestOn(profile: enrolled, model: nil, cohort: cohort) == .modelUnavailable)
        #expect(SpeakerLockPolicy.threshold(switchOn: true, profile: nil, model: nil, cohort: cohort) == nil)
    }

    @Test("F-04b row 21: pin matches scripts/sherpa/models.sha256")
    func pinMatchesScript() throws {
        let path = #filePath.replacingOccurrences(of: "Packages/NovaCore/Tests/NovaVoiceTests/SpeakerModelSourceTests.swift",
                                                  with: "scripts/sherpa/models.sha256")
        let text = try String(contentsOfFile: path, encoding: .utf8)
        #expect(text.contains("\(SpeakerModelPin.sha256)  speaker/\(SpeakerModelPin.modelFile)"))
    }
}
