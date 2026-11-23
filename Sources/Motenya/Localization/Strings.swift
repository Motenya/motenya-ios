import Foundation

/// The SDK's UI strings in one language, from `Resources/<lang>.lproj/Localizable.strings` (wording
/// mirrors motenya-widget `src/ui/i18n.ts`). The language is the SDK's choice, not the device's, so
/// strings are looked up in that `.lproj` explicitly.
struct Strings: Sendable {
    let language: UILanguage
    private let table: [String: String]

    init(_ language: UILanguage) {
        self.language = language
        table = Self.loadTable(language)
    }

    func text(_ key: String) -> String {
        table[key] ?? key
    }

    private func format(_ key: String, _ arguments: any CVarArg...) -> String {
        String(format: text(key), locale: Locale(identifier: language.rawValue), arguments: arguments)
    }

    private static func loadTable(_ language: UILanguage) -> [String: String] {
        guard
            let url = Bundle.module.url(forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: language.rawValue),
            let table = NSDictionary(contentsOf: url) as? [String: String]
        else { return [:] }
        return table
    }

    // MARK: Formatted

    func noResults(_ query: String) -> String { format("search.noResults", query) }
    func requestNumber(_ number: Int) -> String { format("request.number", number) }
    func typing(_ name: String) -> String { format("chat.typing", name) }
    func removeFile(_ name: String) -> String { format("files.remove", name) }
    func download(_ name: String) -> String { format("files.download", name) }

    /// `weekday` already localized; `timezone` only when it differs from the device's.
    func backAt(weekday: String, time: String, timezone: String?) -> String {
        guard let timezone else { return format("chat.backAt", weekday, time) }
        return format("chat.backAtZone", weekday, time, timezone)
    }

    func status(_ status: TicketStatus) -> String {
        text("status.\(status.rawValue)")
    }

    /// 0 = Sunday, in this language.
    func weekday(_ day: Int) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: language.rawValue)
        let symbols = formatter.standaloneWeekdaySymbols ?? []
        return symbols.indices.contains(day) ? symbols[day] : ""
    }
}
