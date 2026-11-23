import Foundation

/// The caller's identity, as sent in `Authorization`.
enum Credential: Sendable, Equatable {
    /// An identified session; takes precedence over a visitor token.
    case session(String)
    /// An anonymous visitor's token.
    case visitor(String)

    var authorizationValue: String {
        switch self {
        case .session(let token): "Session \(token)"
        case .visitor(let token): "Visitor \(token)"
        }
    }
}

enum HeaderName {
    static let appKey = "X-Motenya-App-Key"
    static let filename = "X-Motenya-Filename"
    static let authorization = "Authorization"
    static let contentType = "Content-Type"
    static let accept = "Accept"
    static let retryAfter = "Retry-After"
}

/// Builds `URLRequest`s for the widget API. Never sets `Origin`: the API tells apps from websites by
/// its absence (and the app key).
struct RequestBuilder: Sendable {
    let configuration: MotenyaConfiguration

    func request(for endpoint: Endpoint, credential: Credential?) throws -> URLRequest {
        var request = URLRequest(url: try url(path: endpoint.path, query: endpoint.query))
        request.httpMethod = endpoint.method.rawValue
        request.httpShouldHandleCookies = false
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.setValue("application/json", forHTTPHeaderField: HeaderName.accept)
        request.setValue(configuration.appKey, forHTTPHeaderField: HeaderName.appKey)
        if endpoint.sendsCredential, let credential {
            request.setValue(credential.authorizationValue, forHTTPHeaderField: HeaderName.authorization)
        }
        switch endpoint.body {
        case .none:
            break
        case .json(let value):
            request.setValue("application/json", forHTTPHeaderField: HeaderName.contentType)
            request.httpBody = try JSONEncoder().encode(value)
        case .file(let file):
            request.setValue(file.contentType.isEmpty ? "application/octet-stream" : file.contentType, forHTTPHeaderField: HeaderName.contentType)
            request.setValue(PercentEncoding.uriComponent(file.filename), forHTTPHeaderField: HeaderName.filename)
            request.httpBody = file.data
        }
        return request
    }

    /// The chat WebSocket for a single-use ticket: `wss://…/chat?ticket=…`, with the app key.
    func chatSocketRequest(ticket: String) throws -> URLRequest {
        let httpURL = try url(path: ["chat"], query: [URLQueryItem(name: "ticket", value: ticket)])
        guard var components = URLComponents(url: httpURL, resolvingAgainstBaseURL: false) else {
            throw MotenyaError.invalidConfiguration(reason: "baseURL")
        }
        components.scheme = components.scheme == "http" ? "ws" : "wss"
        guard let socketURL = components.url else { throw MotenyaError.invalidConfiguration(reason: "baseURL") }
        var request = URLRequest(url: socketURL)
        request.setValue(configuration.appKey, forHTTPHeaderField: HeaderName.appKey)
        return request
    }

    private func url(path: [String], query: [URLQueryItem]) throws -> URL {
        guard var components = URLComponents(url: configuration.baseURL, resolvingAgainstBaseURL: false) else {
            throw MotenyaError.invalidConfiguration(reason: "baseURL")
        }
        let segments = ["v1", "widgets", configuration.widgetId] + path
        components.percentEncodedPath = components.percentEncodedPath + "/" + segments.map(PercentEncoding.uriComponent).joined(separator: "/")
        if !query.isEmpty {
            // `URLQueryItem` leaves `+` alone, which servers read as a space.
            components.percentEncodedQueryItems = query.map {
                URLQueryItem(name: PercentEncoding.uriComponent($0.name), value: $0.value.map(PercentEncoding.uriComponent))
            }
        }
        guard let url = components.url else { throw MotenyaError.invalidConfiguration(reason: "baseURL") }
        return url
    }
}

enum PercentEncoding {
    /// JavaScript's `encodeURIComponent` set: ASCII letters, digits and `-_.!~*'()` stay as they are.
    private static let unreserved: CharacterSet = {
        var set = CharacterSet()
        set.insert(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.!~*'()")
        return set
    }()

    static func uriComponent(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? value
    }
}
