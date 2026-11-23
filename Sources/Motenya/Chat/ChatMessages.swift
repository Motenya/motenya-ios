import Foundation

/// What the chat socket sends the visitor; any other frame is ignored.
enum ChatServerMessage: Sendable, Equatable {
    case hello(agentsOnline: Bool)
    case agents(online: Bool)
    case message(ticketNumber: Int, message: ThreadMessage)
    case typing(ticketNumber: Int, typing: Bool)

    static func parse(_ text: String) -> ChatServerMessage? {
        try? JSONDecoder.widgetAPI.decode(Frame.self, from: Data(text.utf8)).message
    }

    private struct Frame: Decodable {
        let message: ChatServerMessage?

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            switch try container.decode(String.self, forKey: .type) {
            case "hello":
                message = .hello(agentsOnline: try container.decode(Bool.self, forKey: .agentsOnline))
            case "agents":
                message = .agents(online: try container.decode(Bool.self, forKey: .online))
            case "message":
                message = .message(
                    ticketNumber: try container.decode(Int.self, forKey: .ticketNumber),
                    message: try container.decode(ThreadMessage.self, forKey: .message)
                )
            case "typing":
                message = .typing(
                    ticketNumber: try container.decode(Int.self, forKey: .ticketNumber),
                    typing: try container.decode(Bool.self, forKey: .typing)
                )
            default:
                message = nil
            }
        }

        private enum CodingKeys: String, CodingKey {
            case type, agentsOnline, online, ticketNumber, message, typing
        }
    }
}

/// What the visitor sends on the chat socket.
struct ChatTypingFrame: Encodable, Sendable, Equatable {
    let type = "typing"
    let ticketNumber: Int
    let typing: Bool

    var json: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = (try? encoder.encode(self)) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    private enum CodingKeys: String, CodingKey { case type, ticketNumber, typing }
}

/// The socket's close codes.
enum ChatCloseCode {
    /// Its hour is up: open a new one at once.
    static let expired = 4001
    /// The visitor's access ended: stop.
    static let accessEnded = 4003
    static let normal = 1000
    static let abnormal = 1006
}
