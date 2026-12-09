import Foundation
import os
import Testing
@testable import Motenya

@Suite("API client: credentials and errors")
struct APIClientTests {
    private func authorization(_ request: URLRequest) -> String? {
        request.value(forHTTPHeaderField: "Authorization")
    }

    @Test func newTicketKeepsTheVisitorToken() async throws {
        let transport = FakeTransport(routes: ["POST tickets": [.json(Fixture.created(12, visitorToken: Token.visitor))], "GET unread": [.json(Fixture.unread)]])
        let runtime = try TestRuntime.make(transport: transport)
        let input = NewTicketInput(contact: ContactInput(email: "a@b.c", name: "A"), subject: "S", message: "M", language: "en", attachmentIds: [])
        #expect(try await runtime.api.createTicket(input) == 12)
        #expect(await runtime.api.credentials.visitorToken() == Token.visitor)
        #expect(await runtime.api.credentials.chatMemory().emailKnown)
        _ = try await runtime.api.unread()
        #expect(authorization(transport.requests[0]) == nil)
        #expect(authorization(transport.requests[1]) == "Visitor \(Token.visitor)")
    }

    @Test func sessionTakesPrecedenceOverVisitor() async throws {
        let transport = FakeTransport(routes: ["GET unread": [.json(Fixture.unread)]])
        let runtime = try TestRuntime.make(transport: transport)
        await runtime.api.credentials.setVisitorToken(Token.visitor)
        await runtime.api.credentials.setSession(token: Token.session, expiresAt: .distantFuture)
        _ = try await runtime.api.unread()
        #expect(authorization(transport.requests[0]) == "Session \(Token.session)")
    }

    @Test func visitor401DropsTheToken() async throws {
        let transport = FakeTransport(routes: ["GET tickets": [.error(401, "unauthenticated")]])
        let runtime = try TestRuntime.make(transport: transport)
        await runtime.api.credentials.setVisitorToken(Token.visitor)
        await runtime.api.credentials.rememberChat(number: 4)
        await #expect(throws: MotenyaError.credentialsLost) { try await runtime.api.tickets() }
        #expect(await runtime.api.credentials.visitorToken() == nil)
        #expect(await runtime.api.credentials.chatMemory() == .empty)
        #expect(transport.requests.count == 1)
    }

    @Test func session401WithoutProviderDropsTheSession() async throws {
        let transport = FakeTransport(routes: ["GET unread": [.error(401, "unauthenticated")]])
        let runtime = try TestRuntime.make(transport: transport)
        await runtime.api.credentials.setSession(token: Token.session, expiresAt: .distantFuture)
        await #expect(throws: MotenyaError.credentialsLost) { try await runtime.api.unread() }
        #expect(await runtime.api.credentials.isIdentified() == false)
        #expect(transport.routes == ["GET unread"])
    }

    @Test func session401ReidentifiesOnceAndRetries() async throws {
        let transport = FakeTransport(routes: [
            "GET unread": [.error(401, "unauthenticated"), .json(Fixture.unread)],
            "POST identify": [.json(Fixture.renewedSession)],
        ])
        let calls = OSAllocatedUnfairLock(initialState: 0)
        let runtime = try TestRuntime.make(transport: transport, jwt: {
            calls.withLock { $0 += 1 }
            return "h.p.s"
        })
        await runtime.api.credentials.setSession(token: Token.session, expiresAt: .distantFuture)
        let unread = try await runtime.api.unread()
        #expect(unread.count == 2)
        #expect(calls.withLock { $0 } == 1)
        #expect(transport.routes == ["GET unread", "POST identify", "GET unread"])
        #expect(authorization(transport.requests[0]) == "Session \(Token.session)")
        #expect(authorization(transport.requests[2]) == "Session \(Token.renewed)")
        let identifyBody = try #require(transport.requests[1].httpBody)
        #expect(String(decoding: identifyBody, as: UTF8.self) == #"{"jwt":"h.p.s"}"#)
    }

