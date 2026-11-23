import Foundation

/// What every screen shares once the widget's config is loaded.
struct SupportContext: Sendable {
    let runtime: MotenyaRuntime
    let config: WidgetConfig
    /// Sent with searches, tickets and chats.
    let language: String
    let strings: Strings
    /// Team messages are shown under it.
    let kbName: String

    init(runtime: MotenyaRuntime, config: WidgetConfig) {
        self.runtime = runtime
        self.config = config
        language = LanguageResolver.contentLanguage(
            explicit: runtime.configuration.language,
            preferred: runtime.preferredLanguages(),
            kbLanguages: config.kb.names.map(\.language),
            kbDefault: config.kb.defaultLanguage
        )
        strings = Strings(LanguageResolver.uiLanguage(for: language))
        kbName = LanguageResolver.kbName(in: config, language: language)
    }

    var api: APIClient { runtime.api }
    var locale: Locale { Locale(identifier: strings.language.rawValue) }
}

/// A screen's main content.
enum Loadable<Value: Sendable>: Sendable {
    case loading
    case loaded(Value)
    case failed(MotenyaError)

    var value: Value? {
        if case .loaded(let value) = self { return value }
        return nil
    }
}

extension Loadable: Equatable where Value: Equatable {}
