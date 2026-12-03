import NovaKit

/// Local interception of listening-control phrases (F-02 §6), ported from `A/voice/ListeningIntent.kt`
/// (evidence batch 1, commit 9c53929). Whole utterances only: 「关闭小诺」 sleeps, 「关闭导航」 does not.
///
/// Precedence, highest first: a task command → model; sleep phrases; shut-up phrases; contextual
/// phrases (「不用了」「没事了」) sleep only when no picker is open and no task pends. 「算了」「取消」
/// are in no set, so they always reach the model.
///
/// F-27 §4 item 3 (T-096f): the phrases come from the packs' `listen.*` lists (`phrases.json`), with the lists of every
/// pack in `alsoUnderstands`, so in English mode 「别说了」 still stops her.
public enum ListeningIntent: String, Sendable, Hashable, CaseIterable {
    case shutUp, goToSleep, passToModel

    public struct Context: Sendable, Hashable {
        /// A destination or route list waits for the driver's choice.
        public var pickerOpen: Bool
        /// A tool is still running or its result has not been answered yet.
        public var taskPending: Bool
        public init(pickerOpen: Bool = false, taskPending: Bool = false) {
            self.pickerOpen = pickerOpen
            self.taskPending = taskPending
        }
    }

    /// The phrase lists of a pack and of every pack in its `alsoUnderstands`, normalised (entries are written as said,
    /// 「go to sleep」「that's all」; matching compares `normalise`d text).
    public struct Phrases: Sendable, Hashable {
        public let sleep: Set<String>
        /// F-08 §14 item 5: the stop set plus the transcript check's own extra phrases (`listen.shutUp` holds both).
        public let shutUp: Set<String>
        /// Could also mean "cancel this task"; they end listening only when no task could consume them.
        public let contextual: Set<String>
        public let politeSuffixes: [String]
        public let politePrefixes: [String]
        public let fillers: Set<Character>

        /// `pack` and the packs it also understands.
        public init(_ pack: LanguagePack) {
            self.init(packs: [pack] + pack.alsoUnderstands.compactMap { LanguagePack.all[$0] })
        }

        init(packs: [LanguagePack]) {
            func set(_ list: (LanguagePack) -> [String]) -> Set<String> { Set(packs.flatMap(list).map(normalise)) }
            func ordered(_ list: (LanguagePack) -> [String]) -> [String] {
                var out: [String] = []
                for item in packs.flatMap(list).map(normalise) where !out.contains(item) { out.append(item) }
                return out
            }
            sleep = set { $0.listen.sleep }
            shutUp = set { $0.listen.shutUp }
            contextual = set { $0.listen.contextual }
            politeSuffixes = ordered { $0.listen.politeSuffixes }
            politePrefixes = ordered { $0.listen.politePrefixes }
            fillers = Set(packs.map(\.listen.fillers).joined())
        }

        /// Every pack's phrases, for the parts that classify without a pack of their own (the barge-in and post-stop
        /// checks). Both packs understand each other today, so this equals `Phrases(.zh)` and `Phrases(.en)`.
        public static let understood = Phrases(packs: LanguagePack.all.keys.sorted().compactMap { LanguagePack.all[$0] })
    }

    static var shutUpPhrases: Set<String> { Phrases.understood.shutUp }
    static var fillers: Set<Character> { Phrases.understood.fillers }

    public static func classify(_ utterance: String, context: Context = Context(),
                                phrases: Phrases = .understood) -> ListeningIntent {
        let phrase = normalise(utterance)
        if phrase.isEmpty { return .passToModel }
        if matches(phrase, phrases.sleep, phrases) { return .goToSleep }
        if matches(phrase, phrases.shutUp, phrases) { return .shutUp }
        if matches(phrase, phrases.contextual, phrases) {
            return context.pickerOpen || context.taskPending ? .passToModel : .goToSleep
        }
        return .passToModel
    }

    /// A user turn that counts as activity for the inactivity timer; 「嗯」 or noise does not.
    public static func isMeaningful(_ utterance: String, phrases: Phrases = .understood) -> Bool {
        let p = normalise(utterance)
        return p.count >= 2 && p.contains { !phrases.fillers.contains($0) }
    }

    /// Also tries the phrase with a leading address / trailing courtesy removed (「小诺，别听了吧」).
    static func matches(_ phrase: String, _ set: Set<String>, _ phrases: Phrases = .understood) -> Bool {
        if set.contains(phrase) { return true }
        let politePrefixes = phrases.politePrefixes, politeSuffixes = phrases.politeSuffixes
        var p = phrase
        if let prefix = politePrefixes.first(where: { p.hasPrefix($0) && p.count > $0.count }) {
            p = String(p.dropFirst(prefix.count))
        }
        if set.contains(p) { return true }
        for _ in 0..<2 {
            if politeSuffixes.contains(where: { p.hasSuffix($0) && p.count > $0.count && set.contains(String(p.dropLast($0.count))) }) {
                return true
            }
            if let suffix = politeSuffixes.first(where: { p.hasSuffix($0) && p.count > $0.count }) {
                p = String(p.dropLast(suffix.count))
            }
            if set.contains(p) { return true }
        }
        return false
    }

    /// Lower-cased letters and digits only (`’` and `'` dropped).
    static func normalise(_ text: String) -> String {
        String(text.lowercased().filter { $0.isLetter || $0.isNumber })
    }
}