    @Test func secondSession401IsFinal() async throws {
        let transport = FakeTransport(routes: [
            "GET unread": [.error(401, "unauthenticated")],
            "POST identify": [.json(Fixture.renewedSession)],
        ])
        let runtime = try TestRuntime.make(transport: transport, jwt: { "h.p.s" })
        await runtime.api.credentials.setSession(token: Token.session, expiresAt: .distantFuture)
        await #expect(throws: MotenyaError.credentialsLost) { try await runtime.api.unread() }
        #expect(transport.routes == ["GET unread", "POST identify", "GET unread"])
        #expect(await runtime.api.credentials.isIdentified() == false)
    }

    @Test func providerReturningNothingEndsAnonymous() async throws {
        let transport = FakeTransport(routes: ["GET unread": [.error(401, "unauthenticated")]])
        let runtime = try TestRuntime.make(transport: transport, jwt: { nil })
        await runtime.api.credentials.setSession(token: Token.session, expiresAt: .distantFuture)
        await #expect(throws: MotenyaError.credentialsLost) { try await runtime.api.unread() }
        #expect(transport.routes == ["GET unread"])
    }

    @Test func expiredSessionIsRenewedBeforeSending() async throws {
        let transport = FakeTransport(routes: ["GET unread": [.json(Fixture.unread)], "POST identify": [.json(Fixture.renewedSession)]])
        let runtime = try TestRuntime.make(transport: transport, jwt: { "h.p.s" })
        await runtime.api.credentials.setSession(token: Token.session, expiresAt: Date(timeIntervalSinceNow: -1))
        _ = try await runtime.api.unread()
        #expect(transport.routes == ["POST identify", "GET unread"])
        #expect(authorization(transport.requests[1]) == "Session \(Token.renewed)")
    }

    @Test func withAProviderAndNoSessionUnreadSignsInFirst() async throws {
        let transport = FakeTransport(routes: ["GET unread": [.json(Fixture.unread)], "POST identify": [.json(Fixture.renewedSession)]])
        let runtime = try TestRuntime.make(transport: transport, jwt: { "h.p.s" })
        await runtime.api.credentials.setVisitorToken(Token.visitor)
        _ = try await runtime.api.unread()
        #expect(transport.routes == ["POST identify", "GET unread"])
        #expect(authorization(transport.requests[1]) == "Session \(Token.renewed)")
    }

    @Test func aProviderWithoutAUserLeavesTheVisitor() async throws {
        let transport = FakeTransport(routes: ["GET unread": [.json(Fixture.unread)]])
        let runtime = try TestRuntime.make(transport: transport, jwt: { nil })
        await runtime.api.credentials.setVisitorToken(Token.visitor)
        _ = try await runtime.api.unread()
        #expect(transport.routes == ["GET unread"])
        #expect(authorization(transport.requests[0]) == "Visitor \(Token.visitor)")
    }

    @Test func expiredSessionWithoutProviderFallsBackToVisitor() async throws {
        let transport = FakeTransport(routes: ["GET unread": [.json(Fixture.unread)]])
        let runtime = try TestRuntime.make(transport: transport)
        await runtime.api.credentials.setVisitorToken(Token.visitor)
        await runtime.api.credentials.setSession(token: Token.session, expiresAt: Date(timeIntervalSinceNow: -1))
        _ = try await runtime.api.unread()
        #expect(authorization(transport.requests[0]) == "Visitor \(Token.visitor)")
    }

    @Test func identifyErrorsAreTyped() async throws {
        let transport = FakeTransport(routes: ["POST identify": [.error(400, "invalid", code: "SIGNATURE_EXPIRED", field: "jwt")]])
        let runtime = try TestRuntime.make(transport: transport)
        await #expect(throws: MotenyaError.signatureExpired) { try await runtime.api.identify(jwt: "a.b.c") }
    }

    @Test func identifyStoresTheSessionAndForgetsTheLastChat() async throws {
        let transport = FakeTransport(routes: ["POST identify": [.json(Fixture.session)]])
        let runtime = try TestRuntime.make(transport: transport)
        await runtime.api.credentials.rememberChat(number: 9)
        try await runtime.api.identify(jwt: "a.b.c")
        #expect(await runtime.api.credentials.credential() == .session(Token.session))
        #expect(await runtime.api.credentials.chatMemory().number == nil)
    }

