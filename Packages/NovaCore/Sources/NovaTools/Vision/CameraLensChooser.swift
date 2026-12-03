import NovaKit
import NovaPorts

/// F-20b §2: which lens a camera question is about, from its words. Naming neither side, or both, keeps
/// the lens the window shows now.
public enum CameraLensChooser {
    static let rearWords = LanguagePack.understood { $0.camera.rearWords }
    static let frontWords = LanguagePack.understood { $0.camera.frontWords }

    public static func choose(_ question: String, current: CameraLens) -> CameraLens {
        let rear = rearWords.contains { question.contains($0) }
        let front = frontWords.contains { question.contains($0) }
        switch (rear, front) {
        case (true, false): return .rearView
        case (false, true): return .frontView
        default: return current
        }
    }
}
