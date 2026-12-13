import Foundation
import Testing
@testable import Motenya

@Suite("Request building")
struct RequestBuildingTests {
    let builder: RequestBuilder

    init() throws {
        builder = RequestBuilder(configuration: try TestRuntime.configuration())
    }

    @Test func pathAppKeyAndNoOrigin() throws {
        let request = try builder.request(for: .ticket(42), credential: nil)
        #expect(request.url?.absoluteString == "https://widget.example.test/v1/widgets/wid_test/tickets/42")
        #expect(request.httpMethod == "GET")
        #expect(request.value(forHTTPHeaderField: "X-Motenya-App-Key") == TestRuntime.appKey)
        #expect(request.value(forHTTPHeaderField: "Origin") == nil)
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(request.httpShouldHandleCookies == false)
    }

    @Test(arguments: [
        (Credential.session(Token.session), "Session \(Token.session)"),
        (Credential.visitor(Token.visitor), "Visitor \(Token.visitor)"),
    ])
    func authorizationScheme(credential: Credential, expected: String) throws {
        let request = try builder.request(for: .unread, credential: credential)
        #expect(request.value(forHTTPHeaderField: "Authorization") == expected)
    }

    @Test func searchGoesWithoutCredentialAndEncodesTheQuery() throws {
        let request = try builder.request(for: .search(query: "a+b & c/ț", language: "ro"), credential: .visitor(Token.visitor))
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(request.url?.query == "q=a%2Bb%20%26%20c%2F%C8%9B&lang=ro")
    }