    @Test func forbiddenUnavailableRateLimited() async throws {
        let transport = FakeTransport(routes: [
            "GET config": [.error(403, "forbidden"), .error(404, "unavailable"), .error(429, "rate-limited", headers: ["Retry-After": "60"])],
        ])
        let runtime = try TestRuntime.make(transport: transport)
        await #expect(throws: MotenyaError.forbidden) { try await runtime.api.config() }
        await #expect(throws: MotenyaError.unavailable) { try await runtime.api.config() }
        await #expect(throws: MotenyaError.rateLimited(retryAfter: 60)) { try await runtime.api.config() }
    }

    @Test func networkFailureIsNetwork() async throws {
        let transport = FakeTransport { _, _ in .offline }
        let runtime = try TestRuntime.make(transport: transport)
        await #expect(throws: MotenyaError.network) { try await runtime.api.config() }
    }

    @Test func malformedAnswerIsUnexpected() async throws {
        let transport = FakeTransport(routes: ["GET config": [.json(#"{"kb":1}"#)]])
        let runtime = try TestRuntime.make(transport: transport)
        await #expect(throws: MotenyaError.unexpectedResponse(status: 200)) { try await runtime.api.config() }
    }

    @Test func chatEmailAlreadyOnFile() async throws {
        let transport = FakeTransport(routes: ["POST chat/email": [.null, .error(400, "invalid", code: "INPUT_INVALID", field: "email")]])
        let runtime = try TestRuntime.make(transport: transport)
        #expect(try await runtime.api.setChatEmail("a@b.c") == .saved)
        #expect(try await runtime.api.setChatEmail("a@b.c") == .alreadyKnown)
        #expect(await runtime.api.credentials.chatMemory().emailKnown)
    }

    @Test func startChatRemembersTheNumber() async throws {
        let transport = FakeTransport(routes: ["POST chats": [.json(Fixture.created(31, visitorToken: Token.visitor))]])
        let runtime = try TestRuntime.make(transport: transport)
        #expect(try await runtime.api.startChat(ChatInput(message: "Hi", language: "en", attachmentIds: [])) == 31)
        #expect(await runtime.api.credentials.chatMemory().number == 31)
        #expect(await runtime.api.credentials.visitorToken() == Token.visitor)
    }

    @Test func logoutEndsSessionForgetsVisitorAndWipes() async throws {
        let transport = FakeTransport(routes: ["POST session/end": [.null], "POST visitor/forget": [.null]])
        let store = InMemorySecureStore()
        let runtime = try TestRuntime.make(transport: transport, store: store)
        await runtime.api.credentials.setVisitorToken(Token.visitor)
        await runtime.api.credentials.setSession(token: Token.session, expiresAt: .distantFuture)
        await runtime.api.credentials.rememberChat(number: 3)
        await runtime.api.logout()
        #expect(transport.routes == ["POST session/end", "POST visitor/forget"])
        #expect(authorization(transport.requests[0]) == "Session \(Token.session)")
        #expect(authorization(transport.requests[1]) == "Visitor \(Token.visitor)")
        #expect(store.snapshot.isEmpty)
        #expect(await runtime.api.credentials.credential() == nil)
    }

    @Test func logoutWipesEvenWhenOffline() async throws {
        let transport = FakeTransport { _, _ in .offline }
        let store = InMemorySecureStore()
        let runtime = try TestRuntime.make(transport: transport, store: store)
        await runtime.api.credentials.setVisitorToken(Token.visitor)
        await runtime.api.logout()
        #expect(store.snapshot.isEmpty)
    }

    @Test func uploadAndChatSocketRequest() async throws {
        let transport = FakeTransport(routes: [
            "POST attachments": [FakeResponse(status: 201, body: Fixture.attachment), .error(413, "invalid", code: "FILE_TOO_LARGE", field: "file")],
            "POST chat/socket": [.json(Fixture.socketTicket)],
        ])
        let runtime = try TestRuntime.make(transport: transport)
        let file = FileUpload(filename: "photo.jpg", contentType: "image/jpeg", data: Data([1, 2, 3]))
        #expect(try await runtime.api.upload(file).id == "att_9")
        await #expect(throws: MotenyaError.fileTooLarge) { try await runtime.api.upload(file) }
        let socket = try await runtime.api.chatSocketRequest()
        #expect(socket.url?.scheme == "wss")
        #expect(socket.url?.query?.hasPrefix("ticket=tenant.product.") == true)
    }
}
