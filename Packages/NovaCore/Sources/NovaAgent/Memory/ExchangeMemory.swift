import NovaKit

/// F-09b §6 (T-016p): the last completed exchanges of the conversation, in memory only (I-7: never written to disk,
/// never logged). A new session started without a resumption handle within 30 minutes gets them as one silent note.
/// Pure.
public struct ExchangeMemory: Sendable {
    /// F-09b §15 item 1 (T-031y): the summary note template.
    public static func summaryLine(driver: String, reply: String, tools: [String], language: AppLanguage = .zh) -> String {
        Phrasebook.summaryLine(driver: driver, reply: reply, tools: tools).text(language)
    }

    public static func summaryText(_ lines: String, language: AppLanguage = .zh) -> String {
        Phrasebook.summary(lines).text(language)
    }

    public static let capacity = 6
    public static let maxCharacters = 60
    public static let window = NovaDuration.seconds(30 * 60)

    private var kept: [ConversationExchange] = []
    private var lastAt: NovaInstant?

    public init() {}

    public var count: Int { kept.count }

    /// §6 item 1: each text cut to 60 characters; only the last 6 are kept. An exchange after 30 minutes of none
    /// starts afresh (§6 item 3).
    public mutating func add(_ e: ConversationExchange, at now: NovaInstant) {
        if let lastAt, now - lastAt > Self.window { kept = [] }
        kept.append(ConversationExchange(driver: String(e.driver.prefix(Self.maxCharacters)),
                                         reply: String(e.reply.prefix(Self.maxCharacters)), tools: e.tools))
        if kept.count > Self.capacity { kept.removeFirst(kept.count - Self.capacity) }
        lastAt = now
    }

    /// §6 item 3: 结束对话 (and app restart, which starts empty).
    public mutating func clear() {
        kept = []
        lastAt = nil
    }

    /// §6 item 2: the note for a new session without a handle; nil when nothing is kept or the last exchange is
    /// older than 30 minutes (which also drops what is kept).
    public mutating func summary(at now: NovaInstant, language: AppLanguage = .zh) -> SessionSummary? {
        guard let lastAt, !kept.isEmpty else { return nil }
        let age = now - lastAt
        guard age <= Self.window else {
            clear()
            return nil
        }
        let lines = kept.map { e -> String in
            Self.summaryLine(driver: e.driver, reply: e.reply, tools: e.tools, language: language)
        }
        let text = Self.summaryText(lines.joined(separator: LanguagePack.of(language).note.partSeparator), language: language)
        return SessionSummary(text: text, exchanges: kept.count, ageS: Int(age.milliseconds / 1000))
    }
}
