import Foundation

// What the widget API answers (mirrors motenya-widget `src/shared/config.ts`). Epoch-millisecond
// timestamps decode as `Date` (the decoder uses `.millisecondsSince1970`).

enum SupportMode: String, Decodable, Sendable {
    case tickets
    case chat
}

struct WidgetConfig: Decodable, Sendable, Equatable {
    struct KnowledgeBase: Decodable, Sendable, Equatable {
        struct Name: Decodable, Sendable, Equatable {
            let language: String
            let name: String
        }

        let defaultLanguage: String
        let names: [Name]
    }

    /// What the tenant set for this mobile app; null for websites (and from an older API).
    struct AppSettings: Decodable, Sendable, Equatable {
        /// Push notifications are on for this app.
        let push: Bool
        /// Replies to conversations started in this app are also emailed.
        let emailReplies: Bool
    }

    let kb: KnowledgeBase
    let supportUrl: URL?
    let mode: SupportMode
    let app: AppSettings?
    /// Whether customers may mark their requests resolved; absent from an older API.
    private let markSolved: Bool?

    /// Without app settings nothing is promised by email and nothing is pushed.
    var emailsReplies: Bool { app?.emailReplies ?? false }
    var pushEnabled: Bool { app?.push ?? false }
    /// "Mark as resolved" is offered unless the tenant turned it off.
    var marksResolved: Bool { markSolved ?? true }
}

struct SnippetSegment: Decodable, Sendable, Equatable, Hashable {
    let text: String
    let highlighted: Bool
}

struct SearchHit: Decodable, Sendable, Equatable, Hashable {
    /// Opens the article in the SDK; nil from an older API, which opens `url` in the browser.
    let articleId: String?
    let title: String
    let url: URL
    let snippet: [SnippetSegment]
}

struct SearchResults: Decodable, Sendable {
    let hits: [SearchHit]

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Opened in an in-app browser, so only https links are kept.
        hits = try container.decode([SearchHit].self, forKey: .hits).filter { $0.url.scheme?.lowercased() == "https" }
    }

    private enum CodingKeys: String, CodingKey { case hits }
}

/// The answer to `POST tickets` and `POST chats`.
struct CreatedTicket: Decodable, Sendable, Equatable {
    let number: Int
    let visitorToken: String?
}

enum TicketStatus: String, Decodable, Sendable {
    case open
    /// Awaiting the customer's reply.
    case pending
    /// Shown as "Resolved"; `solved` is the API's word.
    case solved
    case closed

    var acceptsActions: Bool { self == .open || self == .pending }
}

struct TicketSummary: Decodable, Sendable, Equatable, Identifiable, Hashable {
    let number: Int
    let subject: String?
    let status: TicketStatus
    let lastActivityAt: Date

    var id: Int { number }
}

struct TicketPage: Decodable, Sendable, Equatable {
    let items: [TicketSummary]
    let nextCursor: String?
}

enum MessageAuthor: String, Decodable, Sendable {
    case customer
    case team
}

enum MessageBody: Decodable, Sendable, Equatable, Hashable {
    case text(String)
    /// An inert document, rendered with scripts and network off.
    case html(document: String)
    case empty

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .kind) {
        case "text": self = .text(try container.decode(String.self, forKey: .text))
        case "html": self = .html(document: try container.decode(String.self, forKey: .document))
        case "empty": self = .empty
        case let other:
            throw DecodingError.dataCorruptedError(forKey: .kind, in: container, debugDescription: "Unknown body kind \(other)")
        }
    }

    private enum CodingKeys: String, CodingKey { case kind, text, document }
}

struct AttachmentInfo: Decodable, Sendable, Equatable, Identifiable, Hashable {
    let id: String
    let filename: String?
    let contentType: String
    let size: Int
}

struct ThreadMessage: Decodable, Sendable, Equatable, Identifiable, Hashable {
    let id: String
    let author: MessageAuthor
    let createdAt: Date
    let body: MessageBody
    let attachments: [AttachmentInfo]
}

