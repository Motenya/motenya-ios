import Foundation

/// One widget API route, relative to `{base}/v1/widgets/{widgetId}/`.
struct Endpoint: Sendable {
    enum Method: String, Sendable {
        case get = "GET"
        case post = "POST"
    }

    enum Body: Sendable {
        case none
        case json(any Encodable & Sendable)
        case file(FileUpload)
    }

    let method: Method
    /// Path segments after the widget id, each percent-encoded when the URL is built.
    let path: [String]
    var query: [URLQueryItem] = []
    var body: Body = .none
    /// Whether the caller's `Authorization` goes with it (search goes without, as on the web).
    var sendsCredential = true
}

extension Endpoint {
    static let config = Endpoint(method: .get, path: ["config"])

    static func search(query: String, language: String) -> Endpoint {
        Endpoint(
            method: .get,
            path: ["search"],
            query: [URLQueryItem(name: "q", value: query), URLQueryItem(name: "lang", value: language)],
            sendsCredential: false
        )
    }

    /// Same caller rules as search: no credential.
    static func article(_ id: String) -> Endpoint {
        Endpoint(method: .get, path: ["articles", id], sendsCredential: false)
    }

    static func createTicket(_ input: NewTicketInput) -> Endpoint {
        Endpoint(method: .post, path: ["tickets"], body: .json(input))
    }

    static func tickets(after cursor: String?) -> Endpoint {
        Endpoint(method: .get, path: ["tickets"], query: cursor.map { [URLQueryItem(name: "after", value: $0)] } ?? [])
    }

    static func ticket(_ number: Int) -> Endpoint {
        Endpoint(method: .get, path: ["tickets", String(number)])
    }

    static func reply(to number: Int, _ input: ReplyInput) -> Endpoint {
        Endpoint(method: .post, path: ["tickets", String(number), "replies"], body: .json(input))
    }

    static func solve(_ number: Int) -> Endpoint {
        Endpoint(method: .post, path: ["tickets", String(number), "solve"])
    }

    static let unread = Endpoint(method: .get, path: ["unread"])

    static func upload(_ file: FileUpload) -> Endpoint {
        Endpoint(method: .post, path: ["attachments"], body: .file(file))
    }

    static func attachment(_ id: String) -> Endpoint {
        Endpoint(method: .get, path: ["attachments", id])
    }

    static let forgetVisitor = Endpoint(method: .post, path: ["visitor", "forget"])

    static func identify(_ input: IdentifyInput) -> Endpoint {
        Endpoint(method: .post, path: ["identify"], body: .json(input))
    }

    static let endSession = Endpoint(method: .post, path: ["session", "end"])

    static func startChat(_ input: ChatInput) -> Endpoint {
        Endpoint(method: .post, path: ["chats"], body: .json(input))
    }

    static func chatEmail(_ input: ChatEmailInput) -> Endpoint {
        Endpoint(method: .post, path: ["chat", "email"], body: .json(input))
    }

    static func registerPushDevice(_ input: PushDeviceInput) -> Endpoint {
        Endpoint(method: .post, path: ["push", "devices"], body: .json(input))
    }

    static func removePushDevice(_ input: PushTokenInput) -> Endpoint {
        Endpoint(method: .post, path: ["push", "devices", "remove"], body: .json(input))
    }

    static let availability = Endpoint(method: .get, path: ["availability"])
    static let chatSocketTicket = Endpoint(method: .post, path: ["chat", "socket"])
}