    @Test func articleGoesWithoutCredentialAndEncodesTheId() throws {
        let request = try builder.request(for: .article("a/b"), credential: .visitor(Token.visitor))
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.absoluteString.hasSuffix("/articles/a%2Fb") == true)
    }

    @Test func widgetIdIsPercentEncoded() throws {
        let config = try MotenyaConfiguration(widgetId: "a/b c", appKey: "k", baseURL: URL(staticString: "https://w.test/"), language: nil)
        let request = try RequestBuilder(configuration: config).request(for: .config, credential: nil)
        #expect(request.url?.absoluteString == "https://w.test/v1/widgets/a%2Fb%20c/config")
    }

    @Test func newTicketBodySendsExplicitNullsAndOmitsNoFiles() throws {
        let input = NewTicketInput(contact: nil, subject: "S", message: "M", language: "en", attachmentIds: [])
        let request = try builder.request(for: .createTicket(input), credential: nil)
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let body = try json(request)
        #expect(body["contact"] is NSNull)
        #expect(body["pageUrl"] is NSNull)
        #expect(body["attachmentIds"] == nil)
        #expect(body["subject"] as? String == "S")
        #expect(body["language"] as? String == "en")
    }

    @Test func newTicketBodyWithContactAndFiles() throws {
        let input = NewTicketInput(contact: ContactInput(email: "a@b.c", name: "Ana"), subject: "S", message: "M", language: "ro", attachmentIds: ["x", "y"])
        let body = try json(try builder.request(for: .createTicket(input), credential: nil))
        let contact = try #require(body["contact"] as? [String: String])
        #expect(contact == ["email": "a@b.c", "name": "Ana"])
        #expect(body["attachmentIds"] as? [String] == ["x", "y"])
    }

    @Test func chatAndReplyBodies() throws {
        let chat = try json(try builder.request(for: .startChat(ChatInput(message: "Hi", language: "en", attachmentIds: [])), credential: nil))
        #expect(chat["contact"] is NSNull)
        #expect(chat["pageUrl"] is NSNull)
        #expect(chat["message"] as? String == "Hi")
        let reply = try builder.request(for: .reply(to: 7, ReplyInput(text: "", attachmentIds: ["f"])), credential: nil)
        #expect(reply.url?.path == "/v1/widgets/wid_test/tickets/7/replies")
        #expect(try json(reply)["attachmentIds"] as? [String] == ["f"])
    }

    @Test func uploadSendsRawBytesWithTypeAndEncodedName() throws {
        let file = FileUpload(filename: "factură 1.pdf", contentType: "application/pdf", data: Data([1, 2, 3]))
        let request = try builder.request(for: .upload(file), credential: .visitor(Token.visitor))
        #expect(request.url?.path == "/v1/widgets/wid_test/attachments")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/pdf")
        #expect(request.value(forHTTPHeaderField: "X-Motenya-Filename") == "factur%C4%83%201.pdf")
        #expect(request.httpBody == Data([1, 2, 3]))
    }

    @Test func chatSocketRequestIsWebSocketWithAppKey() throws {
        let request = try builder.chatSocketRequest(ticket: "t.p.n")
        #expect(request.url?.absoluteString == "wss://widget.example.test/v1/widgets/wid_test/chat?ticket=t.p.n")
        #expect(request.value(forHTTPHeaderField: "X-Motenya-App-Key") == TestRuntime.appKey)
        #expect(request.value(forHTTPHeaderField: "Origin") == nil)
    }

    @Test func routesAndMethods() throws {
        let cases: [(Endpoint, String, String)] = [
            (.config, "GET", "config"),
            (.tickets(after: "c1"), "GET", "tickets"),
            (.solve(3), "POST", "tickets/3/solve"),
            (.attachment("att_1"), "GET", "attachments/att_1"),
            (.forgetVisitor, "POST", "visitor/forget"),
            (.identify(IdentifyInput(jwt: "a.b.c")), "POST", "identify"),
            (.endSession, "POST", "session/end"),
            (.chatEmail(ChatEmailInput(email: "a@b.c")), "POST", "chat/email"),
            (.availability, "GET", "availability"),
            (.chatSocketTicket, "POST", "chat/socket"),
        ]
        for (endpoint, method, path) in cases {
            let request = try builder.request(for: endpoint, credential: nil)
            #expect(request.httpMethod == method)
            #expect(request.url?.path == "/v1/widgets/wid_test/\(path)")
        }
        #expect(try builder.request(for: .tickets(after: "c1"), credential: nil).url?.query == "after=c1")
    }

    private func json(_ request: URLRequest) throws -> [String: Any] {
        let data = try #require(request.httpBody)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}

@Suite("Configuration")
struct ConfigurationTests {
    @Test func acceptsHTTPSAndStripsTrailingSlash() throws {
        let config = try MotenyaConfiguration(widgetId: " w ", appKey: "k", baseURL: URL(staticString: "https://widget.motenya.ro/"), language: " ")
        #expect(config.baseURL.absoluteString == "https://widget.motenya.ro")
        #expect(config.widgetId == "w")
        #expect(config.language == nil)
    }

    @Test(arguments: ["http://widget.motenya.app", "ftp://x.test", "wss://x.test"])
    func rejectsNonTLS(_ url: String) throws {
        let url = try #require(URL(string: url))
        #expect(throws: MotenyaError.self) { try MotenyaConfiguration(widgetId: "w", appKey: "k", baseURL: url, language: nil) }
    }

    @Test func allowsLocalhostOverHTTP() throws {
        _ = try MotenyaConfiguration(widgetId: "w", appKey: "k", baseURL: URL(staticString: "http://localhost:8787"), language: nil)
    }

    @Test func rejectsEmptyIds() {
        #expect(throws: MotenyaError.invalidConfiguration(reason: "appKey is empty")) {
            try MotenyaConfiguration(widgetId: "w", appKey: "", baseURL: Motenya.productionBaseURL, language: nil)
        }
    }

    @Test @MainActor func publicConfigureValidates() throws {
        #expect(throws: MotenyaError.self) {
            try Motenya.configure(widgetId: "w", appKey: "k", baseURL: URL(staticString: "http://example.test"))
        }
    }
}
