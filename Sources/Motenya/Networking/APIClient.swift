import Foundation

/// The widget API's routes as typed calls. Every call throws only `MotenyaError`.
///
/// Credentials: the identified session goes first, else the visitor token. This client alone
/// writes them: a visitor token is kept when the API hands one out; on a 401 the credential sent is
/// forgotten, and an ended session is renewed once through the host app's JWT provider.
final class APIClient: Sendable {
    let credentials: CredentialStore
    private let builder: RequestBuilder
    private let transport: any HTTPTransport
    private let renewal: SessionRenewal
    private let hasJWTSource: Bool

    init(
        configuration: MotenyaConfiguration,
        transport: any HTTPTransport,
        credentials: CredentialStore,
        jwtSource: (@Sendable () async -> String?)?
    ) {
        self.builder = RequestBuilder(configuration: configuration)
        self.transport = transport
        self.credentials = credentials
        self.hasJWTSource = jwtSource != nil
        self.renewal = SessionRenewal(jwtSource: jwtSource ?? { nil })
    }

    // MARK: Routes

    func config() async throws -> WidgetConfig {
        try await decode(WidgetConfig.self, from: .config)
    }

    func search(query: String, language: String) async throws -> [SearchHit] {
        try await decode(SearchResults.self, from: .search(query: query, language: language)).hits
    }

    /// `MotenyaError.notFound` when it is unpublished, in a disabled language or in another KB.
    func article(_ id: String) async throws -> WidgetArticle {
        try await decode(WidgetArticle.self, from: .article(id))
    }

    /// The new request's number.
    func createTicket(_ input: NewTicketInput) async throws -> Int {
        let created = try await decode(CreatedTicket.self, from: .createTicket(input))
        if let token = created.visitorToken { await credentials.setVisitorToken(token) }
        if input.contact != nil { await credentials.markEmailKnown() }
        return created.number
    }

    func tickets(after cursor: String? = nil) async throws -> TicketPage {
        try await decode(TicketPage.self, from: .tickets(after: cursor))
    }

    /// Also marks the team's replies read.
    func thread(_ number: Int) async throws -> TicketThread {
        try await decode(TicketThread.self, from: .ticket(number))
    }

    func reply(to number: Int, text: String, attachmentIds: [String]) async throws {
        _ = try await perform(.reply(to: number, ReplyInput(text: text, attachmentIds: attachmentIds)))
    }

    /// `POST tickets/{n}/solve`.
    func markResolved(_ number: Int) async throws {
        _ = try await perform(.solve(number))
    }

    func unread() async throws -> UnreadAnswer {
        try await decode(UnreadAnswer.self, from: .unread)
    }

    func upload(_ file: FileUpload) async throws -> AttachmentInfo {
        try await decode(AttachmentInfo.self, from: .upload(file))
    }

    func download(attachmentId: String) async throws -> Data {
        try await perform(.attachment(attachmentId))
    }

    /// The chat's number; it is remembered so reopening the chat shows it.
    func startChat(_ input: ChatInput) async throws -> Int {
        let created = try await decode(CreatedTicket.self, from: .startChat(input))
        if let token = created.visitorToken { await credentials.setVisitorToken(token) }
        await credentials.rememberChat(number: created.number)
        return created.number
    }

    enum ChatEmailOutcome: Sendable, Equatable {
        case saved
        /// The visitor had given an email already.
        case alreadyKnown
    }

    func setChatEmail(_ email: String) async throws -> ChatEmailOutcome {
        do {
            _ = try await perform(.chatEmail(ChatEmailInput(email: email)))
            await credentials.markEmailKnown()
            return .saved
        } catch MotenyaError.invalidInput(code: "INPUT_INVALID", field: "email") {
            // The data plane refuses a second email this way: one is on file already.
            await credentials.markEmailKnown()
            return .alreadyKnown
        }
    }

    func availability() async throws -> Availability {
        try await decode(Availability.self, from: .availability)
    }

    /// A single-use ticket for the chat socket, as the socket's request.
    func chatSocketRequest() async throws -> URLRequest {
        let ticket = try await decode(ChatSocketTicket.self, from: .chatSocketTicket).ticket
        return try builder.chatSocketRequest(ticket: ticket)
    }

