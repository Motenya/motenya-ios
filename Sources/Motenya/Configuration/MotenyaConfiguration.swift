import Foundation

/// The widget the SDK talks to, as given to `Motenya.configure(…)`, validated.
struct MotenyaConfiguration: Sendable, Equatable {
    let widgetId: String
    /// Public, but still never logged.
    let appKey: String
    /// No trailing slash.
    let baseURL: URL
    /// The language the host app asked for; nil = the device's.
    let language: String?

    init(widgetId: String, appKey: String, baseURL: URL, language: String?) throws(MotenyaError) {
        let widgetId = widgetId.trimmingCharacters(in: .whitespacesAndNewlines)
        let appKey = appKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !widgetId.isEmpty else { throw .invalidConfiguration(reason: "widgetId is empty") }
        guard !appKey.isEmpty else { throw .invalidConfiguration(reason: "appKey is empty") }
        guard Self.isAllowed(baseURL) else {
            throw .invalidConfiguration(reason: "baseURL must be https (http only for localhost)")
        }
        self.widgetId = widgetId
        self.appKey = appKey
        self.baseURL = Self.withoutTrailingSlash(baseURL)
        let language = language?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.language = language?.isEmpty == false ? language : nil
    }

    /// TLS only; plain http is allowed for a local test server.
    static func isAllowed(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased(), !host.isEmpty else { return false }
        if scheme == "https" { return true }
        return scheme == "http" && (host == "localhost" || host == "127.0.0.1")
    }

    private static func withoutTrailingSlash(_ url: URL) -> URL {
        var text = url.absoluteString
        while text.hasSuffix("/") { text.removeLast() }
        return URL(string: text) ?? url
    }
}

public extension Motenya {
    /// `https://widget.motenya.app`, the default.
    nonisolated static let productionBaseURL = URL(staticString: "https://widget.motenya.app")
    /// `https://widget.motenya.ro`, the development environment.
    nonisolated static let developmentBaseURL = URL(staticString: "https://widget.motenya.ro")
}

extension URL {
    /// A URL from a literal known to be valid at compile time.
    init(staticString: StaticString) {
        guard let url = URL(string: "\(staticString)") else {
            preconditionFailure("Invalid URL literal")
        }
        self = url
    }
}
