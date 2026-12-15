import Foundation

/// The languages the SDK's own strings come in.
enum UILanguage: String, Sendable, CaseIterable {
    case en, ro, de, fr, es, it, pt, hu, bg
}

enum LanguageResolver {
    /// The language for content and for tickets/chats: the host app's choice, else the first of the
    /// device's languages the KB has (as the KB spells it), else the KB's default.
    static func contentLanguage(explicit: String?, preferred: [String], kbLanguages: [String], kbDefault: String) -> String {
        if let explicit { return explicit }
        for candidate in preferred {
            if let match = kbLanguages.first(where: { base($0) == base(candidate) }) { return match }
        }
        return kbDefault
    }

    /// The SDK's strings follow the content language when they exist in it; English otherwise.
    static func uiLanguage(for language: String) -> UILanguage {
        UILanguage(rawValue: base(language)) ?? .en
    }

    /// The KB's name in `language`, else in its default language, else its first.
    static func kbName(in config: WidgetConfig, language: String) -> String {
        let names = config.kb.names
        return names.first { base($0.language) == base(language) }?.name
            ?? names.first { $0.language == config.kb.defaultLanguage }?.name
            ?? names.first?.name
            ?? ""
    }

    /// `ro-RO`, `ro_RO`, `RO` → `ro`.
    static func base(_ code: String) -> String {
        String(code.split(whereSeparator: { $0 == "-" || $0 == "_" }).first ?? "").lowercased()
    }
}