    // MARK: Push

    /// Idempotent: registering the same token again is fine. Needs a credential.
    func registerPushDevice(token: String, badge: Bool) async throws {
        _ = try await perform(.registerPushDevice(PushDeviceInput(token: token, badge: badge)))
    }

    func removePushDevice(token: String) async throws {
        _ = try await perform(.removePushDevice(PushTokenInput(token: token)), renewsSession: false)
    }

    // MARK: Identity

    /// Opens an identified session, replacing the current one.
    func identify(jwt: String) async throws {
        let session = try await decode(SessionAnswer.self, from: .identify(IdentifyInput(jwt: jwt)), renewsSession: false)
        await credentials.setSession(token: session.sessionToken, expiresAt: session.expiresAt)
    }

    /// With a JWT provider and no live session (none yet on this install, or an expired one): sign
    /// in through it, so calls outside the support UI (the unread count, push registration) are the
    /// signed-in user's too. A provider without a user leaves the caller as it was.
    func ensureSession() async {
        guard hasJWTSource else { return }
        _ = await credentials.dropExpiredSession()
        guard await !credentials.isIdentified() else { return }
        _ = await renewal.renew(using: renewIdentify)
    }

    /// Ends the session and forgets the visitor on the server (best effort), then wipes everything kept.
    func logout() async {
        if case .session = await credentials.credential() {
            _ = try? await perform(.endSession, renewsSession: false)
        }
        await credentials.clearSession()
        if await credentials.visitorToken() != nil {
            _ = try? await perform(.forgetVisitor, renewsSession: false)
        }
        await credentials.wipe()
    }

    /// "Not you?": forget the anonymous visitor here and on the server.
    func forgetVisitor() async {
        if await credentials.visitorToken() != nil {
            _ = try? await perform(.forgetVisitor, renewsSession: false)
        }
        await credentials.wipe()
    }

    // MARK: Transport

    private func decode<T: Decodable>(_ type: T.Type, from endpoint: Endpoint, renewsSession: Bool = true) async throws -> T {
        let data = try await perform(endpoint, renewsSession: renewsSession)
        do {
            return try JSONDecoder.widgetAPI.decode(type, from: data)
        } catch {
            throw MotenyaError.unexpectedResponse(status: 200)
        }
    }

    /// The answer's body on 2xx; otherwise the mapped error.
    private func perform(_ endpoint: Endpoint, renewsSession: Bool = true) async throws -> Data {
        if renewsSession { await ensureSession() }
        let credential = endpoint.sendsCredential ? await credentials.credential() : nil
        let request = try builder.request(for: endpoint, credential: credential)
        let (data, response) = try await send(request)
        let status = response.statusCode
        if (200..<300).contains(status) { return data }
        if status == 401, endpoint.sendsCredential {
            return try await recoverFromUnauthenticated(endpoint, credential: credential, renewsSession: renewsSession)
        }
        let error = ResponseMapping.error(status: status, data: data, headers: response)
        if error == .forbidden {
            MotenyaLog.configuration.fault("The widget API refused this app (403). Check the widget id and the app key in KB → Widget → Mobile apps.")
        }
        throw error
    }

    private func recoverFromUnauthenticated(_ endpoint: Endpoint, credential: Credential?, renewsSession: Bool) async throws -> Data {
        switch credential {
        case .visitor(let token):
            await credentials.dropVisitorToken(ifEqualTo: token)
            throw MotenyaError.credentialsLost
        case .session(let token):
            await credentials.dropSession(ifEqualTo: token)
            guard renewsSession, hasJWTSource, await renewal.renew(using: renewIdentify) else {
                throw MotenyaError.credentialsLost
            }
            // Once: a second 401 is final.
            return try await perform(endpoint, renewsSession: false)
        case nil:
            throw MotenyaError.unauthenticated
        }
    }

    private var renewIdentify: SessionRenewal.Identify {
        { [self] jwt in try await self.identify(jwt: jwt) }
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            return try await transport.send(request)
        } catch {
            throw MotenyaError.wrapping(error)
        }
    }
}