struct TicketThread: Decodable, Sendable, Equatable, Hashable {
    let ticket: TicketSummary
    /// Oldest first.
    var messages: [ThreadMessage]
}

struct UnreadAnswer: Decodable, Sendable, Equatable {
    let count: Int
    let hasTickets: Bool

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        count = try container.decode(Int.self, forKey: .count)
        // An older API leaves `hasTickets` out: keep counting, as the web widget does.
        hasTickets = try container.decodeIfPresent(Bool.self, forKey: .hasTickets) ?? true
    }

    private enum CodingKeys: String, CodingKey { case count, hasTickets }
}

struct SessionAnswer: Decodable, Sendable, Equatable {
    let sessionToken: String
    let expiresAt: Date
}

struct Availability: Decodable, Sendable, Equatable {
    struct NextOpening: Decodable, Sendable, Equatable {
        /// 0 = Sunday.
        let day: Int
        /// `HH:MM` in `timezone`.
        let time: String
        let timezone: String
    }

    /// An agent is online and it is within office hours.
    var live: Bool
    var agentsOnline: Bool
    let withinOfficeHours: Bool
    let nextOpening: NextOpening?

    /// The socket's word on whether an agent is online.
    func withAgentsOnline(_ online: Bool) -> Availability {
        var copy = self
        copy.agentsOnline = online
        copy.live = online && withinOfficeHours
        return copy
    }
}

struct ChatSocketTicket: Decodable, Sendable {
    let ticket: String
}

/// The error body of every non-2xx JSON answer.
struct ErrorAnswer: Decodable, Sendable {
    let error: String
    let code: String?
    let field: String?
}

// MARK: - Request bodies

struct ContactInput: Encodable, Sendable, Equatable {
    let email: String
    let name: String
}

struct NewTicketInput: Encodable, Sendable, Equatable {
    /// Required when anonymous without a visitor token; ignored with one.
    let contact: ContactInput?
    let subject: String
    let message: String
    let language: String
    let attachmentIds: [String]

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(contact, forKey: .contact)
        try container.encode(subject, forKey: .subject)
        try container.encode(message, forKey: .message)
        try container.encode(language, forKey: .language)
        try container.encodeNil(forKey: .pageUrl)
        if !attachmentIds.isEmpty { try container.encode(attachmentIds, forKey: .attachmentIds) }
    }

    private enum CodingKeys: String, CodingKey { case contact, subject, message, language, pageUrl, attachmentIds }
}

struct ReplyInput: Encodable, Sendable, Equatable {
    let text: String
    let attachmentIds: [String]

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(text, forKey: .text)
        if !attachmentIds.isEmpty { try container.encode(attachmentIds, forKey: .attachmentIds) }
    }

    private enum CodingKeys: String, CodingKey { case text, attachmentIds }
}

struct ChatInput: Encodable, Sendable, Equatable {
    let message: String
    let language: String
    let attachmentIds: [String]

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeNil(forKey: .contact)
        try container.encode(message, forKey: .message)
        try container.encode(language, forKey: .language)
        try container.encodeNil(forKey: .pageUrl)
        if !attachmentIds.isEmpty { try container.encode(attachmentIds, forKey: .attachmentIds) }
    }

    private enum CodingKeys: String, CodingKey { case contact, message, language, pageUrl, attachmentIds }
}

struct ChatEmailInput: Encodable, Sendable, Equatable {
    let email: String
}

struct PushDeviceInput: Encodable, Sendable, Equatable {
    let platform = "ios"
    let token: String
    /// The app asked the SDK to keep the icon badge.
    let badge: Bool

    private enum CodingKeys: String, CodingKey { case platform, token, badge }
}

struct PushTokenInput: Encodable, Sendable, Equatable {
    let token: String
}

struct IdentifyInput: Encodable, Sendable, Equatable {
    let jwt: String
}

/// A file to upload: its bytes are the request body.
struct FileUpload: Sendable, Equatable {
    let filename: String
    let contentType: String
    let data: Data
}
